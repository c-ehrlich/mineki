import AnkiConnect
import Foundation
import MinekiCore
import Outbox
import WordAudio

/// The app owns one worker. The extension only enqueues.
/// Anki failures end the pass. An audio outage can still allow other cards through.
public actor DeliveryWorker {
  private let client: any AnkiClient & CatalogProvider
  private let store: any OutboxStore & CatalogCache
  private let preparer: NotePreparer
  private var flushing = false

  public init(
    client: any AnkiClient & CatalogProvider, store: any OutboxStore & CatalogCache,
    resolver: any WordAudioResolver
  ) {
    self.client = client
    self.store = store
    preparer = NotePreparer(resolver: resolver, checkpoint: store)
  }

  @discardableResult
  public func refreshCatalog() async throws -> AnkiCatalog {
    let catalog = try await client.fetchCatalog()
    try await store.saveCatalog(catalog)
    return catalog
  }

  public func flushIfNeeded() async throws {
    let hasWork = try await store.outstanding().contains { item in
      switch item.state {
      case .pending, .inFlight, .sent, .needsVerification: true
      case .conflict, .failed, .missingAudio, .confirmed: false
      }
    }
    if hasWork { try await flush() }
  }

  public func flush() async throws {
    guard !flushing else { return }
    flushing = true
    defer { flushing = false }

    try await client.sync()
    let catalog = try await refreshCatalog()
    var sent: [(UUID, Int64)] = []
    var audioFailure: LocalAudioServer.Failure?
    for item in try await store.outstanding() {
      try Task.checkCancellation()
      let note = item.note
      switch item.state {
      case .confirmed, .missingAudio, .conflict, .failed: continue
      case .sent, .needsVerification, .inFlight:
        // The initial sync pushes writes from interrupted passes. Reconcile any
        // uncertain send before retrying, even if its old field mapping is invalid.
        let matches = try await client.findNotes(tag: note.deliveryTag)
        let expected: Int64?
        switch item.state {
        case .sent(let id): expected = id
        case .needsVerification(let id): expected = id
        default: expected = nil
        }
        if matches.count == 1, let id = matches.first, expected == nil || expected == id {
          try await store.setState(.confirmed(ankiNoteID: id), for: note.id)
          continue
        }
        guard item.state == .inFlight && matches.isEmpty else {
          try await store.setState(.needsVerification(expectedID: expected), for: note.id)
          continue
        }
      case .pending:
        // Avoid waiting on the same unreachable desktop for every word.
        if note.needsWordAudio, audioFailure == .unreachable || audioFailure == .invalidEndpoint {
          continue
        }
        guard try await store.claim(note) else { continue }
      }

      var attemptedAdd = false
      do {
        var fieldNames = Array(note.draft.fields.keys) + note.draft.attachments.map(\.field)
        if let layouts = note.draft.mediaFields { fieldNames += layouts.keys }
        if let photo = note.draft.photo { fieldNames.append(photo.field) }
        try catalog.validate(
          deck: note.draft.deck, noteType: note.draft.noteType,
          fields: fieldNames)
        switch try await preparer.prepare(note) {
        case .noMatch(let request):
          try await store.setState(.missingAudio(request), for: note.id)
        case .ready(let rendered):
          guard try await client.canAdd(rendered) else {
            try await store.setState(.conflict("Duplicate in Anki"), for: note.id)
            continue
          }
          for file in rendered.files { try await client.storeMediaFile(file) }
          try Task.checkCancellation()
          attemptedAdd = true
          let id = try await client.add(rendered)
          try await store.setState(.sent(ankiNoteID: id), for: note.id)
          sent.append((note.id, id))
        }
      } catch  where attemptedAdd {
        // Leave the claim in place until the delivery tag has been checked.
        throw error
      } catch let failure as LocalAudioServer.Failure {
        try await store.setState(.pending, for: note.id)
        audioFailure = failure
      } catch let error as AnkiCatalog.MappingError {
        try await store.setState(.failed(error.localizedDescription), for: note.id)
      } catch AnkiError.invalidNote(let reason) {
        try await store.setState(.failed(reason), for: note.id)
      } catch StorageError.missingMedia(let file) {
        try await store.setState(.failed("Missing local media: \(file.filename)"), for: note.id)
      } catch {
        // No add was attempted, so this note is still safe to edit.
        try await store.setState(.pending, for: note.id)
        throw error
      }
    }
    if !sent.isEmpty { try await client.sync() }
    for (uuid, id) in sent {
      try await store.setState(.confirmed(ankiNoteID: id), for: uuid)
    }
    if let audioFailure { throw audioFailure }
  }
}
