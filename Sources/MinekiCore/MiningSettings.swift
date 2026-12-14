import Foundation

/// An atomic snapshot of the desktop collection's destinations, shared with the extension.
public struct AnkiCatalog: Codable, Equatable, Sendable {
  public struct NoteType: Codable, Equatable, Sendable {
    public let id: Int64
    /// In Anki order. The first field participates in duplicate detection.
    public let fields: [String]

    public init(id: Int64, fields: [String]) {
      self.id = id
      self.fields = fields
    }
  }

  public let decks: [String: Int64]
  public let noteTypes: [String: NoteType]

  public init(decks: [String: Int64], noteTypes: [String: NoteType]) {
    self.decks = decks
    self.noteTypes = noteTypes
  }

  public enum MappingError: LocalizedError, Equatable {
    case missingDeck(String)
    case missingNoteType(String)
    case missingField(String)
    case wrongLanguage

    public var errorDescription: String? {
      switch self {
      case .missingDeck(let name): "Missing Anki deck: \(name)"
      case .missingNoteType(let name): "Missing Anki note type: \(name)"
      case .missingField(let name): "Missing Anki field: \(name)"
      case .wrongLanguage: "The preset belongs to another language."
      }
    }
  }

  public func validate(deck: String, noteType: String, fields: [String]) throws {
    guard decks[deck] != nil else { throw MappingError.missingDeck(deck) }
    guard let model = noteTypes[noteType] else { throw MappingError.missingNoteType(noteType) }
    for field in fields where !model.fields.contains(field) {
      throw MappingError.missingField(field)
    }
  }
}

/// Multiple presets can use the same language resources with different destinations.
public struct MiningPreset: Codable, Identifiable, Equatable, Sendable {
  public let id: UUID
  public var name: String
  public var language: LanguageTag
  public var deck: String
  public var noteType: String
  public var expression: String
  public var definition: String
  public var reading: String?
  public var pronunciation: String?
  public var recording: String?
  public var photo: String?

  public init(
    id: UUID = UUID(), name: String, language: LanguageTag, deck: String,
    noteType: String, expression: String, definition: String, reading: String? = nil,
    pronunciation: String? = nil, recording: String? = nil, photo: String? = nil
  ) {
    self.id = id
    self.name = name
    self.language = language
    self.deck = deck
    self.noteType = noteType
    self.expression = expression
    self.definition = definition
    self.reading = reading
    self.pronunciation = pronunciation
    self.recording = recording
    self.photo = photo
  }
}

public struct MiningSettings: Codable, Equatable, Sendable {
  public var profiles: [LanguageProfile]
  public var presets: [MiningPreset]
  /// A language with no active preset stays local. Older settings decode with no opt-ins.
  public var activePresetIDs: [String: UUID]?

  public init(profiles: [LanguageProfile] = [], presets: [MiningPreset] = []) {
    self.profiles = profiles
    self.presets = presets
  }
}
