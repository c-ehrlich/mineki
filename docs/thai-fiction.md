# ThaiReader and compound ranking

The biggest gain came from dictionary coverage. ThaiReader adds 798 spellings
to LEXiTRON's 32,365, including ฉัน (“I”). The entire list of 5,166 headwords
and 7,721 senses is independently switchable. Definitions are AI-assisted.

**General** stays on by default. Try **Fiction** under Dictionaries → Thai →
Word ranking. In เขามีท่าทางแปลกไป (“He seems to be acting strangely”),
tapping ทาง brings up ท่าทาง first in Fiction and ทาง first in General.
Both offer the other interpretation. An explicit selection takes precedence.

## New fiction lines

We reserved [BEST novel bucket 3](../Packages/ThaiLookup/Tools/novels.py)
after exploring bucket 2. The 4,899 lines come from 107 familiar files.
The split holds out lines, so nearby passages and repeated phrases may occur.
A hit requires the first result to match the original UTF-16 span and literal
headword. We tested one midpoint per eligible token, then every UTF-16 offset
in those tokens. Missing words count as misses.

| Dictionary and ranker | Midpoint (138,980) | Every offset (517,685) |
| --- | ---: | ---: |
| LEXiTRON, previous model | 110,128 (79.24%) | 384,447 (74.26%) |
| Both, previous model | 123,020 (88.52%) | 428,844 (82.84%) |
| Both, General | 124,891 (89.86%) | 436,254 (84.27%) |
| Both, Fiction | 130,180 (93.67%) | 464,687 (89.76%) |

