import Dictionaries
import Foundation
import MinekiCore
import SwiftData

enum StudyLanguage: String, CaseIterable, Codable {
  case thai = "Thai"
  case japanese = "Japanese"
  case english = "English"

  var tag: LanguageTag {
    switch self {
    case .thai: .thai
    case .japanese: .japanese
    case .english: .english
    }
  }

  var examples: [String] {
    switch self {
    case .thai: ["มะม่วง", "กิน", "หวาน"]
    case .japanese: ["見る", "猫", "食べる"]
    case .english: ["drift", "sweet", "mango"]
    }
  }
}

/// Only plain text fixtures. Rich dictionary HTML needs a renderer before it can be displayed.
struct SampleDictionary: DictionaryLookup {
  func lookup(_ text: String, in profile: LanguageProfile) async throws -> [LookupEntry] {
    let entries: [String: [String]]
    switch profile.language {
    case .thai:
      entries = [
        "มะม่วง": ["mango", "mango tree"], "กิน": ["to eat", "to consume"],
        "หวาน": ["sweet", "gentle, melodious"], "สวัสดี": ["hello", "goodbye"],
        "คิดถึง": ["to miss someone", "to think of"], "ข้าว": ["rice", "a meal"],
        "แมว": ["cat"], "น้ำ": ["water", "liquid"], "อร่อย": ["delicious"],
      ]
    case .japanese:
      entries = [
        "見る": ["to see", "to watch"], "猫": ["cat"], "食べる": ["to eat"],
        "見送る": ["to see someone off", "to postpone"],
      ]
    case .english:
      entries = [
        "drift": ["to move slowly", "a gradual change"], "mango": ["a tropical fruit"],
        "sweet": ["having a sugary taste", "kind or thoughtful"],
      ]
    default: return []
    }
    guard let meanings = entries[text.lowercased()] else { return [] }
    return [
      LookupEntry(
        profile: profile, word: Word(expression: text),
        definitions: meanings.map { Definition(dictionary: "Sample dictionary", html: $0) }
      )
    ]
  }
}

struct CardDraft: Equatable {
  var language: StudyLanguage = .thai
  var word = ""
  var selected: [String] = []
  var meaning = ""
  var photo: Data?
  var recording: Data?

  var term: String { word.trimmingCharacters(in: .whitespacesAndNewlines) }
  var hasContent: Bool {
    !term.isEmpty || !meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || photo != nil || recording != nil
  }

  func definitions(using dictionary: any DictionaryLookup) async throws -> [String] {
    guard !term.isEmpty else { return [] }
    let profile = LanguageProfile(language: language.tag, dictionaryIDs: ["sample"])
    let entries = try await dictionary.lookup(term, in: profile)
    return entries.first?.definitions.map(\.html) ?? []
  }

  /// Keep manually entered context and media when the lookup changes.
  mutating func changeLookup(word: String, language: StudyLanguage) {
    if term != word.trimmingCharacters(in: .whitespacesAndNewlines) || self.language != language {
      selected.removeAll()
    }
    self.language = language
    self.word = word
  }
}

/// Captures stay in the device library, isolated from Anki and the delivery worker.
@Model
final class LocalCard {
  var updatedAt = Date()
  var isDraft = true
  var language = StudyLanguage.thai.rawValue
  var word = ""
  var selected: [String] = []
  var meaning = ""
  @Attribute(.externalStorage) var photo: Data?
  @Attribute(.externalStorage) var recording: Data?

  init() {}

  var content: CardDraft {
    CardDraft(
      language: StudyLanguage(rawValue: language) ?? .thai, word: word,
      selected: selected, meaning: meaning, photo: photo, recording: recording)
  }

  @MainActor
  static func save(
    _ draft: CardDraft, finishing: Bool, replacing previous: LocalCard?,
    in context: ModelContext
  ) throws {
    guard draft.hasContent, !finishing || !draft.term.isEmpty else {
      throw CocoaError(.validationMissingMandatoryProperty)
    }
    let card = previous ?? LocalCard()
    if previous == nil { context.insert(card) }
    card.updatedAt = Date()
    card.isDraft = !finishing
    card.language = draft.language.rawValue
    card.word = draft.term
    card.selected = draft.selected
    card.meaning = draft.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
    card.photo = draft.photo
    card.recording = draft.recording
    do { try context.save() } catch {
      context.rollback()
      throw error
    }
  }
}
