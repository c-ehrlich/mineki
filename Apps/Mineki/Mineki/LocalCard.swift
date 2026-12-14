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
  static func entries(for language: LanguageTag) -> [String: [String]] {
    switch language {
    case .thai:
      return [
        "มะม่วง": ["mango", "mango tree"], "กิน": ["to eat", "to consume"],
        "หวาน": ["sweet", "gentle, melodious"], "สวัสดี": ["hello", "goodbye"],
        "คิดถึง": ["to miss someone", "to think of"], "ข้าว": ["rice", "a meal"],
        "แมว": ["cat"], "น้ำ": ["water", "liquid"], "อร่อย": ["delicious"],
      ]
    case .japanese:
      return [
        "見る": ["to see", "to watch"], "猫": ["cat"], "食べる": ["to eat"],
        "見送る": ["to see someone off", "to postpone"],
      ]
    case .english:
      return [
        "drift": ["to move slowly", "a gradual change"], "mango": ["a tropical fruit"],
        "sweet": ["having a sugary taste", "kind or thoughtful"],
      ]
    default: return [:]
    }
  }

  func lookup(_ text: String, in profile: LanguageProfile) async throws -> [LookupEntry] {
    guard let meanings = Self.entries(for: profile.language)[text.lowercased()] else { return [] }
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
  var sentence = ""
  var selected: [String] = []
  var meaning = ""
  var photo: Data?
  var recording: Data?
  var wantsWordAudio = true

  var term: String { word.trimmingCharacters(in: .whitespacesAndNewlines) }
  var hasContent: Bool {
    !term.isEmpty || !sentence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || !meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || photo != nil || recording != nil
  }

  func definitions(using dictionary: any DictionaryLookup) async throws -> [String] {
    guard !term.isEmpty else { return [] }
    let profile = LanguageProfile(language: language.tag, dictionaryIDs: ["sample"])
    let entries = try await dictionary.lookup(term, in: profile)
    return entries.first?.definitions.map(\.text) ?? []
  }

  /// Full definitions for the list, including the dictionary that supplied
  /// each meaning.
  @MainActor
  func definitionOptions(using library: DictionaryLibrary) async throws -> [Definition] {
    guard !term.isEmpty else { return [] }
    return try await library.lookup(term, in: language).first?.definitions ?? []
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
  var sentence = ""
  var selected: [String] = []
  var meaning = ""
  @Attribute(.externalStorage) var photo: Data?
  @Attribute(.externalStorage) var recording: Data?

  var wantsWordAudio = true
  var wordAudioSources: [String]?
  enum AudioIssue: String, Codable { case noMatch, unsupported }
  var wordAudioIssue: AudioIssue?
  @Attribute(.externalStorage) var wordAudio: Data?
  var wordAudioFormat: String?

  init() {}

  var displayTitle: String {
    if !word.isEmpty { return word }
    return sentence.isEmpty ? "Untitled" : sentence
  }

  var wordAudioStatus: String {
    switch wordAudioIssue {
    case .noMatch: "No match"
    case .unsupported: "Needs MP3 or M4A"
    case nil: "Waiting for sync"
    }
  }

  var audioRequest: WordAudioRequest? {
    guard !isDraft, wordAudioFormat == nil, let sources = wordAudioSources,
      let language = StudyLanguage(rawValue: language)
    else { return nil }
    let profile = LanguageProfile(
      language: language.tag, dictionaryIDs: [], audioSourceIDs: sources)
    return profile.pronunciationQuery(for: Word(expression: word)).map(WordAudioRequest.automatic)
  }

  @MainActor
  func requestWordAudio(from sources: [String], in context: ModelContext) throws {
    guard !isDraft, wordAudioFormat == nil else { return }
    wantsWordAudio = !sources.isEmpty
    wordAudioSources = sources.isEmpty ? nil : sources
    wordAudioIssue = nil
    do { try context.save() } catch {
      context.rollback()
      throw error
    }
  }

  var content: CardDraft {
    CardDraft(
      language: StudyLanguage(rawValue: language) ?? .thai, word: word, sentence: sentence,
      selected: selected, meaning: meaning, photo: photo, recording: recording,
      wantsWordAudio: wantsWordAudio)
  }

  @MainActor
  static func save(
    _ draft: CardDraft, finishing: Bool, replacing previous: LocalCard?,
    sources: [String] = [], in context: ModelContext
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
    card.sentence = draft.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    card.selected = draft.selected
    card.meaning = draft.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
    card.photo = draft.photo
    card.recording = draft.recording
    card.wantsWordAudio = draft.wantsWordAudio
    card.wordAudioSources = finishing && draft.wantsWordAudio && !sources.isEmpty ? sources : nil
    do { try context.save() } catch {
      context.rollback()
      throw error
    }
  }
}
