import Foundation
import MinekiCore

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// The desktop Local Audio Server for Yomichan (Anki add-on 1045800357).
/// Its "sources" are collection IDs, scoped by the language profile at capture.
public struct LocalAudioServer: Sendable {
  public enum Failure: LocalizedError, Equatable {
    case invalidEndpoint, invalidResponse, unsupportedFormat, unreachable
    case http(Int)

    public var errorDescription: String? {
      switch self {
      case .invalidEndpoint: "Check the server address in Settings → Word Audio."
      case .unreachable:
        "Can’t reach Local Audio Server. Check that Anki is open and Tailscale Serve forwards the audio port to the add-on."
      case .invalidResponse:
        "Unexpected response from Local Audio Server. Check the address and audio files."
      case .unsupportedFormat: "No compatible recording. Use MP3 or M4A files on the desktop."
      case .http(let status):
        "Local Audio Server returned HTTP \(status). Check Anki and the installed audio files."
      }
    }
  }

  public struct Clip: Sendable {
    public let data: Data
    public let format: AudioFile.Format

    public init(data: Data, format: AudioFile.Format) {
      self.data = data
      self.format = format
    }
  }

  private let endpoint: URL
  private let verifyBeforeLookup: Bool

  public init(endpoint: URL, verifyBeforeLookup: Bool = false) throws {
    guard let host = endpoint.host, !host.isEmpty,
      endpoint.scheme == "https" || (endpoint.scheme == "http" && host == "127.0.0.1"),
      endpoint.user == nil, endpoint.password == nil, endpoint.query == nil,
      endpoint.fragment == nil, endpoint.path.isEmpty || endpoint.path == "/"
    else { throw Failure.invalidEndpoint }
    self.endpoint = endpoint
    self.verifyBeforeLookup = verifyBeforeLookup
  }

  /// The add-on serves its version at the root. No word or source IDs are sent.
  public func checkConnection() async throws -> String {
    let data = try await get(endpoint, mime: "text/plain")
    guard let version = String(data: data, encoding: .utf8),
      version.hasPrefix("Local Audio Server v")
    else { throw Failure.invalidResponse }
    return version.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private struct Listing: Decodable {
    struct Source: Decodable { let url: String }
    let type: String
    let audioSources: [Source]
  }

  /// An empty listing is a definite miss. A broken server or file can be retried.
  public func fetch(_ request: WordAudioRequest) async throws -> Clip? {
    // A guessed port might belong to another service. Check before disclosing a word.
    if verifyBeforeLookup { _ = try await checkConnection() }
    switch request {
    case .automatic(let query):
      var items = [
        URLQueryItem(name: "term", value: query.word.expression),
        URLQueryItem(name: "sources", value: query.sourceIDs.joined(separator: ",")),
      ]
      if let reading = query.word.reading, !reading.isEmpty {
        items.append(URLQueryItem(name: "reading", value: reading))
      }
      guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
        throw Failure.invalidEndpoint
      }
      components.queryItems = items
      // Python's parse_qs treats a literal plus as a space.
      components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(
        of: "+", with: "%2B")
      guard let url = components.url else { throw Failure.invalidEndpoint }
      let data = try await get(url, mime: "application/json")
      guard let listing = try? JSONDecoder().decode(Listing.self, from: data),
        listing.type == "audioSourceList"
      else { throw Failure.invalidResponse }
      // Keep server order within each source, including its speaker preferences.
      var candidates: [String: URL] = [:]
      var unsupported = false
      for entry in listing.audioSources {
        guard let parts = URLComponents(string: entry.url), parts.scheme == "http",
          parts.host == "127.0.0.1" || parts.host == "localhost",
          parts.user == nil, parts.password == nil,
          parts.query == nil, parts.fragment == nil
        else { throw Failure.invalidResponse }
        let path = parts.path.dropFirst()
        guard let slash = path.firstIndex(of: "/") else { throw Failure.invalidResponse }
        let source = String(path[..<slash])
        guard query.sourceIDs.contains(source), candidates[source] == nil else { continue }
        let key = String(path[path.index(after: slash)...])
        let file = try fileURL(source: source, key: key)
        if AudioFile.Format(rawValue: file.pathExtension.lowercased()) != nil {
          candidates[source] = file
        } else {
          unsupported = true
        }
      }
      for source in query.sourceIDs {
        if let file = candidates[source] {
          return try await download(file)
        }
      }
      if unsupported { throw Failure.unsupportedFormat }
      return nil
    case .selected(let source, let key):
      return try await download(fileURL(source: source, key: key))
    }
  }

  // An add-on URL points to the laptop's loopback interface. Use only its
  // validated path, always through the configured private desktop endpoint.
  private func fileURL(source: String, key: String) throws -> URL {
    let segments = [source] + key.components(separatedBy: "/")
    guard !source.contains("/"),
      segments.allSatisfy({
        !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") && !$0.contains("\0")
      })
    else { throw Failure.invalidResponse }
    return endpoint.appending(path: source + "/" + key)
  }

  private func download(_ url: URL) async throws -> Clip {
    guard let format = AudioFile.Format(rawValue: url.pathExtension.lowercased()) else {
      throw Failure.unsupportedFormat
    }
    let data = try await get(url, mime: format == .mp3 ? "audio/mpeg" : "audio/mp4")
    return Clip(data: data, format: format)
  }

  private static let session = URLSession(
    configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)

  private func get(_ url: URL, mime: String) async throws -> Data {
    let request = URLRequest(
      url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await Self.session.data(for: request)
    } catch let error as URLError
      where [
        .cannotConnectToHost, .cannotFindHost, .timedOut, .dnsLookupFailed, .networkConnectionLost,
        .notConnectedToInternet, .dataNotAllowed,
      ].contains(error.code)
    {
      throw Failure.unreachable
    }
    guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
    guard http.statusCode == 200 else { throw Failure.http(http.statusCode) }
    guard http.mimeType == mime, !data.isEmpty else { throw Failure.invalidResponse }
    return data
  }
}

/// Adapter for DeliveryWorker. The outbox checkpoints the durable media ID
/// before attempting any AnkiConnect writes.
public struct LocalAudioResolver: WordAudioResolver {
  private let server: LocalAudioServer
  private let media: any MediaStore

  public init(server: LocalAudioServer, media: any MediaStore) {
    self.server = server
    self.media = media
  }

  public func resolve(_ request: WordAudioRequest) async throws -> AudioFile? {
    let clip: LocalAudioServer.Clip
    do {
      guard let match = try await server.fetch(request) else { return nil }
      clip = match
    } catch LocalAudioServer.Failure.unsupportedFormat {
      // No compatible match for this note. Let the worker deliver the rest.
      return nil
    }
    return try await Self.save(clip, to: media)
  }

  public static func save(_ clip: LocalAudioServer.Clip, to media: any MediaStore) async throws
    -> AudioFile
  {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try clip.data.write(to: url)
    return try await media.save(from: url, format: clip.format)
  }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}
