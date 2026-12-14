import Foundation
import MinekiCore
import Outbox
import Testing

private func note(at time: Double = 1) -> CapturedNote {
  CapturedNote(
    capturedAt: Date(timeIntervalSince1970: time),
    draft: NoteDraft(
      language: .thai, deck: "Thai", noteType: "Basic",
      fields: ["Word": "แมว", "Meaning": "cat's 🐈"]))
}

@Test func separateConnectionsPreserveOrderAndStates() async throws {
  let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let app = try SQLiteOutbox(directory: root)
  let share = try SQLiteOutbox(directory: root)
  let first = note()
  let second = note(at: 2)
  let third = note(at: 2)
  try await share.enqueue(second)
  try await app.enqueue(first)
  try await share.enqueue(third)
  try await app.setState(.inFlight, for: first.id)
  try await app.setState(.sent(ankiNoteID: 42), for: second.id)
  await #expect(throws: StorageError.self) { try await share.enqueue(first) }
  #expect(
    try await share.outstanding() == [
      OutboxItem(note: first, state: .inFlight),
      OutboxItem(note: second, state: .sent(ankiNoteID: 42)),
      OutboxItem(note: third, state: .pending),
    ])
  try await app.setState(.confirmed(ankiNoteID: 42), for: second.id)
  let reopened = try SQLiteOutbox(directory: root)
  #expect(try await reopened.outstanding().map(\.note.id) == [first.id, third.id])
  #expect(try await reopened.item(id: second.id)?.state == .confirmed(ankiNoteID: 42))
  let unknown = UUID()
  await #expect(throws: StorageError.missingNote(unknown)) {
    try await app.setState(.pending, for: unknown)
  }
}

@Test func checkpointAndSettingsSurviveReopen() async throws {
  let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let settings = MiningSettings(
    profiles: [LanguageProfile(language: .thai, dictionaryIDs: ["th-en"])],
    presets: [
      MiningPreset(
        name: "Thai", language: .thai, deck: "Thai", noteType: "Basic",
        expression: "Word", definition: "Meaning", recording: "Voice")
    ])
  var captured = note()
  let source = root.appending(path: "clip")
  let bytes = Data([1, 2, 3])
  let file: AudioFile
  do {
    let store = try SQLiteOutbox(directory: root)
    #expect(try await store.settings() == MiningSettings())
    try await store.saveSettings(settings)
    try bytes.write(to: source)
    file = try store.media.save(from: source, format: .mp3)
    try FileManager.default.removeItem(at: source)
    captured.draft.attachments = [
      AudioAttachment(field: "Voice", audio: .pending(.selected(source: "a", key: "b")))
    ]
    try await store.enqueue(captured)
    try await store.setState(.inFlight, for: captured.id)
    captured.draft.attachments[0] = AudioAttachment(field: "Voice", audio: .local(file))
    try await store.saveResolvedAudio(captured)
  }
  let reopened = try SQLiteOutbox(directory: root)
  #expect(try await reopened.settings() == settings)
  #expect(try await reopened.outstanding() == [OutboxItem(note: captured, state: .inFlight)])
  let saved = try reopened.media.url(for: file)
  #expect(try Data(contentsOf: saved) == bytes)
  try FileManager.default.removeItem(at: saved)
  let missing = captured
  await #expect(throws: StorageError.missingMedia(file)) { try await reopened.enqueue(missing) }
}
