import Dictionaries
import Foundation
import MinekiCore
import Testing

struct DictionaryStoreTests {
  @Test func importsThaiDictionaryAndLooksUpExactTerms() async throws {
    let folder = try makeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let archive = try zip(
      [
        ("index.json", json(["title": "Test Thai", "revision": "1", "format": 3])),
        (
          "term_bank_0.json",
          json([
            ["แมว", "", "", "", 0, ["cat"], 0, ""],
            ["กิน", "", "", "", 0, ["to eat"], 1, ""],
          ])
        ),
      ])
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let imported = try await store.importArchive(at: archive, archiveName: "thai.zip")
    #expect(imported.language == .thai)
    #expect(imported.kind == .terms)
    #expect(imported.termCount == 2)

    let profile = LanguageProfile(language: .thai, dictionaryIDs: [imported.id])
    let entries = try await store.lookup("แมว", in: profile)
    #expect(entries.count == 1)
    #expect(entries.first?.word.expression == "แมว")
    #expect(entries.first?.definitions.map(\.text) == ["cat"])
    #expect(entries.first?.definitions.first?.dictionary == "Test Thai")

    let missing = try await store.lookup("หมา", in: profile)
    #expect(missing.isEmpty)

    let disabled = try await store.lookup(
      "แมว", in: LanguageProfile(language: .thai, dictionaryIDs: []))
    #expect(disabled.isEmpty)
  }

  @Test func infersLanguageWhenTheArchiveDoesNotDeclareIt() async throws {
    let folder = try makeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let archive = try zip(
      [
        ("index.json", json(["title": "Undocumented", "format": 3])),
        (
          "term_bank_0.json",
          json([
            ["猫", "ねこ", "", "", 0, ["cat"], 0, ""],
            ["犬", "いぬ", "", "", 0, ["dog"], 1, ""],
          ])
        ),
      ])
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let imported = try await store.importArchive(at: archive)
    #expect(imported.language == .japanese)
  }

  @Test func looksUpJapaneseInflectionsAndReadings() async throws {
    let folder = try makeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let archive = try zip(
      [
        ("index.json", json(["title": "Test Japanese", "revision": "1", "format": 3])),
        (
          "term_bank_1.json",
          json([
            ["食べる", "たべる", "v1", "v1", 0, ["to eat"], 0, ""],
            ["見る", "みる", "v1", "v1", 10, ["to see"], 1, ""],
          ])
        ),
      ])
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let imported = try await store.importArchive(at: archive, archiveName: "jp.zip")
    let profile = LanguageProfile(language: .japanese, dictionaryIDs: [imported.id])

    for query in ["食べた", "食べます", "たべる"] {
      let entries = try await store.lookup(query, in: profile)
      #expect(entries.first?.word.expression == "食べる", "query \(query)")
      #expect(entries.first?.word.reading == "たべる", "query \(query)")
      #expect(entries.first?.definitions.map(\.text) == ["to eat"], "query \(query)")
    }

    let unknown = try await store.lookup("走った", in: profile)
    #expect(unknown.isEmpty)
  }

  @Test func filtersInflectionsByPartOfSpeech() async throws {
    let folder = try makeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    // 見る is a verb, but 見 is also a noun; an inflected verb must prefer
    // the verb row rather than the noun.
    let archive = try zip(
      [
        ("index.json", json(["title": "POS", "format": 3])),
        (
          "term_bank_0.json",
          json([
            ["見", "み", "n", "", 0, ["the act of seeing"], 0, ""],
            ["見る", "みる", "v1", "v1", 0, ["to see"], 1, ""],
          ])
        ),
      ])
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let imported = try await store.importArchive(at: archive)
    let profile = LanguageProfile(language: .japanese, dictionaryIDs: [imported.id])
    let entries = try await store.lookup("見た", in: profile)
    #expect(entries.first?.word.expression == "見る")
    #expect(entries.first?.definitions.map(\.text) == ["to see"])
  }

  @Test func acceptsGenericGodanTagsFromJitendex() async throws {
    let folder = try makeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let archive = try zip([
      ("index.json", json(["title": "Godan", "format": 3])),
      (
        "term_bank_0.json",
        json([
          ["走る", "はしる", "★", "v5", 0, ["to run"], 0, ""],
        ])
      ),
    ])
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let imported = try await store.importArchive(at: archive)
    let profile = LanguageProfile(language: .japanese, dictionaryIDs: [imported.id])
    let entries = try await store.lookup("走った", in: profile)
    #expect(entries.first?.word.expression == "走る")
    #expect(entries.first?.definitions.map(\.text) == ["to run"])
  }

