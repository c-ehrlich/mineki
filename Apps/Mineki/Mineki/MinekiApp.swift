import SwiftData
import SwiftUI

@main
struct MinekiApp: App {
  private let storage = Result {
    try ModelContainer(
      for: LocalCard.self, configurations: ModelConfiguration(cloudKitDatabase: .none))
  }

  var body: some Scene {
    WindowGroup {
      switch storage {
      case .success(let container):
        NewCardView()
          .modelContainer(container)
      case .failure(let error):
        ContentUnavailableView(
          "Can't Open Library", systemImage: "externaldrive.badge.exclamationmark",
          description: Text(error.localizedDescription))
      }
    }
  }
}
