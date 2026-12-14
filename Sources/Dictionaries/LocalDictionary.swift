import CSQLite
import Foundation
import MinekiCore

public enum DictionaryError: Error, LocalizedError {
  case invalidArchive, wrongLanguage, oversizedArchive
  case database(String)
  case catalogChanged

  public var errorDescription: String? {
    switch self {
    case .invalidArchive: "Expected a Yomitan v3 ZIP with text definitions."
    case .wrongLanguage: "The dictionary source language differs from the study language."
    case .oversizedArchive: "The dictionary exceeds the import size limit."
    case .database(let message): message
    case .catalogChanged: "The installed dictionaries changed. Refresh the list and try again."
    }
  }
}

extension LanguageTag {
  var primary: String { String(rawValue.prefix { $0 != "-" }).lowercased() }
}

struct Term {
  let spelling: String
  let reading: String
  let tags: String
  let target: String
  /// Newline-separated senses for definitions, inflection labels for links.
  let body: String

  static func key(_ text: String) -> String {
    var value = text.precomposedStringWithCanonicalMapping
    if !value.utf8.allSatisfy({ $0 < 128 }) {
      value = value.replacingOccurrences(of: "’", with: "'")
        .replacingOccurrences(of: "‘", with: "'")
        .replacingOccurrences(of: "‑", with: "-")
        .replacingOccurrences(of: "‐", with: "-")
    }
    return value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}

/// One connection per actor. Statements are reset after every operation, including errors.
private final class Catalog {
  private let db: OpaquePointer
  private var statements: [String: OpaquePointer] = [:]

  init(url: URL) throws {
    var connection: OpaquePointer?
    guard sqlite3_open(url.path, &connection) == SQLITE_OK, let connection else {
      let message = String(cString: sqlite3_errmsg(connection))
      sqlite3_close(connection)
      throw DictionaryError.database(message)
    }
    db = connection
    sqlite3_busy_timeout(db, 5000)
    try run("CREATE TABLE IF NOT EXISTS dictionaries (id TEXT PRIMARY KEY, language TEXT)")
    try run(
      """
      CREATE TABLE IF NOT EXISTS dictionary_preferences (
        id TEXT PRIMARY KEY, position INTEGER NOT NULL, enabled INTEGER NOT NULL)
      """)
    try run(
      """
      CREATE TABLE IF NOT EXISTS terms (
        id TEXT, key TEXT, spelling TEXT, reading TEXT, tags TEXT, target TEXT, body TEXT)
      """)
  }

  deinit {
    for statement in statements.values { sqlite3_finalize(statement) }
    sqlite3_close(db)
  }

  private var failure: DictionaryError { .database(String(cString: sqlite3_errmsg(db))) }

  func write<T>(_ body: () throws -> T) throws -> T {
    try run("BEGIN IMMEDIATE")
    do {
      let result = try body()
      try Task.checkCancellation()
      try run("COMMIT")
      return result
    } catch {
      _ = try? run("ROLLBACK")
      throw error
    }
  }

  @discardableResult
  func run(_ sql: String, _ arguments: [String] = []) throws -> [[String]] {
    if statements[sql] == nil {
      var prepared: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &prepared, nil) == SQLITE_OK else { throw failure }
      statements[sql] = prepared
    }
    guard let statement = statements[sql] else { throw failure }
    defer { sqlite3_reset(statement) }
    for (index, value) in arguments.enumerated() {
      guard !value.utf8.contains(0) else { throw DictionaryError.invalidArchive }
      let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
      guard sqlite3_bind_text(statement, Int32(index + 1), value, -1, transient) == SQLITE_OK
      else { throw failure }
    }
    var result = [[String]]()
    while true {
      switch sqlite3_step(statement) {
      case SQLITE_DONE: return result
      case SQLITE_ROW:
        var row: [String] = []
        for i in 0..<sqlite3_column_count(statement) {
          guard let text = sqlite3_column_text(statement, i) else { throw failure }
          row.append(String(cString: text))
        }
        result.append(row)
      default: throw failure
      }
    }
  }
}

