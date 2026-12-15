import MinekiCore
import SwiftData
import SwiftUI
import WordAudio

/// Automatic clips are valid only for the exact headword, reading and ordered sources.
struct DownloadedWord: Codable, Equatable {
  let request: WordAudioRequest
  let data: Data
  let format: AudioFile.Format
}

enum WordAudioAvailability: Equatable {
  case found(DownloadedWord)
  case missing, unsupported, disconnected, unknown

  @MainActor static func check(
    _ request: WordAudioRequest,
    fetch: (WordAudioRequest) async throws -> LocalAudioServer.Clip?
  ) async -> Self? {
    let result: Self
    do {
      if let clip = try await fetch(request) {
        result = .found(DownloadedWord(request: request, data: clip.data, format: clip.format))
      } else {
        result = .missing
      }
    } catch LocalAudioServer.Failure.unsupportedFormat {
      result = .unsupported
    } catch CloudAudio.Failure.unauthorized, CloudAudio.Failure.setup {
      result = .disconnected
    } catch {
      result = .unknown
    }
    return Task.isCancelled ? nil : result
  }
}

/// The editor owns the download until Save hands it to a card. Saving before the
/// debounce fires starts it immediately, without keeping the editor open.
@MainActor
final class WordAudioCapture {
  typealias Fetch = @MainActor (WordAudioRequest) async throws -> LocalAudioServer.Clip?
  private var current: (request: WordAudioRequest, task: Task<WordAudioAvailability?, Never>)?

  static func fetcher(ankiEndpoint: URL?) -> Fetch {
    let address = UserDefaults.standard.string(forKey: "audio.endpoint") ?? ""
    return { request in
      if CloudAudio.handles(request) { return try await CloudAudioSettings.load().fetch(request) }
      return try await DesktopPronunciation.server(address: address, ankiEndpoint: ankiEndpoint)
        .fetch(request)
    }
  }

  func cancel() {
    current?.task.cancel()
    current = nil
  }

  func start(_ request: WordAudioRequest, fetch: @escaping Fetch) -> Task<
    WordAudioAvailability?, Never
  > {
    if let current, current.request == request { return current.task }
    cancel()
    let task = Task { await WordAudioAvailability.check(request, fetch: fetch) }
    current = (request, task)
    return task
  }

  func finish(_ card: LocalCard, in context: ModelContext, fetch: @escaping Fetch) {
    guard let request = card.audioRequest else { return }
    let download = start(request, fetch: fetch)
    current = nil
    card.audioCapture = Task {
      defer { card.audioCapture = nil }
      let result = await download.value
      guard card.modelContext != nil, card.audioRequest == request else { return }
      switch result {
      case .found(let clip):
        card.wordAudio = clip.data
        card.wordAudioFormat = clip.format.rawValue
        card.wordAudioIssue = nil
      case .missing: card.wordAudioIssue = .noMatch
      case .unsupported: card.wordAudioIssue = .unsupported
      default: return  // Leave offline captures pending for Sync Word Audio.
      }
      do { try context.save() } catch { context.rollback() }
    }
  }
}

struct WordAudioToggle: View {
  @Binding var isOn: Bool
  let hasWord: Bool
  let result: WordAudioAvailability?

  var body: some View {
    Toggle(isOn: $isOn) {
      VStack(alignment: .leading, spacing: 3) {
        Text("Get Word Audio")
        if isOn && hasWord { status.font(.subheadline) }
      }
    }
  }

  @ViewBuilder private var status: some View {
    switch result {
    case nil:
      Text("Getting audio…").foregroundStyle(.secondary)
    case .found:
      line("Audio downloaded", "checkmark.circle.fill", .green)
    case .missing:
      line("No audio for this word", "speaker.slash", .secondary)
    case .unsupported:
      line("Audio needs MP3 or M4A", "speaker.slash", .secondary)
    case .disconnected:
      line("Reconnect in Settings → Word Audio", "exclamationmark.triangle", .orange)
    case .unknown:
      line("Couldn’t download audio", "exclamationmark.triangle", .orange)
    }
  }

  private func line(_ title: String, _ icon: String, _ color: Color) -> some View {
    HStack(spacing: 5) {
      Image(systemName: icon).accessibilityHidden(true)
      Text(title)
    }
    .foregroundStyle(color)
  }
}
