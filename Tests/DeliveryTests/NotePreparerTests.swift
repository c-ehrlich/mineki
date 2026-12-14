import AnkiConnect
import Delivery
import Foundation
import MinekiCore
import Outbox
import Testing
import WordAudio

private enum NetworkError: Error { case offline }

private actor Resolver: WordAudioResolver {
  let files: [String: AudioFile]
  let offline: Bool
  private(set) var requests: [WordAudioRequest] = []

  init(files: [String: AudioFile] = [:], offline: Bool = false) {
    self.files = files
    self.offline = offline
  }

  func resolve(_ request: WordAudioRequest) throws -> AudioFile? {
    requests.append(request)
    if offline { throw NetworkError.offline }
    switch request {
    case .automatic(let query): return files[query.word.expression]
    case .selected(_, let key): return files[key]
    }
  }
}

private actor Checkpoint: AudioCheckpoint {
  private(set) var saved: CapturedNote?
  func saveResolvedAudio(_ note: CapturedNote) { saved = note }
}

private func automaticRequest() throws -> WordAudioRequest {
  let profile = LanguageProfile(language: .japanese, dictionaryIDs: ["A"], audioSourceIDs: ["s3"])
  return .automatic(
    try #require(profile.pronunciationQuery(for: Word(expression: "猫", reading: "ねこ"))))
}
private let selected = Pronunciation(label: "Voice 2", source: "s3", key: "neko/2.mp3").request

private func capture(_ attachments: [AudioAttachment]) throws -> CapturedNote {
  let draft = NoteDraft(
    language: .japanese, deck: "Japanese", noteType: "Mining",
    fields: ["Word": "猫", "Audio": "Voice "],
    tags: ["Japanese"], attachments: attachments
  )
  // Already January 2 in Bangkok. Delivery may run days later in another time zone.
  return CapturedNote(
    capturedAt: Date(timeIntervalSince1970: 18 * 3600),
    timeZone: try #require(TimeZone(identifier: "Asia/Bangkok")), draft: draft
  )
}

@Test func offlineCaptureRoundTripsAndResumesWithoutRedownloading() async throws {
  let recording = AudioFile(format: .m4a)
  let pronunciation = AudioFile(format: .mp3)
  let note = try capture([
    AudioAttachment(field: "Audio", audio: .pending(selected)),
    AudioAttachment(field: "Recording", audio: .local(recording)),
  ])
  let restored = try JSONDecoder().decode(CapturedNote.self, from: JSONEncoder().encode(note))
  #expect(restored == note)
  #expect(restored.needsWordAudio)

  let resolver = Resolver(files: ["neko/2.mp3": pronunciation])
  let checkpoint = Checkpoint()
  let preparer = NotePreparer(resolver: resolver, checkpoint: checkpoint)
  let result = try await preparer.prepare(restored)
  guard case .ready(let rendered) = result else {
    Issue.record("Expected a complete note")
    return
  }
  #expect(rendered.fields["Audio"] == "Voice [sound:\(pronunciation.filename)]")
  #expect(rendered.fields["Recording"] == "[sound:\(recording.filename)]")
  #expect(rendered.files == [.audio(pronunciation), .audio(recording)])
  #expect(rendered.tags == ["Japanese", note.deliveryTag, "mineki_captured_1970-01-02"])

  let saved = try #require(await checkpoint.saved)
  #expect(!saved.needsWordAudio)
  #expect(saved.draft.fields == note.draft.fields)
  let retry = try await preparer.prepare(saved)
  #expect(retry == result)
  #expect(await resolver.requests == [selected])
}

@Test func preparesPhotoAndRecordingTogetherWithoutChangingDraft() async throws {
  let recording = AudioFile(format: .m4a)
  var note = try capture([AudioAttachment(field: "Recording", audio: .local(recording))])
  let photo = PhotoAttachment(field: "Photo", id: UUID())
  note.draft.photo = photo
  let preparer = NotePreparer(resolver: Resolver(offline: true), checkpoint: Checkpoint())
  let result = try await preparer.prepare(note)
  guard case .ready(let rendered) = result else {
    Issue.record("Expected a photo and recording")
    return
  }
  #expect(rendered.fields["Photo"] == "<img src=\"\(photo.file.filename)\">")
  #expect(rendered.fields["Recording"] == "[sound:\(recording.filename)]")
  #expect(rendered.files == [.audio(recording), photo.file])
  #expect(try await preparer.prepare(note) == result)
  #expect(note.draft.fields["Photo"] == nil)
}

@Test func noAudioRequestedNeedsNoNetwork() async throws {
  let note = try capture([])
  let resolver = Resolver(offline: true)
  let result = try await NotePreparer(resolver: resolver, checkpoint: Checkpoint()).prepare(note)
  guard case .ready(let rendered) = result else {
    Issue.record("Expected a text-only note")
    return
  }
  #expect(rendered.fields == note.draft.fields)
  #expect(await resolver.requests.isEmpty)
}

@Test func networkFailurePreservesTheRequest() async throws {
  let note = try capture([AudioAttachment(field: "Audio", audio: .pending(automaticRequest()))])
  let checkpoint = Checkpoint()
  let preparer = NotePreparer(resolver: Resolver(offline: true), checkpoint: checkpoint)
  await #expect(throws: NetworkError.offline) { try await preparer.prepare(note) }
  #expect(await checkpoint.saved == nil)
  #expect(note.needsWordAudio)
}

@Test func missingClipIsExplicitAndEarlierDownloadsSurvive() async throws {
  let note = try capture([
    AudioAttachment(field: "Audio", audio: .pending(automaticRequest())),
    AudioAttachment(field: "Audio", audio: .pending(selected)),
  ])
  let file = AudioFile(format: .mp3)
  let checkpoint = Checkpoint()
  let preparer = NotePreparer(resolver: Resolver(files: ["猫": file]), checkpoint: checkpoint)
  let result = try await preparer.prepare(note)
  #expect(result == .noMatch(selected))
  let saved = try #require(await checkpoint.saved)
  #expect(saved.needsWordAudio)
  #expect(saved.draft.attachments[0].audio == .local(file))
  #expect(saved.draft.attachments[1].audio == .pending(selected))
}
