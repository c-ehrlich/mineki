import Foundation
import NaturalLanguage

struct SentenceWord: Equatable, Sendable {
  let word: String
  let meaning: String?

  /// Keep words in sentence order. A dictionary can cover multiple system
  /// tokens (or just part of one), so offer both ways of splitting the text.
  @MainActor
  static func suggestions(
    in text: String, language: StudyLanguage, dictionaries: DictionaryLibrary
  ) async -> [Self] {
    var spans: [(offset: Int, word: String)] = []
    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.setLanguage(NLLanguage(rawValue: language.tag.rawValue))
    tokenizer.string = text
    let tokens = tokenizer.tokens(for: text.startIndex..<text.endIndex)
    let tokenList = tokens.map { String(text[$0]) }

    func appendTokens() {
      for (index, range) in tokens.enumerated() {
        let word = tokenList[index]
        if word.contains(where: { $0.isLetter || $0.isNumber }) {
          spans.append((range.lowerBound.utf16Offset(in: text), word))
        }
      }
    }

    switch language {
    case .thai:
      appendTokens()
      let index = await dictionaries.thaiIndex()
      let hints = tokens.map { range in
        range.lowerBound.utf16Offset(in: text)..<range.upperBound.utf16Offset(in: text)
      }
      let analysis = index.analyze(text, hints: hints)
      for match in analysis.matches(.selection(0..<text.utf16.count)) {
        spans.append((match.range.lowerBound, match.headword))
      }
    case .japanese:
      // The tokenizer splits inflected verbs into a stem and a suffix. The
      // deinflector turns a stem such as 食べ into 食べる, and combining the
      // following suffix covers contractions the stem alone misses.
      var skipped = Set<Int>()
      for (index, range) in tokens.enumerated() {
        guard !skipped.contains(index), tokenList[index].contains(where: \.isLetter) else {
          continue
        }
        let base = range.lowerBound.utf16Offset(in: text)
        if index + 1 < tokenList.count,
          ["た", "て", "で", "だ", "ない", "ます", "る"].contains(tokenList[index + 1])
        {
          spans.append((base, tokenList[index] + tokenList[index + 1]))
          skipped.insert(index + 1)
        } else {
          spans.append((base, tokenList[index]))
        }
      }
    case .english:
      appendTokens()
    }

    spans.sort { lhs, rhs in
      if lhs.offset != rhs.offset { return lhs.offset < rhs.offset }
      return lhs.word.count > rhs.word.count
    }

    var seen = Set<String>()
    var meanings: [String: String?] = [:]
    var result: [Self] = []
    for span in spans {
      let key = span.word.lowercased()
      guard seen.insert(key).inserted else { continue }
      let meaning: String?
      if let cached = meanings[key] {
        meaning = cached
      } else {
        meaning = await dictionaries.meaning(for: span.word, in: language)
        meanings[key] = meaning
      }
      // Keep a word with no dictionary hit so it can still be chosen, but
      // skip punctuation-like tokens entirely.
      result.append(Self(word: span.word, meaning: meaning))
    }
    return result
  }
}
