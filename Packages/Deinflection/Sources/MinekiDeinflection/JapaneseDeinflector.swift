/// Produces hypotheses with JMdict-compatible tags. Filter them using your dictionary.
public struct JapaneseDeinflector: Deinflector {
  public init() {}

  public func candidates(for text: String) -> [Candidate] {
    guard !text.isEmpty else { return [] }
    var search = Search()
    search.add(text, nil)
    search.analyze(text)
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

  mutating func analyze(_ text: String) {
    for ending in Endings.byLast[text.last] ?? [] where text.hasSuffix(ending.surface) {
      let root = text.dropLast(ending.surface.count)
      guard !root.isEmpty || ending.allowsEmptyRoot else { continue }
      add(root + ending.dictionary, ending.tag)
    }
  }
}
