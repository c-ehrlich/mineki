import Dictionaries
import Foundation
import MinekiCore
import Testing

@testable import Mineki

struct DictionaryLibraryTests {
  @MainActor
  @Test(arguments: [StudyLanguage.thai, .japanese])
  func importedRowsKeepIndependentLineSelections(language: StudyLanguage) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try DictionaryStore(directory: folder)
    let thai = language == .thai
    let word = thai ? "กิน" : "食べる"
    let reading = thai ? "" : "たべる"
    let rules = thai ? "" : "v1"
    let title = thai ? "LEXiTRON test" : "Japanese test"
    let lines: [Any] =
      thai
      ? ["eat & drink\nMW: -\nconsume"]
      : [
        [
          "type": "structured-content",
          "content": [
            ["tag": "li", "content": "eat & drink"], ["tag": "li", "content": "consume"],
          ],
        ]
      ]
    let archive = try zipFixture([
      ("index.json", json(["title": title, "sourceLanguage": language.tag.rawValue, "format": 3])),
      (
        "term_bank_1.json",
        json([
          [word, reading, "", rules, 10, lines, 1, ""],
          [word, reading, "", rules, 0, ["consume", "use up"], 2, ""],
        ])
      ),
    ])
    defer { try? FileManager.default.removeItem(at: archive) }
    let dictionary = try await store.importArchive(at: archive)
    let profile = LanguageProfile(language: language.tag, dictionaryIDs: [dictionary.id])
    let entries = try await store.lookup(thai ? word : "食べた", in: profile)
    var choices = DefinitionChoices(entries: entries)
    try #require(choices.groups.count == 2)
    #expect(choices.groups[0].map(\.text) == ["eat & drink", "consume"])
    #expect(choices.groups[1].map(\.text) == ["consume", "use up"])
    #expect(choices.checked == choices.groups[0])
    choices.toggle(choices.groups[1])
    #expect(choices.checked.count == 4)
    #expect(CardDraft(choices: choices).selected == ["eat & drink", "consume", "use up"])
    choices.toggle(choices.groups[0])
    #expect(choices.checked == choices.groups[1])
    choices.toggle([choices.groups[1][0]])
    #expect(choices.checked.map(\.text) == ["use up"])
    choices.toggle([choices.groups[1][1]])
    #expect(DefinitionChoices(entries: entries, previous: choices.selection).checked.isEmpty)
  }

  @Test func bundledArchivesArePackagedWithTheApp() {
    let archives = DictionaryLibrary.bundledArchives()
    #expect(archives.count == DictionaryLibrary.bundledDictionaryNames.count)
    for (_, url) in archives {
      #expect(FileManager.default.fileExists(atPath: url.path))
    }
  }

  @MainActor
  @Test func bundledDictionariesInstallOnceAndStayDeleted() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let suiteName = "MinekiTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let japanese = try zipFixture([
      ("index.json", json(["title": "Bundled Japanese", "format": 3])),
      ("term_bank_0.json", json([["猫", "ねこ", "", "", 0, ["cat"], 0, ""]])),
    ])
    let thai = try zipFixture([
      ("index.json", json(["title": "Bundled Thai", "format": 3])),
      ("term_bank_0.json", json([["แมว", "", "", "", 0, ["cat"], 0, ""]])),
    ])
    let manual = try zipFixture([
      ("index.json", json(["title": "Manual", "format": 3])),
      ("term_bank_0.json", json([["犬", "いぬ", "", "", 0, ["dog"], 0, ""]])),
    ])
    let directory = folder.appending(path: "Dictionaries")
    let writer = try DictionaryStore(directory: directory)
    _ = try await writer.importArchive(at: manual)

    // Import the seeds through a store that has not scanned the directory yet.
    let store = try DictionaryStore(directory: directory)
    let library = DictionaryLibrary(store: store, defaults: defaults)

    let first = await library.installBundledDictionaries([
      ("jitendex", japanese), ("lexitron-th-en", thai),
    ])
    #expect(first.count == 2)
    #expect(library.dictionaries.count == 3)
    #expect(library.enabled[LanguageTag.japanese.rawValue]?.isEmpty == false)
    #expect(library.enabled[LanguageTag.thai.rawValue]?.isEmpty == false)

    let installed = try await store.installed()
    let jitendex = try #require(installed.first { $0.title == "Bundled Japanese" })
    await library.remove(jitendex)
    #expect(library.dictionaries.count == 2)

    let second = await library.installBundledDictionaries([
      ("jitendex", japanese), ("lexitron-th-en", thai),
    ])
    #expect(second.isEmpty)
    let remaining = try await store.installed()
    #expect(remaining.count == 2)
    #expect(!library.isEnabled(jitendex))
  }
}

// MARK: - Fixtures

private func json(_ value: Any) throws -> Data {
  try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
}

/// Minimal stored-method ZIP writer; the importer only needs the central
/// directory and uncompressed entries for these fixtures.
private func zipFixture(_ files: [(String, Data)]) throws -> URL {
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

extension Data {
  fileprivate mutating func append(uint16 value: UInt16) {
    append(UInt8(value & 0xff))
    append(UInt8((value >> 8) & 0xff))
  }

  fileprivate mutating func append(uint32 value: UInt32) {
    append(UInt8(value & 0xff))
    append(UInt8((value >> 8) & 0xff))
    append(UInt8((value >> 16) & 0xff))
    append(UInt8((value >> 24) & 0xff))
  }
}
