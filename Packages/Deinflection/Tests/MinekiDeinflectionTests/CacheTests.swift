import Testing

@testable import MinekiDeinflection

@Test func cacheEvictsInInsertionOrderAndSkipsLongSpans() {
  let cache = CandidateCache(capacity: 2)
  var generated: [String] = []
  func request(_ text: String) {
    _ = cache.candidates(for: text) {
      generated.append(text)
      return []
    }
  }
  let long = String(repeating: "ね", count: 50)
  for text in ["甲", "乙", "甲", "丙", long, long, "乙", "甲"] { request(text) }
  #expect(generated == ["甲", "乙", "丙", long, long, "甲"])
}

@Test func cacheKeepsExactInputEncodingAndRechecksDictionary() {
  let japanese = JapaneseDeinflector(cacheCapacity: 2)
  let source = ["急いだ", "急いた\u{3099}"]
  for text in source + source {
    let forms = japanese.candidates(for: text)
    #expect(forms.first?.lemma.utf8.elementsEqual(text.utf8) == true)
    #expect(forms == JapaneseDeinflector().candidates(for: text))
  }
  let entry = JapaneseEntry(spelling: "急ぐ", tags: ["v5g"])
  #expect(japanese.lookup("急いだ") { _ in nil }.isEmpty)
  #expect(japanese.lookup("急いだ") { $0 == "急ぐ" ? entry : nil }.first?.entry == entry)
}

@Test func concurrentCacheReuseMatchesUncachedSearch() async {
  let cached = JapaneseDeinflector(cacheCapacity: 3)
  let texts = ["食べさせた", "泳いじゃ", "泳いで", "超えられれば", "静かだ", "アツイ", ""]
  let expected = texts.map { JapaneseDeinflector().candidates(for: $0) }
  await withTaskGroup(of: Void.self) { group in
    for i in 0..<500 {
      let index = i % texts.count
      group.addTask {
        #expect(cached.candidates(for: texts[index]) == expected[index])
      }
    }
  }
}
