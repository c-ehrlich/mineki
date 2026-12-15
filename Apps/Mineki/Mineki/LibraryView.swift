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
  let mobile: MobileDelivery
  let canResume: Bool
  let resume: (LocalCard) -> Void

  var body: some View {
    let sendable = cards.filter { mobile.destinationForLocalCard($0) != nil }
    NavigationStack {
      List {
        MobileBatchSection(mobile: mobile, cards: cards)
        if !sendable.isEmpty {
          Section {
            Button(
              sendable.count == 1 ? "Queue 1 Saved Card" : "Queue \(sendable.count) Saved Cards",
              systemImage: "tray.and.arrow.down"
            ) {
              do { try mobile.enqueue(sendable, in: context) } catch {
                self.error = error.localizedDescription
              }
            }.disabled(mobile.running)
          } footer: {
            Text(
              "Add iPhone-only cards to the AnkiMobile queue using the current fields for their languages. You can also queue an individual card below."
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
            WordAudioView()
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
        Text("This deletes the card and its media from Mineki. Notes already in Anki stay there.")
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

  @ViewBuilder private func section(_ title: String, _ items: [LocalCard]) -> some View {
    if !items.isEmpty {
      Section(title) {
        ForEach(items) { card in
          NavigationLink {
            CardDetail(mobile: mobile, card: card, canResume: canResume, resume: resume)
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
                if let delivery = card.delivery {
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
                mobile.running || card.mobileAttempt != nil
                  || (!canResume && card.isDraft))
          }
        }
      }
    }
  }
}

private struct DeliveryLabel: View {
  let delivery: LocalCard.Delivery

  var body: some View {
    switch delivery {
    case .phoneOnly:
      Label("On iPhone only", systemImage: "iphone").foregroundStyle(.secondary)
    case .previousDelivery:
      Label("Previous delivery", systemImage: "clock.arrow.circlepath").foregroundStyle(.secondary)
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
  let mobile: MobileDelivery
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
          if card.cloudRequest == nil && ids.isEmpty {
            Text("Set up Word Audio for this language or cancel the old request.").foregroundStyle(
              .secondary)
          }
          if !ids.isEmpty && ids != card.wordAudioSources {
            Button("Use Current Audio Sources") { requestAudio(ids) }
          }
          Button("Cancel Word Audio Request") { requestAudio([]) }
        } else if !ids.isEmpty {
          Button("Get Word Audio", systemImage: "speaker.wave.2") { requestAudio(ids) }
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
      if let delivery = card.delivery {
        let route = mobile.destinationForLocalCard(card)
        Section {
          DeliveryLabel(delivery: delivery).fixedSize(horizontal: false, vertical: true)
          if let route {
            LabeledContent("Deck", value: route.deck)
            Button("Queue for AnkiMobile", systemImage: "tray.and.arrow.down") {
              do { try mobile.enqueue([card], in: context) } catch {
                self.error = error.localizedDescription
              }
            }.disabled(mobile.running)
          } else if delivery == .mobileQueued, let destination = try? card.destination() {
            LabeledContent("Deck", value: destination.deck)
            LabeledContent("Note type", value: destination.noteType)
          } else if let id = card.mobileID, delivery == .mobileUncertain {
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
            }.disabled(mobile.running)
          }
        } footer: {
          if delivery == .mobileUncertain {
            Text(
              "Mineki didn’t receive confirmation. Search for the tag before marking it added. This card is excluded from retries."
            )
          } else if delivery == .previousDelivery {
            Text(
              "An earlier version of Mineki queued this card. Check Anki for the note. Mineki won’t send it again."
            )
          } else if delivery == .phoneOnly {
            if route != nil {
              Text("Uses the current \(card.language) fields. Send the card from Library.")
            } else {
              Text("Set up \(card.language) in Settings → AnkiMobile to queue this card.")
            }
          }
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
    do {
      try card.requestWordAudio(from: ids, in: context)
      if !ids.isEmpty {
        WordAudioCapture().finish(card, in: context, fetch: WordAudioCapture.fetch)
      }
    } catch {
      self.error = error.localizedDescription
    }
  }
}
