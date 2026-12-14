import Foundation
import MinekiDeinflection

let japanese = JapaneseDeinflector()
var result: [String: [[String?]]] = [:]
while let term = readLine() {
  result[term] = japanese.candidates(for: term).map { [$0.lemma, $0.partOfSpeech] }
}
FileHandle.standardOutput.write(try JSONEncoder().encode(result))
