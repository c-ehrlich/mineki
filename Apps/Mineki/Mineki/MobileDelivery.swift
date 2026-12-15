import Foundation
import Observation
import SwiftData
import UIKit

/// Independent of the Library. Deleting a capture must not forget a handoff.
@Model
final class MobileReceipt {
  @Attribute(.unique) var fingerprint: String
  var attempt: UUID

  init(fingerprint: String, attempt: UUID) {
    self.fingerprint = fingerprint
    self.attempt = attempt
  }
}

extension LocalCard {
  enum Delivery: Equatable {
    case phoneOnly, previousDelivery, mobileQueued, mobileUncertain, mobileDuplicate, inAnki
  }

  var delivery: Delivery? {
    guard !isDraft else { return nil }
    // A previous delivery may already have reached Anki. Never silently requeue it.
    if pendingExport != nil || ankiID != nil { return .previousDelivery }
    if mobileAdded { return .inAnki }
    if mobileDuplicate { return .mobileDuplicate }
    if mobileAttempt != nil { return .mobileUncertain }
    return mobileID == nil ? .phoneOnly : .mobileQueued
  }

  var readyForMobile: Bool { delivery == .mobileQueued }

  func destination() throws -> MobileDestination {
    guard let mobileDestination else { throw MobileFailure.route }
    return try JSONDecoder().decode(MobileDestination.self, from: mobileDestination)
  }
}

struct MobileOptions: Codable {
  var routes: [String: MobileDestination] = [:]
  var groupSize = 1
  var syncAfter = false
}

@MainActor @Observable
final class MobileDelivery {
  typealias Open = @MainActor (URL) async -> Bool
  static let scheme = (Bundle.main.bundleIdentifier ?? "com.cehrlich.mineki") + ".anki"
  private let defaults: UserDefaults
  private let open: Open
  private let available: () -> Bool
  private let foreground: () -> Bool
  private let clipboard: MobileClipboard
  private static let catalogKey = "anki.mobile.catalog"
  private(set) var catalog: MobileCatalog?
  private(set) var catalogError: String?
  #if DEBUG
    private(set) var catalogFormat: String?
  #endif
  private var request: (token: UUID, revision: Int)?
  private var returned = false
  var connecting: Bool { request != nil }

  private static let settingsKey = "anki.mobile.settings"
  var options: MobileOptions {
    didSet {
      if let data = try? JSONEncoder().encode(options) {
        defaults.set(data, forKey: Self.settingsKey)
      }
    }
  }

  init(
    defaults: UserDefaults = .standard,
    available: @escaping @MainActor () -> Bool = {
      UIApplication.shared.canOpenURL(URL(string: "anki://")!)
    },
    foreground: @escaping @MainActor () -> Bool = {
      UIApplication.shared.applicationState == .active
    },
    clipboard: MobileClipboard = MobileClipboard(),
    open: @escaping Open = { await UIApplication.shared.open($0) }
  ) {
    self.defaults = defaults
    self.available = available
    self.foreground = foreground
    self.open = open
    self.clipboard = clipboard
    catalog = defaults.data(forKey: Self.catalogKey).flatMap {
      try? JSONDecoder().decode(MobileCatalog.self, from: $0)
    }
    options =
      defaults.data(forKey: Self.settingsKey).flatMap {
        try? JSONDecoder().decode(MobileOptions.self, from: $0)
      } ?? MobileOptions()
  }

  func connect() async {
    guard !running, !connecting else { return }
    let token = UUID()
    let callback = "\(Self.scheme)://catalog/\(token.uuidString)"
    guard available(), let url = try? MobileNote.url("infoForAdding", ["x-success": callback])
    else {
      catalogError = MobileFailure.unavailable.localizedDescription
      return
    }
    catalogError = nil
    #if DEBUG
      catalogFormat = nil
    #endif
    request = (token, clipboard.revision())
    if !(await open(url)), request?.token == token {
      cancelConnection()
      catalogError = MobileFailure.unavailable.localizedDescription
    }
  }

  func cancelConnection() {
    request = nil
    returned = false
  }

