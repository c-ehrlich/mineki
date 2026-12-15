import MinekiCore
import SwiftData
import SwiftUI

struct MobileSettingsView: View {
  let session: AnkiSession
  @Environment(\.modelContext) private var context
  @State private var notice: String?
  @State private var sampleCount = 3

  var body: some View {
    @Bindable var mobile = session.mobile
    Form {
      Section {
        if let catalog = mobile.catalog {
          if !catalog.profile.isEmpty {
            LabeledContent("Profile", value: catalog.profile)
          }
          LabeledContent("Decks", value: String(catalog.decks.count))
          LabeledContent("Note types", value: String(catalog.noteTypes.count))
        }
        if mobile.connecting {
          Button("Cancel Connection", role: .cancel) { mobile.cancelConnection() }
        } else {
          Button(
            mobile.catalog == nil ? "Connect to AnkiMobile" : "Refresh Decks and Note Types",
            systemImage: "arrow.triangle.2.circlepath"
          ) {
            Task { await mobile.connect() }
          }.disabled(mobile.running)
        }
        if let error = mobile.catalogError {
          Text(error).foregroundStyle(.orange)
        }
        #if DEBUG
          if let format = mobile.catalogFormat,
            mobile.catalogError != nil || mobile.catalog?.decks.isEmpty != false
              || mobile.catalog?.noteTypes.values.contains(where: { !$0.isEmpty }) != true
          {
            DisclosureGroup("Response format") {
              Text(format).font(.caption.monospaced()).textSelection(.enabled)
            }
          }
        #endif
      } footer: {
        if mobile.connecting {
          Text(
            "Allow the request in AnkiMobile. If you returned without sharing, cancel and try again."
          )
        } else if mobile.catalog == nil {
          Text(
            "Get suggestions for each language. AnkiMobile replaces the clipboard with its list. No cards are sent."
          )
        } else {
          Text(
            "Suggestions are saved on this iPhone. Refresh after switching profiles or editing fields in AnkiMobile."
          )
        }
      }
      Section {
        ForEach(StudyLanguage.allCases, id: \.self) { language in
          NavigationLink {
            MobileRouteView(session: session, language: language)
          } label: {
            LabeledContent(language.rawValue, value: mobile.route(language)?.deck ?? "Off")
          }
        }
      } header: {
        Text("New cards")
      } footer: {
        Text(
          "Choose a language to send new cards through AnkiMobile. Saved cards keep their original destination. Start a batch in Library."
        )
      }
      Section {
        Picker("Notes per handoff", selection: $mobile.options.groupSize) {
          Text("1").tag(1)
          Text("2").tag(2)
          Text("5").tag(5)
        }
        Toggle("Start AnkiWeb sync afterward", isOn: $mobile.options.syncAfter)
      } header: {
        Text("Delivery")
      } footer: {
        Text(
          "Start with 1. Larger groups use experimental nested links. If AnkiMobile doesn’t return, every note in that group needs checking. AnkiWeb sync opens AnkiMobile without a completion report."
        )
      }
      .disabled(mobile.running)
      #if DEBUG
        if let route = mobile.route(.thai) {
          Section {
            Picker("Sample cards", selection: $sampleCount) {
              Text("3 · Duplicate check").tag(3)
              Text("10").tag(10)
              Text("20").tag(20)
            }
            Button("Queue Thai Samples", systemImage: "plus.square.on.square") {
              do {
                try Self.samples(
                  sampleCount, route: route, sources: audioSources.ids(for: .thai),
                  fetch: WordAudioCapture.fetcher(ankiEndpoint: session.endpoint), in: context)
                notice = "Queued \(sampleCount) samples. Open Library to send them."
              } catch { notice = error.localizedDescription }
            }
            .disabled(mobile.running || route.definition.isEmpty)
            if let notice { Text(notice).foregroundStyle(.secondary) }
          } header: {
            Text("Test batch")
          } footer: {
            Text(
              "The three-card test uses two meanings of ข้าว and one identical copy. Map the definition field first. Samples stay local until you send them to \(route.deck)."
            )
          }
        }
      #endif
    }
    .navigationTitle("AnkiMobile")
    .navigationBarTitleDisplayMode(.inline)
  }

