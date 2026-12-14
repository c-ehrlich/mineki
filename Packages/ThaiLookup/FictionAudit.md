# Why ThaiLookup loses fiction taps

On the [original fiction sample](FictionBenchmark.md), **96.05% of the taps
won only by SEFR CUT BEST had the gold word second in ThaiLookup**. Most
disagreements concerned whether to treat a familiar expression as one word.
Changing the training source substantially narrowed the gap, even with no
novels in training. An experimental profile beat LATTE minimal on new
midpoints with one dictionary, but the result reversed with Mineki's bundled
dictionary. We kept the app model unchanged.

## Same dictionary, paired taps

We replayed the [adaptive ranker](TransferBenchmark.md) from Mineki with
no Apple bonus on the same 140,034 midpoint taps from 107 source files.
Each method needed the literal dictionary key and the annotated UTF-16
span. SEFR CUT used the [published offsets](https://huggingface.co/datasets/iapp/OpenThai2.0-WordSeg-Benchmark/tree/08fb0d91d870da6ed3acb7bf2a5f676e88697ea0)
with the existing longest exact dictionary fallback. Both methods used the
same keys within each column. The LEXiTRON column uses the spelling-only
[app inventory](../../docs/thai-ranking.md), before UI deduplication.

| Outcome | wty-th-en | LEXiTRON |
|---|---:|---:|
| Both correct | 123,569 | 110,619 |
| Only ThaiLookup correct | 496 | 785 |
| Only SEFR CUT correct | 6,762 | 8,720 |
| Both missed an indexed target | 454 | 772 |
| Key absent from dictionary | 8,753 | 19,138 |
| ThaiLookup correct within two choices | 130,986 | 120,359 |
| ThaiLookup correct within three choices | 131,270 | 120,854 |

The first five rows partition all taps. With wty, the **6,266** net gap
(124,065 versus 130,331) came from 6,762 losses and 496 wins. Every file
favored SEFR CUT. Missing keys lowered both scores equally within each
comparison. Only 56 losses depended on SEFR CUT's dictionary fallback.
The [benchmark authors](https://arxiv.org/pdf/2611.21300) discuss differences
in exposure to BEST. This comparison cannot establish how either model
would do on an unrelated publisher's books.

Of those 6,762 losses, 3,901 first choices contained the gold span, 2,856
were inside it and five crossed a boundary. The correct entry was second
6,495 times. These are taps. Joining two tokens can cost two midpoints.
For example, ทำให้ (“cause”) accounted for 424 longer choices when BEST
expected ทำ and ให้. ตัวเอง (“oneself”) accounted for 232. In the other
direction, ThaiLookup picked a component of ท่าทาง (“manner”) 65 times
and of เข้าใจ (“understand”) 55 times. Just rewarding shorter words would
push the latter cases in the wrong direction.

## Separating annotation from training volume

For each nested disagreement we counted the longer spelling as either a
whole token or multiple complete tokens in each training source. We ignored
fragments and gave ties no vote. For 3,758 of 6,757 nested losses the TUD
counts favored the model's mistake and the BEST nonfiction counts favored
the gold boundary. In total the latter favored the gold boundary 6,172 times.
For example, TUD used ทำให้ whole 182 times and split it four times. BEST
nonfiction split it 6,180 times and never kept it whole. For เข้าใจ the
BEST nonfiction counts were 1,309 whole and zero split. Some counts are
sparse, so this is descriptive evidence.

We swapped the boundary model and spelling evidence independently in
the same single-profile Swift implementation. We used the same dictionary,
trainer and evaluation taps. The [nonfiction control](FictionBenchmark.md#training-controls)
excludes every novel and matching evaluation lines. For a size check we
took every fifth row from the shuffled nonfiction training stream at five
different starting offsets. Each disjoint prefix stopped at the first
whole line reaching TUD's 254,600 Unicode code points after trimming each
line. The resulting samples contained 254,633–254,785 code points each.

| Boundary training | Spelling evidence | Correct midpoints out of 140,034 |
|---|---|---:|
| TUD | TUD | 123,406 (88.13%) |
| TUD-sized nonfiction | TUD | 127,081.2 mean |
| TUD | TUD-sized nonfiction | 127,611.8 mean |
| TUD-sized nonfiction | Same subset | 128,001.6 mean (91.41%) |
| Full nonfiction | TUD | 129,160 |
| TUD | Full nonfiction | 129,328 |
| Full nonfiction | Full nonfiction | 129,832 (92.71%) |

All five size-matched models improved (127,729–128,274). The full control
recovered 6,316 of the 6,762 direct losses but introduced other errors.
It finished 499 hits short of SEFR CUT. Both counts and learned boundaries
carry useful information. Matching the character budget still leaves
differences in vocabulary, genre, token count and annotation. This
experiment cannot separate those factors completely.

## Two further samples

We used previously unscored novel lines from the first 80% of the pinned
BEST shuffle. We excluded whitespace-insensitive repeats of all non-novel
rows, the last 20%, the contiguous passage, TUD, VISTEC and Wangchan
training rows, and duplicates within the sample. We assigned each remaining
line by the first byte of its whitespace-free SHA-256 digest. The first two
buckets use 0–31 and 32–63. They contain 4,978 and 4,973 eligible rows.
Both draw from the same 107 filenames. Shared passages and near duplicates
can remain. External training overlaps are unknown.

The first bucket reproduced the training-source effect. TUD got 125,583,
the five matched controls averaged 130,242.2, and the full nonfiction
control got 132,167 of 142,626. We also tried combining the [Wangchan
short-unit boundary model](TransferBenchmark.md#separate-experiment-with-smaller-units)
with VISTEC spelling evidence. After inspecting the first bucket we fixed
that combination, metrics and comparison systems before scoring the second.
We ran all three [LATTE 0.1.2](https://huggingface.co/iapp/OpenThai2.0-LATTE-WordSeg-Lite/tree/d5f39bcfb592763845ad7a5048726b0f62fd47a2)
configurations locally with the same fallback. The published SEFR CUT
predictions do not cover these samples.

| Midpoint hits | First, wty | Second, wty | Second, LEXiTRON |
|---|---:|---:|---:|
| Taps | 142,626 | 144,528 | 144,528 |
| Adaptive | 126,143 | 128,209 | 114,914 |
| Wangchan boundaries + VISTEC evidence | 127,206 | 129,221 | 116,207 |
| LATTE minimal | 126,585 | 128,782 | 116,920 |
| LATTE short | 125,794 | 127,762 | 115,652 |
| LATTE long | 122,006 | 123,893 | 110,961 |

On the second sample the experimental profile led LATTE minimal by 0.304
percentage points with wty (approximate file-clustered 95% interval +0.108
to +0.499) and trailed by 0.493 with LEXiTRON (−0.694 to −0.293).
The intervals assume independent files. Scoring all 536,953 UTF-16 offsets
reversed the improvement over the shipped model.

| Second sample, every offset | wty | LEXiTRON |
|---|---:|---:|
| Adaptive | 442,211 | 401,605 |
| Wangchan boundaries + VISTEC evidence | 441,120 | 401,524 |
| LATTE short | 445,767 | 408,784 |

On the original wty fiction sample the experiment improved from 124,065 to
124,829 midpoints. It also lost 227 TUD, 476 ORCHID and 16,711 VISTEC
midpoints on the earlier samples. A general replacement would be premature.
Next, collect independent reader choices for competing compounds and
components, sampling short and long words and taps away from the midpoint.
Keep alternatives visible while evaluating which choices readers prefer.

## Reproduce locally

Use the [fiction preparation](FictionBenchmark.md#reproduction) with
`--nonfiction`, [adaptive archive](AdaptiveBenchmark.md#reproduce-locally)
and [Wangchan preparation](TransferBenchmark.md#reproduce) through
`short.bin`. Run from this package with the same Python environment.
[BEST is CC BY-NC-SA 3.0](https://huggingface.co/datasets/nectec/best2009).
Keep its material and the research-only controls outside the package and
app. No corpus, comparison predictions or learned parameters are included
in this audit.

```sh
swift build -c release
bench=.build/release/thai-benchmark
terms="$D/input/terms.json"
"$bench" "$terms" "$F/fiction.jsonl" --adaptive "$D/adaptive.plist" \
  --audit sefr-cut-1.1-best > "$F/trace"
python3 -B Tools/audit.py "$F/fiction.jsonl" "$F/trace" \
  --evidence "$D/tud.json" "$F/nonfiction.json"
for bucket in 0 1; do
  python3 -B Tools/novels.py "$B/raw/best2009/train.parquet" "$F" \
    "$D/tud.rows" "$F/nonfiction.rows" "$F/passage.jsonl" \
    --training "$D/vistec.rows" "$D/short.rows" --bucket "$bucket" --latte
done
for n in 0 1 2 3 4; do
  c="$F/control$n"
  python3 -B Tools/evidence.py "$terms" jsonl "$c.rows" "$c.json"
  "$bench" --train "$c.rows" "$c.bin"
  "$bench" "$terms" "$F/fiction.jsonl" --model "$c.bin" --evidence "$c.json"
done
for sample in "$F/novels0.jsonl" "$F/novels1.jsonl"; do
  "$bench" "$terms" "$sample" --adaptive "$D/adaptive.plist"
  "$bench" "$terms" "$sample" --model "$D/short.bin" --evidence "$D/vistec.json" \
    --by-row > "$F/paired"
  python3 -B Tools/paired.py "$F/paired" 'minimal + fallback' --books "$sample"
done
```

For the other rows swap the indicated `.bin` and `.json` paths, substitute
the [LEXiTRON terms](../../docs/thai-ranking.md#reproducing-the-comparison)
without retraining, or add `--all` to a normal benchmark run. The audit
mode uses one midpoint per gold token and a named engine from the input
row. It emits one JSON array per line with UTF-16 coordinates, one-based
gold ranks when present, and booleans for dictionary coverage, direct
prediction success and success with fallback. Keep the traces local.
