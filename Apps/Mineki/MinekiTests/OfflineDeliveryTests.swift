import AnkiConnect
import CryptoKit
import Dictionaries
import Foundation
import MinekiCore
import SwiftData
import Testing
import UIKit

@testable import Mineki

/// Tools/test_offline_delivery.py runs the same test in two separate app processes.
@MainActor
struct OfflineDeliveryTests {
  private let manual = ProcessInfo.processInfo.environment["MINEKI_TEST_MANUAL"] == "1"
  private let sources = ["nhk16", "jpod"]
  private let sentence = "昨日、りんごを食べた。"

  @Test(.enabled(if: ProcessInfo.processInfo.environment["MINEKI_TEST_PORT"] != nil))
  func offlineCardSurvivesRestart() async throws {
    let env = ProcessInfo.processInfo.environment
    let port = try #require(env["MINEKI_TEST_PORT"].flatMap(Int.init))
    let endpoint = try #require(URL(string: "http://127.0.0.1:\(port)/"))
    let run = try #require(env["MINEKI_TEST_RUN"].flatMap(UUID.init(uuidString:)))
    let root = URL.applicationSupportDirectory.appending(path: run.uuidString)
    let capture = env["MINEKI_TEST_PHASE"] == "capture"
    defer {
      if !capture { try? FileManager.default.removeItem(at: root) }
    }
    try await runPhase(root: root, endpoint: endpoint, offline: capture)
  }

