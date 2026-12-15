import Dictionaries
import Foundation
import MinekiCore
import SwiftData
import WordAudio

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
  var language: StudyLanguage = .thai {
    didSet { if language != oldValue { translation = nil } }
  }
  var word = ""
  var sentence = "" {
    didSet {
      if sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        != oldValue.trimmingCharacters(in: .whitespacesAndNewlines)
      {
        translation = nil
      }
    }
  }
  /// Nil allows automatic translation. An empty string means the user cleared it.
  var translation: String?
  var choices = DefinitionChoices()
  var selected: [String] {
    get {
      var seen = Set<String>()
      return choices.checked.map(\.text).filter { seen.insert($0).inserted }
    }
    set { choices = DefinitionChoices(saved: newValue.map(MeaningLine.saved)) }
  }
  var meaning = ""
  var photo: Data?
  var recording: Data?
  var pronunciation: Data?
  var download: DownloadedWord?
  var wantsWordAudio = true

  func downloadedWord(from sources: [String]) -> DownloadedWord? {
    guard let download, download.request == audioRequest(from: sources) else { return nil }
    return download
  }

  var term: String { word.trimmingCharacters(in: .whitespacesAndNewlines) }
  /// The search text stays editable. The first checked entry determines the
  /// card, or the top match if the user only wants a custom definition.
  var minedWord: Word {
    let match = choices.checked.first(where: { !$0.word.isEmpty }) ?? choices.groups.first?.first
    guard let match, !match.word.isEmpty else { return Word(expression: term) }
    return Word(expression: match.word, reading: match.reading)
  }

  /// The lookup a finished card would make with these sources.
  func audioRequest(from sources: [String]) -> WordAudioRequest? {
    guard !term.isEmpty, pronunciation == nil, wantsWordAudio else { return nil }
    let profile = LanguageProfile(
      language: language.tag, dictionaryIDs: [], audioSourceIDs: sources)
    return profile.pronunciationQuery(for: minedWord).map(WordAudioRequest.automatic)
  }

  var hasContent: Bool {
    !term.isEmpty || !sentence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || !meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || photo != nil || recording != nil || pronunciation != nil
  }

  func entries(using dictionary: any DictionaryLookup) async throws -> [LookupEntry] {
    guard !term.isEmpty else { return [] }
    let profile = LanguageProfile(language: language.tag, dictionaryIDs: ["sample"])
    return try await dictionary.lookup(term, in: profile)
  }

  /// Keep manually entered context and media when the lookup changes.
  mutating func changeLookup(word: String, language: StudyLanguage) {
    if term != word.trimmingCharacters(in: .whitespacesAndNewlines) || self.language != language {
      choices = DefinitionChoices()
    }
    self.language = language
    self.word = word
  }
}

/// The Library keeps the destination selected when a card enters the queue.
@Model
final class LocalCard {
  var mobileID: UUID?
  var mobileDestination: Data?
  var mobileAttempt: UUID?
  var mobileAdded = false
  var mobileDuplicate = false
  // Retain previous delivery records for store compatibility and to prevent replay.
  var pendingExport: Data?
  var ankiID: UUID?
  var ankiAudioField: String?
  var updatedAt = Date()
  var isDraft = true
  var language = StudyLanguage.thai.rawValue
  var word = ""
  var reading: String?
  var sentence = ""
  var translation: String?
  var selected: [String] = []
  var selectedLines: Data?
  var meaning = ""
  @Attribute(.externalStorage) var photo: Data?
  @Attribute(.externalStorage) var recording: Data?

  var wantsWordAudio = true
  var wordAudioSources: [String]?
  enum AudioIssue: String, Codable { case noMatch, unsupported }
  var wordAudioIssue: AudioIssue?
  @Attribute(.externalStorage) var wordAudio: Data?
  var wordAudioFormat: String?
  var draftAudioRequest: Data?
  @Transient var audioCapture: Task<Void, Never>?

  init() {}

  var displayTitle: String {
    if !word.isEmpty { return word }
    return sentence.isEmpty ? "Untitled" : sentence
  }

  var wordAudioStatus: String {
    if audioRequest != nil && cloudRequest == nil { return "Choose new sources" }
    return switch wordAudioIssue {
    case .noMatch: "No match"
    case .unsupported: "Needs MP3 or M4A"
    case nil: "Waiting for sync"
    }
  }

