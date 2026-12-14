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
  public var templates: [String: String]

  public init(
    id: UUID = UUID(), name: String, language: LanguageTag, deck: String,
    noteType: String, templates: [String: String]
  ) {
    self.id = id
    self.name = name
    self.language = language
    self.deck = deck
    self.noteType = noteType
    self.templates = templates
  }

  public init(
    id: UUID = UUID(), name: String, language: LanguageTag, deck: String,
    noteType: String, expression: String, definition: String, reading: String? = nil,
    pronunciation: String? = nil, recording: String? = nil, photo: String? = nil
  ) {
    self.init(
      id: id, name: name, language: language, deck: deck, noteType: noteType, templates: [:])
    let mappings: [(String?, FieldTemplate.Token)] = [
      (expression, .word), (definition, .definition), (reading, .reading),
      (pronunciation, .wordAudio), (recording, .sentenceAudio), (photo, .photo),
    ]
    for (field, token) in mappings {
      guard let field else { continue }
      templates[field] = [templates[field], token.marker].compactMap { $0 }.joined(separator: "\n")
    }
  }

  /// Upgrade the original one-destination-per-part presets, preserving media opt-ins.
  public init(from decoder: Decoder) throws {
    let data = try decoder.container(keyedBy: CodingKeys.self)
    let id = try data.decode(UUID.self, forKey: .id)
    let name = try data.decode(String.self, forKey: .name)
    let language = try data.decode(LanguageTag.self, forKey: .language)
    let deck = try data.decode(String.self, forKey: .deck)
    let noteType = try data.decode(String.self, forKey: .noteType)
    if let templates = try data.decodeIfPresent([String: String].self, forKey: .templates) {
      self.init(
        id: id, name: name, language: language, deck: deck, noteType: noteType, templates: templates
      )
    } else {
      struct Legacy: Decodable {
        let expression, definition: String
        let reading, pronunciation, recording, photo: String?
      }
      let old = try Legacy(from: decoder)
      self.init(
        id: id, name: name, language: language, deck: deck, noteType: noteType,
        expression: old.expression, definition: old.definition, reading: old.reading,
        pronunciation: old.pronunciation, recording: old.recording, photo: old.photo)
    }
  }

  public func compiled(in catalog: AnkiCatalog) throws -> [String: FieldTemplate] {
    let active = templates.filter {
      !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    try catalog.validate(deck: deck, noteType: noteType, fields: Array(active.keys))
    if let first = catalog.noteTypes[noteType]?.fields.first, active[first] == nil {
      throw FieldTemplate.Failure.emptyFirstField(first)
    }
    var result: [String: FieldTemplate] = [:]
    for (field, source) in active {
      result[field] = try FieldTemplate(source, field: field)
    }
    return result
  }

  public func destinations(for token: FieldTemplate.Token) -> [String] {
    templates.compactMap { field, source in
      (try? FieldTemplate(source, field: field).contains(token)) == true ? field : nil
    }.sorted()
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
