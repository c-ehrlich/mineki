import Dictionaries
import Foundation
import MinekiCore
import OSLog
import Observation
import ThaiLookup

/// The same ordered inventory drives the manager, sentence suggestions and card editor.
@MainActor @Observable
final class DictionaryLibrary {
  struct Item: Identifiable, Equatable {
    let id: String
    let title: String
    let kind: DictionaryKind
    let count: Int?
    var enabled: Bool
  }

  private let store: DictionaryStore
  let english: LocalDictionary
  private let defaults: UserDefaults
  private var inventory: [StudyLanguage: [Item]] = [:]
  private let thaiModelURL: URL?
  private let fictionModelURL: URL?
  @ObservationIgnored private var thaiCache: Task<ThaiIndex, Never>?
  enum ThaiRanking: String { case general, fiction }
  var thaiRanking: ThaiRanking {
    didSet {
      guard thaiRanking != oldValue else { return }
      defaults.set(thaiRanking.rawValue, forKey: "thaiRanking")
      thaiCache = nil
      revision += 1
    }
  }
  private(set) var revision = 0
  private(set) var loadError: String?

  init(
    store: DictionaryStore, defaults: UserDefaults = .standard,
    thaiModelURL: URL? = Bundle.main.url(forResource: "ThaiAdaptive", withExtension: "thaimodel"),
    fictionModelURL: URL? = Bundle.main.url(forResource: "ThaiFiction", withExtension: "thaimodel")
  ) throws {
    self.thaiModelURL = thaiModelURL
    self.fictionModelURL = fictionModelURL
    thaiRanking = ThaiRanking(rawValue: defaults.string(forKey: "thaiRanking") ?? "") ?? .general
    self.store = store
    self.defaults = defaults
    let folder = store.directory.deletingLastPathComponent()
    english = try LocalDictionary(url: folder.appending(path: "Dictionaries.sqlite"))
  }

  private(set) var installing: String?
  nonisolated static let bundledDictionaryNames = [
    "lexitron-th-en", "thaireader-th-en", "jitendex",
  ]

  nonisolated static func bundledArchives(in bundle: Bundle = .main) -> [(name: String, url: URL)] {
    bundledDictionaryNames.compactMap { name in
      let url =
        bundle.url(forResource: name, withExtension: "zip")
        ?? bundle.url(forResource: name, withExtension: "zip", subdirectory: "BundledDictionaries")
      return url.map { (name, $0) }
    }
  }

  func load(archives: [(name: String, url: URL)] = DictionaryLibrary.bundledArchives()) async {
    guard installing == nil else { return }
    defer { installing = nil }
    loadError = nil
    do {
      let first = defaults.string(forKey: "englishDictionary")
      let sources: [InstalledDictionary]
      if let first {
        sources = try await english.englishDictionaries(first: first)
      } else {
        sources = try await english.installed(for: .english)
      }
      inventory[.english] = sources.map {
        Item(id: $0.id, title: $0.title, kind: .terms, count: nil, enabled: $0.enabled)
      }
      try await refreshImportedDictionaries()
    } catch {
      loadError = error.localizedDescription
      return
    }
    let key = "seededBundledDictionaries"
    var seeded = Set(defaults.stringArray(forKey: key) ?? [])
    for (name, url) in archives where !seeded.contains(name) {
      installing = name
      do {
        _ = try await store.importArchive(at: url)
        seeded.insert(name)
        defaults.set(Array(seeded), forKey: key)
        try await refreshImportedDictionaries()
      } catch {
        loadError = "Couldn’t install \(name). \(error.localizedDescription)"
      }
    }

  }

  private func refreshImportedDictionaries() async throws {
    let installed = try await store.installed()
    let legacy = defaults.data(forKey: "enabledDictionaryIDs").flatMap {
      try? JSONDecoder().decode([String: [String]].self, from: $0)
    }
    for language in [StudyLanguage.thai, .japanese] {
      let key = language.tag.rawValue
      let savedOrder = defaults.stringArray(forKey: "dictionaryOrder." + key)
      let previous = savedOrder == nil ? legacy?[key] : nil
      let order = savedOrder ?? previous ?? []
      let disabled = Set(defaults.stringArray(forKey: "disabledDictionaries." + key) ?? [])
      inventory[language] = installed.filter { $0.language == language.tag }.map {
        Item(
          id: $0.id, title: $0.title, kind: $0.kind, count: $0.termCount,
          enabled: $0.kind != .pitch && (previous?.contains($0.id) ?? !disabled.contains($0.id)))
      }.sorted {
        (order.firstIndex(of: $0.id) ?? Int.max) < (order.firstIndex(of: $1.id) ?? Int.max)
      }
    }
    thaiCache = nil
    revision += 1
  }

  func items(for language: StudyLanguage) -> [Item] { inventory[language] ?? [] }

  func profile(for language: StudyLanguage) -> LanguageProfile {
    LanguageProfile(
      language: language.tag, dictionaryIDs: items(for: language).filter(\.enabled).map(\.id))
  }

  func usesSamples(_ language: StudyLanguage) -> Bool {
    !items(for: language).contains { $0.enabled && $0.kind == .terms }
  }

