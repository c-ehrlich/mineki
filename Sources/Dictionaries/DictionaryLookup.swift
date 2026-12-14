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
  /// Imported Yomitan definitions carry a separate plain-text rendering.
  /// Local dictionaries emit escaped text only, so decode their entities.
  public var plainText: String {
    if text != html { return text }
    return html.replacingOccurrences(of: "&lt;", with: "<")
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
