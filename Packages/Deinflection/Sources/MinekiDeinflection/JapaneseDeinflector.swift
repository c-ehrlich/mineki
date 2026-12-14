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
      add(text + "い", "adj-i")
    }
    for ending in Endings.byLast[text.last] ?? [] {
      // Only peel an auxiliary if the outer conjugation agrees with its class.
      guard candidate.partOfSpeech == nil || candidate.partOfSpeech == ending.outerTag,
            text.hasSuffix(ending.surface) else { continue }
      let root = text.dropLast(ending.surface.count)
      guard !root.isEmpty || ending.allowsEmptyRoot else { continue }
      if ending.tag == "v1" && !canEndIchidanStem(root.last) { continue }
      add(root + ending.dictionary, ending.tag)
    }
  }

  private func canEndIchidanStem(_ last: Character?) -> Bool {
    guard let last else { return false }
    return !("ぁ"..."ゖ").contains(last) || "いきぎしじちぢにひびぴみりえけげせぜてでねへべぺめれ".contains(last)
  }
}
