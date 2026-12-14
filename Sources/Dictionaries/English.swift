import Foundation

#if canImport(NaturalLanguage)
  import NaturalLanguage
#endif

struct Analysis {
  var lemma: String?
  var pos: String?
  var following: String?
  var preceding: String?
}

/// Apple supplies evidence when available. No asset request is made during lookup.
final class EnglishTagger {
  #if canImport(NaturalLanguage)
    private let tagger = NLTagger(tagSchemes: [.lemma, .lexicalClass])
    private let schemes = NLTagger.availableTagSchemes(for: .word, language: .english)
  #endif

  func analyze(_ text: String, at range: NSRange) -> Analysis {
    #if canImport(NaturalLanguage)
      if tagger.string?.utf8.elementsEqual(text.utf8) != true {
        tagger.string = text
        tagger.setLanguage(.english, range: text.startIndex..<text.endIndex)
      }
      guard let start = Range(range, in: text)?.lowerBound else { return Analysis() }
      func tag(_ scheme: NLTagScheme) -> NLTag? {
        guard schemes.contains(scheme) else { return nil }
        let (value, span) = tagger.tag(at: start, unit: .word, scheme: scheme)
        return NSRange(span, in: text) == range ? value : nil
      }
      let pos: String? =
        switch tag(.lexicalClass) {
        case .verb: "v"
        case .adjective: "adj"
        case .adverb: "adv"
        case .noun: "n"
        case .pronoun: "pron"
        case .particle: "particle"
        case .preposition: "prep"
        case .determiner: "det"
        case .conjunction: "conj"
        case .number: "num"
        default: nil
        }
      return Analysis(lemma: tag(.lemma)?.rawValue, pos: pos)
    #else
      return Analysis()
    #endif
  }
}

struct Probe {
  var key: String
  let ranges: [NSRange]
  var analysis = Analysis()
  var priority = 0
  var steps: [String] = []
  var forms = true
  var particle: String?
}

