import Foundation
import SwiftData
import Testing

@testable import Mineki

@MainActor
struct MobileDeliveryTests {
  final class Receiver {
    var urls = [URL]()
    var opens = true
    var active = true
  }

  private func delivery(_ receiver: Receiver) -> MobileDelivery {
    let defaults = UserDefaults(suiteName: "test.\(UUID())")!
    return MobileDelivery(
      defaults: defaults, available: { true }, foreground: { receiver.active },
      open: {
        receiver.urls.append($0)
        return receiver.opens
      })
  }

  private func storage() throws -> ModelContainer {
    try ModelContainer(
      for: LocalCard.self, MobileReceipt.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
  }

  private func fields(_ url: URL) throws -> [String: String] {
    let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
  }

  private func callback(_ url: URL) throws -> URL {
    let destination = try #require(try fields(url)["x-success"])
    return try #require(URL(string: destination))
  }

  private func capture(
    _ meaning: String, in context: ModelContext, route: MobileDestination = .init()
  ) throws -> LocalCard {
    try LocalCard.save(
      CardDraft(word: "ข้าว", meaning: meaning), finishing: true, replacing: nil, mobile: route,
      in: context)
  }

  @Test func oneTapAllowsDifferentMeaningsButSkipsAnExactCopy() async throws {
    let store = try storage()
    let context = store.mainContext
    let receiver = Receiver()
    let mobile = delivery(receiver)
    let rice = try capture("rice", in: context)
    let meal = try capture("meal", in: context)
    let copy = try capture("rice", in: context)
    let cards = [rice, meal, copy]
    await mobile.start(cards, in: context)
    await mobile.start(cards, in: context)
    #expect(receiver.urls.count == 1)
    let first = try #require(receiver.urls.first)
    #expect(try fields(first)["dupes"] == "1")
    #expect(try fields(first)["fldFront"] == "ข้าว")
    let returned = try callback(first)
    await mobile.receive(URL(string: "other://added/" + returned.lastPathComponent)!, in: context)
    #expect(!rice.mobileAdded)
    await mobile.receive(returned, in: context)
    await mobile.receive(returned, in: context)
    #expect(receiver.urls.count == 2)
    #expect(!meal.mobileAdded)
    let second = try #require(receiver.urls.last)
    #expect(try fields(second)["fldBack"] == "meal")
    #expect(try fields(second)["tags"] != fields(first)["tags"])
    await mobile.receive(try callback(second), in: context)
    #expect(rice.mobileAdded && meal.mobileAdded && copy.mobileDuplicate)
    #expect(!mobile.running)
    await mobile.start(cards, in: context)
    #expect(receiver.urls.count == 2)
    #expect(try context.fetchCount(FetchDescriptor<MobileReceipt>()) == 2)
    #expect(cards.allSatisfy { $0.pendingExport == nil && $0.ankiID == nil })
    #expect(copy.delivery == .mobileDuplicate)
  }

  @Test func interruptedHandoffIsNeverRetriedEvenAfterRestartAndDeletion() async throws {
    let store = try storage()
    let context = store.mainContext
    let receiver = Receiver()
    let card = try capture("rice", in: context)
    await delivery(receiver).start([card], in: context)
    let next = ModelContext(store)
    let stored = try #require(try next.fetch(FetchDescriptor<LocalCard>()).first)
    #expect(stored.mobileAttempt != nil)
    let restarted = delivery(receiver)
    await restarted.start([stored], in: next)
    next.delete(stored)
    try next.save()
    let replacement = try capture("rice", in: next)
    await restarted.start([replacement], in: next)
    #expect(replacement.mobileDuplicate && receiver.urls.count == 1)
    #expect(try next.fetchCount(FetchDescriptor<MobileReceipt>()) == 1)
  }

  @Test func lateCallbackCannotAdvanceAnotherBatch() async throws {
    let store = try storage()
    let context = store.mainContext
    let receiver = Receiver()
    let mobile = delivery(receiver)
    let cards = try ["a", "b", "c"].map { try capture($0, in: context) }
    await mobile.start(cards, in: context)
    mobile.stop()
    await mobile.start(cards, in: context)
    #expect(receiver.urls.count == 2)
    await mobile.receive(try callback(receiver.urls[0]), in: context)
    #expect(cards[0].mobileAdded && !cards[1].mobileAdded && cards[2].readyForMobile)
    #expect(receiver.urls.count == 2)
    receiver.active = false
    await mobile.receive(try callback(receiver.urls[1]), in: context)
    #expect(receiver.urls.count == 2)
    receiver.active = true
    await mobile.activated(in: context)
    #expect(receiver.urls.count == 3)
  }

  @Test func rejectedOpenAndMissingAudioLeaveCardSafeToRetry() async throws {
    let store = try storage()
    let context = store.mainContext
    let receiver = Receiver()
    let mobile = delivery(receiver)
    receiver.opens = false
    let card = try capture("rice", in: context)
    await mobile.start([card], in: context)
    #expect(card.readyForMobile)
    #expect(try context.fetchCount(FetchDescriptor<MobileReceipt>()) == 0)
    receiver.opens = true
    var route = MobileDestination()
    route.wordAudio = "Audio"
    let silent = try capture("meal", in: context, route: route)
    try silent.requestWordAudio(from: ["paiboon"], in: context)
    await mobile.start([silent], in: context)
    #expect(silent.readyForMobile && mobile.problem != nil)
    #expect(receiver.urls.count == 1)
    await mobile.start([card], in: context)
    #expect(receiver.urls.count == 2)
  }

  @Test func groupedNotesKeepEscapedMediaAndSettleTogether() async throws {
    let store = try storage()
    let context = store.mainContext
    let receiver = Receiver()
    let mobile = delivery(receiver)
    mobile.options.groupSize = 2
    mobile.options.syncAfter = true
    var route = MobileDestination()
    route.deck = "A::B+ & #"
    route.profile = "User 1"
    route.photo = "Photo & caption"
    route.sentenceAudio = "Sentence Audio"
    route.sentence = "Sentence"
    route.translation = "Translation"
    route.wordAudio = "WordAudio"
    route.identity = "ID"
    let one = try capture("<rice> & tea", in: context, route: route)
    let two = try capture("meal", in: context, route: route)
    one.wordAudio = Data([251, 255])
    one.wordAudioFormat = "mp3"
    one.photo = Data([1])
    one.recording = Data([2])
    one.sentence = "a\nb"
    one.translation = "Hello & goodbye"
    await mobile.start([one, two], in: context)
    let url = try #require(receiver.urls.first)
    #expect(url.path == "/addnote")
    let params = try fields(url)
    #expect(params["deck"] == route.deck && params["profile"] == route.profile)
    #expect(params["fldBack"] == "&lt;rice&gt; &amp; tea")
    #expect(params["fldSentence"] == "a<br>b")
    #expect(params["fldTranslation"] == "Hello &amp; goodbye")
    for (field, ext, mime, expected) in [
      ("fldPhoto & caption", "jpg", "image/jpeg", Data([1])),
      ("fldSentence Audio", "m4a", "audio/mp4", Data([2])),
      ("fldWordAudio", "mp3", "audio/mpeg", Data([251, 255])),
    ] {
      let link = try #require(params[field].flatMap(URL.init(string:)))
      #expect(link.host == "127.0.0.1" && link.pathExtension == ext)
      let (data, response) = try await URLSession.shared.data(from: link)
      #expect(response.mimeType == mime)
      #expect(data == expected)
    }
    let second = try MobileNote(card: one, destination: route)
    #expect(second.fingerprint == params["fldID"])
    #expect(!url.absoluteString.contains("base64"))
    #expect(params["fldID"]?.count == 64 && params["dupes"] == nil)
    #expect(!url.absoluteString.contains("+"))
    let nested = try callback(url)
    #expect(try fields(nested)["fldBack"] == "meal")
    #expect(!one.readyForMobile && !two.readyForMobile)
    await mobile.receive(try callback(nested), in: context)
    #expect(one.mobileAdded && two.mobileAdded)
    #expect(receiver.urls.map(\.path) == ["/addnote", "/sync"])
  }

  @Test func handoffUsesTheCaptureDownloadAndKeepsTheLegacyFingerprint() async throws {
    let store = try storage()
    let context = store.mainContext
    let receiver = Receiver()
    let mobile = delivery(receiver)
    var route = MobileDestination()
    route.wordAudio = "Audio"
    let card = try LocalCard.save(
      CardDraft(word: "cat"), finishing: true, replacing: nil,
      sources: ["cloud:paiboon"], mobile: route, in: context)
    WordAudioCapture().finish(card, in: context) { _ in
      .init(data: Data([1, 2, 3]), format: .mp3)
    }
    await mobile.start([card], in: context)
    let url = try #require(receiver.urls.first)
    let link = try #require(try fields(url)["fldAudio"].flatMap(URL.init(string:)))
    let (data, _) = try await URLSession.shared.data(from: link)
    #expect(data == Data([1, 2, 3]))
    let note = try MobileNote(card: card, destination: route)
    // SHA-256 of the original sorted JSON including data:audio/mpeg;base64,AQID.
    #expect(note.fingerprint == "05039f717179cb5f8bbb24b3c6b4b968c4d0bbbcc739b3ea1bca336ae56670aa")
    await mobile.receive(try callback(url), in: context)
    #expect(card.mobileAdded)
  }

  @Test func unrequestedMediaStopsBatchAndCannotBeResent() async throws {
    let store = try storage()
    let context = store.mainContext
    let receiver = Receiver()
    let mobile = delivery(receiver)
    var route = MobileDestination()
    route.wordAudio = "Audio"
    let card = try capture("rice", in: context, route: route)
    card.wordAudio = Data([3, 4])
    card.wordAudioFormat = "m4a"
    await mobile.start([card], in: context)
    let url = try #require(receiver.urls.first)
    let link = try #require(try fields(url)["fldAudio"].flatMap(URL.init(string:)))
    let unknown = link.deletingLastPathComponent().appending(path: "another.m4a")
    let (_, response) = try await URLSession.shared.data(from: unknown)
    #expect((response as? HTTPURLResponse)?.statusCode == 404)
    var head = URLRequest(url: link)
    head.httpMethod = "HEAD"
    let (_, metadata) = try await URLSession.shared.data(for: head)
    #expect(metadata.expectedContentLength == 2)
    await mobile.receive(try callback(url), in: context)
    #expect(!mobile.running && mobile.problem != nil)
    #expect(!card.mobileAdded && !card.readyForMobile)
    await mobile.receive(try callback(url), in: context)
    #expect(!card.mobileAdded)
    await mobile.start([card], in: context)
    #expect(receiver.urls.count == 1)
  }

  @Test func oneFieldCannotCarryTwoValues() throws {
    var route = MobileDestination()
    route.photo = "front"
    #expect(throws: MobileFailure.self) { try route.validate() }
  }

  @Test func onlyExplicitlyQueuedLocalCardsGetTheCurrentRoute() throws {
    let store = try storage()
    let context = store.mainContext
    let mobile = delivery(Receiver())
    func save(_ word: String, language: StudyLanguage = .thai, draft: Bool = false) throws
      -> LocalCard
    {
      try LocalCard.save(
        CardDraft(language: language, word: word, pronunciation: Data([2])), finishing: !draft,
        replacing: nil, in: context)
    }
    let local = try save("กิน")
    let disabled = try save("drift", language: .english)
    let draft = try save("น้ำ", draft: true)
    let pending = try save("กาแฟ")
    pending.pendingExport = Data([1])
    let previous = try save("ข้าว")
    previous.ankiID = UUID()
    let alreadyQueued = try capture("food", in: context)
    let original = alreadyQueued.mobileID
    let all = [local, disabled, draft, pending, previous, alreadyQueued]
    try mobile.enqueue(all, in: context)
    #expect(local.delivery == .phoneOnly)
    var route = MobileDestination()
    route.deck = "Study::Thai"
    mobile.options.routes["Thai"] = route
    #expect(local.delivery == .phoneOnly)
    try mobile.enqueue(all, in: context)
    let firstID = try #require(local.mobileID)
    mobile.options.routes["Thai"]?.deck = "Other"
    try mobile.enqueue(all, in: context)
    #expect(local.mobileID == firstID && local.readyForMobile)
    #expect(local.wordAudio == Data([2]))
    #expect(try local.destination() == route)
    #expect(alreadyQueued.mobileID == original)
    #expect(disabled.delivery == .phoneOnly && draft.delivery == nil)
    #expect(pending.delivery == .previousDelivery && previous.delivery == .previousDelivery)
    #expect(pending.pendingExport == Data([1]) && previous.ankiID != nil)
    #expect([disabled, draft, pending, previous].allSatisfy { $0.mobileID == nil })
  }

  @Test func onlyTheMobileQueueIsEligibleAfterReopeningTheLibrary() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    func open() throws -> ModelContainer {
      try ModelContainer(
        for: LocalCard.self, EditorRecovery.self, MobileReceipt.self,
        configurations: ModelConfiguration(
          url: folder.appending(path: "library.store"), cloudKitDatabase: .none))
    }
    do {
      let db = try open()
      let context = db.mainContext
      let old = try LocalCard.save(
        CardDraft(word: "กิน", pronunciation: Data([1, 2])), finishing: true, replacing: nil,
        in: context)
      old.pendingExport = Data([3, 4])
      let prior = try LocalCard.save(
        CardDraft(word: "น้ำ"), finishing: true, replacing: nil, in: context)
      prior.ankiID = UUID()
      _ = try capture("rice", in: context)
    }
    let db = try open()
    let context = db.mainContext
    let cards = try context.fetch(FetchDescriptor<LocalCard>())
    let receiver = Receiver()
    let mobile = delivery(receiver)
    mobile.options.routes["Thai"] = MobileDestination()
    try mobile.enqueue(cards, in: context)
    await mobile.start(cards, in: context)
    #expect(receiver.urls.count == 1)
    let url = try #require(receiver.urls.first)
    #expect(try fields(url)["fldFront"] == "ข้าว")
    await mobile.receive(try callback(url), in: context)
    #expect(!mobile.running && receiver.urls.count == 1)
    #expect(cards.filter { $0.delivery == .previousDelivery }.count == 2)
    let old = try #require(cards.first { $0.word == "กิน" })
    #expect(old.pendingExport == Data([3, 4]) && old.wordAudio == Data([1, 2]))
  }

