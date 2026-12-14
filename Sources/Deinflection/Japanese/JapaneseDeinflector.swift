// Swift port of hoshidicts main-mit and Jiten. See Resources/Notices.txt for modifications and licenses.
import Foundation

/// An offline candidate generator. Reuse an instance across lookups and validate its
/// guesses against dictionary spellings and parts of speech before showing results.
public struct JapaneseDeinflector: Deinflector {
  private let rules: [String: [Rule]]
  private let longestSuffix: Int

  public init() throws {
    guard let url = Bundle.module.url(forResource: "Japanese", withExtension: "json") else {
      throw CocoaError(.fileNoSuchFile)
    }
    let groups = try JSONDecoder().decode([RuleGroup].self, from: Data(contentsOf: url))
    let expanded = try groups.flatMap { try $0.expand() }
    rules = Dictionary(grouping: expanded, by: \.suffix)
    longestSuffix = rules.keys.map(\.count).max() ?? 0
  }

  private struct State: Hashable {
    let text: String
    let tag: String?
  }

  /// The exact input comes first. Breadth-first traversal keeps one shortest rule path
  /// per spelling and tag. Different tags can legitimately lead to different next rules.
  public func candidates(for text: String) -> [DeinflectionCandidate] {
    guard !text.isEmpty else { return [] }
    var seen: Set<State> = [State(text: text, tag: nil)]
    var queue = [DeinflectionCandidate(text: text)]
    var cursor = 0
    let length = text.count
    // Bound pathological chains in user input. Jiten also limits growth and depth.
    search: while cursor < queue.count {
      let form = queue[cursor]
      cursor += 1
      let count = form.text.count
      guard count <= length + 10, form.steps.count <= length + 6 else { continue }

      // Empty suffixes are significant, e.g. restoring る after stripping ました.
      for size in 0...min(longestSuffix, count) {
        guard let matching = rules[String(form.text.suffix(size))] else { continue }
        let prefix = form.text.dropLast(size)
        for rule in matching where rule.applies(to: form, prefix: prefix) {
          let word = String(prefix) + rule.replacement
          guard !word.isEmpty, word != text,
            seen.insert(State(text: word, tag: rule.outputTag)).inserted
          else { continue }
          var steps = form.steps
          if !rule.detail.isEmpty { steps.append(rule.detail) }
          queue.append(.init(text: word, tag: rule.outputTag, steps: steps))
          if queue.count == 1024 { break search }
        }
      }
    }
    return queue.filter { candidate in
      guard let tag = candidate.tag else { return true }
      return !tag.hasPrefix("stem-") && tag != "topic-condition" && tag != "uninflectable"
    }
  }
}

private struct Rule {
  let suffix: String
  let replacement: String
  let inputTag: String
  let outputTag: String
  let detail: String
  let mode: RuleGroup.Mode
  let context: RuleGroup.Context?

  func applies(to form: DeinflectionCandidate, prefix: Substring) -> Bool {
    if let tag = form.tag {
      guard tag == inputTag else { return false }
    } else if detail.isEmpty {
      return false
    }

    switch mode {
    case .standard: return true
    case .onlyFinal: return form.tag == nil
    case .neverFinal: return form.tag != nil
    case .rewrite: return prefix.isEmpty
    case .context:
      switch context {
      case .shortCausative: return prefix.last != "さ"
      case .tryDoing: return prefix.last == "て" || prefix.last == "で"
      // Jiten excludes a lone stem-ren tag. This table always supplies both tags,
      // and an existing form must already match this rule's v1 input tag.
      case .contractedProgressive: return true
      case nil: return false
      }
    }
  }
}

/// The upstream file groups related rules in parallel arrays. A single tag or
/// ending can apply to every replacement in its group.
private struct RuleGroup: Decodable {
  enum Mode: String, Decodable {
    case standard = "stdrule"
    case onlyFinal = "onlyfinalrule"
    case neverFinal = "neverfinalrule"
    case rewrite = "rewriterule"
    case context = "contextrule"
  }

  enum Context: String, Decodable {
    case shortCausative = "saspecial"
    case tryDoing = "temirurule"
    case contractedProgressive = "v1inftrap"
  }

  let type: Mode
  let contextrule: Context?
  let dec_end, con_end, dec_tag, con_tag: [String]
  let detail: String

  func expand() throws -> [Rule] {
    guard !dec_end.isEmpty, !con_end.isEmpty, !dec_tag.isEmpty, !con_tag.isEmpty,
      type != .context || contextrule != nil
    else { throw CocoaError(.fileReadCorruptFile) }

    return dec_end.indices.map { index in
      func value(_ list: [String]) -> String { list[index < list.count ? index : 0] }
      return Rule(
        suffix: value(con_end), replacement: dec_end[index],
        inputTag: value(con_tag), outputTag: value(dec_tag),
        detail: detail, mode: type, context: contextrule)
    }
  }
}
