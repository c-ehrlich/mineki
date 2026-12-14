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
  let canResume: Bool
  let resume: (LocalCard) -> Void

  var body: some View {
    NavigationStack {
      List {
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
            WordAudioView(cards: cards)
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
        "Couldn't Delete",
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
            CardDetail(card: card, canResume: canResume, resume: resume)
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
              }
              Spacer()
              if card.recording != nil {
                Image(systemName: "waveform").accessibilityLabel("Has sentence recording")
              }
            }
          }
          .swipeActions(allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { removing = card }
              .disabled(card.pendingExport != nil || (!canResume && card.isDraft))
          }
        }
      }
    }
  }
}

private struct CardDetail: View {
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
      "Audio",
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
