import Foundation

/// Turn a Yomitan glossary (plain strings and structured content) into
/// portable HTML for Anki and readable plain text for the app.
public enum GlossaryRenderer {
  public struct Output: Equatable, Sendable {
    public let html: String
    public let text: String

    public init(html: String, text: String) {
      self.html = html
      self.text = text
    }
  }

  public static func render(_ glossary: [Any]) -> Output {
    var html = ""
    var text = ""
    for item in glossary {
      let rendered = render(item, mode: .html)
      let plain = render(item, mode: .text)
      guard !rendered.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
      if !html.isEmpty { html += "<br>" }
      html += rendered
      if !text.isEmpty { text += "\n" }
      text += plain
    }
    return Output(html: sanitize(html), text: collapse(text))
  }

  // MARK: - Rendering

  private enum Mode { case html, text }

  private static func render(_ value: Any, mode: Mode) -> String {
    switch value {
    case let string as String:
      return mode == .html ? escapeHTML(string) : string
    case let array as [Any]:
      return array.map { render($0, mode: mode) }.joined()
    case let object as [String: Any]:
      return render(object, mode: mode)
    default:
      return ""
    }
  }

  private static func render(_ object: [String: Any], mode: Mode) -> String {
    if let type = object["type"] as? String {
      switch type {
      case "structured-content":
        return render(object["content"] ?? "", mode: mode)
      case "text":
        return render(object["text"] ?? "", mode: mode)
      case "image":
        return mode == .html ? "" : ""
      default:
        return render(object["content"] ?? "", mode: mode)
      }
    }

    guard let tag = object["tag"] as? String else {
      return render(object["content"] ?? "", mode: mode)
    }
    let content = object["content"] ?? ""
    let plain = render(content, mode: .text)

    switch tag.lowercased() {
    case "ruby":
      guard mode == .html else { return renderRubyBase(content) }
      return "<ruby>" + render(content, mode: .html) + "</ruby>"
    case "rt", "rp":
      return mode == .html ? "<" + tag + ">" + render(content, mode: .html) + "</" + tag + ">" : ""
    case "br":
      return mode == .html ? "<br>" : "\n"
    case "img", "image":
      return ""
    case "a":
      guard mode == .html else { return plain }
      let href = safeHref(object["href"] as? String)
      if let href {
        return #"<a href="\#(escapeAttribute(href))">"# + render(content, mode: .html) + "</a>"
      }
      return "<span>" + render(content, mode: .html) + "</span>"
    case "ul", "ol", "table", "thead", "tbody", "tr":
      guard mode == .html else { return block(plain) }
      return "<\(tag.lowercased())>" + render(content, mode: .html) + "</\(tag.lowercased())>"
    case "li", "td", "th", "div", "p":
      guard mode == .html else { return block(plain) }
      return "<\(tag.lowercased())>" + render(content, mode: .html) + "</\(tag.lowercased())>"
    case "span":
      if mode == .text {
        let role = (object["data"] as? [String: Any])?["content"] as? String
        // Adjacent Jitendex tags have no intervening whitespace.
        return role == "part-of-speech-info" ? plain + " " : plain
      }
      var style = safeStyle(object["style"])
      style += dataClass(object["data"])
      let attribute = style.isEmpty ? "" : #" style="\#(escapeAttribute(style))""#
      return "<span\(attribute)>" + render(content, mode: .html) + "</span>"
    default:
      return mode == .html ? "<span>" + render(content, mode: .html) + "</span>" : plain
    }
  }

  private static func renderRubyBase(_ content: Any) -> String {
    // Ruby content is [base, rt, ...]; keep the base for plain text.
    if let parts = content as? [Any], let first = parts.first {
      return render(first, mode: .text)
    }
    return render(content, mode: .text)
  }

  private static func block(_ text: String) -> String {
    text.isEmpty ? "" : "\n" + text
  }

  private static func dataClass(_ value: Any?) -> String {
    guard let dictionary = value as? [String: Any],
      let name = dictionary["class"] as? String,
      name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    else { return "" }
    return " font-size: 90%;"
  }

