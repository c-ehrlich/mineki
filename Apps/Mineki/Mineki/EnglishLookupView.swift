import Dictionaries
import MinekiCore
import SwiftUI

struct EnglishLookupView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(DictionaryLibrary.self) private var library
  let currentWord: String
  let currentSelection: [MeaningLine]?
  let choose: (String, DefinitionChoices) -> Void
  @State var sentence: String
  @State private var managing = false
  @State private var error: String?
  @State private var reading = false
  @State private var target: LookupTarget?
  @State private var results: [HeadwordResult] = []
  @State private var searched = false
  @State private var selected = 0
  @State private var edits: [String: [MeaningLine]] = [:]

  private struct Request: Equatable {
    let revision: Int
    let managing: Bool
    let text: String
    let target: LookupTarget?
  }
  private var request: Request {
    Request(revision: library.revision, managing: managing, text: sentence, target: target)
  }

  private var highlightedRanges: [NSRange] {
    guard results.indices.contains(selected) else { return [] }
    return results[selected].ranges
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          Button("Dictionaries", systemImage: "books.vertical") { managing = true }
        } footer: {
          let enabled = library.items(for: .english).filter(\.enabled)
          if enabled.isEmpty {
            Text("Import or enable an English Yomitan dictionary to look up words offline.")
          } else {
            Text(enabled.map(\.title).joined(separator: ", "))
          }
        }
        if !library.usesSamples(.english) {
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
          Button("Close") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          if reading && searched && results.indices.contains(selected) {
            Button("Use on Card") {
              choose(results[selected].word, results[selected].choices)
              dismiss()
            }
          }
        }
      }
      .sheet(isPresented: $managing) {
        DictionariesView(language: .english)
      }
      .task(id: request) {
        let query = request
        searched = false
        selected = 0
        results = []
        guard !query.managing, let target = query.target, !library.usesSamples(.english) else {
          return
        }
        do {
          let profile = library.profile(for: .english)
          let found = try await library.english.lookup(query.text, target: target, in: profile)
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

}
