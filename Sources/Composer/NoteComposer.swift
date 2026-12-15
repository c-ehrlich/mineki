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

  /// Default to all lines of the first entry. An explicit selection can be empty.
  public func draft(
    for entry: LookupEntry, selecting selection: [Definition]? = nil,
    deck: String, noteType: String, automaticAudioField: String? = nil
  ) -> NoteDraft {
    let definitions = selection ?? entry.definitionGroups.first ?? []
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
    FieldTemplate.escape(text)
  }
}

extension NoteComposer {
  /// Compose from the cached catalog. No live preset lookup is needed during delivery.
  public static func draft(
    for entry: LookupEntry, selecting selection: [Definition]? = nil,
    preset: MiningPreset, catalog: AnkiCatalog, sentence: String = "", translation: String = "",
    recording: AudioFile? = nil, photo: UUID? = nil, pronunciation: AudioFile? = nil
  ) throws -> NoteDraft {
    guard entry.profile.language == preset.language else {
      throw AnkiCatalog.MappingError.wrongLanguage
    }
    let layouts = try preset.compiled(in: catalog)
    let order = catalog.noteTypes[preset.noteType]?.fields ?? []
    func destination(_ token: FieldTemplate.Token) -> String? {
      order.first { layouts[$0]?.contains(token) == true }
    }
    var draft = NoteDraft(
      language: preset.language, deck: preset.deck, noteType: preset.noteType, fields: [:])
    if let field = destination(.wordAudio) {
      if let pronunciation {
        draft.attachments.append(
          AudioAttachment(field: field, audio: .local(pronunciation), slot: .wordAudio))
      } else if let query = entry.profile.pronunciationQuery(for: entry.word) {
        draft.attachments.append(
          AudioAttachment(field: field, audio: .pending(.automatic(query)), slot: .wordAudio))
      }
    }
    if let recording {
      guard let field = destination(.sentenceAudio) else {
        throw ConfigurationError.noRecordingField
      }
      draft.attachments.append(
        AudioAttachment(field: field, audio: .local(recording), slot: .sentenceAudio))
    }
    if let photo, let field = destination(.photo) {
      draft.photo = PhotoAttachment(field: field, id: photo)
    }

    let definitions = selection ?? entry.definitionGroups.first ?? []
    func plainText(_ value: String) -> String {
      escape(value).split(whereSeparator: \.isNewline).joined(separator: "<br>")
    }
    let text: [FieldTemplate.Token: String] = [
      .word: escape(entry.word.expression),
      .reading: escape(entry.word.reading ?? ""),
      .definition: definitions.map(\.html).joined(separator: "<br>"),
      .sentence: plainText(sentence),
      .translation: plainText(translation),
    ]
    var deferred: [String: FieldTemplate] = [:]
    for (field, layout) in layouts {
      let frozen = layout.filling(text)
      if draft.attachments.contains(where: { $0.slot.map(frozen.contains) == true })
        || (draft.photo != nil && frozen.contains(.photo))
      {
        deferred[field] = frozen
      } else {
        draft.fields[field] = frozen.render()
      }
    }
    draft.mediaFields = deferred.isEmpty ? nil : deferred
    if let first = order.first, draft.fields[first] == "" {
      throw FieldTemplate.Failure.emptyFirstField(first)
    }
    return draft
  }
}
