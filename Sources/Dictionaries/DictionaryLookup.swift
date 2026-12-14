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
  public let word: Word
  public let definitions: [Definition]

  public init(word: Word, definitions: [Definition]) {
    self.word = word
    self.definitions = definitions
  }
}

public protocol DictionaryImporter: Sendable {
  func importYomitanArchive(at url: URL) async throws
}

/// Lookup, including deinflection, uses only imported local dictionaries.
public protocol DictionaryLookup: Sendable {
  func lookup(_ text: String) async throws -> [LookupEntry]
}
