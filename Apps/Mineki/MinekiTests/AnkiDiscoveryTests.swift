import AnkiConnect
import Foundation
import Testing

@testable import Mineki

struct AnkiDiscoveryTests {
  private let host = "study-mac.example.ts.net"

  @Test func shortNameUsesDefaultPortFirst() async throws {
    var attempts: [URL] = []
    let result = try await AnkiDiscovery.find(
      " Study-Mac\n",
      resolve: { name in
        #expect(name == "study-mac")
        return host
      },
      probe: { attempts.append($0) })
    #expect(result.absoluteString == "https://study-mac.example.ts.net:8765")
    #expect(attempts == [result])
  }

  @Test func serveAfterUnrelatedResponse() async throws {
    var ports: [Int] = []
    let result = try await AnkiDiscovery.find(host) { _ in
      Issue.record("Already qualified")
      return nil
    } probe: { url in
      ports.append(url.port ?? 443)
      if url.port == 8765 { throw AnkiError.invalidResponse }
    }
    #expect(ports == [8765, 443])
    #expect(result.absoluteString == "https://study-mac.example.ts.net")
  }

  @Test func offerCustomPortOnlyAfterBothMiss() async {
    var ports: [Int] = []
    await #expect(throws: AnkiDiscovery.Failure.notFound(host)) {
      try await AnkiDiscovery.find(
        host,
        probe: { url in
          ports.append(url.port ?? 443)
          if url.port == 8765 { throw URLError(.cannotConnectToHost) }
          throw AnkiError.http(404)
        })
    }
    #expect(ports == [8765, 443])
  }

  @Test func keyChallengePinsTheRespondingPort() async throws {
    let url = try #require(URL(string: "https://\(host):8765"))
    var attempts: [URL] = []
    await #expect(throws: AnkiDiscovery.Failure.keyRequired(url)) {
      try await AnkiDiscovery.find(
        host,
        probe: { endpoint in
          attempts.append(endpoint)
          throw AnkiError.remote("valid api key must be provided")
        })
    }
    #expect(attempts == [url])
  }

  @Test func stopOnIncompatibleAnkiOrCancellation() async {
    await #expect(throws: AnkiError.incompatibleVersion(5)) {
      try await AnkiDiscovery.find(host, probe: { _ in throw AnkiError.incompatibleVersion(5) })
    }
    await #expect(throws: URLError(.cancelled)) {
      try await AnkiDiscovery.find(host, probe: { _ in throw URLError(.cancelled) })
    }
  }

  @Test(arguments: [
    nil, "study-mac.local", "other.example.ts.net", "study-mac.ts.net",
    "study-mac.foo.ts.net.evil.test",
  ])
  func onlyResolveTheNamedTailscaleComputer(result: String?) async {
    await #expect(throws: AnkiDiscovery.Failure.unknownComputer) {
      try await AnkiDiscovery.find(
        "study-mac", resolve: { _ in result },
        probe: { _ in
          Issue.record("Unexpected request")
        })
    }
  }

  @MainActor @Test func disallowCredentialsOnGuessesAndRemoteHTTP() async {
    let session = AnkiSession()
    for target in ["study-mac", host, "http://\(host):8765"] {
      await #expect(throws: SetupError.address) {
        try await session.connect(address: target, key: "test-only")
      }
    }
    #expect(session.endpoint == nil)
    #expect(!session.connecting)
  }
}