public struct InstalledDictionary: Identifiable, Equatable, Sendable {
  public let id: String
  public var enabled: Bool

  public init(id: String, enabled: Bool) {
    self.id = id
    self.enabled = enabled
  }

  public var title: String { String(id.drop(while: { $0 != ":" }).dropFirst()) }
}

public actor LocalDictionary: DictionaryImporter {
  private let catalog: Catalog
  let tagger: EnglishTagger?

  public init(url: URL, useSystemAnalysis: Bool = true) throws {
    tagger = useSystemAnalysis ? EnglishTagger() : nil
    catalog = try Catalog(url: url)
  }

  public func dictionaryIDs(for language: LanguageTag) throws -> [String] {
    try catalog.run(
      "SELECT id FROM dictionaries WHERE language=? ORDER BY rowid", [language.primary]
    )
    .map { $0[0] }
  }

  /// Existing installations and new imports start enabled in import order.
  /// A replacement keeps the same ID, priority and toggle.
  public func installed(for language: LanguageTag) throws -> [InstalledDictionary] {
    try catalog.run(
      """
      SELECT d.id, COALESCE(p.enabled, 1)
      FROM dictionaries d LEFT JOIN dictionary_preferences p ON d.id = p.id
      WHERE d.language = ?
      ORDER BY p.position IS NULL, p.position, d.rowid
      """, [language.primary]
    ).map { InstalledDictionary(id: $0[0], enabled: $0[1] == "1") }
  }

  public func savePreferences(_ items: [InstalledDictionary], for language: LanguageTag) throws {
    try catalog.write {
      let ids = try dictionaryIDs(for: language)
      guard items.count == ids.count, Set(items.map(\.id)) == Set(ids) else {
        throw DictionaryError.catalogChanged
      }
      for (index, item) in items.enumerated() {
        try catalog.run(
          "INSERT OR REPLACE INTO dictionary_preferences (id, position, enabled) VALUES (?,?,?)",
          [item.id, String(index), item.enabled ? "1" : "0"])
      }
    }
  }

  public func removeDictionary(id: String, for language: LanguageTag) throws {
    try catalog.write {
      guard try dictionaryIDs(for: language).contains(id) else {
        throw DictionaryError.catalogChanged
      }
      try catalog.run("DELETE FROM terms WHERE id=?", [id])
      try catalog.run("DELETE FROM dictionary_preferences WHERE id=?", [id])
      try catalog.run("DELETE FROM dictionaries WHERE id=?", [id])
    }
  }

  /// A failed or cancelled replacement leaves the previous revision usable.
  public func importYomitanArchive(at url: URL, language: LanguageTag) throws -> String {
    let source = try YomitanArchive(url: url, language: language)
    let id = language.primary + ":" + source.title
    return try catalog.write {
      try catalog.run("DELETE FROM terms WHERE id=?", [id])
      try catalog.run("INSERT OR IGNORE INTO dictionaries VALUES (?,?)", [id, language.primary])
      try source.read { term in
        try catalog.run(
          "INSERT INTO terms VALUES (?,?,?,?,?,?,?)",
          [
            id, Term.key(term.spelling).lowercased(), term.spelling, term.reading,
            term.tags, term.target, term.body,
          ])
      }
      try catalog.run("CREATE INDEX IF NOT EXISTS lookup ON terms(id,key)")
      return id
    }
  }

  func terms(_ key: String, in id: String) throws -> [Term] {
    try catalog.run(
      "SELECT spelling,reading,tags,target,body FROM terms WHERE id=? AND key=?",
      [id, key.lowercased()]
    ).map { Term(spelling: $0[0], reading: $0[1], tags: $0[2], target: $0[3], body: $0[4]) }
  }
}
