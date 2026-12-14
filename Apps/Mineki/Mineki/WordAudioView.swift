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
  let cards: [LocalCard]
  @Environment(\.modelContext) private var context
  @AppStorage("audio.endpoint") private var address = ""
  var sources = AudioSources()
  @State private var syncing = false
  @State private var error: String?

  private var outstanding: [LocalCard] { cards.filter { $0.audioRequest != nil } }

  var body: some View {
    Form {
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
        .disabled(syncing || outstanding.isEmpty || address.isEmpty)
      } footer: {
        Text(
          "Looks up saved words on your desktop, including previous misses. Photos and sentence recordings stay on this iPhone."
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
      Section {
        TextField("https://desktop.example.ts.net:8443", text: $address)
          .accessibilityLabel("Audio server address").keyboardType(.URL)
      } header: {
        Text("Desktop Audio Server")
      } footer: {
        Text(
          "Use the private HTTPS address for Local Audio Server in Anki. Keep Anki open during sync."
        )
      }
      .disabled(syncing)
      Section {
        sourceField("Thai", sources.$thai)
        sourceField("Japanese", sources.$japanese)
        sourceField("English", sources.$english)
      } header: {
        Text("Sources for New Cards")
      } footer: {
        Text(
          "Enter the add-on’s source IDs in priority order, separated by commas. For example, use forvo for a Thai collection or jpod,nhk16 for Japanese. Leave blank to skip a language."
        )
      }
      .disabled(syncing)
    }
    .textInputAutocapitalization(.never).autocorrectionDisabled()
    .navigationTitle("Word Audio")
    .navigationBarTitleDisplayMode(.inline)
    .task(id: syncing) {
      guard syncing else { return }
      defer { syncing = false }
      do {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)) else {
          throw LocalAudioServer.Failure.invalidEndpoint
        }
        let server = try LocalAudioServer(endpoint: url)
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
