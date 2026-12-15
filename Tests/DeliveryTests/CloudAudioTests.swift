#if canImport(CryptoKit)
  import CryptoKit
  import CSQLite
  import Foundation
  import MinekiCore
  import Testing
  @testable import WordAudio

  struct CloudAudioTests {
    let code = "https://audio.example.com#" + String(repeating: "a", count: 64)

    @Test func privateSetupAndRouting() throws {
      let directory = FileManager.default.temporaryDirectory
      for value in [
        "http://audio.example.com", "https://audio.example.com?x=1", "https://x@example.com",
        "https://audio.example.com/foo",
      ] {
        #expect(throws: CloudAudio.Failure.self) {
          try CloudAudio(
            code: value + "#" + String(repeating: "b", count: 64), directory: directory)
        }
      }
      #expect(throws: CloudAudio.Failure.self) {
        try CloudAudio(code: "https://audio.example.com#bad", directory: directory)
      }
      #expect(!CloudAudio.handles(.selected(source: "paiboon", key: "media/clip.mp3")))
      let old = try #require(
        LanguageProfile(language: .japanese, dictionaryIDs: [], audioSourceIDs: ["jpod"])
          .pronunciationQuery(for: Word(expression: "雨")))
      #expect(!CloudAudio.handles(.automatic(old)))
    }

    @Test func verifiesLengthAndDigestBeforeSavingAudio() {
      let bytes = Data([1, 2, 3])
      let clip = CloudAudio.Clip(path: "test", size: 3, digest: Data(SHA256.hash(data: bytes)))
      #expect(clip.matches(bytes))
      #expect(!clip.matches(Data([3, 2, 1])))
      #expect(!clip.matches(Data([1, 2])))
    }

    @Test func matchesReadingSourceOrderAndLanguageOffline() throws {
      let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: directory) }
      let cloud = try CloudAudio(code: code, directory: directory)
      var db: OpaquePointer?
      try #require(sqlite3_open(cloud.index.path, &db) == SQLITE_OK)
      defer { sqlite3_close(db) }
      let sql = """
        PRAGMA user_version=1;
        CREATE TABLE packs(id INTEGER PRIMARY KEY, hash TEXT);
        INSERT INTO packs VALUES(1,lower(hex(zeroblob(32))));
        CREATE TABLE clips(id INTEGER PRIMARY KEY,pack INTEGER,start INTEGER,size INTEGER,digest BLOB);
        INSERT INTO clips VALUES(1,1,0,20,zeroblob(32)), (2,1,20,30,zeroblob(32));
        CREATE TABLE entries(language TEXT,expression TEXT,reading TEXT,source TEXT,clip INTEGER);
        INSERT INTO entries VALUES('ja','学校','がっこう','nhk16',1), ('ja','学校',NULL,'jpod',2),
          ('en','school',NULL,'wcp-us',2), ('ja','が','が','jpod',1),
        ('en','school',NULL,'alternative',1), ('en','book',NULL,'alternative',2),
        ('th','แมว',NULL,'paiboon',1), ('th','ไทย',NULL,'second',2);
        """
      try #require(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
      #expect(
        try CloudAudio.validate(cloud.index) == [
          "en": ["wcp-us", "alternative"], "ja": ["nhk16", "jpod"], "th": ["paiboon", "second"],
        ])
      func find(
        _ word: String, _ reading: String?, _ sources: [String], language: LanguageTag = .japanese
      ) throws -> Int? {
        let profile = LanguageProfile(
          language: language, dictionaryIDs: [], audioSourceIDs: sources.map { "cloud:" + $0 })
        let query = try #require(
          profile.pronunciationQuery(for: Word(expression: word, reading: reading)))
        #expect(CloudAudio.handles(.automatic(query)))
        return try cloud.lookup(query)?.size
      }
      #expect(try find("แมว", nil, ["paiboon", "second"], language: .thai) == 20)
      #expect(try find("ไทย", nil, ["paiboon", "second"], language: .thai) == 30)
      #expect(try find("แมว", nil, ["paiboon"], language: .english) == nil)
      #expect(try find("学校", "がっこう", ["nhk16", "jpod"]) == 20)
      #expect(try find("学校", "がっこう", ["jpod", "nhk16"]) == 30)
      #expect(try find("学校", "other", ["nhk16", "jpod"]) == 30)
      #expect(try find("学校", "other", ["nhk16"]) == nil)
      #expect(try find("か\u{3099}", nil, ["jpod"]) == 20)
      #expect(try find("School", "pronunciation", ["wcp-us"], language: .english) == 30)
      #expect(try find("school", nil, ["wcp-us"]) == nil)
      #expect(try find("school", nil, ["alternative", "wcp-us"], language: .english) == 20)
      #expect(try find("school", nil, ["wcp-us", "alternative"], language: .english) == 30)
      #expect(try find("book", nil, ["wcp-us", "alternative"], language: .english) == 30)
      try #require(sqlite3_exec(db, "PRAGMA user_version=2", nil, nil, nil) == SQLITE_OK)
      #expect(throws: CloudAudio.Failure.self) { try CloudAudio.validate(cloud.index) }
    }
  }
#endif
