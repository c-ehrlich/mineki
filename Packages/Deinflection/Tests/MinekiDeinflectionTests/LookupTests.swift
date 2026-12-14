import MinekiDeinflection
import Testing

private let japanese = JapaneseDeinflector()

@Test func rankAndFilterUsingAllTags() {
  let entries = [
    JapaneseEntry(spelling: "行う", tags: ["v5u"], common: true),
    JapaneseEntry(spelling: "行く", tags: ["v5k-s"], common: true),
    JapaneseEntry(spelling: "行る", tags: ["n"]),
  ]
  let lookup = Dictionary(uniqueKeysWithValues: entries.map { ($0.spelling, $0) })
  let result = japanese.lookup("行った") { lookup[$0] }
  #expect(result.map(\.entry.spelling) == ["行く", "行う"])
  #expect(result.allSatisfy { $0.span == "行った" })
  #expect(japanese.ranked(entries, for: "行った") == japanese.ranked(entries.reversed(), for: "行った"))
  #expect(!entries[0].accepts(Candidate(lemma: "違う", partOfSpeech: "v5u")))
}

@Test func prefixLookupKeepsLongestMatchAndQueriesEachKeyOnce() {
  let entries = [
    "飛ぶ": JapaneseEntry(spelling: "飛ぶ", tags: ["v5b"]),
    "飛": JapaneseEntry(spelling: "飛", tags: ["n"]),
  ]
  var queries = Set<String>()
  let result = japanese.lookup("飛んじゃった。", includingPrefixes: true) { spelling in
    #expect(queries.insert(spelling).inserted)
    return entries[spelling]
  }
  #expect(result.map(\.span) == ["飛んじゃった", "飛"])
  #expect(result.map(\.entry.spelling) == ["飛ぶ", "飛"])
  #expect(japanese.lookup("飛んじゃった。") { entries[$0] }.isEmpty)
  #expect(japanese.lookup("", includingPrefixes: true) { entries[$0] }.isEmpty)
}

@Test func lookupPropagatesFailuresAndRechecksLaterAnalyses() {
  enum ReadError: Error { case unavailable }
  #expect(throws: ReadError.self) {
    try japanese.lookup("見た") { _ in throw ReadError.unavailable }
  }
  let entry = JapaneseEntry(spelling: "見る", tags: ["n"])
  let result = japanese.lookup("見るな", includingPrefixes: true) {
    $0 == entry.spelling ? entry : nil
  }
  #expect(result.map(\.span) == ["見る"])
  let irregular = JapaneseEntry(spelling: "いい", tags: ["adj-ix"])
  #expect(irregular.accepts(Candidate(lemma: "いい", partOfSpeech: "adj-i")))
}

@Test func dictionaryPriorityBreaksTiesWithoutDroppingReadings() {
  let common = JapaneseEntry(spelling: "飛ぶ", tags: ["v5b"], common: true)
  let rare = JapaneseEntry(spelling: "飛む", tags: ["v5m"])
  #expect(japanese.ranked([rare, common], for: "飛んだ") == [common, rare])
  let noun = JapaneseEntry(spelling: "うち", tags: ["n"], common: true)
  let verb = JapaneseEntry(spelling: "うつ", tags: ["v5t"], common: true)
  #expect(japanese.ranked([verb, noun], for: "うち").first == noun)
}

@Test func colloquialAndSegmentedSpans() {
  let examples = [
    ("飲んどいてね", "飲む", "v5m"),
    ("眠ってんの", "眠る", "v5r"),
    ("動かなくちゃダメ", "動く", "v5k"),
    ("払わなきゃならない", "払う", "v5u"),
    ("遊んじゃだめ", "遊ぶ", "v5b"),
    ("集まんなきゃ", "集まる", "v5r"),
    ("拾ってっちゃった", "拾う", "v5u"),
    ("泳いでくんない", "泳ぐ", "v5g"),
    ("届いたみたいです", "届く", "v5k"),
    ("踊ら", "踊る", "v5r"),
    ("泳いて\u{3099}", "泳ぐ", "v5g"),
  ]
  for (term, lemma, tag) in examples {
    let forms = japanese.candidates(for: term)
    #expect(
      forms.contains(Candidate(lemma: lemma, partOfSpeech: tag)), "Missing \(lemma) for \(term)")
    #expect(forms.first?.lemma.utf8.elementsEqual(term.utf8) == true)
  }
}

