import MinekiCore
import SwiftData
import SwiftUI

/// Sync comes first, because each language's deck, note type and fields come
/// from the connected Anki collection.
struct SettingsView: View {
  enum Page: Hashable {
    case sync, wordAudio, mobile
    case language(StudyLanguage)
  }

  let session: AnkiSession
  @State private var path: [Page]
  @Environment(\.dismiss) private var dismiss

  init(session: AnkiSession, opening language: StudyLanguage? = nil) {
    self.session = session
    _path = State(initialValue: language.map { [.language($0)] } ?? [])
  }

  var body: some View {
    NavigationStack(path: $path) {
      Form {
        if let issue = session.issue {
          Section { Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
        }
        if let endpoint = session.endpoint {
          Section {
            NavigationLink(value: Page.sync) {
              LabeledContent("Anki", value: Self.computerName(endpoint))
            }
          } header: {
            Text("Sync")
          } footer: {
            if !session.queue.isEmpty {
              Text(
                session.queue.count == 1
                  ? "1 card is waiting to sync."
                  : "\(session.queue.count) cards are waiting to sync.")
            }
          }
        } else {
          AnkiSetupView(session: session)
        }
        Section {
          NavigationLink(value: Page.mobile) {
            LabeledContent(
              "AnkiMobile", value: session.mobile.options.routes.isEmpty ? "Try it" : "On")
          }
          NavigationLink("Word Audio", value: Page.wordAudio)
        }
        Section {
          ForEach(StudyLanguage.allCases, id: \.self) { language in
            NavigationLink(value: Page.language(language)) {
              LabeledContent(language.rawValue, value: session.active(language)?.deck ?? "Off")
            }
          }
        } header: {
          Text("Desktop languages")
        } footer: {
          Text(
            session.endpoint == nil
              ? "For desktop delivery, set up AnkiConnect first. Enabled AnkiMobile languages take priority."
              : "AnkiMobile takes priority for languages enabled there.")
        }
        .disabled(session.endpoint == nil)
        if session.connecting { ProgressView("Checking Anki…") }
      }
      .navigationTitle("Settings")
      .navigationDestination(for: Page.self) { page in
        switch page {
        case .sync: SyncSettingsView(session: session)
        case .wordAudio: WordAudioView(session: session)
        case .mobile: MobileSettingsView(session: session)
        case .language(let language): LanguageSettingsView(session: session, language: language)
        }
      }
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
      .task { await session.reload() }
    }
  }

  /// Tailscale names are long, so show only the computer's name.
  static func computerName(_ endpoint: URL) -> String {
    guard let host = endpoint.host() else { return endpoint.absoluteString }
    return host.hasSuffix(".ts.net") ? String(host.prefix { $0 != "." }) : host
  }
}

private struct SyncSettingsView: View {
  let session: AnkiSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var context
  @State private var key = ""
  @State private var disconnect = false
  @State private var error: String?

  var body: some View {
    Form {
      if let endpoint = session.endpoint {
        Section {
          Button {
            session.requestSync(in: context)
          } label: {
            HStack {
              Label(
                session.syncing ? "Retry Now" : "Sync Now",
                systemImage: "arrow.triangle.2.circlepath")
              Spacer()
              if session.syncing { ProgressView() }
            }
          }
          NavigationLink {
            AnkiOutboxView(session: session)
          } label: {
            LabeledContent("Outbox", value: "\(session.queue.count) pending")
          }
        }
        Section("AnkiConnect") {
          Text(endpoint.absoluteString).foregroundStyle(.secondary).textSelection(.enabled)
          Button("Refresh Decks and Note Types") {
            perform { try await session.refreshCatalog() }
          }
          .disabled(session.connecting)
          if let catalog = session.catalog {
            LabeledContent("Decks", value: "\(catalog.decks.count)")
            LabeledContent("Note types", value: "\(catalog.noteTypes.count)")
          }
          DisclosureGroup("Update API Key") {
            SecureField("API key (optional)", text: $key)
              .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Test and Save") {
              perform {
                try await session.connect(address: endpoint.absoluteString, key: key)
                key = ""
                session.requestSync(in: context)
              }
            }
            .disabled(session.connecting || session.syncing)
          }
          Button("Disconnect", role: .destructive) { disconnect = true }
            .disabled(session.connecting || session.syncing)
        }
      }
      if session.connecting { ProgressView("Checking Anki…") }
    }
    .navigationTitle("Sync")
    .confirmationDialog("Disconnect from Anki?", isPresented: $disconnect) {
      Button("Disconnect", role: .destructive) {
        perform {
          try await session.disconnect(in: context)
          key = ""
          dismiss()
        }
      }
    } message: {
      Text("Removes the saved connection. Local cards and language settings are kept.")
    }
    .alert("Anki", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button("OK") { error = nil }
    } message: {
      Text(error ?? "")
    }
  }

