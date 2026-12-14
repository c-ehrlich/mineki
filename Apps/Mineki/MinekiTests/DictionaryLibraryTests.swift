import Dictionaries
import Foundation
import MinekiCore
import Testing
import ZIPFoundation

@testable import Mineki

@MainActor
struct DictionaryLibraryTests {
  @Test(arguments: [StudyLanguage.thai, .japanese])
  func importedRowsKeepIndependentLineSelections(language: StudyLanguage) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try DictionaryStore(directory: folder)
    let thai = language == .thai
    let word = thai ? "กิน" : "食べる"
    let reading = thai ? "" : "たべる"
    let rules = thai ? "" : "v1"
    let title = thai ? "LEXiTRON test" : "Japanese test"
    let lines: [Any] =
      thai
      ? ["eat & drink\nMW: -\nconsume"]
      : [
        [
          "type": "structured-content",
          "content": [
            ["tag": "li", "content": "eat & drink"], ["tag": "li", "content": "consume"],
          ],
        ]
      ]
    let archive = try dictionaryFixture(
      in: folder, title: title, language: language.tag.rawValue,
      rows: [
        [word, reading, "", rules, 10, lines, 1, ""],
        [word, reading, "", rules, 0, ["consume", "use up"], 2, ""],
      ])
    defer { try? FileManager.default.removeItem(at: archive) }
    let dictionary = try await store.importArchive(at: archive)
    let profile = LanguageProfile(language: language.tag, dictionaryIDs: [dictionary.id])
    let entries = try await store.lookup(thai ? word : "食べた", in: profile)
    var choices = DefinitionChoices(entries: entries)
    try #require(choices.groups.count == 2)
    #expect(choices.groups[0].map(\.text) == ["eat & drink", "consume"])
    #expect(choices.groups[1].map(\.text) == ["consume", "use up"])
    #expect(choices.checked == choices.groups[0])
    let query = thai ? word : "食べた"
    let draft = CardDraft(language: language, word: query, choices: choices)
    #expect(draft.minedWord == Word(expression: word, reading: thai ? nil : reading))
    choices.toggle(choices.groups[1])
    #expect(choices.checked.count == 4)
    #expect(CardDraft(choices: choices).selected == ["eat & drink", "consume", "use up"])
    choices.toggle(choices.groups[0])
    #expect(choices.checked == choices.groups[1])
    choices.toggle([choices.groups[1][0]])
    #expect(choices.checked.map(\.text) == ["use up"])
    choices.toggle([choices.groups[1][1]])
    #expect(DefinitionChoices(entries: entries, previous: choices.selection).checked.isEmpty)
  }

  @Test func bundledArchivesArePackagedWithTheApp() {
    #expect(
      DictionaryLibrary.bundledArchives().map(\.name) == DictionaryLibrary.bundledDictionaryNames)
  }

  @Test func installationAndSettingsSurviveRelaunch() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    func open() throws -> DictionaryLibrary {
      try DictionaryLibrary(
        store: DictionaryStore(directory: folder.appending(path: "Dictionaries")),
        defaults: defaults)
    }
    let library = try open()
    let examples: [(StudyLanguage, String)] = [(.english, "cat"), (.japanese, "猫"), (.thai, "แมว")]
    let seeds = try examples.dropFirst().map { language, word in
      (
        language.rawValue,
        try dictionaryFixture(
          in: folder, title: "First", meaning: "Original", language: language.tag.rawValue,
          word: word)
      )
    }
    await library.load(archives: seeds)
    #expect(library.loadError == nil)
    for (language, word) in examples {
      func archive(_ title: String, revision: String = "1") throws -> URL {
        try dictionaryFixture(
          in: folder, title: title, meaning: title + revision, language: language.tag.rawValue,
          word: word, revision: revision)
      }
      if language == .english { try await library.importArchive(archive("First"), for: language) }
      try await library.importArchive(archive("Second"), for: language)
      var items = library.items(for: language)
      #expect(items.map(\.title) == ["First", "Second"])
      items.reverse()
      try await library.save(items, for: language)
      let entries = try await library.lookup(word, in: language)
      var choices = DefinitionChoices(entries: entries)
      #expect(choices.groups.count == 2)
      #expect(choices.checked.map(\.text) == ["Second1", "Extra"])
      choices.toggle([try #require(choices.checked.last)])
      items[0].enabled = false
      try await library.save(items, for: language)
      try await library.importArchive(archive("Second", revision: "2"), for: language)
      let remaining = try await library.lookup(word, in: language)
      #expect(remaining.count == 1)
      #expect(
        DefinitionChoices(entries: remaining, previous: choices.selection).checked.map(\.text) == [
          "Second1"
        ])
    }
    let reopened = try open()
    await reopened.load(archives: seeds)
    for (language, word) in examples {
      let items = reopened.items(for: language)
      #expect(items.map(\.title) == ["Second", "First"])
      #expect(items.map(\.enabled) == [false, true])
      try await reopened.remove(try #require(items.last), for: language)
      #expect(reopened.usesSamples(language))
      var enabled = reopened.items(for: language)
      enabled[0].enabled = true
      try await reopened.save(enabled, for: language)
      let entries = try await reopened.lookup(word, in: language)
      #expect(DefinitionChoices(entries: entries).checked.map(\.text) == ["Second2", "Extra"])
    }
    let final = try open()
    await final.load(archives: seeds)
    for (language, _) in examples {
      #expect(final.items(for: language).map(\.title) == ["Second"])
    }
  }
}

func dictionaryFixture(
  in dir: URL, title: String, meaning: String, language: String = "en", word: String = "cat",
  revision: String = "1", extra: Bool = true
) throws -> URL {
  try dictionaryFixture(
    in: dir, title: title, language: language, revision: revision,
    rows: [[word, "", "", "", 0, extra ? [meaning, "Extra"] : [meaning], -1, ""]])
}

func dictionaryFixture(
  in dir: URL, title: String, language: String, revision: String = "1", rows: [[Any]]
) throws -> URL {
  let url = dir.appending(path: UUID().uuidString + ".zip")
  let zip = try Archive(url: url, accessMode: .create)
  func add(_ path: String, _ json: Any) throws {
    let data = try JSONSerialization.data(withJSONObject: json)
    try zip.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { start, size in
      data.subdata(in: Int(start)..<(Int(start) + size))
    }
  }
  try add(
    "index.json", ["format": 3, "title": title, "sourceLanguage": language, "revision": revision])
  try add("term_bank_1.json", rows)
  return url
}
