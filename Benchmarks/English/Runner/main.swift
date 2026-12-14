import Dictionaries
import Foundation
import MinekiCore

struct Query: Decodable {
  let text: String
  let tap: Int
  let length: Int?
}

struct Result: Encodable {
  let words: [String]
  let ranges: [[Int]]
  let micros: Double
}

let args = CommandLine.arguments
guard args.count >= 2 else { fatalError("EnglishBenchmark database [archive.zip] [--no-apple]") }
let db = try LocalDictionary(
  url: URL(fileURLWithPath: args[1]), useSystemAnalysis: !args.contains("--no-apple"))
if args.count > 2 && !args[2].hasPrefix("--") {
  print(try await db.importYomitanArchive(at: URL(fileURLWithPath: args[2]), language: .english))
} else {
  let ids = try await db.dictionaryIDs(for: .english)
  guard !ids.isEmpty else { fatalError("Import an English dictionary first") }
  let profile = LanguageProfile(language: .english, dictionaryIDs: ids)
  let decoder = JSONDecoder()
  let encoder = JSONEncoder()
  while let line = readLine() {
    let query = try decoder.decode(Query.self, from: Data(line.utf8))
    let target: LookupTarget =
      query.length.map {
        .selection(NSRange(location: query.tap, length: $0))
      } ?? .tap(query.tap)
    let start = DispatchTime.now().uptimeNanoseconds
    let matches = try await db.lookup(query.text, target: target, in: profile)
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1000
    let result = Result(
      words: matches.map { $0.entry.word.expression },
      ranges: matches.map { $0.ranges.flatMap { [$0.location, $0.length] } },
      micros: elapsed)
    print(String(decoding: try encoder.encode(result), as: UTF8.self))
  }
}
