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

  private func migrate() throws {
    try run("BEGIN IMMEDIATE")
    do {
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
        try run("PRAGMA user_version = 1")
      case "1": break
      default: throw StorageError.unsupportedVersion
      }
      try run("COMMIT")
    } catch {
      _ = try? run("ROLLBACK")
      throw error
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
