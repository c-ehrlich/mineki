import Foundation
import MinekiCore

public enum StorageError: Error, Equatable {
  case sqlite(String)
  case unsupportedVersion
  case missingMedia(MediaFile)
  case invalidJPEG
  case missingNote(UUID)
  case notEditable(UUID)
}

public struct SharedMediaStore: MediaStore {
  fileprivate let directory: URL

  public init(directory: URL) throws {
    self.directory = directory
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  public func save(from temporaryURL: URL, format: AudioFile.Format) throws -> AudioFile {
    try save(Data(contentsOf: temporaryURL, options: .mappedIfSafe), format: format)
  }

  public func save(_ bytes: Data, format: AudioFile.Format) throws -> AudioFile {
    let file = AudioFile(format: format)
    guard !bytes.isEmpty else { throw StorageError.missingMedia(.audio(file)) }
    try bytes.write(to: directory.appending(path: file.filename), options: .atomic)
    return file
  }

  public func saveJPEG(_ data: Data) throws -> UUID {
    guard data.starts(with: [0xff, 0xd8, 0xff]), data.suffix(2) == Data([0xff, 0xd9])
    else { throw StorageError.invalidJPEG }
    let id = UUID()
    try data.write(to: directory.appending(path: MediaFile.photo(id).filename), options: .atomic)
    return id
  }

  public func url(for file: AudioFile) throws -> URL { try url(for: .audio(file)) }

  public func url(for file: MediaFile) throws -> URL {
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
    for file in note.draft.localMedia { _ = try media.url(for: file) }
    return try encode(note)
  }

  public func enqueue(_ note: CapturedNote) throws {
    try db.write {
      _ = try db.run(
        "INSERT INTO notes(id, captured_at, payload, state) VALUES (?, ?, ?, ?)",
        [
          note.id.uuidString, String(note.capturedAt.timeIntervalSince1970), try payload(note),
          try encode(DeliveryState.pending),
        ])
    }
  }

  public func claim(_ note: CapturedNote) throws -> Bool {
    try db.write {
      guard try item(id: note.id) == OutboxItem(note: note, state: .pending) else { return false }
      try setState(.inFlight, for: note.id)
      return true
    }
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
      "UPDATE notes SET state = ?, confirmed = ?, confirmed_at = NULLIF(?, '') WHERE id = ?",
      [
        try encode(state), confirmed ? "1" : "0",
        confirmed ? String(Date.now.timeIntervalSince1970) : "", id.uuidString,
      ])
    guard db.changedRows == 1 else { throw StorageError.missingNote(id) }
  }

  public func saveResolvedAudio(_ note: CapturedNote) throws {
    try db.write {
      try db.run(
        "UPDATE notes SET payload = ? WHERE id = ?", [try payload(note), note.id.uuidString])
      guard db.changedRows == 1 else { throw StorageError.missingNote(note.id) }
    }
  }

  private func editableNote(id: UUID) throws -> CapturedNote {
    guard let item = try item(id: id) else { throw StorageError.missingNote(id) }
    switch item.state {
    case .pending, .failed, .missingAudio, .conflict: return item.note
    case .inFlight, .sent, .confirmed, .needsVerification: throw StorageError.notEditable(id)
    }
  }

  /// Edit, repair or retry a queued note without changing the delivery tag or capture day.
  public func requeue(id: UUID, replacingDraft draft: NoteDraft? = nil) throws {
    try db.write {
      var note = try editableNote(id: id)
      if let draft { note.draft = draft }
      try db.run(
        "UPDATE notes SET payload = ?, state = ? WHERE id = ?",
        [try payload(note), try encode(DeliveryState.pending), id.uuidString])
    }
  }

  public func discard(id: UUID) throws {
    try db.write {
      _ = try editableNote(id: id)
      try db.run("DELETE FROM notes WHERE id = ?", [id.uuidString])
    }
  }

  public func history(limit: Int = 100) throws -> [OutboxItem] {
    try db.run(
      "SELECT payload, state FROM notes WHERE confirmed = 1 ORDER BY confirmed_at DESC, rowid DESC LIMIT ?",
      [String(max(limit, 0))]
    ).map(decodeItem)
  }

  /// History expiration is opt-in. Always protect media in retained notes and give
  /// in-progress recordings and downloads at least a day to reach the queue.
  @discardableResult
  public func prune(confirmedBefore: Date? = nil, orphanedBefore: Date) throws -> Int {
    if let cutoff = confirmedBefore {
      try db.run(
        "DELETE FROM notes WHERE confirmed = 1 AND confirmed_at < ?",
        [String(min(cutoff, Date.now).timeIntervalSince1970)])
    }
    // Serialize the reference scan and removal with all writes that attach files.
    // Expire history before this transaction so rollback cannot restore dangling references.
    return try db.write {
      var retained = Set<String>()
      for row in try db.run("SELECT payload FROM notes") {
        let note = try JSONDecoder().decode(CapturedNote.self, from: Data(row[0].utf8))
        retained.formUnion(note.draft.localMedia.map(\.filename))
      }
      let cutoff = min(orphanedBefore, Date.now.addingTimeInterval(-86400))
      let keys: Set<URLResourceKey> = [
        .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey,
      ]
      let urls = try FileManager.default.contentsOfDirectory(
        at: media.directory, includingPropertiesForKeys: Array(keys))
      var deleted = 0
      for url in urls where !retained.contains(url.lastPathComponent) {
        guard MediaFile.isManaged(url) else { continue }
        let info = try url.resourceValues(forKeys: keys)
        guard info.isRegularFile == true, info.isSymbolicLink != true,
          let modified = info.contentModificationDate, modified < cutoff
        else { continue }
        try FileManager.default.removeItem(at: url)
        deleted += 1
      }
      return deleted
    }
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
