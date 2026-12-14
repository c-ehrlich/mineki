import SwiftData
import SwiftUI

struct LibraryView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var context
  @Query(sort: \LocalCard.updatedAt, order: .reverse) private var cards: [LocalCard]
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
      .toolbar { Button("Done") { dismiss() } }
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
      } message: { _ in
        Text("Its photo and recording will also be deleted.")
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
                Text(card.word.isEmpty ? "Untitled" : card.word).font(.headline)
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
              .disabled(!canResume && card.isDraft)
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
  @State private var audio = SentenceAudio()
  @State private var error: String?

  var body: some View {
    List {
      if let bytes = card.photo, let image = UIImage(data: bytes) {
        Image(uiImage: image).resizable().scaledToFit().listRowInsets(EdgeInsets())
          .accessibilityLabel("Context photo")
      }
      if card.recording != nil {
        SentenceControl(
          data: .constant(card.recording), error: $error, audio: audio, editable: false)
      }
      Section(card.language) {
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
    .navigationTitle(card.word.isEmpty ? "Untitled" : card.word)
    .alert(
      "Recording",
      isPresented: Binding(
        get: { error != nil }, set: { if !$0 { error = nil } })
    ) {
    } message: {
      Text(error ?? "")
    }
  }
}
