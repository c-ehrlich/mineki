import Dictionaries
import Foundation
import MinekiCore

public struct NoteComposer: Sendable {
  public enum ConfigurationError: Error { case overlappingFields, noRecordingField }

  public let expressionField: String
  public let readingField: String?
  public let definitionField: String

  public init(expressionField: String, readingField: String? = nil, definitionField: String) throws
  {
    let fields = [expressionField, readingField, definitionField].compactMap { $0 }
    guard Set(fields).count == fields.count else {
      throw ConfigurationError.overlappingFields
    }
    self.expressionField = expressionField
    self.readingField = readingField
    self.definitionField = definitionField
  }

  /// Omit the selection for the first definition, or pass an explicit selection in display order.
  public func draft(
    for entry: LookupEntry, selecting selection: [Definition]? = nil,
    deck: String, noteType: String, automaticAudioField: String? = nil
  ) -> NoteDraft {
    let definitions = selection ?? Array(entry.definitions.prefix(1))
    var fields = [
      expressionField: Self.escape(entry.word.expression),
      definitionField: definitions.map(\.html).joined(separator: "<br>"),
    ]
    if let readingField, let reading = entry.word.reading {
      fields[readingField] = Self.escape(reading)
    }
    var draft = NoteDraft(
      language: entry.profile.language, deck: deck, noteType: noteType, fields: fields)
    if let field = automaticAudioField,
      let query = entry.profile.pronunciationQuery(for: entry.word)
    {
      draft.attachments.append(AudioAttachment(field: field, audio: .pending(.automatic(query))))
    }
    return draft
  }

  public static func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
  }
}

extension NoteComposer {
  /// Use the last complete catalog even when the laptop is unavailable.
  public static func draft(
    for entry: LookupEntry, selecting selection: [Definition]? = nil,
    preset: MiningPreset, catalog: AnkiCatalog, recording: AudioFile? = nil
  ) throws -> NoteDraft {
    guard entry.profile.language == preset.language else {
      throw AnkiCatalog.MappingError.wrongLanguage
    }
    let fields = [
      preset.expression, preset.definition, preset.reading, preset.pronunciation, preset.recording,
      preset.photo,
    ]
    try catalog.validate(
      deck: preset.deck, noteType: preset.noteType, fields: fields.compactMap { $0 })
    let composer = try NoteComposer(
      expressionField: preset.expression, readingField: preset.reading,
      definitionField: preset.definition)
    var draft = composer.draft(
      for: entry, selecting: selection, deck: preset.deck,
      noteType: preset.noteType, automaticAudioField: preset.pronunciation)
    if let recording {
      guard let field = preset.recording else { throw ConfigurationError.noRecordingField }
      draft.attachments.append(AudioAttachment(field: field, audio: .local(recording)))
    }
    return draft
  }
}
