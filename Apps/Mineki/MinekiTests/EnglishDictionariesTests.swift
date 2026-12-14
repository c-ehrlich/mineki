import Dictionaries
import Foundation
import Testing
import ZIPFoundation

@testable import Mineki

@MainActor
struct EnglishDictionariesTests {
  @Test func prioritiesPreserveExistingChoicesAndFilterDisabledSources() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "Dictionaries.sqlite")
    let db = try LocalDictionary(url: url)
    for title in ["First", "Second", "Third"] {
      _ = try await db.importYomitanArchive(
        at: dictionaryFixture(in: dir, title: title, meaning: title), language: .english)
    }
    #expect(try await db.englishProfile(first: "").dictionaryIDs.isEmpty)
    let previous = try await db.englishProfile(first: "en:Second")
    #expect(previous.dictionaryIDs == ["en:Second", "en:First", "en:Third"])
    var items = try await db.englishDictionaries(first: "en:Second")
    items[1].enabled = false
    items.swapAt(0, 2)
    try await db.savePreferences(items, for: .english)
    let reopened = try LocalDictionary(url: url)
    let profile = try await reopened.englishProfile(first: "en:Third")
    #expect(profile.dictionaryIDs == ["en:Third", "en:Second"])
    let entries = try await reopened.lookup("cat", in: profile)
    let choices = DefinitionChoices(entries: entries)
    #expect(choices.groups.compactMap { $0.first?.source } == profile.dictionaryIDs)
    #expect(choices.checked.map(\.text) == ["Third"])
    try await reopened.removeDictionary(id: "en:Third", for: .english)
    #expect(try await reopened.englishProfile(first: "en:Third").dictionaryIDs == ["en:Second"])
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
