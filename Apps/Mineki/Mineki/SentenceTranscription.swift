import Foundation
import Speech

enum SentenceTranscription {
  enum Failure: LocalizedError {
    case unavailable(StudyLanguage)
    case permission, noSpeech

    var errorDescription: String? {
      switch self {
      case .unavailable(let language):
        "On-device transcription for \(language.rawValue) is unavailable on this iPhone. You can type the sentence instead."
      case .permission:
        "Allow Speech Recognition for Mineki in Settings, or type the sentence."
      case .noSpeech:
        "Couldn’t make out the sentence. Try another recording or type it below."
      }
    }
  }

  static func locale(for language: StudyLanguage) -> Locale {
    switch language {
    case .thai: Locale(identifier: "th-TH")
    case .japanese: Locale(identifier: "ja-JP")
    case .english: Locale(identifier: "en-US")
    }
  }

  static func request(for file: URL) -> SFSpeechURLRecognitionRequest {
    let request = SFSpeechURLRecognitionRequest(url: file)
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = false
    return request
  }

  static func transcribe(_ recording: Data, language: StudyLanguage) async throws -> String {
    guard let recognizer = SFSpeechRecognizer(locale: locale(for: language)),
      recognizer.supportsOnDeviceRecognition
    else { throw Failure.unavailable(language) }
    let authorized = await withCheckedContinuation { continuation in
      SFSpeechRecognizer.requestAuthorization { status in
        continuation.resume(returning: status == .authorized)
      }
    }
    try Task.checkCancellation()
    guard authorized else { throw Failure.permission }
    guard recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
      throw Failure.unavailable(language)
    }

    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
    defer { try? FileManager.default.removeItem(at: file) }
    try recording.write(to: file, options: .completeFileProtection)
    let (results, continuation) = AsyncStream<String>.makeStream()
    let task = recognizer.recognitionTask(with: request(for: file)) { result, error in
      if let result, result.isFinal {
        continuation.yield(result.bestTranscription.formattedString)
        continuation.finish()
      } else if error != nil {
        continuation.finish()
      }
    }
    defer { task.cancel() }
    for await text in results {
      try Task.checkCancellation()
      let sentence = text.trimmingCharacters(in: .whitespacesAndNewlines)
      if !sentence.isEmpty { return sentence }
    }
    try Task.checkCancellation()
    throw Failure.noSpeech
  }
}