  @Test func savedMobileRouteIncludesTranslation() throws {
    var route = MobileDestination()
    route.definition = ""
    route.translation = "Back"
    let store = try storage()
    let card = try LocalCard.save(
      CardDraft(word: "แมว", sentence: "แมวกินข้าว", translation: "The cat eats rice."),
      finishing: true, replacing: nil, mobile: route, in: store.mainContext)
    let note = try MobileNote(card: card, destination: card.destination())
    #expect(note.fields["Back"] == "The cat eats rice.")
  }

  @Test func catalogUnderstandsNamesRecordsAndOrderedFields() throws {
    let records = Data(
      #"{"profileName":"Test","decks":[{"name":"Thai"},"Thai","Japanese"],"noteTypes":[{"name":"Basic","fields":[{"name":"Front"},{"name":"Back"}]},"Other",["Term",["Word","Reading"]]]}"#
        .utf8)
    let catalog = try #require(MobileCatalog(response: records))
    #expect(catalog.profile == "Test")
    #expect(catalog.decks == ["Japanese", "Thai"])
    #expect(catalog.noteTypes["Basic"] == ["Front", "Back"])
    #expect(catalog.noteTypes["Other"] == [])
    #expect(catalog.noteTypes["Term"] == ["Word", "Reading"])
    let names = Data(
      #"{"deckNames":["Default"],"notetypes":["A"],"fields":{"A":["ข้าว","Meaning"]}}"#.utf8)
    #expect(MobileCatalog(response: names)?.noteTypes["A"] == ["ข้าว", "Meaning"])
    #expect(MobileCatalog(response: Data("{}".utf8)) == nil)
    #if DEBUG
      let summary = MobileCatalog.formatSummary(names)
      #expect(summary.contains("fields"))
      #expect(!summary.contains("Default"))
      #expect(!summary.contains("ข้าว"))
    #endif
  }

  @Test func changingNoteTypeResetsOnlyOnExplicitSelectionWithFields() throws {
    let data = Data(
      #"{"profile":"Study","notetypes":{"Vocabulary":["ID","Expression","Meaning","Reading","Word Audio"]}}"#
        .utf8)
    let catalog = try #require(MobileCatalog(response: data))
    var route = MobileDestination()
    route.wordAudio = "Audio"
    route.identity = "ID"
    route.selectNoteType("Basic", in: catalog)
    #expect(route.wordAudio == "Audio")
    route.selectNoteType("Vocabulary", in: catalog)
    #expect(route.word == "Expression")
    #expect(route.definition == "Meaning")
    #expect(route.reading == "Reading")
    #expect(route.wordAudio.isEmpty)
    #expect(route.identity.isEmpty)
    #expect(catalog.matches(route))
    route.profile = "Another"
    #expect(!catalog.matches(route))
    try route.validate()
  }

  @Test func catalogRequiresFreshMatchingReturnAndKeepsLastGoodSnapshot() async throws {
    let store = try storage()
    let context = store.mainContext
    let receiver = Receiver()
    let suite = "test.\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var revision = 1
    var reads = 0
    var response = Data(
      #"{"profile":"Study","decks":["Languages::Thai"],"notetypes":{"Basic":["Front","Back"]}}"#
        .utf8)
    let clipboard = MobileClipboard(
      revision: { revision },
      take: {
        reads += 1
        return response
      })
    let mobile = MobileDelivery(
      defaults: defaults, available: { true },
      foreground: { receiver.active }, clipboard: clipboard,
      open: {
        receiver.urls.append($0)
        return receiver.opens
      })
    mobile.options.routes["Thai"] = MobileDestination()
    await mobile.connect()
    await mobile.connect()
    #expect(receiver.urls.count == 1)
    let url = try #require(receiver.urls.first)
    #expect(url.path == "/infoForAdding")
    let first = try callback(url)
    #expect(first.host == "catalog")
    mobile.cancelConnection()
    await mobile.connect()
    let second = try callback(receiver.urls[1])
    revision += 1
    await mobile.receive(first, in: context)
    await mobile.receive(URL(string: "other://catalog/" + second.lastPathComponent)!, in: context)
    #expect(reads == 0)
    receiver.active = false
    await mobile.receive(second, in: context)
    #expect(reads == 0)
    receiver.active = true
    await mobile.activated(in: context)
    await mobile.receive(second, in: context)
    #expect(reads == 1)
    #expect(!mobile.connecting)
    let good = try #require(mobile.catalog)
    #expect(good.decks == ["Languages::Thai"])
    await mobile.connect()
    await mobile.receive(try callback(receiver.urls[2]), in: context)
    #expect(reads == 1)
    #expect(mobile.catalogError != nil)
    await mobile.connect()
    revision += 1
    response = Data("malformed".utf8)
    await mobile.receive(try callback(receiver.urls[3]), in: context)
    #expect(reads == 2)
    #expect(mobile.catalogError != nil)
    #expect(mobile.catalog == good)
    let restored = MobileDelivery(defaults: defaults)
    #expect(restored.catalog == good)
    #expect(restored.route(.thai) == MobileDestination())
    receiver.opens = false
    await mobile.connect()
    #expect(!mobile.connecting)
    #expect(mobile.catalogError != nil)
  }
}
