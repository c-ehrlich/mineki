import CryptoKit
import Dictionaries
import MinekiCore
import SwiftUI

/// A line is scoped to its source. Two dictionaries can use identical wording.
struct MeaningLine: Hashable, Codable {
  let source: String
  let word: String
  let reading: String?
  let text: String
  var entryID: Data?

  static func saved(_ text: String) -> Self {
    Self(source: "", word: "", reading: nil, text: text)
  }
}

struct DefinitionChoices: Equatable {
  var groups: [[MeaningLine]] = []
  // Keep the contextual ranking from a sentence until the dictionary list changes.
  var sentenceRevision: Int?
  var preserveSelection = false
  private(set) var selection: [MeaningLine]?
  var checked: [MeaningLine] { selection ?? [] }

  init(saved: [MeaningLine]? = nil) {
    selection = saved
    preserveSelection = saved != nil
  }

  init(entries: [LookupEntry], previous: [MeaningLine]? = nil) {
    groups = entries.flatMap { entry in
      entry.definitionGroups.map { group in
        // The same line can occur in two entries in one dictionary. A stable
        // identifier keeps them independent when context changes their order.
        let body = group.map(\.html).joined(separator: "\n")
        let id = Data(SHA256.hash(data: Data(body.utf8)))
        var seen = Set<String>()
        return group.flatMap { definition in
          definition.plainText.split(whereSeparator: \.isNewline).compactMap {
            line -> MeaningLine? in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, seen.insert(text).inserted else { return nil }
            return MeaningLine(
              source: definition.dictionary, word: entry.word.expression,
              reading: entry.word.reading, text: text, entryID: id)
          }
        }
      }
    }
    groups.removeAll { $0.isEmpty }
    guard let previous else {
      selection = groups.first
      return
    }
    preserveSelection = true
    // Older drafts stored text without a source. Match each line once.
    let available = groups.flatMap { $0 }
    selection = previous.map { line in
      guard line.source.isEmpty else { return line }
      return available.first { $0.text == line.text } ?? line
    }
    let present = Set(available)
    for line in checked where !present.contains(line) {
      if let last = groups.last?.first, !present.contains(last),
        last.source == line.source && last.entryID == line.entryID
      {
        groups[groups.count - 1].append(line)
      } else {
        groups.append([line])
      }
    }
  }

  mutating func toggle(_ lines: [MeaningLine]) {
    preserveSelection = true
    var checked = Set(self.checked)
    if lines.allSatisfy(checked.contains) {
      checked.subtract(lines)
    } else {
      checked.formUnion(lines)
    }
    selection = groups.flatMap { $0 }.filter { checked.contains($0) }
  }
}

struct DefinitionSections: View {
  @Binding var choices: DefinitionChoices

  var body: some View {
    ForEach(choices.groups.indices, id: \.self) { index in
      let lines = choices.groups[index]
      if let first = lines.first {
        let selected = lines.allSatisfy { choices.checked.contains($0) }
        Section {
          HStack {
            VStack(alignment: .leading, spacing: 3) {
              Text(sourceName(first.source)).font(.subheadline.weight(.semibold))
              if !first.word.isEmpty {
                Text([first.word, first.reading].compactMap { $0 }.joined(separator: " · "))
                  .font(.subheadline).foregroundStyle(.secondary)
              }
            }
            Spacer()
            if lines.count > 1 {
              Button(selected ? "Clear" : "Select all") { choices.toggle(lines) }
                .buttonStyle(.borderless).font(.subheadline)
                .accessibilityHint("Applies to this entry")
            }
          }
          ForEach(lines, id: \.self) { line in
            let checked = choices.checked.contains(line)
            Button {
              choices.toggle([line])
            } label: {
              HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(checked ? Color.accentColor : Color.secondary)
                  .accessibilityHidden(true)
                Text(line.text).foregroundStyle(.primary)
              }
              .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(checked ? .isSelected : [])
          }
        }
      }
    }
  }

  private func sourceName(_ id: String) -> String {
    if id.isEmpty { return "Saved meanings" }
    return id.hasPrefix("en:") ? String(id.dropFirst(3)) : id
  }
}

extension LocalDictionary {
  /// The old picker chose a first dictionary, or "" for the built-in samples.
  func englishDictionaries(first id: String) throws -> [InstalledDictionary] {
    var items = try installed(for: .english)
    if id.isEmpty {
      for index in items.indices { items[index].enabled = false }
    } else if let index = items.firstIndex(where: { $0.id == id && $0.enabled }),
      let first = items.firstIndex(where: { $0.enabled }), first != index
    {
      items.insert(items.remove(at: index), at: first)
    }
    return items
  }

  func englishProfile(first id: String) throws -> LanguageProfile {
    let items = try englishDictionaries(first: id)
    return LanguageProfile(language: .english, dictionaryIDs: items.filter(\.enabled).map(\.id))
  }
}

/// Dictionary and reading alternatives for the same headword share one picker item.
struct HeadwordResult {
  let word: String
  let ranges: [NSRange]
  let steps: [String]
  var choices: DefinitionChoices

  static func group(_ matches: [LookupMatch], previous: (String) -> [MeaningLine]?) -> [Self] {
    struct Key: Hashable {
      let word: String
      let ranges: [NSRange]
    }
    var order = [Key]()
    var grouped = [Key: [LookupMatch]]()
    for match in matches {
      let key = Key(word: match.entry.word.expression, ranges: match.ranges)
      if grouped[key] == nil { order.append(key) }
      grouped[key, default: []].append(match)
    }
    return order.compactMap { key in
      guard let group = grouped[key], let first = group.first else { return nil }
      return Self(
        word: key.word, ranges: key.ranges, steps: first.steps,
        choices: DefinitionChoices(entries: group.map(\.entry), previous: previous(key.word)))
    }
  }
}