  private func runPhase(root: URL, endpoint: URL, offline: Bool) async throws {
    let session = AnkiSession(root: root)
    let connection = try AnkiConnection(endpoint: endpoint, key: "test-only")
    try await session.open(connection, verify: false)
    let config = ModelConfiguration(
      url: root.appending(path: "cards.store"), cloudKitDatabase: .none)
    let container = try ModelContainer(for: LocalCard.self, configurations: config)
    let context = container.mainContext

    if offline {
      let store = try #require(session.store)
      await #expect(throws: URLError.self) {
        try await connection.client(media: store.media).checkConnection()
      }
      try await capture(root: root, session: session, context: context)
    } else {
      try await deliver(endpoint: endpoint, session: session, context: context)
    }
  }

  private func capture(root: URL, session: AnkiSession, context: ModelContext) async throws {
    let store = try #require(session.store)
    let catalog = AnkiCatalog(
      decks: ["Japanese": 102],
      noteTypes: [
        "JP Mining": .init(id: 202, fields: ["Expression", "Reading", "Meaning", "Voice"])
      ])
    try await store.saveCatalog(catalog)
    await session.reload()
    let preset = MiningPreset(
      name: "Offline", language: .japanese, deck: "Japanese", noteType: "JP Mining",
      templates: [
        "Expression": "{{ word }}", "Reading": "{{ reading }}",
        "Meaning": "{{ definition }}\n{{ sentence }}\n{{ photo }}",
        "Voice": "{{ word_audio }}\n{{ sentence_audio }}",
      ])
    try await session.setActive(preset, for: .japanese)

    let dictionary = try DictionaryStore(directory: root.appending(path: "Dictionaries"))
    let archive = try dictionaryFixture(
      in: root, title: "Example", language: "ja",
      rows: [["食べる", "たべる", "", "v1", 0, ["eat & enjoy", "omit this line"], 1, ""]])
    let source = try await dictionary.importArchive(at: archive)
    let profile = LanguageProfile(language: .japanese, dictionaryIDs: [source.id])
    let entries = try await dictionary.lookup("食べた", in: profile)
    var draft = CardDraft(
      language: .japanese, word: "食べた", sentence: sentence,
      choices: DefinitionChoices(entries: entries), recording: try CaptureTests.silentRecording())
    try #require(draft.choices.checked.count == 2)
    draft.choices.toggle([draft.choices.checked[1]])
    let bounds = CGRect(x: 0, y: 0, width: 32, height: 24)
    draft.photo = UIGraphicsImageRenderer(bounds: bounds).jpegData(withCompressionQuality: 0.8) {
      UIColor.orange.setFill()
      $0.fill(bounds)
    }
    if manual { draft.pronunciation = try CaptureTests.silentRecording() }
    let preview = try session.preview(draft, sources: sources)
    #expect(
      preview.fields.map(\.parts) == [
        [.text("食べる")], [.text("たべる")], [.text("eat & enjoy\n" + sentence), .photo],
        [manual ? .wordAudio : .pendingPronunciation, .sentenceAudio],
      ])
    let data = try #require(try session.export(draft, sources: sources))
    try LocalCard.save(
      draft, finishing: true, replacing: nil, sources: sources, export: data, in: context)
    try await session.transfer(in: context)
    #expect(try await store.outstanding().count == 1)
    // This profile change must not affect the already queued snapshot.
    try await session.setActive(nil, for: .japanese)
  }

  private func deliver(endpoint: URL, session: AnkiSession, context: ModelContext) async throws {
    let defaults = UserDefaults.standard
    let previous = defaults.string(forKey: "audio.endpoint")
    defer { defaults.set(previous, forKey: "audio.endpoint") }
    defaults.set(endpoint.absoluteString, forKey: "audio.endpoint")
    let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    #expect(card.word == "食べる")
    #expect(card.reading == "たべる")
    #expect(card.sentence == sentence)
    #expect(card.selected == ["eat & enjoy"])
    #expect(session.active(.japanese) == nil)
    let pending = try #require(session.queue.first?.note)
    #expect(card.ankiID == pending.id)
    #expect(pending.needsWordAudio == !manual)
    await session.sync(in: context)
    try #require(session.issue == nil)
    await session.sync(in: context)
    #expect(session.queue.isEmpty)
    // Delivered notes leave the outbox once their audio is in the library.
    #expect(try await session.store?.history().isEmpty == true)
    #expect(session.delivery(of: card) == .inAnki)
    if manual {
      let pronunciation = try #require(card.wordAudio)
      #expect(SentenceAudio.duration(pronunciation) > 0)
    } else {
      #expect(card.wordAudio == Data("abc".utf8))
    }

    let (data, _) = try await URLSession.shared.data(from: endpoint.appending(path: "state"))
    let state = try JSONDecoder().decode(Snapshot.self, from: data)
    #expect(
      state.audioQueries
        == (manual
          ? []
          : [
            ["term": ["食べる"], "reading": ["たべる"], "sources": [sources.joined(separator: ",")]]
          ]))
    #expect(state.actions.filter { $0 == "addNote" }.count == 1)
    #expect(state.actions.filter { $0 == "storeMediaFile" }.count == 3)
    #expect(state.actions.contains("findNotes"))
    try #require(state.notes.count == 1)
    let note = try #require(state.notes.values.first)
    #expect(note.tags.contains(pending.deliveryTag))
    #expect(note.deckName == "Japanese" && note.modelName == "JP Mining")
    // The outbox no longer keeps delivered notes, so read the filenames from Anki.
    let sounds = (note.fields["Voice"] ?? "").matches(of: /\[sound:([^\]]+)\]/).map {
      String($0.1)
    }
    let image = try #require(note.fields["Meaning"]?.firstMatch(of: /src="([^"]+)"/)?.1)
    let names = sounds + [String(image)]
    try #require(names.count == 3)
    #expect(
      note.fields == [
        "Expression": "食べる", "Reading": "たべる",
        "Meaning": "eat &amp; enjoy<br>\(sentence)<br><img src=\"\(names[2])\">",
        "Voice": "[sound:\(names[0])]<br>[sound:\(names[1])]",
      ])
    #expect(state.media.count == 3)
    for (name, bytes) in zip(names, [card.wordAudio, card.recording, card.photo]) {
      let hash = SHA256.hash(data: try #require(bytes)).map { String(format: "%02x", $0) }.joined()
      #expect(state.media[name] == hash)
    }
  }

  private struct Snapshot: Decodable {
    let actions: [String]
    let audioQueries: [[String: [String]]]
    let media: [String: String]
    let notes: [String: Note]
    struct Note: Decodable {
      let deckName: String
      let modelName: String
      let fields: [String: String]
      let tags: [String]
    }
  }
}
