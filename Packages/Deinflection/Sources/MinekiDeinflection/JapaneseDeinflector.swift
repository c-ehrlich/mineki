/// Produces hypotheses with JMdict-compatible tags. Filter them using your dictionary.
public struct JapaneseDeinflector: Deinflector {
  public init() {}

  public func candidates(for text: String) -> [Candidate] {
    guard !text.isEmpty else { return [] }
    var search = Search()
    search.expand(text)
    // Katakana emphasis can cover the root alone or the entire inflection.
    // Keep the original spelling and project kana-only analyses back to katakana.
    if let reading = Kana.hiraganaReading(text) {
      var kana = Search()
      kana.expand(reading)
      for candidate in kana.results.dropFirst() {
        search.add(Kana.katakana(candidate.lemma), candidate.partOfSpeech)
      }
    }
    return search.results
  }
}

private struct Search {
  static let limit = 128
  var results: [Candidate] = []
  var seen: Set<Candidate> = []

  mutating func expand(_ text: String) {
    add(text, nil)
    // A derived lemma can itself be inflected. Traverse in discovery order so
    // shallow analyses take priority when a long span reaches the work limit.
    var index = 0
    while index < results.count && results.count < Self.limit {
      analyze(results[index])
      index += 1
    }
  }

  mutating func add(_ lemma: String, _ tag: String?) {
    guard results.count < Self.limit else { return }
    let candidate = Candidate(lemma: lemma, partOfSpeech: tag)
    if seen.insert(candidate).inserted { results.append(candidate) }
  }

  mutating func analyze(_ candidate: Candidate) {
    let text = candidate.lemma
    if candidate.partOfSpeech == nil {
      if canEndIchidanStem(text.last) { add(text + "る", "v1") }
      let hasKanji = text.unicodeScalars.contains { $0.properties.isIdeographic }
      if hasKanji || (text.count >= 2 && text.allSatisfy({ ("ぁ"..."ゖ").contains($0) })) {
        add(text + "い", "adj-i")
      }
      // As with a clipped -tte form, a span can break after the sound
      // change in -ite or -ide. Require kanji to disambiguate short kana.
      if hasKanji && text.hasSuffix("い") {
        let stem = String(text.dropLast())
        add(stem + "く", "v5k")
        add(stem + "ぐ", "v5g")
      }
      analyzePredicate(text)
    }
    matchEndings(text, outer: candidate.partOfSpeech)
  }

  private mutating func matchEndings(_ text: String, outer: String?) {
    Endings.japanese.suffixes.visit(text) { root, ending in
      // Only peel an auxiliary if the outer conjugation agrees with its class.
      guard outer == nil || outer == ending.outerTag else { return }
      guard !root.isEmpty || ending.allowsEmptyRoot else { return }
      if ending.tag == "v1" && !canEndIchidanStem(root.last) { return }
      let lemma = String(root) + ending.dictionary
      add(lemma, ending.tag)
      if ending.tag == "adj-i" && lemma == "よい" { add("いい", "adj-ix") }
    }
  }

  // Sentence-final auxiliaries can follow a plain dictionary form or an
  // already inflected predicate. Look up both without treating the remainder
  // as an untyped dictionary hit.
  private mutating func analyzePredicate(_ text: String) {
    analyzeAdvice(text)
    Self.tails.visit(text) { base, _ in
      guard !base.isEmpty else { return }
      let predicate = String(base)
      analyzeAdvice(predicate)
      for (suffix, tag) in Endings.japanese.plainForms where predicate.hasSuffix(suffix) {
        if tag == "v1" && !canEndIchidanStem(predicate.dropLast().last) { continue }
        add(predicate, tag)
      }
      matchEndings(predicate, outer: nil)
    }
  }

  private static let tails: SuffixIndex<Void> = {
    var index = SuffixIndex<Void>()
    for tail in [
      "です", "でしょう", "でしょ", "だろう", "らしい", "そうです", "ようです",
      "ように", "ようだ", "ような", "ようで", "べき", "べきだ", "なら", "よ", "ね", "よね", "んです", "のです", "らしいです",
      "かもしれない", "ですか", "べく", "べきで", "べきです", "よう", "そうだ", "そうだった", "そうでした",
      "じゃないです", "じゃない", "ではない", "っけ", "の", "かな", "んだ", "んだよ", "んだね",
      "みたい", "みたいだ", "みたいです", "みたいな", "らしく", "らしかった", "ようでした",
      "って", "そうで", "そうな", "ならば", "まじき", "ー",
    ] { index.insert(tail, ()) }
    return index
  }()

  // A conditional followed by "good" expresses a suggestion.
  private mutating func analyzeAdvice(_ text: String) {
    guard text.last == "い" else { return }
    for adjective in ["いい", "よい", "良い"] where text.hasSuffix(adjective) {
      let conditional = String(text.dropLast(adjective.count))
      if conditional.hasSuffix("ば") || conditional.hasSuffix("たら") || conditional.hasSuffix("だら") {
        matchEndings(conditional, outer: nil)
      }
    }
  }

  private static let ichidanKana = Set("いきぎしじちぢにひびぴみりえけげせぜてでねへべぺめれ")

  private func canEndIchidanStem(_ last: Character?) -> Bool {
    guard let last else { return false }
    return last.unicodeScalars.first?.properties.isIdeographic == true || ("ァ"..."ヺ").contains(last)
      || Self.ichidanKana.contains(last)
  }
}
