import Foundation
import MinekiCore
import MinekiDeinflection

public enum DictionaryKind: String, Codable, Sendable {
  case terms
  case frequency
  case pitch

  public var label: String {
    switch self {
    case .terms: "Definitions"
    case .frequency: "Frequency"
    case .pitch: "Pitch accent"
    }
  }
}

public struct ImportedDictionary: Identifiable, Equatable, Sendable {
  public let id: String
  public let title: String
  public let revision: String
  public let language: LanguageTag
  public let kind: DictionaryKind
  public let termCount: Int
  public let importedAt: Date
  public let archiveName: String

  public init(
    id: String, title: String, revision: String, language: LanguageTag, kind: DictionaryKind,
    termCount: Int, importedAt: Date, archiveName: String
  ) {
    self.id = id
    self.title = title
    self.revision = revision
    self.language = language
    self.kind = kind
    self.termCount = termCount
    self.importedAt = importedAt
    self.archiveName = archiveName
  }
}

/// Owns imported Yomitan dictionaries on disk and answers lookups from the
/// ones a profile enables, in priority order.
public actor DictionaryStore {
  public nonisolated let directory: URL
  private var databases: [String: DictionaryDatabase] = [:]
  private var metadata: [ImportedDictionary] = []
  private var scanned = false
  private var japanese: JapaneseDeinflector?

  public init(directory: URL) throws {
    self.directory = directory
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true)
  }

  public static func defaultDirectory() throws -> URL {
    let base = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return base.appending(path: "Dictionaries", directoryHint: .isDirectory)
  }

  // MARK: - Inventory

  public func installed() throws -> [ImportedDictionary] {
    if scanned { return metadata }
    let urls = try dictionaryURLs()
    metadata = urls.compactMap { try? DictionaryDatabase.readMeta(at: $0) }
      .sorted {
        $0.language.rawValue == $1.language.rawValue
          ? $0.title.localizedStandardCompare($1.title) == .orderedAscending
          : $0.language.rawValue < $1.language.rawValue
      }
    scanned = true
    return metadata
  }

  public func remove(_ id: String) throws {
    guard try installed().contains(where: { $0.id == id }) else {
      throw DictionaryError.catalogChanged
    }
    databases[id] = nil
    let url = directory.appending(path: id).appendingPathExtension("sqlite")
    if FileManager.default.fileExists(atPath: url.path) {
      try FileManager.default.removeItem(at: url)
    }
    metadata.removeAll { $0.id == id }
  }

  private func dictionaryURLs() throws -> [URL] {
    guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
    return try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil
    ).filter { $0.pathExtension == "sqlite" && !$0.lastPathComponent.hasPrefix(".") }
  }

  // MARK: - Import

  /// Serialize imports with inventory changes and cached lookups on the store actor.
  public func importArchive(
    at url: URL, language: LanguageTag? = nil, archiveName: String? = nil,
    progress: (@Sendable (Double) -> Void)? = nil
  ) throws -> ImportedDictionary {
    let existing = try installed()
    let archiveName = archiveName ?? url.lastPathComponent
    let archive = try ZipArchive(url: url)
    guard let indexEntry = archive.entries.first(where: { $0.name.lowercased() == "index.json" })
    else {
      throw DictionaryImportError.missingIndex
    }
    let index = try YomitanIndex(data: try archive.data(for: indexEntry))
    func isBank(_ name: String, _ marker: String) -> Bool {
      let lower = name.lowercased()
      return lower.hasPrefix(marker) && lower.hasSuffix(".json")
        && !lower.contains("__macosx/") && !lower.hasPrefix("._")
    }
    let termBanks = archive.entries
      .filter { isBank($0.name, "term_bank_") }
      .sorted { Self.bankNumber($0.name) < Self.bankNumber($1.name) }
    let metaBanks = archive.entries
      .filter { isBank($0.name, "term_meta_bank_") }
      .sorted { Self.bankNumber($0.name) < Self.bankNumber($1.name) }
    guard !termBanks.isEmpty || !metaBanks.isEmpty else {
      throw DictionaryImportError.noTermBanks
    }

    if let declared = index.sourceLanguage, !declared.isEmpty, let language,
      LanguageTag(rawValue: declared).primary != language.primary
    {
      throw DictionaryError.wrongLanguage
    }
    let resolvedLanguage =
      language
      ?? Self.inferLanguage(
        archive: archive, index: index, banks: termBanks + metaBanks)
    let kind: DictionaryKind
    if termBanks.isEmpty, let first = metaBanks.first,
      let rows = try JSONSerialization.jsonObject(with: archive.data(for: first)) as? [[Any]],
      let row = rows.first, row.count >= 2, let mode = row[1] as? String, mode == "pitch"
    {
      kind = .pitch
    } else if archiveName.lowercased().contains("pitch")
      || index.title.lowercased().contains("pitch")
    {
      kind = .pitch
    } else if index.frequencyMode != nil || termBanks.isEmpty {
      kind = .frequency
    } else {
      kind = .terms
    }

    let id =
      existing.first { $0.title == index.title && $0.language == resolvedLanguage }?.id
      ?? DictionaryDatabase.dictionaryID(for: index, language: resolvedLanguage)
    let finalURL = directory.appending(path: id).appendingPathExtension("sqlite")
    // A process killed during a large import must not leave a partial database
    // in Application Support. Stage on the same volume for atomic replacement.
    let staging = try FileManager.default.url(
      for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: directory, create: true)
    defer { try? FileManager.default.removeItem(at: staging) }
    let temporaryURL = staging.appending(path: "import.sqlite")
    let dictionary = try DictionaryDatabase.create(
      at: temporaryURL, id: id, index: index, archive: archive, language: resolvedLanguage,
      kind: kind,
      termBanks: termBanks, metaBanks: metaBanks, archiveName: archiveName,
      progress: progress)
    try Task.checkCancellation()
    databases[id] = nil
    if FileManager.default.fileExists(atPath: finalURL.path) {
      _ = try FileManager.default.replaceItemAt(finalURL, withItemAt: temporaryURL)
    } else {
      try FileManager.default.moveItem(at: temporaryURL, to: finalURL)
    }
    metadata.removeAll { $0.id == id }
    metadata.append(dictionary)
    return dictionary
  }

  private nonisolated static func bankNumber(_ name: String) -> Int {
    let base = (name as NSString).lastPathComponent
    let digits = base.compactMap { $0.isNumber ? $0 : nil }
    return Int(String(digits)) ?? 0
  }

  /// Yomitan archives rarely declare sourceLanguage, so sample the scripts in
  /// the headwords and readings instead.
  nonisolated static func inferLanguage(
    archive: ZipArchive, index: YomitanIndex, banks: [ZipArchive.Entry]
  ) -> LanguageTag {
    if let declared = index.sourceLanguage {
      let tag = LanguageTag(rawValue: declared)
      if let language = scriptLanguage(tag) { return language }
    }
    var thai = 0
    var kana = 0
    var han = 0
    var latin = 0
    var sampled = 0
    for bank in banks.prefix(2) {
      guard let data = try? archive.data(for: bank),
        let rows = (try? JSONSerialization.jsonObject(with: data)) as? [Any]
      else { continue }
      for row in rows.prefix(2000) {
        guard let fields = row as? [Any], fields.count >= 2, let expression = fields[0] as? String
        else { continue }
        sampled += 1
        for scalar in (expression + " " + ((fields[1] as? String) ?? "")).unicodeScalars {
          switch scalar.value {
          case 0x0E00...0x0E7F: thai += 1
          case 0x3040...0x30FF, 0x31F0...0x31FF: kana += 1
          case 0x3400...0x4DBF, 0x4E00...0x9FFF: han += 1
          case 0x0041...0x005A, 0x0061...0x007A: latin += 1
          default: break
          }
        }
        if sampled >= 2000 { break }
      }
      if sampled >= 2000 { break }
    }
    if thai > 0 && thai >= kana { return .thai }
    if kana > 0 || han > latin { return .japanese }
    if latin > 0 { return .english }
    return .english
  }

  private nonisolated static func scriptLanguage(_ tag: LanguageTag) -> LanguageTag? {
    switch tag.rawValue.lowercased().prefix(2) {
    case "th": .thai
    case "ja": .japanese
    case "en": .english
    default: nil
    }
  }
}

