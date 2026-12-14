import AnkiConnect
import Foundation
import WordAudio

#if canImport(Network)
  import Network
#endif

/// The app keeps one coordinator for its active connection. No background execution is assumed.
public actor SyncCoordinator {
  public enum Status: Equatable, Sendable {
    case idle
    case syncing
    case retrying(attempt: Int, delay: Duration)
    case stoppedAfterError
  }

  public private(set) var status = Status.idle
  private let operation: @Sendable () async throws -> Void
  private let delays: [Duration]
  private let sleep: @Sendable (Duration) async throws -> Void
  private var active: Task<Void, Error>?
  private var timer: Task<Void, Error>?
  private var requestedAgain = false

  public init(
    worker: DeliveryWorker,
    retryDelays: [Duration] = [.seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(32)]
  ) {
    self.init(delays: retryDelays, operation: { try await worker.flushIfNeeded() })
  }

  init(
    delays: [Duration], operation: @escaping @Sendable () async throws -> Void,
    sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
  ) {
    self.operation = operation
    self.delays = delays
    self.sleep = sleep
  }

  /// Call on foreground, after enqueue, or for manual retry. Overlapping triggers
  /// join the current pass and pick up new notes that arrived during delivery.
  public func sync() async throws {
    if let active {
      if let timer { timer.cancel() } else { requestedAgain = true }
      return try await active.value
    }
    let task = Task { try await run() }
    active = task
    try await task.value
  }

  private func run() async throws {
    defer { active = nil }
    var retry = 0
    repeat {
      requestedAgain = false
      status = .syncing
      do {
        try Task.checkCancellation()
        try await operation()
        retry = 0
      } catch {
        if Task.isCancelled || error is CancellationError {
          status = .idle
          throw CancellationError()
        }
        guard retry < delays.count, Self.isTransient(error) else {
          status = .stoppedAfterError
          throw error
        }
        let delay = delays[retry]
        retry += 1
        status = .retrying(attempt: retry, delay: delay)
        let wait = Task { try await sleep(delay) }
        timer = wait
        _ = await wait.result
        timer = nil
        requestedAgain = true
      }
    } while requestedAgain
    status = .idle
  }

  private static func isTransient(_ error: Error) -> Bool {
    if case LocalAudioServer.Failure.unreachable = error { return true }
    if case AnkiError.http(let status) = error {
      return status == 408 || status == 429 || (500...599).contains(status)
    }
    guard let network = error as? URLError else { return false }
    switch network.code {
    case .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
      .dnsLookupFailed, .notConnectedToInternet, .dataNotAllowed:
      return true
    default: return false
    }
  }

  #if canImport(Network)
    private var monitor: NWPathMonitor?

    /// Start a pass on the first usable path and after connectivity returns.
    public func startMonitoring() {
      guard monitor == nil else { return }
      let monitor = NWPathMonitor()
      self.monitor = monitor
      monitor.pathUpdateHandler = { [weak self, weak monitor] path in
        guard path.status == .satisfied, let monitor else { return }
        Task { await self?.connected(monitor) }
      }
      monitor.start(queue: DispatchQueue(label: "Mineki.Connectivity"))
    }

    private func connected(_ source: NWPathMonitor) async {
      guard source === monitor else { return }
      try? await sync()
    }
  #endif

  /// Await shutdown before switching connections.
  public func stop() async {
    #if canImport(Network)
      monitor?.cancel()
      monitor = nil
    #endif
    active?.cancel()
    timer?.cancel()
    _ = await active?.result
  }
}
