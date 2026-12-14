import Foundation
import ThaiLookup

/// Shared ordering for external predictions and their dictionary fallback.
func longestFirst(_ hits: [ThaiMatch]) -> [ThaiMatch] {
  hits.filter { $0.kind == .exact }.sorted {
    $0.range.count != $1.range.count
      ? $0.range.count > $1.range.count : $0.range.lowerBound < $1.range.lowerBound
  }
}

/// Keep local text out of the trace. Coordinates refer to the input JSONL.
/// The rank is one-based and absent when the gold entry is not a candidate.
struct TapAudit: Encodable {
  let gold: [Int]
  let indexed: Bool
  let rank: Int?
  let start: Int?
  let end: Int?
  let reference: Bool
  let aligned: Bool

  init(_ gold: Word, indexed: Bool, hits: [ThaiMatch], predictions: Set<Range<Int>>) {
    self.gold = [gold.start, gold.end]
    self.indexed = indexed
    func correct(_ hit: ThaiMatch) -> Bool {
      hit.range == gold.span && hit.headword == gold.key
    }
    rank = hits.firstIndex(where: correct).map { $0 + 1 }
    start = hits.first?.range.lowerBound
    end = hits.first?.range.upperBound
    let raw = longestFirst(hits)
    let predicted = raw.first { predictions.contains($0.range) }
    aligned = predicted.map(correct) ?? false
    reference = (predicted ?? raw.first).map(correct) ?? false
  }
}

func audit(_ row: Sentence, against engine: String, index: ThaiLookup, keys: Set<String>) throws {
  guard let offsets = row.others[engine] else {
    throw BenchmarkError.missingPredictions(engine)
  }
  guard
    offsets.allSatisfy({
      $0.count == 2 && $0[0] >= 0 && $0[0] < $0[1] && $0[1] <= row.text.utf16.count
    })
  else {
    throw BenchmarkError.invalidPredictions(engine)
  }
  let predictions = Set(offsets.map { $0[0]..<$0[1] })
  let analysis = index.analyze(row.text)
  let records = row.gold.map { word in
    TapAudit(
      word, indexed: keys.contains(word.key),
      hits: analysis.matches(.tap((word.start + word.end) / 2)), predictions: predictions)
  }
  print(String(decoding: try JSONEncoder().encode(records), as: UTF8.self))
}

enum BenchmarkError: Error {
  case missingPredictions(String)
  case invalidPredictions(String)
}