  private static func safeHref(_ value: String?) -> String? {
    guard let value, let scheme = value.split(separator: ":").first?.lowercased(),
      scheme == "http" || scheme == "https"
    else { return nil }
    return value
  }

  private static func safeStyle(_ value: Any?) -> String {
    guard let dictionary = value as? [String: Any] else { return "" }
    var rules: [String] = []
    for (key, raw) in dictionary {
      guard let string = cssValue(raw) else { continue }
      switch key.lowercased() {
      case "fontsize": rules.append("font-size: \(string)")
      case "fontweight": rules.append("font-weight: \(string)")
      case "fontstyle": rules.append("font-style: \(string)")
      case "verticalalign": rules.append("vertical-align: \(string)")
      case "textdecoration": rules.append("text-decoration: \(string)")
      case "color": rules.append("color: \(string)")
      case "margin", "padding", "textalign":
        rules.append("\(key.lowercased()): \(string)")
      default: continue
      }
    }
    return rules.joined(separator: "; ")
  }

  private static func cssValue(_ raw: Any) -> String? {
    let value: String
    if let number = raw as? NSNumber {
      value = "\(number.doubleValue)em"
    } else if let string = raw as? String {
      value = string
    } else {
      return nil
    }
    let allowed = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789%.-# ")
    guard !value.isEmpty, value.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
    return value
  }

  // MARK: - Sanitizing

  private static let allowedTags: Set<String> = [
    "a", "b", "br", "div", "em", "i", "li", "ol", "p", "rp", "rt", "ruby", "span", "strong",
    "sub", "sup", "table", "tbody", "td", "th", "thead", "tr", "ul",
  ]

  /// Rendering only emits attributes this file controls, but sanitizing keeps
  /// a hostile archive from adding tags through unexpected content values.
  static func sanitize(_ html: String) -> String {
    var output = ""
    var index = html.startIndex
    while let opening = html[index...].firstIndex(of: "<") {
      output += html[index..<opening]
      guard let closing = html[opening...].firstIndex(of: ">") else {
        output += html[opening...]
        return output
      }
      let tag = String(html[html.index(after: opening)..<closing])
      let name =
        tag.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        .split(separator: " ").first.map(String.init)?.lowercased() ?? ""
      if allowedTags.contains(name) {
        let repaired = repair(tag)
        output += "<" + repaired + ">"
      }
      index = html.index(after: closing)
    }
    output += html[index...]
    return output
  }

  private static func repair(_ tag: String) -> String {
    if tag.hasPrefix("/") {
      let name = tag.dropFirst().trimmingCharacters(in: .whitespaces).lowercased()
      return "/" + name
    }
    let parts = tag.split(separator: " ", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { return parts[0].lowercased() }
    let name = parts[0].lowercased()
    let attributes: String
    if name == "a", let href = attribute("href", in: parts[1]) {
      attributes = #" href="\#(escapeAttribute(href))""#
    } else if let style = attribute("style", in: parts[1]) {
      attributes = #" style="\#(escapeAttribute(style))""#
    } else {
      attributes = ""
    }
    return name + attributes
  }

  private static func attribute(_ name: String, in tag: String) -> String? {
    guard let range = tag.range(of: name + "=\"") else { return nil }
    let value = tag[range.upperBound...]
    guard let end = value.firstIndex(of: "\"") else { return nil }
    return String(value[..<end])
  }

  private static func escapeHTML(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\n", with: "<br>")
  }

  private static func escapeAttribute(_ value: String) -> String {
    escapeHTML(value).replacingOccurrences(of: "\"", with: "&quot;")
  }

  private static func collapse(_ text: String) -> String {
    var lines: [String] = []
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty {
        // Keep one blank line between blocks so senses stay readable.
        if lines.last?.isEmpty == false { lines.append("") }
      } else {
        lines.append(trimmed)
      }
    }
    while lines.last?.isEmpty == true { lines.removeLast() }
    return lines.joined(separator: "\n")
  }
}
