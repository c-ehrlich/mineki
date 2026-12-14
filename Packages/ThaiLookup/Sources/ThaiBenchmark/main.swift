import Foundation
import ThaiLookup

struct Word: Decodable {
  let start: Int
  let end: Int
  let key: String
  let lemma: String
  let pos: String
  var span: Range<Int> { start..<end }
}

struct Sentence: Decodable {
  let text: String
  let gold: [Word]
  let others: [String: [[Int]]]
}

struct Counts: Encodable {
  var total = 0, indexed = 0, first = 0, three = 0, five = 0
  var span = 0, lemma = 0, lemma3 = 0, returned = 0, falseOOV = 0
  var candidates = 0
  mutating func record(_ gold: Word, _ hits: [ThaiMatch], covered: Bool) {
    total += 1
    if covered { indexed += 1 }
    if !hits.isEmpty {
      returned += 1
      if !covered { falseOOV += 1 }
    }
    candidates += hits.count
    if hits.first?.range == gold.span { span += 1 }
    if hits.first?.headword == gold.lemma { lemma += 1 }
    if hits.prefix(3).contains(where: { $0.headword == gold.lemma }) { lemma3 += 1 }
    if let rank = hits.firstIndex(where: { $0.range == gold.span && $0.headword == gold.key }) {
      if rank == 0 { first += 1 }
      if rank < 3 { three += 1 }
      if rank < 5 { five += 1 }
    }
  }

  func report(_ name: String) {
    let rates = [first, three, five, span, lemma, lemma3].map {
      String(format: "%6.2f", Double($0) * 100 / Double(total))
    }
    print(
      name.padding(toLength: max(22, name.count), withPad: " ", startingAt: 0),
      rates.joined(separator: " "), first,
      three, five, "OOV hits", falseOOV, "returned", returned, "candidates", candidates)
  }
}

