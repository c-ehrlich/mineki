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
                  sampleCount, route: route, sources: audioSources.ids(for: .thai), in: context)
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
      _ count: Int, route: MobileDestination, sources: [String], in context: ModelContext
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
        try LocalCard.save(
          draft, finishing: true, replacing: nil, sources: route.wordAudio.isEmpty ? [] : sources,
          mobile: route, in: context)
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

  var body: some View {
    Form {
      Section {
        field("Deck", $route.deck)
        field("Note type", $route.noteType)
        field("Profile", $route.profile, optional: true)
        if let preset = session.preset(for: language) {
          Button("Copy Desktop Fields") {
            do {
              route = try MobileDestination(copying: preset)
              error = nil
            } catch { self.error = error.localizedDescription }
          }
        }
      } footer: {
        Text("Enter the exact names from AnkiMobile. Leave Profile blank to use the open profile.")
      }
      Section {
        field("Word", $route.word)
        field("Definition", $route.definition, optional: true)
        field("Reading", $route.reading, optional: true)
        field("Sentence", $route.sentence, optional: true)
        field("Word audio", $route.wordAudio, optional: true)
        field("Sentence audio", $route.sentenceAudio, optional: true)
        field("Photo", $route.photo, optional: true)
      } header: {
        Text("Anki field names")
      } footer: {
        Text(
          "Use one field per item. Leave fields blank to omit them. Map Word to the first field unless your note type has a separate ID first."
        )
      }
      Section {
        field("First field ID", $route.identity, optional: true)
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

  private func field(_ title: String, _ text: Binding<String>, optional: Bool = false) -> some View
  {
    LabeledContent(title) {
      TextField(optional ? "Optional" : "Required", text: text)
        .multilineTextAlignment(.trailing).accessibilityLabel(title)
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
