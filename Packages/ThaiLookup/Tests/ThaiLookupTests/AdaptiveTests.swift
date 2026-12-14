import Foundation
import Testing

@testable import ThaiLookup

private func fixture() -> AdaptiveArchive {
  let common = ThaiEvidence(whole: 60_000, split: 0, fragment: 0)
  let rare = ThaiEvidence(whole: 1, split: 0, fragment: 400)
  let zeros = Data(repeating: 0, count: AdaptiveArchive.boundarySize)
  var selector = Data(repeating: 0, count: AdaptiveArchive.selectorSize)
  var keys = [Int]()
  AdaptiveArchive.features("📚ตากลม", into: &keys)
  for key in keys.prefix(4) { selector[key] = UInt8(bitPattern: -127) }
  return AdaptiveArchive(
    selector: selector,
    primary: .init(counts: ["ตาก": common, "กลม": rare], weights: zeros),
    alternate: .init(counts: ["กลม": common, "ตาก": rare], weights: zeros))
}

@Test func adaptiveRankingSwitchesWithoutChangingCandidatesOrSelections() throws {
  let entries = ["ตาก", "กลม", "ตา", "ลม", "น้ำ", "โรงเรียน", "เรียน"].map { ThaiTerm($0) }
  let baseline = ThaiLookup(entries)
  let data = try PropertyListEncoder().encode(fixture())
  let index = try ThaiLookup(entries, adaptiveModel: data)
  for (prefix, expected) in [("🌱", "ตาก"), ("📚", "กลม"), ("🌱", "ตาก")] {
    let text = prefix + "ตากลม"
    let result = index.analyze(text)
    #expect(result.matches(.tap(4)).first?.headword == expected)
    #expect(result.matches(.selection(2..<5)).first?.headword == "ตาก")
    #expect(result.matches(.selection(4..<7)).first?.headword == "กลม")
  }
  for text in ["", "📚ตากลม", "🌱ตากลม", "📚โรง\u{200B}เรียน", "น้ํา", "📚A-12น้ำ"] {
    let a = baseline.analyze(text)
    let b = index.analyze(text)
    for offset in 0...text.utf16.count {
      let before = a.matches(.tap(offset))
      let after = b.matches(.tap(offset))
      #expect(before.count == after.count && before.allSatisfy(after.contains))
    }
  }
}

@Test func adaptiveFeatureHashAndDefaultProfile() {
  var keys = [Int.max]
  AdaptiveArchive.features("  กิ📚\n", into: &keys)
  #expect(keys == [62342, 9455, 14781, 12299, 42170, 124400])
  let original = keys
  AdaptiveArchive.features("กิ📚", into: &keys)
  #expect(keys == original)
  let selector = ProfileSelector(weights: fixture().selector.map { Int8(bitPattern: $0) })
  #expect(selector.choice(for: "") == .primary)
  #expect(selector.choice(for: " \n") == .primary)
  #expect(selector.choice(for: "ไทย") == .primary)
  #expect(selector.choice(for: " 📚 ") == .alternate)
}

@Test func alternateRequiresStrongEvidence() {
  var keys = [Int]()
  AdaptiveArchive.features("ก", into: &keys)
  var weights = [Int8](repeating: 0, count: AdaptiveArchive.selectorSize)
  for (weight, expected) in [
    (Int8(-113), ProfileSelector.Choice.alternate), (-112, .combined),
    (-1, .combined), (0, .primary), (1, .combined), (31, .combined), (32, .primary),
  ] {
    weights[keys[0]] = weight
    #expect(ProfileSelector(weights: weights).choice(for: "ก") == expected)
  }
}

@Test func uncertainTextBorrowsEvidenceWithoutOverridingExplicitSelection() throws {
  let entries = ["ตาก", "กลม", "ตา", "ลม"].map { ThaiTerm($0) }
  let text = "📚ตากลม"
  let empty = Data(repeating: 0, count: AdaptiveArchive.boundarySize)
  var keys = [Int]()
  AdaptiveArchive.features(text, into: &keys)
  var selector = Data(repeating: 0, count: AdaptiveArchive.selectorSize)
  selector[keys[0]] = 1
  let common = ThaiEvidence(whole: 10000, split: 0, fragment: 0)
  let split = ThaiEvidence(whole: 0, split: 10000, fragment: 0)
  for (a, b, expected) in [(common, split, "ตาก"), (split, common, "กลม")] {
    let archive = AdaptiveArchive(
      selector: selector, primary: .init(counts: [:], weights: empty),
      alternate: .init(counts: ["ตาก": a, "กลม": b], weights: empty))
    let index = try ThaiLookup(entries, adaptiveModel: PropertyListEncoder().encode(archive))
    let result = index.analyze(text)
    let hits = result.matches(.tap(4))
    #expect(hits.first?.headword == expected)
    #expect(Set(hits.map(\.headword)) == ["ตาก", "กลม"])
    #expect(result.matches(.selection(2..<5)).first?.headword == "ตาก")
    #expect(result.matches(.selection(4..<7)).first?.headword == "กลม")
    #expect(result.supportedMatch(.tap(4)) == nil)
  }
}

@Test func uncertainTextUsesTheOtherModelsBoundaryScores() throws {
  let entries = ["ตาก", "กลม", "ตา", "ลม"].map { ThaiTerm($0) }
  let text = "📚ตากลม"
  let scalars = text.unicodeScalars.map(\.value)
  let zeros = Data(repeating: 0, count: AdaptiveArchive.boundarySize)
  var keys = [Int]()
  AdaptiveArchive.features(text, into: &keys)
  var selector = Data(repeating: 0, count: AdaptiveArchive.selectorSize)
  selector[keys[0]] = 1
  for (cut, expected) in [(3, "กลม"), (4, "ตาก")] {
    var weights = zeros
    ThaiBoundaryModel.features(scalars, at: cut, into: &keys, buckets: weights.count)
    for key in keys.dropFirst() { weights[key] = 96 }
    let archive = AdaptiveArchive(
      selector: selector, primary: .init(counts: [:], weights: zeros),
      alternate: .init(counts: [:], weights: weights))
    let index = try ThaiLookup(entries, adaptiveModel: PropertyListEncoder().encode(archive))
    #expect(index.analyze(text).matches(.tap(4)).first?.headword == expected)
  }
}

@Test func rejectInvalidAdaptiveArchiveBeforeLookup() throws {
  let valid = try PropertyListEncoder().encode(fixture())
  let dict = try #require(
    PropertyListSerialization.propertyList(from: valid, format: nil) as? [String: Any])
  for field in ["version", "selector", "primary", "alternate"] {
    var invalid = dict
    if field == "version" {
      invalid[field] = AdaptiveArchive.version + 1
    } else if field == "selector" {
      invalid[field] = Data()
    } else {
      var profile = try #require(dict[field] as? [String: Any])
      profile["weights"] = Data(repeating: 0, count: AdaptiveArchive.boundarySize - 1)
      invalid[field] = profile
    }
    let data = try PropertyListSerialization.data(
      fromPropertyList: invalid, format: .binary, options: 0)
    #expect(throws: CocoaError.self) { try ThaiLookup([], adaptiveModel: data) }
  }
  #expect(throws: (any Error).self) { try ThaiLookup([], adaptiveModel: valid.prefix(100)) }
}
