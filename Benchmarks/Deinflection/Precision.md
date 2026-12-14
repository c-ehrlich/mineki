# Japanese lookup precision

## Objective before tuning

Use the existing Japanese-only index, exact POS checking and all fixed
Wikipedia rows in both whole and prefix modes. Target at least 90% balanced
top-1 (50% changed predicates, 25% plain predicates, 25% unchanged nouns).
Reduce the number of whole noun lookups giving an incorrect first answer,
including out-of-dictionary nouns. Report abstentions and extra answers
separately. Preserve the existing recall, MRR, top-1 and raw generation
checks. Compare against the merged package at 7c98f9c and run the same
shared ranking policy on Jiten and Yomitan.

All four existing datasets have been used for development. After freezing
changes, separately test generalization on a deterministic sample of
unused dictionary headwords, excluding previous surfaces and targets.
Use forward conjugation for changed examples and include plain verb
and noun controls. This tests new vocabulary under controlled morphology.
It cannot establish performance on new sentences.
