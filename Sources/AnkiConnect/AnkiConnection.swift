import Foundation
import MinekiCore

#if canImport(Security)
  import Security
#endif

/// Keep the destination and credential together when changing laptops or switching to a mock.
public struct AnkiConnection: Sendable, CustomStringConvertible {
  public enum Failure: Error, Equatable {
    case invalidEndpoint
    case keychain(Int32)
  }

  public let endpoint: URL
  private let key: String?
  public var description: String { "AnkiConnection(\(endpoint))" }

  public init(endpoint: URL, key: String? = nil) throws {
    guard let parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false),
      ["http", "https"].contains(parts.scheme?.lowercased()),
      let host = parts.host, !host.isEmpty,
      parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
      (1...65535).contains(parts.port ?? 80)
    else { throw Failure.invalidEndpoint }
    self.endpoint = endpoint
    self.key = key?.isEmpty == true ? nil : key
  }

  public func client(media: any MediaStore) -> HTTPAnkiClient {
    HTTPAnkiClient(endpoint: endpoint, key: key, media: media)
  }

  private struct Record: Codable {
    let endpoint: URL
    let key: String?
  }

  init(record: Data) throws {
    let value = try JSONDecoder().decode(Record.self, from: record)
    try self.init(endpoint: value.endpoint, key: value.key)
  }

  func record() throws -> Data {
    try JSONEncoder().encode(Record(endpoint: endpoint, key: key))
  }
}

#if canImport(Security)
  /// App-only, device-local Keychain storage. The extension can enqueue without credentials.
  public actor KeychainConnectionStore {
    public enum Profile: String, Sendable { case laptop, development }
    private let profile: Profile

    public init(profile: Profile) { self.profile = profile }

    private var query: [String: Any] {
      [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "Mineki.AnkiConnect",
        kSecAttrAccount as String: profile.rawValue,
        kSecUseDataProtectionKeychain as String: true,
      ]
    }

    public func load() throws -> AnkiConnection? {
      var request = query
      request[kSecReturnData as String] = true
      var result: CFTypeRef?
      let status = SecItemCopyMatching(request as CFDictionary, &result)
      if status == errSecItemNotFound { return nil }
      guard status == errSecSuccess else { throw AnkiConnection.Failure.keychain(status) }
      guard let data = result as? Data else { throw AnkiConnection.Failure.keychain(errSecDecode) }
      return try AnkiConnection(record: data)
    }

    public func save(_ value: AnkiConnection) throws {
      let attributes: [String: Any] = [
        kSecValueData as String: try value.record(),
        kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
      ]
      var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
      if status == errSecItemNotFound {
        let item = query.merging(attributes) { _, new in new }
        status = SecItemAdd(item as CFDictionary, nil)
      }
      guard status == errSecSuccess else { throw AnkiConnection.Failure.keychain(status) }
    }

    public func clear() throws {
      let status = SecItemDelete(query as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else {
        throw AnkiConnection.Failure.keychain(status)
      }
    }
  }
#endif
