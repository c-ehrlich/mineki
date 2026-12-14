import Dictionaries
import Foundation
import MinekiCore
import Observation
import ThaiLookup

/// App-facing owner of imported dictionaries. It keeps the enabled set per
/// language in UserDefaults and falls back to the sample entries until a real
/// dictionary is enabled.
@MainActor
@Observable
final class DictionaryLibrary {
  private static let defaultsKey = "enabledDictionaryIDs"
  private static let appliedDefaultsKey = "appliedDefaultDictionaries"
  private static let seededBundlesKey = "seededBundledDictionaries"

  /// Archives shipped in the app. Each is imported once; deleting the
  /// resulting dictionary keeps it deleted across launches and updates.
  nonisolated static let bundledDictionaryNames = ["jitendex", "lexitron-th-en"]

  private let store: DictionaryStore
  private let defaults: UserDefaults
  private var storedEnabled: [String: [String]]?
  private var thaiIndexes: [String: ThaiLookup] = [:]

  private(set) var dictionaries: [ImportedDictionary] = []
  private(set) var enabled: [String: [String]] = [:]
  private(set) var isImporting = false
  private(set) var importingName = ""
  var error: String?

  init(store: DictionaryStore, defaults: UserDefaults = .standard) {
    self.store = store
    self.defaults = defaults
    if let data = defaults.data(forKey: Self.defaultsKey),
      let value = try? JSONDecoder().decode([String: [String]].self, from: data)
    {
      storedEnabled = value
    }
  }

  // MARK: - Loading