  private func perform(_ work: @escaping @MainActor () async throws -> Void) {
    Task {
      do { try await work() } catch { self.error = AnkiSession.message(error) }
    }
  }
}

/// Changes save on their own once they are valid, like the rest of Settings.
private struct LanguageSettingsView: View {
  let session: AnkiSession
  let language: StudyLanguage
  @State private var preset: MiningPreset
  @State private var enabled: Bool
  @State private var error: String?
  @State private var dictionaries = false
  /// Fields switched to a template stay one even while the text is a single placeholder.
  @State private var custom: Set<String> = []

  init(session: AnkiSession, language: StudyLanguage) {
    self.session = session
    self.language = language
    _preset = State(
      initialValue: session.preset(for: language)
        ?? Self.starter(for: language, catalog: session.catalog))
    _enabled = State(initialValue: session.active(language) != nil)
  }

  private var catalog: AnkiCatalog? { session.catalog }
  private var fields: [String] { catalog?.noteTypes[preset.noteType]?.fields ?? [] }

  var body: some View {
    Form {
      Section {
        Toggle("Send New Cards to Anki", isOn: $enabled)
          .disabled(session.endpoint == nil || catalog == nil)
      } footer: {
        if session.endpoint == nil {
          Text("Set up sync first.")
        } else if !enabled {
          Text("New \(language.rawValue) cards stay on this iPhone.")
        }
      }
      if enabled {
        Section("Anki") {
          picker("Deck", value: $preset.deck, items: catalog?.decks.keys.sorted() ?? [])
          picker(
            "Note Type", value: $preset.noteType, items: catalog?.noteTypes.keys.sorted() ?? []
          )
          .onChange(of: preset.noteType) {
            preset.templates = Self.defaults(for: fields)
            custom = []
          }
        }
        if !fields.isEmpty {
          Section {
            ForEach(fields, id: \.self) { field in
              fieldEditor(field)
            }
            if fields == ["Front", "Back"], preset.templates == Self.defaults(for: fields) {
              Button("Add Photo and Audio", systemImage: "photo.badge.plus") {
                preset.templates = [
                  "Front": "{{ word }}\n{{ word_audio }}",
                  "Back": "{{ photo }}\n{{ definition }}\n{{ sentence_audio }}",
                ]
              }
            }
          } header: {
            Text("Fields")
          } footer: {
            Text(
              "Choose what fills each field. To combine several, or add your own text, choose Custom Template and use placeholders like {{ word }}. Only included photos and audio go to Anki."
            )
          }
          let missing = preset.templates.keys.filter { !fields.contains($0) }.sorted()
          if !missing.isEmpty {
            Section("Missing Anki fields") {
              ForEach(missing, id: \.self) { field in
                Button("Remove \(field)", role: .destructive) {
                  preset.templates[field] = nil
                }
              }
            }
          }
        }
        if let error {
          Section {
            Label("Not saved. \(error)", systemImage: "exclamationmark.triangle")
              .foregroundStyle(.orange)
          }
        }
      }
      Section {
        Button("Dictionaries", systemImage: "books.vertical") { dictionaries = true }
      } footer: {
        Text("Choose the dictionaries used to look up \(language.rawValue) words.")
      }
    }
    .navigationTitle(language.rawValue)
    .sheet(isPresented: $dictionaries) { DictionariesView(language: language) }
    .task(id: enabled ? preset : nil) {
      do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
      await save(enabled ? preset : nil)
    }
    .onDisappear {
      let target = enabled ? preset : nil
      Task { await save(target) }
    }
  }

  private func save(_ target: MiningPreset?) async {
    guard session.endpoint != nil, session.active(language) != target else { return }
    do {
      try await session.setActive(target, for: language)
      error = nil
    } catch { self.error = AnkiSession.message(error) }
  }

