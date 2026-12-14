import Dictionaries
import SwiftUI
import UniformTypeIdentifiers

struct DictionariesView: View {
  @Environment(DictionaryLibrary.self) private var library
  @Environment(\.dismiss) private var dismiss
  @State private var importing = false
  @State private var removing: ImportedDictionary?
  @State private var error: String?

  var body: some View {
    List {
      if library.dictionaries.isEmpty {
        ContentUnavailableView(
          "No Dictionaries", systemImage: "character.book.closed",
          description: Text(
            "Import a Yomitan dictionary zip to look words up on this iPhone, without a network."))
      }
      ForEach([StudyLanguage.thai, .japanese], id: \.self) { language in
        let items = library.dictionaries(for: language)
        if !items.isEmpty {
          Section {
            ForEach(items) { dictionary in
              row(dictionary)
                .swipeActions {
                  Button("Delete", systemImage: "trash", role: .destructive) {
                    removing = dictionary
                  }
                }
            }
          } header: {
            Text(language.rawValue)
          } footer: {
            Text("Lookups use the enabled dictionaries in the order shown. Swipe to delete one.")
          }
        }
      }
      Section {
        Button("Import Yomitan Dictionary", systemImage: "square.and.arrow.down") {
          importing = true
        }
        .disabled(library.isImporting)
      } footer: {
        VStack(alignment: .leading, spacing: 6) {
          Text(
            "Mineki reads format 3 Yomitan archives. Definitions stay on this iPhone and "
              + "are copied into the note when you save a card.")
          Text(
            "Bundled: Jitendex © Stephen Kraus, CC BY-SA 4.0 · "
              + "LEXiTRON © NECTEC. Deleting one keeps it deleted.")
          Text("English dictionaries are managed from English Lookup on New Card.")
        }
      }
    }
    .navigationTitle("Dictionaries")
    .toolbar {
      ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
    }
    .fileImporter(
      isPresented: $importing, allowedContentTypes: [.zip], allowsMultipleSelection: true
    ) { result in
      switch result {
      case .success(let urls):
        Task { await library.importArchives(urls) }
      case .failure(let error):
        self.error = error.localizedDescription
      }
    }
    .overlay {
      if library.isImporting {
        ImportProgress(name: library.importingName)
      }
    }
    .alert(
      "Delete this dictionary?",
      isPresented: Binding(
        get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
    ) { dictionary in
      Button("Delete", role: .destructive) {
        Task { await library.remove(dictionary) }
      }
      Button("Cancel", role: .cancel) {}
    } message: { dictionary in
      Text("\(dictionary.title) will be removed from this iPhone.")
    }
    .alert(
      "Dictionaries",
      isPresented: Binding(
        get: { error != nil || library.error != nil },
        set: { if !$0 { error = nil; library.error = nil } })
    ) {
      Button("OK") { error = nil; library.error = nil }
    } message: {
      Text(error ?? library.error ?? "")
    }
    .task { await library.load() }
  }

  private func row(_ dictionary: ImportedDictionary) -> some View {
    let enabled = Binding(
      get: { library.isEnabled(dictionary) },
      set: { library.setEnabled(dictionary, $0) })
    return Toggle(isOn: enabled) {
      VStack(alignment: .leading, spacing: 2) {
        Text(dictionary.title).lineLimit(2)
        Text(caption(dictionary))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    .accessibilityHint("Use this dictionary for \(dictionary.language.rawValue) lookups")
  }

  private func caption(_ dictionary: ImportedDictionary) -> String {
    let count = dictionary.termCount.formatted(.number)
    let unit = dictionary.kind == .terms ? "terms" : "entries"
    return "\(dictionary.kind.label) · \(count) \(unit)"
  }
}

private struct ImportProgress: View {
  let name: String

  var body: some View {
    VStack(spacing: 12) {
      ProgressView()
      Text("Importing \(name)…").font(.headline).multilineTextAlignment(.center)
      Text("Large Japanese dictionaries can take a minute.")
        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
    }
    .padding(24)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    .padding(32)
  }
}