@Test func kanaStemsAndExpressiveAdjectives() {
  for (surface, word, tag) in [
    ("はなさ", "はなす", "v5s"),
    ("あつまら", "あつまる", "v5r"),
    ("サボら", "サボる", "v5r"),
    ("発見さ", "発見する", "vs-i"),
    ("見ちゃ", "見る", "v1"),
    ("転んじゃ", "転ぶ", "v5b"),
    ("ダサ", "ダサい", "adj-i"),
    ("すごーい", "すごい", "adj-i"),
    ("かわいぃ", "かわいい", "adj-i"),
    ("早う", "早い", "adj-i"),
  ] {
    let forms = japanese.candidates(for: surface)
    #expect(forms.contains(Candidate(lemma: word, partOfSpeech: tag)), "Missing \(word)")
  }
  #expect(!japanese.candidates(for: "そら").contains(Candidate(lemma: "そる", partOfSpeech: "v5r")))
  #expect(!japanese.candidates(for: "遊んちゃ").contains(Candidate(lemma: "遊ぶ", partOfSpeech: "v5b")))
}

@Test func commonLexicalVerbsAndCompoundNounsKeepTheirReadings() {
  for (text, first, other) in [
    (
      "分かれた", JapaneseEntry(spelling: "分かれる", tags: ["v1"], common: true),
      JapaneseEntry(spelling: "分かる", tags: ["v5r"], common: true)
    ),
    (
      "売り上げ", JapaneseEntry(spelling: "売り上げ", tags: ["n"], common: true),
      JapaneseEntry(spelling: "売り上げる", tags: ["v1"], common: true)
    ),
    (
      "くれた", JapaneseEntry(spelling: "くれる", tags: ["v1", "v1-s"], common: true),
      JapaneseEntry(spelling: "くる", tags: ["vk", "v5r"], common: true)
    ),
  ] {
    #expect(japanese.ranked([other, first], for: text) == [first, other])
  }
}

@Test func broadGodanRankingRespectsGemination() {
  let regular = JapaneseEntry(spelling: "かく", tags: ["v5k"], common: true)
  let geminated = JapaneseEntry(spelling: "かう", tags: ["v5u"])
  #expect(japanese.ranked([regular, geminated], for: "かった").first == geminated)
  #expect(japanese.ranked([regular, geminated], for: "かいた").first == regular)
}

@Test func shortFragmentsRequireAnUnresolvedSpanAndCompatiblePOS() {
  for (text, word, tag) in [
    ("まわら", "まわる", "v5r"), ("察さ", "察する", "vs-s"),
    ("察さ", "察する", "vs-i"),
  ] {
    let verb = JapaneseEntry(spelling: word, tags: [tag])
    #expect(!japanese.candidates(for: text).contains { $0.lemma == word })
    #expect(japanese.lookup(text) { $0 == word ? verb : nil }.map(\.entry) == [verb])
    #expect(
      japanese.lookup(text) { $0 == word ? JapaneseEntry(spelling: word, tags: ["n"]) : nil }
        .isEmpty)
  }
  let noun = JapaneseEntry(spelling: "まくら", tags: ["n"])
  let matches = japanese.lookup("まくら") { key in
    #expect(key != "まくる")
    return key == noun.spelling ? noun : nil
  }
  #expect(matches.map(\.entry) == [noun])
  #expect(japanese.fragmentCandidates(for: "そら").isEmpty)
  #expect(japanese.fragmentCandidates(for: "Aさ").isEmpty)
}

@Test func aRepeatedLongerHitStillSuppressesSpeculativePrefixes() {
  let verb = JapaneseEntry(spelling: "示す", tags: ["v5s"])
  let matches = japanese.lookup("示さない", includingPrefixes: true) { key in
    #expect(key != "示する")
    return key == verb.spelling ? verb : nil
  }
  #expect(matches.map(\.entry) == [verb])
}

@Test func listedKanaNounsCompeteWithVerbReadings() {
  for (text, verb, tag) in [
    ("こうし", "こうする", "vs-i"), ("かりん", "かりる", "v1"), ("キネ", "クル", "vk"),
  ] {
    let noun = JapaneseEntry(spelling: text, tags: ["n"])
    let other = JapaneseEntry(spelling: verb, tags: [tag], common: true)
    #expect(japanese.ranked([other, noun], for: text) == [noun, other])
  }
}

@Test func directSoundChangesOutrankSentenceEndings() {
  for (text, first, other) in [
    (
      "かぶって", JapaneseEntry(spelling: "かぶる", tags: ["v5r"]),
      JapaneseEntry(spelling: "かぶ", tags: ["n"], common: true)
    ),
    (
      "くすんだ", JapaneseEntry(spelling: "くすむ", tags: ["v5m"]),
      JapaneseEntry(spelling: "くす", tags: ["v5s"], common: true)
    ),
    (
      "いった", JapaneseEntry(spelling: "いく", tags: ["v5k-s"], common: true),
      JapaneseEntry(spelling: "いう", tags: ["v5u"], common: true)
    ),
    (
      "重んじます", JapaneseEntry(spelling: "重んじる", tags: ["v1"]),
      JapaneseEntry(spelling: "重んずる", tags: ["vz"])
    ),
  ] {
    #expect(japanese.ranked([other, first], for: text) == [first, other])
  }
}