  func save(_ items: [Item], for language: StudyLanguage) async throws {
    let existing = self.items(for: language)
    guard items.count == existing.count, Set(items.map(\.id)) == Set(existing.map(\.id)) else {
      throw DictionaryError.catalogChanged
    }
    if language == .english {
      try await english.savePreferences(
        items.map { InstalledDictionary(id: $0.id, enabled: $0.enabled) }, for: .english)
    }
    commit(items, for: language)
  }

  private func commit(_ items: [Item], for language: StudyLanguage) {
    if language == .english {
      defaults.set(items.first(where: \.enabled)?.id ?? "", forKey: "englishDictionary")
    } else {
      let key = language.tag.rawValue
      defaults.set(items.map(\.id), forKey: "dictionaryOrder." + key)
      defaults.set(items.filter { !$0.enabled }.map(\.id), forKey: "disabledDictionaries." + key)
    }
    inventory[language] = items
    if language == .thai { thaiCache = nil }
    revision += 1
  }

  func importArchive(_ url: URL, for language: StudyLanguage) async throws {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var items = items(for: language)
    if language == .english {
      // Migrate the previous first-dictionary or sample-only preference before importing.
      try await save(items, for: language)
      _ = try await english.importYomitanArchive(at: url, language: .english)
      items = try await english.installed(for: .english).map {
        Item(id: $0.id, title: $0.title, kind: .terms, count: nil, enabled: $0.enabled)
      }
    } else {
      let result = try await store.importArchive(at: url, language: language.tag)
      let position = items.firstIndex { $0.id == result.id }
      let enabled = position.map { items[$0].enabled } ?? true
      let item = Item(
        id: result.id, title: result.title, kind: result.kind,
        count: result.termCount, enabled: result.kind != .pitch && enabled)
      if let position { items[position] = item } else { items.append(item) }
    }
    commit(items, for: language)
  }

  func remove(_ item: Item, for language: StudyLanguage) async throws {
    let items = items(for: language)
    guard items.contains(item) else { throw DictionaryError.catalogChanged }
    if language == .english {
      try await save(items, for: .english)
      try await english.removeDictionary(id: item.id, for: .english)
    } else {
      try await store.remove(item.id)
    }
    commit(items.filter { $0.id != item.id }, for: language)
  }

  func lookup(_ text: String, in language: StudyLanguage) async throws -> [LookupEntry] {
    let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty else { return [] }
    let profile = profile(for: language)
    if usesSamples(language) { return try await SampleDictionary().lookup(term, in: profile) }
    if language == .english { return try await english.lookup(term, in: profile) }
    return try await store.lookup(term, in: profile)
  }

  struct ThaiIndex: Sendable {
    let lookup: ThaiLookup
    let useTokenizerHints: Bool

    func analyze(_ text: String, hints: [Range<Int>] = []) -> ThaiAnalysis {
      // Apple boundaries helped dictionary-only ranking, but reduced recall
      // with the adaptive model. The picker still offers the tokens directly.
      lookup.analyze(text, hints: useTokenizerHints ? hints : [])
    }
  }

  private struct FictionArchive: Decodable {
    let model: Data
    let counts: [String: ThaiEvidence]
  }

  func thaiIndex() async -> ThaiIndex {
    // Share the build as well as the result across edits. Clearing the task on
    // a dictionary change prevents an older build from repopulating the cache.
    if let thaiCache { return await thaiCache.value }
    let ids = profile(for: .thai).dictionaryIDs
    let samples = usesSamples(.thai)
    let fiction = thaiRanking == .fiction ? fictionModelURL : nil
    let task = Task.detached(priority: .userInitiated) { [store, thaiModelURL] in
      let words: [String]
      if samples {
        words = Array(SampleDictionary.entries(for: .thai).keys)
      } else {
        words = (try? await store.headwords(for: .thai, dictionaryIDs: ids)) ?? []
      }
      let terms = words.map { ThaiTerm($0) }
      if let fiction {
        do {
          let data = try Data(contentsOf: fiction, options: .mappedIfSafe)
          let archive = try PropertyListDecoder().decode(FictionArchive.self, from: data)
          let model = try ThaiBoundaryModel(data: archive.model)
          return ThaiIndex(
            lookup: ThaiLookup(terms, evidence: archive.counts, model: model),
            useTokenizerHints: false)
        } catch {
          Logger(subsystem: "Mineki", category: "ThaiLookup").error(
            "Failed to load Thai fiction model. Trying general ranking.")
        }
      }
      if let thaiModelURL {
        do {
          let data = try Data(contentsOf: thaiModelURL, options: .mappedIfSafe)
          return ThaiIndex(
            lookup: try ThaiLookup(terms, adaptiveModel: data), useTokenizerHints: false)
        } catch {
          Logger(subsystem: "Mineki", category: "ThaiLookup").error(
            "Failed to load Thai ranking model. Using dictionary-only ranking.")
        }
      }
      return ThaiIndex(lookup: ThaiLookup(terms), useTokenizerHints: true)
    }
    thaiCache = task
    return await task.value
  }
}
