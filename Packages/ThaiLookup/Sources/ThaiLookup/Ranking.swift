import Foundation

// Priors for common Thai grammatical words. Boundaries are ambiguous: reward
// independent readings without deleting any longer expression from the index.
private func spellings(_ words: String) -> Set<String> {
  Set(words.split(separator: " ").map(String.init))
}

private let auxiliaries = spellings(
  "จะ กำลัง ไม่ ได้ เคย แล้ว ยัง อยู่ ต้อง ควร อาจ สามารถ ย่อม คง คงจะ ค่อย ห้าม น่า ต้องการ ทำให้ ยังคง")
private let directionals = spellings("ขึ้น ลง ออก เข้า ไป มา กลับ ถึง ผ่าน ต่อ ให้ ทำ เป็น มี ใช่ เกิด รับ")
private let connectors = spellings(
  "และ กับ จาก ของ ใน ว่า ที่ ซึ่ง ตาม เพื่อ โดย หรือ เพราะ ถ้า เมื่อ ถึง จึง ด้วย แต่ แม้ เพราะว่า หลัง ก่อน")
private let modifiers = spellings(
  "ก็ กว่า มาก สุด เกิน กัน อีก เดียว หลาย ทุก ทั้ง หนึ่ง นี้ นั้น เหล่า ผู้ ตัว ใคร ไร เอง พวก เรา คุณ ผม เขา เธอ มัน เช่น ทาง อย่าง ยิ่ง ตอน เพิ่ง นี่ นั่น ไหน"
)
private let particles = spellings(
  "ที่สุด ทั้งหมด เท่านั้น อะไร ยังไง ไหน ใคร ทำไม อย่างนั้น แค่ ครับ ค่ะ นะ ไหม สิ จ้ะ เถอะ จัง คะ")
private let formative = spellings("การ ความ นัก ผู้ ชาว เครื่อง โรง")
private let lexical = spellings(
  "เดินทาง เข้าใจ เวลา พื้นที่ หน้าที่ วันที่ เจ้าหน้าที่ สุดท้าย แต่ละ ต่อไป ทำให้ ยังคง เท่าไร คงจะ ตกลง จำเป็น เป็นไป เป็นไปได้ นอกจาก อีกทั้ง นอกจากนี้"
)

func weight(_ term: ThaiTerm, productivity: Int) -> Int {
  let key = term.spelling
  let tags = term.tags
  var score =
    -25 + min(tags.count, 4) * 2 + min(8, Int((2 * log1p(Double(productivity))).rounded()))
  if key.hasPrefix("การ") || key.hasPrefix("ความ") {
    if key.utf16.count > 4 { score += 12 }
  } else if tags.isEmpty {
    score -= 20
  }
  if tags.contains("num") { score += 12 }
  if !tags.isEmpty && tags.allSatisfy({ ["char", "pref", "suf"].contains($0) }) { score -= 30 }
  if key.utf16.count == 1 { score -= 45 }
  if tags.contains("v") { score -= 5 }
  if tags.contains("name") { score += 8 }
  if auxiliaries.contains(key) { score += 45 }
  if directionals.contains(key) { score += 24 }
  if connectors.contains(key) { score += 30 }
  if modifiers.contains(key) { score += 25 }
  if particles.contains(key) { score += 45 }
  if formative.contains(key) { score -= 5 }
  if lexical.contains(key) { score += 50 }
  return score
}

struct Candidate: Sendable {
  let match: ThaiMatch
  let score: Int
  init(_ range: Range<Int>, _ word: String, _ kind: ThaiMatch.Kind, _ score: Int) {
    match = ThaiMatch(range: range, headword: word, kind: kind)
    self.score = score
  }
}

public struct ThaiAnalysis: Sendable {
  public let text: String
  let candidates: [Candidate]
  let index: ThaiLookup
  let supported: Set<Range<Int>>
  let competitive: Set<Range<Int>>

  /// Conservative alternative to taking the first suggestion. Require a full
  /// selection or agreement between the sentence path and an OS word boundary.
  /// Reject plausible overlaps and words bordering unknown Thai fragments.
  public func supportedMatch(_ focus: LookupFocus) -> ThaiMatch? {
    let hits = matches(focus)
    guard let top = hits.first, top.kind == .exact, index.hasDefinition(top.headword) else {
      return nil
    }
    if case .selection(let range) = focus { return top.range == range ? top : nil }
    guard supported.contains(top.range),
      !hits.dropFirst().contains(where: { other in
        guard other.kind == .exact, other.range != top.range, other.range.count > 1 else {
          return false
        }
        // Keep genuine components. Ignore crossing fragments that would cost
        // at least as much as leaving an entire grapheme unknown.
        return top.range.contains(other.range) || competitive.contains(other.range)
      })
    else { return nil }
    return top
  }

  /// A tap must land in a candidate. Explicit selections prefer a full match,
  /// then containing terms and contained components. Empty/out-of-bounds input has no hits.
  public func matches(_ focus: LookupFocus) -> [ThaiMatch] {
    let count = text.utf16.count
    let target: Range<Int>
    let selection: Bool
    switch focus {
    case .tap(let p):
      guard p >= 0 && p < count else { return [] }
      target = p..<p + 1
      selection = false
    case .selection(let r):
      guard r.lowerBound >= 0 && r.upperBound <= count && !r.isEmpty else { return [] }
      target = r
      selection = true
    }
    func priority(_ candidate: Candidate) -> Int {
      let m = candidate.match
      let whole = selection && m.range == target
      if whole && m.kind == .exact { return 5 }
      if whole && m.kind == .normalized { return 4 }
      if m.kind == .repetition { return whole ? 3 : 0 }
      if !selection && m.kind == .exact && m.range == 0..<count { return 4 }
      if m.headword == "ๆ" { return -1 }
      return m.range.contains(target) ? 2 : 1
    }
    let hits = candidates.filter {
      $0.match.range.contains(target) || (selection && target.contains($0.match.range))
    }.sorted { a, b in
      let p = priority(a)
      let q = priority(b)
      if p != q { return p > q }
      if a.score != b.score { return a.score > b.score }
      let x = a.match
      let y = b.match
      if x.range.count != y.range.count { return x.range.count > y.range.count }
      if x.range != y.range { return x.range.lowerBound < y.range.lowerBound }
      if x.kind != y.kind { return x.kind == .exact }
      return x.headword < y.headword
    }
    var result: [ThaiMatch] = []
    var related: [ThaiMatch] = []
    // A variant may already be an independently indexed spelling of the same span.
    var emitted: [Range<Int>: Set<String>] = [:]
    for hit in hits { emitted[hit.match.range, default: []].insert(hit.match.headword) }
    for hit in hits {
      let m = hit.match
      result.append(m)
      for word in index.variants(of: m.headword) {
        guard emitted[m.range, default: []].insert(word).inserted else { continue }
        let variant = ThaiMatch(range: m.range, headword: word, kind: .variant)
        // Keep redirect targets adjacent. If the word has its own definition,
        // give alternative spans priority over cross-references.
        if !selection && index.hasDefinition(m.headword) {
          related.append(variant)
        } else {
          result.append(variant)
        }
      }
    }
    return result + related
  }
}
