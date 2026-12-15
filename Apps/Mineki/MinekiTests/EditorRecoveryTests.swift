import Foundation
import SwiftData
import Testing

@testable import Mineki

@MainActor
struct EditorRecoveryTests {
  @Test func recoverAndFinishAcrossRelaunch() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    func open() throws -> ModelContainer {
      try ModelContainer(
        for: LocalCard.self, EditorRecovery.self,
        configurations:
          ModelConfiguration(url: root.appending(path: "test.store"), cloudKitDatabase: .none))
    }
    var draft = CardDraft(
      language: .japanese, word: "食べた", sentence: "朝に食べた。", translation: "I ate in the morning.",
      choices: DefinitionChoices(saved: []), meaning: "ate",
      photo: Data(repeating: 6, count: 240000),
      recording: Data([1, 2]), pronunciation: Data([3, 4]), wantsWordAudio: false)
    do {
      let db = try open()
      try EditorRecovery.write(draft, original: nil, in: db.mainContext)
      draft.meaning = "eat"
      try EditorRecovery.write(draft, original: nil, in: db.mainContext)
      #expect(try db.mainContext.fetchCount(FetchDescriptor<EditorRecovery>()) == 1)
      #expect(try db.mainContext.fetchCount(FetchDescriptor<LocalCard>()) == 0)
    }
    do {
      let db = try open()
      let recovery = try #require(try EditorRecovery.current(in: db.mainContext))
      #expect(try recovery.draft() == draft)
      try LocalCard.save(
        draft, finishing: true, replacing: nil, clearing: recovery, in: db.mainContext)
    }
    let db = try open()
    #expect(try EditorRecovery.current(in: db.mainContext) == nil)
    let saved = try db.mainContext.fetch(FetchDescriptor<LocalCard>())
    #expect(saved.count == 1)
    #expect(saved.first?.content.translation == draft.translation)
  }

  @Test func discardKeepsTheOriginalAndFinishLaterUpdatesItInPlace() throws {
    let db = try ModelContainer(
      for: LocalCard.self, EditorRecovery.self,
      configurations:
        ModelConfiguration(isStoredInMemoryOnly: true))
    let context = db.mainContext
    var draft = CardDraft(word: "แมว")
    try LocalCard.save(draft, finishing: false, replacing: nil, in: context)
    let saved = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    draft.meaning = "cat"
    try EditorRecovery.write(draft, original: saved, in: context)
    let first = try #require(try EditorRecovery.current(in: context))
    #expect(first.original === saved)
    try first.discard(in: context)
    #expect(saved.meaning.isEmpty)
    try EditorRecovery.write(draft, original: saved, in: context)
    let next = try #require(try EditorRecovery.current(in: context))
    try LocalCard.save(
      next.draft(), finishing: false, replacing: next.original, clearing: next, in: context)
    #expect(try EditorRecovery.current(in: context) == nil)
    #expect(try context.fetchCount(FetchDescriptor<LocalCard>()) == 1)
    #expect(saved.meaning == "cat")
    #expect(saved.pendingExport == nil)
    try EditorRecovery.write(CardDraft(sentence: "notes"), original: nil, in: context)
    try EditorRecovery.write(CardDraft(), original: nil, in: context)
    #expect(try EditorRecovery.current(in: context) == nil)
  }
}
