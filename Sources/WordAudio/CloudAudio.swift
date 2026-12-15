#if canImport(CryptoKit)
  import CryptoKit
  import Foundation
  import MinekiCore

  /// The only credential the phone sees is a read key for this Worker.
  public struct CloudAudio: Sendable {
    public struct Clip: Sendable {
      public let data: Data
      public let format: AudioFile.Format

      public init(data: Data, format: AudioFile.Format) {
        self.data = data
        self.format = format
      }
    }

    public enum Failure: LocalizedError, Equatable {
      case setup, unauthorized, sources, clip
      public var errorDescription: String? {
        switch self {
        case .setup: "Paste the complete Mineki audio setup code."
        case .unauthorized: "Cloud audio rejected the key. Reconnect in Word Audio."
        case .sources: "Couldn’t load the list of audio sources."
        case .clip: "Couldn’t download or verify the recording. Try Sync Word Audio again."
        }
      }
    }

    private let origin: URL
    private let key: String

    public init(code: String) throws {
      guard var parts = URLComponents(string: code.trimmingCharacters(in: .whitespacesAndNewlines)),
        parts.scheme == "https", let host = parts.host, !host.isEmpty,
        parts.user == nil, parts.password == nil, parts.query == nil,
        parts.path.isEmpty || parts.path == "/",
        let key = parts.fragment, key.utf8.count == 64,
        key.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
      else { throw Failure.setup }
      parts.fragment = nil
      guard let url = parts.url else { throw Failure.setup }
      origin = url
      self.key = key
    }

    private func request(_ path: String) -> URLRequest {
      var request = URLRequest(url: origin.appending(path: "v1/" + path), timeoutInterval: 30)
      request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
      return request
    }

    private static let session = URLSession(
      configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)

    private static func check(_ response: URLResponse, failure: Failure) throws -> HTTPURLResponse {
      guard let http = response as? HTTPURLResponse else { throw failure }
      if [401, 403].contains(http.statusCode) { throw Failure.unauthorized }
      return http
    }

    public func sources() async throws -> [String: [String]] {
      let (data, response) = try await Self.session.data(for: request("sources"))
      return try Self.decodeSources(data, response)
    }

    static func decodeSources(_ data: Data, _ response: URLResponse) throws -> [String: [String]] {
      let http = try check(response, failure: .sources)
      guard http.statusCode == 200, http.mimeType == "application/json",
        let result = try? JSONDecoder().decode([String: [String]].self, from: data),
        !result.isEmpty, result.keys.allSatisfy({ ["th", "ja", "en"].contains($0) }),
        result.values.allSatisfy({ ids in
          !ids.isEmpty && Set(ids).count == ids.count
            && ids.allSatisfy { $0.wholeMatch(of: /[a-z0-9][a-z0-9_-]*/) != nil }
        })
      else { throw Failure.sources }
      return result
    }

    public static func handles(_ request: WordAudioRequest) -> Bool {
      guard case .automatic(let query) = request else { return false }
      return !query.sourceIDs.isEmpty
        && query.sourceIDs.allSatisfy { $0.hasPrefix("cloud:") && $0.count > 6 }
    }

    private struct Lookup: Encodable {
      let language: String
      let word: String
      let reading: String?
      let sources: [String]
    }

    func audioRequest(_ audio: WordAudioRequest) throws -> URLRequest {
      guard case .automatic(let query) = audio, Self.handles(audio) else { throw Failure.setup }
      let lookup = Lookup(
        language: query.language.rawValue, word: query.word.expression,
        reading: query.language == .english ? nil : query.word.reading,
        sources: query.sourceIDs.map { String($0.dropFirst(6)) })
      var request = request("audio")
      request.httpMethod = "POST"
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      let encoder = JSONEncoder()
      encoder.outputFormatting = .sortedKeys
      request.httpBody = try encoder.encode(lookup)
      return request
    }

    // Concurrent captures can ask for the same clip at once.
    // Share only in-flight work so a later lookup always sees newly published audio.
    private actor Downloads {
      struct Key: Hashable {
        let origin: URL
        let credential: String
        let body: Data
      }

      var active: [Key: Task<Clip?, Error>] = [:]

      func fetch(_ request: URLRequest, key: Key) async throws -> Clip? {
        if let existing = active[key] { return try await existing.value }
        let task = Task {
          let (data, response) = try await CloudAudio.session.data(for: request)
          return try CloudAudio.decodeClip(data, response)
        }
        active[key] = task
        defer { active[key] = nil }
        return try await task.value
      }
    }

    private static let downloads = Downloads()

    public func fetch(_ audio: WordAudioRequest) async throws -> Clip? {
      try Task.checkCancellation()
      let request = try audioRequest(audio)
      guard let body = request.httpBody else { throw Failure.setup }
      let clip = try await Self.downloads.fetch(
        request, key: .init(origin: origin, credential: key, body: body))
      try Task.checkCancellation()
      return clip
    }

    static func decodeClip(_ data: Data, _ response: URLResponse) throws -> Clip? {
      let http = try check(response, failure: .clip)
      // Only an explicit miss can let an Anki note continue without pronunciation.
      if http.statusCode == 204 { return nil }
      guard http.statusCode == 200, http.mimeType == "audio/mpeg",
        (1...4_194_304).contains(data.count),
        let expected = http.value(forHTTPHeaderField: "X-Audio-SHA256"),
        SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == expected
      else { throw Failure.clip }
      return .init(data: data, format: .mp3)
    }
  }
#endif
