# Japanese lookup competition

## Objective fixed before this round

Compare the pinned Jiten and Yomitan **generators** and Mineki on identical
spans. The competitors' full applications have their own preprocessing,
dictionaries and presentation. This is a controlled lookup experiment.

- Keep the original Jiten gates for every old suite and scan mode, including
  full whole-span generation. Keep identity and all valid readings available.
- For new experiments measure hits, top-1, mean reciprocal rank (MRR, zero
  for a miss), extra distinct spellings and the fraction of rows with any
  extra. First acceptable spelling wins for ranking. Keep all OOV rows.
  Deduplicate by spelling and put longer matching spans first for scans.
- Score all three with **both** a conventional identity-first, common-first
  order and the same new Swift ranker. Resolve exact ties deterministically.
  Neither ordering can use row labels, neighboring tokens, suite or engine
  identity. Use exact POS when provided and category masks where provided.
  Also audit family-level matching for all three.
- Reserve the entire Kyoto University Web Document Leads Corpus (KWDLC)
  as the blind check. Exclude any surface or target shared with development
  fixtures, GSD or PUD. Evaluate unique changed verb and i-adjective spans,
  uninflected verbs and i-adjectives, and ordinary nouns separately. Use
  the annotated morpheme surface and lemma directly. Weight the three groups
  50%, 25%, 25% so nouns cannot swamp the inflection question.
- Call an overall win only if balanced whole and prefix top-1 and MRR with
  the new ranker meet or beat each reference with either ordering, with no
  balanced recall loss and at least one strict ranking gain per competitor.
  Report extra spellings, uninflected mistakes and speed separately even
  when another engine wins them. Avoid assigning invented costs to latency
  or legitimate alternative analyses. Report small margins as such.
- Use GSD and PUD, local fixtures, new conversational stress cases and
  uninflected development controls for iteration. Freeze implementation
  before scoring KWDLC. No corpus tables, learned examples or baseline
  outputs in the package. Time warmed generation on the same term stream
  without file I/O, scoring or process startup.

## Run it

