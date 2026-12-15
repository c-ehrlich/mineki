import MinekiCore
import SwiftUI
import WordAudio

/// Whether the enabled sources have a recording for the word in the editor.
enum WordAudioAvailability: Equatable {
  case found, missing, unsupported, disconnected, unknown

  /// Nil when the word changed before the lookup finished.
  @MainActor static func check(
    _ request: WordAudioRequest,
    fetch: (WordAudioRequest) async throws -> LocalAudioServer.Clip?
  ) async -> Self? {
    let result: Self
    do {
      result = try await fetch(request) == nil ? .missing : .found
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

struct WordAudioToggle: View {
  @Binding var isOn: Bool
  let hasWord: Bool
  /// Nil until the dictionary lookup settles on a headword and reading.
  let request: WordAudioRequest?
  let ankiEndpoint: URL?
  @AppStorage("audio.endpoint") private var address = ""
  @State private var checked: (request: WordAudioRequest, result: WordAudioAvailability)?

  /// A result only counts for the word it was looked up for.
  private var result: WordAudioAvailability? {
    guard let checked, checked.request == request else { return nil }
    return checked.result
  }

  var body: some View {
    Toggle(isOn: $isOn) {
      VStack(alignment: .leading, spacing: 3) {
        Text("Get Word Audio at Sync")
        if isOn && hasWord { status.font(.subheadline) }
      }
    }
    .task(id: request) {
      guard let request, result == nil else { return }
      // Skip the partial words that appear while typing.
      do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
      let found = await WordAudioAvailability.check(request) {
        if CloudAudio.handles($0) { return try await CloudAudioSettings.load().fetch($0) }
        return try await DesktopPronunciation.server(address: address, ankiEndpoint: ankiEndpoint)
          .fetch($0)
      }
      if let found { checked = (request, found) }
    }
  }

  @ViewBuilder private var status: some View {
    switch result {
    case nil:
      Text("Checking for audio…").foregroundStyle(.secondary)
    case .found:
      line("Audio available", "checkmark.circle.fill", .green)
    case .missing:
      line("No audio for this word", "speaker.slash", .secondary)
    case .unsupported:
      line("Audio needs MP3 or M4A", "speaker.slash", .secondary)
    case .disconnected:
      line("Reconnect in Settings → Word Audio", "exclamationmark.triangle", .orange)
    case .unknown:
      line("Couldn’t check for audio", "exclamationmark.triangle", .orange)
    }
  }

  // A Label stacks its icon above the title inside a Toggle's label.
  private func line(_ title: String, _ icon: String, _ color: Color) -> some View {
    HStack(spacing: 5) {
      Image(systemName: icon).accessibilityHidden(true)
      Text(title)
    }
    .foregroundStyle(color)
  }
}
