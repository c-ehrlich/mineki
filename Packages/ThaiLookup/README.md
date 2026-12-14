# ThaiLookup

Offline Swift 6 library for finding Thai dictionary entries at a tap or selection.
Build one immutable index for the enabled dictionary spellings and reuse the analysis
for every tap on a sentence. The package is independent of the Mineki app targets.

```swift
import ThaiLookup

let index = ThaiLookup([
  ThaiTerm("โรงเรียน"), ThaiTerm("เรียน"), ThaiTerm("โรง"), ThaiTerm("ไป")
])
let text = "📚ไปโรงเรียนกันไหม"
let analysis = index.analyze(text, hints: ThaiLookup.appleHints(in: text))
let choices = analysis.matches(.tap(9))          // vowel mark inside โรงเรียน
let selected = analysis.matches(.selection(7..<12)) // เรียน first
let supported = analysis.supportedMatch(.tap(9))  // may abstain
```

The Apple helper uses [NLTokenizer](https://developer.apple.com/documentation/naturallanguage/nltokenizer)
where NaturalLanguage is available. Omit the hints for portable results.
All ranges are half-open UTF-16 offsets in the **original** string. Keep the same
text snapshot while displaying matches. A tap is a code unit inside a character.
An empty selection, end offset or invalid range returns no matches.

Keep dictionary IDs, user ordering, senses and HTML in the host application.
Pass one tag per definition (for example `n`, `v`, `name`, or `unknown`), an empty
array for reference-only keys, and only confirmed spelling variants or abbreviations.
Resolve each returned headword against the enabled dictionaries. The library
preserves the surface key even if it only redirects. Follow linked alternatives
in the returned order. Traversal stops at cycles, missing keys or 16 visited keys.
A classifier or a related abstract noun is a different relationship.

## Ranking

The trie enumerates overlapping words from every original grapheme boundary.
Thai leading vowels can occupy separate graphemes. Tone marks stay with the base.
The comparison stream skips zero-width spaces, allows spaces before ๆ, and folds
two common encodings of SARA AM while carrying original start and end indices.
Swift string equality already handles canonical equivalence. No generic tone stripping
or whitespace deletion is used.

Each dictionary span becomes an edge. The best prefix and suffix scores through an
edge rank that match in its surroundings. Unknown graphemes keep the graph connected.
The score uses common grammatical words, lexicalized compounds, the number of
dictionary entries and how many longer keys can split into the term plus another
word. Optional OS boundaries add a small bonus. See [Ranking.swift](Sources/ThaiLookup/Ranking.swift)
for the heuristic weights. A full selection takes priority over context.

For example, a tap on ไ in รถไฟฟ้า can retrieve รถไฟฟ้า, รถไฟ, ไฟฟ้า and ไฟ.
In เขานั่งตากลมอยู่ and เธอมีตากลมโต the same ก can belong to ตาก or กลม.
Both survive. This model can still choose the wrong interpretation.
For เด็ก ๆ the repetition fallback highlights the full expression and returns เด็ก.

Use `matches` for suggestions. Use `supportedMatch` when preferring an explicit
no-decision result to a weak guess. A tap requires path and Apple agreement on
a direct entry longer than one UTF-16 unit. A multi-unit exact component
or a plausible crossing match blocks confidence. A Thai fragment without
lexical neighbors also blocks it. A full explicit selection can qualify without
OS hints. Always let the learner keep the original text and change the selection.

## Optional corpus evidence

The default index needs only imported dictionary keys. With consistently segmented
examples, supply an additional spelling-to-evidence mapping when constructing the index.

```swift
import Foundation
import ThaiLookup

let evidence = try JSONDecoder().decode([String: ThaiEvidence].self, from: data)
let index = ThaiLookup(terms, evidence: evidence)
```

[Tools/evidence.py](Tools/evidence.py) counts how often each key is a whole token,
several adjacent tokens or an embedded fragment. It also estimates the effect
of the preceding and following Unicode scalars when enough examples exist.
[CorpusPrior.swift](Sources/ThaiLookup/CorpusPrior.swift) converts these counts
into bounded ranking adjustments. The original spellings and every matching
span remain available. Explicit full matches retain priority. For tap results,
an entry with its own definition shows other spans before its variant links.
A redirect-only key still shows its targets immediately.

Choose a corpus with the word boundaries you want to teach. For instance,
one corpus might prefer a compound while another splits it. The same evidence
can hurt on a different genre. No corpus, trained scores or dictionaries ship
with the library. Generate the JSON outside the checkout and respect the data
license if distributing it. See [corpus comparisons](CorpusBenchmark.md).

For additional context, load the binary trained on those same sentences.
This step is optional. A model trained on another annotation convention can
change the preferred boundaries.

```swift
let model = try ThaiBoundaryModel(data: modelData)
let contextual = ThaiLookup(terms, evidence: evidence, model: model)
```

[ThaiBoundaryModel.swift](Sources/ThaiLookup/ThaiBoundaryModel.swift) scores
possible word boundaries from nearby Unicode scalars once per sentence.
It adjusts the order of spans already enumerated by the dictionary.
A tap on ก in ตากลม can thus favor ตาก in เขานั่งตากลมอยู่ and กลม in
เธอมีตากลมโต, while preserving both choices. Explicit selections still win.
Training runs in the command-line target. Inference uses Swift and Foundation
offline. Both the JSON and binary are derived from the supplied data.

## Optional automatic profile selection

For mixed sources, load one archive created by `thai-benchmark --train-adaptive`.
The first corpus is the default. The second should have a distinctive style,
such as informal social posts. Pass one sentence or post at a time.

```swift
let adaptive = try ThaiLookup(terms, adaptiveModel: archiveData)
let choices = adaptive.analyze(text).matches(.tap(offset))
```

The archive contains both sets of counts and boundary weights. A small classifier
selects a profile for each input using the original text. When the choice is
uncertain, the alternate profile also contributes to the primary ranking.
Both rankings share one dictionary index. The caller still supplies all
spellings, senses and variants.
A malformed archive throws during initialization. Keep the plain initializer
available if loading fails. No archive ships in this package.

Existing adaptive archives work without retraining. See the
[latest transfer results](TransferBenchmark.md) and
[archive training instructions](AdaptiveBenchmark.md). Short excerpts can lack
enough evidence to trigger a switch. The existing initializers never switch automatically.

## Tests and benchmark

Run from this directory. The default tests use original examples and synthetic
dictionaries. They check every offset of 42 targets in context, 12 standalone
compounds, a brute-force overlap oracle on 254 strings, variant graphs,
Unicode boundaries, unknown words and conflicting hints. The Python suite builds
the Swift benchmark for a synthetic training, reload and lookup round trip.

```sh
swift test --enable-code-coverage
swift test -c release
python3 -B -m unittest discover -s Tools
```

The [fiction error audit](FictionAudit.md) examines which overlaps account for the
gap to SEFR CUT and tests a second profile on new novel lines.

[Baseline methodology](Benchmark.md), [profile results](CorpusBenchmark.md)
and the [fiction transfer check](FictionBenchmark.md) include comparisons,
limitations and input licenses. The benchmark reads local files only. To reproduce it,
place the following pinned files in a temporary directory outside the checkout.
Use the filenames shown here.

- [wty.zip](https://huggingface.co/datasets/daxida/wty-release/resolve/5b99342dc0c3e05f1efb7ea1d6c78004a600096d/latest/dict/th/en/wty-th-en.zip)
- [th.conllu](https://raw.githubusercontent.com/UniversalDependencies/UD_Thai-PUD/6943238e719d66f1d2b369cfb3730080dfd86abd/th_pud-ud-test.conllu)
- [wise.label](https://raw.githubusercontent.com/PyThaiNLP/wisesight-sentiment/c1d063649abc3a6870b5fd1aae26cd1c64bdde7b/word-tokenization/wisesight-1000-samples-tokenised.label)

```sh
D=/path/to/temporary/directory
python3 -B Tools/check_dev.py "$D/wty.zip" "$D/th.conllu"

# Optional external comparison engines, installed only in a temporary environment.
python3 -m venv "$D/env"
"$D/env/bin/python" -m pip install pythainlp==5.4.0
for split in dev test social; do
  corpus="$D/th.conllu"
  if [ "$split" = social ]; then corpus="$D/wise.label"; fi
  "$D/env/bin/python" Tools/prepare.py "$D/wty.zip" "$corpus" "$split" "$D/input" --compare
  swift run -c release thai-benchmark "$D/input/terms.json" "$D/input/$split.jsonl"
  swift run -c release thai-benchmark "$D/input/terms.json" "$D/input/$split.jsonl" --all
done
```

Remove `--compare` and use system Python 3.9+ to skip PyThaiNLP.
`--json` emits raw counts and `--errors` prints development misses.
The preparation tool extracts only evaluation fields from a trusted Thai Yomitan v3
archive. It does not implement a general dictionary importer.

To iterate, use the dev split and run `check_dev.py`. It checks hashes, portable
top-1/3/5 counts and the number of missing words that produce suggestions. Preserve
the annotated examples as well. An annotation that splits โรงเรียน into
โรง and เรียน may disagree with a learner who wants “school”.

The [MIT license](LICENSE) covers this package's original code and fixtures only.
External dictionaries, corpora and comparison tools retain their own terms.
