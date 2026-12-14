import Composer
import Dictionaries
import MinekiCore
import Testing

private let entry = LookupEntry(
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
