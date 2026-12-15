import SwiftData
import SwiftUI

struct LibraryView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var context
  @Query(sort: \LocalCard.updatedAt, order: .reverse) private var cards: [LocalCard]
  @AppStorage("studyLanguage") private var language = StudyLanguage.thai
  @State private var managing = false
  @State private var removing: LocalCard?
  @State private var error: String?
  @State private var sending = false
  var sources = AudioSources()
  let session: AnkiSession
  let canResume: Bool
  let resume: (LocalCard) -> Void

  private var phoneOnly: [LocalCard] { cards.filter { session.delivery(of: $0) == .phoneOnly } }
  private var sendable: [LocalCard] {
    phoneOnly.filter { card in
      StudyLanguage(rawValue: card.language).map { session.active($0) != nil } == true
    }
  }

  var body: some View {
    NavigationStack {
      List {
        MobileBatchSection(mobile: session.mobile, cards: cards)
        if session.endpoint != nil, cards.contains(where: { session.delivery(of: $0) == .waiting })
        {
          SyncStatus(session: session)
        }
        if session.endpoint != nil, !phoneOnly.isEmpty {
          Section {
            if !sendable.isEmpty {
              Button(
                sendable.count == 1
                  ? "Send 1 Card to Anki" : "Send \(sendable.count) Cards to Anki",
                systemImage: "tray.and.arrow.up", action: sendAll
              )
              .disabled(sending)
            }
          } footer: {
            Text(
              sendable.count == phoneOnly.count
                ? "Saved while Anki was off for their language. They use the language's current fields."
                : "Some cards were saved while Anki was off for their language. Turn on Anki for that language in Settings to send them."
            )
          }
        }
        section("Drafts", cards.filter(\.isDraft))
        section("Saved Cards", cards.filter { !$0.isDraft })
      }
      .overlay {
        if cards.isEmpty {
          ContentUnavailableView(
            "No Cards Yet", systemImage: "tray",
            description: Text("Cards and drafts you save on this iPhone will appear here."))
        }
      }
      .navigationTitle("Library")
      .sheet(isPresented: $managing) { DictionariesView(language: language) }
      .toolbar {
        ToolbarItemGroup(placement: .topBarLeading) {
          NavigationLink {
            WordAudioView(session: session)
          } label: {
            Label("Word Audio", systemImage: "speaker.wave.2")
          }
          Button("Dictionaries", systemImage: "books.vertical") { managing = true }
        }
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
      .alert(
        "Delete this capture?",
        isPresented: Binding(
          get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
      ) { card in
        Button("Delete", role: .destructive) {
          context.delete(card)
          do { try context.save() } catch {
            context.rollback()
            self.error = error.localizedDescription
          }
        }
        Button("Cancel", role: .cancel) {}
      } message: { card in
        Text(
          card.ankiID == nil
            ? "Its photo and recording will also be deleted."
            : "This deletes the local copy only. Manage the Anki note in the outbox or on your computer."
        )
      }
      .alert(
        "Library",
        isPresented: Binding(
          get: { error != nil }, set: { if !$0 { error = nil } })
      ) {
      } message: {
        Text(error ?? "")
      }
    }
  }

  private func sendAll() {
    sending = true
    defer { sending = false }
    do {
      for card in sendable {
        guard let language = StudyLanguage(rawValue: card.language) else { continue }
        try session.send(card, sources: sources.ids(for: language), in: context)
      }
    } catch { self.error = AnkiSession.message(error) }
    session.requestSync(in: context)
  }

  @ViewBuilder private func section(_ title: String, _ items: [LocalCard]) -> some View {
    if !items.isEmpty {
      Section(title) {
        ForEach(items) { card in
          NavigationLink {
            CardDetail(session: session, card: card, canResume: canResume, resume: resume)
          } label: {
            HStack(spacing: 12) {
              if let bytes = card.photo, let image = UIImage(data: bytes) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 52, height: 52)
                  .clipShape(RoundedRectangle(cornerRadius: 10))
              }
              VStack(alignment: .leading) {
                Text(card.displayTitle).font(.headline).lineLimit(2)
                Text(
                  "\(card.language) · \(card.updatedAt.formatted(.relative(presentation: .named)))"
                )
                .font(.subheadline).foregroundStyle(.secondary)
                if let delivery = session.delivery(of: card) {
                  DeliveryLabel(delivery: delivery).font(.caption)
                }
              }
              Spacer()
              if card.recording != nil {
                Image(systemName: "waveform").accessibilityLabel("Has sentence recording")
              }
            }
          }
          .swipeActions(allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { removing = card }
              .disabled(
                session.mobile.running || card.mobileAttempt != nil || card.pendingExport != nil
                  || (!canResume && card.isDraft))
          }
        }
      }
    }
  }
}

