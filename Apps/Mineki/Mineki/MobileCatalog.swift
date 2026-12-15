import Foundation
import UIKit

/// A snapshot of the open AnkiMobile profile. Never used to rewrite saved destinations.
struct MobileCatalog: Codable, Equatable {
  let profile: String
  let decks: [String]
  let noteTypes: [String: [String]]

  // infoForAdding documents the pasteboard type but not the schema. Accept name lists
  // as well as named records and name -> field list dictionaries. Preserve field order.
  init?(response: Data) {
    typealias Object = [String: Any]
    guard let root = try? JSONSerialization.jsonObject(with: response) as? Object else {
      return nil
    }

    func name(_ item: Any) -> String? {
      let value = item as? String ?? (item as? Object)?["name"] as? String
      return value?.isEmpty == false ? value : nil
    }
    func names(_ items: Any?) -> [String] {
      var seen = Set<String>()
      return (items as? [Any] ?? []).compactMap(name).filter { seen.insert($0).inserted }
    }
    func fields(_ item: Any) -> [String] {
      guard let record = item as? Object else { return names(item) }
      return names(record["fields"] ?? record["fieldNames"] ?? record["flds"])
    }

    profile = (root["profile"] ?? root["profileName"]) as? String ?? ""
    let deckList = root["decks"] ?? root["deckNames"]
    var deckNames = names(deckList)
    if let map = deckList as? Object {
      deckNames = map.map { key, value in
        Int64(key) == nil ? key : name(value) ?? ""
      }.filter { !$0.isEmpty }
    }
    decks = Array(Set(deckNames)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    let types = ["notetypes", "noteTypes", "models", "noteTypeNames", "notetypeNames"]
      .compactMap { root[$0] }.first
    var result = [String: [String]]()
    if let map = types as? Object {
      for (key, value) in map {
        let title = (value as? Object).flatMap(name) ?? key
        if !title.isEmpty { result[title] = fields(value) }
      }
    } else if let list = types as? [Any] {
      for item in list {
        if let title = name(item) {
          result[title] = fields(item)
        } else if let pair = item as? [Any], pair.count == 2, let title = name(pair[0]) {
          result[title] = fields(pair[1])
        }
      }
    }
    if let byType = root["fields"] as? Object {
      for (title, value) in byType where !title.isEmpty { result[title] = fields(value) }
    }
    guard !decks.isEmpty || !result.isEmpty else { return nil }
    noteTypes = result
  }

  #if DEBUG
    // Show only known schema keys and container kinds if a real device returns an
    // unexpected format. Deck, profile, note type and field names stay private.
    static func formatSummary(_ data: Data) -> String {
      let known = Set([
        "profile", "profileName", "decks", "deckNames", "noteTypes", "notetypes",
        "noteTypeNames", "notetypeNames", "models", "name", "fields", "fieldNames", "flds",
      ])
      func shape(_ value: Any, depth: Int) -> String {
        guard depth < 4 else { return "…" }
        if let list = value as? [Any] {
          return "[" + (list.first.map { shape($0, depth: depth + 1) } ?? "") + "]"
        }
        if let map = value as? [String: Any] {
          var parts = map.keys.filter { known.contains($0) }.sorted().map {
            $0 + " " + shape(map[$0]!, depth: depth + 1)
          }
          if let other = map.first(where: { !known.contains($0.key) }) {
            parts.append("key " + shape(other.value, depth: depth + 1))
          }
          return "{" + parts.joined(separator: ", ") + "}"
        }
        return value is String ? "text" : "value"
      }
      guard let json = try? JSONSerialization.jsonObject(with: data) else { return "Invalid JSON" }
      return shape(json, depth: 0)
    }
  #endif

  func matches(_ destination: MobileDestination) -> Bool {
    destination.profile.isEmpty || destination.profile == profile
  }
}

@MainActor
struct MobileClipboard {
  var revision: () -> Int = { UIPasteboard.general.changeCount }
  var take: () -> Data? = {
    let board = UIPasteboard.general
    let revision = board.changeCount
    let type = "net.ankimobile.json"
    guard let data = board.data(forPasteboardType: type), board.changeCount == revision else {
      return nil
    }
    board.setData(Data(), forPasteboardType: type)
    return data
  }
}

extension MobileDestination {
  mutating func selectNoteType(_ name: String, in catalog: MobileCatalog?) {
    guard name != noteType else { return }
    noteType = name
    guard let choices = catalog?.noteTypes[name], !choices.isEmpty else { return }
    // Only suggest common text fields. Attachments and a dedicated ID are opt-in.
    func match(_ candidates: String...) -> String {
      for candidate in candidates {
        if let field = choices.first(where: { $0.caseInsensitiveCompare(candidate) == .orderedSame }
        ) {
          return field
        }
      }
      return ""
    }
    word = match("Word", "Expression", "Term", "Front")
    definition = match("Definition", "Meaning", "Back")
    reading = match("Reading")
    sentence = match("Sentence", "Example Sentence")
    translation = nil
    wordAudio = ""
    sentenceAudio = ""
    photo = ""
    identity = ""
  }
}
