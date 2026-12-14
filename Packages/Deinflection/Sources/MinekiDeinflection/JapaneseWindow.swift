extension JapaneseDeinflector {
  /// Look up the first lexical unit of a short window with a known start.
  /// Prefer the unit over a longer compound or phrase when there is evidence
  /// for an internal boundary. Longer matches remain available.
  public func lookupWindow(
    _ text: String, entry: (String) throws -> JapaneseEntry?
  ) rethrows -> [JapaneseMatch] {
    let matches = try scan(text, includingPrefixes: true, keepRepeatedSpans: true, entry: entry)
    return rankedWindow(matches, in: text)
  }

  /// Promote a single match from a longest-first list of validated prefixes.
  /// Ties keep the original order, including the order within each span.
  public func rankedWindow(_ matches: [JapaneseMatch], in text: String) -> [JapaneseMatch] {
    guard let longest = matches.first else { return [] }
    var best = WindowEvidence.none
    var preferred = longest
    var seen: Set<String> = []
    var result: [JapaneseMatch] = []
    for match in matches {
      let evidence = match.evidence(in: text, longest: longest)
      if evidence.rawValue > best.rawValue {
        best = evidence
        preferred = match
      }
      if seen.insert(match.entry.spelling).inserted { result.append(match) }
    }
    if best != .none {
      result.removeAll { $0.entry.spelling == preferred.entry.spelling }
      result.insert(preferred, at: 0)
    }
    return result
  }
}

private enum WindowEvidence: Int {
  case none, compound, particleOrSuffix, predicate, direct
}

extension JapaneseMatch {
  fileprivate func evidence(in text: String, longest: JapaneseMatch) -> WindowEvidence {
    if span == longest.span {
      return directAuxiliary(over: longest.entry) ? .direct : .none
    }
    let rest = text.dropFirst(span.count)
    guard let next = rest.first else { return .none }
    if span != entry.spelling { return inflectedBoundary(before: rest) }

    let tags = entry.tags
    // A dictionary may index both an independent verbal noun and the
    // entire suru construction. Keep the latter as the next alternative.
    if tags.contains("vs"), longest.entry.spelling == span + "する" { return .direct }

    let followsKanji = next.unicodeScalars.first?.properties.isIdeographic == true
    let predicate = entry.isVerb || tags.contains { $0.hasPrefix("adj-i") }
    // An attributive predicate can lead into a noun, a nominalizer or a
    // particle. Avoid splitting a lexical suru verb into a different verb.
    if predicate, span.count >= 2, entry.common || !tags.contains("n"),
      !longest.entry.tags.contains("vs-i") || tags.contains("vs-i"),
      followsKanji || "とかのにがはをもでんよね".contains(next)
        || ["だけ", "まで", "けれど", "こと", "わけ", "よう"].contains(where: rest.hasPrefix)
    {
      return .predicate
    }

    guard !tags.isDisjoint(with: ["n", "pn", "adj-no", "adj-na"]) else { return .none }
    let kanji = span.unicodeScalars.allSatisfy { $0.properties.isIdeographic }
    let phrase = longest.entry.tags.contains("exp")
    // A case particle can start a longer idiom. Inside listed nouns
    // such as 女の子 the same kana can be part of the headword.
    let internalKana =
      longest.span.count > span.count + 1
      && longest.entry.tags.contains("n") && (!phrase || next == "の" || next == "が")
    let independent =
      longest.entry.spelling == longest.span || next == "を"
      || (phrase && !longest.entry.spelling.hasPrefix(span))
    if independent, !internalKana, kanji || span.count >= 2,
      "をがにでのはもへと".contains(next), entry.common || phrase
    {
      return .particleOrSuffix
    }

    // Favor a substantial noun component. Do not split a continuous
    // katakana word just because its first syllables have an entry.
    if span.count >= 2, ["たち", "達", "さん", "様", "的", "化"].contains(where: rest.hasPrefix) {
      return .particleOrSuffix
    }
    if !longest.entry.tags.isDisjoint(with: ["n", "pn", "adj-na", "adj-no"]) || phrase {
      if kanji && span.count >= 2 && (followsKanji || ("ァ"..."ヶ").contains(next)) {
        return .compound
      }
      if span.count >= 3, followsKanji, entry.common,
        span.unicodeScalars.allSatisfy({ ("ァ"..."ヶ").contains($0) || $0 == "ー" })
      {
        return .compound
      }
    }
    return .none
  }

  // A complete connective or continuative can precede a second verb
  // or a productive suffix even when the compound has its own entry.
  fileprivate func inflectedBoundary(before rest: Substring) -> WindowEvidence {
    if entry.tags.contains("adj-i"), entry.common, span == entry.spelling.dropLast() + "く" {
      return .predicate
    }
    guard entry.common, entry.isVerb, !entry.tags.contains("vk") else { return .none }
    if span.count >= 2, span.hasSuffix("て") || span.hasSuffix("で"),
      ["くる", "きた", "来", "み", "いく", "いる", "いた", "くれ", "しま", "もら", "あげ"]
        .contains(where: rest.hasPrefix)
    {
      return .predicate
    }
    if span.count >= 2 || span.unicodeScalars.first?.properties.isIdeographic == true,
      ["ながら", "方", "始め", "はじめ", "続け", "やす", "にく"].contains(where: rest.hasPrefix)
    {
      return .particleOrSuffix
    }
    return .none
  }

  // Short kana forms are highly ambiguous. Check the actual stem and
  // sound change before preferring a common auxiliary over a homograph.
  fileprivate func directAuxiliary(over lead: JapaneseEntry) -> Bool {
    let word = entry.spelling
    guard word != span, entry.common else { return false }
    let tags = entry.tags
    let stem = word.dropLast()
    if tags.contains("aux-adj"), word.hasSuffix("い"), span == stem + "く" { return true }
    guard tags.contains("aux-v"), lead.tags.isDisjoint(with: ["v5k-s", "vs-i", "vk", "v5r-i"])
    else { return false }
    if tags.contains("v1") && (span == stem + "た" || span == stem + "て") { return true }
    if tags.contains("v5r") && (span == stem + "って" || span == stem + "った") { return true }
    if tags.contains("v5k") && (span == stem + "いて" || span == stem + "いた") { return true }
    return !tags.isDisjoint(with: ["v5r", "v5r-i"]) && span == stem + "り"
  }
}

extension JapaneseEntry {
  fileprivate var isVerb: Bool {
    tags.contains { tag in
      tag.hasPrefix("v1") || tag.hasPrefix("v5") || ["vk", "vs-i", "vs-s", "vz"].contains(tag)
    }
  }
}
