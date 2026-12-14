# Japanese lookup precision

## Objective before tuning

Use the existing Japanese-only index, exact POS checking and all fixed
Wikipedia rows in both whole and prefix modes. Target at least 90% balanced
top-1 (50% changed predicates, 25% plain predicates, 25% unchanged nouns).
Reduce the number of whole noun lookups giving an incorrect first answer,
including out-of-dictionary nouns. Report abstentions and extra answers
separately. Preserve the existing recall, MRR, top-1 and raw generation
checks. Compare against the merged package at 7c98f9c and run the same
shared ranking policy on Jiten and Yomitan.

All four existing datasets have been used for development. After freezing
changes, separately test generalization on a deterministic sample of
unused dictionary headwords, excluding previous surfaces and targets.
Use forward conjugation for changed examples and include plain verb
and noun controls. This tests new vocabulary under controlled morphology.
It cannot establish performance on new sentences.

## First vocabulary check and follow-up protocol

The Swift source at `3f51867` was frozen before running the sampler
committed as `4ec5814`. Japanese-only whole and prefix top-1 reached
97.46% versus 97.33% for the previous Mineki, 97.49% for Jiten and
97.43% for Yomitan. Mineki recovered all targets. It gained seven
changed predicates and six nouns on net but failed the Jiten top-1
guard. This sample is now development data.

Reserve a second sample of the same sizes and form types after excluding
all first-sample surfaces and labels. Freeze the follow-up before running
that sample. Report both samples regardless of outcome.

## Final results

The follow-up at `346ca23` reached **90.81% balanced top-1** on the
7,027 Wikipedia rows in both modes. The Japanese-only index still uses
the same JMdict entries plus direct Sudachi headwords for missing keys.
No English glosses, segmentation, context or new dictionary keys were
added to that policy. JMdict alone scored 83.74% against an 84.70%
ceiling. The separate bilingual configuration scored 93.58%.

| Japanese Wikipedia | Top-1 | Recall | MRR | Whole extras | Prefix extras |
| --- | ---: | ---: | ---: | ---: | ---: |
| Previous Mineki | 87.82% | 91.38% | .8953 | .2613 | 2.1194 |
| Mineki | 90.81% | 92.22% | .9151 | .2655 | 2.1271 |
| Jiten | 83.24% | 84.65% | .8395 | .3318 | 2.1253 |
| Yomitan | 81.65% | 83.39% | .8252 | .2538 | 1.9661 |

Top-1, recall and MRR agree between modes on this split. Both competitors
use the final shared ranker and the same dictionary. The previous Mineki
uses its original ranker. Extra spellings are weighted means per query.
Mineki returned slightly more extras than before, including one new
incorrect answer on a changed predicate with no target in the dictionary.
Yomitan still returned fewer extras in both modes.

| Group | Rows | Previous first | Final first | Wins / losses | Final in list |
| --- | ---: | ---: | ---: | ---: | ---: |
| Changed | 119 | 106 | 113 | 7 / 0 | 116 |
| Plain | 72 | 70 | 70 | 0 / 0 | 70 |
| Nouns | 6,836 | 5,189 | 5,202 | 14 / 1 | 5,242 |

Whole noun lookups gave 50 wrong first answers, down from 63. The
1,584 empty answers and 337 total extra noun spellings stayed constant.
Of the remaining errors, 40 have the correct spelling lower down and
10 lack it in the index. For changed predicates the three ranking misses
involve competing -su and -suru forms. Three more changed forms and two
plain predicates lack headwords. Recall reaches the dictionary ceiling.
One changed predicate shifts the balanced result by 0.42 percentage
points. The score is sensitive to this small stratum.

### Iterations

The target was recorded at `2687667`. Generating all short stems up
front and broadly preferring kana nouns reached 88.32% but failed the
control and PUD ambiguity checks. Retrying fragments only after a miss
and narrowing the ranking rules reached 90.78%. Preferring all written
compound nouns with e-row endings reduced that to 89.16%. Restricting
the stronger preference to compounds with internal kana and recognizing
direct connective forms brought the score to 90.81%. The follow-up
strengthened directly conjugated godan forms and longer -jiru stems.
It preserved Wikipedia accuracy and improved the other three known sets.

| Japanese-only top-1, whole / prefix | Previous Mineki | Mineki | Jiten | Yomitan |
| --- | ---: | ---: | ---: | ---: |
| GSD/PUD development | 92.98 / 92.99 | 93.09 / 93.10 | 86.75 / 90.93 | 86.14 / 90.98 |
| KWDLC | 87.52 / 87.52 | 88.03 / 88.03 | 83.87 / 84.07 | 83.11 / 83.11 |
| Dictionary examples | 93.78 / 93.99 | 94.06 / 94.27 | 93.72 / 93.99 | 93.11 / 93.66 |

Whole noun wrong-first counts fell from 164 to 159 on development,
138 to 134 on KWDLC and 92 to 79 on examples. All existing generation,
ambiguity, conversation and exact POS competition gates still pass.

### Disjoint vocabulary checks

Each sample uses 1,000 regular verbs for the continuative, past,
connective and polite forms, another 1,000 plain verbs and 4,000 nouns.
We take JMdict keys in SHA-256 order, excluding prior surfaces and
targets, including those from the complete example extraction. We skip
collisions among selected spellings and generated forms. Different
spellings of the same lexical entry may occur. Forms sharing a stem
are correlated. This is a synthetic check with guaranteed dictionary
coverage and no evidence about new genres or unknown words.

| Final top-1, identical in both modes | Previous Mineki | Mineki | Jiten | Yomitan |
| --- | ---: | ---: | ---: | ---: |
| Sample 1, used for follow-up | 97.33% | 97.64% | 97.62% | 97.56% |
| Sample 2, unseen | 97.23% | 97.58% | 97.64% | 97.53% |

**Sample 2 failed the strict competition check.** Mineki and Jiten both
recovered all targets. Mineki trailed Jiten by 0.069 percentage points
on top-1 and .000064 on MRR. Whole extras were .0591 versus .0757 for
Jiten and .0663 for Yomitan. Prefix extras were 2.7336 versus 2.7881
and 2.5789 respectively. Relative to the previous Mineki, 24 changed
predicates gained a first hit and three lost one. Wrong noun first hits
fell from 41 to 28. We left this result untouched after evaluation.

## Reproduction

Follow the [environment setup](Coverage.md#reproduce) and run from this
directory. The new driver reports fragment candidates separately so the
Python evaluator can apply the same dictionary and POS checks before
retrying. Native lookup replays each ordered list for both scan modes.
The low-level generator and its independent gates remain unchanged.

```sh
mkdir -p .cache/reference-source
git -C ../.. archive 7c98f9c Packages/Deinflection Benchmarks/Deinflection/Runner |
  tar -x -C .cache/reference-source
prev=.cache/reference-source/Benchmarks/Deinflection/Runner
swift build -c release --package-path "$prev"
previous="$(swift build --package-path "$prev" -c release --show-bin-path)/Runner"

compare_japanese() {
  .cache/env/bin/python competition.py "$@" --lexicon japanese --runner "$previous" &&
    .cache/env/bin/python competition.py "$@" --lexicon japanese --compare --check
}
compare_japanese --wikipedia
compare_japanese
compare_japanese --holdout
compare_japanese --examples
compare_japanese --vocabulary 1
# Expected to exit 1 against Jiten on the frozen second sample.
compare_japanese --vocabulary 2
```
