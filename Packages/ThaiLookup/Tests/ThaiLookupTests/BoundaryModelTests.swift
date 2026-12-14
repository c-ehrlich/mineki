import Foundation
import Testing

@testable import ThaiLookup

private func boundaryModel(_ value: Int8, keys: [Int]) throws -> ThaiBoundaryModel {
  var bytes = ThaiBoundaryModel.header
  bytes.append(Data(repeating: 0, count: ThaiBoundaryModel.size))
  for key in keys { bytes[ThaiBoundaryModel.header.count + key] = UInt8(bitPattern: value) }
  return try ThaiBoundaryModel(data: bytes)
}

@Test func validateBoundaryFileBeforeIndexing() throws {
  let data = ThaiBoundaryModel.header + Data(repeating: 0, count: ThaiBoundaryModel.size)
  for bad in [Data(), data.dropLast(), data + Data([0]), Data(repeating: 0, count: data.count)] {
    #expect(throws: CocoaError.self) { try ThaiBoundaryModel(data: bad) }
  }
  let sliced = (Data([0]) + data).dropFirst()
  let model = try ThaiBoundaryModel(data: sliced)
  let index = ThaiLookup([], evidence: [:], model: model)
  #expect(index.analyze("").matches(.tap(0)).isEmpty)
}

@Test func boundaryEligibilityAndStableFeatures() {
  let s = "🍛เก่งมากๆ!".unicodeScalars.map(\.value)
  let cuts = s.indices.dropFirst().filter { ThaiBoundaryModel.eligible(s, at: $0) }
  #expect(cuts == [2, 4, 5, 7, 8])
  var keys = [Int.max]
  ThaiBoundaryModel.features(s, at: 5, into: &keys)
  #expect(keys.first == 0)
  #expect(keys.allSatisfy { (0..<ThaiBoundaryModel.size).contains($0) })
  let copy = keys
  ThaiBoundaryModel.features(s, at: 5, into: &keys)
  #expect(keys == copy)
}

@Test func boundaryScoreUsesEachCutOnce() {
  var scores = BoundaryScores(count: 10)
  scores.add(logit: 4, at: 3)
  scores.add(logit: -4, at: 5)
  scores.accumulate()
  #expect(scores.adjustment(0..<3) == -1)
  #expect(scores.adjustment(3..<5) == -129)
  #expect(scores.adjustment(0..<6) == -40)
  #expect(scores.adjustment(6..<7) == 0)
}

@Test func modelResolvesOverlapsAndRetainsUserSelections() throws {
  let words = ["ตา", "ตาก", "กลม", "ลม"].map { ThaiTerm($0) }
  let text = "📚ตากลม"
  let s = text.unicodeScalars.map(\.value)
  var keys: [Int] = []
  for (cut, word) in [(3, "กลม"), (4, "ตาก")] {
    ThaiBoundaryModel.features(s, at: cut, into: &keys)
    let model = try boundaryModel(12, keys: Array(keys.dropFirst()))
    let a = ThaiLookup(words, evidence: [:], model: model).analyze(text)
    let matches = a.matches(.tap(4))
    #expect(matches.first?.headword == word)
    #expect(Set(matches.map(\.headword)) == ["ตาก", "กลม"])
    #expect(a.matches(.selection(2..<5)).first?.headword == "ตาก")
    #expect(a.matches(.selection(4..<7)).first?.headword == "กลม")
    #expect(a.supportedMatch(.tap(4)) == nil)
  }
}

@Test func extremeModelsPreserveAllOriginalCandidates() throws {
  let words = ["จริง", "จริง ๆ", "ๆ", "โรงเรียน", "โรง", "เรียน", "น้ำ"].map { ThaiTerm($0) }
  let plain = ThaiLookup(words)
  for value in [Int8.min, Int8.max] {
    let model = try boundaryModel(value, keys: [0])
    let counts = ThaiEvidence(whole: .max, split: .max, fragment: 1)
    let trained = ThaiLookup(words, evidence: ["โรงเรียน": counts], model: model)
    for text in ["📚โรง\u{200B}เรียน", "จริง ๆ", "น้ํา", "📚A-12น้ำ🤔", "โรงเรียน"] {
      let a = plain.analyze(text)
      let b = trained.analyze(text)
      for i in 0..<text.utf16.count {
        let before = a.matches(.tap(i))
        let after = b.matches(.tap(i))
        #expect(before.count == after.count && before.allSatisfy(after.contains))
      }
    }
  }
}