From `Benchmarks/Deinflection`, use the [original prerequisites](README.md#reproduce)
plus Node 22. No npm packages are needed. See the [notices](NOTICES.md)
before running the optional KWDLC research evaluation. Downloaded tools,
corpora, dictionary metadata and per-row results remain in `.cache/`.

```sh
python3 -m unittest
python3 competition.py --check
python3 competition.py --holdout --check
python3 competition.py --holdout --family --check
python3 competition.py --time
python3 competition.py --holdout --time

# Also require all original labels and check the original ambiguity ceilings.
python3 benchmark.py --check --require-generated
python3 benchmark.py --validate --check --require-generated
python3 benchmark.py --pud --check --require-generated
```

Use the default competition for development. Inspect
`.cache/competition-dev.json` or `.cache/competition-blind.json` by order,
mode, engine and group. Each group records metrics and ordered per-row
matches. `--family` adds a filename suffix. The primary run independently
replays Swift's public `lookup` method against the dictionary and fails if
its ordering or membership differs from the evaluator, including on prefix
scans. An empty-cache rerun reproduced both primary reports byte for byte.

## Controlled comparison

- [prepare.py](prepare.py) verifies upstream downloads. Jiten
  `4e375cb6765694888027deeb6b0facf73fb37581` and Yomitan
  `a169a10e0f92094f4845a4730068561b184d3273` run as external .NET and
  Node processes. The Node adapter calls LanguageTransformer with the
  Japanese descriptor and asks it for POS condition flags. A result must
  intersect the dictionary's v1, v5, vs, vk, vz or adj-i mask. The other
  engines supply specific JMdict tags. Only the identity bypasses tag checks.
  The family audit collapses subtypes equally, including adj-ix into adj-i.
- Match the [same JMdict snapshot and index](README.md#reproduce) throughout.
  Common means the spelling or reading is marked common in at least one
  entry. Synthetic suru entries inherit the noun flag. This is a coarse
  priority signal. Both rankers see exactly the same metadata. The simple
  ranker prefers the input, then common forms, then lexical order. The
  Swift ranker scores grammatical evidence and priority independently for
  each surviving spelling. We rank the union once per span and restrict
  that order to each engine's own results. No candidate is transferred.
- Scanning means every nonempty prefix of the supplied span, longest first,
  with a spelling counted only on its first occurrence. There is no trailing
  sentence context. Neither scan mode tests word-boundary detection, sense
  ranking, or a full application.
- Development combines the pinned GSD and PUD splits for diagnostic purposes.
  It uses the [existing extraction](README.md#reproduce) for changed forms
  and takes unchanged predicate tokens and ordinary nouns with matching
  UniDic spelling as controls. There are 4,276 changed rows, 1,040 plain
  predicates and 12,770 nouns. The targeted, synthetic and 48 self-authored
  conversation cases appear in the JSON as diagnostics outside the weighted
  score. For these diagnostics, any accepted spelling counts. The original
  benchmark separately requires all alternatives on ambiguity checks.
- Holdout uses all KWDLC documents at
  `c6ae49d29eca4e1134c6676d682adf5ed6a25f5a`. Read the main KNP
  morpheme records, skipping metadata and alternative parses. Use surface
  and orthographic lemma for verbs, i-adjectives and unchanged common nouns.
  Group by surface within each stratum, keeping all lemmas. Remove a row
  if its surface or any lemma occurs among development surfaces or lemmas.
  Prefixes and grammatical patterns may overlap. KWDLC often splits off
  auxiliaries, so its changed rows include many short stems. Counts measure
  distinct examples rather than token frequencies.

## Blind results

The decision rule was committed before tuning. Source was frozen at
`699593672d3a22083838b26ba98089335ca035b2` before evaluating KWDLC.
All three generators below use the same grammatical ranker. Extras are
mean distinct non-target spellings per input. Some are valid homographs.

| Scan | Generator | Recall | Top-1 | MRR | Extras | Any extra |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Whole | Mineki | 88.04% | 79.20% | .8344 | .3150 | 27.39% |
| Whole | Jiten | 85.66% | 76.46% | .8074 | .3662 | 29.08% |
| Whole | Yomitan | 83.96% | 75.90% | .7971 | .3105 | 26.90% |
| Prefix | Mineki | 88.38% | 79.33% | .8368 | 1.9942 | 89.02% |
| Prefix | Jiten | 86.00% | 76.60% | .8097 | 2.0559 | 89.02% |
| Prefix | Yomitan | 83.96% | 75.90% | .7971 | 1.8553 | 88.05% |

| Whole-input first hits | Rows | Mineki | Jiten | Yomitan |
| --- | ---: | ---: | ---: | ---: |
| Changed predicates | 734 | 531 | 492 | 482 |
| Unchanged predicates | 299 | 256 | 256 | 256 |
| Unchanged nouns | 5,185 | 4,484 | 4,468 | 4,492 |

On changed predicates, Mineki alone got the first result right on 46 rows
versus seven for Jiten in their paired comparison, and 57 versus eight for
Yomitan. The noun result favors Yomitan by eight rows. The dictionary lacks
all accepted targets for 53 changed predicates, 38 plain predicates and 606
nouns. Mineki misses another 33 changed predicates after filtering, including
kana-only clipped stems, informal spelling and incompatible tags.

Two sensitivity checks kept the lead. With simple ordering, whole-input
top-1 was 73.26% for Mineki, 70.20% for Jiten and 70.06% for Yomitan.
With family filtering and grammatical ranking, whole-input top-1 was
78.90%, 76.15% and 75.90% respectively. All of these examples are now
known. Reserve new data for future claims of blind improvement.

## Iterations on development

| Change | Weighted whole top-1 | MRR | Noun first hits |
| --- | ---: | ---: | ---: |
| Simple identity and common priority, original grammar | 81.29% | .8756 | 11,311 |
| Initial grammatical weights | 86.43% | .9025 | 10,908 |
| Irregular and lexical predicate evidence | 88.36% | .9127 | 11,143 |
| Contractions, clause tails and auxiliary composition | 88.71% | .9168 | 11,143 |
| Aggressive stem preference, experimental | 89.72% | .9226 | 11,012 |
| Final voice and noun handling with constrained clipped stems | 89.58% | .9216 | 11,178 |

We kept the small top-1 tradeoff to protect unchanged words. An unrestricted
a-row stem pass failed several original ambiguity gates. Requiring kanji for
this analysis restored them. All 48 conversational examples now rank their
target first, up from 25 with initial weights and 27 available at all.
As a cross-check, Yomitan reproduced the earlier 298/331 targeted,
525/600 synthetic and 509/595 GSD development recovery counts.
The current whole-input extras for targeted, synthetic, GSD development,
GSD former validation and PUD are 99, 179, 316, 755 and 24 respectively.
All original generation checks still pass.

## Timing

Median batch time in microseconds per span on an Apple M4 Mac, Swift 6.2.4
release, .NET SDK 10.0.405 release and Node 22.22.0. Split sorted unique
prefixes round-robin into nine disjoint batches. Discard the first two for
warmup, then measure seven first visits. Repeat the entire stream seven
times in the same process to measure reuse. Count generated forms on each
pass. A cache hit can dominate the repeat measurement. No external cache
is added. Mineki keeps no cross-call word cache.

| Stream | Generator | First visit | Repeat |
| --- | --- | ---: | ---: |
| Development, 32,083 spans | Mineki | 1.631 | 1.608 |
| Development | Jiten | 7.125 | .034 |
| Development | Yomitan | 2.257 | 2.150 |
| KWDLC, 12,935 spans | Mineki | 1.575 | 1.523 |
| KWDLC | Jiten | 4.340 | .027 |
| KWDLC | Yomitan | 1.574 | 1.417 |

On development, first visits took 52.017 µs with the original last-character
index and 2.885 µs with a reversed trie. Scalar traversal and deferred set
construction reduced that further. Both performance refactors were checked
against the preceding candidate sets across the development stream. The
KWDLC first-visit gap with Yomitan is negligible. Timing varies by machine
and excludes dictionary lookup, ranking, app UI and process startup.
