import Dictionaries
import MinekiCore
import SwiftData
import SwiftUI

struct NewCardView: View {
  @Environment(\.modelContext) private var context
  @AppStorage("studyLanguage") private var language = StudyLanguage.thai
  var audioSources = AudioSources()
  @State private var draft = CardDraft()
  @Environment(\.scenePhase) private var scenePhase
  @State private var anki = AnkiSession()
  @State private var showAnki = false
  @State private var editing: LocalCard?
  @State private var audio = SentenceAudio()
  @State private var dictionaries = DictionaryLibrary()
  @State private var managingDictionaries = false
  @State private var dictionariesLoaded = false
  @State private var showingLookup = false
  @State private var definitions: [String] = []
  @State private var definitionSources: [String: String] = [:]
  @State private var photoBusy = false
  @State private var library = false
  @State private var sentenceEditor = false
  @State private var discard = false
  @State private var error: String?
  @State private var confirmation: String?
  private enum Field { case word, meaning }
  @FocusState private var focused: Field?
  var dictionary: any DictionaryLookup = SampleDictionary()

  private struct Lookup: Equatable {
    var language: StudyLanguage
    var term: String
    var profile: LanguageProfile
    var revision: Int
    var suspended: Bool
  }

  private var lookup: Lookup {
    .init(
      language: draft.language, term: draft.term, profile: dictionaries.profile(draft.language),
      revision: dictionaries.revision[draft.language, default: 0],
      suspended: showingLookup || managingDictionaries || !dictionariesLoaded)
  }
  private var busy: Bool { audio.busy || photoBusy }

