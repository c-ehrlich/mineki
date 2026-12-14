# Japanese dictionary coverage

## Objective before iteration

Keep the original competition, including every row and group weight. Target
90% balanced first-result accuracy on the known Wikipedia split in both
modes. Show the original JMdict-only result separately, including its ceiling.
Ranked accuracy, recall, reciprocal rank, extra spellings, paired changes and
the number of missing dictionary targets must remain visible. Keep all
original generation and ambiguity gates. Keep the 48 conversation first hits
on the original index.

In a separate run allow supplementary lexical evidence. Every spelling
must come from an actual dictionary lookup or a documented productive
derivation with a recoverable source entry. No unknown-word passthrough,
row-specific patches, corpus training, or POS and lemma labels as features.
Report direct dictionary matches separately from derived forms. Give
Jiten, Yomitan and Mineki the same expanded index, filtering and ranker.
Keep reporting changed predicates, plain predicates and nouns separately.
Check the previous release with identical data and distinguish improvements
from new vocabulary and improvements from analysis or ranking.

Reserve the Tanaka/Tatoeba examples in the pinned JMdict examples release
for an unseen lookup check. Use the Japanese form linked to each example
and accept spellings of its dictionary entry. Exclude surfaces and targets
seen on all previous suites. Freeze the implementation before scoring.
This check measures retrieval of dictionary-linked words and cannot
measure coverage of out-of-dictionary terms. It does not replace Wikipedia.
