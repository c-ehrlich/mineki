import CSQLite
import Foundation

/// Owned by one SQLiteOutbox actor. Separate processes use separate connections.
final class SQLite {
  private let handle: OpaquePointer

  init(url: URL) throws {
    var connection: OpaquePointer?
    let result = sqlite3_open(url.path, &connection)
    guard result == SQLITE_OK, let connection else {
      let message = String(cString: sqlite3_errmsg(connection))
      sqlite3_close(connection)
      throw StorageError.sqlite(message)
    }
    handle = connection
    sqlite3_busy_timeout(handle, 5000)
    try run("PRAGMA journal_mode = WAL")
    try run("PRAGMA synchronous = FULL")
    try migrate()
  }

  deinit { sqlite3_close(handle) }

  func write<T>(_ body: () throws -> T) throws -> T {
    try run("BEGIN IMMEDIATE")
    do {
      let value = try body()
      try run("COMMIT")
      return value
    } catch {
      _ = try? run("ROLLBACK")
      throw error
    }
  }

  private func migrate() throws {
    try write {
      switch try run("PRAGMA user_version").first?.first {
      case "0":
        try run(
          """
          CREATE TABLE notes (
            id TEXT PRIMARY KEY, captured_at REAL NOT NULL, payload TEXT NOT NULL,
            state TEXT NOT NULL, confirmed INTEGER NOT NULL DEFAULT 0
          )
          """)
        try run("CREATE INDEX outstanding ON notes(confirmed, captured_at)")
        try run("CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
        fallthrough
      case "1":
        try run("ALTER TABLE notes ADD COLUMN confirmed_at REAL")
        // Give pre-migration history a full retention window.
        try run(
          "UPDATE notes SET confirmed_at = ? WHERE confirmed = 1",
          [String(Date.now.timeIntervalSince1970)])
        // V1 used conflict for both ordinary duplicates and ambiguous sends.
        // Preserve the latter as read-only so edits cannot cause a second add.
        for row in try run("SELECT id, state FROM notes WHERE confirmed = 0") {
          let state = try JSONDecoder().decode(DeliveryState.self, from: Data(row[1].utf8))
          guard case .conflict(let reason) = state, reason != "Duplicate in Anki" else { continue }
          let expectedID = reason.split(separator: " ").last.flatMap { Int64($0) }
          let updated = try JSONEncoder().encode(
            DeliveryState.needsVerification(expectedID: expectedID))
          try run(
            "UPDATE notes SET state = ? WHERE id = ?",
            [String(decoding: updated, as: UTF8.self), row[0]])
        }
        try run("PRAGMA user_version = 2")
      case "2": break
      default: throw StorageError.unsupportedVersion
      }
    }
  }

  private var failure: StorageError { .sqlite(String(cString: sqlite3_errmsg(handle))) }

  /// All application values are bound as text. Payloads and states are JSON.
  @discardableResult
  func run(_ sql: String, _ arguments: [String] = []) throws -> [[String]] {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw failure }
    defer { sqlite3_finalize(statement) }
    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    for (index, value) in arguments.enumerated() {
      guard sqlite3_bind_text(statement, Int32(index + 1), value, -1, transient) == SQLITE_OK
      else { throw failure }
    }
    var rows: [[String]] = []
    while true {
      switch sqlite3_step(statement) {
      case SQLITE_DONE: return rows
      case SQLITE_ROW:
        var row: [String] = []
        for index in 0..<sqlite3_column_count(statement) {
          guard let value = sqlite3_column_text(statement, index) else { throw failure }
          row.append(String(cString: value))
        }
        rows.append(row)
      default: throw failure
      }
    }
  }

  var changedRows: Int32 { sqlite3_changes(handle) }
}
