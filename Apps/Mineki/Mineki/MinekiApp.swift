import Dictionaries
import SwiftData
import SwiftUI

@main
struct MinekiApp: App {
  private let storage: Result<ModelContainer, Error>
  private let library: Result<DictionaryLibrary, Error>

  @MainActor
  init() {
    storage = Result {
      try ModelContainer(
        for: LocalCard.self, EditorRecovery.self, MobileReceipt.self,
        configurations: ModelConfiguration(cloudKitDatabase: .none))
    }
    library = Result {
      try DictionaryLibrary(store: DictionaryStore(directory: DictionaryStore.defaultDirectory()))
    }
  }

  var body: some Scene {
    WindowGroup {
      switch (storage, library) {
      case (.success(let container), .success(let dictionaries)):
        NewCardView()
          .modelContainer(container)
          .environment(dictionaries)
          .task { await dictionaries.load() }
      case (.failure(let error), _):
        ContentUnavailableView(
          "Can't Open Library", systemImage: "externaldrive.badge.exclamationmark",
          description: Text(error.localizedDescription))
      case (.success, .failure(let error)):
        ContentUnavailableView(
          "Can't Open Dictionaries", systemImage: "character.book.closed",
          description: Text(error.localizedDescription))
      }
    }
  }
}
