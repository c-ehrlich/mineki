import Foundation
import MinekiCore

public struct Definition: Equatable, Sendable {
  public let dictionary: String
  /// Portable, sanitized glossary HTML suitable for a note field.
  public let html: String
  /// The same glossary without markup, for lists the app renders as text.
  public let text: String

  public init(dictionary: String, html: String, text: String? = nil) {
    self.dictionary = dictionary
    self.html = html
    self.text = text ?? html
  }
}

public struct LookupEntry: Equatable, Sendable {
  public let profile: LanguageProfile
  public let word: Word
  public let definitions: [Definition]

  public init(profile: LanguageProfile, word: Word, definitions: [Definition]) {
    self.profile = profile
    self.word = word
    self.definitions = definitions
  }
}

public protocol DictionaryImporter: Sendable {
  /// Return the stable ID used to enable this dictionary in a profile.
  func importYomitanArchive(at url: URL, language: LanguageTag) async throws -> String
}

/// Use only the listed local dictionaries, in order. Apply language-specific lookup rules.
public protocol DictionaryLookup: Sendable {
  func lookup(_ text: String, in profile: LanguageProfile) async throws -> [LookupEntry]
}
