# Japanese dictionary coverage

## Objective before iteration

Keep the original competition, including every row and group weight. Target
90% balanced first-result accuracy on the known Wikipedia split in both
modes. Show the original JMdict-only result separately, including its ceiling.
Ranked accuracy, recall, reciprocal rank, extra spellings, paired changes and
the number of missing dictionary targets must remain visible. Keep all
original generation and ambiguity gates. Keep the 48 conversation first hits
on the original index.

In a separate run allow supplementary lexical evidence. Every spelling
must come from an actual dictionary lookup or a documented productive
derivation with a recoverable source entry. No unknown-word passthrough,
row-specific patches, corpus training, or POS and lemma labels as features.
Report direct dictionary matches separately from derived forms. Give
Jiten, Yomitan and Mineki the same expanded index, filtering and ranker.
Keep reporting changed predicates, plain predicates and nouns separately.
Check the previous release with identical data and distinguish improvements
from new vocabulary and improvements from analysis or ranking.

Reserve the Tanaka/Tatoeba examples in the pinned JMdict examples release
for an unseen lookup check. Use the Japanese form linked to each example
and accept spellings of its dictionary entry. Exclude surfaces and targets
seen on all previous suites. Freeze the implementation before scoring.
This check measures retrieval of dictionary-linked words and cannot
measure coverage of out-of-dictionary terms. It does not replace Wikipedia.

## Reproduce