// MARK: - Lookup

extension DictionaryStore: DictionaryLookup {
  public func lookup(_ text: String, in profile: LanguageProfile) async throws -> [LookupEntry] {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !profile.dictionaryIDs.isEmpty else { return [] }
    let enabled = try enabledDictionaries(for: profile.dictionaryIDs)
      .filter { $0.0.language == profile.language && $0.0.kind != .pitch }
    guard !enabled.isEmpty else { return [] }
    switch profile.language {
    case .japanese:
      return try japaneseLookup(trimmed, in: profile, dictionaries: enabled)
    default:
      return try directLookup(trimmed, in: profile, dictionaries: enabled)
    }
  }

  /// Headwords for a sentence index, merged across the requested dictionaries.
  public func headwords(for language: LanguageTag, dictionaryIDs: [String]) throws -> [String] {
    let enabled = try enabledDictionaries(for: dictionaryIDs)
    var words = Set<String>()
    for (dictionary, database) in enabled
    where dictionary.language == language && dictionary.kind == .terms {
      words.formUnion(try database.distinctExpressions())
    }
    return words.sorted { $0.count == $1.count ? $0 < $1 : $0.count < $1.count }
  }

  private func enabledDictionaries(
    for ids: [String]
  ) throws -> [(ImportedDictionary, DictionaryDatabase)] {
    let available = try installed()
    var result: [(ImportedDictionary, DictionaryDatabase)] = []
    for id in ids {
      guard let dictionary = available.first(where: { $0.id == id }) else { continue }
      let database: DictionaryDatabase
      if let cached = databases[id] {
        database = cached
      } else {
        let url = directory.appending(path: id).appendingPathExtension("sqlite")
        guard FileManager.default.fileExists(atPath: url.path) else { continue }
        database = try DictionaryDatabase(url: url, readOnly: true)
        databases[id] = database
      }
      result.append((dictionary, database))
    }
    return result
  }

