/// Use a BCP 47 tag so a new language or regional variant needs no enum change.
public struct LanguageTag: RawRepresentable, Codable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }

  public static let english = Self(rawValue: "en")
  public static let japanese = Self(rawValue: "ja")
  public static let thai = Self(rawValue: "th")
}

/// Stable resource IDs in preference order. An empty list disables that resource.
public struct LanguageProfile: Codable, Equatable, Sendable {
  public let language: LanguageTag
  public var dictionaryIDs: [String]
  public var audioSourceIDs: [String]

  public init(language: LanguageTag, dictionaryIDs: [String], audioSourceIDs: [String] = []) {
    self.language = language
    self.dictionaryIDs = dictionaryIDs
    self.audioSourceIDs = audioSourceIDs
  }

  public func pronunciationQuery(for word: Word) -> PronunciationQuery? {
    guard !audioSourceIDs.isEmpty else { return nil }
    return PronunciationQuery(language: language, word: word, sourceIDs: audioSourceIDs)
  }
}

/// Snapshot the search scope at capture so changing profiles cannot redirect a queued lookup.
public struct PronunciationQuery: Codable, Equatable, Sendable {
  public let language: LanguageTag
  public let word: Word
  public let sourceIDs: [String]

  fileprivate init(language: LanguageTag, word: Word, sourceIDs: [String]) {
    self.language = language
    self.word = word
    self.sourceIDs = sourceIDs
  }
}
