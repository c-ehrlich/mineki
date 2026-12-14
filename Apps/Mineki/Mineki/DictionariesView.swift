import Dictionaries
import SwiftUI
import UniformTypeIdentifiers

struct DictionariesView: View {
  @Environment(DictionaryLibrary.self) private var library
  @Environment(\.dismiss) private var dismiss
  @State var language: StudyLanguage
  @State private var editMode = EditMode.inactive
  @State private var picker = false
  @State private var operation: Task<Void, Never>?
  @State private var importing: String?
  @State private var removing: DictionaryLibrary.Item?
  @State private var error: String?

  private var items: [DictionaryLibrary.Item] { library.items(for: language) }
  private var busy: Bool { operation != nil || library.installing != nil }

  var body: some View {
    NavigationStack {
      List {
        Section {
          Picker("Language", selection: $language) {
            ForEach(StudyLanguage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }
          .pickerStyle(.segmented)
          .disabled(operation != nil || editMode.isEditing)
          if let name = library.installing {
            ProgressView("Installing \(name)…")
          } else if let importing {
            HStack {
              ProgressView()
              Text(importing).lineLimit(2)
              Spacer()
              Button("Cancel") { operation?.cancel() }.buttonStyle(.borderless)
            }
          } else {
            Button("Import Yomitan ZIP", systemImage: "square.and.arrow.down") { picker = true }
              .disabled(busy || editMode.isEditing || library.revision == 0)
          }
        } footer: {
          Text(
            "Choose \(language.rawValue) dictionaries from Files. Importing the same title updates it in place."
          )
        }

        if let message = library.loadError {
          Section {
            Text(message)
            Button("Retry") { perform { await library.load() } }
          }
        }
        if items.isEmpty && library.installing == nil {
          ContentUnavailableView(
            "No \(language.rawValue) Dictionaries", systemImage: "books.vertical",
            description: Text("New cards use the sample dictionary until you import one.")
          ).listRowBackground(Color.clear)
        } else if !items.isEmpty {
          Section {
            ForEach(items) { item in
              Group {
                if item.kind == .pitch {
                  VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                    Text("Pitch accent · Stored only").font(.caption).foregroundStyle(.secondary)
                  }
                } else {
                  Toggle(
                    isOn: Binding(
                      get: { item.enabled },
                      set: { value in
                        var updated = items
                        guard let i = updated.firstIndex(where: { $0.id == item.id }) else {
                          return
                        }
                        updated[i].enabled = value
                        perform { try await library.save(updated, for: language) }
                      })
                  ) {
                    VStack(alignment: .leading, spacing: 4) {
                      Text(item.title)
                      if let count = item.count {
                        Text("\(item.kind.label) · \(count.formatted()) entries")
                          .font(.caption).foregroundStyle(.secondary)
                      }
                    }
                  }
                  .disabled(editMode.isEditing)
                }
              }
              .swipeActions(allowsFullSwipe: false) {
                Button("Remove", systemImage: "trash", role: .destructive) { removing = item }
              }
            }
            .onMove { offsets, destination in
              var updated = items
              updated.move(fromOffsets: offsets, toOffset: destination)
              perform { try await library.save(updated, for: language) }
            }
          } header: {
            Text("Lookup order")
          } footer: {
            VStack(alignment: .leading, spacing: 6) {
              if library.usesSamples(language) {
                Text("No definition dictionaries are enabled. New cards use the sample dictionary.")
              }
              if editMode.isEditing {
                Text("Drag a dictionary higher to give it priority.")
              } else {
                if items.count > 1 { Text("Tap Edit to change dictionary priority.") }
                Text("Swipe left to remove a dictionary. Saved cards keep their definitions.")
              }
            }
          }.disabled(busy)
        }
        if language == .thai {
          Section {
            @Bindable var library = library
            Picker("Word ranking", selection: $library.thaiRanking) {
              Text("General").tag(DictionaryLibrary.ThaiRanking.general)
              Text("Fiction").tag(DictionaryLibrary.ThaiRanking.fiction)
            }
            .disabled(busy || editMode.isEditing)
          } footer: {
            Text("Try Fiction for novels and dialogue. Both modes keep other matches available.")
          }
        }
        if language != .english {
          Section {
            Text(
              language == .japanese
                ? "Jitendex © Stephen Kraus · CC BY-SA 4.0"
                : "LEXiTRON © NECTEC · Yomitan conversion by Foxmean")
            if language == .thai {
              Text(
                "[Thai learner word list, release v52, by ThaiReader](https://thaireader.app/words/downloads) · Adapted for Mineki · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)"
              )
            }
          } header: {
            Text(language == .thai ? "Bundled dictionaries" : "Bundled dictionary")
          } footer: {
            Text("Mineki won’t automatically reinstall a dictionary you remove.")
          }
        }
      }
      .navigationTitle("Dictionaries")
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          if items.count > 1 { EditButton().disabled(busy) }
        }
        ToolbarItem(placement: .confirmationAction) {
          if !editMode.isEditing { Button("Done") { dismiss() }.disabled(operation != nil) }
        }
      }
      .environment(\.editMode, $editMode)
      .interactiveDismissDisabled(operation != nil)
      .fileImporter(
        isPresented: $picker, allowedContentTypes: [.zip], allowsMultipleSelection: true
      ) { result in
        do {
          let urls = try result.get()
          perform {
            var failures: [String] = []
            for url in urls {
              if Task.isCancelled { break }
              importing = url.lastPathComponent
              do { try await library.importArchive(url, for: language) } catch is CancellationError
              { break } catch {
                failures.append("\(url.lastPathComponent) — \(error.localizedDescription)")
              }
            }
            if !failures.isEmpty { error = failures.joined(separator: "\n") }
          }
        } catch { self.error = error.localizedDescription }
      }
      .alert(
        "Remove dictionary?",
        isPresented: Binding(
          get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing
      ) { item in
        Button("Remove", role: .destructive) {
          perform { try await library.remove(item, for: language) }
        }
        Button("Cancel", role: .cancel) {}
      } message: { item in
        Text(
          "Remove \(item.title) from this iPhone? Saved cards and queued notes will keep their meanings."
        )
      }
      .alert(
        "Dictionaries",
        isPresented: Binding(
          get: { error != nil }, set: { if !$0 { error = nil } }
        )
      ) {
        Button("OK") { error = nil }
      } message: {
        Text(error ?? "")
      }
    }
  }

  private func perform(_ action: @escaping @MainActor () async throws -> Void) {
    guard !busy else { return }
    operation = Task {
      defer {
        operation = nil
        importing = nil
      }
      do { try await action() } catch is CancellationError {} catch {
        self.error = error.localizedDescription
      }
    }
  }
}
