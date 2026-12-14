# Japanese dictionary recovery benchmark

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
  UD Japanese GSD r2.17 test split. Hold out the same release's dev and train
  splits combined, excluding rows sharing a surface or any expected spelling
  with development, including controls and ambiguous prompts. Do not use
  validation for rule selection. Future changes need a fresh blind check.
