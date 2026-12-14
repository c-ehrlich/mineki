# Thai tap lookup benchmark at the initial merge

These results describe the initial package at `7278a72`. See the
[updated benchmark](CorpusBenchmark.md) for current ranking and confidence results.

The primary metric is the fraction of queries where both the original UTF-16
span and dictionary spelling match the annotated token. Missing dictionary
keys count as misses. Dictionary keys include reference-only rows. This measures
retrieval, without assessing the definition, sense or translation a learner wants.

## Development

The initial research measured aggregate scores on all of Thai PUD. For this
implementation we grouped IDs by removing the last two digits and reserved groups
where the SHA-256 integer modulo 5 was zero. Tuning used the remaining 791 sentences
(17,131 midpoint taps). The reserved PUD sample therefore checks tuning, with some
prior exposure to aggregate results. The independent social set was kept out of
the ranking experiments. The ranker was frozen before scoring both sets.

| Development strategy | Joint top 1 |
|---|---:|
| Longest dictionary span | 73.71% |
| Apple match then longest | 75.58% |
| First Swift lattice with grammatical words | 80.46% |
| Add dictionary productivity and lexical classes | 82.03% |
| Refine directionals and lexical compounds | 82.98% |
| Add weak Apple hints to the final weights | 83.06% |

An exploratory coordinate search varied feature weights on development examples.
The shipped integer weights are hand-adjusted. Some lexical choices were informed
by recurring development errors. Overweighting directionals split เข้าใจ into
เข้า and ใจ. Standalone compound tests now guard that behavior. No trained model,
dictionary dump or corpus-derived frequency table ships in the package.

## Reserved evaluation

Each query targets one annotated token containing a Thai consonant in ก–ฮ.
The midpoint test uses the integer midpoint of the UTF-16 span. The all-offset
test visits every code unit in that span, weighting long words more heavily.
PUD contributes 209 sentences. The social sample contributes 987 rows containing
eligible tokens, including repeated posts. No samples failed baseline alignment.

The fallback is identical across tokenizers. Prefer a dictionary span matching the
tokenizer at the tap and then order the other exact spans by decreasing length,
breaking ties leftmost first. The standalone dictionary baseline uses only that
length ordering. All methods use the same dictionary and exact-match enumeration.
NewMM and Longest are PyThaiNLP 5.4.0 with default lexicons, except the NewMM
variant supplied with all imported dictionary keys. The Swift ranker may also
return normalized, repetition and variant matches. These consume ranking slots.

| Exact first result | PUD midpoint | Social midpoint | PUD all offsets | Social all offsets |
|---|---:|---:|---:|---:|
| Queries | 4,379 | 16,198 | 19,073 | 61,971 |
| Indexed targets | 4,034 | 14,491 | 16,513 | 51,700 |
| Longest dictionary span | 73.99% | 75.81% | 71.42% | 71.49% |
| Apple + fallback | 75.86% | 78.37% | 72.03% | 73.68% |
| Longest + fallback | 76.25% | 79.17% | 71.86% | 73.97% |
| NewMM + fallback | 75.98% | 79.02% | 71.53% | 74.27% |
| NewMM with imported keys + fallback | 74.72% | 76.61% | 71.86% | 72.33% |
| Swift | 82.80% | 82.50% | 76.50% | 75.88% |
| **Swift with Apple hints** | **82.99%** | **82.84%** | **76.94%** | **76.35%** |

| Swift with Apple hints | PUD midpoint | Social midpoint | PUD all offsets | Social all offsets |
|---|---:|---:|---:|---:|
| Correct first | 3,634 | 13,419 | 14,675 | 47,313 |
| Span alone at 1 | 82.99% | 82.85% | 76.94% | 76.35% |
| Headword alone at 1 | 82.96% | 82.84% | 76.92% | 76.35% |
| Headword alone at 3 | 92.08% | 89.37% | 86.54% | 83.31% |
| Joint top 3 | 4,032 | 14,476 | 16,506 | 51,625 |
| Best comparator joint top 3 | 4,028 | 14,475 | 16,491 | 51,648 |
| Joint top 5 | 4,034 | 14,491 | 16,513 | 51,700 |

Top-1 gains held in all four comparisons. At three suggestions NewMM with fallback
beat Swift by 23 social offsets, or 0.037 percentage points. At five suggestions
both recovered every indexed target on these inputs. Neither result establishes
general coverage. PUD headword-only scores use the supplied automatic lemma.
Social annotations supply word boundaries, so the surface key is the target.

## Missing words and confidence

A substring can be real but irrelevant. Count any suggestion on an unindexed
target as a potential false positive, even when the learner might want a component.

| Midpoint queries | PUD | Social |
|---|---:|---:|
| Missing targets | 345 | 1,707 |
| Missing targets with a suggestion | 290 | 1,304 |
| Missing targets with a supported match | 60 | 289 |
| Correct supported matches / returned | 1,339 / 1,399 | 5,986 / 6,275 |
| Supported precision | 95.71% | 95.39% |

The conservative option abstains often. It returned a result on 32% of PUD
and 39% of social midpoint queries. Even agreement between the OS and the
dictionary can produce an incorrect fragment of an unfamiliar name.

## Runtime and scope

Apple M4, macOS 15.8.2, Swift 6.2.4, release build. The index took about
160 ms to build from decoded terms. PUD sentence analysis took 62 µs median
and 112 µs p95. Apple hints added 398 µs median and 1,523 µs p95. Social analysis
took 28 µs median and 178 µs p95, with another 129 µs median and 1,016 µs p95
for Apple. These are single-run timings, excluding JSON decoding, per-tap
sorting, definition reads and UI. The library type-checked against the iOS 17
target. Device latency, peak memory and the size of an installed dictionary
remain unmeasured.

The baselines cover several practical offline approaches. Neural segmenters
were outside this comparison. Future iterations should measure learner-selected
expressions independently of grammatical tokenization, especially colloquial
variants and names. Reserve fresh data before making more claims about generalization.

## Evaluation inputs and licenses

- [wty-th-en 2026.12.13](https://huggingface.co/datasets/daxida/wty-release/tree/5b99342dc0c3e05f1efb7ea1d6c78004a600096d), wty contributors using Wiktionary via Kaikki, CC BY-SA 4.0. 29,989 rows, 22,919 search keys, 16,902 with definition rows.
- [UD Thai PUD](https://github.com/UniversalDependencies/UD_Thai-PUD/tree/6943238e719d66f1d2b369cfb3730080dfd86abd), UD Thai PUD contributors, CC BY-SA 3.0. Translated news and Wikipedia.
- [Wisesight-1000 tokenization labels](https://github.com/PyThaiNLP/wisesight-sentiment/tree/c1d063649abc3a6870b5fd1aae26cd1c64bdde7b/word-tokenization), Wisesight and the listed human annotators, CC0-1.0. SHA-256 of the label file is `0d3f8f9958bbee6f9fcc9637fc41ca509ff0d42f1f204e7baaf633c1d2390f90`.
- [PyThaiNLP](https://github.com/PyThaiNLP/pythainlp) runs separately for comparison. See its code and data licenses.
