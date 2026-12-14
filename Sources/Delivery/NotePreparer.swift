import AnkiConnect
import MinekiCore
import Outbox
import WordAudio

public struct NotePreparer: Sendable {
  public enum Result: Equatable, Sendable {
    case ready(AnkiNote)
    case noMatch(WordAudioRequest)
  }

  private let resolver: any WordAudioResolver
  private let checkpoint: any AudioCheckpoint

  public init(resolver: any WordAudioResolver, checkpoint: any AudioCheckpoint) {
    self.resolver = resolver
    self.checkpoint = checkpoint
  }

  /// Work on a copy. Only save durable file references, never rendered media markup.
  public func prepare(_ note: CapturedNote) async throws -> Result {
    var updated = note
    var legacySounds: [String: String] = [:]
    var media: [FieldTemplate.Token: String] = [:]
    var files: [MediaFile] = []

    for (index, attachment) in note.draft.attachments.enumerated() {
      let file: AudioFile
      switch attachment.audio {
      case .local(let local):
        file = local
      case .pending(let request):
        guard let resolved = try await resolver.resolve(request) else {
          return .noMatch(request)
        }
        file = resolved
        updated.draft.attachments[index] = AudioAttachment(
          field: attachment.field, audio: .local(file), slot: attachment.slot)
        try await checkpoint.saveResolvedAudio(updated)
      }
      let sound = "[sound:\(file.filename)]"
      if let slot = attachment.slot {
        media[slot] = sound
      } else {
        legacySounds[attachment.field, default: ""] += sound
      }
      if !files.contains(.audio(file)) { files.append(.audio(file)) }
    }

    for (field, sounds) in legacySounds { updated.draft.fields[field, default: ""] += sounds }
    if let photo = note.draft.photo {
      let image = "<img src=\"\(photo.file.filename)\">"
      if note.draft.mediaFields != nil {
        media[.photo] = image
      } else {
        let separator = updated.draft.fields[photo.field, default: ""].isEmpty ? "" : "<br>"
        updated.draft.fields[photo.field, default: ""] += separator + image
      }
      files.append(photo.file)
    }

    let fields = updated.draft.renderedFields(media: media)
    return .ready(
      AnkiNote(
        deck: note.draft.deck, noteType: note.draft.noteType, fields: fields,
        tags: note.draft.tags + [note.deliveryTag, "mineki_captured_\(note.captureDay)"],
        files: files
      ))
  }
}
