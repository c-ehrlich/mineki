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

public struct JapaneseMatch: Sendable, Equatable, Codable {
  public let span: String
  public let entry: JapaneseEntry

  public init(span: String, entry: JapaneseEntry) {
    self.span = span
    self.entry = entry
  }
}

extension JapaneseDeinflector {
  /// Additional analyses of unusually short tokenizer fragments. Use these
  /// only if no ordinary candidate for this span passed dictionary filtering.
  public func fragmentCandidates(for span: String) -> [Candidate] {
    let scalars = span.unicodeScalars
    if scalars.last == "ら", scalars.count == 3,
      scalars.allSatisfy({ ("ぁ"..."ゖ").contains($0) })
    {
      // An r-row irrealis before a negative or passive.
      return [Candidate(lemma: span.dropLast() + "る", partOfSpeech: "v5r")]
    }
    if scalars.last == "さ", scalars.count == 2, scalars.first?.properties.isIdeographic == true {
      let word = String(span.dropLast()) + "する"
      return ["vs-i", "vs-s"].map { Candidate(lemma: word, partOfSpeech: $0) }
    }
    return []
  }

  /// Return one match per spelling. A longer matching span always wins.
  public func lookup(
    _ text: String, includingPrefixes: Bool = false,
    entry: (String) throws -> JapaneseEntry?
  ) rethrows -> [JapaneseMatch] {
    try scan(text, includingPrefixes: includingPrefixes, keepRepeatedSpans: false, entry: entry)
  }

  // Window ranking needs to see the same spelling at multiple boundaries
  // before choosing the best span. Dictionary reads are still shared.
  func scan(
    _ text: String, includingPrefixes: Bool, keepRepeatedSpans: Bool,
    entry: (String) throws -> JapaneseEntry?
  ) rethrows -> [JapaneseMatch] {
    var span = text
    // Several conjugations and prefixes can reach the same dictionary key.
    var cache: [String: JapaneseEntry] = [:]
    var misses: Set<String> = []
    var found: Set<String> = []
    var result: [JapaneseMatch] = []
    while !span.isEmpty {
      if keepRepeatedSpans { found.removeAll(keepingCapacity: true) }
      var matches: [JapaneseEntry] = []
      // A matching spelling already emitted by a longer prefix still
      // blocks a speculative reading of this span.
      var hasMatch = false
      func collect(_ candidates: [Candidate]) throws {
        for candidate in candidates {
          let word = candidate.lemma
          guard !misses.contains(word) else { continue }
          if cache[word] == nil {
            guard let item = try entry(word) else {
              misses.insert(word)
              continue
            }
            cache[word] = item
          }
          guard let item = cache[word], item.accepts(candidate) else { continue }
          hasMatch = true
          if found.insert(word).inserted { matches.append(item) }
        }
      }
      try collect(candidates(for: span))
      if !hasMatch { try collect(fragmentCandidates(for: span)) }
      result += ranked(matches, for: span).map { JapaneseMatch(span: span, entry: $0) }
      if !includingPrefixes { break }
      span.removeLast()
    }
    return result
  }

  /// Order already validated dictionary spellings, independently of generator order.
  public func ranked(_ entries: [JapaneseEntry], for span: String) -> [JapaneseEntry] {
    guard entries.count > 1 else { return entries }
    return entries.map { ($0, priority($0, for: span)) }
      .sorted { $0.1 == $1.1 ? $0.0.spelling < $1.0.spelling : $0.1 > $1.1 }
      .map(\.0)
  }

  // Godan voice uses the a-row, whereas a lexical potential typically
  // has an e-row stem. Avoid treating every -reru verb as a passive.
  private func hasVoiceSuffix(_ word: String) -> Bool {
    guard word.hasSuffix("れる") || word.hasSuffix("せる"),
      let previous = word.dropLast(2).last
    else { return false }
    return "わかがさたなばまら".contains(previous)
  }

  private static let compoundEndings = [
    "はじめる", "始める", "続ける", "つづける", "終わる", "おわる", "過ぎる", "すぎる",
  ]
  private static let eRow = "えけげせぜてでねへべぺめれ"

  private static let nominalTags: Set<String> = ["vs", "adj-no", "adj-na"]

