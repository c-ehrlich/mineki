import Dictionaries
import MinekiCore
import SwiftData
import Testing

@testable import Mineki

@MainActor
struct DefinitionChoicesTests {
  private func entry(_ source: String, _ lines: [String]) -> LookupEntry {
    LookupEntry(
      profile: LanguageProfile(language: .english, dictionaryIDs: [source]),
      word: Word(expression: "lift"),
      definitions: lines.map { Definition(dictionary: source, html: $0) })
  }

  @Test func multiSourceDefaultsAndIndividualLines() {
    let a = entry("A", ["raise", "move up"])
    let b = entry("B", ["raise", "give a ride"])
    var draft = CardDraft(language: .english, word: "lift")
    draft.choices = DefinitionChoices(entries: [a, b])
    #expect(draft.selected == ["raise", "move up"])
    #expect(draft.choices.checked.map(\.source) == ["A", "A"])
    let groups = draft.choices.groups
    draft.choices.toggle(groups[1])
    draft.choices.toggle([groups[0][0]])
    #expect(draft.choices.checked.map(\.source) == ["A", "B", "B"])
    #expect(draft.selected == ["move up", "raise", "give a ride"])
    draft.choices.toggle([groups[0][0]])
    #expect(draft.selected == ["raise", "move up", "give a ride"])
    draft.choices.toggle(groups[1])
    draft.choices.toggle(groups[0])
    #expect(draft.selected.isEmpty)
    draft.choices = DefinitionChoices(entries: [a, b], previous: draft.choices.selection)
    #expect(draft.selected.isEmpty)
    draft.changeLookup(word: "elevate", language: .english)
    #expect(draft.choices.selection == nil)
  }

  @Test func sharedWordingInSeparateEntriesSurvivesReranking() {
    let a = entry("A", ["raise", "move up"])
    let b = entry("A", ["raise", "increase"])
    var choices = DefinitionChoices(entries: [a, b])
    choices.toggle([choices.groups[1][0]])
    choices.toggle(choices.groups[0])
    let reordered = DefinitionChoices(entries: [b, a], previous: choices.selection)
    #expect(reordered.checked == [reordered.groups[0][0]])
  }

  @Test func savedChoicesSurviveReloadIncludingExplicitNone() throws {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: LocalCard.self, configurations: config)
    let context = container.mainContext
    let entries = [entry("A", ["raise", "increase"]), entry("B", ["raise", "elevate"])]
    var draft = CardDraft(language: .english, word: "lift")
    draft.choices = DefinitionChoices(entries: entries)
    draft.choices.toggle(draft.choices.groups[0])
    draft.choices.toggle([draft.choices.groups[1][0]])
    try LocalCard.save(draft, finishing: false, replacing: nil, in: context)
    let saved = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    var restored = DefinitionChoices(entries: entries, previous: saved.content.choices.selection)
    #expect(restored.checked.map(\.source) == ["B"])
    restored.toggle(restored.checked)
    draft.choices = restored
    try LocalCard.save(draft, finishing: false, replacing: saved, in: context)
    #expect(
      DefinitionChoices(entries: entries, previous: saved.content.choices.selection).checked.isEmpty
    )
    saved.selectedLines = nil
    saved.selected = ["raise", "an older sense"]
    let legacy = DefinitionChoices(entries: entries, previous: saved.content.choices.selection)
    #expect(legacy.checked.map(\.text) == saved.selected)
    #expect(legacy.groups.last?.first?.text == "an older sense")
  }
}
