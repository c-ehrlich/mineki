/// Produces hypotheses with JMdict-compatible tags. Filter them using your dictionary.
public struct JapaneseDeinflector: Deinflector {
  public init() {}

  public func candidates(for text: String) -> [Candidate] {
    guard !text.isEmpty else { return [] }
    var search = Search()
    search.add(text, nil)
    // A derived lemma can itself be inflected. Traverse in discovery order so
    // shallow analyses take priority when a long span reaches the work limit.
    var index = 0
    while index < search.results.count && search.results.count < Search.limit {
      search.analyze(search.results[index])
      index += 1
    }
    return search.results
  }
}

private struct Search {
  static let limit = 128
  var results: [Candidate] = []
  var seen: Set<Candidate> = []

  mutating func add(_ lemma: String, _ tag: String?) {
    guard results.count < Self.limit else { return }
    let candidate = Candidate(lemma: lemma, partOfSpeech: tag)
    if seen.insert(candidate).inserted { results.append(candidate) }
  }

  mutating func analyze(_ candidate: Candidate) {
    let text = candidate.lemma
    if candidate.partOfSpeech == nil {
      if canEndIchidanStem(text.last) { add(text + "る", "v1") }
      // Only infer bare adjective stems with kanji. Short kana sequences
      // alone give very little evidence for this analysis.
      if text.unicodeScalars.contains(where: { $0.properties.isIdeographic }) {
        add(text + "い", "adj-i")
      }
      analyzePredicate(text)
    }
    matchEndings(text, outer: candidate.partOfSpeech)
  }

  private mutating func matchEndings(_ text: String, outer: String?) {
    guard let last = text.last, let endings = Endings.japanese.byLast[last] else { return }
    for ending in endings {
      // Only peel an auxiliary if the outer conjugation agrees with its class.
      guard outer == nil || outer == ending.outerTag,
        text.hasSuffix(ending.surface)
      else { continue }
      let root = text.dropLast(ending.surface.count)
      guard !root.isEmpty || ending.allowsEmptyRoot else { continue }
      if ending.tag == "v1" && !canEndIchidanStem(root.last) { continue }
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
    for tail in [
      "です", "でしょう", "でしょ", "だろう", "らしい", "そうです", "ようです",
      "ように", "ようだ", "ような", "ようで", "べき", "べきだ", "なら", "よ", "ね", "よね", "んです", "のです", "らしいです",
      "かもしれない", "べく", "べきで", "べきです", "よう", "そうだ", "そうだった", "そうでした",
      "じゃないです", "じゃない", "ではない",
    ]
    where text.hasSuffix(tail) && text.count > tail.count {
      let predicate = String(text.dropLast(tail.count))
      analyzeAdvice(predicate)
      for (suffix, tag) in Endings.japanese.plainForms where predicate.hasSuffix(suffix) {
        if tag == "v1" && !canEndIchidanStem(predicate.dropLast().last) { continue }
        add(predicate, tag)
      }
      matchEndings(predicate, outer: nil)
    }
  }

  // A conditional followed by "good" expresses a suggestion.
  private mutating func analyzeAdvice(_ text: String) {
    for adjective in ["いい", "よい", "良い"] where text.hasSuffix(adjective) {
      let conditional = String(text.dropLast(adjective.count))
      if conditional.hasSuffix("ば") || conditional.hasSuffix("たら") || conditional.hasSuffix("だら") {
        matchEndings(conditional, outer: nil)
      }
    }
  }

  private func canEndIchidanStem(_ last: Character?) -> Bool {
    guard let last else { return false }
    return last.unicodeScalars.first?.properties.isIdeographic == true || ("ァ"..."ヺ").contains(last)
      || "いきぎしじちぢにひびぴみりえけげせぜてでねへべぺめれ".contains(last)
  }
}