  /// Uses the deck named after the language and a Basic note when they exist,
  /// so turning Anki on works without choosing anything.
  static func starter(for language: StudyLanguage, catalog: AnkiCatalog?) -> MiningPreset {
    let decks = catalog?.decks.keys.sorted() ?? []
    let noteTypes = catalog?.noteTypes.keys.sorted() ?? []
    let noteType = noteTypes.contains("Basic") ? "Basic" : noteTypes.first ?? ""
    return MiningPreset(
      name: language.rawValue, language: language.tag,
      deck: decks.contains(language.rawValue) ? language.rawValue : decks.first ?? "",
      noteType: noteType,
      templates: defaults(for: catalog?.noteTypes[noteType]?.fields ?? []))
  }

  static func defaults(for fields: [String]) -> [String: String] {
    guard let first = fields.first else { return [:] }
    let meaning =
      fields.dropFirst().first {
        ["meaning", "definition", "back"].contains($0.lowercased())
      } ?? fields.dropFirst().first
    if let meaning { return [first: "{{ word }}", meaning: "{{ definition }}"] }
    return [first: "{{ word }}\n{{ definition }}"]
  }

  private enum Source: Hashable {
    case nothing
    case token(FieldTemplate.Token)
    case template
  }

  private func source(of field: String) -> Source {
    let text = preset.templates[field] ?? ""
    if custom.contains(field) { return .template }
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .nothing }
    return FieldTemplate.mapping(text).map(Source.token) ?? .template
  }

  private var placeholders: [FieldTemplate.Token] {
    FieldTemplate.Token.allCases.filter { language != .english || $0 != .translation }
  }

  private func fieldEditor(_ field: String) -> some View {
    let selection = Binding(
      get: { source(of: field) },
      set: { choice in
        switch choice {
        case .nothing:
          custom.remove(field)
          preset.templates[field] = nil
        case .token(let token):
          custom.remove(field)
          preset.templates[field] = token.marker
        case .template:
          custom.insert(field)
        }
      })
    let text = Binding(
      get: { preset.templates[field] ?? "" },
      set: { preset.templates[field] = $0.isEmpty ? nil : $0 })
    return VStack(alignment: .leading, spacing: 8) {
      Picker(selection: selection) {
        Text("Nothing").tag(Source.nothing)
        ForEach(placeholders, id: \.self) { token in
          Text(token.title).tag(Source.token(token))
        }
        Text("Custom Template").tag(Source.template)
      } label: {
        Text(field).font(.headline)
      }
      if selection.wrappedValue == .template {
        HStack(alignment: .firstTextBaseline) {
          TextField("Text and {{ placeholders }}", text: text, axis: .vertical)
            .accessibilityLabel("\(field) template")
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .font(.system(.subheadline, design: .monospaced))
            .foregroundStyle(.secondary)
          Menu {
            ForEach(placeholders, id: \.self) { token in
              Button(token.title, systemImage: token.icon) {
                let current = text.wrappedValue
                let separator = current.isEmpty || current.hasSuffix("\n") ? "" : "\n"
                text.wrappedValue += separator + token.marker
              }
            }
          } label: {
            Image(systemName: "plus.circle").font(.title3)
          }
          .accessibilityLabel("Add placeholder to \(field)")
        }
      }
    }
    .padding(.vertical, 5)
  }

  private func picker(_ title: String, value: Binding<String>, items: [String]) -> some View {
    Picker(title, selection: value) {
      if !items.contains(value.wrappedValue) {
        Text(value.wrappedValue.isEmpty ? "Choose…" : "Missing · \(value.wrappedValue)").tag(
          value.wrappedValue)
      }
      ForEach(items, id: \.self) { Text($0).tag($0) }
    }
  }
}

extension FieldTemplate.Token {
  fileprivate var title: String {
    switch self {
    case .word: "Word"
    case .definition: "Definition"
    case .sentence: "Sentence"
    case .translation: "English Translation"
    case .photo: "Photo"
    case .wordAudio: "Word Audio"
    case .sentenceAudio: "Sentence Audio"
    case .reading: "Reading (when available)"
    }
  }

  fileprivate var icon: String {
    switch self {
    case .word: "textformat"
    case .definition: "book"
    case .sentence: "text.quote"
    case .translation: "globe"
    case .photo: "photo"
    case .wordAudio: "speaker.wave.2"
    case .sentenceAudio: "waveform"
    case .reading: "character.phonetic"
    }
  }
}
