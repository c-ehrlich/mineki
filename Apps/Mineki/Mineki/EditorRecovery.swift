import Foundation
import SwiftData

/// One private checkpoint for the open editor. Edits to a Library draft must
/// remain reversible until the user chooses Finish Later or Add Card.
@Model
final class EditorRecovery {
  var original: LocalCard?
  var language = ""
  var word = ""
  var sentence = ""
  var translation: String?
  var meaning = ""
  var selection: Data?
  var wantsWordAudio = true
  @Attribute(.externalStorage) var photo: Data?
  @Attribute(.externalStorage) var recording: Data?
  @Attribute(.externalStorage) var pronunciation: Data?

  @Attribute(.externalStorage) var download: Data?

  init() {}

  @MainActor
  static func current(in context: ModelContext) throws -> EditorRecovery? {
    try context.fetch(FetchDescriptor<EditorRecovery>()).first
  }

  func draft() throws -> CardDraft {
    let lines = try selection.map { try JSONDecoder().decode([MeaningLine].self, from: $0) }
    return CardDraft(
      language: StudyLanguage(rawValue: language) ?? .thai, word: word, sentence: sentence,
      translation: translation, choices: DefinitionChoices(saved: lines), meaning: meaning,
      photo: photo,
      recording: recording, pronunciation: pronunciation,
      download: download.flatMap { try? JSONDecoder().decode(DownloadedWord.self, from: $0) },
      wantsWordAudio: wantsWordAudio)
  }

  @MainActor
  static func write(_ draft: CardDraft, original: LocalCard?, in context: ModelContext) throws {
    let existing = try current(in: context)
    guard draft.hasContent else {
      if let existing { try existing.discard(in: context) }
      return
    }
    let lines = try draft.choices.selection.map { try JSONEncoder().encode($0) }
    let row = existing ?? EditorRecovery()
    if existing == nil { context.insert(row) }
    row.original = original
    row.language = draft.language.rawValue
    row.word = draft.word
    row.sentence = draft.sentence
    row.translation = draft.translation
    row.meaning = draft.meaning
    row.selection = lines
    row.wantsWordAudio = draft.wantsWordAudio
    // Don't rewrite large external blobs when typing or checking definitions.
    if row.photo != draft.photo { row.photo = draft.photo }
    if row.recording != draft.recording { row.recording = draft.recording }
    if row.pronunciation != draft.pronunciation { row.pronunciation = draft.pronunciation }
    let clip = try draft.download.map { try JSONEncoder().encode($0) }
    if row.download != clip { row.download = clip }
    try commit(context)
  }

  @MainActor
  func discard(in context: ModelContext) throws {
    context.delete(self)
    try Self.commit(context)
  }

  @MainActor
  private static func commit(_ context: ModelContext) throws {
    do { try context.save() } catch {
      context.rollback()
      throw error
    }
  }
}
