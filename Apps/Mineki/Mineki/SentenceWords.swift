import Foundation
import NaturalLanguage
import ThaiLookup

struct SentenceWord: Equatable, Sendable {
  let word: String
  let meaning: String?

  private static let thai = ThaiLookup(
    SampleDictionary.entries(for: .thai).keys.map { ThaiTerm($0) })

  /// Keep words in sentence order. A dictionary can cover multiple system
  /// tokens (or just part of one), so offer both ways of splitting the text.
  static func suggestions(in text: String, language: StudyLanguage) async -> [Self] {
    let entries = SampleDictionary.entries(for: language.tag)
    var spans: [(offset: Int, word: String)] = []
    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.setLanguage(NLLanguage(rawValue: language.tag.rawValue))
    tokenizer.string = text
    let tokens = tokenizer.tokens(for: text.startIndex..<text.endIndex)
    for token in tokens {
      let word = String(text[token])
      if word.contains(where: { $0.isLetter || $0.isNumber }) {
        spans.append((token.lowerBound.utf16Offset(in: text), word))
      }
    }

    switch language {
    case .thai:
      let hints = tokens.map { range in
        range.lowerBound.utf16Offset(in: text)..<range.upperBound.utf16Offset(in: text)
      }
      let analysis = thai.analyze(text, hints: hints)
      for match in analysis.matches(.selection(0..<text.utf16.count)) {
        spans.append((match.range.lowerBound, match.headword))
      }
    case .japanese:
      // The sample dictionary includes verbs like 食べる that the tokenizer splits.
      for word in entries.keys {
        if let range = text.range(of: word) {
          spans.append((range.lowerBound.utf16Offset(in: text), word))
        }
      }
    case .english: break
    }

    spans.sort { lhs, rhs in
      if lhs.offset != rhs.offset { return lhs.offset < rhs.offset }
      return lhs.word.count > rhs.word.count
    }
    var seen = Set<String>()
    return spans.compactMap { span in
      let key = span.word.lowercased()
      guard seen.insert(key).inserted else { return nil }
      return Self(word: span.word, meaning: entries[key]?.first)
    }
  }
}