  private func nounPriority(_ entry: JapaneseEntry) -> Int {
    let word = entry.spelling
    let scalars = word.unicodeScalars
    // A listed katakana noun is stronger evidence than a projected
    // kana conjugation. The suffix -sa also forms lexical nouns.
    if scalars.allSatisfy({ ("ァ"..."ヶ").contains($0) || $0 == "ー" }) { return 16 }
    if word.hasSuffix("さ") { return 12 }
    if entry.common, word.count == 1, scalars.first?.properties.isIdeographic == true { return 10 }
    // Kana readings of nouns ending in -n or -shi often admit a
    // contracted verb or an unrelated suru continuative.
    if scalars.allSatisfy({ ("ぁ"..."ゖ").contains($0) }),
      word.hasSuffix("ん") || (word.count >= 3 && word.hasSuffix("し"))
    {
      return 15
    }
    let nominal = !entry.tags.isDisjoint(with: Self.nominalTags)
    // An adverb in -tte or -ide may be a complete connective form.
    if !nominal, entry.tags.contains("adv"), word.hasSuffix("って") || word.hasSuffix("いで") {
      return 0
    }
    let kanji = scalars.count(where: { $0.properties.isIdeographic })
    // An internal kana break and an e-row ending suggest a nominalized
    // compound verb, including nouns that can also take suru.
    if kanji >= 2, let last = word.last, Self.eRow.contains(last) {
      if let second = word.dropFirst().first, ("ぁ"..."ゖ").contains(second) { return 16 }
      if !nominal { return entry.common ? 12 : 9 }
    }
    if nominal { return 10 }
    if entry.common && word.hasSuffix("い") { return 8 }
    return kanji == 0 ? 8 : 3
  }

