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
  private let primary: Ranking
  private let alternate: (selector: ProfileSelector, ranking: Ranking, support: [Int])?

  /// Load an offline, two-profile ranker. Both profiles share the same
  /// dictionary trie and candidate set. For uncertain inputs the second profile
  /// contributes boundary and frequency evidence to the first profile’s ranking.
  public init(_ entries: [ThaiTerm], adaptiveModel: Data) throws {
    let archive = try AdaptiveArchive.decode(adaptiveModel)
    self.init(
      entries, evidence: archive.primary.counts,
      model: ThaiBoundaryModel(quantized: archive.primary.weights),
      adaptive: archive)
  }

  public init(_ entries: [ThaiTerm]) {
    self.init(entries, evidence: [:])
  }

  /// Optional counts from a segmented corpus. Use the same spelling inventory
  /// as the dictionary. Evidence can change order but cannot add or remove keys.
  public init(
    _ entries: [ThaiTerm], evidence: [String: ThaiEvidence], model: ThaiBoundaryModel? = nil
  ) {
    self.init(entries, evidence: evidence, model: model, adaptive: nil)
  }

  private init(
    _ entries: [ThaiTerm], evidence: [String: ThaiEvidence],
    model: ThaiBoundaryModel?, adaptive: AdaptiveArchive?
  ) {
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
    var compounds = Set<Int>()
    for (id, term) in terms.enumerated() {
      let key = term.spelling
      for cut in key.indices.dropFirst() {
        if let l = byKey[String(key[..<cut])], let r = byKey[String(key[cut...])] {
          if model != nil { compounds.insert(id) }
          counts[l] += 1
          counts[r] += 1
        }
      }
    }
    let priors = zip(terms, counts).map { weight($0, productivity: $1) }
    primary = Ranking(
      terms: terms, priors: priors, compounds: compounds, evidence: evidence, model: model)
    if let adaptive {
      let rank = Ranking(
        terms: terms, priors: priors, compounds: compounds,
        evidence: adaptive.alternate.counts,
        model: ThaiBoundaryModel(quantized: adaptive.alternate.weights))
      let selector = ProfileSelector(weights: adaptive.selector.map { Int8(bitPattern: $0) })
      // The second corpus can distinguish a common standalone word from
      // a spelling usually split into several words, even off the best path.
      let support = terms.map { term -> Int in
        guard let counts = adaptive.alternate.counts[term.spelling] else { return 0 }
        let odds = (Double(counts.whole) + 1) / (Double(counts.split) + 1)
        return Int((8 * log(odds)).rounded())
      }
      alternate = (selector, rank, support)
    } else {
      alternate = nil
    }
  }

  /// Build once per sentence. Hints are optional original UTF-16 word ranges.
  public func analyze(_ text: String, hints: [Range<Int>] = []) -> ThaiAnalysis {
    let choice = alternate?.selector.choice(for: text) ?? .primary
    let ranking = choice == .alternate ? alternate?.ranking ?? primary : primary
    let backup = choice == .combined ? alternate : nil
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
          var score = ranking.weights[id] + (boundaries.contains(range) ? ranking.hintBonus : 0)
          if let context = ranking.contextWeights[id] {
            // The source corpus counts Unicode scalars, including tone marks.
            // Preserve the distinction between a word boundary and a space.
            let left = text[..<letters[i].lower].unicodeScalars.last ?? " "
            let right = text[letters[j].upper...].unicodeScalars.first ?? " "
            let before = context["<" + String(left), default: 0]
            let after = context[">" + String(right), default: 0]
            score += Int((Double(Int(before) + Int(after)) / 2).rounded())
          }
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

    // A fragment in the middle of an unknown Thai run is less trustworthy.
    // Require a plausible lexical neighbor on both sides, or a script boundary.
    var before = [Bool](repeating: false, count: n + 1)
    var after = before
    for i in graph.indices {
      for e in graph[i] where e.score > unknown && !terms[e.id].tags.isEmpty {
        if left[i] + e.score == left[e.end] { before[e.end] = true }
        if right[e.end] + e.score == right[i] { after[i] = true }
      }
    }

    let scores = ranking.model?.score(text)
    let secondary = backup?.ranking.model?.score(text)
    var candidates: [Candidate] = []
    var supported = Set<Range<Int>>()
    var competitive = Set<Range<Int>>()
    for i in graph.indices {
      for edge in graph[i] {
        let term = terms[edge.id]
        let end = edge.end
        let range = letters[i].start..<letters[end - 1].end
        let exact = text[letters[i].lower..<letters[end - 1].upper] == term.spelling
        let score = left[i] + edge.score + right[end]
        if score > left[n] + unknown { competitive.insert(range) }
        if score == left[n] && boundaries.contains(range) && range.count > 1,
          i == 0 || before[i] || !letters[i - 1].isThaiLetter,
          end == n || after[end] || !letters[end].isThaiLetter
        {
          supported.insert(range)
        }
        // Rerank existing spans only. The original lattice still supplies the
        // independent path agreement required by supportedMatch.
        var rank = score
        if let scores {
          rank +=
            scores.adjustment(range) + ranking.compoundAdjustments[edge.id, default: 0]
        }
        if let secondary, let backup {
          // Only the primary model supplies the path and confidence checks.
          // Give the second boundary prediction a smaller vote on close calls.
          rank += backup.support[edge.id] + Int((Double(secondary.adjustment(range)) / 4).rounded())
        }
        candidates.append(Candidate(range, term.spelling, exact ? .exact : .normalized, rank))
        if end < n && letters[end].letter == "ๆ" && letters[end - 1].letter != "ๆ" {
          candidates.append(
            Candidate(range.lowerBound..<letters[end].end, term.spelling, .repetition, rank))
        }
      }
    }
    return ThaiAnalysis(
      text: text, candidates: candidates, index: self, supported: supported,
      competitive: competitive)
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
  var isThaiLetter: Bool {
    guard let scalar = letter.unicodeScalars.first else { return false }
    return (0x0e01...0x0e3a).contains(scalar.value) || (0x0e40...0x0e45).contains(scalar.value)
  }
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

private struct Ranking: Sendable {
  let weights: [Int]
  var contextWeights: [Int: [String: Int8]] = [:]
  let hintBonus: Int
  let model: ThaiBoundaryModel?
  var compoundAdjustments: [Int: Int] = [:]

  init(
    terms: [ThaiTerm], priors: [Int], compounds: Set<Int>, evidence: [String: ThaiEvidence],
    model: ThaiBoundaryModel?
  ) {
    self.model = model
    let total = terms.reduce(0.0) { $0 + Double(evidence[$1.spelling]?.whole ?? 0) }
    let corpus = CorpusPrior(total: total)
    hintBonus = corpus.hintBonus
    // For an indexed compound, compare its whole and split observations
    // directly as a tie-breaker in addition to the sentence path.
    for id in compounds {
      guard let counts = evidence[terms[id].spelling] else { continue }
      let odds = (Double(counts.whole) + 1) / (Double(counts.split) + 1)
      compoundAdjustments[id] = Int((2 * log(odds)).rounded())
    }
    for (id, term) in terms.enumerated() {
      if let weights = evidence[term.spelling]?.contexts {
        contextWeights[id] = weights.mapValues {
          Int8((Double(max(-30, min(30, $0))) * corpus.strength).rounded())
        }
      }
    }
    weights = zip(terms, priors).map { term, prior in
      corpus.adjust(prior, with: evidence[term.spelling])
    }
  }
}
