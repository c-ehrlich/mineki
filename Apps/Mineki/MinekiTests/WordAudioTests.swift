import Foundation
import MinekiCore
import SwiftData
import Testing
import WordAudio

@testable import Mineki

@MainActor
struct WordAudioTests {
  @Test func audioUsesOnlyTheConnectedTailscaleHostUnlessOverridden() throws {
    let host = "study-mac.example.ts.net"
    for suffix in ["", ":8765", ":9000/anki"] {
      let anki = try #require(URL(string: "https://\(host)\(suffix)"))
      #expect(AnkiDiscovery.audioEndpoint(for: anki)?.absoluteString == "https://\(host):8443")
      _ = try DesktopPronunciation.server(address: "  ", ankiEndpoint: anki)
      #expect(throws: LocalAudioServer.Failure.invalidEndpoint) {
        try DesktopPronunciation.server(address: "http://other.example", ankiEndpoint: anki)
      }
    }
    for address in [
      "http://127.0.0.1:8765", "https://\(host):8443", "https://\(host).example.org",
      "https://other.example.org",
    ] {
      let anki = try #require(URL(string: address))
      #expect(AnkiDiscovery.audioEndpoint(for: anki) == nil)
      #expect(throws: LocalAudioServer.Failure.invalidEndpoint) {
        try DesktopPronunciation.server(address: "", ankiEndpoint: anki)
      }
    }
    _ = try DesktopPronunciation.server(
      address: " https://audio.example.org:9443 ", ankiEndpoint: nil)
  }

  @Test func refreshingTheListRetainsDisabledSourcesAndCustomOrder() {
    var sources = CloudSourceOrder(rawValue: "jpod,!nhk16,old")
    sources = sources.refreshed(with: ["nhk16", "jpod", "taas"])
    #expect(sources.rawValue == "jpod,!nhk16,taas")
    #expect(sources.enabledIDs == ["cloud:jpod", "cloud:taas"])
    sources.rows.move(fromOffsets: [2], toOffset: 0)
    #expect(sources.enabledIDs == ["cloud:taas", "cloud:jpod"])
    #expect(CloudSourceOrder(rawValue: "!wcp-us").enabledIDs.isEmpty)
  }

  @Test func cloudRequestsStayWithTheSavedCardAndNeverReplaceRecordings() throws {
    let container = try ModelContainer(
      for: LocalCard.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = container.mainContext
    var draft = CardDraft(language: .english, word: "Hello")
    let card = try LocalCard.save(
      draft, finishing: true, replacing: nil, sources: ["cloud:wcp-us"], in: context)
    let request = try #require(card.audioRequest)
    #expect(CloudAudio.handles(request))
    guard case .automatic(let query) = request else {
      Issue.record("Expected automatic pronunciation")
      return
    }
    #expect(query.language == .english)
    #expect(query.sourceIDs == ["cloud:wcp-us"])
    draft.pronunciation = Data([9])
    let recorded = try LocalCard.save(
      draft, finishing: true, replacing: nil, sources: ["cloud:wcp-us"], in: context)
    #expect(recorded.audioRequest == nil)
    #expect(recorded.wordAudio == Data([9]))
    #expect(card.audioRequest == request)
  }

  @Test func onlyFinishedOptedInCardsRequestAudio() throws {
    let container = try ModelContainer(
      for: LocalCard.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = container.mainContext
    var draft = CardDraft(word: "แมว", recording: Data([1]))
    try LocalCard.save(draft, finishing: false, replacing: nil, sources: ["forvo"], in: context)
    let saved = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    #expect(saved.audioRequest == nil)
    draft.wantsWordAudio = false
    try LocalCard.save(draft, finishing: true, replacing: saved, sources: ["forvo"], in: context)
    #expect(saved.audioRequest == nil)
    #expect(saved.recording == Data([1]))
    try LocalCard.save(CardDraft(word: "test"), finishing: true, replacing: nil, in: context)
    #expect(try context.fetch(FetchDescriptor<LocalCard>()).allSatisfy { $0.audioRequest == nil })
  }

  @Test func existingCardsCanRequestChangeOrCancelAudio() throws {
    let container = try ModelContainer(
      for: LocalCard.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = container.mainContext
    try LocalCard.save(CardDraft(word: "กิน"), finishing: true, replacing: nil, in: context)
    let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    let date = card.updatedAt
    #expect(card.audioRequest == nil)
    try card.requestWordAudio(from: ["forvo"], in: context)
    #expect(card.audioRequest != nil)
    card.wordAudioIssue = .noMatch
    try card.requestWordAudio(from: ["thai"], in: context)
    #expect(card.wordAudioSources == ["thai"])
    #expect(card.wordAudioIssue == nil)
    try card.requestWordAudio(from: [], in: context)
    #expect(card.audioRequest == nil)
    #expect(card.updatedAt == date)
  }

  @Test func syncKeepsCompletedAudioAcrossAnInterruption() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let config = ModelConfiguration(
      url: folder.appending(path: "Test.store"), cloudKitDatabase: .none)
    do {
      let container = try ModelContainer(for: LocalCard.self, configurations: config)
      let context = container.mainContext
      for term in ["แมว", "น้ำ", "หวาน", "กิน"] {
        try LocalCard.save(
          CardDraft(word: term, recording: Data([1])), finishing: true, replacing: nil,
          sources: ["th", "forvo"], in: context)
      }
      let cards = try context.fetch(FetchDescriptor<LocalCard>())
      let order = try ["แมว", "น้ำ", "หวาน", "กิน"].map { term in
        try #require(cards.first { $0.word == term })
      }
      do {
        try await WordAudioView.sync(order, in: context) { request in
          guard case .automatic(let query) = request else { throw CocoaError(.coderInvalidValue) }
          #expect(query.sourceIDs == ["th", "forvo"])
          #expect(query.language == .thai)
          switch query.word.expression {
          case "แมว": return .init(data: Data([2]), format: .mp3)
          case "น้ำ": return nil
          case "หวาน": throw LocalAudioServer.Failure.unsupportedFormat
          default: throw URLError(.notConnectedToInternet)
          }
        }
        Issue.record("Expected a connection failure")
      } catch let error as URLError { #expect(error.code == .notConnectedToInternet) }
    }

    let container = try ModelContainer(for: LocalCard.self, configurations: config)
    let context = container.mainContext
    let cards = try context.fetch(FetchDescriptor<LocalCard>())
    let ready = try #require(cards.first { $0.word == "แมว" })
    #expect(ready.wordAudio == Data([2]))
    #expect(ready.wordAudioFormat == "mp3")
    #expect(ready.audioRequest == nil)
    #expect(cards.filter { $0.wordAudioIssue == .noMatch }.map(\.word) == ["น้ำ"])
    #expect(cards.filter { $0.wordAudioIssue == .unsupported }.map(\.word) == ["หวาน"])
    var retries = 0
    try await WordAudioView.sync(cards, in: context) { _ in
      retries += 1
      return .init(data: Data([3]), format: .m4a)
    }
    #expect(retries == 3)
    #expect(
      cards.allSatisfy {
        $0.audioRequest == nil && $0.wordAudioIssue == nil && $0.recording == Data([1])
      })
  }
}
