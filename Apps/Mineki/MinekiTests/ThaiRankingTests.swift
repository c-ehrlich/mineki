import Dictionaries
import Foundation
import Testing

@testable import Mineki

@MainActor
struct ThaiRankingTests {
  @Test func bundledModelChoosesContextualWordsAndKeepsAlternatives() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let library = try DictionaryLibrary(store: store, defaults: defaults)
    let words = ["เธอ", "มี", "ตา", "ตาก", "กลม", "ลม", "โต"]
    var rows: [[Any]] = words.map { [$0, "", "", "", 0, ["Meaning of " + $0], -1, ""] }
    rows.append(["แมว", "cat", "", "", 0, ["cat"], -1, ""])
    let archive = try dictionaryFixture(
      in: folder, title: "Test", language: "th",
      rows: rows)
    await library.load(archives: [("Test", archive)])
    let text = "เธอมีตากลมโต"
    let index = await library.thaiIndex()
    #expect(!index.useTokenizerHints)
    let results = await SentenceWord.suggestions(in: text, language: .thai, dictionaries: library)
    #expect(
      results.filter { !$0.isAlternative }.map(\.headword) == ["เธอ", "มี", "ตา", "กลม", "โต"])
    let eyes = (text as NSString).range(of: "ตา")
    let focused = await SentenceWord.suggestions(
      in: text, language: .thai, dictionaries: library, target: .tap(eyes.location))
    #expect(focused.first?.ranges == [eyes])
    #expect(focused.contains { $0.headword == "ตาก" && $0.isAlternative })
    let phrase = (text as NSString).range(of: "ตากลม")
    let selected = await SentenceWord.suggestions(
      in: text, language: .thai, dictionaries: library, target: .selection(phrase))
    #expect(selected.first?.ranges == [phrase])
    #expect(selected.first?.word == "ตากลม")
    let alternate = try #require(results.first { $0.headword == "ตาก" })
    #expect(alternate.isAlternative)
    #expect(results.contains { $0.headword == "ลม" && $0.isAlternative })
    #expect(Set(results.map(\.headword)).count == results.count)
    let repeated = await SentenceWord.suggestions(
      in: "แมว cat แมว", language: .thai, dictionaries: library)
    #expect(repeated.map(\.headword) == ["แมว"])
    var draft = CardDraft(language: .thai)
    draft.applySentence(text, selection: alternate)
    #expect(draft.term == "ตาก")
    #expect(draft.selected == ["Meaning of ตาก"])
    #expect(draft.sentence == text)

    // A missing or damaged resource must keep the same dictionary usable.
    let corrupt = folder.appending(path: "bad.model")
    try Data([0, 1, 2]).write(to: corrupt)
    for url in [nil, corrupt] {
      let fallback = try DictionaryLibrary(store: store, defaults: defaults, thaiModelURL: url)
      await fallback.load(archives: [])
      let plainIndex = await fallback.thaiIndex()
      #expect(plainIndex.useTokenizerHints)
      let plain = await SentenceWord.suggestions(in: text, language: .thai, dictionaries: fallback)
      #expect(plain.contains { $0.headword == "ตาก" && !$0.isAlternative })
      #expect(Set(plain.map(\.headword)) == Set(results.map(\.headword)))
    }

    var dictionaries = library.items(for: .thai)
    try #require(dictionaries.count == 1)
    dictionaries[0].enabled = false
    try await library.save(dictionaries, for: .thai)
    let disabled = await library.thaiIndex()
    #expect(disabled.analyze(text).matches(.selection(0..<text.utf16.count)).isEmpty)
    dictionaries[0].enabled = true
    try await library.save(dictionaries, for: .thai)
    let restored = await SentenceWord.suggestions(in: text, language: .thai, dictionaries: library)
    // The same results now belong to the re-enabled dictionary revision.
    #expect(restored.allSatisfy { $0.revision == library.revision })
    #expect(restored.map(\.word) == results.map(\.word))
    #expect(restored.map(\.ranges) == results.map(\.ranges))
    #expect(restored.map(\.entries) == results.map(\.entries))
    #expect(restored.map(\.isAlternative) == results.map(\.isAlternative))
  }

  @Test func actualBundledDictionaryResolvesThaiOverlaps() async throws {
    #expect(Bundle.main.url(forResource: "ThaiAdaptive", withExtension: "thaimodel") != nil)
    #expect(Bundle.main.url(forResource: "ThaiAdaptive-Credits", withExtension: "txt") != nil)
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let library = try DictionaryLibrary(
      store: DictionaryStore(directory: folder.appending(path: "Dictionaries")), defaults: defaults)
    let lexitron = try #require(
      DictionaryLibrary.bundledArchives().first { $0.name == "lexitron-th-en" })
    await library.load(archives: [lexitron])
    #expect(library.loadError == nil)
    let words = await SentenceWord.suggestions(
      in: "📚เธอมีตากลมโต", language: .thai, dictionaries: library)
    #expect(words.contains { $0.word == "ตา" && !$0.isAlternative && $0.meaning != nil })
    #expect(words.contains { $0.word == "กลม" && !$0.isAlternative && $0.meaning != nil })
    #expect(words.contains { $0.word == "ตาก" && $0.isAlternative && $0.meaning != nil })
    let eye = try #require(words.first { $0.headword == "ตา" })
    #expect(eye.meaning?.contains("eye") == true)
    #expect(eye.meaning?.contains("Ex:") == false)
    #expect(eye.entries.first?.definitions.first?.plainText.contains("Ex:") == true)
  }
}

