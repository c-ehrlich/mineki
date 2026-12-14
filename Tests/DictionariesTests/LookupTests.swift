import Foundation
import MinekiCore
import Testing
import ZIPFoundation

@testable import Dictionaries

private func row(_ word: String, _ meaning: Any, _ rule: String = "") -> [Any] {
  [word, "", "", rule, 0, [meaning], -1, ""]
}

private func fixture(_ test: (URL, LocalDictionary) async throws -> Void) async throws {
  let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  try await test(
    dir, LocalDictionary(url: dir.appending(path: "terms.db"), useSystemAnalysis: false))
}

private func archive(
  _ dir: URL, _ rows: [[Any]], title: String = "First",
  source: String = "en", invalidTail: Bool = false
) throws -> URL {
  let url = dir.appending(path: UUID().uuidString + ".zip")
  let zip = try Archive(url: url, accessMode: .create)
  func add(_ path: String, _ data: Data) throws {
    try zip.addEntry(
      with: path, type: .file, uncompressedSize: Int64(data.count),
      compressionMethod: .deflate
    ) { offset, count in
      data.subdata(in: Int(offset)..<Int(offset) + count)
    }
  }
  try add(
    "index.json",
    JSONSerialization.data(withJSONObject: [
      "title": title, "sourceLanguage": source, "format": 3,
    ]))
  try add("term_bank_1.json", JSONSerialization.data(withJSONObject: rows))
  if invalidTail { try add("term_bank_2.json", Data("[[".utf8)) }
  return url
}

@Test func bodyAndFormLinksCoexistAndSurviveReopening() async throws {
  try await fixture { dir, db in
    let contents: [Any] = [
      ["tag": "div", "data": ["content": "preamble"], "content": "skip"],
      [
        "tag": "ol",
        "content": [
          [
            "tag": "li",
            "content": [
              [
                "tag": "div", "data": ["content": "tags"],
                "content": [
                  ["tag": "span", "data": ["content": "tag"], "content": "vt"]
                ],
              ],
              "A < B & C", ["tag": "img", "path": "foo"],
            ],
          ],
          ["tag": "li", "content": "another"],
        ],
      ],
    ]
    let url = try archive(
      dir,
      [
        row("wound", "an injury", "n"), row("wound", ["wind", ["past"]], "v"),
        row("wind", ["type": "structured-content", "content": contents], "v"),
        row("wind", ["wound", ["alternative"]]), row("wound", ["wind", ["participle"]]),
      ])
    let id = try await db.importYomitanArchive(at: url, language: .english)
    let reopened = try LocalDictionary(
      url: dir.appending(path: "terms.db"), useSystemAnalysis: false)
    let profile = LanguageProfile(language: .init(rawValue: "en-US"), dictionaryIDs: [id])
    let entries = try await reopened.lookup("wound", in: profile)
    #expect(entries.count == 2)
    let wind = try #require(entries.first { $0.word.expression == "wind" })
    #expect(wind.definitions.map(\.html) == ["(vt) A &lt; B &amp; C", "another"])
    #expect(wind.definitions.first?.plainText == "(vt) A < B & C")
  }
}

@Test func failedReplacementAndProfiles() async throws {
  try await fixture { dir, db in
    let url = try archive(dir, [row("abide", "keep")])
    let a = try await db.importYomitanArchive(at: url, language: .english)
    let b = try await db.importYomitanArchive(
      at: archive(dir, [row("abide", "tolerate")], title: "Second"), language: .english)
    for bad in [
      try archive(dir, [row("abide", "different")], invalidTail: true),
      try archive(dir, [row("abide", "other")], source: "th"),
    ] {
      await #expect(throws: DictionaryError.self) {
        try await db.importYomitanArchive(at: bad, language: .english)
      }
    }
    let profile = LanguageProfile(language: .english, dictionaryIDs: [b, a])
    let entries = try await db.lookup("abide", in: profile)
    #expect(entries.flatMap(\.definitions).map(\.html) == ["tolerate", "keep"])
    for other in [
      LanguageProfile(language: .thai, dictionaryIDs: [a]),
      LanguageProfile(language: .english, dictionaryIDs: []),
    ] {
      #expect(try await db.lookup("abide", in: other).isEmpty)
    }
    let replacement = try archive(dir, [row("adore", "love")])
    #expect(try await db.importYomitanArchive(at: replacement, language: .english) == a)
    #expect(try await db.lookup("abide", in: profile).count == 1)
  }
}

