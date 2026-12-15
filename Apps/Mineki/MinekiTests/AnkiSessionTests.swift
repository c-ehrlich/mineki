import AnkiConnect
import Foundation
import MinekiCore
import Outbox
import SwiftData
import Testing
import UIKit

@testable import Mineki

@MainActor
struct AnkiSessionTests {
  private let catalog = AnkiCatalog(
    decks: ["Thai": 11],
    noteTypes: [
      "Basic": .init(id: 22, fields: ["Front", "Back"]),
      "Vocabulary": .init(id: 21, fields: ["Word", "Meaning", "Sentence", "Voice", "Photo"]),
    ])
  private let preset = MiningPreset(
    name: "Daily", language: .thai, deck: "Thai",
    noteType: "Vocabulary",
    templates: [
      "Word": "{{ word }}", "Meaning": "{{ definition }}",
      "Voice": "{{ word_audio }}", "Sentence": "{{ sentence_audio }}",
    ])

  private func offlineSession(root: URL) async throws -> AnkiSession {
    let session = AnkiSession(root: root)
    let endpoint = try #require(URL(string: "http://127.0.0.1:18888/"))
    try await session.open(AnkiConnection(endpoint: endpoint), verify: false)
    try await session.store?.saveCatalog(catalog)
    await session.reload()
    return session
  }

