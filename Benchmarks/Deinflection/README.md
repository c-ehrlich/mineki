# Japanese dictionary recovery benchmark

Use the [window evaluation](Windows.md) for Japanese lookup with an
unknown word ending. For each ranking round, reserve additional texts
before tuning, freeze the implementation, and run the fresh-text check
alongside the earlier regression suites. An already evaluated manifest
can only reproduce a previous check.

See [the six-text transfer audit](Transfer.md) for independent measurements
on CC writing and [Japanese lookup precision](Precision.md) for earlier results and
disjoint vocabulary checks. See the [dictionary coverage audit](Coverage.md) for
lexicon options and disjoint example check. See the [prior refinements](Refinements.md) for the Wikipedia
evaluation, paired comparisons and cache timings. The [initial three-engine
comparison](Competition.md) defines the ranking and unchanged-word metrics.
The original coverage gates below still run independently.

The Swift package generated **every listed spelling** from the full span
on each suite, including the new blind Japanese PUD check. JMdict cannot
accept every target. The primary score still requires dictionary and POS
agreement and counts extra spellings on every row.

## Coverage baseline before the ranking round

The Swift grammar was frozen at `528d11f4c48600f3fb1e5764a64bfcbe6f338515`
before scoring PUD. The generation column counts whole inputs with all labels
present before dictionary lookup. The last four columns give **filtered hits /
extra spellings**. Swift passed both Jiten guards in every comparison.

| Suite | Rows | Swift generated all | Jiten whole | Swift whole | Jiten prefix | Swift prefix |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Targeted | 331 | 331 | 314 / 124 | 331 / 99 | 330 / 473 | 331 / 454 |
| Synthetic | 600 | 600 | 600 / 228 | 600 / 178 | 600 / 904 | 600 / 868 |
| GSD development | 595 | 595 | 520 / 325 | 582 / 313 | 567 / 1273 | 582 / 1212 |
| Ambiguous, all required | 6 | 6 | 6 / 0 | 6 / 0 | 6 / 10 | 6 / 10 |
| Uninflected controls | 30 | 30 | 30 / 1 | 30 / 0 | 30 / 53 | 30 / 51 |
| GSD former validation | 2121 | 2121 | 1878 / 907 | 2048 / 751 | 2007 / 4013 | 2049 / 3931 |
| PUD blind check | 76 | 76 | 71 / 30 | 74 / 24 | 73 / 182 | 74 / 179 |

**What the filter rejected.** JMdict lacks the expected spelling for 13 GSD
development rows, 69 former validation rows and two PUD rows. Four more GSD
rows have incompatible tags. Two adjective spellings are indexed only as
nouns, and two modern verb forms share a spelling indexed only under an
archaic conjugation class. A shorter prefix matches one of the noun spellings
as an identity. No dictionary or tag exceptions were added.

**What was unseen.** The second round used the original GSD validation
misses for development. Japanese PUD r2.17 provided a fresh check. We
extracted 733 grouped rows using the GSD procedure and excluded every row
whose surface or any label was a surface or label in any GSD split or local
fixture. This left 76 rows, a small test of new vocabulary. All published
splits are now regression data. Reserve another source for future blind claims.

## Decision rule, fixed before tuning

Compare on each of targeted, synthetic and corpus development separately. Do not pool
overlapping suites. Repeat on untouched validation after freezing the Swift source.
For **each suite and each scan mode** require both at least as many hits as Jiten
and at most as many extra spellings. No exchange rate between the two. Track
uninflected controls (identity and extras) and ambiguous prompts (all expected
spellings and extras) separately as regression guards.

- A hit means at least one expected spelling survives dictionary and POS lookup.
  Extras are distinct surviving spellings outside the expected set, summed over
  rows, including on misses. They measure review burden, not proven errors.
  Count every spelling once even if reached through multiple analyses.
- Both engines keep the input itself unconditionally as a possible dictionary
  lookup. Derived forms must have a specific matching JMdict tag (adj-i accepts
  adj-ix). Use every spelling and reading with its entry's union of sense tags,
  expanding vs nouns with する tagged vs-i. Keep out-of-dictionary targets in
  the denominator.
