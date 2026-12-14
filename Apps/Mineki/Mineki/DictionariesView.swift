import Dictionaries
import SwiftUI
import UniformTypeIdentifiers

struct DictionariesView: View {
  let library: DictionaryLibrary
  @State var language: StudyLanguage
  @Environment(\.dismiss) private var dismiss
  @State private var picker = false
  @State private var operation: Task<Void, Never>?
  @State private var importing = false
  @State private var removing: InstalledDictionary?
  @State private var error: String?
  @State private var editMode = EditMode.inactive

  private var items: [InstalledDictionary] { library.installed[language, default: []] }
  private var busy: Bool { operation != nil }

  var body: some View {
    NavigationStack {
      List {
        Picker("Language", selection: $language) {
          ForEach(StudyLanguage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .disabled(busy || editMode.isEditing)

        Section {
          if importing {
            HStack {
              ProgressView()
              Text("Importing…")
              Spacer()
              Button("Cancel") { operation?.cancel() }
            }
          } else {
            Button("Import Yomitan ZIP", systemImage: "square.and.arrow.down") { picker = true }
              .disabled(busy || editMode.isEditing)
          }
        } footer: {
          Text(
            "Choose a \(language.rawValue) dictionary from Files. Importing the same title updates it in place."
          )
        }

        if items.isEmpty {
          ContentUnavailableView(
            "No \(language.rawValue) Dictionaries", systemImage: "books.vertical",
            description: Text("New cards use the sample dictionary until you import one.")
          )
          .listRowBackground(Color.clear)
        } else {
          Section {
            ForEach(items) { item in
              Toggle(
                item.title,
                isOn: Binding(
                  get: { item.enabled },
                  set: { value in
                    var updated = items
                    guard let index = updated.firstIndex(where: { $0.id == item.id }) else {
                      return
                    }
                    updated[index].enabled = value
                    perform { try await library.save(updated, for: language) }
                  })
              )
              .disabled(editMode.isEditing)
              .swipeActions(allowsFullSwipe: false) {
                Button("Remove", systemImage: "trash", role: .destructive) { removing = item }
              }
            }
            .onMove { indices, destination in
              var updated = items
              updated.move(fromOffsets: indices, toOffset: destination)
              perform { try await library.save(updated, for: language) }
            }
          } header: {
            Text("Lookup order")
          } footer: {
            if editMode.isEditing {
              Text("Drag a dictionary to change its priority.")
            } else if library.enabled(language).isEmpty {
              Text("All dictionaries are off. New cards use the sample dictionary.")
            } else if items.count == 1 {
              Text("Swipe left to remove this dictionary. Saved cards keep their definitions.")
            } else {
              Text(
                "Tap Edit to reorder dictionaries. Swipe left to remove one. Saved cards keep their definitions."
              )
            }
          }
          .disabled(busy)
        }
      }
      .navigationTitle("Dictionaries")
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          if items.count > 1 { EditButton().disabled(busy) }
        }
        ToolbarItem(placement: .confirmationAction) {
          if !editMode.isEditing { Button("Done") { dismiss() }.disabled(busy) }
        }
      }
      .environment(\.editMode, $editMode)
      .interactiveDismissDisabled(busy)
      .fileImporter(isPresented: $picker, allowedContentTypes: [.zip]) { result in
        do {
          let url = try result.get()
          importing = true
          perform { try await library.install(url, for: language) }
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
        importing = false
      }
      do { try await action() } catch is CancellationError {} catch {
        self.error = error.localizedDescription
      }
    }
  }
}