/// The last error and a manual retry, shown wherever cards are waiting to sync.
private struct SyncStatus: View {
  let session: AnkiSession
  @Environment(\.modelContext) private var context

  var body: some View {
    Section {
      if let issue = session.issue {
        Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
      }
      Button {
        session.requestSync(in: context)
      } label: {
        HStack {
          Label(
            session.syncing ? "Syncing…" : "Sync Now", systemImage: "arrow.triangle.2.circlepath")
          Spacer()
          if session.syncing { ProgressView() }
        }
      }
      .disabled(session.syncing)
    } footer: {
      if !session.syncing, let next = session.nextRetry {
        Text(
          "Mineki tries again at \(next.formatted(date: .omitted, time: .shortened)) and waits longer after each failed try."
        )
      }
    }
  }
}

private struct DeliveryLabel: View {
  let delivery: AnkiSession.Delivery

  var body: some View {
    switch delivery {
    case .phoneOnly:
      Label("On iPhone only", systemImage: "iphone").foregroundStyle(.secondary)
    case .waiting:
      Label("Waiting to sync", systemImage: "clock").foregroundStyle(.secondary)
    case .needsAttention:
      Label("Needs attention in Outbox", systemImage: "exclamationmark.triangle")
        .foregroundStyle(.orange)
    case .mobileQueued:
      Label("Queued for AnkiMobile", systemImage: "iphone").foregroundStyle(.secondary)
    case .mobileUncertain:
      Label("Check in AnkiMobile", systemImage: "questionmark.circle").foregroundStyle(.orange)
    case .mobileDuplicate:
      Label("Identical card skipped", systemImage: "equal.circle").foregroundStyle(.secondary)
    case .inAnki:
      Label("In Anki", systemImage: "checkmark.circle").foregroundStyle(.green)
    }
  }
}

private struct CardDetail: View {
  let session: AnkiSession
  let card: LocalCard
  let canResume: Bool
  let resume: (LocalCard) -> Void
  @Environment(\.modelContext) private var context
  var sources = AudioSources()
  @State private var audio = SentenceAudio()
  @State private var error: String?

