# Does Thai tap lookup transfer to novels?

The [earlier comparisons](CorpusBenchmark.md) predicted the advantage over
Apple and NewMM on fiction. They overstated the advantage over the strongest
external models. With the TUD profile fixed in advance for edited prose,
ThaiLookup beat Apple and NewMM on every one of 107 novel source files. It
lost to SEFR CUT trained on BEST on all 107. The profile a reader uses matters.

## What was fixed before scoring

We kept the Swift implementation at `0cd2b94`, used the same 22,919-key
wty-th-en dictionary and scored literal key **and** original UTF-16 span.
The main measure is one midpoint tap per token containing a Thai consonant.
We also scored every UTF-16 position, which gives longer words more weight.
Missing keys count as misses. External methods get the same longest exact
dictionary fallback. The Swift runs below omit OS hints.

We selected the first novel file in source order from NECTEC's
[BEST 2009](https://huggingface.co/datasets/nectec/best2009/tree/685fffc4105dda00888f127d586c378bf6fa995e)
and continued through the line containing the 500th eligible token. For a
broader check we took **all** novel rows in the pinned
[OpenThai2.0 bestdd split](https://huggingface.co/datasets/iapp/OpenThai2.0-WordSeg-Benchmark/tree/08fb0d91d870da6ed3acb7bf2a5f676e88697ea0).
The two samples share three scored lines. We report them separately.

The TUD, VISTEC, dictionary-only and pooled profiles were frozen before
reading fiction scores. The nonfiction control was added afterwards and is
exploratory. Each run uses one fixed profile throughout.
No trimmed fiction row occurred verbatim in any of the final training inputs.
This check does not rule out shared phrases, near duplicates or related works.

## Contiguous passage

The passage is from `novel_00001.txt`. The corpus has no print page numbers. We used 26 consecutive lines,
of which 25 supplied 553 midpoint and 2,129 all-offset taps. We ran Apple,
PyThaiNLP 5.4.0 and the official [LATTE-WordSeg-Lite 0.1.2 wheel](https://huggingface.co/iapp/OpenThai2.0-LATTE-WordSeg-Lite/tree/d5f39bcfb592763845ad7a5048726b0f62fd47a2)
locally on these lines. The 18 published configurations cover a shuffled
subset, so they are compared in the next section.

| Method | Midpoint hits | Midpoint accuracy | Top 3 hits | All-offset hits | All-offset accuracy |
|---|---:|---:|---:|---:|---:|
| **ThaiLookup · nonfiction control** | 505 | 91.32% | 509 | 1,795 | 84.31% |
| latte-minimal | 482 | 87.16% | 509 | 1,638 | 76.94% |
| latte-short | 478 | 86.44% | 509 | 1,693 | 79.52% |
| **ThaiLookup · TUD** | 475 | 85.90% | 509 | 1,654 | 77.69% |
| **ThaiLookup · pooled** | 468 | 84.63% | 509 | 1,659 | 77.92% |
| **ThaiLookup · VISTEC** | 461 | 83.36% | 509 | 1,653 | 77.64% |
| latte-long | 456 | 82.46% | 508 | 1,632 | 76.66% |
| **ThaiLookup · dictionary only** | 455 | 82.28% | 509 | 1,592 | 74.78% |
| newmm-safe | 430 | 77.76% | 508 | 1,552 | 72.90% |
| newmm | 430 | 77.76% | 508 | 1,552 | 72.90% |
| longest | 429 | 77.58% | 508 | 1,538 | 72.24% |
| mm | 424 | 76.67% | 508 | 1,532 | 71.96% |
| apple | 424 | 76.67% | 508 | 1,543 | 72.48% |
| Longest indexed span | 406 | 73.42% | 508 | 1,480 | 69.52% |

Of the TUD profile’s 78 misses, 44 targets had no dictionary key, 19 first
choices were longer than the annotation and 15 were shorter. All 509 indexed
targets appeared in the top three. For example, the ranker sometimes offered
ตัดสิน (“judge”) for ตัดสินใจ (“decide”). In the other direction it chose
ตัวเอง (“oneself”) where the corpus split the expression into ตัว and เอง.
The longer expression may be useful to a learner. The score rewards
agreement with the annotation and cannot resolve that question.

## All published novel rows

The 4,809 eligible lines from 107 filenames supplied 140,034 midpoint taps,
131,281 indexed targets and 524,015 all-offset taps. We replayed 18 published
sets of predicted offsets, and ran Apple locally. Models with several settings
appear more than once. A filename need not identify a distinct book or author.

| Method | Midpoint hits | Midpoint accuracy | Top 3 hits | All-offset hits | All-offset accuracy |
|---|---:|---:|---:|---:|---:|
| sefr-cut-1.1-best | 130,331 | 93.07% | 131,264 | 459,453 | 87.68% |
| deepcut-0.7.0.0 | 130,328 | 93.07% | 131,264 | 459,436 | 87.68% |
| attacut-1.0.6-sc | 130,214 | 92.99% | 131,267 | 458,846 | 87.56% |
| attacut-1.0.6-c | 129,996 | 92.83% | 131,266 | 457,526 | 87.31% |
| **ThaiLookup · nonfiction control** | 129,832 | 92.71% | 131,276 | 457,279 | 87.26% |
| sefr-cut-1.1-ws1000 | 129,596 | 92.55% | 131,256 | 454,784 | 86.79% |
| khammoon-0.1.0 | 124,287 | 88.75% | 131,191 | 417,752 | 79.72% |
| openthai2.0-latte-wordseg-lite-minimal | 124,277 | 88.75% | 131,190 | 417,579 | 79.69% |
| openthai2.0-latte-wordseg-lite-short | 123,768 | 88.38% | 131,199 | 433,389 | 82.71% |
| **ThaiLookup · TUD** | 123,406 | 88.13% | 131,266 | 426,983 | 81.48% |
| **ThaiLookup · pooled** | 122,170 | 87.24% | 131,273 | 428,375 | 81.75% |
| oskut-1.3-ws | 121,825 | 87.00% | 131,187 | 412,620 | 78.74% |
| **ThaiLookup · VISTEC** | 120,062 | 85.74% | 131,245 | 422,129 | 80.56% |
| openthai2.0-latte-wordseg-lite-long | 119,972 | 85.67% | 131,173 | 422,135 | 80.56% |
| oskut-1.3-scads | 119,740 | 85.51% | 131,176 | 419,934 | 80.14% |
| **ThaiLookup · dictionary only** | 119,266 | 85.17% | 131,219 | 416,476 | 79.48% |
| tltk-1.11 | 114,116 | 81.49% | 131,193 | 405,343 | 77.35% |
| pythainlp-5.4.0-longest | 112,097 | 80.05% | 131,171 | 396,810 | 75.72% |
| pythainlp-5.4.0-newmm-safe | 111,532 | 79.65% | 131,171 | 395,780 | 75.53% |
| pythainlp-5.4.0-newmm | 111,529 | 79.64% | 131,173 | 395,774 | 75.53% |
| nlpo3-1.4.0 | 111,526 | 79.64% | 131,173 | 395,769 | 75.53% |
| pythainlp-5.4.0-mm | 110,450 | 78.87% | 131,167 | 392,177 | 74.84% |
| pythainlp-5.4.0-nercut | 110,423 | 78.85% | 131,167 | 392,084 | 74.82% |
| apple | 110,422 | 78.85% | 131,177 | 393,000 | 75.00% |
| Longest indexed span | 105,667 | 75.46% | 131,164 | 377,582 | 72.06% |

The gap to SEFR CUT BEST was −4.945 percentage points for the TUD profile
(approximate 95% interval −5.151 to −4.739, clustered by file). The gap to
LATTE short was −0.259 points (−0.430 to −0.087). TUD beat LATTE short on
40 files, tied on 3 and lost on 64. The TUD profile returned suggestions for
7,470 of 8,753 missing keys. Showing a plausible component can still give a
wrong first choice.

These rankings include substantial differences in training exposure. The
[benchmark paper](https://arxiv.org/pdf/2611.21300) reports exposure to BEST
test lines for several leading systems, including BEST-trained systems and khammoon (§4.2). Its
deduplication removes repeated lines against a specific split. It cannot
undo exposure from other training splits. We have no independent record of
each model’s training examples.

## Training controls

- **One pooled profile.** We tried ordered and shuffled mixtures on TUD
  development and the first 800 VISTEC training posts. We chose the mixture
  with the highest mean midpoint accuracy across these development sets.
  It uses VISTEC training posts after the first 800, followed by eight copies
  of the much smaller TUD training split. This produced 6,492/7,445 TUD and
  540,956/627,254 VISTEC test hits, below the matched profiles’ 6,675 and
  543,596. It also trailed TUD on fiction midpoints, despite a modest
  all-offset improvement. We kept the existing library defaults.
- **Nonfiction control.** After the first comparison we used the same trainer
  and settings on the first 80% of the OpenThai BEST shuffle, excluding every
  novel file and all exact trimmed matches with evaluation text. This removed
  three copies of a one-word line shared with the passage. The remaining
  79,035 training lines yielded 6,426 more correct fiction midpoints than
  the TUD profile. The difference from SEFR CUT BEST fell to −0.356 points
  (−0.432 to −0.281). This suggests annotation conventions and corpus
  coverage matter. The control also changes corpus size and composition, so
  it cannot isolate a single cause. It is a local noncommercial experiment.

## Reproduction

Use the [profile instructions](CorpusBenchmark.md) to prepare `$D/input/terms.json`,
the TUD and VISTEC profiles and the two segmented training files. In a separate
scratch directory `$B`, follow the pinned OpenThai reproduction instructions
to build `data/bestdd.jsonl` from the official sources and keep the 18
`predictions/*/bestdd.words.jsonl.gz` files. The helper verifies both the raw
Parquet and derived split hashes and checks each shuffled source line.
Use Python 3.9+, PyArrow, PyThaiNLP 5.4.0 and the pinned LATTE wheel.
Omit `--latte` to skip the local neural model.

```sh
F="$D/fiction"
python3 -B Tools/fiction.py "$B/raw/best2009/train.parquet" "$B" "$F" --latte --nonfiction
cat "$D/vistec.rows" > "$F/pooled.rows"
for i in 1 2 3 4 5 6 7 8; do cat "$D/tud.rows" >> "$F/pooled.rows"; done
swift build -c release
for name in pooled nonfiction; do
  python3 Tools/evidence.py "$D/input/terms.json" jsonl "$F/$name.rows" "$F/$name.json"
  .build/release/thai-benchmark --train "$F/$name.rows" "$F/$name.bin"
done
for profile in plain "$D/tud" "$D/vistec" "$F/pooled" "$F/nonfiction"; do
  set --
  if [ "$profile" != plain ]; then set -- --evidence "$profile.json" --model "$profile.bin"; fi
  for sample in passage fiction; do
    .build/release/thai-benchmark "$D/input/terms.json" "$F/$sample.jsonl" "$@"
    .build/release/thai-benchmark "$D/input/terms.json" "$F/$sample.jsonl" "$@" --all
  done
  .build/release/thai-benchmark "$D/input/terms.json" "$F/fiction.jsonl" "$@" --by-row > "$F/result.paired"
  python3 Tools/paired.py "$F/result.paired" 'sefr-cut-1.1-best + fallback' --books "$F/fiction.jsonl"
done
```

BEST 2009 is credited to NECTEC and Kosawat et al. (2009), CC BY-NC-SA 3.0.
See the [benchmark credits and terms](https://huggingface.co/datasets/iapp/OpenThai2.0-WordSeg-Benchmark/blob/08fb0d91d870da6ed3acb7bf2a5f676e88697ea0/NOTICE).
The package’s MIT license covers the original tools and synthetic tests.
Keep all raw and derived data outside the repository, including profiles,
predictions and passages. No external weights or corpus files are distributed.
