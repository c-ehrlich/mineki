import Dictionaries
import Foundation
import Speech
import SwiftData
import Testing

@testable import Mineki

struct SentenceTests {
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
      CardDraft(sentence: " \(text) "), finishing: false, replacing: nil, in: context)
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
    #expect(card.recording == Data([1, 2]))
    #expect(!card.isDraft)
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
