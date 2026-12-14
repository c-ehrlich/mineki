import AnkiConnect
import Composer
import CryptoKit
import Delivery
import Dictionaries
import Foundation
import MinekiCore
import Observation
import Outbox
import SwiftData
import WordAudio

/// Saved atomically with LocalCard. The same UUID is used after any interruption.
struct CardExport: Codable {
  let destination: URL
  let note: CapturedNote
}

private struct NoPronunciationSource: WordAudioResolver {
  func resolve(_ request: WordAudioRequest) async throws -> AudioFile? { nil }
}

enum SetupError: LocalizedError {
  case address, disconnected, pending, invalidMapping, destinationChanged

  var errorDescription: String? {
    switch self {
    case .address: "Enter an HTTPS address or the loopback address of a local server."
    case .disconnected: "Connect to Anki and refresh the list of decks first."
    case .pending: "Finish syncing or remove queued notes before disconnecting."
    case .invalidMapping: "Choose different fields for the word, meaning and recording."
    case .destinationChanged: "This card was saved for a different Anki server."
    }
  }
}

@MainActor @Observable
final class AnkiSession {
  private let root: URL
  private let credentials: KeychainConnectionStore
  private var worker: DeliveryWorker?
  private var coordinator: SyncCoordinator?
  private var transferring = false
  private(set) var store: SQLiteOutbox?
  private(set) var endpoint: URL?
  private(set) var settings = MiningSettings()
  private(set) var catalog: AnkiCatalog?
  private(set) var queue: [OutboxItem] = []
  private(set) var history: [OutboxItem] = []
  private(set) var ready = false
  private(set) var connecting = false
  private(set) var syncing = false
  var issue: String?

  init(root: URL = URL.applicationSupportDirectory.appending(path: "Anki")) {
    self.root = root
    #if targetEnvironment(simulator)
      credentials = KeychainConnectionStore(profile: .development)
    #else
      credentials = KeychainConnectionStore(profile: .laptop)
    #endif
  }

  func restore(in context: ModelContext) async {
    guard !ready, !connecting else { return }
    connecting = true
    defer { connecting = false; ready = true }
    do {
      if let connection = try await credentials.load() {
        try await open(connection, verify: false)
        requestSync(in: context)
      }
    } catch { issue = Self.message(error) }
  }

  func connect(address: String, key: String) async throws {
    guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
          url.scheme?.lowercased() == "https" || (url.scheme == "http" && ["127.0.0.1", "localhost"].contains(url.host)),
          endpoint == nil || endpoint == url else { throw SetupError.address }
    connecting = true
    defer { connecting = false }
    try await open(AnkiConnection(endpoint: url, key: key), verify: true)
  }

  /// Separate databases keep a mock server or a new laptop from receiving another queue.
  private func open(_ connection: AnkiConnection, verify: Bool) async throws {
    let id = SHA256.hash(data: Data(connection.endpoint.absoluteString.utf8))
      .map { String(format: "%02x", $0) }.joined()
    let store = try SQLiteOutbox(directory: root.appending(path: id))
    let client = connection.client(media: store.media)
    let worker = DeliveryWorker(client: client, store: store, resolver: NoPronunciationSource())
    if verify {
      try await client.checkConnection()
      try await worker.refreshCatalog()
    }
    let catalog = try await store.cachedCatalog()
    let settings = try await store.settings()
    if verify { try await credentials.save(connection) }
    await coordinator?.stop()
    self.endpoint = connection.endpoint
    self.catalog = catalog
    self.settings = settings
    self.store = store
    self.worker = worker
    self.issue = nil
    let coordinator = SyncCoordinator(worker: worker)
    self.coordinator = coordinator
    await reload()
    await coordinator.startMonitoring()
  }

  func disconnect(in context: ModelContext) async throws {
    guard let store, !transferring, !syncing, try await store.outstanding().isEmpty,
          try context.fetchCount(Self.pending) == 0 else { throw SetupError.pending }
    try await credentials.clear()
    await coordinator?.stop()
    coordinator = nil
    worker = nil
    self.store = nil
    settings = MiningSettings()
    endpoint = nil
    catalog = nil
    queue = []
    history = []
    issue = nil
  }

  func refreshCatalog() async throws {
    guard let worker else { throw SetupError.disconnected }
    connecting = true
    defer { connecting = false }
    catalog = try await worker.refreshCatalog()
    issue = nil
  }