  private func japaneseLookup(
    _ text: String, in profile: LanguageProfile,
    dictionaries: [(ImportedDictionary, DictionaryDatabase)]
  ) throws -> [LookupEntry] {
    let deinflector: JapaneseDeinflector
    if let japanese {
      deinflector = japanese
    } else {
      let created = JapaneseDeinflector()
      japanese = created
      deinflector = created
    }
    // A bank without rules accepts every part of speech. Pretend it carries
    // the tags the input can produce so the ranked lookup does not drop it.
    let possibleTags = Set(deinflector.candidates(for: text).compactMap(\.partOfSpeech))
    let deinflectedLemmas = Set(
      deinflector.candidates(for: text).filter { $0.partOfSpeech != nil }.map(\.lemma))

    let ids = dictionaries.filter { $0.0.kind == .terms }.map { $0.0.id }
    let matched = try deinflector.lookup(text) { lemma in
      var tags: Set<String> = []
      var found = false
      for id in ids {
        guard let database = self.databases[id] else { continue }
        for row in try database.lookupRows(expression: lemma, reading: lemma) {
          guard let parsed = ParsedRow(row: row) else { continue }
          found = true
          let rowTags = self.tags(in: parsed.rules)
          if rowTags.isEmpty {
            tags.formUnion(possibleTags)
          } else {
            for tag in rowTags {
              tags.insert(tag)
              // Jitendex and other JMdict banks use a generic "v5" where the
              // deinflector produces "v5r", "v5k" and so on. Accept only
              // close variants, so a generic noun tag cannot match "num".
              guard tag.count >= 2 else { continue }
              for possible in possibleTags where possible.hasPrefix(tag) {
                let remainder = possible.dropFirst(tag.count)
                guard remainder.allSatisfy({ $0 == "-" || $0.isLetter }) else { continue }
                tags.insert(possible)
              }
            }
          }
        }
      }
      guard found else { return nil }
      return JapaneseEntry(spelling: lemma, tags: tags)
    }

    var entries: [(rank: Int, order: Int, entry: LookupEntry)] = []
    var seen = Set<String>()
    for match in matched {
      var rows: [(ImportedDictionary, ParsedRow)] = []
      for (dictionary, database) in dictionaries where dictionary.kind == .terms {
        for row in try database.lookupRows(
          expression: match.entry.spelling, reading: match.entry.spelling)
        {
          guard let parsed = ParsedRow(row: row) else { continue }
          rows.append((dictionary, parsed))
        }
      }
      for group in sortedGroups(
        groups(from: rows), text: text, dictionaries: dictionaries, exactExpressionFirst: false)
      {
        let key = group.expression + "\u{1f}" + group.reading
        guard seen.insert(key).inserted else { continue }
        // An exact spelling wins. Otherwise a deinflected analysis is far
        // more likely than treating kana input as another word's reading.
        // Frequency and dictionary order settle homographs inside each rank.
        let rank: Int
        if group.expression == text {
          rank = 0
        } else if deinflectedLemmas.contains(match.entry.spelling) {
          rank = 1
        } else {
          rank = 2
        }
        entries.append(
          (
            rank, entries.count,
            LookupEntry(
              profile: profile,
              word: Word(
                expression: group.expression,
                reading: group.reading.isEmpty ? nil : group.reading),
              definitionGroups: group.definitions.map { [$0] })
          ))
      }
    }
    return entries.sorted { $0.rank == $1.rank ? $0.order < $1.order : $0.rank < $1.rank }
      .map(\.entry)
  }

