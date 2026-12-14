import CSQLite
import Foundation
import MinekiCore

enum SQLiteError: LocalizedError {
  case open(String)
  case query(String)
  case bind(String)

  var errorDescription: String? {
    switch self {
    case .open(let message): "Could not open the dictionary: \(message)"
    case .query(let message): "Dictionary query failed: \(message)"
    case .bind(let message): "Dictionary import failed: \(message)"
    }
  }
}

/// One SQLite file per imported dictionary. Lookup connections are read-only
/// and are never shared between threads.
final class DictionaryDatabase {
  private let handle: OpaquePointer
  private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  init(url: URL, readOnly: Bool) throws {
    var handle: OpaquePointer?
    let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
    guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, let handle else {
      let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
      sqlite3_close(handle)
      throw SQLiteError.open(message)
    }
    self.handle = handle
    sqlite3_busy_timeout(handle, 5000)
  }

  deinit { sqlite3_close(handle) }

  var failure: SQLiteError { .query(String(cString: sqlite3_errmsg(handle))) }

  func execute(_ sql: String) throws {
    guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw failure }
  }

  /// All values are bound as UTF-8 text; numeric columns are read as Ints.
  @discardableResult
  func run(_ sql: String, _ arguments: [String] = []) throws -> [[String]] {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
      throw failure
    }
    defer { sqlite3_finalize(statement) }
    for (index, value) in arguments.enumerated() {
      guard sqlite3_bind_text(statement, Int32(index + 1), value, -1, transient) == SQLITE_OK
      else { throw failure }
    }
    var rows: [[String]] = []
    while true {
      switch sqlite3_step(statement) {
      case SQLITE_DONE:
        return rows
      case SQLITE_ROW:
        var row: [String] = []
        for index in 0..<sqlite3_column_count(statement) {
          row.append(sqlite3_column_text(statement, index).map { String(cString: $0) } ?? "")
        }
        rows.append(row)
      default:
        throw failure
      }
    }
  }

  func text(_ sql: String, _ arguments: [String] = []) throws -> String? {
    try run(sql, arguments).first?.first
  }

  // MARK: - Writing

  static func create(
    at url: URL, id: String, index: YomitanIndex, archive: ZipArchive, language: LanguageTag,
    kind: DictionaryKind, termBanks: [ZipArchive.Entry], metaBanks: [ZipArchive.Entry],
    archiveName: String, progress: (@Sendable (Double) -> Void)?
  ) throws -> ImportedDictionary {
    try? FileManager.default.removeItem(at: url)
    let database = try DictionaryDatabase(url: url, readOnly: false)
    do {
      try database.execute("PRAGMA journal_mode = OFF")
      try database.execute("PRAGMA synchronous = OFF")
      try database.execute(
        """
        CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE terms (
          expression TEXT NOT NULL,
          expression_lower TEXT NOT NULL,
          reading TEXT NOT NULL,
          definition_tags TEXT NOT NULL,
          rules TEXT NOT NULL,
          score INTEGER NOT NULL,
          glossary TEXT NOT NULL,
          sequence INTEGER NOT NULL,
          term_tags TEXT NOT NULL
        );
        CREATE INDEX terms_expression ON terms(expression);
        CREATE INDEX terms_expression_lower ON terms(expression_lower);
        CREATE INDEX terms_reading ON terms(reading);
        CREATE TABLE frequencies (
          term TEXT NOT NULL,
          reading TEXT NOT NULL,
          value REAL NOT NULL,
          display TEXT NOT NULL
        );
        CREATE INDEX frequencies_term ON frequencies(term);
        CREATE INDEX frequencies_reading ON frequencies(reading);
        """)

      let totalBytes = max(
        (termBanks + metaBanks).reduce(UInt64(0)) { $0 + $1.uncompressedSize }, 1)
      var processed: UInt64 = 0
      var count = 0

      for entry in termBanks {
        let data = try archive.data(for: entry)
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [Any] else {
          throw DictionaryError.invalidArchive
        }
        try database.execute("BEGIN IMMEDIATE")
        do {
          var statement: OpaquePointer?
          let sql =
            """
            INSERT INTO terms (
              expression, expression_lower, reading, definition_tags, rules, score,
              glossary, sequence, term_tags
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
          guard sqlite3_prepare_v2(database.handle, sql, -1, &statement, nil) == SQLITE_OK,
            let statement
          else { throw database.failure }
          defer { sqlite3_finalize(statement) }

          for row in rows {
            try Task.checkCancellation()
            guard let term = YomitanTerm(row: row) else { throw DictionaryError.invalidArchive }
            let values: [String] = [
              term.expression, term.expression.lowercased(), term.reading, term.definitionTags,
              term.rules, String(term.score), term.glossary, String(term.sequence),
              term.termTags,
            ]
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
            for (index, value) in values.enumerated() {
              guard
                sqlite3_bind_text(statement, Int32(index + 1), value, -1, database.transient)
                  == SQLITE_OK
              else { throw database.failure }
            }
            guard sqlite3_step(statement) == SQLITE_DONE else { throw database.failure }
            count += 1
          }
          try database.execute("COMMIT")
        } catch {
          _ = try? database.execute("ROLLBACK")
          throw error
        }
        processed += entry.uncompressedSize
        progress?(Double(processed) / Double(totalBytes))
      }

      for entry in metaBanks {
        let data = try archive.data(for: entry)
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [Any] else {
          throw DictionaryError.invalidArchive
        }
        try database.execute("BEGIN IMMEDIATE")
        do {
          var statement: OpaquePointer?
          let sql =
            "INSERT INTO frequencies (term, reading, value, display) VALUES (?, ?, ?, ?)"
          guard sqlite3_prepare_v2(database.handle, sql, -1, &statement, nil) == SQLITE_OK,
            let statement
          else { throw database.failure }
          defer { sqlite3_finalize(statement) }

          for row in rows {
            try Task.checkCancellation()
            guard let frequency = YomitanFrequency(row: row) else { continue }
            let values: [String] = [
              frequency.term, frequency.reading, String(frequency.value), frequency.display,
            ]
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
            for (index, value) in values.enumerated() {
              guard
                sqlite3_bind_text(statement, Int32(index + 1), value, -1, database.transient)
                  == SQLITE_OK
              else { throw database.failure }
            }
            guard sqlite3_step(statement) == SQLITE_DONE else { throw database.failure }
            count += 1
          }
          try database.execute("COMMIT")
        } catch {
          _ = try? database.execute("ROLLBACK")
          throw error
        }
        processed += entry.uncompressedSize
        progress?(Double(processed) / Double(totalBytes))
      }

      guard count > 0 else { throw DictionaryImportError.noTermBanks }

      let dictionary = ImportedDictionary(
        id: id,
        title: index.title,
        revision: index.revision,
        language: language,
        kind: kind,
        termCount: count,
        importedAt: .now,
        archiveName: archiveName)
      try database.writeMeta(dictionary)
      try database.execute("PRAGMA user_version = 1")
      return dictionary
    } catch {
      throw error
    }
  }

  /// Rewrite metadata after the temporary database has been built, so a
  /// replacement keeps its archive name without rebuilding the terms.
  static func setMeta(_ dictionary: ImportedDictionary, at url: URL) throws {
    let database = try DictionaryDatabase(url: url, readOnly: false)
    try database.writeMeta(dictionary)
  }

  static func dictionaryID(for index: YomitanIndex, language: LanguageTag) -> String {
    // Revisions replace the same title only within the same study language.
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in (language.rawValue + "\u{1f}" + index.title).utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x0000_0100_0000_01b3
    }
    let slug =
      index.title.lowercased().unicodeScalars
      .map {
        $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil)
          ? Character($0) : "-"
      }
      .reduce(into: "") { $0.append($1) }
      .split(separator: "-").prefix(4).joined(separator: "-")
    return "yomitan-\(slug.prefix(40))-\(String(hash, radix: 16))"
  }

  private func writeMeta(_ dictionary: ImportedDictionary) throws {
    let values: [(String, String)] = [
      ("title", dictionary.title), ("revision", dictionary.revision),
      ("language", dictionary.language.rawValue), ("kind", dictionary.kind.rawValue),
      ("term_count", String(dictionary.termCount)),
      ("imported_at", String(dictionary.importedAt.timeIntervalSince1970)),
      ("archive_name", dictionary.archiveName),
    ]
    try execute("BEGIN IMMEDIATE")
    do {
      for (key, value) in values {
        try run("INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)", [key, value])
      }
      try execute("COMMIT")
    } catch {
      _ = try? execute("ROLLBACK")
      throw error
    }
  }

  static func readMeta(at url: URL) throws -> ImportedDictionary? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let database = try DictionaryDatabase(url: url, readOnly: true)
    let values = try database.run("SELECT key, value FROM meta")
    let table = Dictionary(
      uniqueKeysWithValues: values.compactMap { row in
        row.count == 2 ? (row[0], row[1]) : nil
      })
    guard let title = table["title"],
      let language = table["language"].map({ LanguageTag(rawValue: $0) })
    else { return nil }
    return ImportedDictionary(
      id: url.deletingPathExtension().lastPathComponent,
      title: title,
      revision: table["revision"] ?? "",
      language: language,
      kind: DictionaryKind(rawValue: table["kind"] ?? "") ?? .terms,
      termCount: Int(table["term_count"] ?? "") ?? 0,
      importedAt: Date(timeIntervalSince1970: Double(table["imported_at"] ?? "") ?? 0),
      archiveName: table["archive_name"] ?? "")
  }
}

extension DictionaryDatabase {
  func lookupRows(expression: String, reading: String) throws -> [[String]] {
    // Expression first, then a reading match for kana input. The limit keeps
    // a single odd query from returning an unbounded list.
    try run(
      """
      SELECT expression, reading, definition_tags, rules, score, glossary
      FROM terms
      WHERE expression = ?
        OR (reading <> '' AND reading = ?)
        OR expression_lower = ?
      ORDER BY score DESC, length(expression) ASC
      LIMIT 60
      """,
      [expression, reading, expression.lowercased()])
  }

  func distinctExpressions() throws -> [String] {
    try run("SELECT DISTINCT expression FROM terms ORDER BY expression").compactMap { $0.first }
  }

  /// Lowest frequency rank for any of the supplied spellings. Lower is more
  /// common; nil means the frequency dictionary did not cover the word.
  func frequency(for terms: [String]) throws -> Double? {
    let unique = Array(Set(terms.filter { !$0.isEmpty }))
    guard !unique.isEmpty else { return nil }
    let placeholders = Array(repeating: "?", count: unique.count).joined(separator: ", ")
    let sql = "SELECT MIN(value) FROM frequencies WHERE term IN (\(placeholders))"
    guard let value = try text(sql, unique).flatMap(Double.init) else { return nil }
    return value
  }

  func termCount() throws -> Int {
    Int(try text("SELECT COUNT(*) FROM terms") ?? "") ?? 0
  }
}