struct English {
  // Apostrophes stay inside a token. Hyphens also allow component lookups.
  private static let pattern = try! NSRegularExpression(
    pattern: #"[\p{L}\p{M}\p{N}]+(?:['’‘][\p{L}\p{M}\p{N}]+)*(?:(?<=[sS])['’])?"#)
  // Modal auxiliaries are independent headwords even when an analyzer relates
  // their past forms to another modal. Keep the relation as an alternative.
  static let modals: Set<String> = [
    "can", "could", "may", "might", "must", "shall", "should", "will", "would",
  ]

  private static let objectPronouns: Set<String> = [
    "me", "you", "him", "her", "it", "us", "them", "myself", "yourself", "himself", "herself",
    "itself", "ourselves", "yourselves", "themselves",
  ]
  private static let determiners: Set<String> = [
    "a", "an", "the", "my", "your", "his", "her", "its", "our", "their", "this", "these", "that",
    "those",
  ]

  private static let particles: Set<String> = [
    "about", "across", "after", "along", "apart", "around", "aside", "away", "back",
    "by", "down", "forth", "in", "off", "on", "out", "over", "through", "together", "up",
  ]

  let text: String
  let tagger: EnglishTagger?
  let words: [NSRange]

  init(_ text: String, tagger: EnglishTagger?) {
    self.text = text
    self.tagger = tagger
    words = Self.pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(
      \.range)
  }

  private func string(_ range: NSRange) -> String {
    guard let span = Range(range, in: text) else { return "" }
    return Term.key(String(text[span]))
  }

  func probes(_ target: LookupTarget) -> [Probe] {
    var probes = [Probe]()
    let focus: Int
    let selected: NSRange?
    switch target {
    case .tap(let offset):
      guard offset >= 0, offset < text.utf16.count else { return [] }
      focus = offset
      selected = nil
    case .selection(let range):
      guard range.location >= 0, range.location <= text.utf16.count, range.length > 0,
        range.length <= text.utf16.count - range.location, Range(range, in: text) != nil
      else { return [] }
      selected = range
      focus = range.location
      probes.append(Probe(key: string(range), ranges: [range], priority: 100, forms: false))
    }
    let ns = text as NSString
    guard
      let anchor = words.firstIndex(where: { word in
        if let selected { return NSIntersectionRange(word, selected).length > 0 }
        return NSLocationInRange(focus, word)
          || (word.location == focus + 1 && "-‑‐ ".utf16.contains(ns.character(at: focus)))
      })
    else { return probes }

    let token = words[anchor]
    var context = [Int: Analysis]()
    func analyze(_ i: Int) -> Analysis {
      guard words.indices.contains(i) else { return Analysis() }
      if let cached = context[i] { return cached }
      let result = tagger?.analyze(text, at: words[i]) ?? Analysis()
      context[i] = result
      return result
    }
    func separatedBySpace(_ i: Int) -> Bool {
      guard i >= 0, i + 1 < words.count else { return false }
      let start = NSMaxRange(words[i])
      let gap = NSRange(location: start, length: words[i + 1].location - start)
      return gap.length > 0
        && ns.substring(with: gap).allSatisfy { $0.isWhitespace && !$0.isNewline }
    }
    var analysis = analyze(anchor)
    analysis.preceding = separatedBySpace(anchor - 1) ? analyze(anchor - 1).pos : nil
    analysis.following = separatedBySpace(anchor) ? analyze(anchor + 1).pos : nil
    let key = string(token)
    let bonus = selected == token ? 100 : 0
    if selected == token { probes.removeAll() }
    let separator = selected == nil && !NSLocationInRange(focus, token)
    if !separator {
      probes.append(Probe(key: key, ranges: [token], analysis: analysis, priority: bonus))
      probes += contractions(key, token: token, bonus: bonus, next: analysis.following)
    }
    let lower = max(0, anchor - 5)
    let upper = min(words.count - 1, anchor + 5)
    for i in lower...anchor {
      for j in anchor...upper where i < j && j - i <= 5 {
        let range = NSUnionRange(words[i], words[j])
        if separator && !NSLocationInRange(focus, range) { continue }
        let surface = string(range)
        guard surface.allSatisfy({ $0.isLetter || $0.isNumber || " -'".contains($0) }),
          !ns.substring(with: range).contains("\n")
        else { continue }
        let bound = range == selected
        let compound = surface.contains("-")
        let title = surface.split(separator: " ").allSatisfy { $0.first?.isUppercase == true }
        let score = bound ? 100 : (compound || title ? 50 + 12 * (j - i) : -16 + j - i)
        probes.append(Probe(key: surface, ranges: [range], priority: score, forms: false))

        let particle = string(words[j]).lowercased()
        guard anchor == i || anchor == j, Self.particles.contains(particle),
          !compound
        else { continue }
        let verb = i == anchor ? analysis : analyze(i)
        let first = string(words[i])
        let ranges = j == i + 1 ? [range] : [words[i], words[j]]
        // Favor a local verb + particle. An intervening clause or preposition is
        // unlikely to be a direct object. Keep uncertain senses below the token.
        let adjacent = j == i + 1
        let gap = (i + 1..<j).compactMap { analyze($0).pos }
        let gapStart = string(words[i + 1]).lowercased()
        let object =
          gap.contains { ["pron", "n", "det"].contains($0) }
          || (gap.isEmpty && !adjacent
            && (j == i + 2
              ? Self.objectPronouns.contains(gapStart) : Self.determiners.contains(gapStart)))
        let clause = gap.contains { ["v", "prep", "conj"].contains($0) }
        let part = analyze(j).pos
        let directional = ["up", "off", "out", "away", "back", "down"].contains(particle)
        let continues = separatedBySpace(j)
        let next = continues ? analyze(j + 1).pos : nil
        let hasComplement =
          ["det", "pron", "n", "v", "num"].contains(next)
          || (next == "adj" && separatedBySpace(j + 1) && analyze(j + 2).pos == "n")
        let article =
          next == nil && continues && Self.determiners.contains(string(words[j + 1]).lowercased())
        let prepositional =
          (!directional && ((part == "prep" && hasComplement) || article))
          || (next == "num" && part == "adv")
        let possibleVerb =
          verb.pos == "v" || verb.pos == nil
          || (separatedBySpace(i - 1) && analyze(i - 1).pos == "conj")
        let likely =
          adjacent
          ? (possibleVerb && !prepositional)
          : (!clause && !prepositional && object
            && (possibleVerb || i == 0 || gap.contains("pron")))
        let value = bound ? 100 : (likely ? (adjacent ? 42 : 36) : -12)
        var forms = [first]
        if let lemma = verb.lemma, lemma != first { forms.append(lemma) }
        if verb.lemma == nil { forms += Self.roots(first).sorted() }
        for form in forms {
          probes.append(
            Probe(
              key: form + " " + particle, ranges: ranges,
              analysis: Analysis(pos: "v"), priority: value,
              steps: ["phrasal verb"], forms: false,
              particle: form == first && verb.lemma == nil ? particle : nil))
        }
      }
    }
    return probes
  }

  private func contractions(_ key: String, token: NSRange, bonus: Int, next: String?) -> [Probe] {
    let lower = key.lowercased()
    guard let apostrophe = lower.lastIndex(of: "'") else { return [] }
    let suffix = String(lower[apostrophe...])
    var base = String(key.prefix(key.count - suffix.count))
    var expansions: [String]
    switch suffix {
    case "'t" where base.lowercased().hasSuffix("n"):
      base.removeLast()
      base = ["ca": "can", "wo": "will", "sha": "shall"][base.lowercased()] ?? base
      expansions = ["not"]
    case "'s": expansions = ["be", "have"]
    case "'": expansions = []
    case "'d": expansions = ["would", "have"]
    case "'ll": expansions = ["will"]
    case "'ve": expansions = ["have"]
    case "'m", "'re": expansions = ["be"]
    default: return []
    }
    let possessive = suffix == "'" || (suffix == "'s" && next == "n")
    return ([base] + expansions).map {
      Probe(
        key: $0, ranges: [token], analysis: Analysis(pos: possessive ? "n" : nil),
        priority: bonus + ($0 == base ? (possessive ? 16 : -18) : -40),
        steps: [suffix], forms: $0 == base)
    }
  }

  /// A possible plural or third-person singular. The caller must verify the
  /// reverse link, so irregular forms and spelling exceptions remain optional.
  static func sForm(_ word: String) -> String {
    if word.hasSuffix("y"), let before = word.dropLast().last, !"aeiou".contains(before) {
      return String(word.dropLast()) + "ies"
    }
    return word + (["s", "x", "z", "ch", "sh"].contains(where: word.hasSuffix) ? "es" : "s")
  }

  /// Without lexical analysis, prefer specific grammatical evidence to
  /// counting rows. Dictionaries may repeat a link with unrelated labels.
  static func inflectionBonus(_ link: Term, for surface: String, among rows: [Term]) -> Int {
    if link.body.contains("indicative") || link.body.contains("simple") {
      let person = rows.contains { $0.target == link.target && $0.body.contains("person") }
      return person ? 20 : 18
    }
    if link.body.contains("past") { return 12 }
    if link.body == "plural" && link.tags.hasPrefix("n ") { return 11 }
    if link.body.contains("participle") && surface.hasSuffix("ing") { return 10 }
    return 0
  }

  /// Low-priority one-step guesses for dictionaries without form records.
  static func roots(_ key: String) -> Set<String> {
    let word = key.lowercased()
    guard word.allSatisfy(\.isLetter) else { return [] }
    var results = Set<String>()
    for ending in ["s", "es", "ed", "ing", "er", "est"] where word.hasSuffix(ending) {
      let stem = String(word.dropLast(ending.count))
      guard stem.count >= 2 else { continue }
      results.insert(stem)
      if ending != "s" && ending != "es" {
        results.insert(stem + "e")
        if let last = stem.last, last == stem.dropLast().last, !"aeiou".contains(last) {
          results.insert(String(stem.dropLast()))
        }
      }
      if ending != "s" && ending != "ing" && stem.hasSuffix("i") {
        results.insert(String(stem.dropLast()) + "y")
      }
    }
    return results
  }
}