  private func directLookup(
    _ text: String, in profile: LanguageProfile,
    dictionaries: [(ImportedDictionary, DictionaryDatabase)]
  ) throws -> [LookupEntry] {
    var groups: [WordGroup] = []
    var index: [String: Int] = [:]
    for (dictionary, database) in dictionaries where dictionary.kind == .terms {
      for row in try database.lookupRows(expression: text, reading: text) {
        guard let parsed = ParsedRow(row: row) else { continue }
        // Keep exact matches for the requested spelling; the Latin fallback
        // already compares case-insensitively.
        let key = parsed.expression + "\u{1f}" + parsed.reading
        let definitions = definitions(for: parsed, dictionary: dictionary)
        guard !definitions.isEmpty else { continue }
        if let position = index[key] {
          groups[position].definitions.append(contentsOf: definitions)
        } else {
          index[key] = groups.count
          groups.append(
            WordGroup(
              expression: parsed.expression, reading: parsed.reading, score: parsed.score,
              priority: parsed.definitionTags.contains("priority"),
              definitions: definitions))
        }
      }
    }
    groups = sortedGroups(
      groups, text: text, dictionaries: dictionaries, exactExpressionFirst: true)
    return groups.map { group in
      LookupEntry(
        profile: profile,
        word: Word(
          expression: group.expression, reading: group.reading.isEmpty ? nil : group.reading),
        definitionGroups: group.definitions.map { [$0] })
    }
  }

  private struct WordGroup {
    let expression: String
    let reading: String
    let score: Int
    let priority: Bool
    var definitions: [Definition]
  }

  private struct ParsedRow {
    let expression: String
    let reading: String
    let definitionTags: String
    let rules: String
    let score: Int
    let glossary: [Any]

    init?(row: [String]) {
      guard row.count >= 6 else { return nil }
      expression = row[0]
      reading = row[1]
      definitionTags = row[2]
      rules = row[3]
      score = Int(row[4]) ?? 0
      guard let data = row[5].data(using: .utf8),
        let glossary = (try? JSONSerialization.jsonObject(with: data)) as? [Any]
      else { return nil }
      self.glossary = glossary
    }
  }

  private func groups(
    from rows: [(ImportedDictionary, ParsedRow)]
  ) -> [WordGroup] {
    var groups: [WordGroup] = []
    var index: [String: Int] = [:]
    for (dictionary, parsed) in rows {
      let definitions = definitions(for: parsed, dictionary: dictionary)
      guard !definitions.isEmpty else { continue }
      let key = parsed.expression + "\u{1f}" + parsed.reading
      if let position = index[key] {
        groups[position].definitions.append(contentsOf: definitions)
      } else {
        index[key] = groups.count
        groups.append(
          WordGroup(
            expression: parsed.expression, reading: parsed.reading, score: parsed.score,
            priority: parsed.definitionTags.contains("priority"),
            definitions: definitions))
      }
    }
    return groups
  }

  private func sortedGroups(
    _ groups: [WordGroup], text: String,
    dictionaries: [(ImportedDictionary, DictionaryDatabase)], exactExpressionFirst: Bool
  ) -> [WordGroup] {
    guard groups.count > 1 else { return groups }
    let frequencyDictionaries = dictionaries.filter { $0.0.kind == .frequency }
    var frequencies: [String: Double] = [:]
    if !frequencyDictionaries.isEmpty {
      for group in groups {
        for (_, database) in frequencyDictionaries {
          var value = try? database.frequency(for: [group.expression])
          if value == nil, !group.reading.isEmpty {
            value = try? database.frequency(for: [group.reading])
          }
          if let value {
            frequencies[group.expression + "\u{1f}" + group.reading] = value
            break
          }
        }
      }
    }
    return groups.sorted { lhs, rhs in
      if exactExpressionFirst {
        let leftExact = lhs.expression == text
        let rightExact = rhs.expression == text
        if leftExact != rightExact { return leftExact }
      }
      let leftFrequency =
        frequencies[lhs.expression + "\u{1f}" + lhs.reading] ?? .infinity
      let rightFrequency =
        frequencies[rhs.expression + "\u{1f}" + rhs.reading] ?? .infinity
      if leftFrequency != rightFrequency { return leftFrequency < rightFrequency }
      if lhs.priority != rhs.priority { return lhs.priority }
      if lhs.score != rhs.score { return lhs.score > rhs.score }
      return lhs.expression < rhs.expression
    }
  }

  private func definitions(for row: ParsedRow, dictionary: ImportedDictionary) -> [Definition] {
    guard row.definitionTags.contains("redirect only") == false else { return [] }
    let output = GlossaryRenderer.render(row.glossary)
    guard !output.text.isEmpty else { return [] }
    return [Definition(dictionary: dictionary.title, html: output.html, text: output.text)]
  }

  /// Yomitan stores inflection and part-of-speech tags in the rules column.
  private func tags(in rules: String) -> Set<String> {
    Set(rules.split { $0 == "," || $0.isWhitespace }.map(String.init))
  }
}
