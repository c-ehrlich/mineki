import Dictionaries
import Foundation
import Speech
import SwiftData
import Testing

@testable import Mineki

struct SentenceTests {
  @available(iOS 18, *)
  @Test func installedLanguagesTranslateWithoutPromptingAndDownloadsRequireATap() async throws {
    let source = try #require(TranslationSource(CardDraft(language: .japanese, sentence: "猫だ。")))
    func translate(_ text: String) -> String {
      #expect(text == "猫だ。")
      return "  It's a cat.\n"
    }
    let installed = await source.translate(
      availability: .installed, download: false, using: translate)
    #expect(installed == .success("It's a cat."))
    let missing = await source.translate(availability: .supported, download: false) { _ in
      Issue.record("Automatic translation must not start a download")
      return ""
    }
    #expect(missing == .failure(.needsDownload))
    let requested = await source.translate(
      availability: .supported, download: true, using: translate)
    #expect(requested == installed)
    let unavailable = await source.translate(
      availability: .unsupported, download: true, using: translate)
    #expect(unavailable == .failure(.unavailable))
    let failure = await source.translate(availability: .installed, download: false) { _ in
      throw CancellationError()
    }
    #expect(failure == .failure(.failed))
    let blank = await source.translate(availability: .installed, download: false) { _ in " " }
    #expect(blank == .failure(.failed))
  }

  @Test func translationFollowsTheSentenceAndStudyLanguage() throws {
    #expect(TranslationSource(CardDraft(language: .english, sentence: "Hello")) == nil)
    #expect(TranslationSource(CardDraft(sentence: "  \n")) == nil)
    var draft = CardDraft(sentence: "  แมวหลับ  ")
    let thai = try #require(TranslationSource(draft))
    #expect(thai.locale.languageCode?.identifier == "th")
    #expect(thai.text == "แมวหลับ")
    draft.translation = "The cat sleeps."
    draft.applySentence("แมวหลับ", selection: nil)
    draft.changeLookup(word: "แมว", language: .thai)
    #expect(draft.translation == "The cat sleeps.")

    draft.changeLookup(word: "猫", language: .japanese)
    #expect(draft.translation == nil)
    #expect(draft.pendingTranslation != thai)
    draft.applySentence("猫が寝ている。", selection: nil)
    let japanese = try #require(TranslationSource(draft))
    #expect(japanese.locale.languageCode?.identifier == "ja")
    draft.translation = "The cat is sleeping."
    #expect(draft.pendingTranslation == nil)
    draft.translation = ""
    #expect(draft.pendingTranslation == nil)
    draft.applySentence("猫が起きた。", selection: nil)
    #expect(draft.pendingTranslation != japanese)
    #expect(draft.translation == nil)
  }

  @MainActor @Test func thaiSuggestionsPreserveSentenceOrderAndMissingSpaces() async throws {
    let library = try sampleLibrary()
    let words = await SentenceWord.suggestions(
      in: "🥭มะม่วงลูกนี้หวานอร่อยมาก มะม่วง", language: .thai, dictionaries: library)
    #expect(words.compactMap(\.meaning) == ["mango", "sweet", "delicious"])
    #expect(words.filter { $0.word == "มะม่วง" }.count == 1)
    let alternate = await SentenceWord.suggestions(
      in: "น้\u{0e4d}\u{0e32}", language: .thai, dictionaries: library)
    #expect(alternate.contains { $0.word == "น้ำ" && $0.meaning == "water" })
  }

  @MainActor @Test func suggestionsIncludeUnlistedWordsAndRespectStudyLanguage() async throws {
    let library = try sampleLibrary()
    let english = await SentenceWord.suggestions(
      in: "Sweet, sweet mango! Please.", language: .english, dictionaries: library)
    #expect(english.map(\.word) == ["Sweet", "mango", "Please"])
    #expect(english.first?.meaning == "having a sugary taste")
    #expect(english.last?.meaning == nil)
    let japanese = await SentenceWord.suggestions(
      in: "猫が食べる。", language: .japanese, dictionaries: library)
    #expect(japanese.compactMap(\.meaning) == ["cat", "to eat"])
    let empty = await SentenceWord.suggestions(
      in: " … ", language: .thai, dictionaries: library)
    #expect(empty.isEmpty)
  }

