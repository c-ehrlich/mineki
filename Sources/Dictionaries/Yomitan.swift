import Foundation
import MinekiCore

/// Metadata from a Yomitan archive's `index.json`.
struct YomitanIndex: Sendable {
  let title: String
  let revision: String
  let format: Int
  let sourceLanguage: String?
  let frequencyMode: String?
  let author: String?

  init(data: Data) throws {
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw DictionaryImportError.invalidIndex
    }
    guard let title = object["title"] as? String, !title.isEmpty, title.utf8.count <= 256,
      !title.utf8.contains(0)
    else {
      throw DictionaryImportError.invalidIndex
    }
    let format = (object["format"] as? NSNumber)?.intValue ?? 1
    guard format == 3 else { throw DictionaryImportError.unsupportedFormat(format) }
    self.title = title
    revision = object["revision"] as? String ?? ""
    self.format = format
    sourceLanguage = object["sourceLanguage"] as? String
    frequencyMode = object["frequencyMode"] as? String
    author = object["author"] as? String
  }
}

/// One row of a `term_bank_*.json` file. Yomitan may append fields in later
/// format revisions, so only the documented prefix is required.
struct YomitanTerm: Sendable {
  let expression: String
  let reading: String
  let definitionTags: String
  let rules: String
  let score: Int
  /// The glossary array, serialized once for storage.
  let glossary: String
  let sequence: Int
  let termTags: String

  init?(row: Any) {
    guard let fields = row as? [Any], fields.count >= 6,
      let expression = fields[0] as? String, !expression.isEmpty
    else { return nil }
    let glossaryValue: [Any]
    if let array = fields[5] as? [Any] {
      glossaryValue = array
    } else if let text = fields[5] as? String {
      glossaryValue = [text]
    } else {
      return nil
    }
    guard let glossaryData = try? JSONSerialization.data(withJSONObject: glossaryValue),
      let glossaryJSON = String(data: glossaryData, encoding: .utf8)
    else { return nil }
    self.expression = expression
    reading = (fields[1] as? String) ?? ""
    definitionTags = (fields[2] as? String) ?? ""
    rules = (fields[3] as? String) ?? ""
    score = (fields[4] as? NSNumber)?.intValue ?? 0
    self.glossary = glossaryJSON
    sequence = (fields[6] as? NSNumber)?.intValue ?? 0
    termTags = (fields[7] as? String) ?? ""
  }

  var partOfSpeechTags: Set<String> {
    Set(definitionTags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
  }
}

/// One row of a `term_meta_bank_*.json` file. Frequency dictionaries store
/// only these rows, so they have no term bank of their own.
struct YomitanFrequency: Sendable {
  let term: String
  let reading: String
  let value: Double
  let display: String

  init?(row: Any) {
    guard let fields = row as? [Any], fields.count >= 3,
      let term = fields[0] as? String, !term.isEmpty,
      let mode = fields[1] as? String, mode == "freq" || mode == "pitch"
    else { return nil }
    let data = fields[2]
    var reading = ""
    var value: Double?
    var display = ""
    if let dictionary = data as? [String: Any] {
      reading = (dictionary["reading"] as? String) ?? ""
      if mode == "pitch" {
        if let pitches = dictionary["pitches"] as? [[String: Any]], !pitches.isEmpty {
          value = pitches.compactMap { ($0["position"] as? NSNumber)?.doubleValue }.first
          display =
            pitches.compactMap { ($0["position"] as? NSNumber).map { "[\($0.intValue)]" } }
            .joined(separator: " ")
        }
      } else {
        value = Self.number(dictionary["value"] ?? dictionary["frequency"])
        if let text = dictionary["displayValue"] as? String {
          display = text
        } else if let other = dictionary["display"] as? String {
          display = other
        }
      }
    } else {
      value = Self.number(data)
    }
    guard let value else { return nil }
    self.term = term
    self.reading = reading
    self.value = value
    self.display = display
  }

  private static func number(_ raw: Any?) -> Double? {
    switch raw {
    case let number as NSNumber: number.doubleValue
    case let string as String: Double(string.replacingOccurrences(of: ",", with: ""))
    default: nil
    }
  }
}

public enum DictionaryImportError: LocalizedError, Equatable, Sendable {
  case invalidIndex
  case unsupportedFormat(Int)
  case noTermBanks
  case missingIndex
  case unrecognizedLanguage
  case database(String)

  public var errorDescription: String? {
    switch self {
    case .invalidIndex:
      "The archive's index.json is not a valid Yomitan dictionary index."
    case .unsupportedFormat(let format):
      "Yomitan dictionary format \(format) is not supported. Import a format 3 archive."
    case .noTermBanks:
      "The archive contains no term banks."
    case .missingIndex:
      "The archive has no index.json. Choose a Yomitan dictionary zip."
    case .unrecognizedLanguage:
      "Mineki could not tell which language this dictionary contains."
    case .database(let message):
      "Could not store the dictionary. \(message)"
    }
  }
}
