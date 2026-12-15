import Dictionaries
import MinekiCore
import SwiftData
import SwiftUI
import WordAudio

struct NewCardView: View {
  @Environment(\.modelContext) private var context
  @AppStorage("studyLanguage") private var language = StudyLanguage.thai
  var audioSources = AudioSources()
  @State private var draft = CardDraft()
  @State private var pendingSentence: String?
  @State private var translationStatus = TranslationStatus.automatic
  @State private var restored = false
  @State private var recoveryReady = false
  @Environment(\.scenePhase) private var scenePhase
  @State private var anki = AnkiSession()
  @State private var settings: SettingsSheet?
  @State private var preview: AnkiPreview?
  @State private var editing: LocalCard?
  @State private var audio = SentenceAudio()
  @State private var capture = WordAudioCapture()
  @State private var audioIssue: WordAudioAvailability?

  @Environment(DictionaryLibrary.self) private var dictionaries
  @State private var managing = false
  @State private var showingLookup = false
  @State private var completedLookup: Lookup?
  @State private var photoBusy = false
  @State private var library = false
  @State private var sentenceEditor: SentenceEditor.Mode?
  @State private var discard = false
  @State private var error: String?
  @State private var confirmation: String?
  private enum Field { case word, meaning, translation }
  @FocusState private var focused: Field?

  private struct Lookup: Equatable {
    var language: StudyLanguage
    var term: String
    var revision: Int
    var showingLookup: Bool
    var waitingForLibrary: Bool
  }

  private var lookup: Lookup {
    .init(
      language: draft.language, term: draft.term, revision: dictionaries.revision,
      showingLookup: showingLookup,
      waitingForLibrary: dictionaries.loadError == nil
        && (dictionaries.revision == 0
          || (draft.language != .english && dictionaries.installing != nil
            && dictionaries.usesSamples(draft.language)))
    )
  }
  private var recoveryDraft: CardDraft {
    var copy = draft
    if let pendingSentence { copy.sentence = pendingSentence }
    return copy
  }

  private var wordRequest: WordAudioRequest? {
    guard completedLookup == lookup else { return nil }
    return draft.audioRequest(from: audioSources.ids(for: draft.language))
  }

  private var fetchAudio: WordAudioCapture.Fetch {
    WordAudioCapture.fetcher(ankiEndpoint: anki.endpoint)
  }

  private func downloadWord() async {
    capture.cancel()
    audioIssue = nil
    guard let request = wordRequest, draft.download?.request != request else { return }
    draft.download = nil
    do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
    guard request == wordRequest else { return }
    let result = await capture.start(request, fetch: fetchAudio).value
    guard !Task.isCancelled, request == wordRequest else { return }
    if case .found(let clip) = result { draft.download = clip } else { audioIssue = result }
  }

  private var translationRequest: TranslationSource? {
    guard #available(iOS 18, *), translationStatus.running else { return nil }
    return draft.pendingTranslation
  }

  private var busy: Bool { audio.busy || photoBusy }

