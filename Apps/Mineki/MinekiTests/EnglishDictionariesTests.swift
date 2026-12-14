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
        at: dictionaryFixture(in: dir, title: title, meaning: title, extra: false),
        language: .english)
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
