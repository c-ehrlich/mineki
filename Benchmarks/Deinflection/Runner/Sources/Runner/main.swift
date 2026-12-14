import Foundation
import MinekiDeinflection

let japanese = JapaneseDeinflector()
if CommandLine.arguments.contains("--rank-windows") {
  let payload = FileHandle.standardInput.readDataToEndOfFile()
  let rows = try JSONDecoder().decode([String: [JapaneseMatch]].self, from: payload)
  var result: [String: [String]] = [:]
  for (term, matches) in rows {
    result[term] = japanese.rankedWindow(matches, in: term).map(\.entry.spelling)
  }
  FileHandle.standardOutput.write(try JSONEncoder().encode(result))
  exit(0)
}
if CommandLine.arguments.contains("--lookup") {
  struct Batch: Decodable {
    let terms: [String]
    let entries: [String: JapaneseEntry]
    let headwords: [String: [JapaneseHeadword]]?
  }
  let payload = FileHandle.standardInput.readDataToEndOfFile()
  let batch = try JSONDecoder().decode(Batch.self, from: payload)
  var entries = batch.entries
  for (word, records) in batch.headwords ?? [:] {
    let actual = JapaneseEntry(spelling: word, headwords: records)
    // A missing headword may still have a reverse gloss.
    let expected = entries[word]?.tags == ["gloss"] ? nil : entries[word]
    precondition(actual == expected, "Headword conversion differs for \(word)")
    if let actual { entries[word] = actual }
  }
  var result: [String: [[String]]] = [:]
  for term in batch.terms {
    result[term] = [false, true].map { scan in
      japanese.lookup(term, includingPrefixes: scan) { entries[$0] }.map(\.entry.spelling)
    }
    if CommandLine.arguments.contains("--windows") {
      result[term]?.append(japanese.lookupWindow(term) { entries[$0] }.map(\.entry.spelling))
    }
  }
  FileHandle.standardOutput.write(try JSONEncoder().encode(result))
  exit(0)
}
if CommandLine.arguments.contains("--rank") {
  let payload = FileHandle.standardInput.readDataToEndOfFile()
  let rows = try JSONDecoder().decode([String: [JapaneseEntry]].self, from: payload)
  var result: [String: [String]] = [:]
  for (term, entries) in rows {
    result[term] = japanese.ranked(entries, for: term).map(\.spelling)
  }
  FileHandle.standardOutput.write(try JSONEncoder().encode(result))
  exit(0)
}

let terms = Array(AnyIterator { readLine() })
let cached = CommandLine.arguments.contains("--time-cached")
if cached || CommandLine.arguments.contains("--time") {
  let engine = cached ? JapaneseDeinflector(cacheCapacity: terms.count) : japanese
  var batches = Array(repeating: [String](), count: 9)
  for (i, term) in terms.enumerated() { batches[i % 9].append(term) }
  for batch in batches + Array(repeating: terms, count: 7) {
    var count = 0
    let start = DispatchTime.now().uptimeNanoseconds
    for term in batch {
      count += engine.candidates(for: term).count
    }
    print(DispatchTime.now().uptimeNanoseconds - start, count, batch.count)
  }
} else {
  let includeFragments = CommandLine.arguments.contains("--with-fragments")
  var fragments: [String: [[String?]]] = [:]
  var result: [String: [[String?]]] = [:]
  for term in terms {
    result[term] = japanese.candidates(for: term).map { [$0.lemma, $0.partOfSpeech] }
    if includeFragments {
      let extra = japanese.fragmentCandidates(for: term)
      if !extra.isEmpty { fragments[term] = extra.map { [$0.lemma, $0.partOfSpeech] } }
    }
  }
  let encoder = JSONEncoder()
  if includeFragments {
    FileHandle.standardOutput.write(
      try encoder.encode(["primary": result, "fragments": fragments]))
  } else {
    FileHandle.standardOutput.write(try encoder.encode(result))
  }
}
