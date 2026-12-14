#if os(macOS) || os(Linux)
  @testable import AnkiConnect
  import Composer
  import Delivery
  import Dictionaries
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif
  import MinekiCore
  import Outbox
  import Testing
  import WordAudio

  private struct NoMatch: WordAudioResolver {
    func resolve(_ request: WordAudioRequest) async throws -> AudioFile? { nil }
  }

  private struct Server {
    let endpoint: URL
    let directory: URL

    func client(_ store: SQLiteOutbox) -> HTTPAnkiClient {
      HTTPAnkiClient(endpoint: endpoint, key: "test-only", media: store.media)
    }

    func worker(_ store: SQLiteOutbox) -> DeliveryWorker {
      DeliveryWorker(client: client(store), store: store, resolver: NoMatch())
    }

    struct State: Decodable {
      let actions: [String]
      let audioQueries: [[String: [String]]]
      let media: [String: String]
      let notes: [String: Note]
      struct Note: Decodable {
        let fields: [String: String]
        let tags: [String]
      }
    }

    func state() async throws -> State {
      let (data, _) = try await URLSession.shared.data(from: endpoint.appending(path: "state"))
      return try JSONDecoder().decode(State.self, from: data)
    }

    func configure(fault: String? = nil, catalog: AnkiCatalog? = nil) async throws {
      struct Control: Encodable {
        let fault: String?
        let catalog: AnkiCatalog?
      }
      var request = URLRequest(url: endpoint.appending(path: "mock"))
      request.httpMethod = "POST"
      request.httpBody = try JSONEncoder().encode(Control(fault: fault, catalog: catalog))
      let (_, response) = try await URLSession.shared.data(for: request)
      try #require((response as? HTTPURLResponse)?.statusCode == 200)
    }
  }

  private func withServer(_ body: (Server) async throws -> Void) async throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [
      "python3", root.appending(path: "Tools/mock_anki.py").path,
      "--port", "0", "--key", "test-only", "--quiet",
    ]
    let output = Pipe()
    process.standardOutput = output
    try process.run()
    defer {
      if process.isRunning { process.terminate() }
      process.waitUntilExit()
    }
    let address = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    try #require(address.hasPrefix("http://127.0.0.1:"))
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    try await body(Server(endpoint: try #require(URL(string: address)), directory: directory))
  }

  private func thai(_ word: String = "แมว", _ attachments: [AudioAttachment] = []) -> CapturedNote {
    CapturedNote(
      draft: NoteDraft(
        language: .thai, deck: "Thai", noteType: "Vocabulary",
        fields: ["Word": word, "Meaning": "<b>cat</b>"],
        attachments: attachments))
  }

  @Test func basicFieldsKeepMediaOrderAcrossRestart() async throws {
    try await withServer { server in
      let store = try SQLiteOutbox(directory: server.directory)
      let desktop = try LocalAudioServer(endpoint: server.endpoint)
      let worker = DeliveryWorker(
        client: server.client(store), store: store,
        resolver: LocalAudioResolver(server: desktop, media: store.media))
      let catalog = try await worker.refreshCatalog()
      let preset = MiningPreset(
        name: "Thai", language: .thai, deck: "Thai", noteType: "Basic",
        templates: [
          "Front": "{{ word }}\n{{ word_audio }}",
          "Back": "{{ photo }}\n{{ definition }}\n{{ sentence_audio }}",
        ])
      let entry = LookupEntry(
        profile: LanguageProfile(language: .thai, dictionaryIDs: [], audioSourceIDs: ["forvo"]),
        word: Word(expression: "แมว"), definitions: [Definition(dictionary: "A", html: "cat")])
      let jpeg = try store.media.saveJPEG(Data([0xff, 0xd8, 0xff, 0xd9]))
      let image = "<img src=\"\(MediaFile.photo(jpeg).filename)\">"
      let audio = try store.media.save(Data([4, 5]), format: .m4a)
      let draft = try NoteComposer.draft(
        for: entry, preset: preset, catalog: catalog, recording: audio, photo: jpeg)
      let note = CapturedNote(draft: draft)
      try await store.enqueue(note)
      try await server.configure(fault: "storeMediaFile")
      await #expect(throws: AnkiError.http(503)) { try await worker.flush() }
      let reopened = try SQLiteOutbox(directory: server.directory)
      let saved = try #require(try await reopened.item(id: note.id)?.note.draft)
      guard case .local(let word) = saved.attachments.first?.audio else {
        Issue.record("Missing pronunciation checkpoint")
        return
      }
      try await server.worker(reopened).flush()
      let snapshot = try await server.state()
      #expect(snapshot.audioQueries.count == 1)
      #expect(snapshot.media.count == 3)
      #expect(
        snapshot.notes.values.first?.fields == [
          "Front": "แมว<br>[sound:\(word.filename)]",
          "Back": "\(image)<br>cat<br>[sound:\(audio.filename)]",
        ])
    }
  }

  @Test func repeatedMediaUploadsOnceAndCanSkipPronunciation() async throws {
    try await withServer { server in
      let store = try SQLiteOutbox(directory: server.directory)
      let worker = server.worker(store)
      let catalog = try await worker.refreshCatalog()
      let preset = MiningPreset(
        name: "Thai", language: .thai, deck: "Thai", noteType: "Basic",
        templates: [
          "Front": "{{ word }}\n{{ photo }}",
          "Back": "{{ word_audio }}\n{{ photo }}\n{{ sentence_audio }}",
        ])
      let entry = LookupEntry(
        profile: LanguageProfile(language: .thai, dictionaryIDs: [], audioSourceIDs: ["unknown"]),
        word: Word(expression: "แมว"), definitions: [])
      let jpeg = try store.media.saveJPEG(Data([0xff, 0xd8, 0xff, 0xd9]))
      let image = "<img src=\"\(MediaFile.photo(jpeg).filename)\">"
      let audio = try store.media.save(Data([4, 5]), format: .m4a)
      var draft = try NoteComposer.draft(
        for: entry, preset: preset, catalog: catalog, recording: audio, photo: jpeg)
      let note = CapturedNote(draft: draft)
      try await store.enqueue(note)
      try await worker.flush()
      draft.attachments.removeAll { $0.slot == .wordAudio }
      try await store.requeue(id: note.id, replacingDraft: draft)
      try await worker.flush()
      let snapshot = try await server.state()
      #expect(snapshot.actions.filter { $0 == "storeMediaFile" }.count == 2)
      #expect(
        snapshot.notes.values.first?.fields == [
          "Front": "แมว<br>\(image)", "Back": "\(image)<br>[sound:\(audio.filename)]",
        ])
    }
  }

  @Test(arguments: ["Photo", "Meaning"])
  func photoDeliveryRetriesWithTheSameJPEGAndOneImageTag(field: String) async throws {
    try await withServer { server in
      let store = try SQLiteOutbox(directory: server.directory)
      let jpeg = Data([0xff, 0xd8, 0xff, 1, 2, 3, 0xff, 0xd9])
      let photo = PhotoAttachment(field: field, id: try store.media.saveJPEG(jpeg))
      var note = thai()
      note.draft.photo = photo
      try await store.enqueue(note)
      try await server.configure(fault: "storeMediaFile")
      await #expect(throws: AnkiError.http(503)) { try await server.worker(store).flush() }
      #expect(try await server.state().notes.isEmpty)
      let reopened = try SQLiteOutbox(directory: server.directory)
      #expect(try await reopened.item(id: note.id) == OutboxItem(note: note, state: .pending))
      try await server.configure(fault: "afterAdd")
      await #expect(throws: AnkiError.http(503)) { try await server.worker(reopened).flush() }
      try await server.worker(reopened).flush()
      let state = try await server.state()
      #expect(state.actions.filter { $0 == "addNote" }.count == 1)
      #expect(
        state.media == [
          photo.file.filename: "e548f4fb1b116c93b36672b8c35429c3c20697b299a1a6b52de535046bd9695f"
        ])
      let expected =
        (field == "Meaning" ? "<b>cat</b><br>" : "") + "<img src=\"\(photo.file.filename)\">"
      #expect(state.notes.values.first?.fields[field] == expected)
      #expect(try await reopened.history().first?.note.draft == note.draft)
    }
  }

  @Test func missingPhotosAndRemovedFieldsBlockOnlyTheirOwnNote() async throws {
    try await withServer { server in
      let store = try SQLiteOutbox(directory: server.directory)
      var missing = thai("missing")
      let photo = PhotoAttachment(
        field: "Photo", id: try store.media.saveJPEG(Data([0xff, 0xd8, 0xff, 0xd9])))
      missing.draft.photo = photo
      try await store.enqueue(missing)
      try FileManager.default.removeItem(at: store.media.url(for: photo.file))
      var renamed = thai("renamed")
      renamed.draft.photo = PhotoAttachment(
        field: "OldPhoto", id: try store.media.saveJPEG(Data([0xff, 0xd8, 0xff, 0xd9])))
      try await store.enqueue(renamed)
      try await store.enqueue(thai())
      try await server.worker(store).flush()
      #expect(
        try await store.item(id: missing.id)?.state
          == .failed("Missing local media: \(photo.file.filename)"))
      #expect(
        try await store.item(id: renamed.id)?.state == .failed("Missing Anki field: OldPhoto"))
      let state = try await server.state()
      #expect(state.media.isEmpty)
      #expect(state.notes.count == 1)
    }
  }

  @Test func setupPreservesLastCompleteCatalogOnFailure() async throws {
    try await withServer { server in
      let store = try SQLiteOutbox(directory: server.directory)
      let unkeyed = HTTPAnkiClient(endpoint: server.endpoint, media: store.media)
      await #expect(throws: AnkiError.remote("valid api key must be provided")) {
        try await unkeyed.checkConnection()
      }
      try await server.client(store).checkConnection()
      let worker = server.worker(store)
      let first = try await worker.refreshCatalog()
      #expect(first.decks == ["English": 101, "Japanese": 102, "Thai": 103])
      #expect(
        first.noteTypes["JP Mining"]
          == .init(id: 202, fields: ["Expression", "Reading", "Meaning", "Voice"]))
      try await server.configure(
        fault: "modelFieldNames", catalog: AnkiCatalog(decks: [:], noteTypes: first.noteTypes))
      await #expect(throws: AnkiError.http(503)) { try await worker.refreshCatalog() }
      let reopened = try SQLiteOutbox(directory: server.directory)
      #expect(try await reopened.cachedCatalog() == first)
    }
  }

  @Test(arguments: ["addNote", "afterAdd", "push"])
  func interruptedDeliveryReconcilesAfterRestart(fault: String) async throws {
    try await withServer { server in
      let note: CapturedNote
      let file: AudioFile
      do {
        let store = try SQLiteOutbox(directory: server.directory)
        let source = server.directory.appending(path: "temp")
        try Data("abc".utf8).write(to: source)
        file = try store.media.save(from: source, format: .m4a)
        note = thai("แมว", [AudioAttachment(field: "Recording", audio: .local(file))])
        try await store.enqueue(note)
      }
      try await server.configure(fault: fault)
      do {
        let store = try SQLiteOutbox(directory: server.directory)
        await #expect(throws: AnkiError.http(503)) { try await server.worker(store).flush() }
        let expected: DeliveryState =
          fault == "push" ? .sent(ankiNoteID: 1_700_000_000_000) : .inFlight
        #expect(try await store.item(id: note.id)?.state == expected)
      }
      let store = try SQLiteOutbox(directory: server.directory)
      try await server.worker(store).flush()
      #expect(try await store.outstanding().isEmpty)
      #expect(try await store.item(id: note.id)?.state == .confirmed(ankiNoteID: 1_700_000_000_000))
      let state = try await server.state()
      let attempts = fault == "addNote" ? 2 : 1
      #expect(state.actions.filter { $0 == "addNote" }.count == attempts)
      #expect(state.actions.filter { $0 == "storeMediaFile" }.count == attempts)
      #expect(state.actions.contains("findNotes"))
      #expect(state.notes.count == 1)
      let stored = try #require(state.notes.values.first)
      #expect(stored.fields["Recording"] == "[sound:\(file.filename)]")
      #expect(stored.fields["Word"] == "แมว")
      #expect(stored.tags.contains(note.deliveryTag))
      #expect(
        state.media[file.filename]
          == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
  }

  @Test func invalidOrBlockedNotesDoNotPreventOtherDeliveries() async throws {
    try await withServer { server in
      let store = try SQLiteOutbox(directory: server.directory)
      let worker = server.worker(store)
      let initial = try await worker.refreshCatalog()
      var types = initial.noteTypes
      types["Vocabulary"] = .init(id: 201, fields: ["Word", "Meaning", "Sound"])
      try await server.configure(catalog: AnkiCatalog(decks: initial.decks, noteTypes: types))
      let request = WordAudioRequest.selected(source: "s3", key: "missing")
      let renamed = thai("1", [AudioAttachment(field: "Audio", audio: .pending(request))])
      let missing = thai("2", [AudioAttachment(field: "Sound", audio: .pending(request))])
      let invalid = thai("")
      let valid = thai()
      let duplicate = thai()
      for note in [renamed, missing, invalid, valid, duplicate] { try await store.enqueue(note) }
      try await worker.flush()
      #expect(try await store.item(id: renamed.id)?.state == .failed("Missing Anki field: Audio"))
      #expect(try await store.item(id: missing.id)?.state == .missingAudio(request))
      #expect(try await store.item(id: invalid.id)?.state == .failed("first field is empty"))
      #expect(
        try await store.item(id: valid.id)?.state == .confirmed(ankiNoteID: 1_700_000_000_000))
      #expect(try await store.item(id: duplicate.id)?.state == .conflict("Duplicate in Anki"))
      #expect(try await server.state().notes.count == 1)

      var withoutAudio = missing.draft
      withoutAudio.attachments = []
      try await store.requeue(id: missing.id, replacingDraft: withoutAudio)
      try await worker.flush()
      let repaired = try #require(try await store.item(id: missing.id))
      #expect(repaired.note.captureDay == missing.captureDay)
      #expect(repaired.state == .confirmed(ankiNoteID: 1_700_000_000_001))
      #expect(try await server.state().notes.count == 2)
      await #expect(throws: StorageError.notEditable(valid.id)) {
        try await store.requeue(id: valid.id, replacingDraft: valid.draft)
      }
    }
  }

  @Test func savedConnectionAndAutomaticRetryDeliverOnce() async throws {
    try await withServer { server in
      let store = try SQLiteOutbox(directory: server.directory)
      let config = try AnkiConnection(endpoint: server.endpoint, key: "test-only")
      #expect(!String(describing: config).contains("test-only"))
      let restored = try AnkiConnection(record: config.record())
      let worker = DeliveryWorker(
        client: restored.client(media: store.media), store: store, resolver: NoMatch())
      let coordinator = SyncCoordinator(worker: worker, retryDelays: [.zero])
      try await coordinator.sync()
      #expect(try await server.state().actions.isEmpty)
      try await store.enqueue(thai())
      try await server.configure(fault: "afterAdd")
      try await coordinator.sync()
      #expect(try await store.outstanding().isEmpty)
      #expect(try await server.state().actions.filter { $0 == "addNote" }.count == 1)
      #expect(try await store.history().count == 1)
    }
  }

  @Test func missingSentNoteRemainsProtectedOnSubsequentPasses() async throws {
    try await withServer { server in
      let store = try SQLiteOutbox(directory: server.directory)
      let worker = server.worker(store)
      let note = thai()
      try await store.enqueue(note)
      try await store.setState(.sent(ankiNoteID: 42), for: note.id)
      try await worker.flush()
      try await worker.flush()
      #expect(try await store.item(id: note.id)?.state == .needsVerification(expectedID: 42))
      #expect(try await server.state().notes.isEmpty)
    }
  }

  @Test func offlineBacklogFromAppAndExtensionDeliversInCaptureOrder() async throws {
    try await withServer { server in
      let count = 120
      do {
        let app = try SQLiteOutbox(directory: server.directory)
        let share = try SQLiteOutbox(directory: server.directory)
        try await withThrowingTaskGroup(of: Void.self) { group in
          for index in 0..<count {
            let store = index.isMultiple(of: 2) ? app : share
            group.addTask {
              let note = CapturedNote(
                capturedAt: Date(timeIntervalSince1970: Double(index)),
                draft: thai("คำ-\(index)").draft)
              try await store.enqueue(note)
            }
          }
          try await group.waitForAll()
        }
      }
      let reopened = try SQLiteOutbox(directory: server.directory)
      #expect(try await reopened.outstanding().count == count)
      try await server.worker(reopened).flush()
      #expect(try await reopened.outstanding().isEmpty)
      let snapshot = try await server.state()
      let words = snapshot.notes.sorted { $0.key < $1.key }.compactMap { $0.value.fields["Word"] }
      #expect(words == (0..<count).map { "คำ-\($0)" })
      #expect(snapshot.actions.first == "sync")
      #expect(snapshot.actions.last == "sync")
      #expect(snapshot.actions.filter { $0 == "sync" }.count == 2)
    }
  }

  @Test func inferredAudioServerMustIdentifyItselfBeforeReceivingWords() async throws {
    try await withServer { server in
      let desktop = try LocalAudioServer(endpoint: server.endpoint, verifyBeforeLookup: true)
      let profile = LanguageProfile(language: .thai, dictionaryIDs: [], audioSourceIDs: ["forvo"])
      let query = try #require(profile.pronunciationQuery(for: Word(expression: "แมว")))
      try await server.configure(fault: "wrongService")
      await #expect(throws: LocalAudioServer.Failure.invalidResponse) {
        try await desktop.fetch(.automatic(query))
      }
      #expect(try await server.state().audioQueries.isEmpty)
      try await server.configure()
      #expect(try await desktop.fetch(.automatic(query))?.format == .mp3)
    }
  }

  @Test func audioOutageKeepsRequestsPendingAndSyncsOtherCards() async throws {
    struct OfflineAudio: WordAudioResolver {
      func resolve(_ request: WordAudioRequest) async throws -> AudioFile? {
        throw LocalAudioServer.Failure.unreachable
      }
    }
    try await withServer { server in
      let store = try SQLiteOutbox(directory: server.directory)
      let worker = DeliveryWorker(
        client: server.client(store), store: store, resolver: OfflineAudio())
      let pending = AudioAttachment(
        field: "Audio", audio: .pending(.selected(source: "forvo", key: "cat.mp3")))
      let first = thai("แมว", [pending])
      let second = thai("กิน", [pending])
      try await store.enqueue(first)
      try await store.enqueue(second)
      try await store.enqueue(thai("น้ำ"))
      await #expect(throws: LocalAudioServer.Failure.unreachable) { try await worker.flush() }
      #expect(
        try await store.outstanding() == [
          OutboxItem(note: first, state: .pending), OutboxItem(note: second, state: .pending),
        ])
      let snapshot = try await server.state()
      #expect(snapshot.notes.count == 1)
      #expect(snapshot.notes.values.first?.fields["Word"] == "น้ำ")
      #expect(snapshot.actions.last == "sync")
    }
  }

  @Test func wordAudioWaitsForFlushAndSurvivesUploadFailure() async throws {
    try await withServer { server in
      let store = try SQLiteOutbox(directory: server.directory)
      let desktop = try LocalAudioServer(endpoint: server.endpoint)
      let worker = DeliveryWorker(
        client: server.client(store), store: store,
        resolver: LocalAudioResolver(server: desktop, media: store.media))
      let profile = LanguageProfile(language: .thai, dictionaryIDs: [], audioSourceIDs: ["forvo"])
      let query = try #require(profile.pronunciationQuery(for: Word(expression: "แมว")))
      let note = thai("แมว", [AudioAttachment(field: "Audio", audio: .pending(.automatic(query)))])
      try await store.enqueue(note)
      #expect(try await desktop.checkConnection() == "Local Audio Server v1.0 (mock)")
      #expect(try await server.state().audioQueries.isEmpty)

      try await server.configure(fault: "lookup")
      await #expect(throws: LocalAudioServer.Failure.http(503)) { try await worker.flush() }
      #expect(try await store.item(id: note.id)?.note.needsWordAudio == true)
      try await server.configure(fault: "storeMediaFile")
      await #expect(throws: AnkiError.http(503)) { try await worker.flush() }
      let item = try #require(try await store.item(id: note.id))
      guard case .local(let file) = item.note.draft.attachments.first?.audio else {
        Issue.record("Missing saved pronunciation")
        return
      }
      #expect(file.format == .mp3)
      #expect(try Data(contentsOf: store.media.url(for: file)) == Data("abc".utf8))
      let reopened = try SQLiteOutbox(directory: server.directory)
      // This worker has no audio source. It must reuse the checkpoint.
      try await server.worker(reopened).flush()
      let snapshot = try await server.state()
      #expect(snapshot.audioQueries.count == 2)
      #expect(snapshot.audioQueries.first == ["term": ["แมว"], "sources": ["forvo"]])
      #expect(snapshot.notes.values.first?.fields["Audio"] == "[sound:\(file.filename)]")
      #expect(snapshot.media.count == 1)
    }
  }

  @Test func localhostClipsUseTheConfiguredServerAndRejectOtherHosts() async throws {
    try await withServer { server in
      let desktop = try LocalAudioServer(endpoint: server.endpoint, verifyBeforeLookup: true)
      let profile = LanguageProfile(language: .thai, dictionaryIDs: [], audioSourceIDs: ["forvo"])
      let query = try #require(profile.pronunciationQuery(for: Word(expression: "แมว")))
      try await server.configure(fault: "localhost")
      let clip = try #require(try await desktop.fetch(.automatic(query)))
      #expect(clip.format == .mp3)
      #expect(clip.data == Data("abc".utf8))
      try await server.configure(fault: "remote")
      await #expect(throws: LocalAudioServer.Failure.invalidResponse) {
        try await desktop.fetch(.automatic(query))
      }
    }
  }

  @Test func desktopAudioUsesOrderedSourcesAndEscapesReadings() async throws {
    try await withServer { server in
      let desktop = try LocalAudioServer(endpoint: server.endpoint)
      let profile = LanguageProfile(
        language: .japanese, dictionaryIDs: [], audioSourceIDs: ["nhk16", "jpod"])
      let query = try #require(
        profile.pronunciationQuery(for: Word(expression: "猫 + &", reading: "ねこ+ #")))
      let clip = try await desktop.fetch(.automatic(query))
      #expect(clip?.format == .m4a)
      #expect(clip?.data == Data("abc".utf8))
      #expect(
        try await server.state().audioQueries.first == [
          "term": ["猫 + &"], "reading": ["ねこ+ #"], "sources": ["nhk16,jpod"],
        ])
    }
  }

  @Test func desktopAudioDistinguishesMissingAndInvalidResponses() async throws {
    try await withServer { server in
      let desktop = try LocalAudioServer(endpoint: server.endpoint)
      let profile = LanguageProfile(language: .thai, dictionaryIDs: [], audioSourceIDs: ["forvo"])
      func request(_ term: String) throws -> WordAudioRequest {
        .automatic(try #require(profile.pronunciationQuery(for: Word(expression: term))))
      }
      #expect(try await desktop.fetch(request("missing")) == nil)
      await #expect(throws: LocalAudioServer.Failure.unsupportedFormat) {
        try await desktop.fetch(request("opus"))
      }
      let store = try SQLiteOutbox(directory: server.directory)
      let resolver = LocalAudioResolver(server: desktop, media: store.media)
      #expect(try await resolver.resolve(request("opus")) == nil)
      await #expect(throws: LocalAudioServer.Failure.invalidResponse) {
        try await desktop.fetch(request("bad"))
      }
      await #expect(throws: LocalAudioServer.Failure.http(302)) {
        try await desktop.fetch(.selected(source: "forvo", key: "redirect.mp3"))
      }
      await #expect(throws: LocalAudioServer.Failure.http(404)) {
        try await desktop.fetch(.selected(source: "forvo", key: "broken.mp3"))
      }
    }
  }
#endif