Start in `Benchmarks/Deinflection` with the [competition prerequisites](Competition.md#run-it).
The default index and the original [generation and ambiguity checks](README.md)
need no new dependencies. For the optional secondary dictionary use a local
environment with SudachiPy. See [notices and licensing](NOTICES.md).
The following builds the previous driver from the merge commit and runs
all three lookup configurations on the same 7,027 Wikipedia examples.

```sh
python3 -m venv .cache/env
.cache/env/bin/python -m pip install 'SudachiPy==0.6.10'
mkdir -p .cache/merged
git -C ../.. archive a2458ca Packages/Deinflection Benchmarks/Deinflection/Runner |
  tar -x -C .cache/merged
prev=.cache/merged/Benchmarks/Deinflection/Runner
swift build -c release --package-path "$prev"
previous="$(swift build --package-path "$prev" -c release --show-bin-path)/Runner"
for lex in jmdict japanese combined; do
  .cache/env/bin/python competition.py --wikipedia --lexicon "$lex" --runner "$previous"
  .cache/env/bin/python competition.py --wikipedia --lexicon "$lex" --compare --check
done
.cache/env/bin/python -m unittest
```

Use `--examples` for the new example check, `--holdout` for KWDLC, or omit
the split for GSD/PUD development. Use `--family` for the coarser POS audit.
The runner argument saves a reference report. The comparison checks
balanced top-1, recall and MRR against the reference and both competitors
in both modes. All per-row data stays in the local ignored cache.

## What the three indexes mean

1. **jmdict** uses the unchanged [original dictionary policy](Competition.md#controlled-comparison).
   It remains the default. The ceiling is the weighted fraction of rows
   with at least one accepted spelling in that dictionary, before checking
   generation, POS or ranking.
2. **japanese** keeps every existing entry and queries SudachiDict Full
   20250129 only for missing keys. It uses direct headword lookup. A
   conjugated record whose dictionary form differs from the key is rejected.
   No tokenizer, context, or external deinflector supplies an answer.
   The Swift adapter and Python filter independently map POS metadata and
   must agree during native replay. No new productive entries were needed.
3. **combined** also supports English words embedded in the source text.
   For missing ASCII words of two or more letters, require a case-insensitive
   match to a complete English noun gloss in JMdict. The local reverse index
   links each key to the matching Japanese entry IDs. No substring matches,
   English stemming or unknown-word passthrough. These are literal lookups
   only. Spelling accuracy does not establish that a translation has the
   right sense. Many of these words are foreign names or technical terms.

The evaluator queries the union of all generated keys for efficiency.
Every engine sees the same lookup function, tags and priority settings.
The ceiling audit probes remaining targets only after all scoring and
native verification are complete. Missing words always count against the
score. The package has no bundled dictionary and enables no new sources
by default.

## Wikipedia results

The table gives balanced first-result accuracy for the same 119 changed
predicates, 72 unchanged predicates and 6,836 unchanged nouns used in the
[previous release](Refinements.md). The group weights remain 50%, 25% and
25% respectively. Whole and prefix first-hit counts were identical. Prior
Mineki uses its own ranker. All three current generators use the same
ranker and the same dictionary within each row.

| Lookup sources | Prior Mineki | Mineki | Jiten | Yomitan | Ceiling |
| --- | ---: | ---: | ---: | ---: | ---: |
| Original JMdict | 77.50% | 81.17% | 74.40% | 73.58% | 84.70% |
| Plus Japanese headwords | 82.12% | 87.82% | 81.06% | 79.89% | 92.22% |
| Plus English noun glosses | 84.89% | 90.59% | 83.83% | 82.66% | 94.98% |

Only the bilingual configuration crossed 90%. The original dictionary
lacks nine changed targets, nine plain predicates and 2,295 nouns. Better
ranking alone cannot reach 90% on those rows. With the original index,
Mineki went from 94 to 102 changed first hits, 62 to 63 plain hits and
4,504 to 4,496 noun hits. One changed example moves the weighted score by
0.42 percentage points. This small, known suite is sensitive to individual
cases.

With Japanese headwords, the new results are 106, 70 and 5,189. The reverse
index adds 757 noun first hits, all from Latin-script keys, for 5,946.
Against the previous implementation on the same combined index, Mineki
gained 12 changed predicates and two plain predicates with no losses in
either group. It lost 11 nouns and gained none. Many verb stems are also
valid nominalizations. Without context, ranking a verb first can make a
noun lookup worse.

| Bilingual lookup | Recall | MRR | Whole extras | Prefix extras |
| --- | ---: | ---: | ---: | ---: |
| Mineki | 94.14% | .9229 | .2613 | 2.1779 |
| Jiten | 87.42% | .8552 | .3318 | 2.1838 |
| Yomitan | 86.16% | .8441 | .2538 | 2.0246 |

Recall and MRR were the same in both modes here. Yomitan returned fewer
extra spellings. Mineki still missed five changed targets, including three
absent headwords and two short stems. Enabling both fallback sources also
increased Mineki's mean prefix extras from 1.8397 on the original index.

## Iterations and independent check

The objective was committed at `94e3d03`. Adding the Japanese lexicon
alone brought the merged package to 82.12%. An early experiment with a
pronunciation dictionary reached 85.18% but provided no Japanese gloss for
those English matches. We dropped that dependency and used exact reverse
JMdict noun glosses instead. The resulting baseline was 84.89%. A broad
preference for clipped stems and lexical voice forms hurt development
accuracy. Narrowing that preference, protecting compound nouns and adding
the literary attributive -ki brought the combined Wikipedia run to 90.59%.
The original raw generation checks and per-suite Jiten ambiguity gates
still pass.

We froze the first version at `de9fbac4e9df4a448affda1f75443bbc349e7001`.
The new check uses examples from the same dictionary release, with the
linked Japanese form required to occur in the Japanese sentence. We accept
the spelling and reading alternatives allowed by the linked sense. We group
by spelling within each stratum and exclude rows sharing any surface or
accepted target with previous fixtures, GSD, PUD, KWDLC or Wikipedia.
The 14,715 rows comprise 2,602 changed predicates, 1,015 plain predicates
and 11,098 nouns. The dictionary contains a target for every row by design.
This is a test of new inputs and dictionary recovery. It does not estimate
performance on unseen vocabulary, segmentation or sense disambiguation.

| Whole input, original index | Top-1 | Recall | MRR |
| --- | ---: | ---: | ---: |
| Previous Mineki | 93.72% | 97.67% | .9560 |
| Frozen Mineki | 93.82% | 97.69% | .9566 |
| Jiten with frozen ranker | 94.05% | 97.23% | .9552 |
| Yomitan with frozen ranker | 93.33% | 96.66% | .9489 |

**The first unseen run lost top-1 to Jiten.** It gained five changed
first hits and two plain first hits over the previous release but lost 21
noun first hits. The combined index also trailed Jiten on these examples,
93.18% versus 93.42%. The extra vocabulary creates ambiguity when the
original dictionary already covers every target.

We then treated this suite as known. We inspected aggregate error categories
and found over-analysis of lexical adjectives and compounds. The follow-up
at `32ec730` gives directly attested forms more weight and limits the
irregular -iku preference on possible potential verbs. It keeps shorter
analyses available. These results are regression measurements.

| Example lookup | Mineki | Jiten | Yomitan |
| --- | ---: | ---: | ---: |
| JMdict whole | 94.42% | 94.18% | 93.53% |
| JMdict prefix | 94.65% | 94.45% | 94.09% |
| Combined whole | 93.78% | 93.56% | 92.90% |
| Combined prefix | 93.99% | 93.83% | 93.46% |

The final JMdict whole run gained 21 changed and 14 plain first hits over
the previous release and lost 22 nouns on net. On the earlier development
and KWDLC sets, combined whole top-1 was 93.76% and 87.52% respectively.
Wikipedia top-1 stayed unchanged in the follow-up. Reserve another source
for new generalization claims.