Coverage rose from 119,682 to 133,362 midpoint targets. General and Fiction
returned the right answer in the first three choices 133,345 and 133,358
times respectively. Both suggested a competing word on 3,898 of the 5,618
missing targets. These are Swift tap results without OS hints. They measure
agreement with corpus boundaries, before the [picker's overlap policy](thai-ranking.md)
or a reader's choice of sense.

With both dictionaries and the [same fallback](../Packages/ThaiLookup/CorpusBenchmark.md),
the best of three LATTE settings reached 124,213 midpoints (minimal) and
436,158 offsets (short). Fiction beat minimal in 105 of 107 files, by 4.29
percentage points overall (approximate file-clustered 95% interval +4.04 to
+4.55). General gained 1.35 points over just adding ThaiReader (+1.25 to +1.44).

We lacked SEFR CUT and DeepCut predictions on those new lines. On the
[original fiction sample](../Packages/ThaiLookup/FictionBenchmark.md), with
both dictionaries and the same fallback, **SEFR CUT BEST and DeepCut still
lead** with 132,569 of 140,034 midpoints each against Fiction's 131,027.
SEFR CUT got 477,007 of 524,015 offsets against Fiction's 470,133.
Training exposure to BEST may differ across systems.

## Why Fiction is optional

All three columns use both dictionaries and count correct first choices at the midpoint.

| Sample | Targets | Previous | General | Fiction |
| --- | ---: | ---: | ---: | ---: |
| TUD | 7,445 | 6,590 | 6,570 | 6,273 |
| VISTEC social | 627,254 | 540,414 | 540,371 | 524,582 |
| ORCHID | 20,147 | 15,900 | 15,929 | 16,269 |
| Wangchan morphemes | 385,078 | 313,577 | 315,628 | 301,243 |
| BEST other genres | 315,640 | 269,685 | 276,895 | 294,245 |
| ThaiReader example targets | 3,080 | 2,156 | 2,166 | 2,264 |

These samples informed development. The last row uses unique ThaiReader
example sentences containing their target exactly once. We sampled about
20% of headwords by hash and excluded training matches. These AI-assisted
examples are a proxy. To measure reader intent, the next test should ask
readers to choose between whole compounds and components at randomized taps,
without showing the model's preferred order.

## What ships

- **Fiction** uses spoken [ThaiTrees](https://huggingface.co/datasets/nlp-chula/ThaiTrees)
  transcripts. Every tenth document starting at zero gave 251 documents.
  After deduplication and excluding 36 evaluation overlaps ignoring whitespace,
  278,122 lines remained (2,790,591 tokens). The supplied AttaCut segmentation
  is automatic and may indirectly reflect BEST. We trained a quantized logistic
  boundary classifier and counted whole words, splits, fragments and neighbors.
  No BEST, ORCHID or Wangchan examples or predictions were used as training rows.
- **General** retains the [previous selector and classifiers](thai-ranking.md).
  We adjusted 2,962 primary spellings with at least eight complete observations
  in ThaiTrees, at least 90% agreement there and a split seen in at least one
  source. We skipped agreeing primary majorities with five or more observations
  and added at most 32 votes per spelling. The alternate profile is unchanged.
- The new resources add about 5.36 MiB before app compression. One M4 release
  run took 112/400 µs median/p95 for General and 104/374 µs for Fiction to
  analyze a sentence with precomputed hints. This excludes OS tokenization,
  index setup, tap sorting and UI time. iPhone latency remains unmeasured.
- The [dictionary](../Apps/Mineki/Mineki/ThaiReader-Credits.txt) and
  [ranking data](../Apps/Mineki/Mineki/ThaiAdaptive-Credits.txt) have separate
  CC BY-SA 4.0 notices. The MIT package contains neither. The existing
  [LEXiTRON distribution caveat](../README.md#dictionaries) still applies.

## Rebuild locally

Use Python 3.9+ with PyArrow. From the repository root, set `D` to a scratch
directory containing [senses.tsv](https://thaireader.app/learner/v52/senses.tsv)
and [spoken.parquet](https://huggingface.co/datasets/nlp-chula/ThaiTrees/blob/60f7e90cfb3254678f6967163f727770224a632d/raw/spoken.parquet).
The tools check input revisions and the final training rows.

```sh
swift build -c release --package-path Packages/ThaiLookup
git show 6679100:Apps/Mineki/Mineki/ThaiAdaptive.thaimodel > "$D/base.plist"
python3 -B Tools/thaireader.py "$D/senses.tsv"
python3 -B Tools/thai_ranking.py "$D/base.plist" "$D/spoken.parquet" "$D/out"
for name in ThaiAdaptive ThaiFiction; do
  cmp "$D/out/$name.thaimodel" "Apps/Mineki/Mineki/$name.thaimodel"
done
```

To verify exclusions and repeat the evaluation, also prepare the
[earlier samples](../Packages/ThaiLookup/AdaptiveBenchmark.md#reproduce-locally),
[example targets](https://thaireader.app/learner/v52/examples.tsv) and
[novel samples](../Packages/ThaiLookup/FictionAudit.md#reproduce-locally)
using buckets 2 and 3 with LATTE. Keep evaluation data local. Run the following from the repository root.

```sh
python3 -B Tools/thai_ranking.py "$D/base.plist" "$D/spoken.parquet" "$D/out" \
  --audit "$D/examples.tsv" "$D/tud.rows" "$D/vistec.rows" \
  "$F/fiction.jsonl" "$F/other.jsonl" "$D/input/khm.jsonl" "$D/input/orchidndd.jsonl" \
  "$D/input/tud.jsonl" "$D/input/vistec.jsonl" "$F/novels2.jsonl" "$F/novels3.jsonl"
bench=Packages/ThaiLookup/.build/release/thai-benchmark
set -- "$D/out/terms.json" "$F/novels3.jsonl"
"$bench" "$@" --adaptive "$D/base.plist"
"$bench" "$@" --adaptive "$D/out/ThaiAdaptive.thaimodel"
"$bench" "$@" --model "$D/out/speech.bin" --evidence "$D/out/speech.json"
```

Use the [LEXiTRON inventory](thai-ranking.md#reproducing-the-comparison)
for the first row. Add `--all` for every offset or use `--by-row` and
[paired.py](../Packages/ThaiLookup/Tools/paired.py) with `--books` for intervals.
