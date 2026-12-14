# Japanese lookup competition

## Objective fixed before this round

Compare the pinned Jiten and Yomitan **generators** and Mineki on identical
spans. The competitors' full applications have their own preprocessing,
dictionaries and presentation. This is a controlled lookup experiment.

- Keep the original Jiten gates for every old suite and scan mode, including
  full whole-span generation. Keep identity and all valid readings available.
- For new experiments measure hits, top-1, mean reciprocal rank (MRR, zero
  for a miss), extra distinct spellings and the fraction of rows with any
  extra. First acceptable spelling wins for ranking. Keep all OOV rows.
  Deduplicate by spelling and put longer matching spans first for scans.
- Score all three with **both** a conventional identity-first, common-first
  order and the same new Swift ranker. Resolve exact ties deterministically.
  Neither ordering can use row labels, neighboring tokens, suite or engine
  identity. Use exact POS when provided and category masks where provided.
  Also audit family-level matching for all three.
- Reserve the entire Kyoto University Web Document Leads Corpus (KWDLC)
  as the blind check. Exclude any surface or target shared with development
  fixtures, GSD or PUD. Evaluate unique changed verb and i-adjective spans,
  uninflected verbs and i-adjectives, and ordinary nouns separately. Use
  the annotated morpheme surface and lemma directly. Weight the three groups
  50%, 25%, 25% so nouns cannot swamp the inflection question.
- Call an overall win only if balanced whole and prefix top-1 and MRR with
  the new ranker meet or beat each reference with either ordering, with no
  balanced recall loss and at least one strict ranking gain per competitor.
  Report extra spellings, uninflected mistakes and speed separately even
  when another engine wins them. Avoid assigning invented costs to latency
  or legitimate alternative analyses. Report small margins as such.
- Use GSD and PUD, local fixtures, new conversational stress cases and
  uninflected development controls for iteration. Freeze implementation
  before scoring KWDLC. No corpus tables, learned examples or baseline
  outputs in the package. Time warmed generation on the same term stream
  without file I/O, scoring or process startup.
