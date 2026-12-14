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

  @Test func minedWordFollowsTheFirstCheckedEntryAndResetsOnEdit() throws {
    let profile = LanguageProfile(language: .japanese, dictionaryIDs: ["test"])
    func entry(_ expression: String, _ reading: String, _ meaning: String) -> LookupEntry {
      LookupEntry(
        profile: profile, word: Word(expression: expression, reading: reading),
        definitions: [Definition(dictionary: "test", html: meaning)])
    }
    let see = entry("見る", "みる", "see")
    let examine = entry("診る", "みる", "examine")
    var draft = CardDraft(
      language: .japanese, word: "みた", sentence: "医者がみた。",
      choices: DefinitionChoices(entries: [see, examine]))
    draft.choices.toggle(draft.choices.groups[1])
    #expect(draft.minedWord == see.word)
    draft.choices.toggle(draft.choices.groups[0])
    #expect(draft.minedWord == examine.word)

    let container = try ModelContainer(
      for: LocalCard.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = container.mainContext
    try LocalCard.save(draft, finishing: false, replacing: nil, in: context)
    let card = try #require(try context.fetch(FetchDescriptor<LocalCard>()).first)
    #expect(card.word == "みた")
    #expect(card.content.minedWord == examine.word)
    try LocalCard.save(
      card.content, finishing: true, replacing: card, sources: ["test"], in: context)
    #expect(card.word == "診る")
    #expect(card.reading == "みる")
    #expect(card.sentence == draft.sentence)
    guard case .automatic(let query) = card.audioRequest else {
      Issue.record("Expected a pronunciation request")
      return
    }
    #expect(query.word == examine.word)
    draft.choices.toggle(draft.choices.groups[1])
    #expect(draft.selected.isEmpty)
    #expect(draft.minedWord == see.word)
    draft.changeLookup(word: " 手入力 ", language: .japanese)
    #expect(draft.minedWord == Word(expression: "手入力"))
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
