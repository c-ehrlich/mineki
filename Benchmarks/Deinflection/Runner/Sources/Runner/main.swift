import Foundation
import MinekiDeinflection

let japanese = JapaneseDeinflector()
if CommandLine.arguments.contains("--lookup") {
  struct Batch: Decodable {
    let terms: [String]
    let entries: [String: JapaneseEntry]
  }
  let payload = FileHandle.standardInput.readDataToEndOfFile()
  let batch = try JSONDecoder().decode(Batch.self, from: payload)
  var result: [String: [[String]]] = [:]
  for term in batch.terms {
    result[term] = [false, true].map { scan in
      japanese.lookup(term, includingPrefixes: scan) { batch.entries[$0] }.map(\.entry.spelling)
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
  var result: [String: [[String?]]] = [:]
  for term in terms {
    result[term] = japanese.candidates(for: term).map { [$0.lemma, $0.partOfSpeech] }
  }
  FileHandle.standardOutput.write(try JSONEncoder().encode(result))
}
