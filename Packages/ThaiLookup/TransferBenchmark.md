# Sharing evidence between Thai ranking profiles

With the [same archive as PR #24](AdaptiveBenchmark.md), the updated ranker
got **5,198 more first choices right** across the six earlier samples. It also
improved on fresh lines from BEST. Academic Thai remains a weak spot.

## What changed

The selector still uses the whole input. Below −7 it uses the alternate
profile alone. At +2 or above it uses the primary profile alone. Empty input
and an exactly zero score keep the primary default. In between, the primary
profile supplies the path and the alternate supplies two extra signals.

- Add one quarter of the alternate boundary score, rounded to the nearest
  integer. This penalizes spans starting or ending inside another word.
- Add the rounded value of `8 × log((whole + 1) / (split + 1))` using alternate
  observations of the spelling. A component often observed on its own can
  outrank a longer phrase even when both have plausible endpoints.

These adjustments affect ranking only. The first profile for this experiment
was TUD and the second was VISTEC. The dictionary, weights, selector, candidate
set and original UTF-16 coordinates stayed fixed. The same archive now yields
different rankings on some inputs. The plain and single-profile initializers
are unchanged. No archive or dictionary ships with the package.

## Fresh lines

We used the first 800 raw rows each from the pinned OpenThai `bestdev` and
`orchiddev` sets as development examples, alongside the previous TUD, VISTEC
and PUD development sets and a separate short-unit sample described below.
We compared alternate boundary weights, whole/split adjustments and selector
thresholds on both midpoint and all-offset taps. We froze the ranking code
before scoring the remaining rows. We excluded exact trimmed repeats of
the first 800 in the corresponding set, both training sources and earlier
fiction, passage, other BEST, ORCHID and Wangchan evaluation lines.
Lines from the same file can occur on both sides of this split. This tests
new text from familiar sources, with possible near duplicates.

Every method used the same 22,919-key wty-th-en dictionary. A hit requires
the exact original span and literal headword. Missing keys count as misses.
The primary measure taps the UTF-16 midpoint of each token containing a Thai
consonant. The secondary measure taps every UTF-16 unit in the same tokens.
Swift runs omit OS hints. We replayed all three available LATTE configurations
on these splits with the [same dictionary fallback](CorpusBenchmark.md).

| Sample | Taps | PR #24 | Updated | Best LATTE | Apple with fallback |
|---|---:|---:|---:|---:|---:|
| BEST midpoint | 448,457 | 386,643 | 389,171 | 388,597 minimal | 336,771 |
| BEST all offsets | 1,853,816 | 1,430,653 | 1,435,655 | 1,454,822 short | 1,292,009 |
| ORCHID midpoint | 16,296 | 12,581 | 12,590 | 12,981 short | 12,087 |
| ORCHID all offsets | 81,868 | 49,898 | 49,813 | 53,010 short | 51,464 |

On BEST midpoints, the change from PR #24 was +0.564 percentage points
(approximate 95% interval +0.513 to +0.614, clustered by filename). Across
505 files it won 379, tied 57 and lost 69. Against LATTE minimal the gap
was +0.128 points (−0.012 to +0.268). That result is consistent with a tie.
On ORCHID the gain over PR #24 was +0.055 points (−0.134 to +0.244, grouped
by row). The all-offset result favored the previous ranker. These intervals
assume independent groups and ignore selection among comparators.

## Earlier samples

These samples informed earlier iterations. Each column uses one fixed
configuration throughout. The [earlier report](AdaptiveBenchmark.md)
lists competing methods and explains training exposure.

| Midpoint sample | Taps | PR #24 | Updated | Change | All-offset change |
|---|---:|---:|---:|---:|---:|
| TUD | 7,445 | 6,677 | 6,692 | +15 | +66 |
| VISTEC | 627,254 | 541,201 | 541,560 | +359 | +1,072 |
| BEST fiction | 140,034 | 123,277 | 124,065 | +788 | +1,574 |
| BEST other | 315,640 | 270,420 | 272,122 | +1,702 | +3,540 |
| ORCHID | 20,147 | 15,641 | 15,661 | +20 | −149 |
| Wangchan | 385,078 | 319,591 | 321,905 | +2,314 | +6,691 |
| Total | 1,495,598 | 1,276,807 | 1,282,005 | +5,198 | +12,794 |

The original [contiguous passage](FictionBenchmark.md) improved from 469
to 474 of 553. It overlaps the fiction sample and is excluded from totals.
On the full fiction sample, midpoint accuracy rose to 88.60%, still below
SEFR CUT BEST at 93.07%. Of the six earlier sets, only TUD surpassed the
strongest published comparator at midpoint.

Across these six samples, top-three hits rose from 1,380,058 to 1,380,139.
Top five lost one hit. The updated model got 1,284,477 spans right and
still offered suggestions for 98,829 of the 115,000 missing keys. With Apple
hints, the conservative API returned 483,670 correct decisions out of 495,028
(97.71%). It withheld 46 previously correct decisions on net and returned
13 fewer guesses for missing keys.

### Cost

