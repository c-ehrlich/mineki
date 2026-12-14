import MinekiCore
import SwiftData
import SwiftUI
import WordAudio

struct AudioSources: DynamicProperty {
  @AppStorage("audio.th") var thai = ""
  @AppStorage("audio.ja") var japanese = ""
  @AppStorage("audio.en") var english = ""

  func ids(for language: StudyLanguage) -> [String] {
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
      .disabled(syncing || checking)
      Section {
        sourceField("Thai", sources.$thai)
        sourceField("Japanese", sources.$japanese)
        sourceField("English", sources.$english)
      } header: {
        Text("Sources for New Cards")
      } footer: {
        Text(
          "Enter installed source IDs in order, like forvo or jpod,nhk16. Leave blank to skip a language. Map Word Audio to an Anki field to fetch clips automatically during Anki sync."
        )
      }
      .disabled(syncing)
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
        .disabled(checking || syncing || outstanding.isEmpty || !hasServer)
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
        let server = try server()
        try await Self.sync(outstanding, in: context) { try await server.fetch($0) }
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
