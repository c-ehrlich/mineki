/// A dictionary's metadata for a spelling or reading, across matching senses.
public struct JapaneseEntry: Hashable, Sendable, Codable {
  public let spelling: String
  public let tags: Set<String>
  public let common: Bool

  public init(spelling: String, tags: Set<String>, common: Bool = false) {
    self.spelling = spelling
    self.tags = tags
    self.common = common
  }

  public func accepts(_ candidate: Candidate) -> Bool {
    guard candidate.lemma == spelling else { return false }
    guard let tag = candidate.partOfSpeech else { return true }
    return tags.contains(tag) || (tag == "adj-i" && tags.contains("adj-ix"))
  }
}

public struct JapaneseMatch: Sendable, Equatable {
  public let span: String
  public let entry: JapaneseEntry
}

extension JapaneseDeinflector {
  /// Return one match per spelling. A longer matching span always wins.
  public func lookup(
    _ text: String, includingPrefixes: Bool = false,
    entry: (String) throws -> JapaneseEntry?
  ) rethrows -> [JapaneseMatch] {
    var span = text
    var found: Set<String> = []
    var result: [JapaneseMatch] = []
    while !span.isEmpty {
      var matches: [JapaneseEntry] = []
      for (word, forms) in Dictionary(grouping: candidates(for: span), by: \.lemma) {
        guard !found.contains(word), let item = try entry(word),
          forms.contains(where: item.accepts)
        else { continue }
        matches.append(item)
        found.insert(word)
      }
      result += ranked(matches, for: span).map { JapaneseMatch(span: span, entry: $0) }
      if !includingPrefixes { break }
      span.removeLast()
    }
    return result
  }

  /// Order already validated dictionary spellings, independently of generator order.
  public func ranked(_ entries: [JapaneseEntry], for span: String) -> [JapaneseEntry] {
    entries.map { ($0, priority($0, for: span)) }
      .sorted { $0.1 == $1.1 ? $0.0.spelling < $1.0.spelling : $0.1 > $1.1 }
      .map(\.0)
  }

  // Prefer a direct lexical verb over reversing another potential. Passive
  // and causative endings, however, strongly support another derivation.
  private func priority(_ entry: JapaneseEntry, for span: String) -> Int {
    let word = entry.spelling
    let tags = entry.tags
    var score = entry.common ? 4 : 0
    if word == span {
      if tags.contains(where: { $0.hasPrefix("v") || $0.hasPrefix("adj-i") }) {
        let derived = ["される", "られる", "せる", "ている", "でいる", "すぎる", "たがる"]
        return score + (derived.contains(where: span.hasSuffix) ? 4 : 14)
      }
      // A noun that also takes suru, or modifies another noun, is stronger
      // evidence than an isolated nominalization of a verb stem.
      if !tags.isDisjoint(with: ["vs", "adj-no", "adj-na"]) { return score + 10 }
      return score + (tags.contains("n") ? 4 : 1)
    }

    if !tags.isDisjoint(with: ["v5k-s", "v5r-i", "v5aru", "vs-i", "vs-s", "vz", "vk"]) {
      score += 7
    } else if tags.contains("v1") || tags.contains("v1-s") {
      score += 5
    } else {
      score += 3
    }
    if ["た", "だ", "て", "で", "ない", "ます", "ば", "ず", "れる", "せる", "よう"]
      .contains(where: span.hasSuffix) { score += 3 }
    if word == span + "い" || word == span + "る" {
      // Avoid inventing a clipped adjective or contracted progressive from
      // a complete past or connective form.
      if ["た", "だ", "て", "で"].contains(where: span.hasSuffix) { score -= 6 }
    }
    return score
  }
}
