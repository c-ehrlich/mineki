#if canImport(CryptoKit)
  import CryptoKit
  import Foundation
  import MinekiCore
  import Testing
  @testable import WordAudio

  struct CloudAudioTests {
    let code = "https://audio.example.com#" + String(repeating: "a", count: 64)

    @Test func privateSetupAndRouting() throws {
      for value in [
        "http://audio.example.com", "https://audio.example.com?x=1", "https://x@example.com",
        "https://audio.example.com/foo",
      ] {
        #expect(throws: CloudAudio.Failure.setup) {
          try CloudAudio(code: value + "#" + String(repeating: "b", count: 64))
        }
      }
      #expect(throws: CloudAudio.Failure.setup) {
        try CloudAudio(code: "https://audio.example.com#bad")
      }
      #expect(!CloudAudio.handles(.selected(source: "paiboon", key: "media/clip.mp3")))
      let old = try #require(
        LanguageProfile(language: .japanese, dictionaryIDs: [], audioSourceIDs: ["jpod"])
          .pronunciationQuery(for: Word(expression: "雨")))
      #expect(!CloudAudio.handles(.automatic(old)))
    }

    @Test func sendsOneAuthenticatedRequestWithOnlyTheLookupFields() throws {
      let cloud = try CloudAudio(code: code)
      let profile = LanguageProfile(
        language: .thai, dictionaryIDs: ["private"],
        audioSourceIDs: ["cloud:paiboon", "cloud:second"])
      let query = try #require(profile.pronunciationQuery(for: Word(expression: "แมว")))
      let request = try cloud.audioRequest(.automatic(query))
      #expect(request.url?.absoluteString == "https://audio.example.com/v1/audio")
      #expect(request.httpMethod == "POST")
      #expect(
        request.value(forHTTPHeaderField: "Authorization") == "Bearer "
          + String(repeating: "a", count: 64))
      let body = try #require(request.httpBody)
      let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
      #expect(json.keys.sorted() == ["language", "sources", "word"])
      #expect(json["language"] as? String == "th")
      #expect(json["word"] as? String == "แมว")
      #expect(json["sources"] as? [String] == ["paiboon", "second"])
      let jp = LanguageProfile(
        language: .japanese, dictionaryIDs: [], audioSourceIDs: ["cloud:jpod"])
      let reading = try #require(jp.pronunciationQuery(for: Word(expression: "雨", reading: "あめ")))
      let data = try #require(try cloud.audioRequest(.automatic(reading)).httpBody)
      let fields = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
      #expect(fields["reading"] as? String == "あめ")
    }

    func response(_ status: Int, _ mime: String, digest: String? = nil) throws -> URLResponse {
      var headers = ["Content-Type": mime]
      headers["X-Audio-SHA256"] = digest
      return try #require(
        HTTPURLResponse(
          url: URL(string: "https://audio.example.com")!, statusCode: status, httpVersion: nil,
          headerFields: headers))
    }

    @Test func onlyAcceptsSourceListsWithUniqueStableIDs() throws {
      let http = try response(200, "application/json")
      let data = Data(#"{"th":["paiboon","second"]}"#.utf8)
      #expect(try CloudAudio.decodeSources(data, http) == ["th": ["paiboon", "second"]])
      for bad in ["{}", #"{"th":[]}"#, #"{"th":["a","a"]}"#, #"{"th":["!a"]}"#] {
        #expect(throws: CloudAudio.Failure.sources) {
          try CloudAudio.decodeSources(Data(bad.utf8), http)
        }
      }
    }

    @Test func verifiesDownloadsAndDistinguishesMissesFromFailures() throws {
      let bytes = Data([1, 2, 3])
      let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
      let ok = try response(200, "audio/mpeg", digest: digest)
      #expect(try CloudAudio.decodeClip(bytes, ok)?.data == bytes)
      #expect(try CloudAudio.decodeClip(Data(), response(204, "text/plain")) == nil)
      #expect(throws: CloudAudio.Failure.clip) { try CloudAudio.decodeClip(Data([2]), ok) }
      for status in [200, 404, 503] {
        #expect(throws: CloudAudio.Failure.clip) {
          try CloudAudio.decodeClip(bytes, response(status, "audio/mpeg"))
        }
      }
      #expect(throws: CloudAudio.Failure.unauthorized) {
        try CloudAudio.decodeClip(Data(), response(401, "text/plain"))
      }
    }
  }
#endif
