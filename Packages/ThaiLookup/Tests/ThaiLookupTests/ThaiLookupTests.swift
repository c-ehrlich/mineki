import Foundation
import Testing

@testable import ThaiLookup

private func index(_ words: String) -> ThaiLookup {
  ThaiLookup(words.split(separator: "|").map { ThaiTerm(String($0)) })
}

private func range(_ needle: String, in text: String) throws -> Range<Int> {
  let r = try #require(text.range(of: needle))
  return r.lowerBound.utf16Offset(in: text)..<r.upperBound.utf16Offset(in: text)
}

private let words = """
  ฉัน|ผม|ไป|มา|แล้ว|ยัง|จะ|อยู่|กำลัง|ค่ะ|ครับ|ไหม|ไม่|กิน|ข้าว|กินข้าว|ข้าวมันไก่|มัน|ไก่|เข้า|ใจ|เข้าใจ|โรง|โรงเรียน|เรียน|นัก|นักเรียน|หนังสือ|หนัง|สือ|อ่าน|น้ำ|น้ำปลา|ปลา|น้ำตา|รถ|ไฟ|รถไฟ|ไฟฟ้า|รถไฟฟ้า|สนาม|บิน|สนามบิน|เครื่อง|เครื่องบิน|เด็ก|จริง|จริง ๆ|เร็ว|ความ|รัก|ความรัก|การ|เดิน|ทาง|เดินทาง|การเดินทาง|ตาก|ลม|ตา|กลม|สม|ชาย|สมชาย|เชียงใหม่|ใหม่|กรุงเทพ|กรุงเทพฯ|ฯ|ไทย|ภาษา|ภาษาไทย|ขอบคุณ|คุณ|เก่ง|สวย|บ้าน|ดื่ม|เก้าอี้|เก้า|อี้|แมว|สวัสดี|ดี|ซื้อ|ต้อง|ต้องการ|ทำ|งาน|ทำงาน|คน|คนขับรถ|ขับ|ขับรถ|เพื่อน|เพื่อนบ้าน|สุนัข|กินใจ|ขอ|อีก|บอก|ว่า|มี|จาก|กับ|ของ|ใน|เขา|ที่|ให้|ทำให้|ได้|ช้า|ร้าน|กาแฟ|ร้านกาแฟ|ทะเล|ภูเขา|ภู|ไปหา|หา|มาก|ๆ
  """
private let dictionary = index(words)

// Original fixtures. A row is a sentence followed by the intended lexical selection.
// Test both ends and every interior code unit, not just the beginning of the word.
private let examples = [
  ("📚ไปโรงเรียนกันไหม", "โรงเรียน"), ("เธอเป็นนักเรียน", "นักเรียน"),
  ("ฉันอ่านหนังสืออยู่", "หนังสือ"), ("เขาซื้อน้ำปลา", "น้ำปลา"),
  ("ผมขึ้นรถไฟฟ้าครับ", "รถไฟฟ้า"), ("ฉันนั่งรถไฟ", "รถไฟ"),
  ("ไปสนามบินกันเถอะ", "สนามบิน"), ("เครื่องบินมาแล้ว", "เครื่องบิน"),
  ("เขาเข้าใจแล้วครับ", "เข้าใจ"), ("กินข้าวมันไก่ไหม", "ข้าวมันไก่"),
  ("ความรักของแม่", "ความรัก"), ("การเดินทางของเรา", "การเดินทาง"),
  ("สมชายซื้อiPhone15ที่เชียงใหม่", "สมชาย"), ("เขาย้ายไปเชียงใหม่", "เชียงใหม่"),
  ("ไปกรุงเทพฯไหม", "กรุงเทพฯ"), ("ฉันเรียนภาษาไทย", "ภาษาไทย"),
  ("ขอบคุณมากค่ะ", "ขอบคุณ"), ("สวัสดีครับ", "สวัสดี"),
  ("เขาเก่งมาก", "เก่ง"), ("ฉันซื้อเก้าอี้", "เก้าอี้"),
  ("แมวอยู่ที่บ้าน", "บ้าน"), ("ดื่มน้ำไหม", "น้ำ"), ("เธอกำลังอ่านหนังสือ", "กำลัง"),
  ("เขายังไม่ได้ไป", "ยัง"), ("เขายังไม่ได้ไป", "ไม่"), ("เขายังไม่ได้ไป", "ได้"),
  ("พรุ่งนี้ผมจะไป", "จะ"), ("ฉันซื้อแล้วค่ะ", "แล้ว"), ("ฉันซื้อแล้วค่ะ", "ค่ะ"),
  ("ไปไหมครับ", "ไหม"), ("ไปไหมครับ", "ครับ"), ("ฉันทำงานอยู่", "อยู่"),
  ("อยากกินข้าว", "กินข้าว"), ("มีน้ำตา", "น้ำตา"), ("เพื่อนบ้านของฉัน", "เพื่อนบ้าน"),
  ("คนขับรถมาถึงแล้ว", "คนขับรถ"), ("ร้านกาแฟเปิดแล้ว", "ร้านกาแฟ"),
  ("ฉันเห็นภูเขา", "ภูเขา"), ("พรุ่งนี้ไปทะเล", "ทะเล"), ("เขาต้องการน้ำ", "ต้องการ"),
  ("จริง ๆ เหรอ", "จริง ๆ"), ("เขาทำให้ฉันยิ้ม", "ทำให้"),
]

