import Foundation

/// Produces hypotheses with JMdict-compatible tags. Filter them using your dictionary.
public struct JapaneseDeinflector: Deinflector {
  private let cache: CandidateCache?

  public init() { cache = nil }

  /// Enable bounded reuse of candidate lists across calls. Zero disables caching.
  public init(cacheCapacity: Int) {
    precondition(cacheCapacity >= 0)
    cache = cacheCapacity == 0 ? nil : CandidateCache(capacity: cacheCapacity)
  }

  public func candidates(for text: String) -> [Candidate] {
    guard !text.isEmpty else { return [] }
    guard let cache else { return generate(text) }
    return cache.candidates(for: text) { generate(text) }
  }

  private func generate(_ text: String) -> [Candidate] {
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
    results.reserveCapacity(6)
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
    // Most inputs produce only a few forms. Defer hashing until a scan
    // would become more expensive than building the set.
    if results.count < 12 {
      if !results.contains(candidate) { results.append(candidate) }
    } else {
      if seen.isEmpty { seen = Set(results) }
      if seen.insert(candidate).inserted { results.append(candidate) }
    }
  }

  mutating func analyze(_ candidate: Candidate) {
    guard candidate.partOfSpeech == nil else {
      matchEndings(candidate.lemma, outer: candidate.partOfSpeech)
      return
    }
    // The scalar trie stores composed kana. Normalize only the working
    // copy, keeping the supplied spelling available as the identity.
    let original = candidate.lemma
    let hasVoicingMarks = original.unicodeScalars.contains { $0 == "\u{3099}" || $0 == "\u{309A}" }
    let text = hasVoicingMarks ? original.precomposedStringWithCanonicalMapping : original
    let scalars = text.unicodeScalars
    if canEndIchidanStem(scalars.last) { add(text + "る", "v1") }
    let hasKanji = scalars.contains { $0.properties.isIdeographic }
    let kanaStem =
      !hasKanji && scalars.count >= 2
      && scalars.allSatisfy {
        ("ぁ"..."ゖ").contains($0) || ("ァ"..."ヶ").contains($0) || $0 == "ー"
      }
    if hasKanji || kanaStem {
      add(text + "い", "adj-i")
    }
    // Short -ra spans are particularly ambiguous with complete nouns.
    if let last = scalars.last, let endings = Endings.japanese.irrealis[last],
      hasKanji || (kanaStem && permitsKanaStem(scalars, last: last))
    {
      // A tokenizer can split at the a-row stem before a negative or passive.
      let stem = String(text.dropLast())
      for (suffix, tag) in endings { add(stem + suffix, tag) }
    }
    // Sino-Japanese compounds can break at the start of passive -sareru.
    if hasKanji, scalars.last == "さ", scalars.count >= 3 {
      let word = String(text.dropLast()) + "する"
      add(word, "vs-i")
      add(word, "vs-s")
    }
    // A span can also break after the sound change in -ite or -ide.
    if hasKanji && scalars.last == "い" {
      let stem = String(text.dropLast())
      add(stem + "く", "v5k")
      add(stem + "ぐ", "v5g")
    }
    // Expressive spelling can lengthen the final vowel or shrink the
    // adjective ending. Normalize only that ending and keep its POS check.
    if scalars.last == "ぃ", scalars.count > 1 {
      add(String(text.dropLast()) + "い", "adj-i")
    } else if scalars.last == "い", scalars.dropLast().last == "ー", scalars.count > 2 {
      add(String(text.dropLast(2)) + "い", "adj-i")
    } else if scalars.last == "う", scalars.dropLast().last?.properties.isIdeographic == true {
      // Polite u-onbin when the stem-final vowel is inside the kanji.
      add(String(text.dropLast()) + "い", "adj-i")
    }
    analyzePredicate(text)
    matchEndings(text, outer: nil)
  }

  private func permitsKanaStem(_ scalars: String.UnicodeScalarView, last: Unicode.Scalar) -> Bool {
    guard scalars.count >= 3 else { return false }
    return last != "ら" || scalars.count >= 4 || scalars.contains { ("ァ"..."ヶ").contains($0) }
  }

  private mutating func matchEndings(_ text: String, outer: String?) {
    let index = outer == nil ? Endings.japanese.suffixes : Endings.japanese.auxiliaries
    index.visit(text) { root, ending in
      // Only peel an auxiliary if the outer conjugation agrees with its class.
      guard outer == nil || outer == ending.outerTag else { return }
      guard !root.isEmpty || ending.allowsEmptyRoot else { return }
      if ending.tag == "v1" && !canEndIchidanStem(root.unicodeScalars.last) { return }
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
    Self.tails.visit(text) { base, tail in
      guard !base.isEmpty else { return }
      // Keep the voiced -nde connective intact. Longer tails such as
      // -sō de can still attach to a predicate ending in ん.
      if tail == "で", base.last == "ん" { return }
      let predicate = String(base)
      analyzeAdvice(predicate)
      for (suffix, tag) in Endings.japanese.plainForms where predicate.hasSuffix(suffix) {
        if tag == "v1" && !canEndIchidanStem(predicate.dropLast().unicodeScalars.last) { continue }
        add(predicate, tag)
      }
      matchEndings(predicate, outer: nil)
    }
  }

  private static let tails: SuffixIndex<String> = {
    var index = SuffixIndex<String>()
    for tail in [
      "です", "でしょう", "でしょ", "だろう", "らしい", "そうです", "ようです",
      "ように", "ようだ", "ような", "ようで", "べき", "べきだ", "なら", "よ", "ね", "よね", "んです", "のです", "らしいです",
      "かもしれない", "ですか", "べく", "べきで", "べきです", "よう", "そうだ", "そうだった", "そうでした",
      "じゃないです", "じゃない", "ではない", "っけ", "の", "かな", "んだ", "んだよ", "んだね",
      "みたい", "みたいだ", "みたいです", "みたいな", "らしく", "らしかった", "ようでした",
      "って", "で", "そうで", "そうな", "ならば", "まじき", "ー",
    ] { index.insert(tail, tail) }
    return index
  }()

  // A conditional followed by "good" expresses a suggestion.
  private mutating func analyzeAdvice(_ text: String) {
    guard text.unicodeScalars.last == "い" else { return }
    for adjective in ["いい", "よい", "良い"] where text.hasSuffix(adjective) {
      let conditional = String(text.dropLast(adjective.count))
      if conditional.hasSuffix("ば") || conditional.hasSuffix("たら") || conditional.hasSuffix("だら") {
        matchEndings(conditional, outer: nil)
      }
    }
  }

  private static let ichidanKana = Set("いきぎしじちぢにひびぴみりえけげせぜてでねへべぺめれ".unicodeScalars)

  private func canEndIchidanStem(_ last: Unicode.Scalar?) -> Bool {
    guard let last else { return false }
    return last.properties.isIdeographic || ("ァ"..."ヺ").contains(last)
      || Self.ichidanKana.contains(last)
  }
}
