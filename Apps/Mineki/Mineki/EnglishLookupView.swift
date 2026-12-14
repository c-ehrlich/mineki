import Dictionaries
import MinekiCore
import SwiftUI
import UniformTypeIdentifiers

struct EnglishLookupView: View {
  @Environment(\.dismiss) private var dismiss
  @Binding var dictionaryID: String
  let store: LocalDictionary
  let currentWord: String
  let currentSelection: [MeaningLine]?
  let choose: (String, DefinitionChoices) -> Void
  @State var sentence: String
  @State private var installed = [String]()
  @State private var picker = false
  @State private var importing: Task<Void, Never>?
  @State private var error: String?
  @State private var reading = false
  @State private var target: LookupTarget?
  @State private var results: [HeadwordResult] = []
  @State private var searched = false
  @State private var selected = 0
  @State private var edits: [String: [MeaningLine]] = [:]

  private struct Request: Equatable {
    let id: String
    let text: String
    let target: LookupTarget?
  }
  private var request: Request { Request(id: dictionaryID, text: sentence, target: target) }

  private var highlightedRanges: [NSRange] {
    guard results.indices.contains(selected) else { return [] }
    return results[selected].ranges
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          if !installed.isEmpty {
            Picker("First dictionary", selection: $dictionaryID) {
              ForEach(installed, id: \.self) { id in Text(id.dropFirst(3)).tag(id) }
              Text("Sample dictionary").tag("")
            }
          }
          if let importing {
            HStack {
              ProgressView()
              Text("Importing dictionary…")
              Spacer()
              Button("Cancel") { importing.cancel() }
            }
          } else {
            Button("Import Yomitan ZIP", systemImage: "square.and.arrow.down") { picker = true }
          }
        } footer: {
          if installed.isEmpty {
            Text("Import an English Yomitan v3 dictionary from Files to look up words offline.")
          } else if installed.count > 1 && !dictionaryID.isEmpty {
            Text("All imported dictionaries are searched. The first dictionary breaks ties.")
          }
        }
        if !dictionaryID.isEmpty && importing == nil {
          Section {
            if reading {
              SentenceReader(
                text: sentence,
                highlights: highlightedRanges,
                target: $target
              )
              .frame(minHeight: 96, maxHeight: 260)
              Button("Edit Text") {
                reading = false
                target = nil
              }
            } else {
              TextField("Paste a sentence or word", text: $sentence, axis: .vertical)
                .lineLimit(2...8)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
              Button("Look Up", systemImage: "magnifyingglass") {
                reading = true
                target = .selection(NSRange(sentence.startIndex..., in: sentence))
              }
              .disabled(sentence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
          } footer: {
            if reading {
              Text("Tap a word or select a phrase. Uncheck any lines you want to leave out.")
            }
          }
          if reading && searched {
            if results.indices.contains(selected) {
              Section {
                Picker("Headword", selection: $selected) {
                  ForEach(results.indices, id: \.self) { index in
                    Text(results[index].word).tag(index)
                  }
                }
              } footer: {
                let steps = results[selected].steps
                if !steps.isEmpty { Text(steps.joined(separator: " · ")) }
              }
              DefinitionSections(choices: choices(at: selected))
            } else {
              Text("No match. Try selecting a different word or phrase.")
                .foregroundStyle(.secondary)
            }
          }
        }
      }
      .navigationTitle("English Lookup")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }.disabled(importing != nil)
        }
        ToolbarItem(placement: .confirmationAction) {
          if reading && searched && results.indices.contains(selected) && importing == nil {
            Button("Use on Card") {
              choose(results[selected].word, results[selected].choices)
              dismiss()
            }
          }
        }
      }
      .interactiveDismissDisabled(importing != nil)
      .fileImporter(isPresented: $picker, allowedContentTypes: [.zip]) { result in
        do { startImport(try result.get()) } catch { self.error = error.localizedDescription }
      }
      .task {
        do { installed = try await store.dictionaryIDs(for: .english) } catch {
          self.error = error.localizedDescription
        }
      }
      .task(id: request) {
        let query = request
        searched = false
        selected = 0
        results = []
        guard let target = query.target, !query.id.isEmpty else { return }
        do {
          let profile = try await store.englishProfile(first: query.id)
          let found = try await store.lookup(query.text, target: target, in: profile)
          guard !Task.isCancelled, query == request else { return }
          results = HeadwordResult.group(found) { word in
            edits[word] ?? (word == currentWord ? currentSelection : nil)
          }
          searched = true
        } catch {
          if !Task.isCancelled { self.error = error.localizedDescription }
        }
      }
      .alert(
        "Dictionary", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })
      ) {
        Button("OK") { error = nil }
      } message: {
        Text(error ?? "")
      }
    }
  }

  // Keep deliberate changes when a new tap or a dictionary change reruns the lookup.
  private func choices(at index: Int) -> Binding<DefinitionChoices> {
    Binding(
      get: { results.indices.contains(index) ? results[index].choices : DefinitionChoices() },
      set: { choices in
        guard results.indices.contains(index) else { return }
        results[index].choices = choices
        edits[results[index].word] = choices.checked
      })
  }

  private func startImport(_ url: URL) {
    importing = Task {
      let scoped = url.startAccessingSecurityScopedResource()
      defer {
        if scoped { url.stopAccessingSecurityScopedResource() }
        importing = nil
      }
      do {
        let id = try await store.importYomitanArchive(at: url, language: .english)
        installed = try await store.dictionaryIDs(for: .english)
        dictionaryID = id
        reading = false
        target = nil
      } catch is CancellationError {
      } catch {
        self.error = error.localizedDescription
      }
    }
  }
}