  // Old source IDs are scoped to another collection. Never forward them to Cloud Audio.
  var cloudRequest: WordAudioRequest? {
    guard let request = audioRequest, CloudAudio.handles(request) else { return nil }
    return request
  }

  var audioRequest: WordAudioRequest? {
    guard !isDraft, wordAudioFormat == nil, let sources = wordAudioSources,
      let language = StudyLanguage(rawValue: language)
    else { return nil }
    let profile = LanguageProfile(
      language: language.tag, dictionaryIDs: [], audioSourceIDs: sources)
    let headword = Word(expression: word, reading: reading)
    return profile.pronunciationQuery(for: headword).map(WordAudioRequest.automatic)
  }

  @MainActor
  func requestWordAudio(from sources: [String], in context: ModelContext) throws {
    guard !isDraft, wordAudioFormat == nil else { return }
    audioCapture?.cancel()
    audioCapture = nil
    wantsWordAudio = !sources.isEmpty
    wordAudioSources = sources.isEmpty ? nil : sources
    wordAudioIssue = nil
    do { try context.save() } catch {
      context.rollback()
      throw error
    }
  }

  var content: CardDraft {
    let lines = selectedLines.flatMap { try? JSONDecoder().decode([MeaningLine].self, from: $0) }
    let legacy = word.isEmpty && selected.isEmpty ? nil : selected.map(MeaningLine.saved)
    var draft = CardDraft(
      language: StudyLanguage(rawValue: language) ?? .thai, word: word, sentence: sentence,
      translation: translation, choices: DefinitionChoices(saved: lines ?? legacy),
      meaning: meaning, photo: photo,
      recording: recording, pronunciation: isDraft && draftAudioRequest == nil ? wordAudio : nil,
      wantsWordAudio: wantsWordAudio)
    if isDraft, let draftAudioRequest, let wordAudio,
      let format = wordAudioFormat.flatMap(AudioFile.Format.init(rawValue:)),
      let request = try? JSONDecoder().decode(WordAudioRequest.self, from: draftAudioRequest)
    {
      draft.download = DownloadedWord(request: request, data: wordAudio, format: format)
    }
    return draft
  }

  @MainActor
  @discardableResult
  static func save(
    _ draft: CardDraft, finishing: Bool, replacing previous: LocalCard?,
    sources: [String] = [], mobile: MobileDestination? = nil,
    clearing recovery: EditorRecovery? = nil,
    in context: ModelContext
  ) throws -> LocalCard {
    guard draft.hasContent, !finishing || !draft.term.isEmpty else {
      throw CocoaError(.validationMissingMandatoryProperty)
    }
    guard previous == nil || previous?.isDraft == true, previous?.mobileID == nil,
      previous?.pendingExport == nil, previous?.ankiID == nil
    else {
      throw MobileFailure.route
    }
    let destination = try finishing ? mobile.map { try JSONEncoder().encode($0) } : nil
    let lines = try draft.choices.selection.map { try JSONEncoder().encode($0) }
    let clip = draft.downloadedWord(from: sources)
    let draftRequest = try finishing ? nil : clip.map { try JSONEncoder().encode($0.request) }
    let card = previous ?? LocalCard()
    if previous == nil { context.insert(card) }
    // Commit the saved card and retirement of the checkpoint atomically.
    if let recovery { context.delete(recovery) }
    card.updatedAt = Date()
    card.isDraft = !finishing
    if let destination {
      card.mobileID = UUID()
      card.mobileDestination = destination
    }
    card.language = draft.language.rawValue
    let word = finishing ? draft.minedWord : Word(expression: draft.term)
    card.word = word.expression
    card.reading = word.reading
    card.sentence = draft.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    card.translation = draft.translation?.trimmingCharacters(in: .whitespacesAndNewlines)
    card.selected = draft.selected
    card.selectedLines = lines
    card.meaning = draft.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
    card.photo = draft.photo
    card.recording = draft.recording
    card.wordAudio = draft.pronunciation ?? clip?.data
    card.wordAudioFormat = draft.pronunciation == nil ? clip?.format.rawValue : "m4a"
    card.draftAudioRequest = draftRequest
    card.wordAudioIssue = nil
    card.wantsWordAudio = draft.wantsWordAudio
    card.wordAudioSources =
      finishing && card.wordAudio == nil && draft.wantsWordAudio && !sources.isEmpty
      ? sources : nil
    do { try context.save() } catch {
      context.rollback()
      throw error
    }
    return card
  }
}
