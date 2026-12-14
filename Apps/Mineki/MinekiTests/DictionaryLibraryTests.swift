import Dictionaries
import Foundation
import Testing
import ZIPFoundation

@testable import Mineki

@MainActor
struct DictionaryLibraryTests {
  @Test(arguments: ["en:Second", ""])
  func upgradesEnglishChoiceOnce(selected: String) async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    let dir = FileManager.default.temporaryDirectory.appending(path: suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: dir)
    }
    let url = dir.appending(path: "Dictionaries.sqlite")
    let original = DictionaryLibrary()
    try await original.load(url: url, defaults: defaults)
    for title in ["First", "Second"] {
      try await original.install(
        dictionaryFixture(in: dir, title: title, meaning: "a pet"), for: .english)
    }
    defaults.set(selected, forKey: "englishDictionary")
    let library = DictionaryLibrary()
    try await library.load(url: url, defaults: defaults)
    #expect(library.profile(.english).dictionaryIDs == (selected.isEmpty ? [] : [selected]))
    #expect(defaults.string(forKey: "englishDictionary") == nil)
    var items = try #require(library.installed[.english])
    items[0].enabled = true
    items[1].enabled = false
    try await library.save(items, for: .english)
    try await library.install(
      dictionaryFixture(in: dir, title: "First", meaning: "a feline"), for: .english)
    #expect(library.revision[.english] == 1)
    let restored = DictionaryLibrary()
    try await restored.load(url: url, defaults: defaults)
    #expect(restored.profile(.english).dictionaryIDs == ["en:First"])
    let db = try #require(restored.store)
    let results = try await db.lookup("cat", in: restored.profile(.english))
    #expect(results.first?.definitions.first?.plainText == "a feline")
    try await restored.remove(items[0], for: .english)
    #expect(restored.profile(.english).dictionaryIDs.isEmpty)
  }
}

private func dictionaryFixture(in dir: URL, title: String, meaning: String) throws -> URL {
  let url = dir.appending(path: UUID().uuidString + ".zip")
  let zip = try Archive(url: url, accessMode: .create)
  func add(_ path: String, _ json: Any) throws {
    let data = try JSONSerialization.data(withJSONObject: json)
    try zip.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { start, size in
      data.subdata(in: Int(start)..<(Int(start) + size))
    }
  }
  try add("index.json", ["format": 3, "title": title, "sourceLanguage": "en"])
  try add("term_bank_1.json", [["cat", "", "", "", 0, [meaning], -1, ""]])
  return url
}
