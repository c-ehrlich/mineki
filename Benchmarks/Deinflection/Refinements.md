# Japanese lookup refinements

## Decision rule before tuning

Compare against the merged implementation at `4dfc895` as well as the two
external generators. Keep the [competition](Competition.md) metrics, group
weights, ordering, dictionary and POS policy unchanged. Use development
and the now-known KWDLC split for tuning. Keep all original generation
and ambiguity gates, plus first place on all 48 conversation prompts.

Reserve Kyoto University's Wikipedia Annotated Corpus at
`3e1d28b2120fed7e8f6c30b9ad6e18906fc3a1e7` for one evaluation after
freezing the implementation. Apply the KWDLC extraction and exclude rows
sharing any surface or target with the previous development or KWDLC
suites. Score the previous generator with its original ranker on these
same inputs. Compare each external generator under both shared orderings
as before. Aim to improve balanced top-1 and MRR without losing balanced
recall in either mode. Report ties, losses, extras, individual group results
and the number of paired wins and losses. Report timings separately,
including cache costs on first visits. Do not tune on this new split.
