# Does the Japanese benchmark transfer to new writing?

## Protocol fixed before measuring

Freeze Mineki at `fc8dfb0` (PR #20), compare with `7c98f9c` (PR #15)
and the existing pinned Jiten and Yomitan generators. Keep the Japanese-only
dictionary, exact POS filtering, candidate checks, ranking and 50/25/25
changed predicate / plain predicate / unchanged noun weights. Use the same
current ranker for all three generators and the old ranker for the previous
release. Report whole and prefix matches, recall, top-1, MRR and extras.
No engine tuning. Publish negative results and small denominators.

Choose six complete CC texts by genre before scoring. Include the main
text blocks of 本の未来, 人生は擬似体験ゲーム, サセックスの吸血鬼,
モペットちゃんのものがたり and ぼくら　ふたり on Aozora Bunko, and
the story paragraphs of SCP-040-JP. Keep headings and translator notes
inside the text, omit illustrations, reading aids and site furniture.
No truncation, difficulty filters, or substitutions after scoring.

Use MeCab via fugashi 1.4.0 with UniDic-lite 1.0.8 to supply provisional
boundaries and orthographic dictionary forms. Keep verbs and i-adjectives,
plus unchanged common nouns including unknown nouns. Measure isolated tokens
as a stress test for clipped stems. Also attach adjacent auxiliary morphemes
and connective て, で and ば to predicates as a closer approximation of an
inflected lookup. Never use engine output to construct or edit labels.
Check token boundary, class and lemma agreement on the pinned GSD test data.

The primary transfer comparison pools distinct spellings per group across
the six works, accepting alternatives as in the Wikipedia benchmark. Show
each work separately. Also count each occurrence with its contextual label,
and report unweighted token accuracy to expose effects of repetition and
group weights. Compare with the full annotated Wikipedia set before its
vocabulary exclusions. Separately remove any CC row whose input or any
target appeared as an input or target in any previous benchmark, including
both vocabulary samples. Report changed predicates separately so easy
identities cannot mask deinflection errors. The texts were selected by genre.
Automatic labels and a small sample limit generalization.

Before scoring also reserve a boundary diagnostic. From the joined view
take the first 1,000 occurrences per group by SHA-256 of the work name,
zero-based line and start offset. Give every engine the next eight
characters starting there, stopping only at a line break. Keep truncated
targets, punctuation and following words. Score prefix lookup against
the original target. This tests a known start without giving away the end.

## Findings

**The engine ordering transferred better than the size of the improvement.**
Mineki led on the pooled forms in all three input conditions. The published
Wikipedia score gained 2.99 percentage points between releases. The same
change gained 0.13 points on distinct joined forms, lost 0.08 on isolated
tokens, and gained 0.075 with the ending hidden. Small gaps on automatic
labels are weak evidence for a release decision.

The inputs total 46,723 eligible occurrences. A **bare** lookup uses the
analyzer's token, which can end at an incomplete verb stem. A **joined**
lookup includes the attached endings defined above. Neither convention
exactly reproduces Kyoto University's Wikipedia segmentation. These scores
compare generators under a shared ranker. They do not evaluate the complete
Jiten and Yomitan applications.

### Balanced first-result accuracy

Each cell shows whole / prefix percentages. Distinct forms are counted
once per group unless marked as occurrences.

| Input | Changed / plain / nouns | Previous | Mineki | Jiten | Yomitan |
| --- | ---: | ---: | ---: | ---: | ---: |
| Published Wikipedia | 119 / 72 / 6,836 | 87.82 / 87.82 | 90.81 / 90.81 | 83.24 / 83.24 | 81.65 / 81.65 |
| Full annotated Wikipedia | 1,206 / 595 / 11,925 | 87.29 / 87.33 | 87.93 / 87.97 | 82.00 / 82.04 | 81.04 / 81.04 |
| Bare | 2,269 / 922 / 5,428 | 87.70 / 87.72 | 87.62 / 87.64 | 69.88 / 70.74 | 69.83 / 69.85 |
| Joined | 3,872 / 912 / 5,428 | 93.16 / 93.44 | 93.29 / 93.58 | 90.72 / 92.46 | 90.48 / 92.42 |
| Bare, unseen only | 157 / 78 / 962 | 85.55 / 85.55 | 86.24 / 86.24 | 72.86 / 73.50 | 72.89 / 72.89 |
| Joined, unseen only | 174 / 76 / 962 | 88.54 / 88.54 | 88.60 / 88.60 | 85.93 / 87.08 | 85.75 / 87.19 |
| Bare occurrences | 12,562 / 5,491 / 28,670 | 81.83 / 81.83 | 81.72 / 81.73 | 70.42 / 70.67 | 69.87 / 69.87 |
| Joined occurrences | 12,720 / 5,333 / 28,670 | 93.17 / 93.26 | 93.52 / 93.61 | 92.29 / 93.01 | 91.69 / 92.45 |

The Wikipedia exclusions aimed to avoid overlap with earlier work. They
left only 119 changed predicates carrying half the score. Seven more
correct first answers there explain 2.94 points of the 2.99-point gain.
Restoring the full annotated corpus reduces the gain to 0.64 points.
This is a sensitivity check with known vocabulary. The exclusion rule
and subsequent tuning make the published slice a poor estimate of the
next release's benefit.

On the six works, Mineki ranked **90.16% of changed joined forms** first,
versus Jiten's 85.15% and Yomitan's 84.50%. Relative to the previous
release it gained 13 and lost three changed forms. On the 174 new changed
forms the two releases ranked exactly the same rows correctly (91.38%).
Two newly correct nouns account for the entire improvement on the unseen
joined subset. Only 1,212 of 10,212 joined rows survived the strict
exclusions. All six documents are new to this evaluation, but most of
their vocabulary is familiar.

For repeated occurrences we keep the individual label in context.
Removing the group weights altogether gives Mineki 95.23% on joined
occurrences and 88.92% on bare ones. Common nouns contribute 28,670
of 46,723 occurrences. The bare changed predicate score falls from
78.80% on distinct forms to 64.79% on occurrences. Frequent clipped
stems make the choice of input boundary particularly consequential.

### Results by work

Whole-input balanced top-1 on distinct joined forms. The final column
shows the same Mineki run using bare tokens instead.

| Work | Changed / plain / nouns | Mineki | Jiten | Yomitan | Bare |
| --- | ---: | ---: | ---: | ---: | ---: |
| 本の未来 | 3,072 / 664 / 4,264 | 93.60% | 91.12% | 90.85% | 87.52% |
| 人生は擬似体験ゲーム | 774 / 272 / 1,344 | 92.53% | 90.40% | 89.68% | 86.35% |
| サセックスの吸血鬼 | 530 / 193 / 828 | 92.92% | 90.56% | 89.75% | 89.03% |
| モペットちゃんのものがたり | 32 / 9 / 30 | 93.75% | 89.31% | 92.92% | 73.33% |
| ぼくら　ふたり | 32 / 22 / 56 | 95.76% | 95.76% | 94.20% | 74.24% |
| SCP-040-JP | 68 / 21 / 198 | 93.11% | 91.51% | 91.76% | 84.57% |

The three shortest works are small enough for a single changed form
to shift the score by 0.74–1.56 points. Three translations also share
a translator. The longest work accounts for 35,689 occurrences. In a
follow-up check excluding it, Mineki scored 92.65% on distinct joined
forms against 90.27% for Jiten and 89.77% for Yomitan.

### Finding the word end

The same 3,000 occurrences, scored in prefix mode. The eight-character
window gives the starting offset without the correct ending. Only four
target spans extended past eight characters.

| Input | Mineki | Jiten | Yomitan | Mineki changed | Plain | Nouns |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Exact joined span | 92.925% | 92.525% | 91.850% | 87.6% | 100.0% | 96.5% |
| Eight characters | 83.450% | 82.700% | 81.975% | 85.5% | 91.3% | 71.5% |

Mineki lost 34 changed first hits, 87 plain predicates and 250 nouns.
It gained 13 changed first hits. Every lost answer remained in the list.
The ranker always prefers a longer matching span. A longer compound can
also be a useful dictionary result even when the labeler chose a shorter
noun. Treat these as disagreements with the chosen segmentation. A human
review of competing spans would help distinguish errors from useful results.

| Lookup | Engine | Recall | MRR | Mean extras |
| --- | --- | ---: | ---: | ---: |
| Distinct joined, whole | Mineki | 98.09% | .9564 | .281 |
| | Jiten | 95.59% | .9307 | .322 |
| | Yomitan | 95.12% | .9275 | .267 |
| Distinct joined, prefix | Mineki | 98.52% | .9598 | 2.098 |
| | Jiten | 97.67% | .9496 | 2.134 |
| | Yomitan | 97.41% | .9484 | 1.907 |
| Eight characters, prefix | Mineki | 99.25% | .9106 | 2.142 |
| | Jiten | 98.80% | .9040 | 2.374 |
| | Yomitan | 98.85% | .9008 | 2.004 |

### Label quality and reproducibility

On concatenated GSD test sentence tokens, 5,315 of 5,446 automatic
bare labels matched the offsets, group and target derived from the
annotated UniDic fields (5,418 reference labels). This checks the
extraction convention on GSD. It cannot certify the new texts or the
joining heuristic. The labeler and supplemental Sudachi dictionary
share UniDic ancestry. No engine gets the reference lemma or context
when generating or ranking a given spelling. Reserve further texts for
new claims once these results inform tuning.

Follow the [competition prerequisites](Competition.md#run-it). Run in
this directory from a checkout with the previous merge in its history.
See [source credits and licenses](NOTICES.md#six-text-transfer-audit).

```sh
python3 -m venv .cache/env
.cache/env/bin/python -m pip install 'SudachiPy==0.6.10' 'fugashi==1.4.0' 'unidic-lite==1.0.8'
mkdir -p .cache/cc-reference
git -C ../.. archive 7c98f9c Packages/Deinflection Benchmarks/Deinflection/Runner |
  tar -x -C .cache/cc-reference
prev=.cache/cc-reference/Benchmarks/Deinflection/Runner
swift build -c release --package-path "$prev"
previous="$(swift build --package-path "$prev" -c release --show-bin-path)/Runner"
.cache/env/bin/python -m unittest
.cache/env/bin/python transfer.py --previous "$previous"
```

The runner batches the union of spellings for efficiency. Ignore the
intermediate union averages. Use the named suites in `.cache/transfer.json`
for every breakdown, including simple ordering, paired wins and losses,
recall, reciprocal rank, ambiguity and mean extra spellings. The first
21 suite results reproduced exactly after rebuilding the reference runner
and adding the full report, published subset and book exclusion checks.
