# Evaluation materials

These inputs and tools are separate from the MIT package. The package build and
its tests do not read any of them.

- **Targeted and synthetic fixtures.** The two TSV files preserve the independent
  Mineki benchmark's authored examples (`generate.py`) and conjugation sweep
  (`paradigms.py`, also distributed as `paradigms.tsv`). These are local project
  fixtures supplied for evaluation. The harness provided no separate license for
  them. The package MIT grant does not extend to this directory. No baseline
  outputs were used to label these fixtures.
- **Jiten.** The benchmark downloads the C# deconjugator and JSON resource from
  [Sirush/Jiten at 4e375cb](https://github.com/Sirush/Jiten/tree/4e375cb6765694888027deeb6b0facf73fb37581)
  to a local cache. See its [Apache-2.0 license](https://github.com/Sirush/Jiten/blob/4e375cb6765694888027deeb6b0facf73fb37581/LICENSE)
  and [credits for Nazeka and JL](https://github.com/Sirush/Jiten#credits).
  The local adapter disables timing and returns each text with its last tag.
  No Jiten files are committed here.
- **JMdict.** This benchmark uses the [JMdict dictionary files](https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project),
  the property of the Electronic Dictionary Research and Development Group,
  under the [EDRDG license](https://www.edrdg.org/edrdg/licence.html).
  Copyright James William Breen and the Electronic Dictionary Research and
  Development Group. The local lookup index extracts spelling, reading and POS
  data from [scriptin/jmdict-simplified](https://github.com/scriptin/jmdict-simplified#license)
  English full 3.6.2, dictionary date 2026-12-07. The data and derived index
  are [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
- **Universal Dependencies.** The [UD Japanese GSD contributors](https://universaldependencies.org/treebanks/ja_gsd/index.html)
  provide [Japanese GSD r2.17](https://github.com/UniversalDependencies/UD_Japanese-GSD/tree/0f221451aaee08fa03949888ab9d37d0c929299b)
  under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
  The harness extracts inflected spans, groups them by POS and spelling and
  removes development overlap from validation. These derived data retain
  the same license.
- **Universal Dependencies Japanese PUD.** The [PUD contributors](https://universaldependencies.org/treebanks/ja_pud/index.html)
  provide [Japanese PUD r2.17](https://github.com/UniversalDependencies/UD_Japanese-PUD/tree/1008051ad13cff4a06d0a1cc2cba25c0764c8d5f)
  under [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/).
  The independent check uses the same extraction as GSD and excludes overlap
  with all GSD and fixture spellings. The PUD-derived rows retain that license.

Keep the ignored cache local. It includes downloaded code, dictionary and
corpus derivatives, per-case reports and baseline output. Preserve the relevant
licenses and attribution if redistributing any evaluation data.