/// Use TextKit's original UTF-16 positions for both single taps and native selections.
private struct SentenceReader: UIViewRepresentable {
  let text: String
  let highlights: [NSRange]
  @Binding var target: LookupTarget?

  func makeCoordinator() -> Coordinator { Coordinator(target: $target) }

  func makeUIView(context: Context) -> UITextView {
    let view = UITextView(usingTextLayoutManager: false)
    view.isEditable = false
    view.backgroundColor = .clear
    view.font = .preferredFont(forTextStyle: .body)
    view.adjustsFontForContentSizeCategory = true
    view.text = text
    view.delegate = context.coordinator
    let tap = UITapGestureRecognizer(
      target: context.coordinator, action: #selector(Coordinator.tap(_:)))
    tap.cancelsTouchesInView = false
    view.addGestureRecognizer(tap)
    return view
  }

  func updateUIView(_ view: UITextView, context: Context) {
    let storage = view.textStorage
    storage.beginEditing()
    storage.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: storage.length))
    for range in highlights where NSMaxRange(range) <= storage.length {
      storage.addAttribute(
        .backgroundColor, value: UIColor.systemYellow.withAlphaComponent(0.4),
        range: range)
    }
    storage.endEditing()
  }

  final class Coordinator: NSObject, UITextViewDelegate {
    let target: Binding<LookupTarget?>
    init(target: Binding<LookupTarget?>) { self.target = target }

    func textViewDidChangeSelection(_ view: UITextView) {
      if view.selectedRange.length > 0 { target.wrappedValue = .selection(view.selectedRange) }
    }

    @objc func tap(_ gesture: UITapGestureRecognizer) {
      guard let view = gesture.view as? UITextView else { return }
      var point = gesture.location(in: view)
      point.x -= view.textContainerInset.left
      point.y -= view.textContainerInset.top
      let layout = view.layoutManager
      let glyph = layout.glyphIndex(for: point, in: view.textContainer)
      guard glyph < layout.numberOfGlyphs,
        layout.boundingRect(
          forGlyphRange: NSRange(location: glyph, length: 1),
          in: view.textContainer
        ).contains(point)
      else { return }
      target.wrappedValue = .tap(layout.characterIndexForGlyph(at: glyph))
    }
  }
}
