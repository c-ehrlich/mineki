import MinekiCore
import SwiftData
import SwiftUI
import WordAudio

struct AudioSources: DynamicProperty {
  @AppStorage("audio.th") var thai = ""
  @AppStorage("audio.ja") var japanese = ""
  @AppStorage("audio.en") var english = ""

  @AppStorage("audio.cloud.enabled") var cloud = false
  @AppStorage("audio.cloud.th.order") var cloudThai = CloudSourceOrder()
  @AppStorage("audio.cloud.ja.order") var cloudJapanese = CloudSourceOrder()
  @AppStorage("audio.cloud.en.order") var cloudEnglish = CloudSourceOrder()
  var hasThai: Bool { cloud && !cloudThai.rows.isEmpty }
  var hasJapanese: Bool { cloud && !cloudJapanese.rows.isEmpty }
  var hasEnglish: Bool { cloud && !cloudEnglish.rows.isEmpty }

  func apply(_ catalog: [String: [String]]) {
    cloudThai = cloudThai.refreshed(with: catalog["th"] ?? [])
    cloudJapanese = cloudJapanese.refreshed(with: catalog["ja"] ?? [])
    cloudEnglish = cloudEnglish.refreshed(with: catalog["en"] ?? [])
    cloud = true
  }

  func ids(for language: StudyLanguage) -> [String] {
    if language == .thai && hasThai { return cloudThai.enabledIDs }
    if language == .japanese && hasJapanese { return cloudJapanese.enabledIDs }
    if language == .english && hasEnglish { return cloudEnglish.enabledIDs }
    let value =
      switch language {
      case .thai: thai
      case .japanese: japanese
      case .english: english
      }
    return value.split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
  }
}

struct WordAudioView: View {
  let session: AnkiSession
  @Query(sort: \LocalCard.updatedAt, order: .reverse) private var cards: [LocalCard]
  @Environment(\.modelContext) private var context
  @AppStorage("audio.endpoint") private var address = ""
  var sources = AudioSources()
  @State private var syncing = false
  @State private var error: String?
  @State private var checking = false
  @State private var version: String?
  @State private var checkError: String?

  @State private var setupCode = ""
  @State private var updating = false
  @State private var updated = false
  @State private var cloudError: String?

