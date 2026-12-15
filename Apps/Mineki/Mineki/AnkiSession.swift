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

struct DesktopPronunciation: WordAudioResolver {
  let ankiEndpoint: URL
  let media: SharedMediaStore

  static func server(address: String, ankiEndpoint: URL?) throws -> LocalAudioServer {
    let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
    let url =
      address.isEmpty ? AnkiDiscovery.audioEndpoint(for: ankiEndpoint) : URL(string: address)
    guard let url else { throw LocalAudioServer.Failure.invalidEndpoint }
    return try LocalAudioServer(endpoint: url, verifyBeforeLookup: address.isEmpty)
  }

  func resolve(_ request: WordAudioRequest) async throws -> AudioFile? {
    if CloudAudio.handles(request) {
      guard let clip = try await CloudAudioSettings.load().fetch(request) else { return nil }
      return try await LocalAudioResolver.save(clip, to: media)
    }
    let address = UserDefaults.standard.string(forKey: "audio.endpoint") ?? ""
    let server = try Self.server(address: address, ankiEndpoint: ankiEndpoint)
    return try await LocalAudioResolver(server: server, media: media).resolve(request)
  }
}

enum SetupError: LocalizedError, Equatable {
  case address, disconnected, pending, destinationChanged, languageOff

  var errorDescription: String? {
    switch self {
    case .address: "Enter a Tailscale computer name or a private HTTPS URL."
    case .disconnected: "Connect to Anki and refresh the list of decks first."
    case .pending: "Finish syncing or remove queued notes before disconnecting."
    case .destinationChanged: "This card was saved for a different Anki server."
    case .languageOff: "Turn on Anki for this language in Settings first."
    }
  }
}

@MainActor @Observable
final class AnkiSession {
  let mobile = MobileDelivery()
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
  private(set) var ready = false
  private(set) var connecting = false
  private(set) var syncing = false
  var issue: String?
  /// When the last sync pass finished, and when the next automatic retry starts.
  private(set) var lastAttempt: Date?
  private(set) var nextRetry: Date?
  /// Each failed pass waits longer before the next one, up to the last delay.
  private let retryDelays: [Duration]
  private let deliveryRetryDelays: [Duration]?
  private var retryAttempt = 0
  private var retryTask: Task<Void, Never>?

  init(
    root: URL = URL.applicationSupportDirectory.appending(path: "Anki"),
    retryDelays: [Duration] = [
      .seconds(60), .seconds(120), .seconds(240), .seconds(480), .seconds(900),
    ],
    deliveryRetryDelays: [Duration]? = nil
  ) {
    self.root = root
    self.retryDelays = retryDelays
    self.deliveryRetryDelays = deliveryRetryDelays
    #if targetEnvironment(simulator)
      credentials = KeychainConnectionStore(profile: .development)
    #else
      credentials = KeychainConnectionStore(profile: .laptop)
    #endif
  }

  func restore(in context: ModelContext) async {
    guard !ready, !connecting else { return }
    connecting = true
    defer {
      connecting = false
      ready = true
    }
    do {
      if let connection = try await credentials.load() {
        try await open(connection, verify: false)
        await coordinator?.startMonitoring()
        requestSync(in: context)
      }
    } catch { issue = Self.message(error) }
  }

  func connect(address: String, key: String) async throws {
    connecting = true
    defer { connecting = false }
    let input = address.trimmingCharacters(in: .whitespacesAndNewlines)
    let manual = input.contains("://")
    let url: URL
    if manual {
      guard let address = URL(string: input),
        address.scheme?.lowercased() == "https"
          || (address.scheme == "http" && ["127.0.0.1", "localhost"].contains(address.host)),
        endpoint == nil || endpoint == address
      else { throw SetupError.address }
      url = address
    } else {
      guard endpoint == nil, key.isEmpty else { throw SetupError.address }
      url = try await AnkiDiscovery.find(input)
    }

    let connection = try AnkiConnection(endpoint: url, key: key)
    do {
      if manual {
        try await HTTPAnkiClient.checkConnection(at: url, key: key.isEmpty ? nil : key)
      }
      try await open(connection, verify: true)
    } catch AnkiError.remote(let message) where key.isEmpty && AnkiDiscovery.requiresKey(message) {
      throw AnkiDiscovery.Failure.keyRequired(url)
    }
    await coordinator?.startMonitoring()
  }

