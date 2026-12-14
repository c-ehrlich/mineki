# Thai lookup with optional corpus evidence

On two public Thai test sets, the best first-choice results came from supplying
the Swift index with examples segmented according to the same conventions as
the evaluation data. Plain dictionary lookup still works without those files.

## Results

A correct result must have both the annotated UTF-16 span and its literal dictionary
key. Each token containing a Thai consonant contributes one midpoint tap. Missing
keys count as misses. Every method uses the same 22,919-key wty-th-en index.
The benchmark measures lookup. It does not assess senses or learner intent.

| Correct first choices | Thai TUD / 7,445 | VISTEC / 627,254 |
|---|---:|---:|
| Indexed targets | 7,106 | 554,473 |
| Merged Swift baseline | 5,798 | 524,892 |
| Current Swift, dictionary only | 5,773 | 524,244 |
| Current Swift with Apple hints | 5,812 | 528,490 |
| Best external prediction with fallback | 6,574 (88.30%) | 543,310 (86.617%) |
| Swift with corpus evidence | **6,656 (89.40%)** | **543,341 (86.622%)** |
| Swift with corpus evidence and Apple hints | 6,645 (89.25%) | 543,310 (86.617%) |

The VISTEC difference is 31 taps, about 0.005 percentage points. Treat it as a
practical tie. The strongest external first-choice configurations were
LATTE-WordSeg-Lite short for TUD and OSKut SCADS for VISTEC. A configuration
can win at one depth and lose at another.

| Retrieval depth | TUD top 3 | TUD top 5 | VISTEC top 3 | VISTEC top 5 |
|---|---:|---:|---:|---:|
| Best external at each depth | 7,093 | 7,106 | 554,405 | 554,471 |
| Swift with corpus evidence | 7,105 | 7,106 | 554,445 | 554,470 |
| Add Apple hints | 7,106 | 7,106 | 554,447 | 554,470 |

Without evidence or hints, top-1 decreased slightly from the initial merge.
With Apple and no evidence, top-1 rose from 5,803 and 528,304 respectively.
Evaluate a representative sample before selecting a ranking configuration.

## Comparison design

We used the prepared TUD and VISTEC test text and all 18 published word-offset
configurations for each set from the [OpenThai2.0 benchmark](https://huggingface.co/datasets/iapp/OpenThai2.0-WordSeg-Benchmark/tree/08fb0d91d870da6ed3acb7bf2a5f676e88697ea0).
See [Chay-intr et al., LATTE-WordSeg-Lite](https://arxiv.org/abs/2611.21300)
and the [dataset credits](https://huggingface.co/datasets/iapp/OpenThai2.0-WordSeg-Benchmark/blob/08fb0d91d870da6ed3acb7bf2a5f676e88697ea0/NOTICE).
There were 362 TUD sentences and 9,931 VISTEC posts with eligible tokens.

We replayed each system's published boundaries. If a predicted span matches an
indexed spelling covering the tap, rank it first. Fill remaining positions using
the same longest-first exact dictionary fallback as the [baseline](Benchmark.md).
The comparison uses our tap metric and this fallback. The paper reports word
segmentation F1, which is a different task. We did not run those neural models
or match their training sets, compute budgets or runtime environments.

Training and evaluation text stayed separate. We used the TUD training split
and VISTEC's training rows after the first 800. We found no exact sentence
duplicates between the corresponding training and test inputs after trimming
outer whitespace. We tuned heuristic weights on PUD development and TUD
development, then calibrated evidence on TUD development and the reserved 800
VISTEC training rows. We saw aggregate test scores during iteration, including
before adding neighboring scalars. That makes this an exploratory
comparison. No test sentences or labels enter evidence generation.

Frequency alone over-rewarded splitting a phrase into common components.
The final model compares whole, split and embedded counts with smoothing.
Each neighboring scalar can adjust the score when it appeared at least three
times and the term had at least eight observations. We use four observations
at the term's overall rate for smoothing. Contributions are capped. The two
local JSON profiles were about 0.54 MB and 2.37 MB. They contain corpus-derived
data and are excluded from Git.

## Earlier evaluation sets

With Apple hints and no corpus evidence, this is the change from the initial
merge. The all-offset run weights longer words more heavily.

| Queries | First before → after | Top 3 before → after |
|---|---:|---:|
| PUD midpoint, 4,379 | 3,634 → 3,634 | 4,032 → 4,032 |
| Wisesight midpoint, 16,198 | 13,419 → 13,458 | 14,476 → 14,483 |
| PUD all offsets, 19,073 | 14,675 → 14,669 | 16,506 → 16,506 |
| Wisesight all offsets, 61,971 | 47,313 → 47,456 | 51,625 → 51,656 |

Wisesight top three now exceeds NewMM with fallback by eight offsets.
For midpoint taps on missing targets, conservative matches dropped from
60 to 20 on PUD and 289 to 174 on Wisesight. Supported precision reached
1,346/1,367 (98.46%) and 5,682/5,857 (97.01%). The stricter rule also
withheld some correct suggestions on Wisesight, down from 5,986 correct
supported matches. Full suggestions remain available.

## Reproduce

Run the [README preparation steps](README.md) to create `$D/input/terms.json`.
Use these local files outside the repository.

- Download the pinned OpenThai2.0 snapshot's `data/{tud,vistec}.jsonl` and
  `predictions/*/{tud,vistec}.words.jsonl.gz` into `$D/open`, preserving paths.
- Save the [Thai TUD training split](https://raw.githubusercontent.com/UniversalDependencies/UD_Thai-TUD/d4cb5fd3ee7331c9dad1b205ebdf3c59a21ce90f/th_tud-ud-train.conllu) as `$D/tud-train`.
  Sriwirote et al., [Thai Universal Dependency Treebank](https://github.com/UniversalDependencies/UD_Thai-TUD), CC BY-SA 4.0.
- Save [VISTEC training text](https://raw.githubusercontent.com/mrpeerat/OSKut/be9e16ac2dc94e2a4bdae562347cc8ecb38ae125/VISTEC-TP-TH-2021/train/VISTEC-TP-TH-2021_train_proprocessed.txt) as `$D/vis-train`.
  Limkonchotiwat et al., [VISTEC-TP-TH-2021](https://github.com/mrpeerat/OSKut/tree/be9e16ac2dc94e2a4bdae562347cc8ecb38ae125/VISTEC-TP-TH-2021), CC BY-SA 3.0.

```sh
python3 Tools/evidence.py "$D/input/terms.json" conllu "$D/tud-train" "$D/tud.json"
python3 Tools/evidence.py "$D/input/terms.json" vistec "$D/vis-train" "$D/vistec.json" --skip 800
for dataset in tud vistec; do
  python3 Tools/openthai.py "$D/open" "$dataset" "$D/input/$dataset.jsonl"
  swift run -c release thai-benchmark "$D/input/terms.json" "$D/input/$dataset.jsonl"
  swift run -c release thai-benchmark "$D/input/terms.json" "$D/input/$dataset.jsonl" --evidence "$D/$dataset.json"
done
```

The converter reports the number of prediction files loaded. Expect 18 per
dataset for this comparison. The Swift-only runs also work without those
files. Apple hints depend on the OS. Measurements used Swift 6.2.4 and
macOS 15.8.2 on an M4. The package also type-checked against arm64 iOS 17.
