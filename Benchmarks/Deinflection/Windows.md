# Japanese lookup with an unknown word ending

## Goal recorded before tuning

Keep PR #21's six works, exact offsets, 3,000 windows of eight characters,
automatic labels, 50/25/25 weights and Japanese-only index. Improve on
83.45% balanced first hits and .9106 MRR. Keep the same candidate spellings,
recall and extras on every input. Report changes on each word group,
including changed predicates, and the effect of any trade-offs on longer
compound matches. Keep whole-word and longest-prefix lookup available.
Compare the frozen Jiten, Yomitan and Swift generators both before and
after applying the same new ordering.

Reserve four more CC BY 2.1 JP works for a fresh check after freezing
the code. Use 青空のリスタート, ボヘミアの醜聞, 赤毛連盟 and
ごくあくウサギのものがたり, keyed as restart, bohemia, league and rabbit.
Use the same extraction and deterministic sampling independently of
development. Also report results excluding windows that appeared verbatim
in development. These works share an author or translator with development.
Report both gains and regressions. Do not tune on this check.

As a separate sanity check use the existing GSD test annotations for
word starts and dictionary spellings with the benchmark's auxiliary
joining convention, keeping all occurrences. This source is known from
prior deinflection work. No training data, exceptions for specific test
items, or lookup-time tokenization with the labeler.