  var body: some View {
    NavigationStack {
      ScrollViewReader { reader in
        List {
          if restored {
            HStack {
              Label("Draft restored", systemImage: "arrow.counterclockwise")
              Spacer()
              Button("Dismiss", systemImage: "xmark") { restored = false }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
            }.foregroundStyle(.secondary)
          }
          Section {
            ContextPhoto(
              prompt: draft.imagePrompt, data: $draft.photo, busy: $photoBusy, error: $error
            )
            .disabled(busy)
            if draft.photo != nil, anki.mobile.route(language) == nil,
              let preset = anki.active(language)
            {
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
            SentenceControl(data: $draft.recording, error: $error, audio: audio) {
              focused = nil
              sentenceEditor = .recorded
            }
            .disabled(photoBusy)
            Button {
              audio.stopPlaying()
              focused = nil
              sentenceEditor = .manual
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
            if TranslationSource(draft) != nil { translationRow }
          }
          wordSection
        }
        .contentMargins(.top, 12, for: .scrollContent)
        .listSectionSpacing(16)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
          if focused == nil { saveBar }
        }
        .onChange(of: draft.choices.groups) {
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
              managing = true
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
          Button("Settings", systemImage: "gearshape") {
            audio.stopPlaying()
            focused = nil
            settings = .main
          }
          .disabled(busy || !anki.ready)
          .accessibilityHint("Set up Anki sync and choose where each language's cards go")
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
      .sheet(isPresented: $managing) { DictionariesView(language: language) }
      .sheet(isPresented: $showingLookup) {
        EnglishLookupView(
          currentWord: draft.term,
          currentSelection: draft.choices.preserveSelection ? draft.choices.selection : nil,
          choose: { word, choices in
            update(word: word)
            draft.choices = choices
            draft.choices.preserveSelection = true
          }, sentence: draft.sentence.isEmpty ? draft.term : draft.sentence)
      }
      .task { await anki.restore(in: context) }
      .onOpenURL { url in
        Task { await anki.mobile.receive(url, in: context) }
      }
      .onChange(of: scenePhase) {
        if scenePhase != .active { autosave() }
        if scenePhase == .active {
          Task { await anki.mobile.activated(in: context) }
          if anki.ready { anki.requestSync(in: context) }
        }
      }
      .sheet(item: $preview) { preview in
        AnkiPreviewView(preview: preview, draft: draft)
      }
      .sheet(item: $settings) { sheet in
        SettingsView(session: anki, opening: sheet.language)
      }
      .sheet(item: $sentenceEditor, onDismiss: { pendingSentence = nil }) { mode in
        SentenceEditor(draft: draft, mode: mode, onEdit: { pendingSentence = $0 }) {
          text, selection in
          pendingSentence = nil
          confirmation = nil
          draft.applySentence(text, selection: selection)
        }
      }
      .sheet(isPresented: $library) {
        LibraryView(session: anki, canResume: !draft.hasContent && editing == nil) { card in
          draft = card.content
          language = draft.language
          editing = card
          confirmation = nil
          library = false
        }
      }
      .confirmationDialog("Clear this card?", isPresented: $discard, titleVisibility: .visible) {
        Button(editing == nil ? "Clear Card" : "Discard Changes", role: .destructive) {
          discardDraft()
        }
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
      .background {
        if #available(iOS 18, *), let source = translationRequest {
          SentenceTranslation(source: source, draft: $draft, status: $translationStatus)
            .id(source)
        }
      }
      .onChange(of: TranslationSource(draft)) { translationStatus = .automatic }
      .onAppear { restoreDraft() }
      .onChange(of: recoveryDraft) { autosave() }
      .onChange(of: language) { update(word: draft.word) }
      .task(id: wordRequest) { await downloadWord() }
      .task(id: lookup) { await loadDefinitions() }
      .sensoryFeedback(.success, trigger: confirmation) { _, newValue in newValue != nil }
      .task(id: confirmation) {
        guard confirmation != nil else { return }
        do { try await Task.sleep(for: .seconds(3)) } catch { return }
        confirmation = nil
      }
    }
  }

  private var translationRow: some View {
    HStack(spacing: 12) {
      Image(systemName: "globe").foregroundStyle(.secondary).frame(width: 44)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        TextField(
          "English translation",
          text: Binding(
            get: { draft.translation ?? "" },
            set: { value in
              // Focusing an empty field can write its placeholder value back.
              if value != (draft.translation ?? "") { draft.translation = value }
            }),
          axis: .vertical
        )
        .focused($focused, equals: .translation).lineLimit(1...6)
        if #available(iOS 18, *), draft.translation == nil {
          switch translationStatus {
          case .automatic, .requested:
            HStack {
              ProgressView().controlSize(.small)
              Text("Translating on this iPhone…").foregroundStyle(.secondary)
              Spacer()
              Button("Skip") { draft.translation = "" }
            }
          case .stopped(.needsDownload):
            Button("Download Languages", systemImage: "arrow.down.circle") {
              translationStatus = .requested
            }
          case .stopped(.failed):
            Button("Retry Translation", systemImage: "arrow.clockwise") {
              translationStatus = .requested
            }
          case .stopped(.unavailable):
            Text("Automatic translation unavailable").foregroundStyle(.secondary)
          }
        }
      }
      if #available(iOS 18, *), draft.translation == "" {
        Button("Translate", systemImage: "arrow.clockwise") {
          translationStatus = .requested
          draft.translation = nil
        }.labelStyle(.iconOnly)
      }
    }
    .font(.subheadline).buttonStyle(.borderless)
    .frame(minHeight: 36)
    .id(Field.translation)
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
        .disabled(busy)
      }
      if draft.term.isEmpty && dictionaries.usesSamples(language) && dictionaries.installing == nil
      {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 10) { examples }
          VStack(alignment: .leading) { examples }
        }
      }
    } footer: {
      if dictionaries.installing != nil && language != .english {
        Text("Installing bundled dictionaries… This happens once.")
      } else if !draft.term.isEmpty && completedLookup == lookup && draft.choices.groups.isEmpty {
        Text("No matching entry. You can still save this word.")
      } else if draft.minedWord.expression != draft.term {
        Text("Saves as \(draft.minedWord.expression)")
      }
    }
    Section {
      SentenceControl(data: $draft.pronunciation, error: $error, audio: audio, mode: .recordWord)
        .disabled(photoBusy)
      if draft.pronunciation == nil && !audioSources.ids(for: language).isEmpty {
        let clip = draft.download.flatMap { $0.request == wordRequest ? $0 : nil }
        WordAudioToggle(
          isOn: $draft.wantsWordAudio, hasWord: !draft.term.isEmpty,
          result: clip.map(WordAudioAvailability.found) ?? audioIssue
        ).disabled(busy)
        if let clip, !audio.busy {
          SentenceControl(data: .constant(clip.data), error: $error, audio: audio, mode: .word)
            .disabled(photoBusy)
        }
      }
    } footer: {
      if draft.pronunciation != nil {
        if anki.mobile.route(language) == nil, let preset = anki.active(language),
          preset.destinations(for: .wordAudio).isEmpty
        {
          Text("Word audio stays on this iPhone. Add {{ word_audio }} to include it in Anki.")
        } else if !audioSources.ids(for: language).isEmpty {
          Text("Your recording replaces automatic pronunciation on this card.")
        }
      }
    }
    DefinitionSections(choices: $draft.choices)
    if !draft.term.isEmpty || !draft.meaning.isEmpty {
      Section {
        TextField("Add your own meaning", text: $draft.meaning, axis: .vertical)
          .focused($focused, equals: .meaning).lineLimit(1...5).id(Field.meaning)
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
        HStack(spacing: 28) {
          Button("Finish Later") { save(finishing: false) }
            .frame(minHeight: 44).disabled(busy)
          if anki.mobile.route(language) == nil, anki.active(language) != nil {
            Button("Preview", systemImage: "eye") {
              audio.stopPlaying()
              do {
                preview = try anki.preview(draft, sources: audioSources.ids(for: draft.language))
              } catch { self.error = AnkiSession.message(error) }
            }
            .frame(minHeight: 44)
            .disabled(
              busy || translationRequest != nil || draft.term.isEmpty || completedLookup != lookup)
          }
        }
      }
      if let mobile = anki.mobile.route(language) {
        Label("AnkiMobile · \(mobile.deck) · Send from Library", systemImage: "iphone")
          .font(.footnote).lineLimit(1)
      } else if let preset = anki.active(language) {
        Button {
          settings = .language(language)
        } label: {
          Label("Anki · \(preset.deck) · \(preset.noteType)", systemImage: "tray.and.arrow.up")
            .font(.footnote).lineLimit(1)
        }.disabled(busy)
      } else if anki.endpoint != nil {
        Button {
          settings = .language(language)
        } label: {
          Label("On iPhone only · Choose Anki Deck", systemImage: "iphone")
            .font(.footnote).lineLimit(1)
        }.disabled(busy)
      }
      Button {
        save(finishing: true)
      } label: {
        Text("Add Card").font(.headline).frame(maxWidth: .infinity, minHeight: 24)
      }
      .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
      .disabled(
        draft.term.isEmpty || busy || translationRequest != nil || !anki.ready
          || completedLookup != lookup)
    }
    .padding(.horizontal, 20).padding(.vertical, 8)
    .background(Color(uiColor: .systemGroupedBackground))
  }

  private func update(word: String) {
    confirmation = nil
    draft.changeLookup(word: word, language: language)
  }

  private func loadDefinitions() async {
    let key = lookup
    completedLookup = nil
    guard !key.showingLookup, !key.waitingForLibrary, !key.term.isEmpty else { return }
    defer {
      // A failed lookup still permits manual entry. A stale result must never enable saving.
      if !Task.isCancelled, key == lookup { completedLookup = key }
    }
    guard draft.choices.sentenceRevision != key.revision else { return }
    do {
      let entries = try await dictionaries.lookup(key.term, in: key.language)
      guard !Task.isCancelled, key == lookup, draft.choices.sentenceRevision != key.revision else {
        return
      }
      let previous = draft.choices.preserveSelection ? draft.choices.selection : nil
      draft.choices = DefinitionChoices(entries: entries, previous: previous)
    } catch {
      if !Task.isCancelled { self.error = error.localizedDescription }
    }
  }

  private func restoreDraft() {
    guard !recoveryReady else { return }
    draft.language = language
    do {
      if let recovery = try EditorRecovery.current(in: context) {
        draft = try recovery.draft()
        language = draft.language
        editing = recovery.original
        restored = true
      }
      recoveryReady = true
    } catch {
      self.error = "Couldn’t restore the unfinished card. \(error.localizedDescription)"
    }
  }

  private func autosave() {
    guard recoveryReady else { return }
    do {
      try EditorRecovery.write(recoveryDraft, original: editing, in: context)
    } catch {
      self.error = "Couldn’t autosave this draft. \(error.localizedDescription)"
    }
  }

  private func discardDraft() {
    do {
      try EditorRecovery.current(in: context)?.discard(in: context)
      reset()
    } catch { self.error = error.localizedDescription }
  }

  private func reset() {
    restored = false
    pendingSentence = nil
    audio.stopPlaying()
    focused = nil
    draft = CardDraft(language: language)
    editing = nil
  }

  private func save(finishing: Bool) {
    do {
      let sources = audioSources.ids(for: draft.language)
      let mobile = finishing ? anki.mobile.route(draft.language) : nil
      let export = finishing && mobile == nil ? try anki.export(draft, sources: sources) : nil
      let card = try LocalCard.save(
        draft, finishing: finishing, replacing: editing, sources: sources, export: export,
        mobile: mobile,
        clearing: try EditorRecovery.current(in: context), in: context)
      if finishing { capture.finish(card, in: context, fetch: fetchAudio) }
      if export != nil { anki.requestSync(in: context) }
      reset()
      confirmation =
        !finishing
        ? "Draft saved in Library"
        : mobile != nil
          ? "Queued for AnkiMobile"
          : (export == nil ? "Card saved on this iPhone" : "Saved for Anki")
      UIAccessibility.post(notification: .announcement, argument: confirmation)
    } catch {
      self.error = "Couldn't save. \(error.localizedDescription)"
    }
  }
}

private enum SettingsSheet: Identifiable {
  case main
  case language(StudyLanguage)

  var id: String {
    switch self {
    case .main: "settings"
    case .language(let language): language.rawValue
    }
  }

  var language: StudyLanguage? {
    if case .language(let language) = self { return language }
    return nil
  }
}