extension ThaiRankingTests {
  @Test func upgradedLibraryAddsThaiReaderAndKeepsRankingPreference() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let library = try DictionaryLibrary(store: store, defaults: defaults)
    let archives = DictionaryLibrary.bundledArchives().filter { $0.name.hasSuffix("-th-en") }
    try #require(archives.count == 2)
    await library.load(archives: [archives[0]])
    #expect(try await library.lookup("ฉัน", in: .thai).isEmpty)
    await library.load(archives: archives)
    #expect(library.loadError == nil)
    #expect(library.thaiRanking == .general)
    #expect(Bundle.main.url(forResource: "ThaiReader-Credits", withExtension: "txt") != nil)
    var items = library.items(for: .thai)
    try #require(items.count == 2)
    #expect(items[1].title.contains("ThaiReader"))
    #expect(items[1].count == 7721)
    let pronoun = try await library.lookup("ฉัน", in: .thai)
    #expect(pronoun.first?.definitions.first?.plainText == "[pron] I, me")
    let senses = try await library.lookup("ว่า", in: .thai)
    #expect(senses.first?.definitionGroups.count == 3)

    let text = "📚เขามีท่าทางแปลกไป"
    let phrase = (text as NSString).range(of: "ท่าทาง")
    let tap = phrase.location + phrase.length / 2
    func choices(_ source: DictionaryLibrary) async -> [SentenceWord] {
      await SentenceWord.suggestions(
        in: text, language: .thai, dictionaries: source, target: .tap(tap))
    }
    let general = await choices(library)
    #expect(general.first?.headword == "ทาง")
    #expect(general.contains { $0.headword == "ท่าทาง" && $0.isAlternative })
    let revision = library.revision
    library.thaiRanking = .fiction
    #expect(library.revision > revision)
    let fiction = await choices(library)
    #expect(fiction.first?.headword == "ท่าทาง")
    #expect(fiction.first?.ranges == [phrase])
    #expect(fiction.contains { $0.headword == "ทาง" && $0.isAlternative })
    let selected = await SentenceWord.suggestions(
      in: text, language: .thai, dictionaries: library, target: .selection(phrase))
    #expect(selected.first?.ranges == [phrase])
    items[1].enabled = false
    try await library.save(items, for: .thai)
    #expect(try await library.lookup("ฉัน", in: .thai).isEmpty)
    let relaunched = try DictionaryLibrary(store: store, defaults: defaults)
    await relaunched.load(archives: archives)
    #expect(relaunched.thaiRanking == .fiction)
    #expect(relaunched.items(for: .thai) == items)
    items[1].enabled = true
    try await relaunched.save(items, for: .thai)
    #expect(try await relaunched.lookup("ฉัน", in: .thai) == pronoun)
    let corrupt = folder.appending(path: "bad.thaimodel")
    try Data([1, 2, 3]).write(to: corrupt)
    let fallback = try DictionaryLibrary(store: store, defaults: defaults, fictionModelURL: corrupt)
    await fallback.load(archives: archives)
    #expect(await choices(fallback).map(\.headword) == general.map(\.headword))
    try await relaunched.remove(items[1], for: .thai)
    await relaunched.load(archives: archives)
    #expect(relaunched.items(for: .thai).count == 1)
  }
}