- Whole uses the full span only. Prefix unions results for every nonempty
  code-point prefix including the full span. Shorter matches can be unrelated.
  Neither measures ranking or contextual disambiguation.
- Development uses the previous 331 targeted forms, 600 generated forms and
  UD Japanese GSD r2.17 test split. The first round held out the same
  release's dev and train splits combined, excluding rows sharing a surface
  or any expected spelling with development, including controls and ambiguous
  prompts. The second round held out PUD under the same rule.

## Reproduce

From the repository root, with Swift 6, Python 3.9+, curl and the .NET 10 SDK
(`dotnet` on PATH). Tested on Apple Silicon with Swift 6.2.4, Python 3.9.6
and SDK 10.0.405.

```sh
swift test --package-path Packages/Deinflection
cd Benchmarks/Deinflection
python3 -m unittest
python3 benchmark.py --check --require-generated
python3 benchmark.py --validate --check --require-generated
python3 benchmark.py --pud --check --require-generated
```

The first run downloads pinned inputs, verifies SHA-256 hashes and runs the
external C# baseline. [prepare.py](prepare.py) pins the versions. The ignored
`.cache/` holds inputs, the dictionary index, the baseline build and baseline
predictions keyed by input, revision and adapter. Removing the cache forces a
fresh run. Subsequent runs reuse it and rebuild the Swift runner incrementally.
The default command never loads the validation splits. See [notices](NOTICES.md)
before distributing any data.

Use `python3 benchmark.py` for development. Read per-row hits and extra
spellings in `.cache/development.json` (suite → mode → engine → rows).
Change one family of linguistic rules, rerun and compare hits and extras.
Use `--check` to exit nonzero on any failed comparison against Jiten.
`--validate` replays the original GSD split into `.cache/validation.json`.
`--pud` writes `.cache/pud.json`.

The printed generation counts apply the usual row rule before filtering.
`--require-generated` additionally fails if **any** listed spelling is absent
from whole-input candidates, including accepted alternatives. The JSON lists
ungenerated labels in `missing`, generated labels without a dictionary entry
in `absent`, and generated spellings rejected by the tag check in `wrong_pos`.
The generation check is independent of `--check`.

- `--suite path.tsv` replaces the default suites with a UTF-8 file of group,
  surface and comma-separated accepted lemmas, tab-separated with no header.
  Each row requires any one accepted lemma. Results go to `.cache/custom.json`.
- `--runner /path/to/executable` replaces the Swift runner. Read one unique
  nonempty span per line from stdin and emit a JSON object mapping each span
  to an array of `[spelling, tag]` pairs. Include `[input, null]` for each
  span. Only the identity can bypass POS checking. The engine receives no
  labels, dictionary or reference predictions via this interface.

The reference is the deconjugator in Jiten
`4e375cb6765694888027deeb6b0facf73fb37581`, without app preprocessing,
ranking or word cache. The runner uses the last analysis tag. Both engines
receive identical strings. The benchmark reproduces the prior granular
dictionary and POS counts. Compounds tagged vs get a synthetic vs-i entry.
The spelling index ignores sense-specific reading restrictions.

For GSD, take a VERB or ADJ with a corresponding Japanese verb or adjective
morphological tag. Append contiguous AUX tokens and SCONJ て, で or ば.
Use the fourth field of UnidicInfo as the orthographic lemma. Skip unchanged
spans, then group by POS and surface, retaining all observed lemmas.
The labels are automatic and can reflect tokenization artifacts. Dev and
train together yielded 3,745 grouped rows. Removing every row whose surface
or any label occurs in the union of development surfaces and labels left
2,121. This tests new spellings within the same corpus and annotation scheme.
Prefixes and grammatical constructions can still overlap.

## First round, before using GSD validation for development

Each cell gives **hits / extra spellings**. The frozen Swift source is
`10c70256a349c7a2d126f97e10230b3889d13ac0`. Both guards passed in every row.

