import Foundation
import MinekiCore

extension LocalDictionary: DictionaryLookup, TextLookup {
  public func lookup(_ text: String, in profile: LanguageProfile) throws -> [LookupEntry] {
    let whole = NSRange(text.startIndex..., in: text)
    return try lookup(text, target: .selection(whole), in: profile)
      .filter { $0.ranges == [whole] }.map(\.entry)
  }

  public func lookup(_ text: String, target: LookupTarget, in profile: LanguageProfile) throws
    -> [LookupMatch]
  {
    let installed = try Set(dictionaryIDs(for: profile.language))
    var remaining = installed
    let enabled = profile.dictionaryIDs.filter { remaining.remove($0) != nil }
    guard !enabled.isEmpty else { return [] }
    let probes: [Probe]
    if profile.language.primary == "en" {
      probes = English(text, tagger: tagger).probes(target)
    } else if case .selection(let range) = target,
      range.location >= 0, range.location <= text.utf16.count, range.length > 0,
      range.length <= text.utf16.count - range.location, let selection = Range(range, in: text)
    {
      probes = [Probe(key: Term.key(String(text[selection])), ranges: [range], forms: false)]
    } else {
      return []
    }

    var results = [Ranked]()
    for (index, id) in enabled.enumerated() {
      try Task.checkCancellation()
      let search = Search()
      for probe in probes where !probe.key.isEmpty {
        try search.lookup(probe) { try terms($0, in: id) }
      }
      results += search.matches(profile: profile, id: id, index: index)
    }
    return results.sorted { left, right in
      if case .selection(let range) = target {
        let exact = left.match.ranges == [range]
        if exact != (right.match.ranges == [range]) { return exact }
      }
      return Ranked.ordered(left, right)
    }.map(\.match)
  }
}

private struct Ranked {
  let match: LookupMatch
  let score: Int
  let dictionaryIndex: Int
  let order: Int

  static func ordered(_ a: Self, _ b: Self) -> Bool {
    if a.score != b.score { return a.score > b.score }
    if a.dictionaryIndex != b.dictionaryIndex { return a.dictionaryIndex < b.dictionaryIndex }
    return a.order < b.order
  }
}

/// Per request and dictionary. Reuse rows across overlapping phrases and form paths.
private final class Search {
  private struct Key: Hashable {
    let ranges: [NSRange]
    let word: String
    let reading: String
  }
  private struct Hit {
    var score: Int
    var steps: [String]
    let order: Int
    var senses: [String: Int]
    var sequence: [String]

    mutating func add(_ body: String, score value: Int, steps path: [String]) {
      if value > score {
        score = value
        steps = path
      }
      if senses[body] == nil { sequence.append(body) }
      senses[body] = max(value, senses[body] ?? Int.min)
    }
  }
  private var hits = [Key: Hit]()
  private var cache = [String: [Term]]()

