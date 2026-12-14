import MinekiCore
import Outbox
import SwiftData
import SwiftUI

struct AnkiSettingsView: View {
  let session: AnkiSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var context
  @State private var address = ""
  @State private var key = ""
  @State private var disconnect = false
  @State private var error: String?

  var body: some View {
    NavigationStack {
      Form {
        if let issue = session.issue {
          Section { Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
        }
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
          Section {
            ForEach(StudyLanguage.allCases, id: \.self) { language in
              NavigationLink {
                PresetList(session: session, language: language)
              } label: {
                LabeledContent(
                  language.rawValue, value: session.active(language)?.name ?? "On iPhone")
              }
            }
          } header: {
            Text("Mining presets")
          } footer: {
            Text(
              "Choose a preset to queue new cards for Anki. Drafts and earlier cards stay on your iPhone."
            )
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
              credential
              Button("Test and Save") { connect(endpoint.absoluteString) }
                .disabled(session.connecting || session.syncing)
            }
            Button("Disconnect", role: .destructive) { disconnect = true }
              .disabled(session.connecting || session.syncing)
          }
        } else {
          Section {
            TextField("https://your-computer.example", text: $address)
              .keyboardType(.URL).accessibilityLabel("AnkiConnect URL")
              .textInputAutocapitalization(.never).autocorrectionDisabled()
            credential
            Button("Connect to Anki") { connect(address) }
              .disabled(address.isEmpty || session.connecting)
          } header: {
            Text("AnkiConnect")
          } footer: {
            Text(
              "Open Anki on your computer and enter its private HTTPS address. Mineki checks the connection and downloads decks, note types and fields."
            )
          }
          #if targetEnvironment(simulator)
            Section {
              Button("Use Local Mock Server") {
                address = "http://127.0.0.1:18765/"
                key = ""
              }
            } footer: {
              Text("Use the development server running on this Mac.")
            }
          #endif
        }
        if session.connecting { ProgressView("Checking Anki…") }
      }
      .navigationTitle("Anki")
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
      .task { await session.reload() }
      .confirmationDialog("Disconnect from Anki?", isPresented: $disconnect) {
        Button("Disconnect", role: .destructive) {
          perform {
            try await session.disconnect(in: context)
            address = ""
            key = ""
          }
        }
      } message: {
        Text("Removes the saved connection. Local cards and presets are kept.")
      }
      .alert("Anki", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
        Button("OK") { error = nil }
      } message: {
        Text(error ?? "")
      }
    }
  }

  private var credential: some View {
    SecureField("API key (optional)", text: $key)
      .textInputAutocapitalization(.never).autocorrectionDisabled()
  }

  private func connect(_ address: String) {
    perform {
      try await session.connect(address: address, key: key)
      key = ""
      session.requestSync(in: context)
    }
  }

  private func perform(_ work: @escaping @MainActor () async throws -> Void) {
    Task {
      do { try await work() } catch { self.error = AnkiSession.message(error) }
    }
  }
}

private struct PresetList: View {
  let session: AnkiSession
  let language: StudyLanguage
  @State private var editing: MiningPreset?
  @State private var error: String?

  var body: some View {
    List {
      Section {
        choice(nil)
        ForEach(session.settings.presets.filter { $0.language == language.tag }) { preset in
          HStack {
            choice(preset)
            Button("Edit", systemImage: "pencil") { editing = preset }
              .labelStyle(.iconOnly).buttonStyle(.borderless)
          }
        }
      } footer: {
        Text("Applies to new \(language.rawValue) cards only.")
      }
      Button("New Preset", systemImage: "plus") {
        guard let catalog = session.catalog else { return }
        let deck =
          catalog.decks[language.rawValue] == nil
          ? catalog.decks.keys.sorted().first ?? "" : language.rawValue
        editing = MiningPreset(
          name: language.rawValue, language: language.tag, deck: deck,
          noteType: "", templates: [:])
      }
      .disabled(
        session.catalog?.decks.isEmpty != false || session.catalog?.noteTypes.isEmpty != false)
      if let error { Text(error).foregroundStyle(.red) }
    }
    .navigationTitle(language.rawValue)
    .sheet(item: $editing) { preset in
      PresetEditor(session: session, language: language, preset: preset)
    }
  }

