import MinekiDeinflection
import Testing

private let japanese = JapaneseDeinflector()

@Test func windowKeepsTheCompoundAndChecksEachKeyOnce() {
  let dictionary = [
    "予約": JapaneseEntry(spelling: "予約", tags: ["n", "vs"], common: true),
    "予約する": JapaneseEntry(spelling: "予約する", tags: ["vs-i"], common: true),
    "予": JapaneseEntry(spelling: "予", tags: ["n"]),
  ]
  let text = "予約しました。"
  let prefix = japanese.lookup(text, includingPrefixes: true) { dictionary[$0] }
  #expect(prefix.first?.entry.spelling == "予約する")
  var keys = Set<String>()
  let results = japanese.lookupWindow(text) { key in
    #expect(keys.insert(key).inserted)
    return dictionary[key]
  }
  #expect(results.map(\.entry.spelling) == ["予約", "予約する", "予"])
  #expect(results.first?.span == "予約")
  #expect(results.dropFirst().first?.span == "予約しました")
}

@Test func windowCanSelectAShorterSpanOfTheSameLemma() {
  let verb = JapaneseEntry(spelling: "走る", tags: ["v5r"], common: true)
  let text = "走ってみた。"
  let original = japanese.lookup(text, includingPrefixes: true) { $0 == "走る" ? verb : nil }
  let lexical = japanese.lookupWindow(text) { $0 == "走る" ? verb : nil }
  #expect(original.map(\.span) == ["走ってみた"])
  #expect(lexical.map(\.span) == ["走って"])
  #expect(original.map(\.entry) == lexical.map(\.entry))
}

@Test func windowRecognizesParticlesAndIndependentNounComponents() {
  for (text, word, tags, longer, otherTags) in [
    ("走ると聞いた", "走る", ["v5r"], "走ると", ["exp"]),
    ("交通機関にも", "交通", ["n"], "交通機関", ["n"]),
    ("旅をする人々", "旅", ["n"], "旅をする", ["exp"]),
    ("美しく見える", "美しい", ["adj-i"], "美しく見える", ["exp"]),
  ] {
    let dictionary = [
      word: JapaneseEntry(spelling: word, tags: Set(tags), common: true),
      longer: JapaneseEntry(spelling: longer, tags: Set(otherTags)),
    ]
    let result = japanese.lookupWindow(text) { dictionary[$0] }
    #expect(result.map(\.entry.spelling) == [word, longer])
  }
}

@Test func windowProtectsListedNounsAndRejectsWrongTags() {
  for (whole, start) in [("バスケット", "バス"), ("髪の毛", "髪")] {
    let result = japanese.lookupWindow(whole + "も") {
      [whole, start].contains($0) ? JapaneseEntry(spelling: $0, tags: ["n"], common: true) : nil
    }
    #expect(result.map(\.entry.spelling) == [whole, start])
  }
  #expect(japanese.lookupWindow("") { _ in nil }.isEmpty)
  #expect(
    japanese.lookupWindow("泳いだ。") {
      $0 == "泳ぐ" ? JapaneseEntry(spelling: $0, tags: ["n"]) : nil
    }.isEmpty)
  enum Offline: Error { case unavailable }
  #expect(throws: Offline.self) {
    try japanese.lookupWindow("泳いだ。") { _ in throw Offline.unavailable }
  }
}
