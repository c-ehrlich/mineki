import Dictionaries
import SwiftUI

struct SentenceText: View {
  let sentence: String
  let word: String

  var body: some View {
    Text(highlighted)
  }

  private var highlighted: AttributedString {
    var value = AttributedString(sentence)
    if !word.isEmpty, let range = value.range(of: word, options: .caseInsensitive) {
      value[range].foregroundColor = .accentColor
      value[range].inlinePresentationIntent = .stronglyEmphasized
    }
    return value
  }
}

struct SentenceEditor: View {
  enum Mode: Identifiable {
    case manual, recorded
    var id: Self { self }

    func shouldTranscribe(_ draft: CardDraft) -> Bool {
      self == .recorded && draft.recording != nil
        && draft.sentence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
  }

  let draft: CardDraft
  let onEdit: (String) -> Void
  let apply: (String, SentenceWord?) -> Void
  @State private var text: String
  @State private var target: LookupTarget?
  @State private var enteringText: Bool
  @State private var suggestions: [SentenceWord] = []
  @State private var audio = SentenceAudio()
  @State private var transcribing = false
  @State private var confirmReplace = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss
  @Environment(DictionaryLibrary.self) private var dictionaries
  @FocusState private var editing: Bool

  init(
    draft: CardDraft, mode: Mode, onEdit: @escaping (String) -> Void,
    apply: @escaping (String, SentenceWord?) -> Void
  ) {
    self.draft = draft
    self.onEdit = onEdit
    self.apply = apply
    _text = State(initialValue: draft.sentence)
    _enteringText = State(initialValue: draft.sentence.isEmpty)
    _transcribing = State(initialValue: mode.shouldTranscribe(draft))
  }

  var body: some View {
    NavigationStack {
      List {
        if let recording = draft.recording {
          Section {
            SentenceControl(
              data: .constant(recording), error: $error, audio: audio, mode: .sentence
            )
            .disabled(transcribing)
            if transcribing {
              HStack {
                ProgressView()
                Text("Transcribing on this iPhone…")
                Spacer()
                Button("Stop") { transcribing = false }.buttonStyle(.borderless)
              }
            } else {
              Button("Transcribe on This iPhone", systemImage: "waveform.and.mic") {
                if text.isEmpty { transcribing = true } else { confirmReplace = true }
              }
              .confirmationDialog(
                "Replace sentence text?", isPresented: $confirmReplace, titleVisibility: .visible
              ) {
                Button("Replace with Transcript") { transcribing = true }
              }
            }
          } footer: {
            if let error { Text(error) }
          }
        }

        Section {
          if enteringText {
            TextField("Type or paste a sentence", text: $text, axis: .vertical)
              .lineLimit(2...6).font(.title3).focused($editing).disabled(transcribing)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
              Button("Look Up in Sentence", systemImage: "text.magnifyingglass") {
                editing = false
                enteringText = false
              }.disabled(transcribing)
            }
          } else {
            SentenceReader(
              text: text, highlights: target == nil ? [] : suggestions.first?.ranges ?? [],
              target: $target
            )
            .frame(minHeight: 76, maxHeight: 220)
            HStack {
              Button("Edit Text", systemImage: "pencil") {
                target = nil
                enteringText = true
                editing = true
              }
              Spacer()
              if target != nil { Button("All Words") { target = nil } }
            }.buttonStyle(.borderless)
          }
        } header: {
          Text(draft.language.rawValue)
        } footer: {
          if !enteringText { Text("Tap a word or select a phrase to narrow the list.") }
        }.disabled(transcribing)
        if !suggestions.isEmpty {
          Section {
            ForEach(suggestions.filter { !$0.isAlternative }) { suggestion in
              suggestionButton(suggestion)
            }
          } header: {
            Text("Choose a Word")
          } footer: {
            Text(
              "Choose a word or expression to add it and its definitions. Tap Done to keep your current word."
            )
          }
          .disabled(transcribing)
          let alternatives = suggestions.filter(\.isAlternative)
          if !alternatives.isEmpty {
            Section("Other Matches") {
              ForEach(alternatives) { suggestion in
                suggestionButton(suggestion)
              }
            }
            .disabled(transcribing)
          }
        }
      }
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle("Sentence")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { finish(word: nil) }.disabled(transcribing)
        }
      }
      .onChange(of: text) { onEdit(text) }
      .interactiveDismissDisabled(text != draft.sentence)
      .onAppear { editing = text.isEmpty && draft.recording == nil }
      .task(id: SuggestionRequest(text: text, revision: dictionaries.revision, target: target)) {
        suggestions = []
        guard !text.isEmpty else { return }
        let sentence = text
        let focus = target
        if enteringText {
          do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
        }
        let results = await SentenceWord.suggestions(
          in: sentence, language: draft.language, dictionaries: dictionaries, target: focus)
        guard !Task.isCancelled, text == sentence, target == focus else { return }
        suggestions = results
      }
      .task(id: transcribing) {
        guard transcribing, let recording = draft.recording else { return }
        audio.stopPlaying()
        editing = false
        error = nil
        do {
          let result = try await SentenceTranscription.transcribe(
            recording, language: draft.language)
          guard !Task.isCancelled else { return }
          target = nil
          text = result
          enteringText = false
        } catch {
          guard !Task.isCancelled else { return }
          self.error = error.localizedDescription
        }
        transcribing = false
      }
    }
  }

  private func suggestionButton(_ suggestion: SentenceWord) -> some View {
    Button {
      finish(word: suggestion)
    } label: {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text(suggestion.label).font(.headline).foregroundStyle(.primary)
          if let meaning = suggestion.meaning {
            Text(meaning).font(.subheadline).foregroundStyle(.secondary)
          }
        }
        Spacer()
        Image(
          systemName: suggestion.headword == draft.term ? "checkmark" : "arrow.up.left"
        )
        .foregroundStyle(Color.accentColor).accessibilityHidden(true)
      }
      .frame(minHeight: 36)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityHint("Use this word on the card")
    .accessibilityAddTraits(suggestion.headword == draft.term ? .isSelected : [])
  }

  private struct SuggestionRequest: Equatable {
    let text: String
    let revision: Int
    let target: LookupTarget?
  }

  private func finish(word: SentenceWord?) {
    apply(text.trimmingCharacters(in: .whitespacesAndNewlines), word)
    dismiss()
  }
}