  private func finishConnection() {
    guard returned, let request, foreground() else { return }
    cancelConnection()
    guard clipboard.revision() != request.revision, let data = clipboard.take() else {
      catalogError = "No list received. Try again and allow pasting from AnkiMobile."
      return
    }
    #if DEBUG
      catalogFormat = MobileCatalog.formatSummary(data)
    #endif
    guard let snapshot = MobileCatalog(response: data),
      let stored = try? JSONEncoder().encode(snapshot)
    else {
      catalogError = "Couldn’t read the list from AnkiMobile. You can still enter names manually."
      return
    }
    catalog = snapshot
    defaults.set(stored, forKey: Self.catalogKey)
  }

  private var run: UUID?
  private var remaining: [LocalCard] = []
  private var media: MobileMediaServer?
  private var waiting: UUID?
  private var resumeOnActivation = false
  private var started = Date()
  private var added = 0
  private var skipped = 0
  private var batchOptions = MobileOptions()
  private(set) var message: String?
  private(set) var problem: String?
  var running: Bool { run != nil }

  func route(_ language: StudyLanguage) -> MobileDestination? {
    options.routes[language.rawValue]
  }

  func destinationForLocalCard(_ card: LocalCard) -> MobileDestination? {
    guard card.delivery == .phoneOnly, let language = StudyLanguage(rawValue: card.language) else {
      return nil
    }
    return route(language)
  }

  /// Only an explicit Library action can queue a card saved before setup.
  func enqueue(_ cards: [LocalCard], in context: ModelContext) throws {
    guard !running else { throw MobileFailure.interrupted }
    let routes = try cards.compactMap { card -> (LocalCard, Data)? in
      guard card.modelContext === context, let route = destinationForLocalCard(card) else {
        return nil
      }
      try route.validate()
      return (card, try JSONEncoder().encode(route))
    }
    for (card, data) in routes {
      card.mobileID = UUID()
      card.mobileDestination = data
    }
    if !routes.isEmpty { try save(context) }
  }

  func start(_ cards: [LocalCard], in context: ModelContext) async {
    guard !running else { return }
    cancelConnection()
    remaining = cards.filter(\.readyForMobile).sorted { $0.updatedAt < $1.updatedAt }
    guard !remaining.isEmpty else { return }
    guard available() else {
      problem = MobileFailure.unavailable.localizedDescription
      return
    }
    batchOptions = options
    started = Date()
    run = UUID()
    added = 0
    skipped = 0
    problem = nil
    message = "Preparing \(remaining.count) cards…"
    await advance(in: context)
  }

  func stop() {
    if waiting != nil {
      problem = "Check the tagged notes in AnkiMobile. Mineki won’t resend them."
    }
    message = "Stopped after \(added) added."
    clear()
  }

  private func clear() {
    media?.stop()
    media = nil
    remaining = []
    waiting = nil
    resumeOnActivation = false
    run = nil
  }

  private func save(_ context: ModelContext) throws {
    do { try context.save() } catch {
      context.rollback()
      throw error
    }
  }

