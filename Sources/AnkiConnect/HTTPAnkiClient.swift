import Foundation
import MinekiCore

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

public enum AnkiError: Error, Equatable {
  case http(Int)
  case remote(String)
  case incompatibleVersion(Int)
  case invalidResponse
  case invalidNote(String)
  case unexpectedFilename(String)
}

/// Never forward an API key or note to a redirect destination.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

public struct HTTPAnkiClient: AnkiClient, CatalogProvider {
  private let endpoint: URL
  private let key: String?
  private let media: any MediaStore
  private let session: URLSession

  public init(
    endpoint: URL, key: String? = nil, media: any MediaStore, session: URLSession = .shared
  ) {
    self.endpoint = endpoint
    self.key = key
    self.media = media
    self.session = session
  }

  private struct Request<Params: Encodable>: Encodable {
    let version = 6
    let action: String
    let params: Params
    let key: String?
  }

  private struct Response<Value: Decodable>: Decodable {
    let value: Value
    private enum Keys: CodingKey { case result, error }

    init(from decoder: Decoder) throws {
      let box = try decoder.container(keyedBy: Keys.self)
      if let error = try box.decode(String?.self, forKey: .error) {
        throw AnkiError.remote(error)
      }
      value = try box.decode(Value.self, forKey: .result)
    }
  }

  private func call<Value: Decodable>(
    _ action: String, params: some Encodable = [String: String](), timeout: TimeInterval = 30
  ) async throws -> Value {
    try await Self.send(
      Request(action: action, params: params, key: key), to: endpoint, session: session,
      timeout: timeout)
  }

  private static func send<Value: Decodable>(
    _ body: some Encodable, to endpoint: URL, session: URLSession, timeout: TimeInterval
  ) async throws -> Value {
    var request = URLRequest(url: endpoint, timeoutInterval: timeout)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(body)
    let (data, response) = try await session.data(for: request, delegate: NoRedirects())
    guard let http = response as? HTTPURLResponse else { throw AnkiError.invalidResponse }
    guard http.statusCode == 200 else { throw AnkiError.http(http.statusCode) }
    do {
      return try JSONDecoder().decode(Response<Value>.self, from: data).value
    } catch is DecodingError {
      throw AnkiError.invalidResponse
    }
  }

  public func checkConnection() async throws {
    try await Self.checkConnection(at: endpoint, key: key, session: session)
  }

  /// Setup checks a candidate before creating its outbox and media store.
  public static func checkConnection(
    at endpoint: URL, key: String? = nil, session: URLSession = .shared
  ) async throws {
    let version: Int = try await send(
      Request(action: "version", params: [String: String](), key: key), to: endpoint,
      session: session, timeout: 3)
    guard version >= 6 else { throw AnkiError.incompatibleVersion(version) }
  }

  public func fetchCatalog() async throws -> AnkiCatalog {
    let decks: [String: Int64] = try await call("deckNamesAndIds")
    let models: [String: Int64] = try await call("modelNamesAndIds")
    var types: [String: AnkiCatalog.NoteType] = [:]
    for (name, id) in models {
      let fields: [String] = try await call("modelFieldNames", params: ["modelName": name])
      guard !fields.isEmpty else { throw AnkiError.invalidResponse }
      types[name] = .init(id: id, fields: fields)
    }
    return AnkiCatalog(decks: decks, noteTypes: types)
  }

  public func sync() async throws {
    // AnkiConnect v6 returns JSON null on success.
    let result: Bool? = try await call("sync", timeout: 120)
    if result == false { throw AnkiError.invalidResponse }
  }

  public func findNotes(tag: String) async throws -> [Int64] {
    try await call("findNotes", params: ["query": "tag:\(tag)"])
  }

  private struct Payload: Encodable {
    struct Options: Encodable {
      let allowDuplicate = false
      let duplicateScope = "collection"
    }

    let deckName: String
    let modelName: String
    let fields: [String: String]
    let tags: [String]
    let options = Options()

    init(_ note: AnkiNote) {
      deckName = note.deck
      modelName = note.noteType
      fields = note.fields
      tags = note.tags
    }
  }

  private struct Validation: Decodable {
    let canAdd: Bool
    let error: String?
  }

  public func canAdd(_ note: AnkiNote) async throws -> Bool {
    let results: [Validation] = try await call(
      "canAddNotesWithErrorDetail", params: ["notes": [Payload(note)]])
    guard results.count == 1, let result = results.first else { throw AnkiError.invalidResponse }
    if result.canAdd { return true }
    guard let reason = result.error else { throw AnkiError.invalidResponse }
    if reason.localizedCaseInsensitiveContains("duplicate") { return false }
    throw AnkiError.invalidNote(reason)
  }

  public func storeMediaFile(_ file: MediaFile) async throws {
    let url = try await media.url(for: file)
    let data = try Data(contentsOf: url).base64EncodedString()
    let name: String = try await call(
      "storeMediaFile", params: ["filename": file.filename, "data": data])
    guard name == file.filename else { throw AnkiError.unexpectedFilename(name) }
  }

  public func add(_ note: AnkiNote) async throws -> Int64 {
    try await call("addNote", params: ["note": Payload(note)])
  }
}
