# MinekiDeinflection

A standalone Swift 6 library for recovering dictionary spellings from a single
span. Run `swift test --package-path Packages/Deinflection` from the monorepo.
The package has no dependencies, resource files, network access or build plugins.

Use `.package(path: "Packages/Deinflection")` from the root manifest and
`.product(name: "MinekiDeinflection", package: "Deinflection")` in a consuming
target. Alternatively, use this directory as a standalone package checkout.

```swift
import MinekiDeinflection

let japanese: any Deinflector = JapaneseDeinflector()
let forms = japanese.candidates(for: "叫んじまった")
let recovered = forms.contains(Candidate(lemma: "叫ぶ", partOfSpeech: "v5b"))
```

Empty input returns no candidates. Otherwise the unchanged span comes first with
a nil tag. Match that spelling against any dictionary entry. For all subsequent
candidates require both a matching spelling or reading and a compatible tag.
Several analyses can share a lemma. This low-level API remains deterministic
and unranked.

## Ranked dictionary lookup

Supply a local spelling or reading index. The closure returns the tags for the
requested key across its entries and an optional common-word flag. Return nil
for unknown keys. Use specific JMdict tags such as v5b, v1 and vs-i.

```swift
let dictionary = [
  "叫ぶ": JapaneseEntry(spelling: "叫ぶ", tags: ["v5b"], common: true)
]
let matches = JapaneseDeinflector().lookup("叫んじゃった。", includingPrefixes: true) {
  dictionary[$0]
}
// matches.first?.span is "叫んじゃった" and its entry spelling is "叫ぶ".
```

Lookup filters analyses against the supplied POS tags (adj-i also accepts
adj-ix), then ranks the remaining spellings by grammatical evidence and
dictionary priority. For example, an irregular verb can explain a sound
change that also suggests a less likely regular verb. An unchanged noun
competes with a possible verb stem. The ranking is heuristic and has no
sentence context. Lexicographic order breaks ties. Use `ranked(_:for:)` for
an existing list of validated entries.

When no ordinary analysis of a span passes dictionary filtering, lookup
can retry a short tokenizer fragment. This covers a three-hiragana stem
ending in ら and a single kanji followed by さ before a passive. The extra
forms still require a matching verb class. For a custom lookup pipeline,
call `fragmentCandidates(for:)` only after all `candidates(for:)` fail for
that span, before deduplicating hits across prefixes.

By default only the complete span is considered. For a short window starting
at a known word boundary, prefix scanning visits nonempty Swift character
prefixes longest first. The longest accepted match wins for each spelling.
The closure runs at most once per key per call, including misses. Errors
propagate. Callers own segmentation and dictionary data.

## When the word ending is unknown

Use `lookupWindow` on a short slice that starts at the word of interest.
It can rank a lexical unit ahead of a longer phrase. For example, a reader
looking up the first word in 予約しました may want the verbal noun 予約.

```swift
let index = [
  "予約": JapaneseEntry(spelling: "予約", tags: ["n", "vs"], common: true),
  "予約する": JapaneseEntry(spelling: "予約する", tags: ["vs-i"], common: true),
]
let hits = JapaneseDeinflector().lookupWindow("予約しました。") { index[$0] }
// 予約 comes first, with 予約する still available.
```

The method considers the same validated spellings as prefix lookup and
queries each key at most once. It can promote one result and return its
shorter matched span. The remaining spellings retain their relative order.
The heuristic looks at conjugations, following particles, script changes
and noun components. It can split a useful compound. Use
`lookup(_:includingPrefixes:entry:)` with `includingPrefixes: true` when
the longest available span should win. For custom candidate sources,
`rankedWindow(_:in:)` expects validated hits in longest-first order with
each span already ranked. Include repeated spellings across spans.

## Adding dictionary coverage

If your primary index lacks a key, you can supply records from a second
lexicon with UniDic-style POS metadata. Pass the dictionary form and all
six fields of each matching record, including conjugation type and form.

```swift
let records = [
  JapaneseHeadword(
    dictionaryForm: "結べる",
    fields: ["動詞", "一般", "*", "*", "下一段-バ行", "終止形-一般"])
]
let secondary = ["結べる": records]
let moreMatches = JapaneseDeinflector().lookup("結べなかった") { key in
  dictionary[key] ?? JapaneseEntry(spelling: key, headwords: secondary[key] ?? [])
}
```

The adapter accepts exact dictionary forms and combines supported tags.
It ignores inflected surface records, so the caller still needs to generate
the lemma. It handles nouns, adjectival nouns, i-adjectives and the main
modern verb classes. Classical verbs can match literally. The mapping is
coarser than JMdict for irregular subclasses. Keep the primary entry when
both dictionaries have the key. Callers supply the sources and any links
to readings or definitions. No fallback lexicon is enabled by default.

## Repeated lookups

For repeated spans, create one engine and reuse it across calls.

```swift
let reader = JapaneseDeinflector(cacheCapacity: 512)
let first = reader.candidates(for: "急いだ")
let again = reader.candidates(for: "急いだ")
```

The default initializer keeps no cross-call state. A positive capacity enables
a thread-safe cache shared by copies of the engine. It retains up to that many
candidate lists in insertion order, skipping inputs over 128 UTF-8 bytes.
The key preserves exact input bytes, including decomposed kana. Both lookup
and candidate generation reuse these lists. The dictionary closure still
runs on each lookup, so dictionary updates and errors remain visible.
The cache costs memory and adds work on first visits. Release all copies to
discard the stored text.

## How Japanese analysis works

The grammar generates endings from consonant-stem vowel rows, vowel stems,
irregular paradigms and adjective forms. A reversed trie indexes the suffixes.
A breadth-first search can peel a further layer when the reconstructed form
has the class required by that auxiliary. For instance, an inflected completion
auxiliary can yield a godan verb in う, which in turn permits expansion of the
contracted じゃう form. The search deduplicates spelling and tag pairs and
stops at 128 candidates per span, including the original.

Tags use JMdict conventions. A dictionary is essential for rejecting unattested
roots. Short stems, homographs and compound boundaries are ambiguous. Coverage
of historical forms, dialect and spelling variants is partial. Bare adjective
stems require kanji or at least two kana. For clipped godan a-row stems the
engine requires kanji or at least three kana, with four for hiragana-only
stems ending in ら. Shorter readings often collide with complete nouns.
For kana-only spans beginning with katakana, the engine also tries a hiragana analysis and projects the
resulting lemmas back to katakana. Supply normalized full-width text. The
engine tolerates clipped stems and some nonstandard polite endings, so short
inputs can produce extra plausible readings. For another language implement
the public `Deinflector` protocol with its own grammar and tag vocabulary.

## Provenance and license

The [MIT license](LICENSE) covers this directory only. The Swift implementation,
conjugation patterns and package tests were written for this package from
Japanese grammar. The tag strings serve as interoperability identifiers.
No existing deinflector source or rule tables were copied or translated.
The root Mineki target, Jiten, JL, Yomitan, dictionary entries and evaluation
corpora are outside this package. There are no bundled third-party notices.