  #if DEBUG
    var audioSources = AudioSources()

    static func samples(
      _ count: Int, route: MobileDestination, sources: [String],
      fetch: @escaping WordAudioCapture.Fetch, in context: ModelContext
    ) throws {
      let run = UUID().uuidString.prefix(6)
      let examples = [
        ("ข้าว", "rice"), ("ข้าว", "meal"), ("ข้าว", "rice"), ("แมว", "cat"), ("น้ำ", "water"),
        ("กิน", "eat"), ("หวาน", "sweet"), ("สวัสดี", "hello"),
      ]
      for index in 0..<count {
        let (word, meaning) = examples[index % examples.count]
        let number = count == 3 && index == 2 ? 1 : index + 1
        let draft = CardDraft(
          language: .thai, word: word, meaning: "\(meaning) · Mineki test \(run) · \(number)")
        let card = try LocalCard.save(
          draft, finishing: true, replacing: nil, sources: route.wordAudio.isEmpty ? [] : sources,
          mobile: route, in: context)
        WordAudioCapture().finish(card, in: context, fetch: fetch)
      }
    }
  #endif
}

private struct MobileRouteView: View {
  let session: AnkiSession
  let language: StudyLanguage
  @State private var route: MobileDestination
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  init(session: AnkiSession, language: StudyLanguage) {
    self.session = session
    self.language = language
    _route = State(initialValue: session.mobile.route(language) ?? MobileDestination())
  }

  private var catalog: MobileCatalog? {
    guard let catalog = session.mobile.catalog, catalog.matches(route) else { return nil }
    return catalog
  }

  var body: some View {
    let choices = catalog?.noteTypes[route.noteType] ?? []
    let types =
      (catalog?.noteTypes.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
      ?? []
    let profile = session.mobile.catalog?.profile ?? ""
    Form {
      Section {
        MobileChoice("Deck", $route.deck, catalog?.decks ?? [])
        MobileChoice(
          "Note type",
          Binding(
            get: { route.noteType },
            set: {
              route.selectNoteType($0, in: catalog)
            }), types)
        MobileChoice(
          "Profile", $route.profile, profile.isEmpty ? [] : [profile], empty: "Open profile")
        if let preset = session.preset(for: language) {
          Button("Copy Desktop Fields") {
            do {
              route = try MobileDestination(copying: preset)
              error = nil
            } catch { self.error = error.localizedDescription }
          }
        }
      } footer: {
        if session.mobile.catalog == nil {
          Text(
            "Connect on the previous screen for suggestions, or enter the exact names from AnkiMobile."
          )
        } else if catalog == nil {
          Text(
            "Suggestions belong to another profile. Switch profiles in AnkiMobile and refresh the list."
          )
        } else {
          Text("Choose a profile to prevent sending when a different profile is open.")
        }
      }
      Section {
        MobileChoice("Word", $route.word, choices)
        MobileChoice("Definition", $route.definition, choices, empty: "None")
        MobileChoice("Reading", $route.reading, choices, empty: "None")
        MobileChoice("Sentence", $route.sentence, choices, empty: "None")
        if language != .english {
          MobileChoice(
            "Translation",
            Binding(
              get: { route.translation ?? "" },
              set: { route.translation = $0 }), choices, empty: "None")
        }
        MobileChoice("Word audio", $route.wordAudio, choices, empty: "None")
        MobileChoice("Sentence audio", $route.sentenceAudio, choices, empty: "None")
        MobileChoice("Photo", $route.photo, choices, empty: "None")
      } header: {
        Text("Anki field names")
      } footer: {
        if choices.isEmpty && catalog != nil {
          Text("No field list for this note type. Enter the exact names from AnkiMobile.")
        }
        Text(
          "Use a separate field for each item. Only Word is required. Map it to the first field unless that field holds an ID."
        )
      }
      Section {
        MobileChoice("First field ID", $route.identity, Array(choices.prefix(1)), empty: "None")
      } footer: {
        Text(
          "Only enter a name if the first field is dedicated to an ID. This lets Anki check for exact repeats too. Otherwise Mineki checks its own history and allows existing words."
        )
      }
      Section {
        if let error { Text(error).foregroundStyle(.orange) }
        Button("Save for AnkiMobile") {
          do {
            try route.validate()
            session.mobile.options.routes[language.rawValue] = route
            dismiss()
          } catch { self.error = error.localizedDescription }
        }
        if session.mobile.route(language) != nil {
          Button("Turn Off for New Cards", role: .destructive) {
            session.mobile.options.routes[language.rawValue] = nil
            dismiss()
          }
        }
      } footer: {
        Text(
          "When enabled, new \(language.rawValue) cards go only to the AnkiMobile queue. Turning this off restores the previous delivery setting."
        )
      }
    }
    .textInputAutocapitalization(.never).autocorrectionDisabled()
    .navigationTitle(language.rawValue)
  }

}

private struct MobileChoice: View {
  let title: String
  @Binding var value: String
  let choices: [String]
  let empty: String?
  init(_ title: String, _ value: Binding<String>, _ choices: [String], empty: String? = nil) {
    self.title = title
    _value = value
    self.choices = choices
    self.empty = empty
  }

