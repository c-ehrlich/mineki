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
Several analyses can share a lemma. Results are deterministic and unranked.
The caller owns segmentation, scanning, dictionary lookup and ranking.

## How Japanese analysis works

The grammar generates endings from consonant-stem vowel rows, vowel stems,
irregular paradigms and adjective forms. It indexes these by final character.
A breadth-first search can peel a further layer when the reconstructed form
has the class required by that auxiliary. For instance, an inflected completion
auxiliary can yield a godan verb in う, which in turn permits expansion of the
contracted じゃう form. The search deduplicates spelling and tag pairs and
stops at 128 candidates per span, including the original.

Tags use JMdict conventions. A dictionary is essential for rejecting unattested
roots. Short stems, homographs and compound boundaries are ambiguous. Coverage
of historical forms, dialect and spelling variants is partial. Bare adjective
stems require kanji or at least two hiragana. For kana-only spans beginning
with katakana, the engine also tries a hiragana analysis and projects the
resulting lemmas back to katakana. Supply normalized full-width text. The
engine tolerates clipped stems and some nonstandard polite endings, so short
inputs can produce extra plausible readings. For another language implement the public `Deinflector` protocol with
its own grammar and tag vocabulary.

## Provenance and license

The [MIT license](LICENSE) covers this directory only. The Swift implementation,
conjugation patterns and package tests were written for this package from
Japanese grammar. The tag strings serve as interoperability identifiers.
No existing deinflector source or rule tables were copied or translated.
The root Mineki target, Jiten, JL, Yomitan, dictionary entries and evaluation
corpora are outside this package. There are no bundled third-party notices.
