import Foundation

/// One indexed spelling. Merge definitions from enabled dictionaries before building the index.
/// Empty tags denote a reference-only spelling. Supply only verified spelling/abbreviation links.
public struct ThaiTerm: Sendable, Codable {
  public let spelling: String
  public let tags: [String]
  public let variants: [String]

  public init(_ spelling: String, tags: [String] = ["unknown"], variants: [String] = []) {
    self.spelling = spelling
    self.tags = tags
    self.variants = variants
  }
}

public enum LookupFocus: Sendable {
  case tap(Int)
  case selection(Range<Int>)
}

public struct ThaiMatch: Sendable, Equatable {
  public enum Kind: Sendable { case exact, normalized, variant, repetition }
  public let range: Range<Int>
  public let headword: String
  public let kind: Kind
}

/// Coordinates always refer to the unmodified input, in UTF-16 code units.
public struct ThaiLookup: Sendable {
  private struct Node: Sendable {
    var next: [Character: Int] = [:]
    var terms: [Int] = []
  }

  private var nodes = [Node()]
  private var byKey: [String: Int] = [:]
  private var terms: [ThaiTerm] = []
  private var weights: [Int] = []

  public init(_ entries: [ThaiTerm]) {
    for term in entries where !term.spelling.isEmpty {
      if let id = byKey[term.spelling] {
        let old = terms[id]
        terms[id] = ThaiTerm(
          old.spelling, tags: old.tags + term.tags, variants: old.variants + term.variants)
        continue
      }
      var node = 0
      for unit in units(term.spelling) {
        if let child = nodes[node].next[unit.letter] {
          node = child
        } else {
          nodes[node].next[unit.letter] = nodes.count
          node = nodes.count
          nodes.append(Node())
        }
      }
      guard node != 0 else { continue }
      nodes[node].terms.append(terms.count)
      byKey[term.spelling] = terms.count
      terms.append(term)
    }
    // A spelling found in many different compounds is more likely to stand
    // on its own. Derive this only from the enabled lexicon.
    var counts = [Int](repeating: 0, count: terms.count)
    for term in terms {
      let key = term.spelling
      for cut in key.indices.dropFirst() {
        if let l = byKey[String(key[..<cut])], let r = byKey[String(key[cut...])] {
          counts[l] += 1
          counts[r] += 1
        }
      }
    }
    weights = zip(terms, counts).map { weight($0, productivity: $1) }
  }

  /// Build once per sentence. Hints are optional original UTF-16 word ranges.
  public func analyze(_ text: String, hints: [Range<Int>] = []) -> ThaiAnalysis {
    let letters = units(text)
    let boundaries = Set(hints)
    var graph = [[Edge]](repeating: [], count: letters.count)
    for i in letters.indices {
      var node = 0
      for j in i..<letters.count {
        guard let next = nodes[node].next[letters[j].letter] else { break }
        node = next
        if nodes[node].terms.isEmpty { continue }
        let range = letters[i].start..<letters[j].end
        for id in nodes[node].terms {
          let score = weights[id] + (boundaries.contains(range) ? 7 : 0)
          graph[i].append(Edge(end: j + 1, id: id, score: score))
        }
      }
    }

    // Forward and backward best paths give the best full-sentence score through
    // each edge. Retain every edge, including those off the single best path.
    let n = graph.count
    var left = [Int](repeating: Int.min, count: n + 1)
    var right = [Int](repeating: 0, count: n + 1)
    left[0] = 0
    let unknown = -50
    for i in graph.indices {
      left[i + 1] = max(left[i + 1], left[i] + unknown)
      for e in graph[i] { left[e.end] = max(left[e.end], left[i] + e.score) }
    }
    for i in graph.indices.reversed() {
      right[i] = right[i + 1] + unknown
      for e in graph[i] { right[i] = max(right[i], right[e.end] + e.score) }
    }

    var candidates: [Candidate] = []
    var supported = Set<Range<Int>>()
    for i in graph.indices {
      for edge in graph[i] {
        let term = terms[edge.id]
        let end = edge.end
        let range = letters[i].start..<letters[end - 1].end
        let exact = text[letters[i].lower..<letters[end - 1].upper] == term.spelling
        let score = left[i] + edge.score + right[end]
        if score == left[n] && boundaries.contains(range) && range.count > 1 {
          supported.insert(range)
        }
        candidates.append(Candidate(range, term.spelling, exact ? .exact : .normalized, score))
        if end < n && letters[end].letter == "ๆ" && letters[end - 1].letter != "ๆ" {
          candidates.append(
            Candidate(range.lowerBound..<letters[end].end, term.spelling, .repetition, score))
        }
      }
    }
    return ThaiAnalysis(text: text, candidates: candidates, index: self, supported: supported)
  }

  func hasDefinition(_ spelling: String) -> Bool {
    guard let id = byKey[spelling] else { return false }
    return !terms[id].tags.isEmpty
  }

  func variants(of spelling: String) -> [String] {
    guard let first = byKey[spelling], !terms[first].variants.isEmpty else { return [] }
    var seen: Set<Int> = [first]
    var queue = [first]
    var i = 0
    while i < queue.count && queue.count < 16 {
      for target in terms[queue[i]].variants {
        guard let id = byKey[target], seen.insert(id).inserted else { continue }
        queue.append(id)
        if queue.count == 16 { break }
      }
      i += 1
    }
    return queue.dropFirst().map { terms[$0].spelling }
  }
}

private struct Edge {
  let end: Int
  let id: Int
  let score: Int
}

private struct Unit {
  var letter: Character
  let lower: String.Index
  var upper: String.Index
  let start: Int
  var end: Int
}

/// Swift Character boundaries prevent splitting vowel and tone marks. SARA AM can also
/// occupy two Characters in pasted text. Fold only this sequence, retaining both ends.
private func units(_ text: String) -> [Unit] {
  var result: [Unit] = []
  var i = text.startIndex
  while i < text.endIndex {
    let j = text.index(after: i)
    let c = text[i]
    defer { i = j }
    if c == "\u{200B}" { continue }
    if c == "ๆ" {
      while result.last?.letter == " " { result.removeLast() }
    }
    if c == "า", let last = result.last, last.letter.unicodeScalars.contains("\u{0E4D}") {
      var scalars = String(last.letter).unicodeScalars.filter { $0 != "\u{0E4D}" }
      scalars.append("ำ")
      let combined = String(scalars)
      if combined.count == 1, let ch = combined.first {
        result[result.count - 1].letter = ch
        result[result.count - 1].upper = j
        result[result.count - 1].end = j.utf16Offset(in: text)
        continue
      }
    }
    result.append(
      Unit(
        letter: c, lower: i, upper: j, start: i.utf16Offset(in: text), end: j.utf16Offset(in: text))
    )
  }
  return result
}