  // Prefer a direct lexical verb over reversing another potential. Passive
  // and causative endings, however, strongly support another derivation.
  private func priority(_ entry: JapaneseEntry, for span: String) -> Int {
    let word = entry.spelling
    let tags = entry.tags
    var score = entry.common ? 4 : 0
    if word == span {
      if tags.contains(where: { $0.hasPrefix("v1") || $0.hasPrefix("v5") || $0.hasPrefix("adj-i") })
        || !tags.isDisjoint(with: ["vk", "vz", "vs-i", "vs-s"])
      {
        let derived = ["ている", "でいる", "すぎる", "たがる", "やすい", "づらい", "たい", "ない"]
        // A common dictionary verb may be lexical even when it looks
        // passive or causative (e.g. 生まれる).
        if hasVoiceSuffix(span) {
          return score + (entry.common || (span.hasSuffix("せる") && !tags.contains("vt")) ? 12 : 3)
        }
        // Independently listed adjectives may look like desiderative
        // or negative verbs. Expressions can also list an entire phrase.
        if tags.contains("adj-i") && !tags.contains("n") {
          if span.hasSuffix("たい") { return score + 12 }
          if span.hasSuffix("やすい") || span.hasSuffix("づらい") { return score + 16 }
          // A stem written with kanji is a stronger cue for a productive
          // negative. Kana alone can be an established adjective.
          if span.hasSuffix("ない"), !tags.contains("exp"),
            span.unicodeScalars.allSatisfy({ ("ぁ"..."ゖ").contains($0) })
          {
            return score + 10
          }
        }
        if span.count >= 3 && derived.contains(where: span.hasSuffix) {
          return score + 3
        }
        return score + 16
      }
      if tags.contains("n") { return score + nounPriority(entry) }
      if !tags.isDisjoint(with: Self.nominalTags) { return score + 10 }
      if !tags.isDisjoint(with: ["n-suf", "n-pref", "pref", "suf", "pn", "ctr"]) {
        return score + 9
      }
      return score + 1
    }

    // The irregular -iku conjugation explains a geminate ending. For
    // other forms require a common headword and avoid boosting a
    // reconstructed potential over a lexical -keru verb.
    let stem = word.dropLast()
    let exceptionalK =
      tags.contains("v5k-s")
      && (span.hasPrefix(stem + "っ")
        || (entry.common && !span.hasPrefix(stem + "け")))
    if exceptionalK || !tags.isDisjoint(with: ["v5r-i", "v5aru", "vs-i", "vs-s", "vz", "vk"]) {
      score += 10
    } else if tags.contains("v1") || tags.contains("v1-s") {
      score += tags.contains("v1-s") ? 10 : 5
      // A directly conjugated ichidan stem needs fewer assumptions than
      // a potential or a second verb attached after the continuative.
      if span.hasPrefix(stem), let last = stem.last,
        Self.eRow.contains(last)
      {
        score += 3
      }
      if hasVoiceSuffix(word) && !entry.common { score -= 6 }
      if span.hasPrefix(stem + "し") { score -= 6 }
    } else {
      score += 3
    }
    if ["た", "だ", "て", "で", "ない", "ます", "ば", "ず", "れる", "せる", "よう"]
      .contains(where: span.hasSuffix)
    {
      score += 3
    }
    // A separately attested compound can be directly conjugated. Keep
    // the auxiliary interpretation too, especially for productive forms
    // where only the shorter verb is found in the dictionary.
    if tags.contains("v1") || tags.contains("v5r"), span.hasPrefix(stem),
      Self.compoundEndings.contains(where: { word.count > $0.count && word.hasSuffix($0) })
    {
      score += 8
    }
    // A broad godan filter can admit a regular -ku verb for a geminate
    // ending. Only the exceptional -iku class takes -tte instead of -ite.
    if tags.contains("v5k"), !tags.contains("v5k-s"), span.hasPrefix(stem + "っ") {
      score -= 6
    }
    // A bare -sure is weak evidence for suru without a following -ba.
    if tags.contains("vs-s"), word.hasSuffix("する"), span == stem + "れ" { score -= 4 }
    // Direct continuative and geminate forms compete with nouns.
    if tags.contains("v5t"), span.hasPrefix(stem + "っ") { score += 2 }
    if tags.contains("v5u"), span == stem + "い" { score += 1 }
    // A direct godan sound change explains the entire span without
    // reading -tte as a quotation or -nda as a sentence ending.
    if span.hasPrefix(stem) {
      let tail = span.dropFirst(stem.count)
      if (tail == "った" || tail == "って") && !tags.isDisjoint(with: ["v5r", "v5u", "v5t", "v5k-s"])
        || (tail == "んだ" || tail == "んで") && !tags.isDisjoint(with: ["v5m", "v5b", "v5n"])
      {
        score += 6
      }
    }
    // A longer -jiru stem can stand on its own alongside the literary
    // -zuru analysis, including before the polite auxiliary.
    if tags.contains("v1"), word.hasSuffix("じる"), stem.count >= 3,
      span == stem || span.hasPrefix(stem + "て") || span.hasPrefix(stem + "た")
        || span.hasPrefix(stem + "ま")
    {
      score += 6
    }
    if tags.contains("v5s") {
      // Direct continuative or passive, also possible with a suru compound.
      if span.hasPrefix(stem + "し") {
        if span == stem + "し" {
          // A single kanji plus -shi can be a direct godan stem.
          score +=
            stem.count == 1 && stem.unicodeScalars.first?.properties.isIdeographic == true ? 8 : 3
        } else {
          score += 6
        }
      }
      if span.hasPrefix(stem + "され") { score += 5 }
    }
    if tags.contains("adj-i") {
      // A clipped common adjective can coincide with a rare single kanji noun.
      if span.count == 1, stem == span, entry.common,
        span.unicodeScalars.first?.properties.isIdeographic == true
      {
        score += 4
      }
      if span.hasSuffix("く") { score += 5 }
      if span.hasPrefix(stem + "けれ") { score += 6 }
      // Deriving -garu from an adjective is weaker than a lexical verb.
      if span.hasPrefix(stem + "が") { score -= 3 }
      if stem == span && (span.hasSuffix("し") || span.hasSuffix("か")) { score += 6 }
    }
    let clippedVerb = word == span + "る"
    if clippedVerb {
      score -= 2
      // A longer e-row stem is stronger evidence, except where it
      // coincides with the connective -te/-de.
      if span.count >= 2, let last = span.last, Self.eRow.contains(last),
        span.count >= 3 || span.unicodeScalars.first?.properties.isIdeographic == true,
        !["いて", "って", "して", "いで", "んで"].contains(where: span.hasSuffix)
      {
        score += 5
      }
    }
    if word == span + "い" || clippedVerb {
      // Avoid inventing a clipped adjective or contracted progressive from
      // a complete past or connective form.
      if ["た", "だ", "て", "で"].contains(where: span.hasSuffix) {
        // After kanji, -te can also be the stem of an -teru verb.
        let teStem =
          clippedVerb && span.last == "て"
          && span.dropLast().unicodeScalars.last?.properties.isIdeographic == true
        score -= teStem ? 3 : 6
      }
    }
    return score
  }
}
