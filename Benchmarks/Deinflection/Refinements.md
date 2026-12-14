# Japanese lookup refinements

## Decision rule before tuning

Compare against the merged implementation at `4dfc895` as well as the two
external generators. Keep the [competition](Competition.md) metrics, group
weights, ordering, dictionary and POS policy unchanged. Use development
and the now-known KWDLC split for tuning. Keep all original generation
and ambiguity gates, plus first place on all 48 conversation prompts.

Reserve Kyoto University's Wikipedia Annotated Corpus at
`3e1d28b2120fed7e8f6c30b9ad6e18906fc3a1e7` for one evaluation after
freezing the implementation. Apply the KWDLC extraction and exclude rows
sharing any surface or target with the previous development or KWDLC
suites. Score the previous generator with its original ranker on these
same inputs. Compare each external generator under both shared orderings
as before. Aim to improve balanced top-1 and MRR without losing balanced
recall in either mode. Report ties, losses, extras, individual group results
and the number of paired wins and losses. Report timings separately,
including cache costs on first visits. Do not tune on this new split.

## Reproduce

Follow the [competition setup](Competition.md#run-it), including the
[corpus and dictionary notices](NOTICES.md). Run the commands below from
`Benchmarks/Deinflection` in a checkout containing the previous merge.
The archive extracts only the previous package and Swift benchmark driver
under the ignored cache. Both runners see identical inputs and metadata.
The previous driver uses its own ranker.

```sh
mkdir -p .cache/previous
git -C ../.. archive 4dfc895 Packages/Deinflection Benchmarks/Deinflection/Runner |
  tar -x -C .cache/previous
prev=.cache/previous/Benchmarks/Deinflection/Runner
swift build --package-path "$prev" -c release
previous="$(swift build --package-path "$prev" -c release --show-bin-path)/Runner"
python3 -m unittest
python3 competition.py --wikipedia --runner "$previous"
python3 competition.py --wikipedia --compare --check
python3 competition.py --wikipedia --family --check
python3 competition.py --wikipedia --time
```

Replace `--wikipedia` with `--holdout` to replay KWDLC, or omit the split
flag for development. Run the original three `benchmark.py` checks from
[the earlier round](Competition.md#run-it) separately. The comparison
requires identical ordered examples. With `--compare --check`, a regression
in balanced top-1, MRR or recall in either mode fails the run. The existing
external comparisons still apply. Development also requires all 48
conversation targets first.

## Iterations before the freeze

Each row is a whole-input run. KWDLC was used for development this time.

| Variant | Development top-1 | KWDLC top-1 | KWDLC changed hits | KWDLC nouns first |
| --- | ---: | ---: | ---: | ---: |
| Previous merge | 89.58% | 79.20% | 648 | 4,484 |
| Kana stems, clipped passive and contracted connective | 89.58% | 80.35% | 671 | 4,484 |
| Constrain short stems, favor lexical verbs | 89.91% | 80.71% | 667 | 4,484 |
| Expressive adjectives and aggressive stem ranking | 90.79% | 82.88% | 671 | 4,426 |
| Strong compound and affix priority | 89.48% | 80.82% | 671 | 4,520 |
| Final lexical, compound and stem weights | 90.15% | 81.53% | 671 | 4,499 |

The broad kana rule broke the original control and PUD prefix ambiguity
ceilings. Requiring more evidence for short hiragana stems ending in ら and
for clipped suru compounds restored both. Aggressive stem ranking confused
many nominalizations with verbs. The final version improves first hits in
each group on both development sets. Development changed predicates gained
70 first hits and lost 34. KWDLC gained 38 and lost six. Whole-input extras
rose from .2504 to .2505 and .3150 to .3165 respectively. Every original
label is still generated and all Jiten ambiguity ceilings hold, including
PUD prefix where both return 182 extras.

## Fresh evaluation

The objective was committed at `6723835`. The Swift code and evaluation
were frozen at `1a86afd35619e1046389fded75403e1017dacf93` before evaluating
the Wikipedia corpus. We excluded overlap with **all** extracted KWDLC
rows, including those removed from its earlier split. No neighboring words
or group labels were visible to the systems. The table uses the new shared
ranker for the three current runs and the previous ranker for the old
Mineki run. Counts include missing dictionary entries.

| Mode | Generator | Balanced recall | Top-1 | MRR | Extras |
| --- | --- | ---: | ---: | ---: | ---: |
| Whole | Mineki | 83.44% | 77.50% | .8041 | .2198 |
| Whole | Previous Mineki | 83.02% | 76.65% | .7977 | .2155 |
| Whole | Jiten | 77.14% | 71.99% | .7450 | .2867 |
| Whole | Yomitan | 75.88% | 71.17% | .7346 | .2169 |
| Prefix | Mineki | 83.86% | 77.50% | .8062 | 1.8393 |
| Prefix | Previous Mineki | 83.44% | 76.65% | .7998 | 1.8223 |
| Prefix | Jiten | 77.14% | 71.99% | .7450 | 1.8467 |
| Prefix | Yomitan | 75.88% | 71.17% | .7346 | 1.7064 |

| First hits in either mode | Rows | Mineki | Previous | Jiten | Yomitan | Wins / losses vs previous |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Changed | 119 | 94 | 92 | 81 | 79 | 3 / 1 |
| Plain | 72 | 62 | 62 | 62 | 62 | 0 / 0 |
| Nouns | 6,836 | 4,504 | 4,502 | 4,491 | 4,497 | 5 / 3 |

Only 119 changed predicates survived the exclusions. The improvement over the
previous version is small and sensitive to individual examples. Among changed
predicates, Mineki won 17 and lost four paired first hits against Jiten, and
won 18 and lost three against Yomitan. The family-level POS audit preserved
the lead at 77.48%, 70.71% and 71.17% respectively at the freeze. Yomitan generated fewer
extras on average. These comparisons measure controlled dictionary recovery.
They exclude segmentation and application-specific dictionaries and ranking.

Nine changed forms, nine plain predicates and 2,295 nouns had no target
in the dictionary. Mineki recovered 107 of the 110 in-dictionary changed
targets on the whole input. The three misses involved a literary adjective,
a short hiragana stem and a clipped one-kanji suru verb. Prefix scanning
recovered the adjective. This split is now known.

## Follow-up on broad POS matching

The development audit using broad POS families admitted regular -ku verbs
for geminate endings. With this relaxed filter both the previous and frozen
rankers got 46 of the 48 conversation prompts first. The primary filter
had 48 in both versions. After the freeze, `0484764` reduced the score for
this mismatch while preserving the irregular -iku class. The change was
based on the development prompts. Broad matching now gets 48 as well.

Rerunning the evaluation produced byte-identical primary Wikipedia and
KWDLC reports. In the primary development report only Yomitan ordering
changed. In the family audit Wikipedia top-1 was 77.48% for Mineki, 71.55%
for Jiten and 71.17% for Yomitan after the fix. This repeat is a regression
check on known data.

## Generation speed

Median microseconds per span for first visits / repeats on an Apple M4 Mac,
using the [same batch protocol](Competition.md#timing). Swift 6.2.4 release,
.NET 10.0.405 release, Node 22.22.0. The optional Swift FIFO capacity equals
the number of unique spans in that run. This measures full working-set reuse.
A smaller cache or different access pattern can produce many more misses.

| Stream | Mineki default | Mineki cached | Jiten | Yomitan |
| --- | ---: | ---: | ---: | ---: |
| Development, 32,083 | 1.483 / 1.465 | 1.650 / .071 | 7.387 / .036 | 2.351 / 2.225 |
| KWDLC, 12,935 | 1.448 / 1.404 | 1.678 / .070 | 4.439 / .026 | 1.607 / 1.443 |
| Wikipedia, 17,701 | .984 / .944 | 1.156 / .070 | 4.155 / .029 | 1.361 / 1.232 |

An auxiliary-only trie and direct hiragana indexing preserved ordered
candidate lists across both earlier streams. The cached runner checks
candidate counts against the default runner on each batch. Caching adds
first-visit time and retains text, so it is opt-in. Jiten remains faster on
repeats. No timing includes dictionary queries, ranking, UI or device tests.
