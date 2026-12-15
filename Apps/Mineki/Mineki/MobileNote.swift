import CryptoKit
import Foundation
import MinekiCore

enum MobileFailure: LocalizedError {
  case route, unavailable
  case missingAudio(String)
  case invalidField(String)
  case interrupted

  var errorDescription: String? {
    switch self {
    case .route:
      "Check the AnkiMobile deck, note type and field names. Use a separate field for each attachment."
    case .unavailable: "Couldn’t open AnkiMobile. Install it on this iPhone and try again."
    case .missingAudio(let word):
      "Word audio for “\(word)” is missing. Sync Word Audio or cancel the request on the card."
    case .invalidField(let field): "Give \(field) its own field in AnkiMobile."
    case .interrupted: "The card changed during preparation. Start the batch again."
    }
  }
}

struct MobileDestination: Codable, Equatable {
  var profile = ""
  var deck = "Default"
  var noteType = "Basic"
  var word = "Front"
  var definition = "Back"
  var reading = ""
  var sentence = ""
  var translation: String?
  var wordAudio = ""
  var sentenceAudio = ""
  var photo = ""
  // Optional first field for a note type that uses a stable ID instead of the word.
  var identity = ""

  var fields: [(FieldTemplate.Token, String)] {
    [
      (.word, word), (.definition, definition), (.reading, reading), (.sentence, sentence),
      (.translation, translation ?? ""), (.wordAudio, wordAudio), (.sentenceAudio, sentenceAudio),
      (.photo, photo),
    ]
  }

  func validate() throws {
    let names = (fields.map(\.1) + [identity]).filter { !$0.isEmpty }
    guard !word.isEmpty, !deck.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !noteType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      names.allSatisfy({ $0 == $0.trimmingCharacters(in: .whitespacesAndNewlines) }),
      Set(names.map { $0.lowercased() }).count == names.count
    else { throw MobileFailure.route }
  }

  init() {}

  init(copying preset: MiningPreset) throws {
    deck = preset.deck
    noteType = preset.noteType
    word = ""
    definition = ""
    var seen = Set<FieldTemplate.Token>()
    for (field, template) in preset.templates where !template.isEmpty {
      guard let token = FieldTemplate.mapping(template), seen.insert(token).inserted else {
        throw MobileFailure.invalidField(field)
      }
      switch token {
      case .word: word = field
      case .definition: definition = field
      case .reading: reading = field
      case .sentence: sentence = field
      case .translation: translation = field
      case .photo: photo = field
      case .wordAudio: wordAudio = field
      case .sentenceAudio: sentenceAudio = field
      }
    }
    try validate()
  }
}

struct MobileNote {
  let id: UUID
  let destination: MobileDestination
  let fields: [String: String]
  let fingerprint: String
  let files: [String: MobileMediaFile]

  static func tag(_ id: UUID) -> String {
    "mineki_" + id.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
  }

  init(card: LocalCard, destination: MobileDestination) throws {
    guard let id = card.mobileID else { throw MobileFailure.route }
    self.id = id
    self.destination = destination
    try destination.validate()
    func text(_ s: String) -> String {
      FieldTemplate.escape(s).split(whereSeparator: \.isNewline).joined(separator: "<br>")
    }
    var files = [String: MobileMediaFile]()
    func media(_ bytes: Data?, _ field: String, _ kind: MobileMediaFile.Kind) -> String {
      guard let bytes, !bytes.isEmpty else { return "" }
      files[field] = MobileMediaFile(kind: kind, data: bytes)
      // Preserve fingerprints from the inline-media spike. Never put this in the URL.
      return "data:\(kind.mime);base64," + bytes.base64EncodedString()
    }
    var mapped = [String: String]()
    var content = [String: String]()
    for (token, name) in destination.fields where !name.isEmpty {
      let value: String
      switch token {
      case .word: value = text(card.word)
      case .definition:
        value = (card.selected + [card.meaning]).filter { !$0.isEmpty }.map(text).joined(
          separator: "<br>")
      case .reading: value = text(card.reading ?? "")
      case .sentence: value = text(card.sentence)
      case .translation: value = text(card.translation ?? "")
      case .photo: value = media(card.photo, name, .jpg)
      case .sentenceAudio: value = media(card.recording, name, .m4a)
      case .wordAudio:
        if card.audioRequest != nil { throw MobileFailure.missingAudio(card.word) }
        value = media(card.wordAudio, name, card.wordAudioFormat == "mp3" ? .mp3 : .m4a)
      }
      if !value.isEmpty {
        if files[name] == nil { mapped[name] = value }
        content[token.rawValue] = value.precomposedStringWithCanonicalMapping
      }
    }
    guard content["word"] != nil else { throw MobileFailure.route }
    // Destination, UUID, timestamps and tags must not make identical content look new.
    content["language"] = card.language
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    fingerprint = SHA256.hash(data: try encoder.encode(content)).map { String(format: "%02x", $0) }
      .joined()
    if !destination.identity.isEmpty { mapped[destination.identity] = fingerprint }
    fields = mapped
    self.files = files
  }

  func url(returningTo callback: URL, mediaRoot: URL?) throws -> URL {
    var items = [
      "deck": destination.deck, "type": destination.noteType,
      "tags": "mineki " + Self.tag(id), "x-success": callback.absoluteString,
    ]
    if !destination.profile.isEmpty { items["profile"] = destination.profile }
    // Only add. A dedicated first ID field lets Anki also reject exact repeats.
    if destination.identity.isEmpty { items["dupes"] = "1" }
    for (field, value) in fields { items["fld" + field] = value }
    for (field, file) in files {
      guard let mediaRoot else { throw MobileFailure.route }
      items["fld" + field] = mediaRoot.appending(path: file.name).absoluteString
    }
    return try Self.url("addnote", items)
  }

  static func url(_ action: String, _ items: [String: String] = [:]) throws -> URL {
    let allowed = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    func escape(_ s: String) throws -> String {
      guard let escaped = s.addingPercentEncoding(withAllowedCharacters: allowed) else {
        throw MobileFailure.route
      }
      return escaped
    }
    let query = try items.sorted { $0.key < $1.key }.map {
      try escape($0.key) + "=" + escape($0.value)
    }.joined(separator: "&")
    guard
      let url = URL(string: "anki://x-callback-url/" + action + (query.isEmpty ? "" : "?" + query))
    else {
      throw MobileFailure.route
    }
    return url
  }
}