  /// Separate databases keep a mock server or a new laptop from receiving another queue.
  func open(_ connection: AnkiConnection, verify: Bool) async throws {
    let id = SHA256.hash(data: Data(connection.endpoint.absoluteString.utf8))
      .map { String(format: "%02x", $0) }.joined()
    let store = try SQLiteOutbox(directory: root.appending(path: id))
    let client = connection.client(media: store.media)
    let worker = DeliveryWorker(
      client: client, store: store,
      resolver: DesktopPronunciation(ankiEndpoint: connection.endpoint, media: store.media))
    if verify {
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
    let coordinator =
      deliveryRetryDelays.map { SyncCoordinator(worker: worker, retryDelays: $0) }
      ?? SyncCoordinator(worker: worker)
    self.coordinator = coordinator
    await reload()
  }

  func disconnect(in context: ModelContext) async throws {
    guard let store, !transferring, !syncing, try await store.outstanding().isEmpty,
      try context.fetchCount(Self.pending) == 0
    else { throw SetupError.pending }
    try await credentials.clear()
    cancelRetry()
    retryAttempt = 0
    await coordinator?.stop()
    coordinator = nil
    worker = nil
    self.store = nil
    settings = MiningSettings()
    endpoint = nil
    catalog = nil
    queue = []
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

  /// The active preset, or the last one saved, so turning Anki back on keeps the fields.
  func preset(for language: StudyLanguage) -> MiningPreset? {
    active(language) ?? settings.presets.last { $0.language == language.tag }
  }

  func setActive(_ preset: MiningPreset?, for language: StudyLanguage) async throws {
    guard let store, let catalog else { throw SetupError.disconnected }
    var updated = settings
    if let preset {
      guard preset.language == language.tag else { throw AnkiCatalog.MappingError.wrongLanguage }
      _ = try preset.compiled(in: catalog)
      updated.presets.removeAll { $0.id == preset.id }
      updated.presets.append(preset)
    }
    var ids = updated.activePresetIDs ?? [:]
    ids[language.tag.rawValue] = preset?.id
    updated.activePresetIDs = ids
    try await store.saveSettings(updated)
    settings = updated
  }

  func preview(_ draft: CardDraft, sources: [String]) throws -> AnkiPreview {
    guard let preset = active(draft.language), let catalog else { throw SetupError.disconnected }
    let note = try compose(draft, sources: sources, preset: preset, catalog: catalog, media: nil)
    return AnkiPreview(note: note, fields: catalog.noteTypes[preset.noteType]?.fields ?? [])
  }

  func export(
    _ draft: CardDraft, sources: [String] = [], capturedAt: Date = .now,
    pronunciationFormat: AudioFile.Format = .m4a
  ) throws -> Data? {
    guard let preset = active(draft.language) else { return nil }
    guard let catalog, let endpoint, let store else { throw SetupError.disconnected }
    let note = try compose(
      draft, sources: sources, preset: preset, catalog: catalog, media: store.media,
      pronunciationFormat: pronunciationFormat)
    return try JSONEncoder().encode(
      CardExport(
        destination: endpoint, note: CapturedNote(capturedAt: capturedAt, draft: note)))
  }

  /// Preview follows the same template and media mapping as delivery. Without
  /// a media store, the references stay in memory and no files are written.
  private func compose(
    _ draft: CardDraft, sources: [String], preset: MiningPreset, catalog: AnkiCatalog,
    media: SharedMediaStore?, pronunciationFormat: AudioFile.Format = .m4a
  ) throws -> NoteDraft {
    let definitions =
      (draft.selected + [draft.meaning.trimmingCharacters(in: .whitespacesAndNewlines)])
      .filter { !$0.isEmpty }.map {
        Definition(
          dictionary: "Mineki",
          html: NoteComposer.escape($0)
            .replacingOccurrences(of: "\n", with: "<br>"))
      }
    let entry = LookupEntry(
      profile: LanguageProfile(
        language: draft.language.tag, dictionaryIDs: [],
        audioSourceIDs: draft.wantsWordAudio ? sources : []),
      word: draft.minedWord, definitions: definitions)
    let download = draft.downloadedWord(from: sources)
    let format = download?.format ?? pronunciationFormat
    let pronunciation =
      try preset.destinations(for: .wordAudio).isEmpty
      ? nil
      : (draft.pronunciation ?? download?.data).map {
        try media?.save($0, format: format) ?? AudioFile(format: format)
      }
    let recording =
      try preset.destinations(for: .sentenceAudio).isEmpty
      ? nil : draft.recording.map { try media?.save($0, format: .m4a) ?? AudioFile(format: .m4a) }
    let photo =
      try preset.destinations(for: .photo).isEmpty
      ? nil : draft.photo.map { try media?.saveJPEG($0) ?? UUID() }
    return try NoteComposer.draft(
      for: entry, selecting: definitions, preset: preset, catalog: catalog,
      sentence: draft.sentence,
      translation: draft.translation?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
      recording: recording, photo: photo, pronunciation: pronunciation)
  }

  enum Delivery: Equatable {
    case phoneOnly, waiting, needsAttention, inAnki, mobileQueued, mobileUncertain, mobileDuplicate
  }

  /// Nil for drafts. Without a connection, a delivered card counts as in Anki.
  func delivery(of card: LocalCard) -> Delivery? {
    guard !card.isDraft else { return nil }
    if card.mobileID != nil {
      if card.mobileAdded { return .inAnki }
      if card.mobileDuplicate { return .mobileDuplicate }
      return card.mobileAttempt == nil ? .mobileQueued : .mobileUncertain
    }
    if card.pendingExport != nil { return .waiting }
    guard let id = card.ankiID else { return .phoneOnly }
    switch queue.first(where: { $0.note.id == id })?.state {
    case nil, .confirmed: return .inAnki
    case .pending, .inFlight, .sent: return .waiting
    case .missingAudio, .conflict, .needsVerification, .failed: return .needsAttention
    }
  }

  /// Queue a card saved while its language kept cards on this iPhone, using
  /// the language's current Anki fields and the day it was saved.
  func send(_ card: LocalCard, sources: [String], in context: ModelContext) throws {
    guard delivery(of: card) == .phoneOnly else { return }
    var draft = card.content
    let format = card.wordAudioFormat.flatMap(AudioFile.Format.init(rawValue:))
    if format != nil { draft.pronunciation = card.wordAudio }
    let sources =
      draft.wantsWordAudio && draft.pronunciation == nil ? card.wordAudioSources ?? sources : []
    guard
      let export = try export(
        draft, sources: sources, capturedAt: card.updatedAt, pronunciationFormat: format ?? .m4a)
    else {
      throw SetupError.languageOff
    }
    card.pendingExport = export
    if !sources.isEmpty { card.wordAudioSources = sources }
    do { try context.save() } catch {
      context.rollback()
      throw error
    }
  }

  private static var pending: FetchDescriptor<LocalCard> {
    FetchDescriptor(
      predicate: #Predicate { !$0.isDraft && $0.pendingExport != nil },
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
      var note = export.note
      if try await store.item(id: note.id) == nil {
        if note.needsWordAudio {
          await card.audioCapture?.value
          guard card.modelContext != nil, card.pendingExport == data else { continue }
          // The Library can change sources independently. Only promote the exact
          // request frozen in this export, even if the editor finished after Save.
          if let request = card.savedAudioRequest,
            note.draft.attachments.contains(where: { $0.audio == .pending(request) }),
            let bytes = card.wordAudio,
            let format = card.wordAudioFormat.flatMap(AudioFile.Format.init(rawValue:))
          {
            let file = try store.media.save(bytes, format: format)
            note.draft.attachments = note.draft.attachments.map {
              guard $0.audio == .pending(request) else { return $0 }
              return AudioAttachment(field: $0.field, audio: .local(file), slot: $0.slot)
            }
          }
        }
        try await store.enqueue(note)
      }
      card.ankiID = export.note.id
      card.ankiAudioField =
        export.note.draft.attachments.first(where: {
          if case .pending = $0.audio { return true }
          return false
        })?.field
      card.pendingExport = nil
      do { try context.save() } catch {
        context.rollback()
        throw error
      }
    }
  }

  /// Keep the library player usable after delivery, including a restart after a download.
  func copyPronunciations(in context: ModelContext) async throws {
    guard let store else { return }
    let query = FetchDescriptor<LocalCard>(
      predicate: #Predicate {
        $0.ankiAudioField != nil && $0.wordAudioFormat == nil
      })
    for card in try context.fetch(query) {
      guard let id = card.ankiID, let field = card.ankiAudioField,
        let item = try await store.item(id: id), card.modelContext != nil
      else { continue }
      if let attachment = item.note.draft.attachments.first(where: {
        $0.field == field && $0.slot != .sentenceAudio
      }),
        case .local(let file) = attachment.audio
      {
        card.wordAudio = try Data(contentsOf: store.media.url(for: file))
        card.wordAudioFormat = file.format.rawValue
        card.wordAudioIssue = nil
      } else if case .missingAudio = item.state {
        card.wordAudioIssue = .noMatch
      }
    }
    if context.hasChanges { try context.save() }
  }

  func requestSync(in context: ModelContext) {
    Task { await sync(in: context) }
  }

  func sync(in context: ModelContext) async {
    guard let coordinator else { return }
    cancelRetry()
    syncing = true
    defer {
      syncing = false
      lastAttempt = .now
      scheduleRetry(in: context)
    }
    do {
      try await transfer(in: context)
      await reload()
      try await coordinator.sync()
      issue = nil
    } catch { issue = Self.message(error) }
    await reload()
    do {
      try await copyPronunciations(in: context)
      // Anki has these notes and their audio is in the library, so the outbox
      // can let them go. Unreferenced media is removed after a day.
      try await store?.prune(confirmedBefore: .now, orphanedBefore: .now)
    } catch { issue = Self.message(error) }
    await reload()
  }

  /// Notes that a later pass could still deliver. Blocked notes wait for the user.
  var hasUndelivered: Bool {
    queue.contains {
      switch $0.state {
      case .pending, .inFlight, .sent, .needsVerification: true
      case .confirmed, .missingAudio, .conflict, .failed: false
      }
    }
  }

  private func cancelRetry() {
    retryTask?.cancel()
    retryTask = nil
    nextRetry = nil
  }

  /// Keep trying while notes are waiting, with longer pauses after each failure.
  private func scheduleRetry(in context: ModelContext) {
    guard issue != nil, hasUndelivered, coordinator != nil, !retryDelays.isEmpty else {
      if issue == nil { retryAttempt = 0 }
      return
    }
    let delay = retryDelays[min(retryAttempt, retryDelays.count - 1)]
    retryAttempt += 1
    nextRetry = .now.addingTimeInterval(
      Double(delay.components.seconds) + Double(delay.components.attoseconds) / 1e18)
    retryTask = Task { [weak self] in
      do { try await Task.sleep(for: delay) } catch { return }
      guard let self else { return }
      self.retryTask = nil
      await self.sync(in: context)
    }
  }

  /// Removing an unsent note puts its card back to "On iPhone only" so it can be sent again.
  func discard(_ item: OutboxItem, in context: ModelContext) async throws {
    guard let store else { throw SetupError.disconnected }
    try await store.discard(id: item.note.id)
    let id: UUID? = item.note.id
    let cards = try context.fetch(
      FetchDescriptor<LocalCard>(predicate: #Predicate { $0.ankiID == id }))
    for card in cards {
      card.ankiID = nil
      card.ankiAudioField = nil
    }
    do { try context.save() } catch {
      context.rollback()
      throw error
    }
    await reload()
  }

  func reload() async {
    guard let store else { return }
    do {
      queue = try await store.outstanding()
      catalog = try await store.cachedCatalog()
    } catch { issue = Self.message(error) }
  }

  static func message(_ error: Error) -> String {
    switch error {
    case StorageError.invalidJPEG:
      "The photo couldn’t be saved for Anki. Choose another photo or remove it."
    case AnkiError.remote(let message) where AnkiDiscovery.requiresKey(message):
      "Check the API key in the AnkiConnect settings on your computer."
    case AnkiError.remote(let message): message
    case AnkiError.http(let status): "AnkiConnect returned HTTP \(status)."
    case AnkiError.incompatibleVersion: "AnkiConnect version 6 or newer is required."
    case AnkiError.invalidResponse: "The server did not return a valid AnkiConnect response."
    case AnkiConnection.Failure.invalidEndpoint: SetupError.address.localizedDescription
    case AnkiConnection.Failure.keychain(let code): "Couldn’t access the Keychain (\(code))."
    case let network as URLError
    where [
      .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
      .dnsLookupFailed, .notConnectedToInternet,
    ].contains(network.code):
      "Couldn’t reach Anki. Check that Tailscale is connected on this iPhone and Anki is open on your computer. (\(network.localizedDescription))"
    default: error.localizedDescription
    }
  }
}