func run() throws {
  var args = CommandLine.arguments
  if args.count == 4, args[1] == "--train" {
    return try train(input: args[2], output: args[3])
  }
  if args.count == 7, args[1] == "--train-adaptive" {
    return try trainAdaptive(
      primary: args[2], primaryCounts: args[3], alternate: args[4], alternateCounts: args[5],
      output: args[6])
  }
  var adaptive: Data?
  if let option = args.firstIndex(of: "--adaptive"), option + 1 < args.count {
    adaptive = try Data(contentsOf: URL(fileURLWithPath: args[option + 1]))
    args.removeSubrange(option...option + 1)
    guard !args.contains("--model"), !args.contains("--evidence") else {
      print("--adaptive already includes both profiles")
      exit(2)
    }
  }
  var model: ThaiBoundaryModel?
  if let option = args.firstIndex(of: "--model"), option + 1 < args.count {
    let url = URL(fileURLWithPath: args[option + 1])
    model = try ThaiBoundaryModel(data: Data(contentsOf: url))
    args.removeSubrange(option...option + 1)
  }
  var evidence: [String: ThaiEvidence] = [:]
  if let option = args.firstIndex(of: "--evidence"), option + 1 < args.count {
    let url = URL(fileURLWithPath: args[option + 1])
    evidence = try JSONDecoder().decode([String: ThaiEvidence].self, from: Data(contentsOf: url))
    args.removeSubrange(option...option + 1)
  }
  var auditEngine: String?
  if args.count == 5, args[3] == "--audit" {
    auditEngine = args.removeLast()
    args.removeLast()
  }
  guard args.count >= 3,
    args.dropFirst(3).allSatisfy({ ["--all", "--errors", "--json", "--by-row"].contains($0) })
  else {
    print(
      "thai-benchmark TERMS.json SPLIT.jsonl [--audit ENGINE | [--all] [--errors] [--json | --by-row]] [--evidence EVIDENCE.json] [--model MODEL] [--adaptive ARCHIVE]\nthai-benchmark --train SENTENCES.jsonl MODEL\nthai-benchmark --train-adaptive PRIMARY.rows PRIMARY.json ALTERNATE.rows ALTERNATE.json ARCHIVE"
    )
    exit(2)
  }
  let byRow = args.contains("--by-row")
  let json = args.contains("--json") || byRow || auditEngine != nil
  let decoder = JSONDecoder()
  let terms = try decoder.decode(
    [ThaiTerm].self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
  let keys = Set(terms.map(\.spelling))
  let start = DispatchTime.now().uptimeNanoseconds
  let index: ThaiLookup
  if let adaptive {
    index = try ThaiLookup(terms, adaptiveModel: adaptive)
  } else {
    index = ThaiLookup(terms, evidence: evidence, model: model)
  }
  if !json { print("index ms", Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6) }
  var counts: [String: Counts] = [:]
  var times: [UInt64] = []
  var native: [UInt64] = []
  let input = try String(contentsOfFile: args[2], encoding: .utf8)
  for line in input.split(separator: "\n") {
    if byRow { counts.removeAll(keepingCapacity: true) }
    let row = try decoder.decode(Sentence.self, from: Data(line.utf8))
    if let auditEngine {
      try audit(row, against: auditEngine, index: index, keys: keys)
      continue
    }
    let text = row.text
    var hints = row.others.mapValues { ranges in Set(ranges.map { $0[0]..<$0[1] }) }
    let t = DispatchTime.now().uptimeNanoseconds
    #if canImport(NaturalLanguage)
      hints["apple"] = Set(ThaiLookup.appleHints(in: text))
    #endif
    let u = DispatchTime.now().uptimeNanoseconds
    let best = index.analyze(text, hints: Array(hints["apple"] ?? []))
    native.append(u - t)
    times.append(DispatchTime.now().uptimeNanoseconds - u)
    let pure = index.analyze(text)
    for gold in row.gold {
      let covered = keys.contains(gold.key)
      let p = (gold.start + gold.end) / 2
      let positions = args.contains("--all") ? gold.span : p..<p + 1
      for point in positions {
        let hits = best.matches(.tap(point))
        let raw = longestFirst(hits)
        counts["dictionary", default: Counts()].record(gold, raw, covered: covered)
        for (engine, ranges) in hints {
          let exact = raw.filter { ranges.contains($0.range) }
          counts[engine, default: Counts()].record(gold, exact, covered: covered)
          let ranked = exact + raw.filter { !ranges.contains($0.range) }
          counts[engine + " + fallback", default: Counts()].record(gold, ranked, covered: covered)
        }
        let supported = best.supportedMatch(.tap(point))
        counts["supported", default: Counts()].record(
          gold, supported.map { [$0] } ?? [], covered: covered)
        counts["swift", default: Counts()].record(gold, pure.matches(.tap(point)), covered: covered)
        counts["swift + apple", default: Counts()].record(gold, hits, covered: covered)
        if !json, args.contains("--errors"), covered,
          hits.first?.range != gold.span || hits.first?.headword != gold.key
        {
          print("miss", gold.key, hits.first?.headword ?? "-", gold.pos)
        }
      }
    }
    if byRow {
      let data = try JSONEncoder().encode(counts.mapValues { [$0.total, $0.first] })
      print(String(decoding: data, as: UTF8.self))
    }
  }
  if byRow || auditEngine != nil { return }
  guard let sample = counts["swift"] else { throw CocoaError(.fileReadCorruptFile) }
  if json {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    print(String(decoding: try encoder.encode(counts), as: UTF8.self))
    return
  }
  print(
    "sentences", times.count, "queries", sample.total, "indexed", sample.indexed, "missing",
    sample.total - sample.indexed)
  print("                     joint1 joint3 joint5  span1  head1  head3  counts")
  for name in counts.keys.sorted() { counts[name]?.report(name) }
  for (name, list) in [("index scan", times), ("OS hints", native)] {
    let sorted = list.sorted()
    print(
      name, "median/p95 microseconds", sorted[list.count / 2] / 1000,
      sorted[list.count * 95 / 100] / 1000)
  }
}

do {
  try run()
} catch {
  FileHandle.standardError.write(Data("thai-benchmark failed with \(error)\n".utf8))
  exit(1)
}
