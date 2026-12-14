import Foundation
import MinekiCore

public enum StorageError: Error, Equatable {
  case sqlite(String)
  case unsupportedVersion
  case missingMedia(AudioFile)
  case missingNote(UUID)
  case notEditable(UUID)
}

public struct SharedMediaStore: MediaStore {
  private let directory: URL

  public init(directory: URL) throws {
    self.directory = directory
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  public func save(from temporaryURL: URL, format: AudioFile.Format) throws -> AudioFile {
    let file = AudioFile(format: format)
    let bytes = try Data(contentsOf: temporaryURL, options: .mappedIfSafe)
    guard !bytes.isEmpty else { throw StorageError.missingMedia(file) }
    try bytes.write(to: directory.appending(path: file.filename), options: .atomic)
    return file
  }

  public func url(for file: AudioFile) throws -> URL {
    let url = directory.appending(path: file.filename)
    guard FileManager.default.isReadableFile(atPath: url.path) else {
      throw StorageError.missingMedia(file)
    }
    return url
  }
}

/// Open the same App Group directory in the app and the extension.
/// Only the app's delivery worker mutates existing notes.
public actor SQLiteOutbox: OutboxStore, CatalogCache {
  private let db: SQLite
  public nonisolated let media: SharedMediaStore

  public init(directory: URL) throws {
    media = try SharedMediaStore(directory: directory.appending(path: "Media"))
    db = try SQLite(url: directory.appending(path: "Mineki.sqlite"))
  }

  private func payload(_ note: CapturedNote) throws -> String {
    for attachment in note.draft.attachments {
      if case .local(let file) = attachment.audio { _ = try media.url(for: file) }
    }
    return try encode(note)
  }

  public func enqueue(_ note: CapturedNote) throws {
    try db.run(
      "INSERT INTO notes(id, captured_at, payload, state) VALUES (?, ?, ?, ?)",
      [
        note.id.uuidString, String(note.capturedAt.timeIntervalSince1970), try payload(note),
        try encode(DeliveryState.pending),
      ])
  }

  public func outstanding() throws -> [OutboxItem] {
    try db.run(
      """
      SELECT payload, state FROM notes WHERE confirmed = 0 ORDER BY captured_at, rowid
      """
    ).map(decodeItem)
  }

  public func item(id: UUID) throws -> OutboxItem? {
    try db.run("SELECT payload, state FROM notes WHERE id = ?", [id.uuidString]).first.map(
      decodeItem)
  }

  public func setState(_ state: DeliveryState, for id: UUID) throws {
    let confirmed: Bool
    if case .confirmed = state { confirmed = true } else { confirmed = false }
    try db.run(
      "UPDATE notes SET state = ?, confirmed = ? WHERE id = ?",
      [
        try encode(state), confirmed ? "1" : "0", id.uuidString,
      ])
    guard db.changedRows == 1 else { throw StorageError.missingNote(id) }
  }

  public func saveResolvedAudio(_ note: CapturedNote) throws {
    try db.run(
      "UPDATE notes SET payload = ? WHERE id = ?", [try payload(note), note.id.uuidString])
    guard db.changedRows == 1 else { throw StorageError.missingNote(note.id) }
  }

  /// Commit a field repair or an explicit decision to omit unavailable audio.
  /// Preserve the capture day and delivery tag. Never reset an uncertain send.
  public func requeue(id: UUID, replacingDraft draft: NoteDraft) throws {
    guard
      let row = try db.run("SELECT payload, state FROM notes WHERE id = ?", [id.uuidString]).first
    else { throw StorageError.missingNote(id) }
    let item = try decodeItem(row)
    switch item.state {
    case .failed, .missingAudio: break
    default: throw StorageError.notEditable(id)
    }
    var note = item.note
    note.draft = draft
    try db.run(
      "UPDATE notes SET payload = ?, state = ? WHERE id = ? AND state = ? AND payload = ?",
      [try payload(note), try encode(DeliveryState.pending), id.uuidString, row[1], row[0]])
    guard db.changedRows == 1 else { throw StorageError.notEditable(id) }
  }

  public func saveCatalog(_ catalog: AnkiCatalog) throws { try save(catalog, key: "catalog") }
  public func cachedCatalog() throws -> AnkiCatalog? { try load("catalog") }
  public func saveSettings(_ settings: MiningSettings) throws { try save(settings, key: "mining") }
  public func settings() throws -> MiningSettings { try load("mining") ?? MiningSettings() }

  private func save(_ value: some Encodable, key: String) throws {
    try db.run(
      "INSERT OR REPLACE INTO settings(key, value) VALUES (?, ?)", [key, try encode(value)])
  }

  private func load<T: Decodable>(_ key: String) throws -> T? {
    guard let json = try db.run("SELECT value FROM settings WHERE key = ?", [key]).first?.first
    else { return nil }
    return try JSONDecoder().decode(T.self, from: Data(json.utf8))
  }

  private func encode(_ value: some Encodable) throws -> String {
    String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
  }

  private func decodeItem(_ row: [String]) throws -> OutboxItem {
    let decoder = JSONDecoder()
    return OutboxItem(
      note: try decoder.decode(CapturedNote.self, from: Data(row[0].utf8)),
      state: try decoder.decode(DeliveryState.self, from: Data(row[1].utf8)))
  }
}
