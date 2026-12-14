import AnkiConnect
import Foundation
import MinekiCore
import Outbox
import SwiftData
import Testing

@testable import Mineki

@MainActor
struct AnkiSessionTests {
  private let catalog = AnkiCatalog(
    decks: ["Thai": 11],
    noteTypes: [
      "Vocabulary": .init(id: 21, fields: ["Word", "Meaning", "Sentence", "Voice"])
    ])
  private let preset = MiningPreset(
    name: "Daily", language: .thai, deck: "Thai",
    noteType: "Vocabulary", expression: "Word", definition: "Meaning",
    pronunciation: "Voice", recording: "Sentence")

  private func offlineSession(root: URL) async throws -> AnkiSession {
    let session = AnkiSession(root: root)
    let endpoint = try #require(URL(string: "http://127.0.0.1:18888/"))
    try await session.open(AnkiConnection(endpoint: endpoint), verify: false)
    try await session.store?.saveCatalog(catalog)
    await session.reload()
    return session
  }

  @Test func captureBeforeSetupStaysLocalAndPresetsAreScoped() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    let draft = CardDraft(word: "แมว")
    #expect(try session.export(draft) == nil)
    var invalid = preset
    invalid.recording = "Word"
    await #expect(throws: SetupError.invalidMapping) {
      try await session.setActive(invalid, for: .thai)
    }
    try await session.setActive(preset, for: .thai)
    #expect(try session.export(CardDraft(language: .english, word: "cat")) == nil)
    let restored = try await offlineSession(root: root)
    #expect(restored.active(.thai) == preset)
    try await restored.setActive(nil, for: .thai)
    #expect(try restored.export(draft) == nil)
    #expect(restored.settings.presets == [preset])
  }

  @Test func interruptedHandoffRecoversExactlyOnceAndPreservesMedia() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    let config = ModelConfiguration(
      url: root.appending(path: "test.store"), cloudKitDatabase: .none)
    try await session.setActive(preset, for: .thai)
    var draft = CardDraft(
      word: " A & B ", selected: ["a < b", "two"], meaning: "custom\nline",
      recording: Data([1, 2, 3]))
    let data = try #require(try session.export(draft, sources: ["one", "two"]))
    let export = try JSONDecoder().decode(CardExport.self, from: data)
    do {
      let container = try ModelContainer(for: LocalCard.self, configurations: config)
      let context = container.mainContext
      try LocalCard.save(draft, finishing: false, replacing: nil, export: data, in: context)
      let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
      #expect(card.pendingExport == nil)
      try LocalCard.save(
        draft, finishing: true, replacing: card, sources: ["one", "two"], export: data, in: context)
      try await session.setActive(nil, for: .thai)
      try await session.transfer(in: context)
      #expect(card.ankiID == export.note.id)
      #expect(card.ankiAudioField == "Voice")
      // Simulate termination after the SQLite commit but before acknowledging it in SwiftData.
      card.pendingExport = data
      card.ankiID = nil
      try context.save()
    }
    let restored = try await offlineSession(root: root)
    let reopened = try ModelContainer(for: LocalCard.self, configurations: config)
    let context = reopened.mainContext
    try await restored.transfer(in: context)
    let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    #expect(card.pendingExport == nil)
    #expect(card.ankiID == export.note.id)
    let store = try #require(restored.store)
    let items = try await store.outstanding()
    #expect(items.map(\.note) == [export.note])
    let note = export.note.draft
    #expect(note.fields == ["Word": "A &amp; B", "Meaning": "a &lt; b<br>two<br>custom<br>line"])
    guard case .pending(.automatic(let request)) = note.attachments.first?.audio,
      case .local(let file) = note.attachments.last?.audio
    else {
      Issue.record("Expected deferred pronunciation and local recording")
      return
    }
    #expect(request.sourceIDs == ["one", "two"])
    #expect(try Data(contentsOf: store.media.url(for: file)) == draft.recording)
    let voice = try store.media.save(Data([4, 5, 6]), format: .mp3)
    var downloaded = export.note
    downloaded.draft.attachments[0] = AudioAttachment(field: "Voice", audio: .local(voice))
    try await store.saveResolvedAudio(downloaded)
    try await restored.copyPronunciations(in: context)
    #expect(card.wordAudio == Data([4, 5, 6]))
    #expect(card.recording == draft.recording)
    draft.wantsWordAudio = false
    try await restored.setActive(preset, for: .thai)
    let skipData = try #require(try restored.export(draft, sources: ["one"]))
    let skip = try JSONDecoder().decode(CardExport.self, from: skipData)
    #expect(!skip.note.needsWordAudio)
  }

}
