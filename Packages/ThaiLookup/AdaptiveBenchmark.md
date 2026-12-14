# One Thai lookup model for mixed sources

These results describe the initial selector in PR #24. See the
[follow-up comparison](TransferBenchmark.md) for the current ranking rule.

With one fixed archive and no source labels at inference, adaptive ranking
got **1,276,807 of 1,495,598** midpoint taps right (85.37%). The earlier
[pooled model](FictionBenchmark.md) got 82.96% and a fixed TUD profile got
84.41%. The largest gain over pooling came from Wangchan. A fixed TUD
profile still did better on Wangchan and fiction. For a known source, try
the relevant fixed profile first.

## What changed

[The trainer](Sources/ThaiBenchmark/Train.swift) fits separate boundary
models and a binary classifier for two segmented sources. The primary
profile here is TUD. The alternate is VISTEC. Both use the same rows and
counts as the [fixed profiles](CorpusBenchmark.md). No BEST, ORCHID,
Wangchan, test predictions or OS boundaries enter training.

- Each boundary model uses 2 MiB of signed bytes, half the original number of
  hash buckets. The selector uses 128 KiB. The complete binary property list
  with both sets of counts took 5,581,005 bytes. The pooled binary and JSON
  together took 6,778,827 bytes. These sizes depend on the evidence files.
- VISTEC development posts clustered near 278 scalars. TUD sentences were
  much more variable. To reduce reliance on length, each training pair uses
  equal-length excerpts capped at 256 scalars. The smaller source cycles.
  Four passes vary excerpt starts deterministically.
- [The selector](Sources/ThaiLookup/Adaptive.swift) sums hashed one-to-four
  scalar feature weights and divides by the square root of the feature count.
  It switches to VISTEC only below −7. Empty input defaults to TUD. The
  classifier sees the whole input once. A single dictionary trie enumerates
  the same candidates for both profiles. Explicit selections keep priority.
- This conservative cutoff misses short social messages. It switched on
  740/800 full VISTEC development posts, 331/800 when limited to the first 60
  scalars and 176/800 when limited to the first 30. These are source classifications, not lookup scores.

## First choices

Each Thai consonant-containing target contributes a tap at its UTF-16 midpoint.
A hit requires the exact original span and literal headword. Missing spellings
count as misses. All runs use the same 22,919-key wty-th-en dictionary.
Swift columns omit Apple hints. Apple and the strongest of 18 published
external configurations use the same exact dictionary fallback as in the
[earlier evaluation](CorpusBenchmark.md). The external winner varies by set.

| Source | Taps | TUD | VISTEC | Pooled | Adaptive | Apple | Best external |
|---|---:|---:|---:|---:|---:|---:|---:|
| TUD | 7,445 | 6,675 | 5,884 | 6,492 | 6,677 | 5,618 | 6,574 |
| VISTEC | 627,254 | 522,879 | 543,596 | 540,956 | 541,201 | 500,664 | 543,310 |
| BEST fiction | 140,034 | 123,406 | 120,062 | 122,170 | 123,277 | 110,422 | 130,331 |
| BEST other | 315,640 | 270,634 | 246,599 | 265,153 | 270,420 | 232,207 | 293,369 |
| ORCHID | 20,147 | 15,674 | 14,677 | 16,070 | 15,641 | 15,035 | 16,388 |
| Wangchan | 385,078 | 323,224 | 252,675 | 289,887 | 319,591 | 240,867 | 372,375 |

