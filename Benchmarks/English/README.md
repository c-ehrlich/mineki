# Offline English lookup

Run from the repository root with Swift 6 and Python 3.9+. Swift tests build
small original ZIPs in a temporary directory. The larger evaluation needs a
user-supplied English Yomitan v3 ZIP and external treebanks. Keep these data,
the derived SQLite file and any error logs outside the checkout.

## Reproduce the evaluation

The commands below use the exact revisions measured here. Substitute another
dictionary to test how much its form links help. Use a separate empty database
per archive. The runner enables every English dictionary in that database.

```sh
D=$(mktemp -d)
swift test --filter DictionariesTests
swift build -c release --product EnglishBenchmark

curl -fLsS https://huggingface.co/datasets/daxida/wty-release/resolve/5b99342dc0c3e05f1efb7ea1d6c78004a600096d/latest/dict/en/en/wty-en-en.zip -o "$D/en.zip"
for split in dev test; do
  curl -fLsS "https://raw.githubusercontent.com/UniversalDependencies/UD_English-EWT/491be069d36e378f67c29f183699eea88308ea42/en_ewt-ud-$split.conllu" -o "$D/$split.conllu"
done
curl -fLsS https://raw.githubusercontent.com/UniversalDependencies/UD_English-PUD/a697bab43d4111073356de0df5802488bca3de7e/en_pud-ud-test.conllu -o "$D/pud.conllu"
shasum -a 256 "$D/en.zip"

.build/release/EnglishBenchmark "$D/en.db" "$D/en.zip"
python3 Benchmarks/English/benchmark.py "$D/en.db" Benchmarks/English/gold.tsv
python3 Benchmarks/English/benchmark.py "$D/en.db" "$D/dev.conllu" --errors "$D/errors.jsonl"
python3 Benchmarks/English/benchmark.py "$D/en.db" "$D/test.conllu"
python3 Benchmarks/English/benchmark.py "$D/en.db" "$D/pud.conllu"
python3 Benchmarks/English/benchmark.py "$D/en.db" "$D/pud.conllu" --no-apple
```

The English WTY 2026.12.13 ZIP had SHA-256
`7a0e508a1f51a50970ba7c83e05e9f34ec8ceb3aa1903a0362310bf41891ee53`.
The runner sends only the sentence and tap or selection to the same actor
used by the app. Only the Python scorer sees the expected answers.
To compare changes, keep a copy of a release executable and pass its path
to `--runner` with the same inputs and a compatible database.

## Scope and scoring

- Tune with EWT dev and [the 49 authored cases](gold.tsv). The EWT test
  split was used in earlier feasibility research. English PUD, with news
  and Wikipedia text, was reserved until after tuning. Its lemmas were
  generated automatically. Future tuning needs a new independent check.
- Align each sentence to its original text. Skip multiword token internals
  and empty nodes. No sentences failed alignment in these revisions.
  Tap the middle UTF-16 unit of each alphabetic noun, adjective, adverb,
  verb or auxiliary with an alphabetic lemma. Separate changed forms from
  unchanged controls using lowercase comparison.
- Test `compound:prt` verbs separately. Tap the start of both the verb
  and the following particle. Require a single range for adjacent words
  or two exact ranges for separated words. These annotations cover a subset
  of English expressions. Some dictionary phrases conflict with word-level
  gold annotations. A correct headword can still have a wrong sense.
- For authored cases, tap every UTF-16 unit in each bracketed span and also
  select each single span. Compare case-sensitive headwords against the
  pipe-separated accepted answers. Repeated taps on a word are correlated.
- `span` scores the first result's exact ranges. `top1`, `top3` and `any`
  score distinct headwords. `joint` and `joint3` require both the headword and
  ranges in one of the first one or three results. `displaced` counts a wrong
  first result when a correct joint answer was available. `macro_joint` gives
  equal weight to each distinct lowercased surface and expected headword
  combination within its group. Missing entries count as misses.

## Measurements

Release Swift 6.2.4 on an M4 with macOS 15.8.2 and English NaturalLanguage
assets. The first experimental ranker promoted nearly all dictionary phrases
and allowed loose gaps. The final version checks local grammar, reduces
unsupported expansions, favors exact names and compounds and weighs form
evidence against direct definitions. The initial column is a historical run
of the development binary. The commands reproduce the current engine.

| Dataset | Taps | Initial joint | Final joint | Joint top 3 | Span | Headword top 1 | Headword top 3 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| EWT dev | 11,230 | 9,170 | 10,480 | 11,042 | 10,820 | 10,482 | 11,046 |
| EWT test | 10,907 | 9,007 | 10,179 | 10,773 | 10,503 | 10,179 | 10,774 |
| PUD | 9,470 | 8,148 | 8,971 | 9,425 | 9,182 | 8,977 | 9,443 |
| PUD without Apple analysis | 9,470 | — | 8,282 | 9,404 | 9,093 | 8,288 | 9,421 |

| PUD group | Joint top 1 | Joint top 3 | Distinct forms | Macro joint |
| --- | ---: | ---: | ---: | ---: |
| Changed | 3,173 / 3,279 | 3,263 | 1,441 | 95.88% |
| Unchanged | 5,674 / 6,051 | 6,026 | 2,554 | 93.72% |
| Verb and particle | 124 / 140 | 136 | 64 | 90.36% |

On PUD unchanged controls, the number of incorrect first results with a
correct alternative fell from 1,069 to 355. On EWT test, changed-form macro
joint accuracy was 90.51% across 1,076 forms. The authored suite scored
346/354 joint first and 354/354 joint top three. Both misses by sentence
were expansions of motion verbs with a following particle. For example,
the engine preferred `run up` when the desired span was just `ran`.

Fresh import took 36 seconds, with about 108 MiB maximum resident memory
and a 251 MiB database including text senses. On the PUD run, the median
and p95 lookup times were 0.326 and 0.649 ms. This includes result assembly
and excludes process startup, import, JSON transport and UI. Consecutive
taps reuse sentence analysis and warm filesystem caches. Results depend
on OS language assets, corpus and dictionary. Measure cold and sustained
performance separately on a physical iPhone.

## Limits and data provenance

Automatic scanning considers up to six tokens, with up to four intervening
words for a verb and particle. An explicit selection can be longer. Search
caps distinct keys per dictionary at 128 and follows at most two form links
along a path. An archive can contain up to 4 GiB of decompressed term banks
with 8 MiB per row. Unsupported resource types are omitted. Dictionaries
that only offer headwords will miss irregulars when system analysis is
unavailable. No external irregular-form dataset is bundled.

- [WTY contributors](https://yomidevs.github.io/wiktionary-to-yomitan/) convert
  [Kaikki](https://kaikki.org/dictionary/English/) data from English Wiktionary.
  See [Wiktionary's reuse terms](https://en.wiktionary.org/wiki/Wiktionary:Copyrights).
- [UD English EWT contributors](https://github.com/UniversalDependencies/UD_English-EWT/tree/491be069d36e378f67c29f183699eea88308ea42)
  license the corpus under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
- [UD English PUD contributors](https://github.com/UniversalDependencies/UD_English-PUD/tree/a697bab43d4111073356de0df5802488bca3de7e)
  license the corpus under [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/).
- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) is an MIT-licensed
  SwiftPM dependency. Apple provides NaturalLanguage. The repository contains
  no WTY archive, corpus, generated index or training data.