@Test(arguments: examples)
func allTapOffsets(text: String, target: String) throws {
  let span = try range(target, in: text)
  let analysis = dictionary.analyze(text)
  let selected = try #require(analysis.matches(.selection(span)).first)
  #expect(selected.headword == target && selected.range == span && selected.kind == .exact)
  for p in span {
    let matches = analysis.matches(.tap(p))
    #expect(matches.prefix(3).contains(selected))
    #expect(matches.allSatisfy { $0.range.contains(p) })
  }
}

@Test(arguments: [
  "โรงเรียน", "รถไฟฟ้า", "น้ำปลา", "สมชาย", "ขอบคุณ", "เก้าอี้", "ความรัก", "เครื่องบิน", "สนามบิน", "กรุงเทพฯ",
  "เข้าใจ", "ข้าวมันไก่",
])
func standaloneCompounds(_ word: String) {
  let analysis = dictionary.analyze(word)
  for p in word.utf16.indices {
    #expect(analysis.matches(.tap(p.utf16Offset(in: word))).first?.headword == word)
  }
}

@Test func ambiguityAndExplicitChoice() throws {
  for text in ["เขานั่งตากลมอยู่", "เธอมีตากลมโต"] {
    let left = try range("ตาก", in: text)
    let right = try range("กลม", in: text)
    let a = dictionary.analyze(text)
    let hits = a.matches(.tap(right.lowerBound))
    #expect(Set(hits.prefix(2).map(\.headword)) == ["ตาก", "กลม"])
    #expect(a.matches(.selection(left)).first?.range == left)
    #expect(a.matches(.selection(right)).first?.range == right)
  }
  let text = "ฉันขึ้นรถไฟฟ้า"
  let fire = try range("ไฟ", in: text)
  let analysis = dictionary.analyze(text)
  #expect(
    Set(analysis.matches(.tap(fire.lowerBound)).map(\.headword)) == [
      "ไฟ", "รถไฟ", "ไฟฟ้า", "รถไฟฟ้า",
    ])
  #expect(analysis.matches(.selection(fire)).first?.headword == "ไฟ")
}

@Test func selectedPhraseIncludesItsComponents() throws {
  let s = "เขากำลังกินข้าวอยู่ครับ"
  let a = dictionary.analyze(s)
  let hits = a.matches(.selection(try range("กำลังกินข้าวอยู่", in: s)))
  #expect(Set(hits.map(\.headword)) == ["กำลัง", "กิน", "ข้าว", "กินข้าว", "อยู่"])
  #expect(a.matches(.selection(try range("กิน", in: s))).first?.headword == "กิน")
}