  @MainActor @Test func sentenceCanStartADraftAndSurvivesWordChanges() throws {
    let container = try ModelContainer(
      for: LocalCard.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = container.mainContext
    #expect(!CardDraft(sentence: "  \n").hasContent)
    let text = "มะม่วงลูกนี้หวานอร่อยมาก"
    try LocalCard.save(
      CardDraft(sentence: " \(text) ", translation: "This mango is sweet."), finishing: false,
      replacing: nil, in: context)
    let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    #expect(card.displayTitle == text)
    var draft = card.content
    draft.recording = Data([1, 2])
    draft.changeLookup(word: "มะม่วง", language: .thai)
    draft.selected = ["mango"]
    draft.changeLookup(word: "หวาน", language: .thai)
    #expect(draft.selected.isEmpty)
    try LocalCard.save(draft, finishing: true, replacing: card, in: context)
    #expect(card.displayTitle == "หวาน")
    #expect(card.sentence == text)
    #expect(card.translation == "This mango is sweet.")
    #expect(card.recording == Data([1, 2]))
    #expect(!card.isDraft)
  }

  @MainActor @Test func onlyFreshRecordingsWithEmptyTextStartTranscribing() {
    for language in StudyLanguage.allCases {
      var draft = CardDraft(language: language)
      #expect(!SentenceEditor.Mode.recorded.shouldTranscribe(draft))
      draft.recording = Data([1, 2, 3])
      #expect(SentenceEditor.Mode.recorded.shouldTranscribe(draft))
      #expect(!SentenceEditor.Mode.manual.shouldTranscribe(draft))
      draft.sentence = "  \n"
      #expect(SentenceEditor.Mode.recorded.shouldTranscribe(draft))
      draft.sentence = "Keep this correction"
      #expect(!SentenceEditor.Mode.recorded.shouldTranscribe(draft))
    }
  }

  @MainActor @Test func selectionKeepsAudioAndContextAndUsesDictionaryHeadwords() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = try DictionaryLibrary(
      store: DictionaryStore(directory: folder.appending(path: "Dictionaries")), defaults: defaults)
    await library.load(archives: [])
    let examples: [(StudyLanguage, String, String, String)] = [
      (.english, "She handed it over.", "hand over", "transfer"),
      (.japanese, "猫が食べた。", "食べる", "eat"),
      (.thai, "แมวของฉัน", "แมว", "cat"),
    ]
    for (language, sentence, headword, meaning) in examples {
      let url = try dictionaryFixture(
        in: folder, title: "First", meaning: meaning,
        language: language.tag.rawValue, word: headword)
      try await library.importArchive(url, for: language)
      let other = try dictionaryFixture(
        in: folder, title: "Second", meaning: "alternative",
        language: language.tag.rawValue, word: headword)
      try await library.importArchive(other, for: language)
      let words = await SentenceWord.suggestions(
        in: sentence, language: language, dictionaries: library)
      let choice = try #require(words.first { $0.headword == headword })
      #expect(words.filter { $0.headword == headword }.count == 1)
      #expect(choice.meaning?.contains(meaning) == true)
      if language == .english {
        #expect(choice.word == "handed … over")
        #expect(words.contains { $0.word == "it" })
      }
      let clip = Data([1, 2, 3])
      var draft = CardDraft(language: language, recording: clip)
      draft.applySentence(sentence, selection: choice)
      #expect(draft.choices.sentenceRevision == library.revision)
      #expect(draft.term == headword)
      #expect(draft.sentence == sentence)
      #expect(draft.recording == clip)
      #expect(draft.selected == [meaning, "Extra"])
      #expect(draft.choices.groups.count == 2)
      draft.choices.toggle([try #require(draft.choices.checked.last)])
      draft.applySentence(sentence, selection: choice)
      #expect(draft.selected == [meaning])
      draft.applySentence("edited", selection: nil)
      #expect(draft.choices.sentenceRevision == library.revision)
      #expect(draft.term == headword)
      #expect(draft.selected == [meaning])
      draft.changeLookup(word: "changed", language: language)
      #expect(draft.choices.sentenceRevision == nil)
    }
  }

  @MainActor @Test func focusUsesOriginalOffsetsForRepeatedWordsAndSelections() async throws {
    let library = try sampleLibrary()
    let text = "🥭 Sweet, sweet mango!"
    let second = (text as NSString).range(of: "sweet")
    let focused = await SentenceWord.suggestions(
      in: text, language: .english, dictionaries: library, target: .tap(second.location + 2))
    #expect(focused.map(\.ranges) == [[second]])
    let selection = (text as NSString).range(of: "sweet mango")
    let selected = await SentenceWord.suggestions(
      in: text, language: .english, dictionaries: library, target: .selection(selection))
    #expect(selected.map(\.word) == ["sweet mango", "sweet", "mango"])
    for bad in [
      LookupTarget.tap(-1), .tap(text.utf16.count), .selection(NSRange(location: 1, length: 4)),
      .selection(NSRange(location: NSNotFound, length: 1)),
    ] {
      let invalid = await SentenceWord.suggestions(
        in: text, language: .english, dictionaries: library, target: bad)
      #expect(invalid.isEmpty)
    }

    let thai = "🥭มะม่วงลูกนี้หวานอร่อยมาก"
    let sweet = (thai as NSString).range(of: "หวาน")
    let thaiResults = await SentenceWord.suggestions(
      in: thai, language: .thai, dictionaries: library, target: .tap(sweet.location + 1))
    #expect(thaiResults.first?.ranges == [sweet])
    #expect(thaiResults.first?.meaning == "sweet")
    let japanese = "🍎猫が食べる。"
    let verb = (japanese as NSString).range(of: "食べる")
    let japaneseResults = await SentenceWord.suggestions(
      in: japanese, language: .japanese, dictionaries: library, target: .tap(NSMaxRange(verb) - 1))
    #expect(japaneseResults.first?.ranges == [verb])
    #expect(japaneseResults.first?.meaning == "to eat")
  }

  @MainActor @Test func focusOnEitherHalfOfSeparatedVerbKeepsObjectIndependent() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = try DictionaryLibrary(
      store: DictionaryStore(directory: folder.appending(path: "Dictionaries")), defaults: defaults)
    await library.load(archives: [])
    for word in ["pick up", "up", "pick"] {
      try await library.importArchive(
        dictionaryFixture(
          in: folder, title: word,
          meaning: "Meaning of " + word, word: word), for: .english)
    }
    let text = "📚 They picked it up."
    let pieces = ["picked", "up"].map { (text as NSString).range(of: $0) }
    for part in pieces {
      let suggestions = await SentenceWord.suggestions(
        in: text, language: .english, dictionaries: library, target: .tap(part.location))
      #expect(suggestions.first?.headword == "pick up")
      #expect(suggestions.first?.ranges == pieces)
      #expect(suggestions.contains { $0.ranges == [part] })
    }
    let object = (text as NSString).range(of: "it")
    let suggestions = await SentenceWord.suggestions(
      in: text, language: .english, dictionaries: library, target: .tap(object.location))
    #expect(suggestions.map(\.word) == ["it"])
  }

  @Test func speechRequiresLocalProcessingForEveryLanguage() {
    for language in StudyLanguage.allCases {
      let locale = SentenceTranscription.locale(for: language)
      #expect(locale.language.languageCode?.identifier == language.tag.rawValue)
    }
    let url = FileManager.default.temporaryDirectory.appending(path: "test.m4a")
    let request = SentenceTranscription.request(for: url)
    #expect(request.requiresOnDeviceRecognition)
    #expect(!request.shouldReportPartialResults)
  }
}

@MainActor
private func sampleLibrary() throws -> DictionaryLibrary {
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  return try DictionaryLibrary(
    store: DictionaryStore(directory: folder.appending(path: "Dictionaries")))
}
