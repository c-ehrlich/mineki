import Dictionaries
import SwiftData
import SwiftUI

struct NewCardView: View {
  @Environment(\.modelContext) private var context
  @Environment(DictionaryLibrary.self) private var dictionaries
  @AppStorage("studyLanguage") private var language = StudyLanguage.thai
  var audioSources = AudioSources()
  @State private var draft = CardDraft()
  @State private var editing: LocalCard?
  @State private var audio = SentenceAudio()
  @State private var definitions: [Definition] = []
  @State private var photoBusy = false
  @State private var library = false
  @State private var sentenceEditor = false
  @State private var discard = false
  @State private var error: String?
  @State private var confirmation: String?
  private enum Field { case word, meaning }
  @FocusState private var focused: Field?

  private struct Lookup: Equatable {
    var language: StudyLanguage
    var term: String
  }

  private var lookup: Lookup { .init(language: draft.language, term: draft.term) }
  private var busy: Bool { audio.busy || photoBusy }

  var body: some View {
    NavigationStack {
      ScrollViewReader { reader in
        List {
          Section {
            ContextPhoto(data: $draft.photo, busy: $photoBusy, error: $error)
              .disabled(busy)
          }
          Section {
            SentenceControl(data: $draft.recording, error: $error, audio: audio)
              .disabled(photoBusy)
            Button {
              audio.stopPlaying()
              focused = nil
              sentenceEditor = true
            } label: {
              HStack(spacing: 12) {
                Image(systemName: "text.quote").foregroundStyle(.tint).frame(width: 44)
                if draft.sentence.isEmpty {
                  Text(draft.recording == nil ? "Add Sentence Text" : "Transcribe or Type Sentence")
                    .foregroundStyle(.tint)
                } else {
                  SentenceText(sentence: draft.sentence, word: draft.term).lineLimit(3)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                  .foregroundStyle(.tertiary)
              }
              .frame(minHeight: 36)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit the sentence or choose a word")
            .disabled(busy)
          }
          wordSection
          if !draft.term.isEmpty && !audioSources.ids(for: language).isEmpty {
            Section {
              Toggle("Get Word Audio at Sync", isOn: $draft.wantsWordAudio)
            }
          }
        }
        .contentMargins(.top, 12, for: .scrollContent)
        .listSectionSpacing(16)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
          if focused == nil { saveBar }
        }
        .onChange(of: definitions) {
          if focused == .word {
            withAnimation { reader.scrollTo(Field.word, anchor: .top) }
          }
        }
        .onChange(of: focused) {
          if let focused {
            withAnimation { reader.scrollTo(focused, anchor: .top) }
          }
        }
      }
      .navigationTitle(editing == nil ? "New Card" : "Edit Draft")
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Menu {
            Picker("Language", selection: $language) {
              ForEach(StudyLanguage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
          } label: {
            HStack(spacing: 6) {
              Image(systemName: "globe")
              Text(language.rawValue)
              Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
          }
          .accessibilityLabel("Language, \(language.rawValue)")
          .disabled(busy)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
          if draft.hasContent || editing != nil {
            Button("Clear", systemImage: "xmark") { discard = true }
              .disabled(busy)
          }
          Button("Library", systemImage: "tray") {
            audio.stopPlaying()
            focused = nil
            library = true
          }
          .disabled(busy)
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Done") { focused = nil }
        }
      }
      .sheet(isPresented: $sentenceEditor) {
        SentenceEditor(draft: draft) { text, word in
          confirmation = nil
          draft.sentence = text
          if let word { update(word: word) }
        }
      }
      .sheet(isPresented: $library) {
        LibraryView(canResume: !draft.hasContent && editing == nil) { card in
          draft = card.content
          language = draft.language
          editing = card
          confirmation = nil
          library = false
        }
      }
      .confirmationDialog("Clear this card?", isPresented: $discard, titleVisibility: .visible) {
        Button(editing == nil ? "Clear Card" : "Discard Changes", role: .destructive) { reset() }
      } message: {
        Text(
          editing == nil
            ? "Unsaved content will be lost." : "The saved draft will stay in your library.")
      }
      .alert("Mineki", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } }))
      {
        Button("OK") { error = nil }
      } message: {
        Text(error ?? "")
      }
      .onAppear { draft.language = language }
      .onChange(of: language) { update(word: draft.word) }
      .task(id: lookup) { await loadDefinitions() }
      .sensoryFeedback(.success, trigger: confirmation) { _, newValue in newValue != nil }
      .task(id: confirmation) {
        guard confirmation != nil else { return }
        do { try await Task.sleep(for: .seconds(3)) } catch { return }
        confirmation = nil
      }
    }
  }

  @ViewBuilder private var wordSection: some View {
    Section {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(
          "Look up a \(language.rawValue) word",
          text: Binding(
            get: { draft.word }, set: { update(word: $0) })
        )
        .focused($focused, equals: .word).submitLabel(.done).onSubmit { focused = nil }
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        if !draft.word.isEmpty {
          Button("Clear word", systemImage: "xmark.circle.fill") { update(word: "") }
            .labelStyle(.iconOnly).buttonStyle(.borderless).tint(.secondary)
        }
      }
      .frame(minHeight: 36)
      .id(Field.word)
      if draft.term.isEmpty {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 10) { examples }
          VStack(alignment: .leading) { examples }
        }
      } else {
        ForEach(Array(definitions.enumerated()), id: \.offset) { _, meaning in
          let selected = draft.selected.contains(meaning.text)
          Button {
            if selected {
              draft.selected.removeAll { $0 == meaning.text }
            } else {
              draft.selected.append(meaning.text)
            }
          } label: {
            HStack(alignment: .top, spacing: 12) {
              Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.title3).foregroundStyle(selected ? Color.accentColor : Color.secondary)
              VStack(alignment: .leading, spacing: 2) {
                Text(meaning.text).foregroundStyle(.primary)
                Text(meaning.dictionary)
                  .font(.caption).foregroundStyle(.secondary)
              }
              Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel("\(meaning.dictionary): \(meaning.text)")
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      if !draft.term.isEmpty || !draft.meaning.isEmpty {
        TextField("Add your own meaning", text: $draft.meaning, axis: .vertical)
          .focused($focused, equals: .meaning).lineLimit(1...5).id(Field.meaning)
      }
    } footer: {
      if dictionaries.isImporting {
        Text("Installing bundled dictionaries… This happens once.")
      } else if draft.term.isEmpty {
        Text(
          enabledDictionaries.isEmpty
            ? "Import a dictionary in Library → Dictionaries, or try a sample word."
            : "Try a word, or tap one of the examples."
        )
      } else if definitions.isEmpty {
        Text(
          enabledDictionaries.isEmpty
            ? "No dictionary is enabled for \(language.rawValue). Open Library → Dictionaries."
            : "No entry in the enabled dictionaries. You can still save this word."
        )
      } else {
        Text(
          "\(enabledDictionaries.count) "
            + (enabledDictionaries.count == 1 ? "dictionary" : "dictionaries")
            + " · Select one or more meanings.")
      }
    }
  }

  private var enabledDictionaries: [ImportedDictionary] {
    dictionaries.dictionaries(for: language).filter {
      $0.kind == .terms && dictionaries.isEnabled($0)
    }
  }

  @ViewBuilder private var examples: some View {
    ForEach(language.examples, id: \.self) { word in
      Button(word) {
        update(word: word)
        focused = nil
      }
      .buttonStyle(.bordered).buttonBorderShape(.capsule)
      .fixedSize().frame(minHeight: 44)
    }
  }

  private var saveBar: some View {
    VStack(spacing: 6) {
      if let confirmation, !draft.hasContent {
        Label(confirmation, systemImage: "checkmark.circle.fill")
          .foregroundStyle(.secondary).font(.subheadline)
      } else if draft.hasContent {
        Button("Finish Later") { save(finishing: false) }
          .frame(minHeight: 44).disabled(busy)
      }
      Button {
        save(finishing: true)
      } label: {
        Text("Add Card").font(.headline).frame(maxWidth: .infinity, minHeight: 24)
      }
      .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
      .disabled(draft.term.isEmpty || busy)
    }
    .padding(.horizontal, 20).padding(.vertical, 8)
    .background(Color(uiColor: .systemGroupedBackground))
  }

  private func update(word: String) {
    confirmation = nil
    let before = lookup
    draft.changeLookup(word: word, language: language)
    if before != lookup { definitions = [] }
  }

  private var restoringSelection: Bool {
    guard let editing else { return false }
    return editing.word == draft.term && editing.language == draft.language.rawValue
  }

  private func loadDefinitions() async {
    let key = lookup
    do {
      let options = try await draft.definitionOptions(using: dictionaries)
      guard !Task.isCancelled, key == lookup else { return }
      definitions = options
      if restoringSelection {
        draft.selected = editing?.selected ?? []
      } else if draft.selected.isEmpty, let first = options.first {
        draft.selected = [first.text]
      }
    } catch {
      if !Task.isCancelled { self.error = error.localizedDescription }
    }
  }

  private func reset() {
    audio.stopPlaying()
    focused = nil
    draft = CardDraft(language: language)
    definitions = []
    editing = nil
  }

  private func save(finishing: Bool) {
    do {
      try LocalCard.save(
        draft, finishing: finishing, replacing: editing,
        sources: audioSources.ids(for: draft.language), in: context)
      reset()
      confirmation = finishing ? "Card saved on this iPhone" : "Draft saved in Library"
      UIAccessibility.post(notification: .announcement, argument: confirmation)
    } catch {
      self.error = "Couldn't save. \(error.localizedDescription)"
    }
  }
}
