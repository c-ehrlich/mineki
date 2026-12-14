# Japanese lookup with an unknown word ending

## Goal recorded before tuning

Keep PR #21's six works, exact offsets, 3,000 windows of eight characters,
automatic labels, 50/25/25 weights and Japanese-only index. Improve on
83.45% balanced first hits and .9106 MRR. Keep the same candidate spellings,
recall and extras on every input. Report changes on each word group,
including changed predicates, and the effect of any trade-offs on longer
compound matches. Keep whole-word and longest-prefix lookup available.
Compare the frozen Jiten, Yomitan and Swift generators both before and
after applying the same new ordering.

Reserve four more CC BY 2.1 JP works for a fresh check after freezing
the code. Use 青空のリスタート, ボヘミアの醜聞, 赤毛連盟 and
ごくあくウサギのものがたり, keyed as restart, bohemia, league and rabbit.
Use the same extraction and deterministic sampling independently of
development. Also report results excluding windows that appeared verbatim
in development. These works share an author or translator with development.
Report both gains and regressions. Do not tune on this check.

As a separate sanity check use the existing GSD test annotations for
word starts and dictionary spellings with the benchmark's auxiliary
joining convention, keeping all occurrences. This source is known from
prior deinflection work. No training data, exceptions for specific test
items, or lookup-time tokenization with the labeler.

## Results

With the same dictionary and same eight-character inputs, the new
`lookupWindow` API scored **93.725%** on development and **92.650%**
on four reserved works. The code was frozen at `2ba867c` before the
first reserved run. Standard whole-input and longest-prefix lookup
still reproduce all 24 earlier transfer reports.

Balanced top-1 percentages use 50% changed predicates, 25% plain
predicates and 25% common nouns. Each cell shows longest-first → window
ranking on that generator's dictionary-validated spellings. Jiten and
Yomitan get the same two Swift rankers. This tests their generators
under the benchmark's shared dictionary policy.

| Sample | Changed / plain / nouns | Mineki | Jiten | Yomitan |
| --- | ---: | ---: | ---: | ---: |
| Six development works | 1,000 / 1,000 / 1,000 | 83.450 → 93.725 | 82.700 → 93.125 | 81.975 → 92.850 |
| Four reserved works | 1,000 / 1,000 / 1,000 | 84.450 → 92.650 | 83.550 → 92.050 | 83.375 → 92.400 |
| Reserved, excluding repeated windows | 994 / 944 / 986 | 84.360 → 92.585 | 83.461 → 91.982 | 83.286 → 92.335 |
| Reserved, resampled without longest work | 1,000 / 1,000 / 1,000 | 82.575 → 91.175 | 80.800 → 89.475 | 81.275 → 90.250 |
| GSD test annotations | 934 / 499 / 3,229 | 83.124 → 92.517 | 82.135 → 91.824 | 82.121 → 91.973 |

The gains primarily come from ordering. The margin between generators
on fresh texts is small relative to the gain they all receive. Removing
the longest work, 青空のリスタート, was a follow-up sensitivity check
using the same frozen implementation. The other three works share a
translator. Repeated strings were excluded only in the third row by
exact window equality. These are new documents with familiar vocabulary.

| Mineki sample | Changed first | Plain first | Noun first | MRR | Recall | Mean extras |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Development | 85.5 → 92.2% | 91.3 → 99.5% | 71.5 → 91.0% | .9106 → .9626 | 99.25% | 2.1420 |
| Reserved | 85.2 → 89.6% | 92.4 → 99.7% | 75.0 → 91.7% | .9146 → .9564 | 99.30% | 2.1255 |
| GSD | 79.8 → 90.1% | 96.2 → 99.4% | 76.8 → 90.4% | .9098 → .9583 | 99.55% | 2.0388 |

Of the 3,000 reserved queries, 292 gained a correct first answer and
eight lost one. The losses were four changed predicates, two plain
predicates and two nouns. The ranked list retains every spelling.
On the reserved works Jiten and Yomitan reached .9495 and .9546 MRR,
98.45% and 99.05% recall and 2.3225 and 1.9733 extras respectively.

The [automatic labels](Transfer.md) favor short lexical units. A reader
may prefer the full construction or compound. On the development inputs
with the exact end supplied, applying the new mode improved balanced
top-1 from 92.925% to 95.750% but lost two plain predicates and one noun.
For full compounds keep using longest-prefix lookup. This round adds a
package API and benchmark only. It does not switch app callers.

## Iterations and checks

The objective was recorded at `08d89a3`. An initial preference for noun
components and particles scored 89.10% but lost 24 changed first hits.
Protecting direct conjugations and continuous katakana while recognizing
common auxiliaries reached 91.525%. Narrowing the compound and auxiliary
rules reached 92.975%. The final version retains alternate spans for the
same spelling until it can compare the evidence at each boundary. It
promotes one match and preserves the order of the other spellings.

The benchmark reconstructs every prefix from independently filtered
per-span hits. It checks that the new order is a permutation of the
distinct spellings and replays the native Swift API on every input.
The new release check requires higher balanced top-1, no MRR loss and
no top-1 loss in any group on development, the reserved set and its
nonoverlapping windows. GSD uses the existing annotated verb/adjective
plus AUX and connective rule on concatenated sentence tokens. It is
reported separately as a check against dependence on automatic labels.

## Run

Follow the [transfer setup](Transfer.md#label-quality-and-reproducibility)
and [notices](NOTICES.md#window-evaluation-round-1). Run from this directory.

```sh
.cache/env/bin/python -m unittest
# Use development and GSD only during tuning.
.cache/env/bin/python windows.py
# Replay the first frozen comparison.
.cache/env/bin/python windows.py --fresh windows-01.json --check
```

The JSON reports in the ignored cache are `windows-dev.json` and
`windows-audit.json`. For the next round, select new CC texts and commit
a new manifest before tuning. Follow the format in `windows-01.json`,
mapping stable sample names to Aozora card file paths without the
extension and SHA-256 digests of the original HTML bytes. Document
the rights and credits for each. Freeze code before running with the new
manifest. The check detects duplicate files and the original development
sources. Only the evaluation history can establish whether a later
manifest was already used for tuning.
