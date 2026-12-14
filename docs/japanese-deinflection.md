# Japanese dictionary candidate benchmark

Mineki uses the [hoshidicts MIT port](https://github.com/Manhhao/hoshidicts/tree/af99b554cd4ab289aa65e16fd2a4eea0d3870d3b/src/deconjugator)
with [Jiten's newer Apache-2.0 rules](https://github.com/Sirush/Jiten/blob/4e375cb6765694888027deeb6b0facf73fb37581/Shared/resources/deconjugator.json).
The Swift implementation keeps the original spelling, then one derivation per
spelling and tag. It drops internal grammar states and stops at 1,024 states.
See [notices](../Sources/Deinflection/Japanese/Resources/Notices.txt) for provenance.
No external engine runs as part of Mineki.

## Results

A hit means the expected lemma appeared **anywhere** among the dictionary matches.
The three suites overlap. Read each column separately.

| Engine | Targeted forms (331) | Generated forms (600) | Corpus forms (595) | Corpus with prefixes (595) |
| --- | ---: | ---: | ---: | ---: |
| [Jiten](https://github.com/Sirush/Jiten/tree/4e375cb6765694888027deeb6b0facf73fb37581) | 314 | 600 | 520 | 567 |
| [hoshidicts main-mit](https://github.com/Manhhao/hoshidicts/tree/af99b554cd4ab289aa65e16fd2a4eea0d3870d3b) | 314 | 585 | 515 | 567 |
| [Yomitan](https://github.com/yomidevs/yomitan/tree/a169a10e0f92094f4845a4730068561b184d3273) | 298 | 525 | 509 | 566 |
| [Nazeka](https://github.com/wareya/nazeka/tree/8b220fbfc6c20fe1959af8eed7e8d02e023d4b41) | 293 | 517 | 503 | 560 |

The first three columns use the entire input. The last accepts a hit on any
nonempty prefix, including the entire input. This estimates what a scanner can
retrieve when reading a sentence. A short prefix can match by coincidence.

Jiten and Yomitan each returned only the intended dictionary spelling on 284
corpus inputs. Jiten returned 325 additional spellings across the corpus and
Yomitan returned 298. Some are valid alternate interpretations. This test does
not evaluate which result a person would choose or the first result in any app.

## Method

- Run the upstream C#, C++ and JavaScript candidate generators with identical
  text, without their apps' ranking or normalization. Validate against
  [JMdict simplified](https://github.com/scriptin/jmdict-simplified/releases/tag/3.6.2%2B20261208010459)
  spellings and readings, including する forms of entries tagged vs. Check each
  engine's part-of-speech constraints. Jiten, hoshidicts and Nazeka use specific
  tags with adj-ix accepted for adj-i. Yomitan uses its own broader condition masks.
- The targeted set covers regular verbs, irregular verbs, adjectives, stacked
  suffixes and colloquial forms. Six ambiguity probes and 30 unchanged controls
  were evaluated separately and excluded from the 331.
- The [generated set](../Tests/DeinflectionTests/Paradigms.txt) gives the
  expected lemma followed by related forms on each line. Repeated templates
  amplify differences. For example, 〜ていただけます accounts for all 15 misses
  by the older MIT port. All three leading engines found 600/600 when allowed
  to match shorter prefixes.
- The independent sample uses the [UD Japanese GSD test split](https://github.com/UniversalDependencies/UD_Japanese-GSD/blob/0f221451aaee08fa03949888ab9d37d0c929299b/ja_gsd-ud-test.conllu)
  (UD Japanese GSD contributors, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)).
  Take verb and adjective tokens, append adjacent auxiliaries and connective
  て, で or ば, skip unchanged forms, and group by part of speech and spelling.
  Use the UniDic orthographic base as the target. Eleven target spellings were
  absent from the dictionary. The sample includes stems and ambiguous readings.
- Compare Swift to upstream Jiten on the union of all inputs and nonempty
  prefixes. All 3,629 sets of nonempty dictionary candidates matched by spelling
  and tag after removing internal stems, topic-condition and uninflectable states.
  This checks candidate equivalence only. Order and alternate derivations can differ.
