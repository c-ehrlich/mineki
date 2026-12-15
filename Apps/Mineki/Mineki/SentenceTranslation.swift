import SwiftUI
import Translation

struct TranslationSource: Hashable {
  let language: StudyLanguage
  let text: String

  init?(_ draft: CardDraft) {
    language = draft.language
    text = draft.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    guard language != .english, !text.isEmpty else { return nil }
  }

  var locale: Locale.Language { Locale.Language(identifier: language.tag.rawValue) }
  static let english = Locale.Language(identifier: "en")
}

extension CardDraft {
  var pendingTranslation: TranslationSource? {
    translation == nil ? TranslationSource(self) : nil
  }
}

@available(iOS 18, *)
extension TranslationSource {
  func translate(
    availability: LanguageAvailability.Status, download: Bool,
    using translate: (String) async throws -> String
  ) async -> Result<String, TranslationIssue> {
    switch availability {
    case .installed: break
    case .supported:
      // Only show Apple's download prompt after a tap.
      guard download else { return .failure(.needsDownload) }
    default: return .failure(.unavailable)
    }
    guard !Task.isCancelled else { return .failure(.failed) }
    do {
      let result = try await translate(text).trimmingCharacters(in: .whitespacesAndNewlines)
      return result.isEmpty ? .failure(.failed) : .success(result)
    } catch {
      return .failure(.failed)
    }
  }
}

enum TranslationIssue: Error {
  case needsDownload, unavailable, failed
}

enum TranslationStatus: Equatable {
  case automatic, requested
  case stopped(TranslationIssue)

  var running: Bool { self == .automatic || self == .requested }
}

/// Keep the session attached to the editor even if the sentence scrolls off screen.
@available(iOS 18, *)
struct SentenceTranslation: View {
  let source: TranslationSource
  @Binding var draft: CardDraft
  @Binding var status: TranslationStatus

  var body: some View {
    Color.clear
      .translationTask(source: source.locale, target: TranslationSource.english, action: run)
  }

  // Use the non-Sendable session entirely within the translation task.
  private nonisolated func run(_ session: TranslationSession) async {
    let download = await status == .requested
    let availability = await LanguageAvailability().status(
      from: source.locale, to: TranslationSource.english)
    let result = await source.translate(availability: availability, download: download) {
      try await session.translate($0).targetText
    }
    await finish(result)
  }

  private func finish(_ result: Result<String, TranslationIssue>) {
    guard !Task.isCancelled, draft.pendingTranslation == source else { return }
    switch result {
    case .failure(let issue): status = .stopped(issue)
    case .success(let text): draft.translation = text
    }
  }
}