  func lookup(_ probe: Probe, fetch: (String) throws -> [Term]) throws {
    func rows(_ key: String) throws -> [Term] {
      let folded = key.lowercased()
      if let saved = cache[folded] { return saved }
      guard cache.count < 128 else { return [] }
      let found = try fetch(folded)
      cache[folded] = found
      return found
    }

    let direct = try rows(probe.key)
    // Without system assets an irregular verb can still be resolved through
    // the imported form index before looking up a separated expression.
    if let particle = probe.particle {
      let first = String(probe.key.dropLast(particle.count + 1))
      var seen = Set<String>()
      for link in try rows(first) where !link.target.isEmpty && !link.body.contains("alt") {
        guard
          link.tags.hasPrefix("v ") || link.body.contains("past")
            || link.body.contains("participle")
        else { continue }
        if seen.insert(link.target).inserted {
          var phrase = probe
          phrase.particle = nil
          phrase.key = link.target + " " + particle
          phrase.steps.insert(link.body, at: 0)
          try lookup(phrase, fetch: fetch)
        }
      }
    }
    let acronym = probe.key.count > 1 && probe.key.allSatisfy(\.isUppercase)
    let lemma = probe.analysis.lemma.flatMap {
      acronym || $0.lowercased() == probe.key.lowercased() ? nil : $0
    }
    let pos = probe.analysis.pos
    let lower = probe.key.lowercased()
    // An apparent inflection may itself be a productive headword. Look for
    // an inflected form pointing back to this exact noun or verb.
    var independentNoun = false
    var independentVerb = false
    if probe.forms {
      // Preserve agreement between a regular plural link and the system lemma.
      if pos != "v" && direct.contains(where: { !$0.target.isEmpty && $0.body == "plural" })
        && lemma.map(English.sForm) != lower
        && direct.contains(where: { $0.target.isEmpty && $0.tags.hasPrefix("n ") })
      {
        independentNoun = try rows(English.sForm(lower)).contains {
          $0.target == lower && $0.body == "plural"
        }
      }
      if pos == nil && direct.contains(where: { !$0.target.isEmpty && $0.body.contains("past") })
        && direct.contains(where: { $0.target.isEmpty && $0.tags.hasPrefix("v ") })
      {
        independentVerb = try rows(English.sForm(lower)).contains {
          $0.target == lower && $0.body.contains("third-person")
        }
      }
    }
    let modal = (pos == "v" || pos == nil) && English.modals.contains(lower)
    let attributive =
      probe.analysis.following == "n" && pos == "adv"
      && direct.contains { $0.body == "comparative" || $0.body == "superlative" }
    let preferred = attributive ? "adj" : pos
    // Keep the score of the best path to each sense. Independent evidence from
    // the local form index and the system lemma outweighs either source alone.
    func record(_ term: Term, key: String, score: Int, steps: [String], formPOS: Substring? = nil) {
      let tags = term.tags.split(separator: " ")
      var value = score + probe.priority
      // A noun-only phrase cannot justify treating a gap as a verb object.
      if !probe.forms && pos == "v" && !tags.contains("v")
        && tags.contains(where: { ["n", "adj", "adv", "name", "prep"].contains($0) })
      {
        value -= 48
      }
      if let preferred, tags.contains(Substring(preferred)) { value += 6 }
      if let formPOS, tags.contains(formPOS) { value += 2 }
      if steps.isEmpty && term.spelling == key && key.first?.isUppercase == true
        && tags.contains("name") && probe.analysis.following == "v"
      {
        value += 10
      }
      if tags.contains("inf") || tags.contains("dialect") { value -= 3 }
      if steps.isEmpty && acronym && term.spelling == probe.key { value += 25 }
      if steps.isEmpty && probe.forms {
        if (tags.contains("n") && independentNoun)
          || (modal && tags.contains("v") && term.spelling == probe.key)
        {
          value += 36
        } else if independentVerb && tags.contains("v") {
          value += 6
        } else if pos != nil && (tags.contains("pl-only") || (tags.contains("aux") && pos == "v")) {
          value += 28
        }
      }
      if tags.contains(where: { $0 == "obs" || $0 == "rare" || $0 == "arch" }) {
        value -= 10
      }
      if Term.key(term.spelling) != key {
        value -= term.spelling == key.lowercased() ? 3 : 45
      }
      let id = Key(ranges: probe.ranges, word: term.spelling, reading: term.reading)
      let order = hits.count
      let empty = Hit(score: value, steps: steps, order: order, senses: [:], sequence: [])
      hits[id, default: empty].add(term.body, score: value, steps: steps)
    }

    for term in direct where term.target.isEmpty {
      record(term, key: probe.key, score: 50, steps: probe.steps)
    }
    if let lemma {
      let variant = direct.contains { $0.target == lemma && $0.body.contains("alt") }
      for term in try rows(lemma) where term.target.isEmpty {
        record(term, key: lemma, score: variant ? 32 : 64, steps: probe.steps + ["lemma"])
      }
    }

    // Follow one more link only if the first spelling lacks definitions.
    var visited: Set<String> = [probe.key]
    var resolved = false
    var remainingLinks = 128
    func follow(_ link: Term, depth: Int, steps: [String]) throws {
      let key = Term.key(link.target)
      guard remainingLinks > 0, !visited.contains(key), depth <= 2 else { return }
      remainingLinks -= 1
      visited.insert(key)
      defer { visited.remove(key) }
      let targets = try rows(key).filter { Term.key($0.spelling) == key }
      let definitions = targets.filter { $0.target.isEmpty }
      let path = steps + [link.body.isEmpty ? "form" : link.body]
      if definitions.isEmpty {
        for next in targets { try follow(next, depth: depth + 1, steps: path) }
      }
      var value = key == lemma ? 74 : 40
      if lemma == nil
        && (link.body.contains("past") || link.body.contains("plural")
          || link.body.contains("participle") || link.body.contains("singular"))
      {
        if depth == 1 && pos == nil && probe.forms && !acronym {
          value += English.inflectionBonus(link, for: lower, among: direct)
        }
        if pos == "n" && link.body == "plural" && !steps.isEmpty { value += 8 }
        if pos == "v" && link.tags.hasPrefix("v ") && lower.hasSuffix("ed") { value += 12 }
      }
      if let pos, link.tags.split(separator: " ").contains(Substring(pos)) { value += 5 }
      let degree = link.body.contains("comparative") || link.body.contains("superlative")
      if degree && pos == nil && probe.forms && link.tags.hasPrefix("adj ")
        && (lower.hasSuffix("er") || lower.hasSuffix("est"))
        && direct.contains(where: {
          $0.target.isEmpty && ($0.tags.hasPrefix("adj ") || $0.tags.hasPrefix("adv "))
        })
      {
        value = max(value, 52)
      }
      if degree, let pos, pos == "adj" || pos == "adv", probe.analysis.preceding != "particle",
        probe.key.hasSuffix("er") || probe.key.hasSuffix("est")
      {
        let expected = probe.analysis.following == "n" ? "adj" : pos
        if link.tags.hasPrefix(expected + " ") { value = max(value, 67) }
      }
      if pos == "v" && link.body.contains("past") && probe.analysis.preceding == "pron"
        && (probe.analysis.following == "pron" || probe.analysis.following == "det")
      {
        value = max(value, 61)
      }
      if link.body.contains("alt") { value = min(value, 24) }
      if key == lemma && link.tags.hasPrefix("v ") && pos != nil && pos != "v" {
        value -= 15
      }
      for term in definitions {
        resolved = true
        record(
          term, key: key, score: value, steps: path, formPOS: link.tags.split(separator: " ").first)
      }
    }
    let links = direct.filter {
      guard !$0.target.isEmpty else { return false }
      let spelling = Term.key($0.spelling)
      return spelling == probe.key || spelling == lower
    }
    for link in links { try follow(link, depth: 1, steps: probe.steps) }
    if probe.forms && !resolved {
      for root in English.roots(probe.key).sorted() {
        for term in try rows(root) where term.target.isEmpty && term.spelling == root {
          record(term, key: root, score: 12, steps: probe.steps + ["spelling"])
        }
      }
    }
  }

  func matches(profile: LanguageProfile, id: String, index: Int) -> [Ranked] {
    hits.map { key, hit in
      let groups = hit.sequence.sorted {
        hit.senses[$0, default: 0] > hit.senses[$1, default: 0]
      }
      .map { body in
        var seen = Set<String>()
        return body.split(separator: "\n").compactMap { sense -> Definition? in
          let text = String(sense)
          return seen.insert(text).inserted ? Definition(dictionary: id, text: text) : nil
        }
      }.filter { !$0.isEmpty }
      let word = Word(expression: key.word, reading: key.reading.isEmpty ? nil : key.reading)
      let entry = LookupEntry(profile: profile, word: word, definitionGroups: groups)
      let match = LookupMatch(ranges: key.ranges, entry: entry, steps: hit.steps)
      return Ranked(match: match, score: hit.score, dictionaryIndex: index, order: hit.order)
    }
  }
}
