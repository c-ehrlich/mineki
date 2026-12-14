import Foundation

public struct Word: Codable, Equatable, Sendable {
  public let expression: String
  public let reading: String?

  public init(expression: String, reading: String? = nil) {
    self.expression = expression
    self.reading = reading
  }
}

/// A durable file in the shared media directory. Never persist sandbox URLs.
public struct AudioFile: Codable, Hashable, Sendable {
  public enum Format: String, Codable, Sendable { case mp3, m4a }

  public let id: UUID
  public let format: Format
  public var filename: String { "mineki_\(id.uuidString.lowercased()).\(format.rawValue)" }

  public init(id: UUID = UUID(), format: Format) {
    self.id = id
    self.format = format
  }
}

/// Keep an explicit pronunciation choice even if its download has to wait.
public enum WordAudioRequest: Codable, Equatable, Sendable {
  case automatic(PronunciationQuery)
  case selected(source: String, key: String)
}

public struct AudioAttachment: Codable, Equatable, Sendable {
  public enum Audio: Codable, Equatable, Sendable {
    case local(AudioFile)
    case pending(WordAudioRequest)
  }

  public let field: String
  public let audio: Audio
  public let slot: FieldTemplate.Token?

  public init(field: String, audio: Audio, slot: FieldTemplate.Token? = nil) {
    self.slot = slot
    self.field = field
    self.audio = audio
  }
}

/// The editor produces one downsampled JPEG per capture.
public struct PhotoAttachment: Codable, Equatable, Sendable {
  public let field: String
  public let id: UUID
  public var file: MediaFile { .photo(id) }

  public init(field: String, id: UUID) {
    self.field = field
    self.id = id
  }
}

/// Editable HTML fields and media, independent of any installed dictionary.
public struct NoteDraft: Codable, Equatable, Sendable {
  public let language: LanguageTag
  public var deck: String
  public var noteType: String
  public var fields: [String: String]
  public var tags: [String]
  public var attachments: [AudioAttachment]
  public var photo: PhotoAttachment?
  /// Fields containing media keep their ordered parts until pronunciation resolves.
  public var mediaFields: [String: FieldTemplate]?

  public func renderedFields(media: [FieldTemplate.Token: String] = [:]) -> [String: String] {
    var result = fields
    if let mediaFields {
      for (name, layout) in mediaFields { result[name] = layout.render(media) }
    }
    return result
  }

  public var localMedia: [MediaFile] {
    var files: [MediaFile] = attachments.compactMap {
      if case .local(let file) = $0.audio { return .audio(file) }
      return nil
    }
    if let photo { files.append(photo.file) }
    return files
  }

  public init(
    language: LanguageTag, deck: String, noteType: String, fields: [String: String],
    tags: [String] = [], attachments: [AudioAttachment] = []
  ) {
    self.language = language
    self.deck = deck
    self.noteType = noteType
    self.fields = fields
    self.tags = tags
    self.attachments = attachments
  }
}

public struct CapturedNote: Identifiable, Codable, Equatable, Sendable {
  public let id: UUID
  public let capturedAt: Date
  public let captureDay: String
  public var draft: NoteDraft

  public init(
    id: UUID = UUID(), capturedAt: Date = .now, timeZone: TimeZone = .current, draft: NoteDraft
  ) {
    self.id = id
    self.capturedAt = capturedAt
    self.captureDay = capturedAt.formatted(
      Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
    self.draft = draft
  }

  public var deliveryTag: String { "mineki_\(id.uuidString.lowercased())" }

  public var needsWordAudio: Bool {
    draft.attachments.contains { if case .pending = $0.audio { true } else { false } }
  }
}
