import AnkiConnect
import Darwin
import Foundation

enum AnkiDiscovery {
  enum Failure: LocalizedError, Equatable {
    case unknownComputer
    case notFound(String)
    case keyRequired(URL)

    var errorDescription: String? {
      switch self {
      case .unknownComputer:
        "Check the computer name in Tailscale and make sure both devices are connected with MagicDNS enabled."
      case .notFound(let host):
        "AnkiConnect didn’t answer on ports 8765 or 443. Check Anki and Tailscale Serve on \(host), or enter a custom HTTPS port."
      case .keyRequired:
        "Enter the API key from AnkiConnect on your computer."
      }
    }
  }

  // Only an explicit URL may carry credentials. Never retry a key on another port.
  static func find(
    _ input: String, resolve: (String) async -> String? = resolveName,
    probe: (URL) async throws -> Void = { try await HTTPAnkiClient.checkConnection(at: $0) }
  ) async throws -> URL {
    let name = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let host: String
    if isMagicDNSName(name) {
      host = name
    } else {
      guard isLabel(name) else { throw SetupError.address }
      guard let resolved = await resolve(name), resolved.hasPrefix(name + "."),
        isMagicDNSName(resolved)
      else { throw Failure.unknownComputer }
      host = resolved
    }

    for suffix in [":8765", ""] {
      try Task.checkCancellation()
      guard let url = URL(string: "https://\(host)\(suffix)") else { throw SetupError.address }
      do {
        try await probe(url)
        return url
      } catch AnkiError.remote(let message) where requiresKey(message) {
        throw Failure.keyRequired(url)
      } catch AnkiError.http, AnkiError.invalidResponse {
        continue
      } catch let error as URLError where error.code != .cancelled {
        continue
      }
    }
    throw Failure.notFound(host)
  }

  static func requiresKey(_ message: String) -> Bool {
    message.lowercased() == "valid api key must be provided"
  }

  /// Use only the connected Tailscale host. AnkiConnect paths and keys stay with AnkiConnect.
  static func audioEndpoint(for endpoint: URL?) -> URL? {
    guard let endpoint, endpoint.scheme?.lowercased() == "https",
      let host = endpoint.host?.lowercased(), isMagicDNSName(host), endpoint.port != 8443
    else { return nil }
    return URL(string: "https://\(host):8443")
  }

  private static func isMagicDNSName(_ name: String) -> Bool {
    let labels = name.split(separator: ".", omittingEmptySubsequences: false)
    return labels.count == 4 && name.hasSuffix(".ts.net")
      && labels.allSatisfy { isLabel(String($0)) }
  }

  private static func isLabel(_ name: String) -> Bool {
    (1...63).contains(name.utf8.count) && !name.hasPrefix("-") && !name.hasSuffix("-")
      && name.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
  }

  /// Use the system resolver so Tailscale's scoped DNS search domain applies.
  private static func resolveName(_ name: String) async -> String? {
    await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        var hints = addrinfo()
        hints.ai_flags = AI_CANONNAME
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(name, nil, &hints, &result) == 0, let result else {
          continuation.resume(returning: nil)
          return
        }
        defer { freeaddrinfo(result) }
        let canonical = result.pointee.ai_canonname.map { String(cString: $0).lowercased() }
        continuation.resume(
          returning: canonical?.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
      }
    }
  }
}
