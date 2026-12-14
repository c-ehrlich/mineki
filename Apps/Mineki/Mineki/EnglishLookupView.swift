import Dictionaries
import MinekiCore
import SwiftUI

struct EnglishLookupView: View {
  @Environment(\.dismiss) private var dismiss
  let library: DictionaryLibrary
  let store: LocalDictionary
  let choose: (String, String) -> Void
  @State var sentence: String
  @State private var managing = false
  @State private var error: String?
  @State private var reading = false
  @State private var target: LookupTarget?
  @State private var results: [LookupMatch]?
  @State private var selected = 0

  private struct Request: Equatable {
    let profile: LanguageProfile
    let revision: Int
    let managing: Bool
    let text: String
    let target: LookupTarget?
  }
  private var request: Request {
    Request(
      profile: library.profile(.english), revision: library.revision[.english, default: 0],
      managing: managing, text: sentence, target: target)
  }

  private func headword(_ match: LookupMatch) -> String {
    let word = match.entry.word.expression
    guard let id = match.entry.definitions.first?.dictionary,
      let source = library.enabled(.english).first(where: { $0.id == id }),
      library.enabled(.english).count > 1
    else { return word }
    return word + " · " + source.title
  }

  private var highlightedRanges: [NSRange] {
    guard let results, results.indices.contains(selected) else { return [] }
    return results[selected].ranges
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          Button("Dictionaries", systemImage: "books.vertical") { managing = true }
        } footer: {
          let names = library.enabled(.english).map(\.title)
          if names.isEmpty {
            Text("Import or enable an English Yomitan dictionary to look up words offline.")
          } else {
            Text(names.joined(separator: ", "))
          }
        }
        if !request.profile.dictionaryIDs.isEmpty {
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
              Text("Tap a word or select a phrase. Choose a meaning to add it to your card.")
            }
          }
          if let results, reading {
            if results.indices.contains(selected) {
              let match = results[selected]
              Section {
                Picker("Headword", selection: $selected) {
                  ForEach(results.indices, id: \.self) { index in
                    Text(headword(results[index])).tag(index)
                  }
                }
                ForEach(match.entry.definitions, id: \.html) { meaning in
                  Button {
                    choose(match.entry.word.expression, meaning.plainText)
                    dismiss()
                  } label: {
                    Text(meaning.plainText).foregroundStyle(.primary)
                  }
                }
              } footer: {
                if !match.steps.isEmpty { Text(match.steps.joined(separator: " · ")) }
              }
            } else {
              Text("No match. Try selecting a different word or phrase.").foregroundStyle(
                .secondary)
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
      }
      .sheet(isPresented: $managing) {
        DictionariesView(library: library, language: .english)
      }
      .task(id: request) {
        let query = request
        results = nil
        selected = 0
        guard !query.managing, let target = query.target, !query.profile.dictionaryIDs.isEmpty
        else { return }
        do {
          let found = try await store.lookup(query.text, target: target, in: query.profile)
          if !Task.isCancelled && query == request { results = found }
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