Giving each of the six rows equal weight yields 85.05% adaptive, 84.77%
TUD, 78.00% VISTEC and 83.29% pooled. The winners among the external
configurations were LATTE short, OSKut SCADS, SEFR CUT BEST on both BEST
subsets, TLTK and LATTE minimal respectively. The adaptive model beat the
strongest external on TUD alone. These are replays of published boundaries.
Training exposure varies, including reported overlap on BEST. See the
[paper](https://arxiv.org/pdf/2611.21300) and [fiction audit](FictionBenchmark.md).
The corpus conventions can disagree with one another and with a learner's
preferred compound or sense.

### What was held out

Three transfer checks informed the final configuration.

1. A first selector with one pass, a 64-scalar cap and cutoff −1 scored
   15,509 on the then-unseen ORCHID test, 561 below pooling. It got 121,903
   on fiction. We had already seen aggregate TUD, VISTEC and fiction results.
2. Initializing the primary boundary weights from VISTEC and using four
   selector passes, a 256-scalar cap and cutoff −3 improved ORCHID to 15,654
   and fiction to 122,268. On the then-unseen 2,000 Wangchan test documents
   it scored 300,250, ahead of pooling but 22,974 behind fixed TUD. It
   switched to the social profile on 23% of lines. It did better than the
   final configuration on VISTEC (543,143) and ORCHID.
3. We restored independent training and chose the least strict integer
   cutoff switching at most 0.5% of each edited development sample to the
   social profile. It switched on 1/362 TUD and 0/791 PUD rows. The decision
   to tighten the cutoff followed the transfer failures. Those earlier tests
   are now exploratory. We froze code and weights before scoring **all
   non-novel BEST bestdd rows** for the first time. This is a new subset
   from a familiar benchmark, with the same annotation conventions as the
   novels. The prior research-only control trained on a separate partition
   and was excluded from all these models.

The last check covered 8,084 eligible lines in 399 files. Adaptive beat
pooling by 1,159 encyclopedia, 2,383 news and 1,725 article hits. It won
323 files, tied 10 and lost 66. No trimmed line from that check, ORCHID
or Wangchan matched a training row exactly. Near duplicates are possible.

| Adaptive minus pooled | Extra hits | Percentage points | Approximate 95% interval |
|---|---:|---:|---:|
| TUD | +185 | +2.485 | +1.689 to +3.281 |
| VISTEC | +245 | +0.039 | −0.001 to +0.079 |
| BEST fiction | +1,107 | +0.791 | +0.597 to +0.984 |
| BEST other | +5,267 | +1.669 | +1.490 to +1.848 |
| ORCHID | −429 | −2.129 | −2.502 to −1.757 |
| Wangchan | +29,704 | +7.714 | +7.458 to +7.970 |

[Paired intervals](Tools/paired.py) group by BEST filename, Wangchan document
or input row elsewhere. They assume independent groups and omit uncertainty
from tuning. On the earlier contiguous passage, adaptive got 469/553 versus
468 pooled and 475 TUD. It is excluded from the totals because of overlap.

## Other measures

The second test taps every UTF-16 unit of every eligible word. Longer words
matter more. Fiction reverses direction against pooling. On ORCHID, Apple
with fallback also beats adaptive at this weighting (63,176 first choices).

| Source | Midpoint top 3 | Indexed midpoints | All taps | All top 1 pooled | All top 1 adaptive | All top 1 best external |
|---|---:|---:|---:|---:|---:|---:|
| TUD | 7,106 | 7,106 | 30,122 | 25,026 | 25,357 | 25,310 |
| VISTEC | 554,366 | 554,473 | 2,441,863 | 1,888,854 | 1,896,036 | 1,914,985 |
| BEST fiction | 131,264 | 131,281 | 524,015 | 428,375 | 427,321 | 459,453 |
| BEST other | 295,511 | 295,603 | 1,349,895 | 1,024,474 | 1,026,322 | 1,147,289 |
| ORCHID | 17,365 | 17,373 | 99,007 | 64,749 | 61,133 | 68,401 |
| Wangchan | 374,446 | 374,762 | 1,432,260 | 1,067,561 | 1,171,304 | 1,350,427 |

Adaptive got 1,279,207 midpoint spans right and returned 1,380,058 correct
span/key pairs in the top three, just 540 short of the indexed count. It
offered suggestions on 98,829 of 115,000 missing keys. With Apple hints,
`supportedMatch` returned 495,087 decisions, 483,716 correct (97.70%),
including 10,731 decisions on missing keys among its errors.

On an M4 Mac, release index creation including archive decoding took 439–453 ms.
Sentence analysis with precomputed Apple hints took 63/204 µs median/p95 for
TUD and 246/300 µs for VISTEC. These exclude tokenization and per-tap sorting.
Build the index off the UI thread and reuse it. Device performance is unmeasured.

## Reproduce locally

Follow the [profile instructions](CorpusBenchmark.md) and [fiction preparation](FictionBenchmark.md)
for the training rows, counts, pooled model, dictionary, BEST and external offsets.
Use the same [OpenThai snapshot](https://huggingface.co/datasets/iapp/OpenThai2.0-WordSeg-Benchmark/tree/08fb0d91d870da6ed3acb7bf2a5f676e88697ea0)
to reconstruct `orchidndd` and `khm` with its source and test checksums.
Keep those files under `$B/data` and their 18 prediction files each under
`$B/predictions`. Use the Python environment from the fiction run.

```sh
swift build -c release
bench=.build/release/thai-benchmark
"$bench" --train-adaptive "$D/tud.rows" "$D/tud.json" \
  "$D/vistec.rows" "$D/vistec.json" "$D/adaptive.plist"
python3 -B Tools/fiction.py "$B/raw/best2009/train.parquet" "$B" "$F" --other-genres
for name in orchidndd khm; do
  python3 -B Tools/openthai.py "$B" "$name" "$D/input/$name.jsonl"
done
for name in tud vistec fiction other orchidndd khm; do
  sample="$D/input/$name.jsonl"
  case "$name" in fiction|other) sample="$F/$name.jsonl" ;; esac
  set -- "$D/input/terms.json" "$sample" --adaptive "$D/adaptive.plist"
  "$bench" "$@"
  "$bench" "$@" --all
  "$bench" "$@" --by-row > "$D/$name.adaptive"
  "$bench" "$D/input/terms.json" "$sample" --model "$F/pooled.bin" \
    --evidence "$F/pooled.json" --by-row > "$D/$name.pooled"
  set --
  case "$name" in
    fiction|other) set -- --books "$sample" ;;
    khm) set -- --documents "$sample" ;;
  esac
  python3 -B Tools/paired.py "$D/$name.adaptive" swift --against "$D/$name.pooled" "$@"
done
```

Use the identical ordered sample for both paired runs. The tool checks row
counts and tap totals, which cannot detect all permutations. To compare the
fixed profiles, replace `--adaptive` and its path with the corresponding
`--model` and `--evidence` pair.

The MIT package contains original code and synthetic tests. The local archive
contains data derived from [TUD](https://github.com/UniversalDependencies/UD_Thai-TUD)
(CC BY-SA 4.0), [VISTEC](https://github.com/mrpeerat/OSKut/tree/be9e16ac2dc94e2a4bdae562347cc8ecb38ae125/VISTEC-TP-TH-2021)
(CC BY-SA 3.0) and dictionary keys. Review attribution, ShareAlike and dictionary
terms separately before redistribution. We used the following sources only
for local noncommercial evaluation. They include NECTEC [BEST](https://huggingface.co/datasets/nectec/best2009) and
[ORCHID](https://github.com/wannaphong/corpus_mirror/releases/tag/orchid-v1.0)
(CC BY-NC-SA 3.0) and Typhoon's [khammoon Wangchan test](https://huggingface.co/datasets/typhoon-ai/khammoon-data)
(CC BY-NC 4.0). See the [source credits](https://huggingface.co/datasets/iapp/OpenThai2.0-WordSeg-Benchmark/blob/08fb0d91d870da6ed3acb7bf2a5f676e88697ea0/NOTICE).
No dictionary, profiles, source text or predictions are included.