  var body: some View {
    if choices.isEmpty {
      LabeledContent(title) {
        TextField(empty ?? "Required", text: $value)
          .multilineTextAlignment(.trailing).accessibilityLabel(title)
      }
    } else {
      NavigationLink {
        MobileChoiceList(title: title, value: $value, choices: choices, empty: empty)
      } label: {
        LabeledContent(title, value: value.isEmpty ? empty ?? "Choose…" : value)
      }
    }
  }
}

private struct MobileChoiceList: View {
  let title: String
  @Binding var value: String
  let choices: [String]
  let empty: String?
  @State private var search = ""
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    List {
      if let empty, query.isEmpty { option("", label: empty) }
      ForEach(choices.filter { query.isEmpty || $0.localizedStandardContains(query) }, id: \.self) {
        option($0, label: $0)
      }
      if !query.isEmpty && !choices.contains(query) {
        Section {
          option(query, label: "Use “\(query)”")
        } header: {
          Text("Manual entry")
        }
      }
    }
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .searchable(
      text: $search, placement: .navigationBarDrawer(displayMode: .always),
      prompt: "Search or enter a name"
    )
    .textInputAutocapitalization(.never).autocorrectionDisabled()
  }

  private func option(_ name: String, label: String) -> some View {
    Button {
      value = name
      dismiss()
    } label: {
      HStack {
        Text(label).foregroundStyle(.primary)
        Spacer()
        if value == name { Image(systemName: "checkmark").accessibilityLabel("Selected") }
      }.contentShape(Rectangle())
    }
  }
}

struct MobileBatchSection: View {
  let mobile: MobileDelivery
  let cards: [LocalCard]
  @Environment(\.modelContext) private var context

  var body: some View {
    let pending = cards.filter(\.readyForMobile)
    let unknown = cards.filter { $0.mobileAttempt != nil }.count
    if !pending.isEmpty || unknown > 0 || mobile.message != nil || mobile.problem != nil {
      Section {
        if mobile.running {
          Button("Stop Batch", systemImage: "stop.circle", role: .destructive) { mobile.stop() }
        } else if !pending.isEmpty {
          Button("Send \(pending.count) to AnkiMobile", systemImage: "arrow.up.forward.app") {
            Task { await mobile.start(pending, in: context) }
          }
        }
        if let message = mobile.message {
          HStack {
            if mobile.running { ProgressView() }
            Text(message).monospacedDigit().foregroundStyle(.secondary)
          }
        }
        if let problem = mobile.problem {
          Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        }
      } header: {
        Text("AnkiMobile")
      } footer: {
        if unknown > 0 && !mobile.running {
          Text("\(unknown) unconfirmed. Open each card to check its tag. Mineki won’t resend it.")
        } else if !pending.isEmpty {
          Text("Keep the phone unlocked while Mineki and AnkiMobile switch apps.")
        }
      }
    }
  }
}
