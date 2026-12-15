#if canImport(CryptoKit)
  import CSQLite
  import CryptoKit
  import Foundation
  import MinekiCore

  /// The only credential the phone sees is a read key for this Worker.
  public struct CloudAudio: Sendable {
    public enum Failure: LocalizedError {
      case setup, unauthorized, index, clip
      public var errorDescription: String? {
        switch self {
        case .setup: "Paste the complete Mineki audio setup code."
        case .unauthorized: "Cloud audio rejected the key. Reconnect in Word Audio."
        case .index: "Couldn’t read the pronunciation index. Download it again in Word Audio."
        case .clip: "Couldn’t verify the recording. Check the connection or update the index."
        }
      }
    }

    private let origin: URL
    private let key: String
    let index: URL

    public init(code: String, directory: URL) throws {
      guard var parts = URLComponents(string: code.trimmingCharacters(in: .whitespacesAndNewlines)),
        parts.scheme == "https", let host = parts.host, !host.isEmpty,
        parts.user == nil, parts.password == nil, parts.query == nil,
        parts.path.isEmpty || parts.path == "/",
        let key = parts.fragment, Self.isDigest(key)
      else { throw Failure.setup }
      parts.fragment = nil
      guard let url = parts.url else { throw Failure.setup }
      origin = url
      self.key = key
      let id = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }
        .joined()
      index = directory.appendingPathComponent(id + ".sqlite")
    }

    private static func isDigest(_ value: String) -> Bool {
      value.utf8.count == 64
        && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private func request(_ path: String) -> URLRequest {
      var request = URLRequest(url: origin.appending(path: "v1/" + path), timeoutInterval: 60)
      request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
      return request
    }

    private static let session = URLSession(
      configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)

    private func check(_ response: URLResponse, mime: String, failure: Failure) throws {
      guard let http = response as? HTTPURLResponse else { throw failure }
      if [401, 403].contains(http.statusCode) { throw Failure.unauthorized }
      guard http.statusCode == 200, http.mimeType == mime else { throw failure }
    }

    /// A bad or incomplete refresh must leave the last good offline index usable.
    public func refresh() async throws -> [String: [String]] {
      let (file, response) = try await Self.session.download(for: request("index"))
      let manager = FileManager.default
      defer { try? manager.removeItem(at: file) }
      try check(response, mime: "application/vnd.sqlite3", failure: .index)
      let languages = try Self.validate(file)
      try Task.checkCancellation()
      try manager.createDirectory(
        at: index.deletingLastPathComponent(), withIntermediateDirectories: true)
      if manager.fileExists(atPath: index.path) {
        _ = try manager.replaceItemAt(index, withItemAt: file)
      } else {
        try manager.moveItem(at: file, to: index)
      }
      return languages
    }

    public static func handles(_ request: WordAudioRequest) -> Bool {
      guard case .automatic(let query) = request else { return false }
      return query.sourceIDs.first?.hasPrefix("cloud:") == true
    }

    public func fetch(_ audio: WordAudioRequest) async throws -> LocalAudioServer.Clip? {
      guard case .automatic(let query) = audio, Self.handles(audio) else { throw Failure.setup }
      guard let clip = try lookup(query) else { return nil }
      // A library download and a later Anki delivery can share the same verified bytes.
      let cache = URL.cachesDirectory.appending(path: "MinekiPronunciations")
      let file = cache.appending(path: clip.digest.map { String(format: "%02x", $0) }.joined())
      if let data = try? Data(contentsOf: file), clip.matches(data) {
        return .init(data: data, format: .mp3)
      }
      let (data, response) = try await Self.session.data(for: request(clip.path))
      try check(response, mime: "audio/mpeg", failure: .clip)
      guard clip.matches(data) else { throw Failure.clip }
      try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
      try? data.write(to: file, options: .atomic)
      return .init(data: data, format: .mp3)
    }

    struct Clip {
      let path: String
      let size: Int
      let digest: Data

      func matches(_ data: Data) -> Bool {
        data.count == size && Data(SHA256.hash(data: data)) == digest
      }
    }

    private static func query<T>(_ url: URL, sql: String, body: (OpaquePointer) throws -> T) throws
      -> T
    {
      var db: OpaquePointer?
      defer { sqlite3_close(db) }
      guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
        throw Failure.index
      }
      sqlite3_exec(db, "PRAGMA trusted_schema=OFF", nil, nil, nil)
      var statement: OpaquePointer?
      defer { sqlite3_finalize(statement) }
      guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
        throw Failure.index
      }
      return try body(statement)
    }

    static func validate(_ url: URL) throws -> [String: [String]] {
      try query(
        url,
        sql: """
          SELECT language,source FROM entries
          JOIN clips ON entries.clip=clips.id JOIN packs ON clips.pack=packs.id
          WHERE language IN ('th','ja','en') AND (SELECT user_version FROM pragma_user_version)=1
          AND (SELECT quick_check FROM pragma_quick_check LIMIT 1)='ok'
          GROUP BY language,source ORDER BY min(entries.rowid)
          """
      ) { row in
        var languages: [String: [String]] = [:]
        while true {
          switch sqlite3_step(row) {
          case SQLITE_ROW:
            guard let tag = sqlite3_column_text(row, 0), let name = sqlite3_column_text(row, 1)
            else {
              throw Failure.index
            }
            let source = String(cString: name)
            guard !source.isEmpty, !source.contains(","), !source.hasPrefix("!") else {
              throw Failure.index
            }
            languages[String(cString: tag), default: []].append(source)
          case SQLITE_DONE:
            guard !languages.isEmpty else { throw Failure.index }
            return languages
          default: throw Failure.index
          }
        }
      }
    }

    func lookup(_ query: PronunciationQuery) throws -> Clip? {
      let english = query.language == .english
      let word = query.word.expression
      let expression = english ? word.lowercased() : word
      let reading = english ? "" : query.word.reading ?? ""
      return try Self.query(
        index,
        sql: """
          SELECT p.hash,c.start,c.size,c.digest FROM entries e
          JOIN clips c ON c.id=e.clip JOIN packs p ON p.id=c.pack
          WHERE e.language=?1 AND e.expression=?2 AND e.source=?3
            AND (?4='' OR e.reading IS NULL OR e.reading=?4)
          ORDER BY e.reading,e.rowid LIMIT 1
          """
      ) { row in
        for source in query.sourceIDs where source.hasPrefix("cloud:") {
          sqlite3_reset(row)
          let arguments = [
            query.language.rawValue, expression, String(source.dropFirst(6)), reading,
          ]
          for (i, value) in arguments.enumerated() {
            let copied = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard
              sqlite3_bind_text(
                row, Int32(i + 1), value.precomposedStringWithCanonicalMapping, -1, copied)
                == SQLITE_OK
            else { throw Failure.index }
          }
          let status = sqlite3_step(row)
          if status == SQLITE_DONE { continue }
          guard status == SQLITE_ROW, let hash = sqlite3_column_text(row, 0),
            let bytes = sqlite3_column_blob(row, 3), sqlite3_column_bytes(row, 3) == 32
          else { throw Failure.index }
          let pack = String(cString: hash)
          let start = sqlite3_column_int64(row, 1)
          let size = Int(sqlite3_column_int64(row, 2))
          guard Self.isDigest(pack), start >= 0, (1...4_194_304).contains(size) else {
            throw Failure.index
          }
          return Clip(
            path: "clips/\(pack)/\(start)/\(size)", size: size,
            digest: Data(bytes: bytes, count: 32))
        }
        return nil
      }
    }
  }
#endif