| Suite | Rows | Jiten whole | Swift whole | Jiten prefix | Swift prefix |
| --- | ---: | ---: | ---: | ---: | ---: |
| Targeted | 331 | 314 / 124 | 331 / 97 | 330 / 473 | 331 / 451 |
| Synthetic | 600 | 600 / 228 | 600 / 175 | 600 / 904 | 600 / 866 |
| GSD development | 595 | 520 / 325 | 580 / 306 | 567 / 1273 | 581 / 1192 |
| Ambiguous, all required | 6 | 6 / 0 | 6 / 0 | 6 / 10 | 6 / 10 |
| Uninflected controls | 30 | 30 / 1 | 30 / 0 | 30 / 53 | 30 / 47 |
| GSD validation | 2121 | 1878 / 907 | 2000 / 730 | 2007 / 4013 | 2040 / 3891 |

On validation, Swift alone recovered 128 whole inputs and Jiten alone
recovered six. Prefix scanning changed those counts to 35 and two. Of 121
whole-input Swift misses, 69 lacked any target spelling in the dictionary.
The other 52 include clipped stems, honorific requests, auxiliary spelling
variants and clause endings. Jiten's six unique hits comprise two bare kana
adjective stems, three kanji spellings of a benefactive auxiliary and one
partial negative. The two bare adjective stems still elude Swift with prefix
scanning. On development, 13 of 15 whole-input corpus misses were outside
the dictionary. The others involved a contracted adjective and a conditional
followed by an adjective. Those results describe the original frozen grammar.

## Development log

Same units, **hits / extras**. The first pass missed some ambiguous
analyses until auxiliary composition was added in the second pass.

| Commit and rule change | Target whole | Target prefix | Synthetic whole | Synthetic prefix | Corpus whole | Corpus prefix |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `60185bd` Direct paradigms | 224 / 77 | 275 / 413 | 315 / 81 | 492 / 773 | 363 / 200 | 416 / 1032 |
| `868eeed` Compose auxiliaries and contractions by class | 312 / 87 | 326 / 416 | 600 / 165 | 600 / 795 | 427 / 265 | 468 / 1044 |
| `e04c883` Continuative stems, additional verb classes and copulas | 322 / 94 | 328 / 469 | 600 / 173 | 600 / 899 | 533 / 290 | 577 / 1260 |
| `a46fa85` Clause endings, vowel fusion and kanji requirement for bare adjective stems | 331 / 93 | 331 / 446 | 600 / 172 | 600 / 859 | 576 / 293 | 580 / 1180 |
| `10c7025` More auxiliaries, honorifics and adjective forms, 128-result cap | 331 / 97 | 331 / 451 | 600 / 175 | 600 / 866 | 580 / 306 | 581 / 1192 |

The last expansion traded 13 additional whole-input corpus alternatives for
four additional hits while staying below Jiten's ambiguity count. The grammar
was frozen before scoring validation. A clean-cache rerun reproduced both
per-row reports byte for byte.


### Full coverage follow-up

Using the unchanged dictionary and score, first measure how many correct
spellings are missing before filtering. The original grammar generated an
accepted spelling on 592/595 GSD development rows and 2066/2121 GSD former
validation rows. The new check reports lookup failures separately.

| Commit | GSD development generated | Filtered hits / extras | Former validation generated | Filtered hits / extras |
| --- | ---: | ---: | ---: | ---: |
| `10c7025` Original | 592 | 580 / 306 | 2066 | 2000 / 730 |
| `0c1719d` Requests, conditional advice, literary forms, adjective sound changes | 595 | 582 / 310 | 2110 | 2040 / 745 |
| `528d11f` Clipped stems, nonstandard polite endings and katakana inflections | 595 | 582 / 313 | 2121 | 2048 / 751 |

Broader stem analysis increases ambiguity. An unrestricted question particle
also introduced two extra control spellings, so the grammar limits that
analysis to polite questions. The final grammar recovers every Jiten hit on
these suites in both modes. Extra spellings still include valid alternative
readings. Full generation on finite test sets does not imply complete coverage
of Japanese or first-result accuracy.
