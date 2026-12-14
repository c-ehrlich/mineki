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
- **Yomitan.** The Node adapter imports the unmodified Japanese descriptor
  and language transformer from [yomidevs/yomitan at a169a10](https://github.com/yomidevs/yomitan/tree/a169a10e0f92094f4845a4730068561b184d3273)
  under its [GPLv3 license](https://github.com/yomidevs/yomitan/blob/a169a10e0f92094f4845a4730068561b184d3273/LICENSE).
  Those modules run in a separate process in the evaluation cache. No source,
  descriptors or rules from Yomitan are distributed with the Swift implementation.
- **KWDLC.** The opt-in comparison uses the Kyoto University Web Document
  Leads Corpus by the Kyoto University NLP group, [pinned revision and usage
  notes](https://github.com/ku-nlp/KWDLC/tree/c6ae49d29eca4e1134c6676d682adf5ed6a25f5a#notes).
  The authors provide fragments of web documents for NLP research, with
  copyright and deletion caveats. No permissive redistribution grant is
  assumed. Keep the archive and per-row reports local. Honor upstream
  replacement or withdrawal requests. The aggregate results here use
  annotated surface forms and lemmas.
- **Conversational prompts.** The 48 informal examples in `conversation.tsv`
  were authored for this benchmark. They are development fixtures, with
  no external engine outputs or corpus text as labels.

Keep the ignored cache local. It includes downloaded code, dictionary and
corpus derivatives, per-case reports and baseline output. Preserve the relevant
licenses and attribution if redistributing any evaluation data.

The optional [Wikipedia Annotated Corpus from Kyoto University](https://github.com/ku-nlp/WikipediaAnnotatedCorpus/tree/3e1d28b2120fed7e8f6c30b9ad6e18906fc3a1e7)
contains Japanese Wikipedia text with linguistic annotations. The benchmark
extracts spellings and lemmas, groups alternatives and excludes prior examples.
The corpus and derived rows retain [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
Only aggregate results are committed.

## Optional dictionary coverage audit

- [SudachiDict Full, release 20250129](https://github.com/WorksApplications/SudachiDict/releases/tag/v20250129)
  by Works Applications Co., Ltd. is distributed under Apache 2.0. See
  [the upstream notices](https://github.com/WorksApplications/SudachiDict/tree/v20250129#licenses)
  and the LICENSE-2.0.txt and LEGAL files in the downloaded archive,
  including the UniDic and NEologd attributions. The benchmark uses
  [SudachiPy 0.6.10](https://pypi.org/project/SudachiPy/0.6.10/) under
  [Apache 2.0](https://github.com/WorksApplications/sudachi.rs/blob/v0.6.10/LICENSE)
  for direct dictionary access. The package only takes caller-supplied
  strings and POS fields. No external runtime or data ships with it.
- The reverse noun index uses the same CC BY-SA 4.0 JMdict snapshot and
  attribution as the main index. It maps English glosses to JMdict IDs.
- The [JMdict examples variant](https://github.com/scriptin/jmdict-simplified#full-common-only-with-examples-and-language-specific-versions)
  at the same version includes examples from the Tanaka Corpus maintained
  by [Tatoeba contributors](https://tatoeba.org/en/downloads). See the
  [Tatoeba terms and attribution requirements](https://tatoeba.org/en/terms_of_use)
  including [CC BY 2.0 FR](https://creativecommons.org/licenses/by/2.0/fr/).
  The audit extracts linked spellings locally. No sentences or example
  rows are distributed. Keep the source IDs and relevant attributions
  with any permitted reuse.

The two vocabulary samples use the same JMdict release under the same
CC BY-SA 4.0 terms. The benchmark applies independently written forward
conjugation rules to sampled spellings. Generated inputs and reports stay
in the ignored cache. The Swift package contains no sample data.

## Six-text transfer audit

The first five sources come from Aozora Bunko. Each linked text carries
[CC BY 2.1 Japan](https://creativecommons.org/licenses/by/2.1/jp/).
For translations the credit applies to the Japanese translation.

- [本の未来](https://www.aozora.gr.jp/cards/000055/files/56499_51225.html) by 富田倫生.
- [人生は擬似体験ゲーム](https://www.aozora.gr.jp/cards/001955/files/58807_63585.html) by 太田健一.
- [サセックスの吸血鬼](https://www.aozora.gr.jp/cards/000009/files/55882_50046.html) by Arthur Conan Doyle, translated by 大久保ゆう.
- [モペットちゃんのものがたり](https://www.aozora.gr.jp/cards/001505/files/54918_53258.html) by Beatrix Potter, translated by おおくぼ ゆう.
- [ぼくら　ふたり](https://www.aozora.gr.jp/cards/001960/files/58821_62674.html) by A. A. Milne, translated by 大久保ゆう.

[SCP-040-JP — ねこですよろしくおねがいします](https://scp-jp.wikidot.com/scp-040-jp)
by © Ikr_4185, revision 31 on SCP-JP, carries
[CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/).
Preserve the attribution and share-alike terms for adaptations.

The audit strips markup, illustrations, ruby readings and editorial
annotations, then segments text and assigns provisional labels locally.
It pins file hashes for Aozora and the extracted article hash for SCP-JP
to tolerate dynamic page elements. Only aggregate results are published.
Retain the original licenses and credits with any reused data.

The optional labeler uses [fugashi 1.4.0](https://pypi.org/project/fugashi/1.4.0/)
(MIT) with MeCab (BSD option), and [unidic-lite 1.0.8](https://github.com/polm/unidic-lite)
with UniDic 2.1.2 (UniDic Consortium, BSD option). See the installed
LICENSE, LICENSE.mecab and dictionary COPYING and BSD notices.
These dependencies stay outside the Swift package.

### Window evaluation round 1

Four further Aozora Bunko texts carry [CC BY 2.1 Japan](https://creativecommons.org/licenses/by/2.1/jp/).
The same local extraction and attribution notes apply to these works.

- [青空のリスタート](https://www.aozora.gr.jp/cards/000055/files/698_51256.html) by 富田倫生.
- [ボヘミアの醜聞](https://www.aozora.gr.jp/cards/000009/files/226_31222.html) by Arthur Conan Doyle, translated by 大久保ゆう.
- [赤毛連盟](https://www.aozora.gr.jp/cards/000009/files/8_31220.html) by Arthur Conan Doyle, translated by 大久保ゆう.
- [ごくあくウサギのものがたり](https://www.aozora.gr.jp/cards/001505/files/56842_53390.html) by Beatrix Potter, translated by おおくぼゆう.

The GSD window check reuses the UD Japanese GSD release credited above.
It concatenates annotated tokens and extracts short windows locally.
Only aggregate scores, source identifiers and checksums are committed.