  func load() async {
    guard !isImporting else { return }
    do {
      await installBundledDictionariesIfNeeded()
      dictionaries = try await store.installed()
      if let storedEnabled {
        enabled = storedEnabled.filter { key, ids in
          ids.contains { id in dictionaries.contains { $0.id == id } }
        }
      }
      applyDefaultsIfNeeded()
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func installBundledDictionariesIfNeeded() async {
    let archives = Self.bundledArchives()
    guard !archives.isEmpty else { return }
    await installBundledDictionaries(archives)
  }

  nonisolated static func bundledArchives(in bundle: Bundle = .main) -> [(name: String, url: URL)] {
    bundledDictionaryNames.compactMap { name in
      let url =
        bundle.url(forResource: name, withExtension: "zip")
        ?? bundle.url(forResource: name, withExtension: "zip", subdirectory: "BundledDictionaries")
      return url.map { (name, $0) }
    }
  }

  /// Import the supplied seed archives unless their names were already
  /// imported once. Newly seeded meaning dictionaries turn on only when the
  /// language has no enabled meaning dictionary.
  @discardableResult
  func installBundledDictionaries(_ archives: [(name: String, url: URL)]) async
    -> [ImportedDictionary]
  {
    var seeded = Set(defaults.stringArray(forKey: Self.seededBundlesKey) ?? [])
    let pending = archives.filter { !seeded.contains($0.name) }
    guard !pending.isEmpty else { return [] }

    isImporting = true
    defer {
      isImporting = false
      importingName = ""
    }
    importingName = "Bundled dictionaries"
    error = nil
    var imported: [ImportedDictionary] = []
    for (name, url) in pending {
      do {
        let dictionary = try await store.importArchive(at: url)
        seeded.insert(name)
        imported.append(dictionary)
      } catch {
        self.error = "Bundled dictionary \(name): \(error.localizedDescription)"
      }
    }
    defaults.set(Array(seeded), forKey: Self.seededBundlesKey)
    await reload()
    enablePrimaryIfNeeded(from: imported)
    return imported
  }

  private func enablePrimaryIfNeeded(from candidates: [ImportedDictionary]) {
    for language in StudyLanguage.allCases {
      let hasEnabledTerms = dictionaries.contains {
        $0.language == language.tag && $0.kind == .terms && isEnabled($0)
      }
      let primary = candidates.filter({
        $0.language == language.tag && $0.kind == .terms
      }).sorted(by: Self.preferredOrder).first
      if !hasEnabledTerms, let primary {
        setEnabled(primary, true)
      }
    }
  }

  /// A fresh install has no state to preserve. Wait until at least one
  /// dictionary exists before choosing the first enabled set, so importing
  /// outside the UI (or before the first launch) still turns definitions on.
  private func applyDefaultsIfNeeded() {
    guard !defaults.bool(forKey: Self.appliedDefaultsKey), !dictionaries.isEmpty else { return }
    enableTermsByDefault()
    defaults.set(true, forKey: Self.appliedDefaultsKey)
    persist()
  }

  private func enableTermsByDefault() {
    enabled = [:]
    for language in StudyLanguage.allCases {
      let available = dictionaries.filter { $0.language == language.tag }
      let terms = available.filter { $0.kind == .terms }.sorted(by: Self.preferredOrder)
      let frequency = available.filter { $0.kind == .frequency }.sorted(by: Self.preferredOrder)
      if let primary = terms.first {
        enabled[language.tag.rawValue] = [primary.id]
      }
      enabled[language.tag.rawValue, default: []].append(contentsOf: frequency.map(\.id))
    }
  }

  /// Bilingual dictionaries first, so a fresh install selects a useful
  /// definition before a monolingual one in the same language.
  private static func preferredOrder(_ lhs: ImportedDictionary, _ rhs: ImportedDictionary)
    -> Bool
  {
    let left = priority(lhs)
    let right = priority(rhs)
    return left == right
      ? lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
      : left < right
  }

  private static func priority(_ dictionary: ImportedDictionary) -> Int {
    let title = dictionary.title.lowercased()
    if title.contains("jitendex") || title.contains("lexitron") || title.contains("th-en")
      || title.contains("thai-english") || title.contains("(en")
    {
      return 0
    }
    return 1
  }

  // MARK: - Changing the set

  func dictionaries(for language: StudyLanguage) -> [ImportedDictionary] {
    dictionaries.filter { $0.language == language.tag }.sorted(by: Self.preferredOrder)
  }

  func isEnabled(_ dictionary: ImportedDictionary) -> Bool {
    enabled[dictionary.language.rawValue]?.contains(dictionary.id) ?? false
  }

  func setEnabled(_ dictionary: ImportedDictionary, _ value: Bool) {
    var ids = enabled[dictionary.language.rawValue] ?? []
    if value {
      guard !ids.contains(dictionary.id) else { return }
      ids.append(dictionary.id)
    } else {
      ids.removeAll { $0 == dictionary.id }
    }
    enabled[dictionary.language.rawValue] = ids
    if dictionary.language == .thai { thaiIndexes.removeAll() }
    persist()
  }

  func enabledIDs(for language: LanguageTag) -> [String] {
    dictionaries.filter { $0.language == language && isEnabled($0) }
      .sorted(by: Self.preferredOrder).map(\.id)
  }

  func importArchives(_ urls: [URL]) async {
    guard !isImporting else { return }
    isImporting = true
    defer {
      isImporting = false
      importingName = ""
    }
    error = nil
    var imported: [ImportedDictionary] = []
    for url in urls {
      importingName = url.lastPathComponent
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      do {
        imported.append(try await store.importArchive(at: url))
      } catch {
        self.error = "\(url.lastPathComponent): \(error.localizedDescription)"
      }
    }
    await reload()
    for dictionary in imported where dictionary.kind == .frequency {
      setEnabled(dictionary, true)
    }
    // Enable the best meaning dictionary only when the language has none, so
    // a second import does not quietly change an existing selection.
    enablePrimaryIfNeeded(from: imported)
    defaults.set(true, forKey: Self.appliedDefaultsKey)
  }

  func remove(_ dictionary: ImportedDictionary) async {
    do {
      try await store.remove(dictionary.id)
    } catch {
      self.error = error.localizedDescription
      return
    }
    var ids = enabled[dictionary.language.rawValue] ?? []
    ids.removeAll { $0 == dictionary.id }
    enabled[dictionary.language.rawValue] = ids
    if dictionary.language == .thai { thaiIndexes.removeAll() }
    persist()
    await reload()
  }

  private func reload() async {
    do {
      dictionaries = try await store.installed()
      thaiIndexes.removeAll()
      // Keep any IDs that survived; enable nothing implicitly here so a
      // removed dictionary does not leave dangling IDs.
      for language in StudyLanguage.allCases {
        let available = Set(
          dictionaries.filter { $0.language == language.tag }.map(\.id))
        let ids = (enabled[language.tag.rawValue] ?? []).filter(available.contains)
        enabled[language.tag.rawValue] = ids
      }
      persist()
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func persist() {
    storedEnabled = enabled
    if let data = try? JSONEncoder().encode(enabled) {
      defaults.set(data, forKey: Self.defaultsKey)
    }
  }

  // MARK: - Lookup

  func profile(for language: StudyLanguage) -> LanguageProfile {
    LanguageProfile(language: language.tag, dictionaryIDs: enabledIDs(for: language.tag))
  }

  func lookup(_ text: String, in language: StudyLanguage) async throws -> [LookupEntry] {
    let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty else { return [] }
    let profile = profile(for: language)
    let hasTermDictionary = profile.dictionaryIDs.contains { id in
      dictionaries.contains { $0.id == id && $0.kind == .terms }
    }
    if !hasTermDictionary {
      return try await SampleDictionary().lookup(term, in: profile)
    }
    return try await store.lookup(term, in: profile)
  }

  func meaning(for word: String, in language: StudyLanguage) async -> String? {
    do {
      let entries = try await lookup(word, in: language)
      guard let definition = entries.first?.definitions.first else { return nil }
      let text = definition.text.replacingOccurrences(of: "\n", with: " · ")
      return text.count > 120 ? String(text.prefix(117)) + "…" : text
    } catch {
      return nil
    }
  }

  /// The Thai span index combines enabled headwords with the sample fixtures.
  func thaiIndex() async -> ThaiLookup {
    let key = (enabled[LanguageTag.thai.rawValue] ?? []).joined(separator: ",")
    if let cached = thaiIndexes[key] { return cached }
    var words = Set(SampleDictionary.entries(for: .thai).keys)
    if !key.isEmpty {
      if let headwords = try? await store.headwords(
        for: .thai, dictionaryIDs: enabled[LanguageTag.thai.rawValue] ?? [])
      {
        words.formUnion(headwords)
      }
    }
    let index = ThaiLookup(words.map { ThaiTerm($0) })
    thaiIndexes[key] = index
    return index
  }
}

enum DictionaryLibraryError: LocalizedError {
  case unavailable
  var errorDescription: String? {
    "Dictionaries are not available. Restart the app and try again."
  }
}
