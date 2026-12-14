import Foundation
import MinekiCore
import Testing

@testable import Outbox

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
  await #expect(throws: StorageError.missingMedia(.audio(file))) {
    try await reopened.enqueue(missing)
  }
}

@Test func staleQueueSnapshotsCannotUndoEditsOrDiscards() async throws {
  let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let app = try SQLiteOutbox(directory: root)
  let worker = try SQLiteOutbox(directory: root)
  let original = note()
  try await app.enqueue(original)
  var edited = original
  edited.draft.fields["Word"] = "edited"
  try await app.requeue(id: original.id, replacingDraft: edited.draft)
  #expect(try await worker.claim(original) == false)
  #expect(try await worker.claim(edited))
  #expect(try await app.claim(edited) == false)
  for state: DeliveryState in [
    .inFlight, .sent(ankiNoteID: 11), .needsVerification(expectedID: 11),
    .confirmed(ankiNoteID: 11),
  ] {
    try await worker.setState(state, for: original.id)
    await #expect(throws: StorageError.notEditable(original.id)) {
      try await app.discard(id: original.id)
    }
    await #expect(throws: StorageError.notEditable(original.id)) {
      try await app.requeue(id: original.id)
    }
  }
  let duplicate = note()
  try await app.enqueue(duplicate)
  try await worker.setState(.conflict("Duplicate in Anki"), for: duplicate.id)
  try await app.discard(id: duplicate.id)
  #expect(try await worker.claim(duplicate) == false)
  #expect(try await worker.item(id: duplicate.id) == nil)
}

@Test func cleanupProtectsSharedHistoryRecentAndUnmanagedFiles() async throws {
  let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let store = try SQLiteOutbox(directory: root)
  let source = root.appending(path: "source")
  try Data([1, 2]).write(to: source)
  let shared = try store.media.save(from: source, format: .m4a)
  let recent = try store.media.save(from: source, format: .mp3)
  let saved = try store.media.url(for: shared)
  let unrelated = saved.deletingLastPathComponent().appending(path: "mineki_other.m4a")
  try Data([3]).write(to: unrelated)
  for url in [saved, unrelated] {
    try FileManager.default.setAttributes(
      [.modificationDate: Date.distantPast], ofItemAtPath: url.path)
  }
  var first = note()
  first.draft.attachments = [AudioAttachment(field: "Recording", audio: .local(shared))]
  let second = CapturedNote(draft: first.draft)
  try await store.enqueue(first)
  try await store.enqueue(second)
  try await store.setState(.confirmed(ankiNoteID: 8), for: first.id)
  #expect(
    try await store.prune(confirmedBefore: .now.addingTimeInterval(-60), orphanedBefore: .now) == 0)
  #expect(try await store.history().map(\.note) == [first])
  #expect(try await store.prune(confirmedBefore: .now, orphanedBefore: .now) == 0)
  #expect(try await store.history().isEmpty)
  try await store.discard(id: second.id)
  #expect(try await store.prune(orphanedBefore: .now) == 1)
  #expect(throws: StorageError.missingMedia(.audio(shared))) { try store.media.url(for: shared) }
  #expect(try Data(contentsOf: unrelated) == Data([3]))
  #expect(try Data(contentsOf: store.media.url(for: recent)) == Data([1, 2]))
}

@Test func migrationKeepsV1HistoryAndLocksUncertainSends() async throws {
  let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let sent = note()
  let uncertain = note()
  let duplicate = note()
  do {
    let store = try SQLiteOutbox(directory: root)
    for value in [sent, uncertain, duplicate] { try await store.enqueue(value) }
    try await store.setState(.confirmed(ankiNoteID: 23), for: sent.id)
    try await store.setState(
      .conflict("Could not verify previously sent note 42"), for: uncertain.id)
    try await store.setState(.conflict("Duplicate in Anki"), for: duplicate.id)
    let db = try SQLite(url: root.appending(path: "Mineki.sqlite"))
    try db.run("ALTER TABLE notes DROP COLUMN confirmed_at")
    try db.run("PRAGMA user_version = 1")
  }
  let reopened = try SQLiteOutbox(directory: root)
  try await reopened.prune(confirmedBefore: Date.now.addingTimeInterval(-60), orphanedBefore: .now)
  #expect(try await reopened.history().map(\.note) == [sent])
  #expect(try await reopened.item(id: uncertain.id)?.state == .needsVerification(expectedID: 42))
  try await reopened.requeue(id: duplicate.id)
  #expect(try await reopened.item(id: duplicate.id)?.state == .pending)
}

@Test func photoCleanupKeepsReferencedJPEGsAcrossReopen() async throws {
  let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let app = try SQLiteOutbox(directory: root)
  #expect(throws: StorageError.invalidJPEG) { try app.media.saveJPEG(Data([1, 2, 3])) }
  let photo = PhotoAttachment(
    field: "Photo", id: try app.media.saveJPEG(Data([0xff, 0xd8, 0xff, 0xd9])))
  var captured = note()
  captured.draft.photo = photo
  try await app.enqueue(captured)
  let file = try app.media.url(for: photo.file)
  try FileManager.default.setAttributes(
    [.modificationDate: Date.distantPast], ofItemAtPath: file.path)
  let reopened = try SQLiteOutbox(directory: root)
  #expect(try await reopened.prune(orphanedBefore: .now) == 0)
  #expect(try reopened.media.url(for: photo.file) == file)
  try await reopened.discard(id: captured.id)
  #expect(try await reopened.prune(orphanedBefore: .now) == 1)
  #expect(throws: StorageError.missingMedia(photo.file)) { try app.media.url(for: photo.file) }
}
