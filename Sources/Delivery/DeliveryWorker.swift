import AnkiConnect
import Foundation
import MinekiCore
import Outbox
import WordAudio

/// The app owns one worker. The extension only enqueues.
/// A network failure ends this pass and leaves durable progress for the next one.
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

  public func flush() async throws {
    guard !flushing else { return }
    flushing = true
    defer { flushing = false }

    try await client.sync()
    let catalog = try await refreshCatalog()
    var sent: [(UUID, Int64)] = []
    for item in try await store.outstanding() {
      try Task.checkCancellation()
      let note = item.note
      switch item.state {
      case .confirmed, .missingAudio, .conflict, .failed: continue
      case .sent(let id):
        // The initial sync also pushes any writes from a previous interrupted pass.
        let matches = try await client.findNotes(tag: note.deliveryTag)
        let state: DeliveryState =
          matches == [id]
          ? .confirmed(ankiNoteID: id) : .conflict("Could not verify previously sent note \(id)")
        try await store.setState(state, for: note.id)
        continue
      case .inFlight:
        // The add may have committed even if its HTTP response never arrived.
        let matches = try await client.findNotes(tag: note.deliveryTag)
        if matches.count > 1 {
          try await store.setState(.conflict("Multiple notes have this delivery tag"), for: note.id)
          continue
        }
        if let id = matches.first {
          try await store.setState(.confirmed(ankiNoteID: id), for: note.id)
          continue
        }
      case .pending: break
      }

      do {
        try catalog.validate(
          deck: note.draft.deck, noteType: note.draft.noteType,
          fields: Array(note.draft.fields.keys) + note.draft.attachments.map(\.field))
        switch try await preparer.prepare(note) {
        case .noMatch(let request):
          try await store.setState(.missingAudio(request), for: note.id)
        case .ready(let rendered):
          guard try await client.canAdd(rendered) else {
            try await store.setState(.conflict("Duplicate in Anki"), for: note.id)
            continue
          }
          for file in rendered.files { try await client.storeMediaFile(file) }
          try await store.setState(.inFlight, for: note.id)
          let id = try await client.add(rendered)
          try await store.setState(.sent(ankiNoteID: id), for: note.id)
          sent.append((note.id, id))
        }
      } catch let error as AnkiCatalog.MappingError {
        try await store.setState(.failed(error.localizedDescription), for: note.id)
      } catch AnkiError.invalidNote(let reason) {
        try await store.setState(.failed(reason), for: note.id)
      } catch StorageError.missingMedia(let file) {
        try await store.setState(.failed("Missing local audio: \(file.filename)"), for: note.id)
      }
    }
    guard !sent.isEmpty else { return }
    try await client.sync()
    for (uuid, id) in sent {
      try await store.setState(.confirmed(ankiNoteID: id), for: uuid)
    }
  }
}
