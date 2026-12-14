import Dictionaries
import Foundation
import NaturalLanguage
import ThaiLookup

struct SentenceWord: Equatable, Sendable, Identifiable {
  let word: String
  let entries: [LookupEntry]
  var isAlternative = false
  var headword: String { entries.first?.word.expression ?? word }
  var id: String { headword }
  var label: String {
    word.caseInsensitiveCompare(headword) == .orderedSame ? word : "\(word) → \(headword)"
  }
  var meaning: String? {
    guard let entry = entries.first, let definition = entry.definitionGroups.first?.first else {
      return nil
    }
    let text: String
    if entry.profile.language == .thai {
      // Preview several senses before the examples in a long LEXiTRON entry.
      text = entry.definitionGroups.prefix(3).compactMap {
        $0.first?.plainText.split(whereSeparator: \.isNewline).first?
          .trimmingCharacters(in: CharacterSet(charactersIn: " ;"))
      }.joined(separator: " · ")
    } else {
      text = definition.plainText.replacingOccurrences(of: "\n", with: " · ")
    }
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
      return await thaiSuggestions(in: text, tokens: tokens, dictionaries: dictionaries)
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

  @MainActor
  private static func thaiSuggestions(
    in text: String, tokens: [Range<String.Index>], dictionaries: DictionaryLibrary
  ) async -> [Self] {
    guard !text.isEmpty else { return [] }
    let index = await dictionaries.thaiIndex()
    guard !Task.isCancelled else { return [] }
    let hints = tokens.map {
      $0.lowerBound.utf16Offset(in: text)..<$0.upperBound.utf16Offset(in: text)
    }
    let ranked = index.analyze(text, hints: hints).matches(.selection(0..<text.utf16.count))
    // Resolve overlaps in model order before arranging the recommendations
    // in reading order. Retain compounds, components and tokenizer fallbacks.
    var occupied = IndexSet()
    var choices: [(offset: Int, word: String, alternative: Bool)] = []
    func offer(_ word: String, at range: Range<Int>) {
      let overlaps = occupied.intersects(integersIn: range)
      if !overlaps { occupied.insert(integersIn: range) }
      choices.append((range.lowerBound, word, overlaps))
    }
    for match in ranked { offer(match.headword, at: match.range) }
    for (token, range) in zip(tokens, hints) {
      let word = text[token]
      if word.contains(where: { $0.isLetter || $0.isNumber }) { offer(String(word), at: range) }
    }
    choices.sort {
      if $0.alternative != $1.alternative { return !$0.alternative }
      return $0.offset < $1.offset
    }

    var result: [Self] = []
    var seen = Set<String>()
    var emitted = Set<String>()
    for choice in choices {
      guard !Task.isCancelled else { return [] }
      guard seen.insert(choice.word.lowercased()).inserted else { continue }
      let entries = (try? await dictionaries.lookup(choice.word, in: .thai)) ?? []
      // A tokenizer fallback can resolve to a headword already offered by its reading.
      let candidate = Self(word: choice.word, entries: entries, isAlternative: choice.alternative)
      if emitted.insert(candidate.headword.lowercased()).inserted { result.append(candidate) }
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
