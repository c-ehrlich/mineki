import Deinflection
import Foundation
import Testing

struct JapaneseDeinflectorTests {
  private let engine: JapaneseDeinflector

  init() throws {
    engine = try JapaneseDeinflector()
  }

  @Test func dictionaryTagsAndAmbiguousSpellings() {
    let cases = [
      ("買った", "買う", "v5u"), ("行った", "行く", "v5k-s"), ("行った", "行う", "v5u"),
      ("開けた", "開ける", "v1"), ("開けた", "開く", "v5k"), ("来なかった", "来る", "vk"),
      ("読んじゃった", "読む", "v5m"), ("いらっしゃい", "いらっしゃる", "v5aru"),
      ("勉強した", "勉強する", "vs-i"), ("勉強した", "勉強", "n"), ("よさそう", "よい", "adj-i"),
      ("書いていただけます", "書く", "v5k"), ("食べさせられなかった", "食べる", "v1"),
    ]
    for (surface, lemma, tag) in cases {
      let results = engine.candidates(for: surface)
      #expect(
        results.contains { $0.text == lemma && $0.tag == tag }, "\(surface) → \(lemma) (\(tag))")
    }
  }

  @Test func keepsOriginalAndOnePathPerSpellingAndTag() throws {
    #expect(engine.candidates(for: "").isEmpty)
    let surface = "食べたくなかった"
    let results = engine.candidates(for: surface)
    #expect(results.first == DeinflectionCandidate(text: surface))
    #expect(results == engine.candidates(for: surface))
    #expect(results.allSatisfy { !$0.text.isEmpty && $0.tag?.hasPrefix("stem-") != true })
    let keys = results.map { [$0.text, $0.tag] }
    #expect(Set(keys).count == results.count)
    let lemma = try #require(results.first { $0.text == "食べる" && $0.tag == "v1" })
    #expect(lemma.steps.filter { !$0.hasPrefix("(") } == ["past", "negative", "want"])
  }

  @Test func wholeWordAndContextRules() {
    // した can also be a verb ending. Only the standalone copula gets the exp tag.
    #expect(engine.candidates(for: "でした").contains { $0.text == "です" && $0.tag == "exp" })
    #expect(!engine.candidates(for: "猫でした").contains { $0.tag == "exp" })
    #expect(engine.candidates(for: "読んでみた").contains { $0.text == "読む" })
    #expect(!engine.candidates(for: "楽しみる").contains { $0.steps.contains("temiru") })
  }

  @Test func conjugationSweep() throws {
    let file = try #require(Bundle.module.url(forResource: "Paradigms", withExtension: "txt"))
    let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
    var total = 0
    for line in lines {
      let words = line.split(separator: " ")
      let lemma = try #require(words.first)
      for surface in words.dropFirst() {
        let results = engine.candidates(for: String(surface))
        #expect(results.contains { $0.text == lemma }, "\(surface) → \(lemma)")
        total += 1
      }
    }
    #expect(total == 600)
  }
}