  private func choice(_ preset: MiningPreset?) -> some View {
    Button {
      Task {
        do {
          try await session.setActive(preset, for: language)
          error = nil
        } catch { self.error = AnkiSession.message(error) }
      }
    } label: {
      HStack {
        VStack(alignment: .leading) {
          Text(preset?.name ?? "Save on iPhone only").foregroundStyle(.primary)
          if let preset {
            Text("\(preset.deck) · \(preset.noteType)").font(.subheadline).foregroundStyle(
              .secondary)
          }
        }
        Spacer()
        if session.active(language)?.id == preset?.id {
          Image(systemName: "checkmark").accessibilityLabel("Selected")
        }
      }.contentShape(Rectangle())
    }.buttonStyle(.borderless)
  }
}

private struct PresetEditor: View {
  let session: AnkiSession
  let language: StudyLanguage
  @State var preset: MiningPreset
  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var saving = false

  private var fields: [String] { session.catalog?.noteTypes[preset.noteType]?.fields ?? [] }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Preset name", text: $preset.name)
          selection("Deck", value: $preset.deck, items: session.catalog?.decks.keys.sorted() ?? [])
          selection(
            "Note Type", value: $preset.noteType,
            items: session.catalog?.noteTypes.keys.sorted() ?? []
          )
          .onChange(of: preset.noteType) {
            preset.templates = defaults
          }
        }
        if !fields.isEmpty {
          Section {
            ForEach(fields, id: \.self) { field in
              templateEditor(field)
            }
            if fields == ["Front", "Back"], preset.templates == defaults {
              Button("Add Photo and Audio", systemImage: "photo.badge.plus") {
                preset.templates = [
                  "Front": "{{ word }}\n{{ word_audio }}",
                  "Back": "{{ photo }}\n{{ definition }}\n{{ sentence_audio }}",
                ]
              }
            }
          } header: {
            Text("Field templates")
          } footer: {
            Text(
              "Use + to add a placeholder on a new line, or type your own text. Empty lines are skipped. Only included photos and audio go to Anki."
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
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle("Mining Preset").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save & Use") {
            saving = true
            Task {
              defer { saving = false }
              do {
                try await session.setActive(preset, for: language)
                dismiss()
              } catch { self.error = AnkiSession.message(error) }
            }
          }
          .disabled(
            saving || preset.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || fields.isEmpty)
        }
      }
    }
  }

  private var defaults: [String: String] {
    guard let first = fields.first else { return [:] }
    let meaning =
      fields.dropFirst().first {
        ["meaning", "definition", "back"].contains($0.lowercased())
      } ?? fields.dropFirst().first
    if let meaning { return [first: "{{ word }}", meaning: "{{ definition }}"] }
    return [first: "{{ word }}\n{{ definition }}"]
  }

  private func templateEditor(_ field: String) -> some View {
    let binding = Binding(
      get: { preset.templates[field] ?? "" },
      set: { preset.templates[field] = $0.isEmpty ? nil : $0 })
    return VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text(field).font(.headline)
        Spacer()
        Menu {
          ForEach(FieldTemplate.Token.allCases, id: \.self) { token in
            Button(token.title, systemImage: token.icon) {
              let current = binding.wrappedValue
              let separator = current.isEmpty || current.hasSuffix("\n") ? "" : "\n"
              binding.wrappedValue += separator + token.marker
            }
          }
        } label: {
          Image(systemName: "plus.circle").font(.title3)
        }
        .accessibilityLabel("Add to \(field)")
      }
      TextField("Unused", text: binding, axis: .vertical)
        .accessibilityLabel("\(field) template")
        .autocorrectionDisabled().textInputAutocapitalization(.never)
        .font(.system(.subheadline, design: .monospaced))
        .foregroundStyle(.secondary)
    }
    .padding(.vertical, 5)
  }

  private func selection(_ title: String, value: Binding<String>, items: [String]) -> some View {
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
    case .photo: "photo"
    case .wordAudio: "speaker.wave.2"
    case .sentenceAudio: "waveform"
    case .reading: "character.phonetic"
    }
  }
}
