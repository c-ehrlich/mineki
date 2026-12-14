/// One record from a direct lookup in a UniDic-style Japanese lexicon.
/// Supply the six POS fields in dictionary order, including conjugation
/// type and form. No tokenizer or dictionary data is bundled.
public struct JapaneseHeadword: Sendable, Codable {
  public let dictionaryForm: String
  public let fields: [String]

  public init(dictionaryForm: String, fields: [String]) {
    self.dictionaryForm = dictionaryForm
    self.fields = fields
  }

  private static let godan: [Character: String] = [
    "う": "v5u", "く": "v5k", "ぐ": "v5g", "す": "v5s", "つ": "v5t",
    "ぬ": "v5n", "ぶ": "v5b", "む": "v5m", "る": "v5r",
  ]

  fileprivate var tags: Set<String> {
    guard fields.count == 6, let last = dictionaryForm.last else { return [] }
    switch fields[0] {
    case "名詞": return fields[2].hasPrefix("サ変") ? ["n", "vs"] : ["n"]
    case "形状詞": return ["adj-na"]
    case "形容詞" where last == "い": return ["adj-i"]
    case "動詞" where fields[5].hasPrefix("終止形"):
      let type = fields[4]
      if (type.hasPrefix("上一段") || type.hasPrefix("下一段")) && last == "る" { return ["v1"] }
      if type.hasPrefix("五段"), let tag = Self.godan[last] { return [tag] }
      if type == "サ行変格" {
        if dictionaryForm.hasSuffix("する") { return ["vs-i"] }
        if dictionaryForm.hasSuffix("ずる") { return ["vz"] }
      }
      if type == "カ行変格" { return ["vk"] }
      // A classical headword can match the input literally, without
      // licensing a modern conjugation.
      if type.hasPrefix("文語") { return ["classical"] }
      return []
    default: return []
    }
  }
}

extension JapaneseEntry {
  /// Build a fallback entry only from exact headwords. In particular, a
  /// dictionary's record for a conjugated surface cannot validate it as
  /// a lemma or return its underlying verb as an unearned match.
  public init?(spelling: String, headwords: [JapaneseHeadword]) {
    var tags: Set<String> = []
    for headword in headwords where headword.dictionaryForm == spelling {
      tags.formUnion(headword.tags)
    }
    guard !tags.isEmpty else { return nil }
    self.init(spelling: spelling, tags: tags)
  }
}
