import Foundation
import Security
import WordAudio

/// Keep the read key separate from desktop Anki and Cloudflare deployment credentials.
enum CloudAudioSettings {
  private static var item: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "Mineki.CloudAudio",
      kSecAttrAccount as String: "worker",
      kSecUseDataProtectionKeychain as String: true,
    ]
  }

  private static func client(_ code: String) throws -> CloudAudio {
    try CloudAudio(
      code: code, directory: URL.applicationSupportDirectory.appending(path: "Pronunciations"))
  }

  static func load() throws -> CloudAudio {
    var query = item
    query[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data, let code = String(data: data, encoding: .utf8)
    else { throw CloudAudio.Failure.setup }
    return try client(code)
  }

  static func connect(_ code: String) async throws -> [String: [String]] {
    let languages = try await client(code).refresh()
    let values: [String: Any] = [
      kSecValueData as String: Data(code.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var status = SecItemUpdate(item as CFDictionary, values as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(item.merging(values) { _, new in new } as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw Failure.keychain }
    return languages
  }

  static func disconnect() throws {
    let status = SecItemDelete(item as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain }
  }

  enum Failure: LocalizedError {
    case keychain
    var errorDescription: String? { "Couldn’t update the audio key in Keychain." }
  }
}
