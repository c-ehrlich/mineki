import MinekiDeinflection
import Testing

private func verb(_ word: String, _ type: String, form: String = "終止形-一般") -> JapaneseHeadword {
  JapaneseHeadword(dictionaryForm: word, fields: ["動詞", "一般", "*", "*", type, form])
}

@Test func headwordsRejectSurfaceOnlyAndMalformedRecords() {
  let past = verb("走る", "五段-ラ行", form: "連用形-促音便")
  #expect(JapaneseEntry(spelling: "走っ", headwords: [past]) == nil)
  #expect(JapaneseEntry(spelling: "走る", headwords: [past]) == nil)
  let bad = JapaneseHeadword(dictionaryForm: "走る", fields: ["動詞"])
  #expect(JapaneseEntry(spelling: "走る", headwords: [bad]) == nil)
  #expect(JapaneseEntry(spelling: "走った", headwords: [verb("走る", "五段-ラ行")]) == nil)
}

@Test func fallbackVerbsRemainPartOfSpeechChecked() {
  let japanese = JapaneseDeinflector()
  let verbs = [
    verb("稼ぐ", "五段-ガ行"), verb("結べる", "下一段-バ行"), verb("信ずる", "サ行変格"),
    verb("来る", "カ行変格"), verb("観察する", "サ行変格"),
  ]
  for (surface, expected) in [
    ("稼いだ", "稼ぐ"), ("結べなかった", "結べる"), ("信じて", "信ずる"),
    ("来ない", "来る"), ("観察した", "観察する"),
  ] {
    let matches = japanese.lookup(surface) { JapaneseEntry(spelling: $0, headwords: verbs) }
    #expect(matches.first?.entry.spelling == expected)
  }
  #expect(japanese.lookup("稼いた") { JapaneseEntry(spelling: $0, headwords: verbs) }.isEmpty)
}

@Test func headwordsCombineCompatibleSenses() {
  let noun = JapaneseHeadword(dictionaryForm: "安全", fields: ["名詞", "普通名詞", "一般", "*", "*", "*"])
  let adjective = JapaneseHeadword(dictionaryForm: "安全", fields: ["形状詞", "一般", "*", "*", "*", "*"])
  let entry = JapaneseEntry(spelling: "安全", headwords: [noun, adjective, noun])
  #expect(entry?.tags == ["n", "adj-na"])
  #expect(entry?.common == false)
}

@Test func rankLexicalAdjectivesAndDirectConjugations() {
  let japanese = JapaneseDeinflector()
  let entries = [
    JapaneseEntry(spelling: "めでたい", tags: ["adj-i"], common: true),
    JapaneseEntry(spelling: "めでる", tags: ["v1"], common: true),
    JapaneseEntry(spelling: "重い", tags: ["adj-i"]),
    JapaneseEntry(spelling: "運べる", tags: ["v1"]),
    JapaneseEntry(spelling: "運ぶ", tags: ["v5b"], common: true),
  ]
  let index = Dictionary(uniqueKeysWithValues: entries.map { ($0.spelling, $0) })
  for (surface, expected) in [("めでたい", "めでたい"), ("重き", "重い"), ("運べ", "運べる")] {
    #expect(japanese.lookup(surface) { index[$0] }.first?.entry.spelling == expected)
  }
}

@Test func listedCompoundsOutrankAuxiliaryInterpretations() {
  let japanese = JapaneseDeinflector()
  for (term, lexical, base) in [
    (
      "書き始めた", JapaneseEntry(spelling: "書き始める", tags: ["v1"]),
      JapaneseEntry(spelling: "書く", tags: ["v5k"], common: true)
    ),
    (
      "読みやすい", JapaneseEntry(spelling: "読みやすい", tags: ["adj-i"]),
      JapaneseEntry(spelling: "読む", tags: ["v5m"], common: true)
    ),
  ] {
    let index = [lexical.spelling: lexical, base.spelling: base]
    let matches = japanese.lookup(term) { index[$0] }
    #expect(matches.map(\.entry) == [lexical, base])
    let fallback = japanese.lookup(term) { $0 == base.spelling ? base : nil }
    #expect(fallback.map(\.entry) == [base])
  }
}
