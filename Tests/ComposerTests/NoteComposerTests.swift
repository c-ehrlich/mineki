import Composer
import Dictionaries
import Foundation
import MinekiCore
import Testing

private let entry = LookupEntry(
  profile: LanguageProfile(language: .japanese, dictionaryIDs: ["A", "B"]),
  word: Word(expression: "猫 & 犬", reading: "ねこ < いぬ"),
  definitions: [
    Definition(dictionary: "A", html: "<b>cat &amp; dog</b>"),
    Definition(dictionary: "B", html: "pets"),
  ]
)

@Test func mapsLocalEntryToEditableFields() throws {
  let composer = try NoteComposer(
    expressionField: "Word", readingField: "Kana", definitionField: "Meaning")
  let draft = composer.draft(for: entry, deck: "Japanese", noteType: "Mining")
  #expect(
    draft.fields == [
      "Word": "猫 &amp; 犬", "Kana": "ねこ &lt; いぬ", "Meaning": "<b>cat &amp; dog</b>",
    ])
  let selected = composer.draft(
    for: entry, selecting: entry.definitions.reversed(), deck: "Japanese", noteType: "Mining"
  )
  #expect(selected.fields["Meaning"] == "pets<br><b>cat &amp; dog</b>")
}

@Test func overlappingFieldsCannotOverwriteOneAnother() {
  #expect(throws: NoteComposer.ConfigurationError.overlappingFields) {
    try NoteComposer(expressionField: "Word", readingField: "Word", definitionField: "Meaning")
  }
}

@Test func noSourcesSkipsAutomaticAudioAndAllowsRecording() throws {
  let profile = LanguageProfile(language: .thai, dictionaryIDs: ["th-en"])
  let entry = LookupEntry(
    profile: profile, word: Word(expression: "แมว"),
    definitions: [Definition(dictionary: "th-en", html: "cat")])
  let composer = try NoteComposer(expressionField: "Word", definitionField: "Meaning")
  var draft = composer.draft(
    for: entry, deck: "Thai", noteType: "Basic", automaticAudioField: "Audio")
  #expect(draft.language == .thai)
  #expect(draft.fields == ["Word": "แมว", "Meaning": "cat"])
  #expect(draft.attachments.isEmpty)
  draft.attachments.append(AudioAttachment(field: "Audio", audio: .local(AudioFile(format: .m4a))))
  #expect(!CapturedNote(draft: draft).needsWordAudio)
}

@Test func queuedAudioRetainsOriginalLanguageAndSourcePriority() throws {
  var profile = LanguageProfile(
    language: .english, dictionaryIDs: ["en-en"], audioSourceIDs: ["uk", "us"])
  let word = Word(expression: "read")
  let entry = LookupEntry(profile: profile, word: word, definitions: [])
  let composer = try NoteComposer(expressionField: "Word", definitionField: "Meaning")
  let draft = composer.draft(
    for: entry, deck: "English", noteType: "Basic", automaticAudioField: "Voice")
  let data = try JSONEncoder().encode(CapturedNote(draft: draft))
  profile.audioSourceIDs = []
  #expect(profile.pronunciationQuery(for: word) == nil)
  let note = try JSONDecoder().decode(CapturedNote.self, from: data)
  #expect(note.needsWordAudio)
  let attachment = try #require(note.draft.attachments.first)
  #expect(attachment.field == "Voice")
  guard case .pending(.automatic(let query)) = attachment.audio else {
    Issue.record("Expected a deferred English pronunciation")
    return
  }
  #expect(query.language == .english)
  #expect(query.sourceIDs == ["uk", "us"])
  #expect(query.word == word)
}

@Test func presetUsesCachedFieldsAndRejectsIncompatibleMappings() throws {
  let catalog = AnkiCatalog(
    decks: ["Japanese": 1],
    noteTypes: [
      "JP": .init(id: 2, fields: ["Expression", "Reading", "Definition", "Recording"])
    ])
  var preset = MiningPreset(
    name: "Vocabulary", language: .japanese, deck: "Japanese",
    noteType: "JP", expression: "Expression", definition: "Definition",
    reading: "Reading", recording: "Recording")
  let recording = AudioFile(format: .m4a)
  let draft = try NoteComposer.draft(
    for: entry, preset: preset, catalog: catalog, recording: recording)
  #expect(draft.fields["Expression"] == "猫 &amp; 犬")
  #expect(draft.fields["Reading"] == "ねこ &lt; いぬ")
  #expect(draft.attachments == [AudioAttachment(field: "Recording", audio: .local(recording))])
  preset.definition = "OldField"
  #expect(throws: AnkiCatalog.MappingError.missingField("OldField")) {
    try NoteComposer.draft(for: entry, preset: preset, catalog: catalog)
  }
  preset.language = .english
  #expect(throws: AnkiCatalog.MappingError.wrongLanguage) {
    try NoteComposer.draft(for: entry, preset: preset, catalog: catalog)
  }
}