  func active(_ language: StudyLanguage) -> MiningPreset? {
    let id = settings.activePresetIDs?[language.tag.rawValue]
    return settings.presets.first { $0.language == language.tag && $0.id == id }
  }

  func setActive(_ preset: MiningPreset?, for language: StudyLanguage) async throws {
    guard let store, let catalog else { throw SetupError.disconnected }
    var updated = settings
    if let preset {
      guard preset.language == language.tag else { throw AnkiCatalog.MappingError.wrongLanguage }
      let fields = [preset.expression, preset.definition, preset.recording].compactMap { $0 }
      guard Set(fields).count == fields.count else { throw SetupError.invalidMapping }
      try catalog.validate(deck: preset.deck, noteType: preset.noteType, fields: fields)
      updated.presets.removeAll { $0.id == preset.id }
      updated.presets.append(preset)
    }
    var ids = updated.activePresetIDs ?? [:]
    ids[language.tag.rawValue] = preset?.id
    updated.activePresetIDs = ids
    try await store.saveSettings(updated)
    settings = updated
  }

  /// The capture editor currently supplies plain text. Escape it exactly once.
  func export(_ draft: CardDraft, capturedAt: Date = .now) throws -> Data? {
    guard let preset = active(draft.language) else { return nil }
    guard let catalog, let endpoint, let store else { throw SetupError.disconnected }
    let definitions = (draft.selected + [draft.meaning.trimmingCharacters(in: .whitespacesAndNewlines)])
      .filter { !$0.isEmpty }.map {
        Definition(dictionary: "Mineki", html: NoteComposer.escape($0)
          .replacingOccurrences(of: "\n", with: "<br>"))
      }
    let entry = LookupEntry(
      profile: LanguageProfile(language: draft.language.tag, dictionaryIDs: []),
      word: Word(expression: draft.term), definitions: definitions)
    var note = try NoteComposer.draft(for: entry, selecting: definitions, preset: preset, catalog: catalog)
    if let recording = draft.recording, let field = preset.recording {
      let file = try store.media.save(recording, format: .m4a)
      note.attachments.append(AudioAttachment(field: field, audio: .local(file)))
    }
    return try JSONEncoder().encode(CardExport(
      destination: endpoint, note: CapturedNote(capturedAt: capturedAt, draft: note)))
  }

  private static var pending: FetchDescriptor<LocalCard> {
    FetchDescriptor(predicate: #Predicate { !$0.isDraft && $0.pendingExport != nil },
                    sortBy: [SortDescriptor(\.updatedAt)])
  }

  /// Commit SQLite first. If the app stopped before the SwiftData acknowledgement,
  /// the existing row (including a confirmed one) is already authoritative.
  func transfer(in context: ModelContext) async throws {
    guard let store, !transferring else { return }
    transferring = true
    defer { transferring = false }
    var query = Self.pending
    query.fetchLimit = 1
    while let card = try context.fetch(query).first, let data = card.pendingExport {
      let export = try JSONDecoder().decode(CardExport.self, from: data)
      guard export.destination == endpoint else { throw SetupError.destinationChanged }
      if try await store.item(id: export.note.id) == nil { try await store.enqueue(export.note) }
      card.ankiID = export.note.id
      card.pendingExport = nil
      do { try context.save() } catch { context.rollback(); throw error }
    }
  }

  func requestSync(in context: ModelContext) {
    Task { await sync(in: context) }
  }

  func sync(in context: ModelContext) async {
    guard let coordinator else { return }
    syncing = true
    defer { syncing = false }
    do {
      try await transfer(in: context)
      await reload()
      try await coordinator.sync()
      issue = nil
    } catch { issue = Self.message(error) }
    await reload()
  }

  func reload() async {
    guard let store else { return }
    do {
      queue = try await store.outstanding()
      history = try await store.history()
      catalog = try await store.cachedCatalog()
    } catch { issue = Self.message(error) }
  }

  static func message(_ error: Error) -> String {
    switch error {
    case AnkiError.remote(let message): message
    case AnkiError.http(let status): "AnkiConnect returned HTTP \(status)."
    case AnkiError.incompatibleVersion: "AnkiConnect version 6 or newer is required."
    case AnkiError.invalidResponse: "The server did not return a valid AnkiConnect response."
    case AnkiConnection.Failure.invalidEndpoint: SetupError.address.localizedDescription
    case AnkiConnection.Failure.keychain(let code): "Couldn’t access the Keychain (\(code))."
    default: error.localizedDescription
    }
  }
}
