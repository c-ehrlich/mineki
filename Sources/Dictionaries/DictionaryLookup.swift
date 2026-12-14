import Foundation
import MinekiCore

public struct Definition: Equatable, Sendable {
  public let dictionary: String
  /// Portable, sanitized glossary HTML suitable for a note field.
  public let html: String

  public init(dictionary: String, html: String) {
    self.dictionary = dictionary
    self.html = html
  }
}

public struct LookupEntry: Equatable, Sendable {
  public let profile: LanguageProfile
  public let word: Word
  /// One group per dictionary entry, with its lines in display order.
  public let definitionGroups: [[Definition]]
  public var definitions: [Definition] { definitionGroups.flatMap { $0 } }

  public init(profile: LanguageProfile, word: Word, definitions: [Definition]) {
    self.profile = profile
    self.word = word
    var groups = [[Definition]]()
    for definition in definitions {
      if groups.last?.first?.dictionary != definition.dictionary { groups.append([]) }
      groups[groups.count - 1].append(definition)
    }
    self.definitionGroups = groups
  }

  init(profile: LanguageProfile, word: Word, definitionGroups: [[Definition]]) {
    self.profile = profile
    self.word = word
    self.definitionGroups = definitionGroups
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

/// UTF-16 coordinates in the unchanged source string, as in UITextView.
public enum LookupTarget: Equatable, Sendable {
  case tap(Int)
  case selection(NSRange)
}

public struct LookupMatch: Equatable, Sendable {
  /// Ordered pieces, omitting the object of a separated phrasal verb.
  public let ranges: [NSRange]
  public let entry: LookupEntry
  public let steps: [String]
}

public protocol TextLookup: Sendable {
  func lookup(_ text: String, target: LookupTarget, in profile: LanguageProfile) async throws
    -> [LookupMatch]
}

extension Definition {
  /// Decode only the text entities emitted by the local dictionary.
  public var plainText: String {
    html.replacingOccurrences(of: "&lt;", with: "<")
      .replacingOccurrences(of: "&gt;", with: ">")
      .replacingOccurrences(of: "&amp;", with: "&")
  }

  init(dictionary: String, text: String) {
    self.init(
      dictionary: dictionary,
      html: text.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;"))
  }
}
