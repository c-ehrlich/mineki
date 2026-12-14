import Foundation
import MinekiCore
import ZIPFoundation

struct YomitanArchive {
  private let zip: Archive
  let title: String

  init(url: URL, language: LanguageTag) throws {
    let archive = try Archive(url: url, accessMode: .read)
    guard let index = archive["index.json"], index.type == .file,
      index.uncompressedSize <= 1_048_576
    else { throw DictionaryError.invalidArchive }
    var data = Data()
    let crc = try archive.extract(index) { chunk in
      guard data.count + chunk.count <= 1_048_576 else { throw DictionaryError.oversizedArchive }
      data.append(chunk)
    }
    guard crc == index.checksum,
      let info = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      info["format"] as? Int == 3, let name = info["title"] as? String,
      !name.isEmpty, name.utf8.count <= 256
    else { throw DictionaryError.invalidArchive }
    if let source = info["sourceLanguage"] as? String, !source.isEmpty,
      LanguageTag(rawValue: source).primary != language.primary
    {
      throw DictionaryError.wrongLanguage
    }
    zip = archive
    title = name
  }

  func read(_ consume: (Term) throws -> Void) throws {
    var remaining = 4_294_967_296 as UInt64
    var found = false
    var banks = Set<String>()
    for entry in zip where entry.path.hasPrefix("term_bank_") && entry.path.hasSuffix(".json") {
      guard banks.insert(entry.path).inserted, entry.type == .file,
        Int(entry.path.dropFirst(10).dropLast(5)) != nil
      else { throw DictionaryError.invalidArchive }
      guard entry.uncompressedSize <= remaining else { throw DictionaryError.oversizedArchive }
      var stream = BankStream()
      let crc = try zip.extract(entry, bufferSize: 65536) { chunk in
        try Task.checkCancellation()
        guard chunk.count <= remaining else { throw DictionaryError.oversizedArchive }
        remaining -= UInt64(chunk.count)
        try stream.push(chunk) { data in
          try withPool {
            try Self.parse(data) { term in
              if term.target.isEmpty { found = true }
              try consume(term)
            }
          }
        }
      }
      guard crc == entry.checksum, stream.finished else { throw DictionaryError.invalidArchive }
    }
    guard found else { throw DictionaryError.invalidArchive }
  }

  private static func parse(_ data: Data, consume: (Term) throws -> Void) throws {
    guard let row = try JSONSerialization.jsonObject(with: data) as? [Any], row.count == 8,
      let word = row[0] as? String, !word.isEmpty, let reading = row[1] as? String,
      let rules = row[3] as? String, let glossary = row[5] as? [Any]
    else { throw DictionaryError.invalidArchive }
    let tags = [rules, row[2] as? String ?? "", row[7] as? String ?? ""].joined(separator: " ")
    var senses = [String]()
    for element in glossary {
      if let link = element as? [Any] {
        guard link.count == 2, let target = link[0] as? String, !target.isEmpty,
          let labels = link[1] as? [String]
        else { throw DictionaryError.invalidArchive }
        try consume(
          Term(
            spelling: word, reading: reading, tags: tags, target: target,
            body: labels.joined(separator: " ")))
      } else {
        let text = plainText(element)
        senses += text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
          .filter { !$0.isEmpty }
      }
    }
    if !senses.isEmpty {
      try consume(
        Term(
          spelling: word, reading: reading, tags: tags, target: "",
          body: senses.joined(separator: "\n")))
    }
  }

  /// Keep textual senses, discard markup, URLs and WTY's ancillary sections.
  private static func plainText(_ value: Any, depth: Int = 0) -> String {
    guard depth < 64 else { return "" }
    if let text = value as? String { return text }
    if let children = value as? [Any] {
      return children.map { plainText($0, depth: depth + 1) }.joined()
    }
    guard let node = value as? [String: Any] else { return "" }
    let tag = node["tag"] as? String
    if tag == "br" { return "\n" }
    let role = (node["data"] as? [String: Any])?["content"] as? String
    if role == "preamble" || role == "backlink" || role == "extra-info"
      || role?.hasPrefix("details-entry-") == true
    {
      return ""
    }
    guard let content = node["content"] else { return "" }
    let text = plainText(content, depth: depth + 1)
    if role == "tags" { return text }
    if role == "tag" { return "(\(text)) " }
    return tag == "li" || tag == "div" ? text + "\n" : text
  }
}

private func withPool(_ work: () throws -> Void) rethrows {
  #if canImport(ObjectiveC)
    try autoreleasepool(invoking: work)
  #else
    try work()
  #endif
}

/// Frame one JSON row at a time, including escaped quotes and arrays split across ZIP chunks.
/// JSONSerialization handles decoding and validation of each complete row.
struct BankStream {
  private enum State { case start, first, next, row, separator, done }
  private var state = State.start
  private var depth = 0
  private var quoted = false
  private var escaped = false
  private var buffer = Data()
  var finished: Bool { state == .done }

  mutating func push(_ data: Data, emit: (Data) throws -> Void) throws {
    try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
      var start = 0
      for index in bytes.indices {
        let byte = bytes[index]
        if state == .row {
          if escaped {
            escaped = false
          } else if quoted && byte == 92 {
            escaped = true
          } else if byte == 34 {
            quoted.toggle()
          } else if !quoted && byte == 91 {
            depth += 1
          } else if !quoted && byte == 93 {
            depth -= 1
            if depth == 0 {
              buffer.append(contentsOf: bytes[start...index])
              guard buffer.count <= 8_388_608 else { throw DictionaryError.oversizedArchive }
              try emit(buffer)
              buffer.removeAll(keepingCapacity: true)
              state = .separator
            }
          }
        } else if byte != 32 && byte != 9 && byte != 10 && byte != 13 {
          switch (state, byte) {
          case (.start, 91): state = .first
          case (.first, 91), (.next, 91):
            start = index
            depth = 1
            state = .row
          case (.separator, 44): state = .next
          case (.separator, 93), (.first, 93): state = .done
          default: throw DictionaryError.invalidArchive
          }
        }
      }
      if state == .row {
        buffer.append(contentsOf: bytes[start...])
        guard buffer.count < 8_388_608 else { throw DictionaryError.oversizedArchive }
      }
    }
  }
}
