#if canImport(NaturalLanguage)
  import NaturalLanguage

  extension ThaiLookup {
    /// Optional. The index and ranking also work without OS language resources.
    public static func appleHints(in text: String) -> [Range<Int>] {
      let tokenizer = NLTokenizer(unit: .word)
      tokenizer.setLanguage(.thai)
      tokenizer.string = text
      var ranges: [Range<Int>] = []
      var i = text.startIndex
      while i < text.endIndex {
        let range = tokenizer.tokenRange(at: i)
        if range.contains(i), range.upperBound <= text.endIndex {
          ranges.append(
            range.lowerBound.utf16Offset(in: text)..<range.upperBound.utf16Offset(in: text))
          i = range.upperBound
        } else {
          i = text.index(after: i)
        }
      }
      return ranges
    }
  }
#endif
