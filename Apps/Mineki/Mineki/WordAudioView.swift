import MinekiCore
import SwiftData
import SwiftUI
import WordAudio

struct AudioSources: DynamicProperty {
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
    guard cloud else { return [] }
    switch language {
    case .thai: return cloudThai.enabledIDs
    case .japanese: return cloudJapanese.enabledIDs
    case .english: return cloudEnglish.enabledIDs
    }
  }
}

struct WordAudioView: View {
  @Query(sort: \LocalCard.updatedAt, order: .reverse) private var cards: [LocalCard]
  @Environment(\.modelContext) private var context
  var sources = AudioSources()
  @State private var syncing = false
  @State private var error: String?
  @State private var setupCode = ""
  @State private var updating = false
  @State private var cloudError: String?

  private var outstanding: [LocalCard] { cards.filter { $0.cloudRequest != nil } }

  var body: some View {
    Form {
      Section {
        if sources.cloud {
          Label("Connected", systemImage: "checkmark.icloud")
          Button("Disconnect", role: .destructive) {
            do {
              try CloudAudioSettings.disconnect()
              sources.cloud = false
              cloudError = nil
            } catch { cloudError = error.localizedDescription }
          }
        } else {
          SecureField("Setup code", text: $setupCode)
          Button("Connect") { updating = true }
            .disabled(setupCode.isEmpty)
        }
        if updating {
          HStack {
            ProgressView()
            Text("Connecting…")
          }
        }
      } header: {
        Text("Cloud Audio")
      } footer: {
        if let cloudError {
          Label(cloudError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        } else if sources.cloud {
          Text(
            "When you choose a word, Mineki sends it with its reading and source order to your private server to download a recording. You can play it before saving the card."
          )
        } else {
          Text(
            "Connect a private server for Thai, Japanese and English. Mineki sends each word and its reading to look up a recording."
          )
        }
      }
      .disabled(syncing || updating)
      if sources.cloud {
        Section {
          if sources.hasThai {
            CloudSourceList(language: "Thai", order: sources.$cloudThai)
          }
          if sources.hasJapanese {
            CloudSourceList(language: "Japanese", order: sources.$cloudJapanese)
          }
          if sources.hasEnglish {
            CloudSourceList(language: "English", order: sources.$cloudEnglish)
          }
        } header: {
          Text("Sources for New Cards")
        } footer: {
          Text(
            "Tap a language to choose recordings. Mineki tries enabled sources in order until it finds a match."
          )
        }
        .disabled(syncing || updating)
      }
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
          syncing || updating || outstanding.isEmpty || !sources.cloud)
      } footer: {
        Text(
          "Retry missing recordings for saved cards. Queued cards include the updated audio when you send them. Notes already in Anki stay unchanged."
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
    .task {
      // Pick up new sources on entry without resetting saved choices while offline.
      guard sources.cloud, let client = try? CloudAudioSettings.load(),
        let catalog = try? await client.sources(), !Task.isCancelled, sources.cloud
      else { return }
      sources.apply(catalog)
    }
    .task(id: updating) {
      guard updating else { return }
      defer { updating = false }
      cloudError = nil
      do {
        let catalog = try await CloudAudioSettings.connect(setupCode)
        setupCode = ""
        sources.apply(catalog)
      } catch {
        if !Task.isCancelled { cloudError = error.localizedDescription }
      }
    }
    .task(id: syncing) {
      guard syncing else { return }
      defer { syncing = false }
      do {
        try await Self.sync(outstanding, in: context, fetch: WordAudioCapture.fetch)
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

  static func sync(
    _ cards: [LocalCard], in context: ModelContext,
    fetch: (WordAudioRequest) async throws -> CloudAudio.Clip?
  ) async throws {
    for card in cards {
      await card.audioCapture?.value
      try Task.checkCancellation()
      guard let request = card.cloudRequest else { continue }
      let clip = try await fetch(request)
      try Task.checkCancellation()
      guard card.modelContext != nil, card.audioRequest == request else { continue }
      card.wordAudio = clip?.data
      card.wordAudioFormat = clip?.format.rawValue
      card.wordAudioIssue = clip == nil ? .noMatch : nil
      do { try context.save() } catch {
        context.rollback()
        throw error
      }
    }
  }
}
