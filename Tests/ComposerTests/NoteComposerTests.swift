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
    noteType: "JP",
    templates: [
      "Expression": "{{ word }}", "Definition": "{{ definition }}",
      "Reading": "{{ reading }}", "Recording": "{{ sentence_audio }}",
    ])
  let recording = AudioFile(format: .m4a)
  let draft = try NoteComposer.draft(
    for: entry, preset: preset, catalog: catalog, recording: recording)
  #expect(draft.fields["Expression"] == "猫 &amp; 犬")
  #expect(draft.fields["Reading"] == "ねこ &lt; いぬ")
  #expect(
    draft.attachments == [
      AudioAttachment(field: "Recording", audio: .local(recording), slot: .sentenceAudio)
    ])
  preset.templates["OldField"] = "{{ definition }}"
  #expect(throws: AnkiCatalog.MappingError.missingField("OldField")) {
    try NoteComposer.draft(for: entry, preset: preset, catalog: catalog)
  }
  preset.language = .english
  #expect(throws: AnkiCatalog.MappingError.wrongLanguage) {
    try NoteComposer.draft(for: entry, preset: preset, catalog: catalog)
  }
}

@Test func legacyPresetsPreservePhotoPlacementAndAudioOptIns() throws {
  let legacy = """
    {"id":"6a77c8d4-880c-4b3b-baa3-58aacf28a1e9","name":"My preset","language":"ja",
     "deck":"Japanese","noteType":"Basic","expression":"Front","definition":"Back",
     "photo":"Back","pronunciation":"Audio","recording":"Recording"}
    """
  let preset = try JSONDecoder().decode(MiningPreset.self, from: Data(legacy.utf8))
  #expect(
    preset.templates == [
      "Front": "{{ word }}", "Back": "{{ definition }}\n{{ photo }}",
      "Audio": "{{ word_audio }}", "Recording": "{{ sentence_audio }}",
    ])
  #expect(try JSONDecoder().decode(MiningPreset.self, from: JSONEncoder().encode(preset)) == preset)
}

@Test func templatesAreSinglePassAndSkipAbsentMedia() throws {
  let catalog = AnkiCatalog(
    decks: ["Japanese": 1],
    noteTypes: [
      "Basic": .init(id: 2, fields: ["Front", "Back"])
    ])
  var preset = MiningPreset(
    name: "Basic", language: .japanese, deck: "Japanese", noteType: "Basic",
    templates: [
      "Front": "{{word}} ({{ reading }})\r\n{{ word_audio }}",
      "Back":
        "{{ photo }}\n{{ definition }}\n<Context> {{ sentence }}\n{{ translation }}\n {{ sentence_audio }} ",
    ])
  let draft = try NoteComposer.draft(
    for: entry, preset: preset, catalog: catalog, sentence: "{{ photo }} & <cat>\n犬")
  #expect(draft.fields["Front"] == "猫 &amp; 犬 (ねこ &lt; いぬ)")
  #expect(
    draft.fields["Back"]
      == "<b>cat &amp; dog</b><br>&lt;Context&gt; {{ photo }} &amp; &lt;cat&gt;<br>犬")
  #expect(draft.localMedia.isEmpty)
  #expect(draft.attachments.isEmpty)
  preset.templates["Front"] = "  "
  #expect(throws: FieldTemplate.Failure.emptyFirstField("Front")) {
    try preset.compiled(in: catalog)
  }
}

@Test(arguments: ["{{ typo }}", "word }}", "{{ word", "{{}}", "{{#if photo}}", "{{ word\n}}"])
func malformedTemplatesAreRejected(_ source: String) {
  #expect(throws: FieldTemplate.Failure.self) { try FieldTemplate(source, field: "Back") }
}

@Test func defaultIncludesEveryLineOfFirstSourceAndRespectsClearing() throws {
  let composer = try NoteComposer(expressionField: "Word", definitionField: "Meaning")
  let example = LookupEntry(
    profile: entry.profile, word: entry.word,
    definitions: [
      Definition(dictionary: "A", html: "one"), Definition(dictionary: "A", html: "two"),
      Definition(dictionary: "B", html: "three"),
    ])
  #expect(
    composer.draft(for: example, deck: "Test", noteType: "Basic").fields["Meaning"] == "one<br>two")
  #expect(
    composer.draft(for: example, selecting: [], deck: "Test", noteType: "Basic").fields["Meaning"]
      == "")
}

@Test func singlePlaceholderIsAFieldMapping() {
  #expect(FieldTemplate.mapping("{{ sentence_audio }}") == .sentenceAudio)
  #expect(FieldTemplate.mapping("{{word}}") == .word)
  #expect(FieldTemplate.mapping("  {{ photo }} ") == .photo)
  #expect(FieldTemplate.mapping("") == nil)
  #expect(FieldTemplate.mapping("{{ word }}\n{{ word_audio }}") == nil)
  #expect(FieldTemplate.mapping("To: {{ word }}") == nil)
  #expect(FieldTemplate.mapping("{{ unknown }}") == nil)
}
