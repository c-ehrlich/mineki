import AnkiConnect
import Foundation
import Testing

@testable import Delivery

private actor Attempts {
  private(set) var count = 0
  private(set) var delays: [Duration] = []
  func attempt(_ error: any Error, failUntil limit: Int = 100) throws {
    count += 1
    if count <= limit { throw error }
  }
  func record(_ delay: Duration) { delays.append(delay) }
}

@Test func automaticRetriesStopAtLimitAndAllowLaterRecovery() async throws {
  let attempts = Attempts()
  let delays: [Duration] = [.seconds(1), .seconds(2), .seconds(4)]
  let coordinator = SyncCoordinator(
    delays: delays,
    operation: {
      try await attempts.attempt(URLError(.notConnectedToInternet), failUntil: 4)
    }, sleep: { await attempts.record($0) })
  await #expect(throws: URLError.self) { try await coordinator.sync() }
  #expect(await attempts.delays == delays)
  #expect(await attempts.count == 4)
  #expect(await coordinator.status == .stoppedAfterError)
  try await coordinator.sync()
  #expect(await coordinator.status == .idle)
  #expect(await attempts.count == 5)
}

@Test func authenticationErrorsAreNotRetried() async throws {
  let attempts = Attempts()
  let coordinator = SyncCoordinator(
    delays: [.zero],
    operation: {
      try await attempts.attempt(AnkiError.remote("invalid key"))
    })
  await #expect(throws: AnkiError.remote("invalid key")) { try await coordinator.sync() }
  #expect(await attempts.count == 1)
}

@Test(arguments: [true, false])
func connectivityOrShutdownInterruptsBackoff(reconnect: Bool) async throws {
  let attempts = Attempts()
  let (waiting, signal) = AsyncStream<Void>.makeStream()
  let coordinator = SyncCoordinator(
    delays: [.seconds(10)],
    operation: {
      try await attempts.attempt(AnkiError.http(503), failUntil: 1)
    },
    sleep: { duration in
      signal.yield()
      try await Task.sleep(for: duration)
    })
  let running = Task { try await coordinator.sync() }
  for await _ in waiting { break }
  if reconnect {
    try await coordinator.sync()
    try await running.value
    #expect(await attempts.count == 2)
  } else {
    await coordinator.stop()
    await #expect(throws: CancellationError.self) { try await running.value }
    #expect(await attempts.count == 1)
  }
  #expect(await coordinator.status == .idle)
}

@Test func endpointRejectsEmbeddedCredentialsAndUnsupportedURLs() throws {
  for address in [
    "file:///tmp/test", "https://name:key@example.org", "https://example.org/?key=value",
    "http://example.org:99999", "http://example.org/#secret",
  ] {
    let url = try #require(URL(string: address))
    #expect(throws: AnkiConnection.Failure.invalidEndpoint) { try AnkiConnection(endpoint: url) }
  }
}