@Test func originalOffsetsAfterEmojiAndRepeatedWords() {
  let a = dictionary.analyze("📚ไปโรงเรียนกันไหม")
  for p in 4..<12 { #expect(a.matches(.tap(p)).first?.range == 4..<12) }
  let twice = dictionary.analyze("น้ำ น้ำ")
  for p in 4..<7 { #expect(twice.matches(.tap(p)).first?.range == 4..<7) }
  #expect(twice.matches(.tap(3)).isEmpty)
}

@Test func spellingLinksKeepIdentityAndBoundCycles() {
  let lookup = ThaiLookup([
    ThaiTerm("มั๊ย", tags: [], variants: ["มั้ย", "missing"]),
    ThaiTerm("มั้ย", tags: [], variants: ["ไหม"]),
    ThaiTerm("ไหม", variants: ["มั๊ย"]), ThaiTerm("ไหม", variants: ["มั๊ย"]),
  ])
  let a = lookup.analyze("ไปมั๊ย")
  let hits = a.matches(.tap(4))
  #expect(hits.map(\.headword) == ["มั๊ย", "มั้ย", "ไหม"])
  #expect(hits.map(\.kind) == [.exact, .variant, .variant])
  #expect(hits.allSatisfy { $0.range == 2..<6 })
  let chain = ThaiLookup((0..<40).map { ThaiTerm("x\($0)", variants: ["x\($0+1)"]) })
  #expect(chain.analyze("x0").matches(.tap(0)).count == 16)
}

@Test func normalizationPreservesOriginalCoordinates() {
  let lookup = index("น้ำ|นำ|กำ|เก่ง|โรงเรียน|café")
  for (s, w) in [
    ("น้ํา", "น้ำ"), ("นํ้า", "น้ำ"), ("กํา", "กำ"), ("โรง\u{200B}เรียน", "โรงเรียน"), ("cafe\u{301}", "café"),
  ] {
    let sentence = "🍛" + s + "!"
    let a = lookup.analyze(sentence)
    for p in 2..<(2 + s.utf16.count) {
      let hit = a.matches(.tap(p)).first
      #expect(hit?.headword == w)
      #expect(hit?.range == 2..<(2 + s.utf16.count))
    }
  }
  #expect(lookup.analyze("น้ำ").matches(.tap(1)).map(\.headword) == ["น้ำ"])
  #expect(lookup.analyze("เกง").matches(.tap(1)).isEmpty)
  #expect(lookup.analyze("โรง เรียน").matches(.tap(0)).isEmpty)
}

@Test func repetition() {
  let lookup = index("เด็ก|เร็ว|จริง|จริง ๆ")
  for s in ["เด็กๆ", "เด็ก ๆ", "เด็ก  ๆ"] {
    let hits = lookup.analyze(s).matches(.tap(s.utf16.count - 1))
    #expect(hits.first?.kind == .repetition)
    #expect(hits.first?.headword == "เด็ก")
    #expect(hits.first?.range == 0..<s.utf16.count)
  }
  for s in ["จริงๆ", "จริง ๆ"] {
    let hits = lookup.analyze(s).matches(.tap(s.utf16.count - 1))
    #expect(hits.first?.headword == "จริง ๆ")
    #expect(hits.contains { $0.kind == .repetition && $0.headword == "จริง" })
  }
  #expect(lookup.analyze("ๆ").matches(.tap(0)).isEmpty)
}

@Test func invalidOffsetsAndMissingWords() {
  for text in ["", "🍛", "iPhone15", "???", "𐐀"] {
    let a = dictionary.analyze(text)
    for p in -1...text.utf16.count { #expect(a.matches(.tap(p)).isEmpty) }
  }
  let a = dictionary.analyze("น้ำ")
  for f in [
    LookupFocus.tap(Int.max), .tap(-1), .tap(3), .selection(1..<1), .selection(-1..<1),
    .selection(0..<4),
  ] {
    #expect(a.matches(f).isEmpty)
  }
  #expect(ThaiLookup([]).analyze("น้ำ").matches(.tap(1)).isEmpty)
}

@Test func corruptedBoundaryHintsCannotDeleteAnEntry() {
  let a = dictionary.analyze("สมชาย", hints: [0..<2, 2..<5, 8..<10])
  #expect(a.matches(.tap(2)).contains { $0.headword == "สมชาย" })
  #expect(a.matches(.selection(0..<5)).first?.headword == "สมชาย")
}

@Test func enumerationEqualsExhaustiveSearch() {
  // All binary strings through length 7, with every overlapping 1–3 letter key.
  let keys = ["ก", "ข", "กก", "ขก", "กข", "ขข", "กกข", "ขกก", "ขกข", "กขก"]
  let lookup = ThaiLookup(keys.map { ThaiTerm($0) })
  for n in 1...7 {
    for mask in 0..<(1 << n) {
      let s = (0..<n).map { mask & (1 << $0) == 0 ? "ก" : "ข" }.joined()
      let a = lookup.analyze(s)
      for p in 0..<n {
        var expected = Set<Range<Int>>()
        for i in 0...p {
          for j in (p + 1)...n where keys.contains(String(s.dropFirst(i).prefix(j - i))) {
            expected.insert(i..<j)
          }
        }
        let actual = a.matches(.tap(p))
        #expect(Set(actual.map(\.range)) == expected && actual.count == expected.count)
      }
    }
  }
}

@Test func confidenceRequiresEvidence() {
  let lookup = index("อ่าน|สม|ชาย|สมชาย|ก")
  let a = lookup.analyze("อ่านสมชายก", hints: [0..<4, 4..<6, 6..<9, 9..<10])
  #expect(a.supportedMatch(.tap(2))?.headword == "อ่าน")
  #expect(a.supportedMatch(.tap(6)) == nil)
  #expect(a.supportedMatch(.tap(9)) == nil)
  #expect(a.supportedMatch(.selection(6..<9))?.headword == "ชาย")
  #expect(a.supportedMatch(.selection(0..<9)) == nil)
  #expect(lookup.analyze("อ่าน").supportedMatch(.tap(0)) == nil)
  let link = ThaiLookup([ThaiTerm("มั้ย", tags: [], variants: ["ไหม"]), ThaiTerm("ไหม")])
  #expect(link.analyze("มั้ย", hints: [0..<4]).supportedMatch(.tap(0)) == nil)
}

@Test func lexicalMetadataAndDuplicateVariants() {
  let terms = [
    ThaiTerm("มา", tags: ["v"]), ThaiTerm("ก", tags: ["char"]), ThaiTerm("สมชาย", tags: ["name"]),
    ThaiTerm("ความดี", tags: []), ThaiTerm("ดี", tags: ["adj"]), ThaiTerm("ความ", tags: ["pref"]),
    ThaiTerm("จริงๆ", tags: ["adv"]), ThaiTerm("จริง ๆ", tags: ["adv"]),
  ]
  let a = ThaiLookup(terms)
  let b = ThaiLookup(terms.reversed())
  for s in ["สมชายมาก", "ความดี", "จริงๆ", "จริง ๆ"] {
    let left = a.analyze(s)
    let right = b.analyze(s)
    for p in 0..<s.utf16.count { #expect(left.matches(.tap(p)) == right.matches(.tap(p))) }
    #expect(left.matches(.selection(0..<s.utf16.count)).first?.kind == .exact)
  }
}

#if canImport(NaturalLanguage)
  @Test func appleBoundariesStayInTheSource() {
    for text in ["", "📚ไปโรงเรียนกันไหม", "เด็ก ๆ วิ่งเร็ว ๆ", "สมชายซื้อiPhone15", "   !?"] {
      let hints = ThaiLookup.appleHints(in: text)
      var end = 0
      for r in hints {
        #expect(!r.isEmpty && r.lowerBound >= end && r.upperBound <= text.utf16.count)
        end = r.upperBound
      }
      let analysis = dictionary.analyze(text, hints: hints)
      if text.contains("📚") { #expect(analysis.matches(.tap(9)).contains { $0.range == 4..<12 }) }
    }
  }
#endif

@Test func aliasCollisionsAreStable() {
  let lookup = ThaiLookup([
    ThaiTerm("จริง ๆ", variants: ["จริงๆ"]), ThaiTerm("จริงๆ", variants: ["จริง ๆ"]), ThaiTerm("ๆ"),
    ThaiTerm("จริง"), ThaiTerm("เด็ก"),
  ])
  let a = lookup.analyze("จริง  ๆ")
  let normalized = a.matches(.tap(6)).filter { $0.kind == .normalized }
  #expect(normalized.map(\.headword) == ["จริง ๆ", "จริงๆ"])
  #expect(!a.matches(.tap(6)).contains { $0.kind == .variant })
  #expect(lookup.analyze("เด็ก ๆ").matches(.tap(5)).first?.headword == "เด็ก")
  #expect(lookup.analyze("เด็ก ๆ").matches(.selection(5..<6)).first?.headword == "ๆ")
}

@Test func longExpressionsAndScriptBoundaries() {
  let phrase = String(repeating: "สวัสดี", count: 20)
  let lookup = ThaiLookup([
    ThaiTerm(phrase), ThaiTerm("iPhone15"), ThaiTerm("น้ำ"), ThaiTerm(""), ThaiTerm("\u{200B}"),
  ])
  let a = lookup.analyze("👩🏽‍💻" + phrase + "iPhone15น้ำ")
  let start = "👩🏽‍💻".utf16.count
  for p in start..<(start + phrase.utf16.count) {
    #expect(a.matches(.tap(p)).first?.headword == phrase)
  }
  #expect(a.matches(.tap(start + phrase.utf16.count)).first?.headword == "iPhone15")
  #expect(a.matches(.tap(a.text.utf16.count - 1)).first?.headword == "น้ำ")
}

@Test func supportedWordMustHaveNoCompetingLexicalSpan() {
  let a = index("ไฟ|ไฟฟ้า|ไ").analyze("ไฟฟ้า", hints: [0..<5])
  #expect(a.supportedMatch(.tap(0)) == nil)
  #expect(a.supportedMatch(.tap(4))?.headword == "ไฟฟ้า")
  #expect(index("ไฟ|ไ").analyze("ไฟ", hints: [0..<2]).supportedMatch(.tap(0))?.headword == "ไฟ")
}

@Test func equalScoresPreferLiteralAndBreakTiesDeterministically() {
  let lookup = index("น้ำ|น้ํา|นํ้า")
  for word in ["น้ำ", "น้ํา", "นํ้า"] {
    let hits = lookup.analyze("🍜" + word).matches(.tap(2))
    #expect(hits.first?.headword == word)
    #expect(hits.map(\.kind) == [.exact, .normalized, .normalized])
    let rest = hits.dropFirst().map(\.headword)
    #expect(rest == rest.sorted())
  }
}

@Test func repetitionSelectionPreservesTheMark() {
  let s = "เร็ว ๆ"
  let selected = index("เร็ว").analyze(s).matches(.selection(0..<s.utf16.count))
  #expect(selected.first?.kind == .repetition)
  #expect(selected.first?.range == 0..<s.utf16.count)
  #expect(selected.last?.kind == .exact)
}

@Test func directMatchesSurviveAdversarialHints() {
  let text = "ฉันกำลังกินข้าวอยู่ค่ะ"
  let original = dictionary.analyze(text)
  let contradictory = dictionary.analyze(
    text, hints: [-1..<3, 0..<text.utf16.count, 8..<11, 11..<15, 8..<15])
  for position in 0..<text.utf16.count {
    let a = original.matches(.tap(position))
    let b = contradictory.matches(.tap(position))
    #expect(a.count == b.count && a.allSatisfy(b.contains))
    for m in b where m.kind == .exact {
      let slice = (text as NSString).substring(with: NSRange(m.range))
      #expect(slice == m.headword)
    }
  }
}

@Test func unrecognizedThaiNeighborsBlockConfidenceButPreserveTheSuggestion() throws {
  let lookup = index("เบอร์|ซื้อ|อ่าน")
  for text in ["อูเบอร์", "เบอร์ก", "อูเบอร์ก"] {
    let span = try range("เบอร์", in: text)
    let analysis = lookup.analyze(text, hints: [span])
    #expect(analysis.matches(.tap(span.lowerBound)).first?.headword == "เบอร์")
    #expect(analysis.supportedMatch(.tap(span.lowerBound)) == nil)
    #expect(analysis.supportedMatch(.selection(span))?.headword == "เบอร์")
  }
  for text in ["ซื้อเบอร์", "เบอร์อ่าน", "📞เบอร์15", " เบอร์!"] {
    let span = try range("เบอร์", in: text)
    let analysis = lookup.analyze(text, hints: [span])
    #expect(analysis.supportedMatch(.tap(span.lowerBound))?.range == span)
  }
}

@Test func implausibleCrossingsDoNotVetoWordBoundaryAgreement() throws {
  let text = "อ่านหนังสือ"
  let span = try range("อ่าน", in: text)
  // The crossing spelling leaves unknown fragments on both sides.
  let analysis = index("อ่าน|หนังสือ|นห").analyze(text, hints: [span])
  #expect(analysis.matches(.tap(span.upperBound - 1)).contains { $0.headword == "นห" })
  #expect(analysis.supportedMatch(.tap(span.upperBound - 1))?.range == span)
}

@Test func spellingLinksDoNotCrowdOutAlternativeSpans() {
  let terms = [ThaiTerm("เข้า", variants: ["ข้าว"]), ThaiTerm("ข้าว"), ThaiTerm("เข้าร่วม")]
  let text = "เข้าร่วม"
  let analysis = ThaiLookup(terms).analyze(text)
  let tapped = analysis.matches(.tap(0))
  #expect(tapped.map(\.headword) == ["เข้าร่วม", "เข้า", "ข้าว"])
  #expect(analysis.matches(.selection(0..<4)).prefix(2).map(\.headword) == ["เข้า", "ข้าว"])
  let redirect = ThaiLookup([
    ThaiTerm("มั้ย", tags: [], variants: ["ไหม"]), ThaiTerm("ไหม"), ThaiTerm("ย"),
  ])
  #expect(redirect.analyze("มั้ย").matches(.tap(3)).map(\.headword) == ["มั้ย", "ไหม", "ย"])
}

@Test func corpusEvidenceBreaksTiesWithoutChangingSelections() throws {
  let entries = ["ตา", "ตาก", "กลม", "ลม"].map { ThaiTerm($0) }
  let text = "ตากลม"
  let common = ThaiEvidence(whole: 60_000, split: 0, fragment: 0)
  let rare = ThaiEvidence(whole: 1, split: 0, fragment: 400)
  let left = ThaiLookup(entries, evidence: ["ตาก": common, "กลม": rare]).analyze(text)
  let right = ThaiLookup(entries, evidence: ["กลม": common, "ตาก": rare]).analyze(text)
  #expect(left.matches(.tap(2)).first?.headword == "ตาก")
  #expect(right.matches(.tap(2)).first?.headword == "กลม")
  #expect(left.matches(.selection(2..<5)).first?.headword == "กลม")
  #expect(right.matches(.selection(0..<3)).first?.headword == "ตาก")
  let plain = ThaiLookup(entries).analyze(text)
  let absent = ThaiLookup(entries, evidence: ["ตากลม": common]).analyze(text)
  #expect(absent.matches(.tap(2)) == plain.matches(.tap(2)))
  for p in 0..<text.utf16.count {
    let expected = plain.matches(.tap(p))
    for analysis in [left, right] {
      let hits = analysis.matches(.tap(p))
      #expect(hits.count == expected.count && hits.allSatisfy(expected.contains))
    }
  }
}

@Test func wholeAndSplitEvidenceRespectExplicitInput() throws {
  let entries = ["น้ำ", "ปลา", "น้ำปลา"].map { ThaiTerm($0) }
  let common = ThaiEvidence(whole: 100_000, split: 0, fragment: 0)
  let split = ThaiEvidence(whole: 0, split: UInt.max, fragment: UInt.max)
  let data = try JSONEncoder().encode(["น้ำ": common, "ปลา": common, "น้ำปลา": split])
  let evidence = try JSONDecoder().decode([String: ThaiEvidence].self, from: data)
  let index = ThaiLookup(entries, evidence: evidence)
  #expect(index.analyze("ซื้อน้ำปลา").matches(.tap(5)).first?.headword == "น้ำ")
  #expect(index.analyze("น้ำปลา").matches(.tap(4)).first?.headword == "น้ำปลา")
  let compound = ThaiLookup(entries, evidence: ["น้ำปลา": common, "น้ำ": split])
  #expect(compound.analyze("ซื้อน้ำปลา").matches(.tap(5)).first?.headword == "น้ำปลา")
}

@Test func directNumeralAndComponentRemainAvailable() {
  let lookup = ThaiLookup([
    ThaiTerm("สิบ", tags: ["num"]), ThaiTerm("ห้า", tags: ["num"]), ThaiTerm("สิบห้า", tags: ["num"]),
  ])
  #expect(lookup.analyze("สิบห้า").matches(.tap(0)).map(\.headword) == ["สิบห้า", "สิบ"])
}

@Test func learnedContextCanDisambiguateTheSameTap() throws {
  let entries = ["ตา", "ตาก", "กลม", "ลม"].map { ThaiTerm($0) }
  let evidence = [
    "ตาก": ThaiEvidence(whole: 60_000, split: 0, fragment: 0, contexts: ["<ง": 30, "<ี": -30]),
    "กลม": ThaiEvidence(whole: 60_000, split: 0, fragment: 0, contexts: [">โ": 30]),
  ]
  let lookup = ThaiLookup(entries, evidence: evidence)
  for (text, expected) in [("เขานั่งตากลมอยู่", "ตาก"), ("เธอมีตากลมโต", "กลม")] {
    let offset = try range("กลม", in: text).lowerBound
    let hits = lookup.analyze(text).matches(.tap(offset))
    #expect(hits.first?.headword == expected)
    #expect(Set(hits.map(\.headword)) == ["ตาก", "กลม"])
  }
}

@Test func smallSampleAndExtremeWeights() throws {
  let entries = ["ตา", "ตาก", "กลม", "ลม"].map { ThaiTerm($0) }
  let text = "ตากลม"
  let entry = ThaiEvidence(
    whole: 1, split: 0, fragment: 0, contexts: ["< ": Int8.max, ">ล": Int8.min])
  let tiny = ThaiLookup(entries, evidence: ["ตาก": entry]).analyze(text)
  #expect(tiny.matches(.tap(2)) == ThaiLookup(entries).analyze(text).matches(.tap(2)))
}