On an M4 Mac in release mode, primary and alternate models share the same
trie. The archive stayed at 5,581,005 bytes. The new array adds one integer
per indexed term. Index construction including archive decoding took 453–461 ms.
Median/p95 analysis times in microseconds were 75/250 on TUD, 120/405 on
the first 800 raw BEST rows and 245/303 on VISTEC development. PR #24 took
60/200, 100/343 and 231/271 respectively. These single runs used precomputed
Apple hints and excluded tokenization and per-tap sorting. Device performance
remains unmeasured.

## Separate experiment with smaller units

Wangchan's gold labels represent morphemes. Learners may want the whole
compound instead. We tested a dedicated single profile with the existing
trainer. The automatic model above never loads these counts or weights.

[Typhoon's dataset card](https://huggingface.co/datasets/typhoon-ai/khammoon-data/blob/400ded8987db49d20ac532eb4947eb636b54ae08/README.md)
identifies 5,014 training documents with CC BY-SA 4.0 text and corrected
machine labels. We used only those rows from the Wangchan training file.
In an initial experiment we held back the first 250 eligible documents and
removed lines matching earlier evaluation and development inputs. The smaller
units helped on similarly labeled text but hurt academic word lookup.
For the dedicated profile we used all 5,014 eligible documents, split at
newlines, dropped lines without Thai consonants and removed 4,023 lines
matching trimmed Wangchan evaluation text plus 2,788 training repeats.
The resulting 59,570 lines contained 2,421,901 tokens. Related passages
or repeated prompts can remain. The label generator has its own training
history. This is an exploratory matched-task comparison.

On the 385,078 Wangchan midpoints the specialist got **371,009 (96.35%)**.
LATTE minimal got 372,375 (96.70%). The difference was −0.355 points
(−0.414 to −0.295, grouped by the 2,000 source documents). At every offset
the scores were 1,346,940 and 1,350,427 of 1,432,260 respectively.
The specialist found 374,753 of 374,762 indexed midpoint targets in its top
three. Its result should stay separate from the mixed-source totals.

## Reproduce

Use the [previous preparation steps](AdaptiveBenchmark.md) for `$D`, `$B`,
`$F`, the archive and evaluation files. Rebuild `bestdev` and `orchiddev`
using the same [OpenThai snapshot](https://huggingface.co/datasets/iapp/OpenThai2.0-WordSeg-Benchmark/tree/08fb0d91d870da6ed3acb7bf2a5f676e88697ea0)
and put each split's three published prediction files in the corresponding
`$B/predictions` subdirectories. Use Python with PyArrow installed. Build
the previous executable from commit `0ddf31f` and set `OLD` to its path.

```sh
swift build -c release
bench=.build/release/thai-benchmark
python3 -B Tools/transfer.py "$B" "$D/held" "$B/raw/best2009/train.parquet" \
  --training "$D/tud.rows" "$D/vistec.rows" \
  --earlier "$F/fiction.jsonl" "$F/other.jsonl" "$F/passage.jsonl" \
  "$D/input/orchidndd.jsonl" "$D/input/khm.jsonl"
for sample in bestdev orchiddev; do
  input="$D/held/$sample.jsonl"
  set -- "$D/input/terms.json" "$input" --adaptive "$D/adaptive.plist"
  for run in "$OLD" "$bench"; do
    "$run" "$@"
    "$run" "$@" --all
  done
  "$OLD" "$@" --by-row > "$D/$sample.old"
  "$bench" "$@" --by-row > "$D/$sample.new"
  set --
  if [ "$sample" = bestdev ]; then set -- --books "$input"; fi
  python3 -B Tools/paired.py "$D/$sample.new" swift --against "$D/$sample.old" "$@"
done
```

For the separate experiment, save the pinned
[Wangchan training file](https://huggingface.co/datasets/typhoon-ai/khammoon-data/resolve/400ded8987db49d20ac532eb4947eb636b54ae08/llm_labelled/wangchan.jsonl)
outside the checkout. The converter verifies its digest before filtering.

```sh
python3 -B Tools/morphemes.py "$D/wangchan.jsonl" "$D/input/khm.jsonl" "$D/short.rows"
python3 -B Tools/evidence.py "$D/input/terms.json" jsonl "$D/short.rows" "$D/short.json"
"$bench" --train "$D/short.rows" "$D/short.bin"
"$bench" "$D/input/terms.json" "$D/input/khm.jsonl" --model "$D/short.bin" --evidence "$D/short.json"
```

The package distributes original MIT code and synthetic fixtures only.
The WangchanThaiInstruct source is credited to Limkonchotiwat et al. (2025)
and the added labels to Sirichotedumrong et al. (2026). The mixed archive
retains the [earlier data considerations](AdaptiveBenchmark.md). Keep
external data, dictionary keys, profiles and derived weights separate.
BEST, ORCHID and Wangchan test data were used for local noncommercial
evaluation. See [OpenThai's source terms](https://huggingface.co/datasets/iapp/OpenThai2.0-WordSeg-Benchmark/blob/08fb0d91d870da6ed3acb7bf2a5f676e88697ea0/NOTICE).