  @Test func frequencyOnlyArchivesRankHomographs() async throws {
    let folder = try makeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let terms = try zip([
      ("index.json", json(["title": "Meanings", "format": 3])),
      (
        "term_bank_0.json",
        json([
          ["水松", "みる", "n", "", 0, ["stag seaweed"], 0, ""],
          ["見る", "みる", "v1", "v1", 0, ["to see"], 1, ""],
        ])
      ),
    ])
    let frequency = try zip([
      ("index.json", json(["title": "Rank", "format": 3])),
      (
        "term_meta_bank_0.json",
        json([
          ["みる", "freq", ["reading": "みる", "value": 50]],
          ["水松", "freq", ["value": 9000]],
        ])
      ),
    ])
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let meanings = try await store.importArchive(at: terms)
    let ranks = try await store.importArchive(at: frequency)
    #expect(ranks.kind == .frequency)
    #expect(ranks.termCount == 2)
    #expect(ranks.language == .japanese)

    let profile = LanguageProfile(
      language: .japanese, dictionaryIDs: [ranks.id, meanings.id])
    let entries = try await store.lookup("みる", in: profile)
    #expect(entries.first?.word.expression == "見る")
    #expect(entries.first?.definitions.map(\.text) == ["to see"])
  }

  @Test func pitchBanksDoNotBecomeDefinitions() async throws {
    let folder = try makeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let meanings = try zip([
      ("index.json", json(["title": "Meaning Test", "format": 3])),
      ("term_bank_0.json", json([["見る", "みる", "", "", 0, ["to see"], 0, ""]])),
    ])
    let pitch = try zip([
      ("index.json", json(["title": "Pitch Test", "format": 3])),
      ("term_bank_0.json", json([["見る", "みる", "", "", 0, ["LHH"], 0, ""]])),
    ])
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let terms = try await store.importArchive(at: meanings)
    let pitchDictionary = try await store.importArchive(at: pitch, archiveName: "pitch-test.zip")
    #expect(pitchDictionary.kind == .pitch)

    let profile = LanguageProfile(
      language: .japanese, dictionaryIDs: [pitchDictionary.id, terms.id])
    let entries = try await store.lookup("みる", in: profile)
    #expect(entries.first?.definitions.map(\.text) == ["to see"])
  }

  @Test func installedIncludesDictionariesImportedBeforeTheFirstScan() async throws {
    let folder = try makeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let directory = folder.appending(path: "Dictionaries")
    let first = try zip([
      ("index.json", json(["title": "First", "format": 3])),
      ("term_bank_0.json", json([["猫", "ねこ", "", "", 0, ["cat"], 0, ""]])),
    ])
    let second = try zip([
      ("index.json", json(["title": "Second", "format": 3])),
      ("term_bank_0.json", json([["犬", "いぬ", "", "", 0, ["dog"], 0, ""]])),
    ])
    let writer = try DictionaryStore(directory: directory)
    _ = try await writer.importArchive(at: first)

    // A fresh store has not scanned the directory yet. Importing another
    // dictionary must not hide the one already on disk.
    let reader = try DictionaryStore(directory: directory)
    _ = try await reader.importArchive(at: second)
    #expect(try await reader.installed().count == 2)
  }

  @Test func reimportingTheSameDictionaryReplacesIt() async throws {
    let folder = try makeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let first = try zip(
      [
        ("index.json", json(["title": "Replace Me", "revision": "1", "format": 3])),
        ("term_bank_0.json", json([["แมว", "", "", "", 0, ["cat"], 0, ""]])),
      ])
    let second = try zip(
      [
        ("index.json", json(["title": "Replace Me", "revision": "1", "format": 3])),
        (
          "term_bank_0.json",
          json([
            ["แมว", "", "", "", 0, ["cat", "a feline"], 0, ""],
            ["หมา", "", "", "", 0, ["dog"], 1, ""],
          ])
        ),
      ])
    let original = try await store.importArchive(at: first)
    let replacement = try await store.importArchive(at: second)
    #expect(original.id == replacement.id)
    #expect(replacement.termCount == 2)
    #expect(try await store.installed().count == 1)

    let profile = LanguageProfile(language: .thai, dictionaryIDs: [replacement.id])
    let entries = try await store.lookup("แมว", in: profile)
    #expect(entries.first?.definitions.map(\.text) == ["cat\na feline"])
  }

  @Test func rejectsUnsupportedFormatsAndPlainZips() async throws {
    let folder = try makeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let old = try zip([
      ("index.json", json(["title": "Old Format", "format": 1])),
      ("term_bank_0.json", json([["x", "", "", "", 0, ["x"], 0, ""]])),
    ])
    await #expect(throws: DictionaryImportError.self) {
      _ = try await store.importArchive(at: old)
    }

