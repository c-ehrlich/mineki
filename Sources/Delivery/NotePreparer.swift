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
    var fields = note.draft.fields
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
          field: attachment.field, audio: .local(file))
        try await checkpoint.saveResolvedAudio(updated)
      }
      fields[attachment.field, default: ""] += "[sound:\(file.filename)]"
      if !files.contains(.audio(file)) { files.append(.audio(file)) }
    }

    if let photo = note.draft.photo {
      let separator = fields[photo.field, default: ""].isEmpty ? "" : "<br>"
      fields[photo.field, default: ""] += separator + "<img src=\"\(photo.file.filename)\">"
      files.append(photo.file)
    }

    return .ready(
      AnkiNote(
        deck: note.draft.deck, noteType: note.draft.noteType, fields: fields,
        tags: note.draft.tags + [note.deliveryTag, "mineki_captured_\(note.captureDay)"],
        files: files
      ))
  }
}
