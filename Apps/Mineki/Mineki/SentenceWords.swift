import Dictionaries
import Foundation
import NaturalLanguage
import ThaiLookup

struct SentenceWord: Equatable, Sendable, Identifiable {
  let word: String
  let ranges: [NSRange]
  let entries: [LookupEntry]
  let revision: Int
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
    in text: String, language: StudyLanguage, dictionaries: DictionaryLibrary,
    target: LookupTarget? = nil
  ) async -> [Self] {
    let revision = dictionaries.revision
    let size = text.utf16.count
    let selected: NSRange?
    switch target {
    case .tap(let offset):
      guard offset >= 0, offset < size else { return [] }
      selected = nil
    case .selection(let range):
      guard range.location >= 0, range.location <= size,
        range.length > 0, range.length <= size - range.location,
        (text as NSString).rangeOfComposedCharacterSequences(for: range) == range
      else { return [] }
      selected = range
    case nil: selected = nil
    }
    func inFocus(_ range: NSRange) -> Bool {
      switch target {
      case .tap(let offset): NSLocationInRange(offset, range)
      case .selection(let selection): NSIntersectionRange(selection, range).length > 0
      case nil: true
      }
    }
    var spans: [(range: NSRange, word: String)] = []
    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.setLanguage(NLLanguage(rawValue: language.tag.rawValue))
    tokenizer.string = text
    let tokens = tokenizer.tokens(for: text.startIndex..<text.endIndex)
    let tokenList = tokens.map { String(text[$0]) }

    func appendTokens() {
      for (index, range) in tokens.enumerated() {
        let word = tokenList[index]
        if word.contains(where: { $0.isLetter || $0.isNumber }) {
          spans.append((NSRange(range, in: text), word))
        }
      }
    }

    switch language {
    case .thai:
      return await thaiSuggestions(
        in: text, tokens: tokens, dictionaries: dictionaries,
        target: target, revision: revision)
    case .japanese:
      // The tokenizer splits inflected verbs into a stem and a suffix. The
      // deinflector turns a stem such as 食べ into 食べる, and combining the
      // following suffix covers contractions the stem alone misses.
      var skipped = Set<Int>()
      for (index, range) in tokens.enumerated() {
        guard !skipped.contains(index), tokenList[index].contains(where: \.isLetter) else {
          continue
        }
        let base = NSRange(range, in: text)
        if index + 1 < tokenList.count, range.upperBound == tokens[index + 1].lowerBound,
          ["た", "て", "で", "だ", "ない", "ます", "る"].contains(tokenList[index + 1])
        {
          spans.append(
            (
              NSUnionRange(base, NSRange(tokens[index + 1], in: text)),
              tokenList[index] + tokenList[index + 1]
            ))
          skipped.insert(index + 1)
        } else {
          spans.append((base, tokenList[index]))
        }
      }
    case .english:
      appendTokens()
    }

    if target == nil {
      spans.sort { lhs, rhs in
        if lhs.range.location != rhs.range.location {
          return lhs.range.location < rhs.range.location
        }
        return lhs.range.length > rhs.range.length
      }
    } else {
      spans.removeAll { !inFocus($0.range) }
    }

    var seen = Set<String>()
    var result: [Self] = []
    let english = language == .english && !dictionaries.usesSamples(.english)
    let profile = dictionaries.profile(for: language)
    func append(_ surface: String, ranges: [NSRange], entries: [LookupEntry]) {
      let candidate = Self(word: surface, ranges: ranges, entries: entries, revision: revision)
      let key = english ? candidate.headword : candidate.headword.lowercased()
      if seen.insert(key).inserted { result.append(candidate) }
    }

    // A manual selection can extend beyond the tokenizer, including unknown words.
    if let selected, let bounds = Range(selected, in: text),
      text[bounds].contains(where: { $0.isLetter || $0.isNumber })
    {
      spans.insert((selected, String(text[bounds])), at: 0)
    }
    if english {
      // A focused lookup must use the original point, including a particle on
      // the far side of a direct object. Keep ranking and dictionary order.
      func addMatches(_ query: LookupTarget, startingAt offset: Int? = nil) async -> Set<NSRange> {
        let hits = (try? await dictionaries.english.lookup(text, target: query, in: profile)) ?? []
        for hit in hits {
          if let offset, hit.ranges.first?.location != offset { continue }
          guard !seen.contains(hit.entry.word.expression) else { continue }
          let surface = hit.ranges.compactMap { range in
            Range(range, in: text).map { String(text[$0]) }
          }.joined(separator: " … ")
          let entries = hits.filter {
            $0.ranges == hit.ranges && $0.entry.word.expression == hit.entry.word.expression
          }.map(\.entry)
          append(surface, ranges: hit.ranges, entries: entries)
        }
        return Set(hits.compactMap { $0.ranges.count == 1 ? $0.ranges.first : nil })
      }

      if let target {
        let covered = await addMatches(target)
        for span in spans where !covered.contains(span.range) {
          append(span.word, ranges: [span.range], entries: [])
        }
      } else {
        for span in spans {
          guard !Task.isCancelled else { return [] }
          let covered = await addMatches(.tap(span.range.location), startingAt: span.range.location)
          if !covered.contains(span.range) {
            append(span.word, ranges: [span.range], entries: [])
          }
        }
      }
    } else {
      var searched = Set<String>()
      for span in spans where searched.insert(span.word).inserted {
        guard !Task.isCancelled else { return [] }
        let entries = (try? await dictionaries.lookup(span.word, in: language)) ?? []
        append(span.word, ranges: [span.range], entries: entries)
      }
    }
    return result
  }

  @MainActor
  private static func thaiSuggestions(
    in text: String, tokens: [Range<String.Index>], dictionaries: DictionaryLibrary,
    target: LookupTarget?, revision: Int
  ) async -> [Self] {
    guard !text.isEmpty else { return [] }
    let index = await dictionaries.thaiIndex()
    guard !Task.isCancelled else { return [] }
    let hints = tokens.map {
      $0.lowerBound.utf16Offset(in: text)..<$0.upperBound.utf16Offset(in: text)
    }
    let analysis = index.analyze(text, hints: hints)
    let focus: Range<Int>
    let ranked: [ThaiMatch]
    switch target {
    case .tap(let offset):
      focus = offset..<(offset + 1)
      ranked = analysis.matches(.tap(offset))
    case .selection(let range):
      focus = range.location..<NSMaxRange(range)
      ranked = analysis.matches(.selection(focus))
    case nil:
      focus = 0..<text.utf16.count
      ranked = analysis.matches(.selection(focus))
    }
    // Resolve overlaps in model order before arranging the recommendations
    // in reading order. Retain compounds, components and tokenizer fallbacks.
    var occupied = IndexSet()
    var choices: [(range: Range<Int>, word: String, alternative: Bool)] = []
    func offer(_ word: String, at range: Range<Int>) {
      guard range.overlaps(focus) else { return }
      let overlaps = occupied.intersects(integersIn: range)
      if !overlaps { occupied.insert(integersIn: range) }
      choices.append((range, word, overlaps))
    }
    if case .selection(let selected) = target, let bounds = Range(selected, in: text),
      text[bounds].contains(where: { $0.isLetter || $0.isNumber })
    {
      offer(String(text[bounds]), at: focus)
    }
    for match in ranked { offer(match.headword, at: match.range) }
    for (token, range) in zip(tokens, hints) {
      let word = text[token]
      if word.contains(where: { $0.isLetter || $0.isNumber }) { offer(String(word), at: range) }
    }
    if target == nil {
      choices.sort {
        if $0.alternative != $1.alternative { return !$0.alternative }
        return $0.range.lowerBound < $1.range.lowerBound
      }
    }

    var result: [Self] = []
    var seen = Set<String>()
    var emitted = Set<String>()
    for choice in choices {
      guard !Task.isCancelled else { return [] }
      guard seen.insert(choice.word.lowercased()).inserted else { continue }
      let entries = (try? await dictionaries.lookup(choice.word, in: .thai)) ?? []
      // A tokenizer fallback can resolve to a headword already offered by its reading.
      let candidate = Self(
        word: choice.word, ranges: [NSRange(choice.range)], entries: entries, revision: revision,
        isAlternative: choice.alternative)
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
      if !selection.entries.isEmpty { choices.sentenceRevision = selection.revision }
    }
  }
}