    let notADictionary = try zip([("readme.txt", Data("hello".utf8))])
    await #expect(throws: DictionaryImportError.self) {
      _ = try await store.importArchive(at: notADictionary)
    }
  }

  @Test func rendersStructuredContentToHTMLAndPlainText() {
    let glossary: [Any] = [
      [
        "type": "structured-content",
        "content": [
          ["tag": "ruby", "content": ["猫", ["tag": "rt", "content": "ねこ"]]],
          ["tag": "div", "content": "cat"],
          ["tag": "span", "style": ["fontWeight": "bold"], "content": " (animal)"],
          [
            "tag": "a", "href": "javascript:alert(1)",
            "content": ["tag": "b", "content": "unsafe"],
          ],
        ],
      ]
    ]
    let output = GlossaryRenderer.render(glossary)
    #expect(output.html.contains("<ruby>猫<rt>ねこ</rt></ruby>"))
    #expect(output.html.contains("<div>cat</div>"))
    #expect(output.html.contains("<span style=\"font-weight: bold\"> (animal)</span>"))
    #expect(!output.html.contains("javascript:"))
    #expect(!output.html.contains("<script>"))
    #expect(output.text.contains("猫"))
    #expect(!output.text.contains("ねこ"))
    #expect(output.text.contains("cat"))
    #expect(output.text.contains("unsafe"))
  }

  @Test func marksFrequencyBanks() async throws {
    let folder = try makeFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let archive = try zip([
      ("index.json", json([
        "title": "Test Frequency", "format": 3, "frequencyMode": "rank-based",
      ])),
      ("term_bank_0.json", json([["猫", "ねこ", "", "", 0, ["1"], 0, ""]])),
    ])
    let store = try DictionaryStore(directory: folder.appending(path: "Dictionaries"))
    let imported = try await store.importArchive(at: archive)
    #expect(imported.kind == .frequency)
  }
}

// MARK: - Fixtures

private func makeFolder() throws -> URL {
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  return folder
}

private func json(_ value: Any) throws -> Data {
  try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
}

/// A minimal stored-method ZIP, enough to exercise the reader without a
/// third-party archiver in the test target.
private func zip(_ files: [(String, Data)]) throws -> URL {
  var local = Data()
  var central = Data()
  var offset: UInt32 = 0
  for (name, contents) in files {
    let nameData = Data(name.utf8)
    let start = offset
    local.append(uint32: 0x0403_4b50)
    local.append(uint16: 20)
    local.append(uint16: 0)
    local.append(uint16: 0)
    local.append(uint16: 0)
    local.append(uint16: 0)
    local.append(uint32: 0)
    local.append(uint32: UInt32(contents.count))
    local.append(uint32: UInt32(contents.count))
    local.append(uint16: UInt16(nameData.count))
    local.append(uint16: 0)
    local.append(nameData)
    local.append(contents)
    offset += UInt32(30 + nameData.count + contents.count)

    central.append(uint32: 0x0201_4b50)
    central.append(uint16: 20)
    central.append(uint16: 20)
    central.append(uint16: 0)
    central.append(uint16: 0)
    central.append(uint16: 0)
    central.append(uint16: 0)
    central.append(uint32: 0)
    central.append(uint32: UInt32(contents.count))
    central.append(uint32: UInt32(contents.count))
    central.append(uint16: UInt16(nameData.count))
    central.append(uint16: 0)
    central.append(uint16: 0)
    central.append(uint16: 0)
    central.append(uint16: 0)
    central.append(uint32: 0)
    central.append(uint32: start)
    central.append(nameData)
  }

  var archive = local
  archive.append(central)
  archive.append(uint32: 0x0605_4b50)
  archive.append(uint16: 0)
  archive.append(uint16: 0)
  archive.append(uint16: UInt16(files.count))
  archive.append(uint16: UInt16(files.count))
  archive.append(uint32: UInt32(central.count))
  archive.append(uint32: UInt32(local.count))
  archive.append(uint16: 0)

  let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).zip")
  try archive.write(to: url)
  return url
}

private extension Data {
  mutating func append(uint16 value: UInt16) {
    append(UInt8(value & 0xff))
    append(UInt8((value >> 8) & 0xff))
  }

  mutating func append(uint32 value: UInt32) {
    append(UInt8(value & 0xff))
    append(UInt8((value >> 8) & 0xff))
    append(UInt8((value >> 16) & 0xff))
    append(UInt8((value >> 24) & 0xff))
  }
}
