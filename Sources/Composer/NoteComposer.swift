import Dictionaries
import Foundation
import MinekiCore

public struct NoteComposer: Sendable {
  public enum ConfigurationError: Error { case overlappingFields }

  public let expressionField: String
  public let readingField: String
  public let definitionField: String

  public init(expressionField: String, readingField: String, definitionField: String) throws {
    guard Set([expressionField, readingField, definitionField]).count == 3 else {
      throw ConfigurationError.overlappingFields
    }
    self.expressionField = expressionField
    self.readingField = readingField
    self.definitionField = definitionField
  }

  /// Omit the selection for the first definition, or pass an explicit selection in display order.
  public func draft(
    for entry: LookupEntry, selecting selection: [Definition]? = nil,
    deck: String, noteType: String
  ) -> NoteDraft {
    let definitions = selection ?? Array(entry.definitions.prefix(1))
    return NoteDraft(
      deck: deck, noteType: noteType,
      fields: [
        expressionField: escape(entry.word.expression),
        readingField: escape(entry.word.reading),
        definitionField: definitions.map(\.html).joined(separator: "<br>"),
      ])
  }

  private func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
  }
}
