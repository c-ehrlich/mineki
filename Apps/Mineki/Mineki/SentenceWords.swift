import Dictionaries
import Foundation
import NaturalLanguage

struct SentenceWord: Equatable, Sendable, Identifiable {
  let word: String
  let entries: [LookupEntry]
  var headword: String { entries.first?.word.expression ?? word }
  var id: String { headword }
  var label: String {
    word.caseInsensitiveCompare(headword) == .orderedSame ? word : "\(word) → \(headword)"
  }
  var meaning: String? {
    guard let definition = entries.first?.definitions.first else { return nil }
    let text = definition.plainText.replacingOccurrences(of: "\n", with: " · ")
    return text.count > 120 ? String(text.prefix(117)) + "…" : text
  }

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
    var result: [Self] = []
    let english = language == .english && !dictionaries.usesSamples(.english)
    let profile = dictionaries.profile(for: language)
    func append(_ surface: String, entries: [LookupEntry]) {
      let candidate = Self(word: surface, entries: entries)
      let key = english ? candidate.headword : candidate.headword.lowercased()
      if seen.insert(key).inserted { result.append(candidate) }
    }
    for span in spans {
      guard !Task.isCancelled else { return [] }
      if english {
        // Keep sentence context for POS, inflections and separated verbs.
        let hits =
          (try? await dictionaries.english.lookup(
            text, target: .tap(span.offset), in: profile)) ?? []
        let token = NSRange(location: span.offset, length: span.word.utf16.count)
        var covered = false
        for hit in hits {
          if hit.ranges == [token] { covered = true }
          guard hit.ranges.first?.location == span.offset,
            !seen.contains(hit.entry.word.expression)
          else { continue }
          let surface = hit.ranges.compactMap { range in
            Range(range, in: text).map { String(text[$0]) }
          }.joined(separator: " … ")
          let entries = hits.filter {
            $0.ranges == hit.ranges && $0.entry.word.expression == hit.entry.word.expression
          }.map(\.entry)
          append(surface, entries: entries)
        }
        if !covered { append(span.word, entries: []) }
      } else {
        let entries = (try? await dictionaries.lookup(span.word, in: language)) ?? []
        append(span.word, entries: entries)
      }
    }
    return result
  }
}

extension CardDraft {
  mutating func applySentence(_ text: String, selection: SentenceWord?) {
    sentence = text
    guard let selection else { return }
    changeLookup(word: selection.headword, language: language)
    if !choices.preserveSelection {
      choices = DefinitionChoices(entries: selection.entries)
    }
  }
}