  private func advance(in context: ModelContext) async {
    guard let current = run, waiting == nil else { return }
    do {
      var group: [(LocalCard, MobileNote)] = []
      let size = [1, 2, 5].contains(batchOptions.groupSize) ? batchOptions.groupSize : 1
      while let card = remaining.first, group.count < size {
        guard card.modelContext != nil, card.readyForMobile else { throw MobileFailure.interrupted }
        let destination = try card.destination()
        if !destination.wordAudio.isEmpty { await card.audioCapture?.value }
        guard run == current else { return }
        guard card.modelContext != nil, card.readyForMobile else { throw MobileFailure.interrupted }
        let note = try MobileNote(card: card, destination: destination)
        let digest = note.fingerprint
        // Never treat a queued sibling as delivered until its handoff has been saved.
        if group.contains(where: { $0.1.fingerprint == digest }) { break }
        remaining.removeFirst()
        let prior = FetchDescriptor<MobileReceipt>(
          predicate: #Predicate { $0.fingerprint == digest })
        if try context.fetchCount(prior) > 0 {
          card.mobileDuplicate = true
          try save(context)
          skipped += 1
        } else {
          group.append((card, note))
        }
      }
      guard !group.isEmpty else {
        let seconds = Date().timeIntervalSince(started).formatted(
          .number.precision(.fractionLength(1)))
        message = "\(added) added · \(skipped) identical skipped · \(seconds)s"
        let sync = batchOptions.syncAfter && added > 0
        clear()
        if sync {
          let url = try MobileNote.url("sync")
          if !(await open(url)) { problem = "Notes added. Start sync in AnkiMobile." }
        }
        return
      }
      guard foreground() else {
        remaining.insert(contentsOf: group.map(\.0), at: 0)
        resumeOnActivation = true
        return
      }
      let token = UUID()
      let files = group.flatMap { $0.1.files.values }
      let root: URL?
      if files.isEmpty {
        root = nil
      } else {
        let server = try MobileMediaServer(files)
        media = server
        root = try await server.start()
        guard run == current else { return }
        guard foreground() else { throw MobileFailure.interrupted }
      }
      var url = URL(string: "\(Self.scheme)://added/\(token.uuidString)")!
      for (_, note) in group.reversed() { url = try note.url(returningTo: url, mediaRoot: root) }
      // Persist the whole group BEFORE leaving Mineki. No return means uncertain,
      // including a crash after Anki added a note but before the success callback.
      guard group.allSatisfy({ $0.0.modelContext != nil && $0.0.readyForMobile }) else {
        throw MobileFailure.interrupted
      }
      for (card, note) in group {
        card.mobileAttempt = token
        context.insert(MobileReceipt(fingerprint: note.fingerprint, attempt: token))
      }
      try save(context)
      waiting = token
      message = "\(added) added · Waiting for AnkiMobile…"
      let opened = await open(url)
      guard !opened, waiting == token, run == current else { return }
      // UIKit explicitly refused to open the URL. This is the only safe retry.
      let receipts = try context.fetch(
        FetchDescriptor<MobileReceipt>(predicate: #Predicate { $0.attempt == token }))
      for receipt in receipts { context.delete(receipt) }
      for (card, _) in group where card.mobileAttempt == token { card.mobileAttempt = nil }
      try save(context)
      throw MobileFailure.unavailable
    } catch {
      guard run == current else { return }
      problem = error.localizedDescription
      message = "Stopped after \(added) added."
      clear()
    }
  }

  func activated(in context: ModelContext) async {
    finishConnection()
    guard resumeOnActivation else { return }
    resumeOnActivation = false
    await advance(in: context)
  }

  func receive(_ url: URL, in context: ModelContext) async {
    guard url.scheme == Self.scheme, url.pathComponents.count == 2,
      let token = UUID(uuidString: url.lastPathComponent)
    else { return }
    if url.host == "catalog", request?.token == token {
      returned = true
      finishConnection()
      return
    }
    guard url.host == "added" else { return }
    do {
      let cards = try context.fetch(
        FetchDescriptor<LocalCard>(predicate: #Predicate { $0.mobileAttempt == token }))
      guard !cards.isEmpty else { return }
      // A callback alone cannot verify an attachment. Never replay an uncertain group.
      if waiting == token {
        if let media, !media.complete {
          stop()
          problem =
            "AnkiMobile didn’t fetch all attachments. Check the tagged notes before continuing. Mineki won’t resend them."
          return
        }
        media?.stop()
        media = nil
      } else {
        // After a restart we no longer have the server's download receipts.
        for card in cards {
          let note = try MobileNote(card: card, destination: card.destination())
          guard note.files.isEmpty else { return }
        }
      }
      for card in cards {
        card.mobileAttempt = nil
        card.mobileAdded = true
      }
      try save(context)
      // A late callback can settle its own cards, never start or advance another batch.
      guard waiting == token else { return }
      waiting = nil
      added += cards.count
      if foreground() { await advance(in: context) } else { resumeOnActivation = true }
    } catch {
      problem = error.localizedDescription
      clear()
    }
  }
}