  @Test func captureBeforeSetupStaysLocalAndPresetsAreScoped() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    let draft = CardDraft(word: "แมว")
    #expect(try session.export(draft) == nil)
    var invalid = preset
    invalid.templates["Word"] = "{{ invalid }}"
    await #expect(throws: FieldTemplate.Failure.unknown("Word", "invalid")) {
      try await session.setActive(invalid, for: .thai)
    }
    try await session.setActive(preset, for: .thai)
    #expect(try session.export(CardDraft(language: .english, word: "cat")) == nil)
    let restored = try await offlineSession(root: root)
    #expect(restored.active(.thai) == preset)
    try await restored.setActive(nil, for: .thai)
    #expect(try restored.export(draft) == nil)
    #expect(restored.settings.presets == [preset])
    #expect(restored.preset(for: .thai) == preset)
    #expect(restored.preset(for: .japanese) == nil)
  }

  @Test func interruptedHandoffRecoversExactlyOnceAndPreservesMedia() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    let config = ModelConfiguration(
      url: root.appending(path: "test.store"), cloudKitDatabase: .none)
    try await session.setActive(preset, for: .thai)
    var draft = CardDraft(
      word: " A & B ", choices: DefinitionChoices(saved: ["a < b", "two"].map(MeaningLine.saved)),
      meaning: "custom\nline",
      recording: Data([1, 2, 3]))
    let data = try #require(try session.export(draft, sources: ["one", "two"]))
    let export = try JSONDecoder().decode(CardExport.self, from: data)
    do {
      let container = try ModelContainer(for: LocalCard.self, configurations: config)
      let context = container.mainContext
      try LocalCard.save(draft, finishing: false, replacing: nil, export: data, in: context)
      let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
      #expect(card.pendingExport == nil)
      try LocalCard.save(
        draft, finishing: true, replacing: card, sources: ["one", "two"], export: data, in: context)
      try await session.setActive(nil, for: .thai)
      try await session.transfer(in: context)
      #expect(card.ankiID == export.note.id)
      #expect(card.ankiAudioField == "Voice")
      // Simulate termination after the SQLite commit but before acknowledging it in SwiftData.
      card.pendingExport = data
      card.ankiID = nil
      try context.save()
    }
    let restored = try await offlineSession(root: root)
    let reopened = try ModelContainer(for: LocalCard.self, configurations: config)
    let context = reopened.mainContext
    try await restored.transfer(in: context)
    let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    #expect(card.pendingExport == nil)
    #expect(card.ankiID == export.note.id)
    let store = try #require(restored.store)
    let items = try await store.outstanding()
    #expect(items.map(\.note) == [export.note])
    let note = export.note.draft
    #expect(note.fields == ["Word": "A &amp; B", "Meaning": "a &lt; b<br>two<br>custom<br>line"])
    guard case .pending(.automatic(let request)) = note.attachments.first?.audio,
      case .local(let file) = note.attachments.last?.audio
    else {
      Issue.record("Expected deferred pronunciation and local recording")
      return
    }
    #expect(request.sourceIDs == ["one", "two"])
    #expect(try Data(contentsOf: store.media.url(for: file)) == draft.recording)
    let voice = try store.media.save(Data([4, 5, 6]), format: .mp3)
    var downloaded = export.note
    downloaded.draft.attachments[0] = AudioAttachment(
      field: "Voice", audio: .local(voice), slot: .wordAudio)
    try await store.saveResolvedAudio(downloaded)
    try await restored.copyPronunciations(in: context)
    #expect(card.wordAudio == Data([4, 5, 6]))
    #expect(card.recording == draft.recording)
    draft.wantsWordAudio = false
    try await restored.setActive(preset, for: .thai)
    let skipData = try #require(try restored.export(draft, sources: ["one"]))
    let skip = try JSONDecoder().decode(CardExport.self, from: skipData)
    #expect(!skip.note.needsWordAudio)
  }

  @Test func cardSavedBeforeSetupCanBeSentLater() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    let container = try ModelContainer(
      for: LocalCard.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    let context = container.mainContext
    let draft = CardDraft(word: "กิน", sentence: "ฉันจะกิน", recording: Data([1, 2, 3]))
    try LocalCard.save(
      draft, finishing: true, replacing: nil, export: try session.export(draft), in: context)
    let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    #expect(session.delivery(of: card) == .phoneOnly)
    #expect(throws: SetupError.languageOff) { try session.send(card, sources: [], in: context) }
    #expect(card.pendingExport == nil)

    try await session.setActive(preset, for: .thai)
    try session.send(card, sources: ["one"], in: context)
    #expect(session.delivery(of: card) == .waiting)
    let export = try JSONDecoder().decode(
      CardExport.self, from: try #require(card.pendingExport))
    #expect(export.note.capturedAt == card.updatedAt)
    #expect(card.wordAudioSources == ["one"])

    try await session.transfer(in: context)
    await session.reload()
    #expect(card.ankiID == export.note.id)
    #expect(session.delivery(of: card) == .waiting)
    try session.send(card, sources: [], in: context)
    #expect(card.pendingExport == nil)
  }

  @Test(arguments: [AudioFile.Format.mp3, .m4a])
  func sendingDownloadedPronunciationUsesSavedBytes(format: AudioFile.Format) async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    let container = try ModelContainer(
      for: LocalCard.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = container.mainContext
    try LocalCard.save(
      CardDraft(word: "กิน"), finishing: true, replacing: nil, sources: ["forvo"], in: context)
    let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    let bytes = Data([4, 5, 6])
    try await WordAudioView.sync([card], in: context) { _ in .init(data: bytes, format: format) }
    try await session.setActive(preset, for: .thai)
    try session.send(card, sources: ["changed"], in: context)
    try await session.transfer(in: context)
    let store = try #require(session.store)
    let note = try #require(try await store.outstanding().first?.note)
    #expect(!note.needsWordAudio)
    guard case .local(let file) = note.draft.attachments.first?.audio else {
      Issue.record("Expected saved word audio")
      return
    }
    #expect(file.format == format)
    #expect(try Data(contentsOf: store.media.url(for: file)) == bytes)
  }

  @Test func failedSyncKeepsRetryingWithLongerWaits() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    // Nothing listens on this port, so every pass fails like an unreachable computer.
    let session = AnkiSession(
      root: root, retryDelays: [.milliseconds(100), .milliseconds(300)], deliveryRetryDelays: [])
    let endpoint = try #require(URL(string: "http://127.0.0.1:18888/"))
    try await session.open(AnkiConnection(endpoint: endpoint), verify: false)
    try await session.store?.saveCatalog(catalog)
    await session.reload()
    try await session.setActive(preset, for: .thai)
    let container = try ModelContainer(
      for: LocalCard.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    let context = container.mainContext
    let draft = CardDraft(word: "กิน")
    try LocalCard.save(
      draft, finishing: true, replacing: nil, export: try session.export(draft), in: context)

    await session.sync(in: context)
    #expect(session.issue?.hasPrefix("Couldn’t reach Anki.") == true)
    #expect(session.hasUndelivered)
    let first = try #require(session.lastAttempt)
    let firstWait = try #require(session.nextRetry).timeIntervalSince(first)
    #expect(firstWait > 0.05 && firstWait < 0.2)

    try await Task.sleep(for: .milliseconds(250))
    let second = try #require(session.lastAttempt)
    #expect(second > first)
    let secondWait = try #require(session.nextRetry).timeIntervalSince(second)
    #expect(secondWait > 0.2)
  }

  @Test func contextPhotoIsOptInAndUsesTheCapturedJPEG() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 16))
    let jpeg = renderer.jpegData(withCompressionQuality: 0.85) { ctx in
      UIColor.orange.setFill()
      ctx.fill(CGRect(x: 0, y: 0, width: 24, height: 16))
    }
    var draft = CardDraft(
      word: "มะม่วง", choices: DefinitionChoices(saved: [.saved("mango")]), photo: jpeg)
    func capture() throws -> CapturedNote {
      let bytes = try #require(try session.export(draft))
      return try JSONDecoder().decode(CardExport.self, from: bytes).note
    }
    try await session.setActive(preset, for: .thai)
    #expect(try capture().draft.photo == nil)
    var enabled = preset
    enabled.templates["Photo"] = "{{ photo }}"
    try await session.setActive(enabled, for: .thai)
    let note = try capture()
    let store = try #require(session.store)
    try await store.enqueue(note)
    let photo = try #require(note.draft.photo)
    #expect(photo.field == "Photo")
    #expect(note.draft.fields["Photo"] == nil)
    draft.photo = nil
    #expect(try capture().draft.photo == nil)
    enabled.templates["Photo"] = nil
    enabled.templates["Meaning"] = "{{ definition }}\n{{ photo }}"
    try await session.setActive(enabled, for: .thai)
    let reopened = try await offlineSession(root: root)
    #expect(reopened.active(.thai)?.destinations(for: .photo) == ["Meaning"])
    let restored = try #require(reopened.store)
    #expect(try await restored.item(id: note.id)?.note.draft.photo == photo)
    #expect(try Data(contentsOf: restored.media.url(for: photo.file)) == jpeg)
  }

  @Test func basicPresetFreezesTheSentenceAndKeepsBothAudioRoles() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    var basic = preset
    basic.noteType = "Basic"
    basic.templates = [
      "Front": "{{ word }}",
      "Back": "{{sentence}}\n{{translation}}\n{{ definition }}\n{{word_audio}}\n{{sentence_audio}}",
    ]
    try await session.setActive(basic, for: .thai)
    let draft = CardDraft(
      word: "แมว", sentence: "แมว < & >", translation: " A <cat> & {{word}} ",
      meaning: "cat", recording: Data([1, 2]))
    let data = try #require(try session.export(draft, sources: ["one"]))
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: LocalCard.self, configurations: config)
    let context = container.mainContext
    try LocalCard.save(draft, finishing: true, replacing: nil, export: data, in: context)
    try await session.transfer(in: context)
    let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    let store = try #require(session.store)
    var note = try #require(try await store.outstanding().first?.note)
    #expect(
      note.draft.renderedFields()["Back"]
        == "แมว &lt; &amp; &gt;<br>A &lt;cat&gt; &amp; {{word}}<br>cat")
    #expect(note.draft.attachments.map(\.slot) == [.wordAudio, .sentenceAudio])
    note.draft.attachments.removeFirst()
    try await store.requeue(id: note.id, replacingDraft: note.draft)
    try await session.copyPronunciations(in: context)
    #expect(card.wordAudio == nil)
  }

  @Test func desktopTransferReusesDownloadThatFinishedAfterSave() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    try await session.setActive(preset, for: .thai)
    let db = try ModelContainer(
      for: LocalCard.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = db.mainContext
    let draft = CardDraft(word: "แมว")
    let sources = ["cloud:paiboon"]
    let export = try #require(try session.export(draft, sources: sources))
    let card = try LocalCard.save(
      draft, finishing: true, replacing: nil, sources: sources, export: export, in: context)
    WordAudioCapture().finish(card, in: context) { _ in .init(data: Data([4, 5, 6]), format: .mp3) }
    try await session.transfer(in: context)
    let store = try #require(session.store)
    let id = try #require(card.ankiID)
    let item = try await store.item(id: id)
    let note = try #require(item?.note)
    #expect(!note.needsWordAudio)
    let media = try #require(note.draft.localMedia.first)
    #expect(try Data(contentsOf: store.media.url(for: media)) == Data([4, 5, 6]))
  }

  @Test func downloadedMP3IsLocalInPreviewAndDesktopExport() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    try await session.setActive(preset, for: .thai)
    let sources = ["cloud:paiboon"]
    var draft = CardDraft(word: "แมว")
    draft.download = DownloadedWord(
      request: try #require(draft.audioRequest(from: sources)),
      data: Data([1, 2, 3]), format: .mp3)
    let preview = try session.preview(draft, sources: sources)
    #expect(preview.fields.contains { $0.parts.contains(.wordAudio) })
    let bytes = try #require(try session.export(draft, sources: sources))
    let note = try JSONDecoder().decode(CardExport.self, from: bytes).note
    #expect(!note.needsWordAudio)
    let file = try #require(note.draft.localMedia.first)
    let store = try #require(session.store)
    let url = try store.media.url(for: file)
    #expect(url.pathExtension == "mp3")
    #expect(try Data(contentsOf: url) == draft.download?.data)
  }

  @Test func manualPronunciationSurvivesDraftAndOverridesDesktopAudio() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    try await session.setActive(preset, for: .thai)
    let store = try #require(session.store)
    let container = try ModelContainer(
      for: LocalCard.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = container.mainContext
    var draft = CardDraft(word: "แมว", recording: Data([1, 2]), pronunciation: Data([3, 4]))
    try LocalCard.save(draft, finishing: false, replacing: nil, in: context)
    let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    draft = card.content
    #expect(draft.pronunciation == Data([3, 4]))
    #expect(draft.recording == Data([1, 2]))
    for sources in [[], ["forvo"]] {
      let bytes = try #require(try session.export(draft, sources: sources))
      let note = try JSONDecoder().decode(CardExport.self, from: bytes).note
      #expect(!note.needsWordAudio)
      #expect(note.draft.attachments.map(\.slot) == [.wordAudio, .sentenceAudio])
      let media = note.draft.localMedia
      try #require(media.count == 2)
      #expect(try Data(contentsOf: store.media.url(for: media[0])) == draft.pronunciation)
      #expect(try Data(contentsOf: store.media.url(for: media[1])) == draft.recording)
    }
    try LocalCard.save(draft, finishing: true, replacing: card, sources: ["forvo"], in: context)
    #expect(card.wordAudio == draft.pronunciation)
    #expect(card.wordAudioFormat == "m4a")
    #expect(card.audioRequest == nil)
    var unmapped = preset
    unmapped.templates["Voice"] = nil
    try await session.setActive(unmapped, for: .thai)
    let bytes = try #require(try session.export(draft, sources: ["forvo"]))
    let note = try JSONDecoder().decode(CardExport.self, from: bytes).note
    #expect(note.draft.attachments.map(\.slot) == [.sentenceAudio])
    try await session.setActive(preset, for: .thai)
    draft.pronunciation = nil
    let automatic = try #require(try session.export(draft, sources: ["forvo"]))
    #expect(try JSONDecoder().decode(CardExport.self, from: automatic).note.needsWordAudio)
  }

  @Test func previewUsesMappedFieldsInCatalogOrderWithoutWritingOrSendingMedia() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = try await offlineSession(root: root)
    let store = try #require(session.store)
    var layout = preset
    layout.templates = [
      "Word": "{{ word }}\n{{word_audio}}",
      "Meaning": "{{photo}}\n{{definition}}\n{{sentence}}\n{{translation}}\n{{sentence_audio}}",
      "Voice": "{{word_audio}}",
    ]
    try await session.setActive(layout, for: .thai)
    var draft = CardDraft(
      word: "แมว", sentence: "แมว & <word>", translation: "The cat.", meaning: "<photo> & cat",
      photo: Data([0xff, 0xd8, 0xff, 0xd9]), recording: Data([9]))
    let preview = try session.preview(draft, sources: ["test"])
    #expect(preview.fields.map(\.id) == catalog.noteTypes["Vocabulary"]?.fields)
    #expect(
      preview.fields.map(\.parts) == [
        [.text("แมว"), .pendingPronunciation],
        [.photo, .text("<photo> & cat\nแมว & <word>\nThe cat."), .sentenceAudio],
        [], [.pendingPronunciation], [],
      ])
    draft.pronunciation = Data([1])
    let manual = try session.preview(draft, sources: [])
    #expect(manual.fields[0].parts == [.text("แมว"), .wordAudio])
    #expect(manual.fields[3].parts == [.wordAudio])
    draft.pronunciation = nil
    draft.wantsWordAudio = false
    #expect(try session.preview(draft, sources: ["test"]).fields[0].parts == [.text("แมว")])
    #expect(try await store.outstanding().isEmpty)
    let files = try #require(FileManager.default.enumerator(atPath: root.path))
    #expect(!files.compactMap { $0 as? String }.contains { $0.contains("Media/") })
  }
}