  var body: some View {
    List {
      if let bytes = card.photo, let image = UIImage(data: bytes) {
        Image(uiImage: image).resizable().scaledToFit().listRowInsets(EdgeInsets())
          .accessibilityLabel("Context photo")
      }
      if card.recording != nil || !card.sentence.isEmpty {
        Section {
          if card.recording != nil {
            SentenceControl(
              data: .constant(card.recording), error: $error, audio: audio, mode: .sentence)
          }
          if !card.sentence.isEmpty {
            SentenceText(sentence: card.sentence, word: card.word).font(.title3).textSelection(
              .enabled)
            if let translation = card.translation, !translation.isEmpty {
              Text(translation).foregroundStyle(.secondary).textSelection(.enabled)
            }
          }
        }
      }
      if let clip = card.wordAudio {
        SentenceControl(
          data: .constant(clip), error: $error, audio: audio, mode: .word)
      } else if !card.isDraft, let language = StudyLanguage(rawValue: card.language) {
        let ids = sources.ids(for: language)
        if card.audioRequest != nil {
          LabeledContent("Word Audio", value: card.wordAudioStatus)
          if !ids.isEmpty && ids != card.wordAudioSources {
            Button("Use Current Audio Sources") { requestAudio(ids) }
          }
          Button("Cancel Word Audio Request") { requestAudio([]) }
        } else if !ids.isEmpty {
          Button("Get Word Audio at Next Sync", systemImage: "speaker.wave.2") { requestAudio(ids) }
        }
      }
      Section(card.language) {
        if let reading = card.reading, !reading.isEmpty {
          LabeledContent("Reading", value: reading)
        }
        ForEach(card.selected, id: \.self) { Text($0) }
        if !card.meaning.isEmpty { Text(card.meaning) }
        LabeledContent(
          "Saved", value: card.updatedAt.formatted(date: .abbreviated, time: .shortened))
      }
      if let delivery = session.delivery(of: card) {
        let language = StudyLanguage(rawValue: card.language)
        let preset = language.flatMap { session.active($0) }
        Section {
          if delivery == .mobileUncertain {
            DeliveryLabel(delivery: delivery)
          } else {
            LabeledContent("Anki") { DeliveryLabel(delivery: delivery) }
          }
          if delivery == .mobileQueued, let destination = try? card.destination() {
            LabeledContent("Deck", value: destination.deck)
            LabeledContent("Note type", value: destination.noteType)
          }
          if let id = card.mobileID, delivery == .mobileUncertain {
            let tag = MobileNote.tag(id)
            Text(tag).font(.caption.monospaced()).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
              .contextMenu {
                Button("Copy Tag", systemImage: "doc.on.doc") { UIPasteboard.general.string = tag }
              }
            if let url = try? MobileNote.url("search", ["query": "tag:" + tag]) {
              Link("Find Note in AnkiMobile", destination: url)
            }
            Button("I Found This Note") {
              card.mobileAdded = true
              card.mobileAttempt = nil
              do { try context.save() } catch {
                context.rollback()
                self.error = error.localizedDescription
              }
            }.disabled(session.mobile.running)
          }
          if delivery == .phoneOnly, session.endpoint != nil {
            Button("Send to Anki", systemImage: "tray.and.arrow.up") {
              do {
                try session.send(
                  card, sources: language.map { sources.ids(for: $0) } ?? [], in: context)
                session.requestSync(in: context)
              } catch { self.error = AnkiSession.message(error) }
            }
            .disabled(preset == nil)
          }
        } footer: {
          if delivery == .mobileUncertain {
            Text(
              "Mineki didn’t receive confirmation. Search for the tag before marking it added. This card is excluded from retries."
            )
          } else if delivery == .phoneOnly {
            if session.endpoint == nil {
              Text("Set up sync in Settings to send this card to Anki.")
            } else if let preset {
              Text("Sends to the \(preset.deck) deck with the current \(card.language) fields.")
            } else {
              Text("Turn on Anki for \(card.language) in Settings to send this card.")
            }
          }
        }
        if delivery == .waiting, session.endpoint != nil {
          SyncStatus(session: session)
        }
      }
      if card.isDraft {
        Section {
          Button("Resume Draft") { resume(card) }.disabled(!canResume)
        } footer: {
          if !canResume { Text("Save or clear the current card before resuming a draft.") }
        }
      }
    }
    .navigationTitle(card.displayTitle)
    .alert(
      "Couldn't Finish",
      isPresented: Binding(
        get: { error != nil }, set: { if !$0 { error = nil } })
    ) {
    } message: {
      Text(error ?? "")
    }
  }

  private func requestAudio(_ ids: [String]) {
    do { try card.requestWordAudio(from: ids, in: context) } catch {
      self.error = error.localizedDescription
    }
  }
}
