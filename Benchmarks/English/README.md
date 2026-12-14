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
for split in dev test train; do
  curl -fLsS "https://raw.githubusercontent.com/UniversalDependencies/UD_English-EWT/491be069d36e378f67c29f183699eea88308ea42/en_ewt-ud-$split.conllu" -o "$D/$split.conllu"
done
python3 -c 'from pathlib import Path; import sys; d = Path(sys.argv[1]); blocks = (d / "train.conllu").read_text().strip().split("\n\n"); (d / "validation.conllu").write_text("\n\n".join(blocks[::4]))' "$D"
# The GUM evaluation is for noncommercial use. See its terms below.
curl -fLsS https://raw.githubusercontent.com/UniversalDependencies/UD_English-GUM/8e168382a25686ca6253deb7c4ef839494ddb154/en_gum-ud-test.conllu -o "$D/gum.conllu"
curl -fLsS https://raw.githubusercontent.com/UniversalDependencies/UD_English-PUD/a697bab43d4111073356de0df5802488bca3de7e/en_pud-ud-test.conllu -o "$D/pud.conllu"
shasum -a 256 "$D/en.zip"

.build/release/EnglishBenchmark "$D/en.db" "$D/en.zip"
python3 Benchmarks/English/benchmark.py "$D/en.db" Benchmarks/English/gold.tsv
python3 Benchmarks/English/benchmark.py "$D/en.db" "$D/dev.conllu" --errors "$D/errors.jsonl"
for split in dev validation test gum; do
  python3 Benchmarks/English/benchmark.py "$D/en.db" "$D/$split.conllu"
  python3 Benchmarks/English/benchmark.py "$D/en.db" "$D/$split.conllu" --no-apple
done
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

## Ranking follow-up

Compared the release executable at [PR opening](https://github.com/c-ehrlich/mineki/commit/80bd8c9657090b00fb9a0317d2beae4dd770c62b)
with [the revised ranker](https://github.com/c-ehrlich/mineki/commit/02e09b44d948700d3462eba0c542d402b6bbb4c3).
Both used the same WTY database and scorer. Each joint result requires the
headword and the exact original ranges together. The last four columns
describe the revised ranker. Sum each count across the three groups printed
by the scorer.

| Input | Taps | Opening joint | Revised joint | Joint top 3 | Span | Headword top 1 | Headword top 3 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| EWT dev | 11,230 | 10,480 | 10,556 | 11,045 | 10,829 | 10,558 | 11,049 |
| EWT train sample | 23,026 | 21,578 | 21,725 | 22,795 | 22,248 | 21,728 | 22,799 |
| EWT test | 10,907 | 10,179 | 10,259 | 10,776 | 10,510 | 10,259 | 10,777 |
| GUM test | 12,316 | 11,706 | 11,706 | 12,222 | 11,948 | 11,706 | 12,251 |
| EWT dev without Apple | 11,230 | 9,430 | 10,332 | 11,042 | 10,755 | 10,334 | 11,047 |
| EWT train sample without Apple | 23,026 | 19,538 | 21,243 | 22,785 | 22,103 | 21,246 | 22,789 |
| EWT test without Apple | 10,907 | 9,171 | 10,015 | 10,772 | 10,459 | 10,015 | 10,773 |
| GUM test without Apple | 12,316 | 10,728 | 11,520 | 12,246 | 11,876 | 11,520 | 12,248 |

During tuning I checked EWT dev, every fourth sentence of EWT train
(starting with the first), and the authored suite. I dropped a general
bonus for plural tags because it displaced ordinary singular headwords.
I also dropped a penalty for a following preposition that suppressed real
phrasal verbs. The revised ranker checks for forms pointing back to a
candidate headword, weighs grammatical tags independently of duplicate
row counts, and uses closed classes of function words when lexical analysis
is missing. The authored suite stayed at 346/354 joint first and 354/354
joint top three.

I froze the ranking before testing on GUM. It was the only new held-out
corpus in this round. All sentences aligned. Repeated words can drive
large changes in tap counts, so the table below includes means across
distinct surface and target pairs.

| GUM group | Taps | Opening joint | Revised joint | Opening macro | Revised macro |
| --- | ---: | ---: | ---: | ---: | ---: |
| Changed | 4,021 | 3,858 | 3,811 | 95.37% | 95.45% |
| Unchanged | 8,089 | 7,686 | 7,729 | 94.39% | 94.53% |
| Verb and particle | 206 | 162 | 166 | 77.60% | 79.69% |
| Changed without Apple | 4,021 | 3,289 | 3,796 | 88.87% | 95.87% |
| Unchanged without Apple | 8,089 | 7,285 | 7,549 | 90.44% | 91.13% |
| Verb and particle without Apple | 206 | 154 | 175 | 73.96% | 83.85% |

With Apple analysis, GUM had 53 cases where the scorer expected `person`
for `people` and the revised ranker placed it second behind `people`.
EWT dev rewarded that ordering on 41 taps. Both readings remain available.
Unchanged GUM taps with a correct result displaced from first fell from
372 to 329 with Apple analysis and from 773 to 509 without it. Without
Apple analysis the GUM particle group lost one joint top-three result
(188 to 187). The next evaluation should include a fresh source and
human judgments of acceptable alternatives and meanings.

For the sequential GUM runs on the same Mac as below, median and p95
lookup time were 0.340 and 0.657 ms at opening, then 0.350 and 0.725 ms
after tuning. Without Apple they were 0.305 and 0.585 ms at opening,
then 0.322 and 0.661 ms. These are single runs with warm caches.
The archive format, stored data and index are unchanged.

## Measurements at PR opening

Release Swift 6.2.4 on an M4 with macOS 15.8.2 and English NaturalLanguage
assets. The first experimental ranker promoted nearly all dictionary phrases
and allowed loose gaps. The opening version checks local grammar, reduces
unsupported expansions, favors exact names and compounds and weighs form
evidence against direct definitions. The initial column is a historical run
of the development binary. Use the opening revision to reproduce the final column of this study.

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
- [UD English GUM contributors](https://github.com/UniversalDependencies/UD_English-GUM/tree/8e168382a25686ca6253deb7c4ef839494ddb154)
  license the Georgetown University Multilayer corpus under
  [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).
  This personal research used the test split outside the checkout.
- [UD English PUD contributors](https://github.com/UniversalDependencies/UD_English-PUD/tree/a697bab43d4111073356de0df5802488bca3de7e)
  license the corpus under [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/).
- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) is an MIT-licensed
  SwiftPM dependency. Apple provides NaturalLanguage. The repository contains
  no WTY archive, corpus, generated index or training data.
