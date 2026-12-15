import MinekiCore
import SwiftUI

struct AnkiPreview: Identifiable {
  enum Part: Equatable {
    case text(String)
    case photo, wordAudio, sentenceAudio, pendingPronunciation
  }

  struct Field: Identifiable {
    let id: String
    let parts: [Part]
  }

  let id = UUID()
  let deck: String
  let noteType: String
  let fields: [Field]

  init(note: NoteDraft, fields: [String]) {
    deck = note.deck
    noteType = note.noteType
    // User input is escaped by the composer. Only these media tags and the
    // composer's line breaks can contain literal angle brackets.
    var media: [FieldTemplate.Token: String] = [:]
    if note.photo != nil { media[.photo] = "<photo>" }
    for attachment in note.attachments {
      if attachment.slot == .sentenceAudio {
        media[.sentenceAudio] = "<sentence>"
      } else if attachment.slot == .wordAudio {
        if case .pending = attachment.audio {
          media[.wordAudio] = "<pending>"
        } else {
          media[.wordAudio] = "<word>"
        }
      }
    }
    let values = note.renderedFields(media: media)
    self.fields = fields.map { Field(id: $0, parts: Self.parts(values[$0] ?? "")) }
  }

  private static func parts(_ html: String) -> [Part] {
    let tags: [String: Part] = [
      "photo": .photo, "word": .wordAudio,
      "sentence": .sentenceAudio, "pending": .pendingPronunciation,
    ]
    var result: [Part] = []
    let pieces = html.replacingOccurrences(of: "<br>", with: "\n").components(separatedBy: "<")
    for (index, piece) in pieces.enumerated() {
      var text = piece[...]
      if index > 0, let end = text.firstIndex(of: ">"), let media = tags[String(text[..<end])] {
        result.append(media)
        text = text[text.index(after: end)...]
      }
      let plain = text.trimmingCharacters(in: .newlines)
        .replacingOccurrences(of: "&lt;", with: "<")
        .replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&amp;", with: "&")
      if !plain.isEmpty { result.append(.text(plain)) }
    }
    return result
  }
}

struct AnkiPreviewView: View {
  let preview: AnkiPreview
  let draft: CardDraft
  @State private var audio = SentenceAudio()
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        Section {
          LabeledContent("Deck", value: preview.deck)
          LabeledContent("Note type", value: preview.noteType)
        } footer: {
          Text("These fields go to Anki. Your Anki card template controls the final layout.")
        }
        ForEach(preview.fields) { field in
          Section {
            if field.parts.isEmpty { Text("Empty").foregroundStyle(.secondary) }
            ForEach(field.parts.indices, id: \.self) { index in
              content(field.parts[index]).listRowSeparator(.hidden)
            }
          } header: {
            Text(field.id).textCase(nil)
          }
        }
      }
      .navigationTitle("Anki Preview")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
      .onDisappear { audio.stopPlaying() }
      .alert("Audio", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } }))
      {
        Button("OK") { error = nil }
      } message: {
        Text(error ?? "")
      }
    }
  }

  @ViewBuilder private func content(_ part: AnkiPreview.Part) -> some View {
    switch part {
    case .text(let text):
      Text(verbatim: text).textSelection(.enabled)
    case .photo:
      if let bytes = draft.photo, let image = UIImage(data: bytes) {
        Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("Context photo")
      }
    case .pendingPronunciation:
      Label("Word audio at sync", systemImage: "arrow.down.circle")
        .foregroundStyle(.secondary)
    case .wordAudio:
      SentenceControl(
        data: .constant(draft.pronunciation ?? draft.download?.data), error: $error, audio: audio,
        mode: .word)
    case .sentenceAudio:
      SentenceControl(
        data: .constant(draft.recording), error: $error, audio: audio, mode: .sentence)
    }
  }
}