  var body: some View {
    NavigationStack {
      ScrollViewReader { reader in
        List {
          Section {
            ContextPhoto(data: $draft.photo, busy: $photoBusy, error: $error)
              .disabled(busy)
            if draft.photo != nil, let preset = anki.active(language) {
              let destinations = preset.destinations(for: .photo)
              Label(
                destinations.isEmpty
                  ? "Photo stays on iPhone"
                  : "Send photo to Anki · " + destinations.joined(separator: ", "),
                systemImage: destinations.isEmpty ? "iphone" : "photo"
              )
              .font(.footnote).foregroundStyle(.secondary)
            }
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
            Divider()
            Button("Dictionaries", systemImage: "books.vertical") {
              focused = nil
              audio.stopPlaying()
              managingDictionaries = true
            }.disabled(dictionaries.store == nil)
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
          Button("Anki", systemImage: "arrow.triangle.2.circlepath") {
            audio.stopPlaying()
            focused = nil
            showAnki = true
          }
          .disabled(busy || !anki.ready)
          .accessibilityHint("Set up Anki, choose presets and review the outbox")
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
      .task {
        do { try await dictionaries.load() } catch { self.error = error.localizedDescription }
        dictionariesLoaded = true
      }
      .sheet(isPresented: $managingDictionaries) {
        DictionariesView(library: dictionaries, language: language)
      }
      .sheet(isPresented: $showingLookup) {
        if let store = dictionaries.store {
          EnglishLookupView(
            library: dictionaries, store: store,
            choose: { word, meaning in
              update(word: word)
              draft.selected = [meaning]
            }, sentence: draft.sentence.isEmpty ? draft.term : draft.sentence)
        }
      }
      .task { await anki.restore(in: context) }
      .onChange(of: scenePhase) {
        if scenePhase == .active, anki.ready { anki.requestSync(in: context) }
      }
      .sheet(isPresented: $showAnki) { AnkiSettingsView(session: anki) }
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
          language == .english ? "Look up an English word" : "Look up a \(language.rawValue) word",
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
      if language == .english {
        Button("English Lookup", systemImage: "book") {
          focused = nil
          audio.stopPlaying()
          showingLookup = true
        }
        .disabled(busy || dictionaries.store == nil)
      }
      if draft.term.isEmpty && lookup.profile.dictionaryIDs.isEmpty {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 10) { examples }
          VStack(alignment: .leading) { examples }
        }
      } else {
        ForEach(definitions, id: \.self) { meaning in
          let selected = draft.selected.contains(meaning)
          Button {
            if selected {
              draft.selected.removeAll { $0 == meaning }
            } else {
              draft.selected.append(meaning)
            }
          } label: {
            HStack(spacing: 12) {
              Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.title3).foregroundStyle(selected ? Color.accentColor : Color.secondary)
              VStack(alignment: .leading, spacing: 3) {
                Text(meaning).foregroundStyle(.primary)
                if let source = definitionSources[meaning] {
                  Text(source).font(.caption).foregroundStyle(.secondary)
                }
              }
            }
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      if !draft.term.isEmpty || !draft.meaning.isEmpty {
        TextField("Add your own meaning", text: $draft.meaning, axis: .vertical)
          .focused($focused, equals: .meaning).lineLimit(1...5).id(Field.meaning)
      }
    } footer: {
      if !lookup.profile.dictionaryIDs.isEmpty {
        if draft.term.isEmpty {
          Text(
            "Using \(dictionaries.enabled(language).map(\.title).joined(separator: ", ")). Manage dictionaries in the language menu."
          )
        } else if definitions.isEmpty {
          Text("No matching entry. You can still save this word.")
        } else {
          Text("Select one or more meanings.")
        }
      } else if draft.term.isEmpty {
        Text("Try a word from the sample dictionary.")
      } else if definitions.isEmpty {
        Text("No sample entry. You can still save this word.")
      } else {
        Text("Sample dictionary · Select one or more meanings.")
      }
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
      if let preset = anki.active(language) {
        Button {
          showAnki = true
        } label: {
          Label("Anki · \(preset.deck) · \(preset.name)", systemImage: "tray.and.arrow.up")
            .font(.footnote).lineLimit(1)
        }.disabled(busy)
      }
      Button {
        save(finishing: true)
      } label: {
        Text("Add Card").font(.headline).frame(maxWidth: .infinity, minHeight: 24)
      }
      .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
      .disabled(draft.term.isEmpty || busy || !anki.ready)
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
    guard !key.suspended else { return }
    do {
      var options: [String] = []
      var labels: [String: String] = [:]
      if !key.profile.dictionaryIDs.isEmpty, let store = dictionaries.store {
        if !key.term.isEmpty {
          let entries = try await store.lookup(key.term, in: key.profile)
          let titles = Dictionary(
            uniqueKeysWithValues: dictionaries.enabled(key.language).map { ($0.id, $0.title) })
          for entry in entries where entry.word == entries.first?.word {
            for definition in entry.definitions {
              let text = definition.plainText
              if labels[text] == nil {
                labels[text] = titles[definition.dictionary] ?? definition.dictionary
                options.append(text)
              }
            }
          }
        }
      } else {
        options = try await draft.definitions(using: dictionary)
      }
      guard !Task.isCancelled, key == lookup else { return }
      if restoringSelection && draft.selected.isEmpty {
        draft.selected = editing?.selected ?? []
      } else if draft.selected.isEmpty, let first = options.first {
        draft.selected = [first]
      }
      let previous = draft.selected.filter { !options.contains($0) }
      for meaning in previous { labels[meaning] = "Previously selected" }
      definitionSources = labels
      definitions = options + previous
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
      let sources = audioSources.ids(for: draft.language)
      let export = finishing ? try anki.export(draft, sources: sources) : nil
      try LocalCard.save(
        draft, finishing: finishing, replacing: editing, sources: sources, export: export,
        in: context)
      if export != nil { anki.requestSync(in: context) }
      reset()
      confirmation =
        !finishing
        ? "Draft saved in Library"
        : (export == nil ? "Card saved on this iPhone" : "Saved for Anki")
      UIAccessibility.post(notification: .announcement, argument: confirmation)
    } catch {
      self.error = "Couldn't save. \(error.localizedDescription)"
    }
  }
}
