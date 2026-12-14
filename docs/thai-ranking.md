# Offline Thai word suggestions

For current results with both Thai dictionaries and the Fiction option,
see [ThaiReader and compound ranking](thai-fiction.md). This page records
the earlier LEXiTRON-only baseline at `6679100`.

Mineki introduced the [adaptive ThaiLookup ranker](../Packages/ThaiLookup/TransferBenchmark.md)
in the sentence picker. Typed and transcribed sentences follow the same path.
Direct word lookup still searches the enabled dictionaries. The model cannot
supply a missing entry or choose a definition.

1. Build one index from enabled Thai expressions on first use. Edits share
   the pending build. Changing the dictionaries invalidates the index.
2. Rank matches over the full sentence. In rank order, keep a match in the
   first section if its original UTF-16 range is still free. Keep overlapping
   matches in **Other Matches**. This greedy choice can miss a better split.
3. Offer Apple tokens too, including words missing from the dictionary.
   Use Apple's boundary bonus only when the model is unavailable.
4. Sort each section in reading order and show each resolved headword once.
   [Choosing a word](screenshots/thai-ranking/selected.png) keeps the sentence
   and opens the full dictionary results.

## Replay with LEXiTRON

We used the 32,365 distinct nonempty expressions in the bundled LEXiTRON ZIP
and the [six earlier samples](../Packages/ThaiLookup/TransferBenchmark.md#earlier-samples)
on macOS 15.8.2. These samples informed development. They have different
annotation conventions, and the totals weight frequent tokens more heavily.
For each gold token we required both the original span and literal headword.
The dictionary covered 1,262,133 of the 1,495,598 tokens (84.39%).

| Ranking configuration | First result at midpoint | Preferred dictionary matches in picker replay |
| --- | ---: | ---: |
| Dictionary with Apple hints | 1,038,473 (69.44%) | 1,036,697 (69.32%) |
| Adaptive with Apple hints | 1,140,691 (76.27%) | 1,144,862 (76.55%) |
| Adaptive alone | 1,145,497 (76.59%) | 1,149,192 (76.84%) |

The midpoint column uses the package tap API. Top three rose from 1,259,422
to 1,260,900. Both configurations still suggested something on 129,457 of
233,465 taps missing the gold key. The picker column uses whole sentences
and counts exact matches after step 2, before token fallbacks, lookup and
deduplication. All three rows use the same overlap policy. The previous UI
listed overlaps together, so these numbers isolate ranking, without measuring
user selections or iPhone performance.

Dropping the Apple bonus with the model helped on five of six picker samples
(+4,330 correct overall). ORCHID declined from 14,986 to 14,881 out of
20,147. On BEST fiction the three picker counts were 102,429, 111,252 and
111,379 out of 140,034. The separate package comparisons use wty-th-en,
so their percentages are not directly comparable to these results.

## Reproducing the comparison

Follow the [adaptive benchmark preparation](../Packages/ThaiLookup/AdaptiveBenchmark.md#reproduce-locally)
from `Packages/ThaiLookup`. Use the same gold rows. Replace the term file
with the app's spelling-only inventory.

```sh
app=../../Apps/Mineki/Mineki
git show 6679100:Apps/Mineki/Mineki/ThaiAdaptive.thaimodel > "$D/base.plist"
python3 -B - "$app/BundledDictionaries/lexitron-th-en.zip" > "$D/lex.json" <<'PY'
import json, sys
from Tools.prepare import lexicon
json.dump([dict(spelling=s, tags=["unknown"], variants=[]) for s in sorted(lexicon(sys.argv[1]))], sys.stdout)
PY
bench=.build/release/thai-benchmark
"$bench" "$D/lex.json" "$sample" --json
"$bench" "$D/lex.json" "$sample" --json --adaptive "$D/base.plist"
```

Sum `first` from `swift + apple` in both runs and `swift` in the adaptive run
over the six samples. For the picker replay, tokenize each original row
with `NLTokenizer.tokens(for:)` in Thai, as in
[SentenceWords.swift](../Apps/Mineki/Mineki/SentenceWords.swift). For each
configuration, iterate `analysis.matches(.selection(0..<text.utf16.count))`.
Skip ranges intersecting an earlier accepted range. Mark the remaining
ranges occupied and count exact gold (start, end, headword) triples.

## Model data

The original release bundled the archive trained for the adaptive benchmark, including
both profiles and the selector. See the [training instructions](../Packages/ThaiLookup/AdaptiveBenchmark.md#reproduce-locally)
and [data credits](../Apps/Mineki/Mineki/ThaiAdaptive-Credits.txt).
The source archive SHA-256 is
`a33e04f555613b231d91293e2e06d9f9b4d5a40713d89c78f46b89a91c8702e6`.
Xcode can re-encode the binary property list. Compare decoded contents in
a built app. The CC BY-SA 4.0 archive lives outside the MIT Swift package.
