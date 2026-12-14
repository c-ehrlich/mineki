import Dictionaries
import Foundation
import MinekiCore
import Observation

/// Card capture and sentence lookup share the same ordered list for each language.
@MainActor @Observable
final class DictionaryLibrary {
  private(set) var store: LocalDictionary?
  private(set) var installed: [StudyLanguage: [InstalledDictionary]] = [:]
  private(set) var revision: [StudyLanguage: Int] = [:]

  func load(
    url: URL = URL.applicationSupportDirectory.appending(path: "Dictionaries.sqlite"),
    defaults: UserDefaults = .standard
  ) async throws {
    guard store == nil else { return }
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let db = try LocalDictionary(url: url)
    var items: [StudyLanguage: [InstalledDictionary]] = [:]
    for language in StudyLanguage.allCases {
      items[language] = try await db.installed(for: language.tag)
    }
    // The original English picker stored one active ID, or "" for the sample.
    if let selected = defaults.string(forKey: "englishDictionary"), var english = items[.english] {
      for index in english.indices { english[index].enabled = english[index].id == selected }
      try await db.savePreferences(english, for: .english)
      items[.english] = english
      defaults.removeObject(forKey: "englishDictionary")
    }
    installed = items
    store = db
  }

  func enabled(_ language: StudyLanguage) -> [InstalledDictionary] {
    installed[language, default: []].filter(\.enabled)
  }

  func profile(_ language: StudyLanguage) -> LanguageProfile {
    LanguageProfile(language: language.tag, dictionaryIDs: enabled(language).map(\.id))
  }

  func save(_ items: [InstalledDictionary], for language: StudyLanguage) async throws {
    guard let store else { throw DictionaryError.catalogChanged }
    try await store.savePreferences(items, for: language.tag)
    installed[language] = items
  }

  func install(_ url: URL, for language: StudyLanguage) async throws {
    guard let store else { throw DictionaryError.catalogChanged }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    _ = try await store.importYomitanArchive(at: url, language: language.tag)
    installed[language] = try await store.installed(for: language.tag)
    // Replacing an archive can change senses without changing any IDs.
    revision[language, default: 0] += 1
  }

  func remove(_ item: InstalledDictionary, for language: StudyLanguage) async throws {
    guard let store else { throw DictionaryError.catalogChanged }
    try await store.removeDictionary(id: item.id, for: language.tag)
    installed[language] = try await store.installed(for: language.tag)
  }
}