  private var automatic: URL? { AnkiDiscovery.audioEndpoint(for: session.endpoint) }
  private var hasServer: Bool {
    automatic != nil || !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func server() throws -> LocalAudioServer {
    try DesktopPronunciation.server(address: address, ankiEndpoint: session.endpoint)
  }

  private var outstanding: [LocalCard] { cards.filter { $0.audioRequest != nil } }

  var body: some View {
    Form {
      Section {
        if sources.cloud {
          Label("Connected", systemImage: "checkmark.icloud")
          Button("Update Index") { updating = true }
          if updated {
            Label("Index updated", systemImage: "checkmark.circle").foregroundStyle(.green)
          }
          Button("Disconnect", role: .destructive) {
            do {
              try CloudAudioSettings.disconnect()
              sources.cloud = false
              updated = false
              cloudError = nil
            } catch { cloudError = error.localizedDescription }
          }
        } else {
          SecureField("Setup code", text: $setupCode)
          Button("Connect and Download Index") { updating = true }
            .disabled(setupCode.isEmpty)
        }
        if updating {
          HStack {
            ProgressView()
            Text("Downloading index…")
          }
        }
      } header: {
        Text("Cloud Audio")
      } footer: {
        if let cloudError {
          Label(cloudError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        } else if sources.cloud {
          Text(
            "Mineki looks up words on this iPhone and downloads just the matching recordings."
          )
        } else {
          Text(
            "Connect a private server for Thai, Japanese and English. This iPhone stores the index and downloads recordings as needed."
          )
        }
      }
      .disabled(syncing || checking || updating)
      Section {
        if sources.hasThai {
          CloudSourceList(language: "Thai", order: sources.$cloudThai)
        } else {
          sourceField("Thai", sources.$thai)
        }
        if sources.hasJapanese {
          CloudSourceList(language: "Japanese", order: sources.$cloudJapanese)
        } else {
          sourceField("Japanese", sources.$japanese)
        }
        if sources.hasEnglish {
          CloudSourceList(language: "English", order: sources.$cloudEnglish)
        } else {
          sourceField("English", sources.$english)
        }
      } header: {
        Text("Sources for New Cards")
      } footer: {
        if sources.cloud {
          Text(
            "Tap a language to choose recordings. Mineki tries enabled sources in order until it finds a match."
          )
        } else {
          Text(
            "Enter installed source IDs in order, like paiboon or jpod,nhk16. Leave blank to skip a language. Map Word Audio to an Anki field to fetch clips automatically during Anki sync."
          )
        }
      }
      .disabled(syncing || updating)
      Section {
        TextField(
          automatic?.absoluteString ?? "https://desktop.example.ts.net:8443", text: $address
        )
        .accessibilityLabel("Audio server address").keyboardType(.URL)
        .onChange(of: address) {
          version = nil
          checkError = nil
        }
        Button(checking ? "Checking…" : "Check Connection") { checking = true }
          .disabled(!hasServer)
        if let version {
          Label(version, systemImage: "checkmark.circle").foregroundStyle(.green)
        }
      } header: {
        Text("Desktop Audio Server")
      } footer: {
        if let checkError {
          Label(checkError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        } else if let automatic {
          Text(
            "Leave blank to use \(SettingsView.computerName(automatic)) on port 8443. Forward this port to Local Audio Server with Tailscale Serve."
          )
        } else {
          Text(
            "Enter the private HTTPS address for Local Audio Server in Anki. Keep Anki open during sync."
          )
        }
      }
      .disabled(syncing || checking || updating)
      Section {
        LabeledContent("Waiting", value: "\(outstanding.filter { $0.wordAudioIssue == nil }.count)")
        LabeledContent("Downloaded", value: "\(cards.filter { $0.wordAudioFormat != nil }.count)")
        Button {
          syncing = true
        } label: {
          if syncing {
            HStack {
              ProgressView()
              Text("Syncing Word Audio…")
            }
          } else {
            Label("Sync Word Audio", systemImage: "arrow.triangle.2.circlepath")
          }
        }
        .disabled(
          checking || syncing || updating || outstanding.isEmpty || (!hasServer && !sources.cloud))
      } footer: {
        Text(
          "Downloads missing clips to this iPhone, including previous misses. This leaves queued and delivered Anki notes unchanged."
        )
      }
      let issues = outstanding.filter { $0.wordAudioIssue != nil }
      if !issues.isEmpty {
        Section("Unavailable") {
          ForEach(issues) { card in
            LabeledContent(card.word, value: card.wordAudioStatus)
          }
        }
      }
    }
    .textInputAutocapitalization(.never).autocorrectionDisabled()
    .navigationTitle("Word Audio")
    .navigationBarTitleDisplayMode(.inline)
    .task(id: updating) {
      guard updating else { return }
      defer { updating = false }
      cloudError = nil
      updated = false
      do {
        if sources.cloud {
          let languages = try await CloudAudioSettings.load().refresh()
          sources.apply(languages)
        } else {
          let languages = try await CloudAudioSettings.connect(setupCode)
          setupCode = ""
          sources.apply(languages)
        }
        updated = true
      } catch {
        if !Task.isCancelled { cloudError = error.localizedDescription }
      }
    }
    .task(id: checking) {
      guard checking else { return }
      defer { checking = false }
      checkError = nil
      version = nil
      do {
        version = try await server().checkConnection()
      } catch {
        if !Task.isCancelled { checkError = error.localizedDescription }
      }
    }
    .task(id: syncing) {
      guard syncing else { return }
      defer { syncing = false }
      do {
        // Finish cloud requests even when a desktop is unavailable.
        let cloudCards = outstanding.filter { $0.audioRequest.map(CloudAudio.handles) == true }
        try await Self.sync(cloudCards, in: context) {
          try await CloudAudioSettings.load().fetch($0)
        }
        let desktopCards = outstanding.filter { $0.audioRequest.map(CloudAudio.handles) == false }
        try await Self.sync(desktopCards, in: context) { try await server().fetch($0) }
      } catch {
        if !Task.isCancelled { self.error = error.localizedDescription }
      }
    }
    .alert(
      "Couldn’t Sync Word Audio",
      isPresented: Binding(
        get: { error != nil }, set: { if !$0 { error = nil } })
    ) {
      Button("OK") { error = nil }
    } message: {
      Text(error ?? "")
    }
  }

  private func sourceField(_ title: String, _ value: Binding<String>) -> some View {
    LabeledContent(title) {
      TextField("Off", text: value).multilineTextAlignment(.trailing).accessibilityLabel(title)
    }
  }

  static func sync(
    _ cards: [LocalCard], in context: ModelContext,
    fetch: (WordAudioRequest) async throws -> LocalAudioServer.Clip?
  ) async throws {
    for card in cards {
      try Task.checkCancellation()
      guard let request = card.audioRequest else { continue }
      let clip: LocalAudioServer.Clip?
      let issue: LocalCard.AudioIssue?
      do {
        clip = try await fetch(request)
        issue = clip == nil ? .noMatch : nil
      } catch LocalAudioServer.Failure.unsupportedFormat {
        clip = nil
        issue = .unsupported
      }
      try Task.checkCancellation()
      guard card.modelContext != nil, card.audioRequest == request else { continue }
      card.wordAudio = clip?.data
      card.wordAudioFormat = clip?.format.rawValue
      card.wordAudioIssue = issue
      do { try context.save() } catch {
        context.rollback()
        throw error
      }
    }
  }
}