@Test func tapAndSelectionUseOriginalUTF16() async throws {
  try await fixture { dir, db in
    let url = try archive(
      dir,
      [
        row("tore", ["tear", ["past"]], "v"), row("tear up", "rip"),
        row("hand over", "give"), row("hand", "part"), row("over", "above"),
        row("runner-up", "second place"), row("can't", "cannot"), row("can", "able"),
        row("not", "negation"), row("Brno", "city"), row("us", "pronoun"), row("US", "name"),
      ])
    let id = try await db.importYomitanArchive(at: url, language: .english)
    let p = LanguageProfile(language: .english, dictionaryIDs: [id])
    let sentence = "🪐 She handed it over."
    let ranges = ["handed", "over"].map { (sentence as NSString).range(of: $0) }
    for span in ranges {
      for offset in span.location..<NSMaxRange(span) {
        let hits = try await db.lookup(sentence, target: .tap(offset), in: p)
        #expect(hits.contains { $0.ranges == ranges && $0.entry.word.expression == "hand over" })
      }
    }
    for tap in [5, 14] {
      let torn = try await db.lookup("They tore it up.", target: .tap(tap), in: p)
      #expect(torn.first?.entry.word.expression == "tear up")
    }
    let picked = try await db.lookup(sentence, target: .selection(ranges[1]), in: p)
    #expect(picked.first?.entry.word.expression == "over")
    for target in [
      LookupTarget.tap(-1), .tap(Int.max), .selection(NSRange(location: 0, length: 1)),
      .selection(NSRange(location: NSNotFound, length: Int.max)),
    ] {
      #expect(try await db.lookup(sentence, target: target, in: p).isEmpty)
    }
    let phrase = "a runner‑up"
    for tap in 2..<phrase.utf16.count {
      let result = try await db.lookup(phrase, target: .tap(tap), in: p)
      #expect(result.first?.entry.word.expression == "runner-up")
      #expect(result.first?.ranges == [NSRange(location: 2, length: 9)])
    }
    let contraction = try await db.lookup("can’t", in: p)
    #expect(contraction.first?.word.expression == "can't")
    #expect(Set(contraction.map(\.word.expression)) == ["can't", "can", "not"])
    #expect(try await db.lookup("US", in: p).first?.word.expression == "US")
    #expect(try await db.lookup("Brno’s", in: p).contains { $0.word.expression == "Brno" })
  }
}

@Test func validatedSpellingAndCyclicLinksWithoutSystemAssets() async throws {
  try await fixture { dir, db in
    let url = try archive(
      dir,
      [
        row("tug", "pull"), row("brave", "bold"), row("party", "gathering"),
        row("arrived", ["arrival", ["alternative"]]), row("arrival", ["arrived", ["cycle"]]),
        row("arrived", ["missing", ["unresolved"]]), row("arrival", ["reach", ["variant"]]),
        row("reach", "attain"),
      ])
    let id = try await db.importYomitanArchive(at: url, language: .english)
    let p = LanguageProfile(language: .english, dictionaryIDs: [id])
    for (input, result) in [
      ("tugged", "tug"), ("tugging", "tug"), ("bravest", "brave"),
      ("parties", "party"), ("arrived", "reach"),
    ] {
      #expect(try await db.lookup(input, in: p).map(\.word.expression) == [result])
    }
    #expect(try await db.lookup("unknowns", in: p).isEmpty)
  }
}

