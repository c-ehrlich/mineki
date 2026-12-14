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
    while index < search.results.count && index < 128 {
      search.analyze(search.results[index])
      index += 1
    }
    return search.results
  }
}

private struct Search {
  var results: [Candidate] = []
  var seen: Set<Candidate> = []

  mutating func add(_ lemma: String, _ tag: String?) {
    let candidate = Candidate(lemma: lemma, partOfSpeech: tag)
    if seen.insert(candidate).inserted { results.append(candidate) }
  }

  mutating func analyze(_ candidate: Candidate) {
    let text = candidate.lemma
    if candidate.partOfSpeech == nil {
      if canEndIchidanStem(text.last) { add(text + "る", "v1") }
      // A bare adjective stem has no inflectional cue. Require a written kanji
      // anchor rather than extending arbitrary kana fragments.
      if text.unicodeScalars.contains(where: { $0.properties.isIdeographic }) {
        add(text + "い", "adj-i")
      }
      analyzePredicate(text)
    }
    matchEndings(text, outer: candidate.partOfSpeech)
  }

  private mutating func matchEndings(_ text: String, outer: String?) {
    for ending in Endings.byLast[text.last] ?? [] {
      // Only peel an auxiliary if the outer conjugation agrees with its class.
      guard outer == nil || outer == ending.outerTag,
            text.hasSuffix(ending.surface) else { continue }
      let root = text.dropLast(ending.surface.count)
      guard !root.isEmpty || ending.allowsEmptyRoot else { continue }
      if ending.tag == "v1" && !canEndIchidanStem(root.last) { continue }
      add(root + ending.dictionary, ending.tag)
    }
  }

  // Sentence-final auxiliaries can follow a plain dictionary form or an
  // already inflected predicate. Look up both without treating the remainder
  // as an untyped dictionary hit.
  private mutating func analyzePredicate(_ text: String) {
    for tail in ["です", "でしょう", "でしょ", "だろう", "らしい", "そうです", "ようです",
                 "ように", "ようだ", "ような", "ようで", "べき", "べきだ", "なら", "よ", "ね"]
      where text.hasSuffix(tail) && text.count > tail.count {
      let predicate = String(text.dropLast(tail.count))
      for (suffix, tag) in Self.plainForms where predicate.hasSuffix(suffix) {
        if tag == "v1" && !canEndIchidanStem(predicate.dropLast().last) { continue }
        add(predicate, tag)
      }
      matchEndings(predicate, outer: nil)
    }
  }

  private static let plainForms = [
    ("い", "adj-i"), ("う", "v5u"), ("う", "v5u-s"), ("く", "v5k"), ("く", "v5k-s"),
    ("ぐ", "v5g"), ("す", "v5s"), ("つ", "v5t"), ("ぬ", "v5n"), ("ぶ", "v5b"),
    ("む", "v5m"), ("る", "v5r"), ("る", "v5r-i"), ("る", "v5aru"), ("る", "v1"),
    ("する", "vs-i"), ("する", "vs-s"), ("ずる", "vz"), ("来る", "vk"), ("くる", "vk"),
  ]

  private func canEndIchidanStem(_ last: Character?) -> Bool {
    guard let last else { return false }
    return last.unicodeScalars.first?.properties.isIdeographic == true ||
      ("ァ"..."ヺ").contains(last) || "いきぎしじちぢにひびぴみりえけげせぜてでねへべぺめれ".contains(last)
  }
}
