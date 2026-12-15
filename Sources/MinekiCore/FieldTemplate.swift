import Foundation

/// Only the template is parsed. Inserted definitions, sentences and filenames are data.
public struct FieldTemplate: Codable, Equatable, Sendable {
  public enum Token: String, CaseIterable, Codable, Sendable {
    case word, definition, sentence, translation, photo
    case wordAudio = "word_audio"
    case sentenceAudio = "sentence_audio"
    case reading

    public var marker: String { "{{ \(rawValue) }}" }
  }

  public enum Failure: LocalizedError, Equatable {
    case syntax(String)
    case unknown(String, String)
    case emptyFirstField(String)

    public var errorDescription: String? {
      switch self {
      case .syntax(let field): "Check the {{ and }} pairs in \(field)."
      case .unknown(let field, let key): "Unknown placeholder “\(key)” in \(field)."
      case .emptyFirstField(let field): "Anki needs a value in \(field), the first field."
      }
    }
  }

  private enum Part: Codable, Equatable, Sendable {
    case html(String)
    case token(Token)
  }

  private var lines: [[Part]]

  public init(_ source: String, field: String) throws {
    lines = try source.split(whereSeparator: \.isNewline).map { line in
      var rest = line[...]
      var parts: [Part] = []
      while !rest.isEmpty {
        let open = rest.range(of: "{{")
        let prefix = rest[..<(open?.lowerBound ?? rest.endIndex)]
        guard !prefix.contains("}}") else { throw Failure.syntax(field) }
        if !prefix.isEmpty { parts.append(.html(Self.escape(String(prefix)))) }
        guard let open else { break }
        rest = rest[open.upperBound...]
        guard let close = rest.range(of: "}}") else { throw Failure.syntax(field) }
        let key = rest[..<close.lowerBound].trimmingCharacters(in: .whitespaces)
        guard let token = Token(rawValue: key) else { throw Failure.unknown(field, key) }
        parts.append(.token(token))
        rest = rest[close.upperBound...]
      }
      return parts
    }
  }

  /// The placeholder when the source is exactly one, like `{{ word_audio }}`.
  /// Settings shows these as a plain field mapping instead of a template.
  public static func mapping(_ source: String) -> Token? {
    guard
      let template = try? FieldTemplate(
        source.trimmingCharacters(in: .whitespacesAndNewlines), field: ""),
      template.lines.count == 1, template.lines[0].count == 1,
      case .token(let token) = template.lines[0][0]
    else { return nil }
    return token
  }

  public func contains(_ token: Token) -> Bool {
    lines.contains { $0.contains(.token(token)) }
  }

  /// Freeze captured HTML while leaving only media slots for delivery.
  public func filling(_ values: [Token: String]) -> Self {
    var result = self
    result.lines = lines.map { line in
      line.map { part in
        guard case .token(let token) = part, let value = values[token] else { return part }
        return .html(value)
      }
    }
    return result
  }

  public func render(_ values: [Token: String] = [:]) -> String {
    lines.map { line in
      line.map { part in
        switch part {
        case .html(let text): text
        case .token(let token): values[token] ?? ""
        }
      }.joined().trimmingCharacters(in: .whitespaces)
    }.filter { !$0.isEmpty }.joined(separator: "<br>")
  }

  public static func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
  }
}