@Test func rowFramingAcrossEveryByte() throws {
  let json = try JSONSerialization.data(withJSONObject: [
    row("🌊", String(repeating: "[\"a\\]b]", count: 200)), row("boats", ["boat", ["plural"]]),
  ])
  var stream = BankStream()
  var words = [String]()
  for byte in json {
    try stream.push(Data([byte])) { row in
      let fields = try #require(try JSONSerialization.jsonObject(with: row) as? [Any])
      words.append(try #require(fields.first as? String))
    }
  }
  #expect(stream.finished)
  #expect(words == ["🌊", "boats"])
}

@Test func formEvidenceBeatsDuplicateLinksWithoutSystemAnalysis() async throws {
  try await fixture { dir, db in
    let plural = row("axes", ["axis", ["plural"]], "n")
    let url = try archive(
      dir,
      [
        plural, plural, plural, row("axis", "a line of rotation", "n"),
        row("axes", ["axe", ["third-person", "singular", "present", "indicative"]], "v"),
        row("axe", "to cut", "v"),
        row("kine", "a collective", "n"), row("kine", ["cow", ["plural"]], "n"),
        row("cow", "an animal", "n"), row("kines", ["kine", ["plural"]], "n"),
        row("tines", "a separate sense", "n"), row("tines", ["tine", ["plural"]], "n"),
        row("tine", "a prong", "n"),
      ])
    let id = try await db.importYomitanArchive(at: url, language: .english)
    let profile = LanguageProfile(language: .english, dictionaryIDs: [id])
    for (input, expected) in [
      ("axes", ["axe", "axis"]), ("kine", ["kine", "cow"]), ("tines", ["tine", "tines"]),
    ] {
      let results = try await db.lookup(input, in: profile)
      #expect(results.map(\.word.expression) == expected)
    }
  }
}

@Test func separatedVerbUsesObjectShapeAndDictionaryPartOfSpeech() async throws {
  try await fixture { dir, db in
    let url = try archive(
      dir,
      [
        row("send", "dispatch", "v"), row("sent", ["send", ["past"]], "v"),
        row("send back", "return", "v"), row("back", "behind", "adv"),
        row("line", "mark", "v"), row("line up", "a roster", "n"), row("up", "above", "adv"),
      ])
    let id = try await db.importYomitanArchive(at: url, language: .english)
    let p = LanguageProfile(language: .english, dictionaryIDs: [id])
    for text in ["I sent them back.", "I sent the blue parcel back."] {
      let ranges = ["sent", "back"].map { (text as NSString).range(of: $0) }
      for range in ranges {
        let results = try await db.lookup(text, target: .tap(range.location), in: p)
        #expect(results.first?.entry.word.expression == "send back")
        #expect(results.first?.ranges == ranges)
      }
    }
    let nounOnly = try await db.lookup("We line them up.", target: .tap(3), in: p)
    #expect(nounOnly.first?.entry.word.expression == "line")
    let split = try await db.lookup("I sent them. Back home.", target: .tap(2), in: p)
    #expect(!split.contains { $0.entry.word.expression == "send back" })
  }
}

@Test func normalizeFormLinksAndRecoverFromDanglingLinks() async throws {
  try await fixture { dir, db in
    let url = try archive(
      dir,
      [
        row("runners‑up", ["runner-up", ["plural"]], "n"), row("runner‑up", "second", "n"),
        row("cycles", "rhythms", "n"), row("cycles", ["missing", ["plural"]], "n"),
        row("cycle", "ride a bicycle", "v"),
      ])
    let id = try await db.importYomitanArchive(at: url, language: .english)
    let p = LanguageProfile(language: .english, dictionaryIDs: [id])
    #expect(try await db.lookup("runners-up", in: p).first?.word.expression == "runner‑up")
    #expect(try await db.lookup("cycles", in: p).map(\.word.expression) == ["cycles", "cycle"])
  }
}

@Test func preservesEntriesWithinEachDictionary() async throws {
  try await fixture { dir, db in
    let bullets: [String: Any] = [
      "type": "structured-content",
      "content": [
        "tag": "ul",
        "content": [
          ["tag": "li", "content": "a place to sit"], ["tag": "li", "content": "a seat"],
        ],
      ],
    ]
    let a = try await db.importYomitanArchive(
      at: archive(
        dir, [row("chair", bullets, "n"), row("chair", "to preside\nto lead\na seat", "v")]),
      language: .english)
    let b = try await db.importYomitanArchive(
      at: archive(dir, [row("chair", "a seat")], title: "Other"), language: .english)
    let entries = try await db.lookup(
      "chair", in: LanguageProfile(language: .english, dictionaryIDs: [a, b]))
    #expect(
      entries.map { $0.definitionGroups.map { $0.map(\.plainText) } } == [
        [["a place to sit", "a seat"], ["to preside", "to lead", "a seat"]], [["a seat"]],
      ])
  }
}

@Test func preferencesSurviveReopeningReplacementAndRemoval() async throws {
  try await fixture { dir, db in
    let a = try await db.importYomitanArchive(
      at: archive(dir, [row("水", "water")], title: "JP: Everyday", source: "ja"),
      language: .japanese)
    let b = try await db.importYomitanArchive(
      at: archive(dir, [row("水", "H₂O")], title: "Science", source: "ja"), language: .japanese)
    let thai = try await db.importYomitanArchive(
      at: archive(dir, [row("น้ำ", "water")], title: "Science", source: "th"), language: .thai)
    var items = try await db.installed(for: .japanese)
    #expect(items.map(\.id) == [a, b])
    #expect(items.first?.title == "JP: Everyday")
    #expect(items.allSatisfy { $0.enabled })
    items.reverse()
    items[1].enabled = false
    try await db.savePreferences(items, for: .japanese)
    _ = try await db.importYomitanArchive(
      at: archive(dir, [row("水", "fresh water")], title: "JP: Everyday", source: "ja"),
      language: .japanese)
    let reopened = try LocalDictionary(url: dir.appending(path: "terms.db"))
    #expect(try await reopened.installed(for: .japanese) == items)
    let third = try await reopened.importYomitanArchive(
      at: archive(dir, [row("水", "liquid")], title: "More", source: "ja"), language: .japanese)
    let all = try await reopened.installed(for: .japanese)
    #expect(all.map(\.id) == [b, a, third])
    let profile = LanguageProfile(
      language: .japanese, dictionaryIDs: all.filter(\.enabled).map(\.id))
    #expect(
      try await reopened.lookup("水", in: profile).flatMap(\.definitions).map(\.plainText) == [
        "H₂O", "liquid",
      ])
    await #expect(throws: DictionaryError.self) {
      try await reopened.savePreferences(items, for: .japanese)
    }
    await #expect(throws: DictionaryError.self) {
      try await reopened.removeDictionary(id: thai, for: .japanese)
    }
    try await reopened.removeDictionary(id: a, for: .japanese)
    #expect(try await reopened.terms("水", in: a).isEmpty)
    #expect(try await reopened.installed(for: .japanese).map(\.id) == [b, third])
    #expect(try await reopened.installed(for: .thai).map(\.id) == [thai])
    _ = try await reopened.importYomitanArchive(
      at: archive(dir, [row("水", "water")], title: "JP: Everyday", source: "ja"),
      language: .japanese)
    let restored = try await reopened.installed(for: .japanese)
    #expect(restored.last?.id == a && restored.last?.enabled == true)
  }
}
