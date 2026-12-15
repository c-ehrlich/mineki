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
    return MobileDelivery(defaults: defaults, available: { true }, foreground: { receiver.active })
    {
      receiver.urls.append($0)
      return receiver.opens
    }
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
    #expect(AnkiSession().delivery(of: copy) == .mobileDuplicate)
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
    route.wordAudio = "WordAudio"
    route.identity = "ID"
    let one = try capture("<rice> & tea", in: context, route: route)
    let two = try capture("meal", in: context, route: route)
    one.wordAudio = Data([251, 255])
    one.wordAudioFormat = "mp3"
    one.photo = Data([1])
    one.recording = Data([2])
    one.sentence = "a\nb"
    await mobile.start([one, two], in: context)
    let url = try #require(receiver.urls.first)
    #expect(url.path == "/addnote")
    let params = try fields(url)
    #expect(params["deck"] == route.deck && params["profile"] == route.profile)
    #expect(params["fldBack"] == "&lt;rice&gt; &amp; tea")
    #expect(params["fldSentence"] == "a<br>b")
    #expect(params["fldPhoto & caption"] == "data:image/jpeg;base64,AQ==")
    #expect(params["fldSentence Audio"] == "data:audio/mp4;base64,Ag==")
    #expect(params["fldWordAudio"] == "data:audio/mpeg;base64,+/8=")
    #expect(params["fldID"]?.count == 64 && params["dupes"] == nil)
    #expect(!url.absoluteString.contains("+"))
    let nested = try callback(url)
    #expect(try fields(nested)["fldBack"] == "meal")
    #expect(!one.readyForMobile && !two.readyForMobile)
    await mobile.receive(try callback(nested), in: context)
    #expect(one.mobileAdded && two.mobileAdded)
    #expect(receiver.urls.map(\.path) == ["/addnote", "/sync"])
  }

  @Test func oneFieldCannotCarryTwoValues() throws {
    var route = MobileDestination()
    route.photo = "front"
    #expect(throws: MobileFailure.self) { try route.validate() }
  }
}
