# Does the Japanese benchmark transfer to new writing?

## Protocol fixed before measuring

Freeze Mineki at `fc8dfb0` (PR #20), compare with `7c98f9c` (PR #15)
and the existing pinned Jiten and Yomitan generators. Keep the Japanese-only
dictionary, exact POS filtering, candidate checks, ranking and 50/25/25
changed predicate / plain predicate / unchanged noun weights. Use the same
current ranker for all three generators and the old ranker for the previous
release. Report whole and prefix matches, recall, top-1, MRR and extras.
No engine tuning. Publish negative results and small denominators.

Choose six complete CC texts by genre before scoring. Include the main
text blocks of 本の未来, 人生は擬似体験ゲーム, サセックスの吸血鬼,
モペットちゃんのものがたり and ぼくら　ふたり on Aozora Bunko, and
the story paragraphs of SCP-040-JP. Keep headings and translator notes
inside the text, omit illustrations, reading aids and site furniture.
No truncation, difficulty filters, or substitutions after scoring.

Use MeCab via fugashi 1.4.0 with UniDic-lite 1.0.8 to supply provisional
boundaries and orthographic dictionary forms. Keep verbs and i-adjectives,
plus unchanged common nouns including unknown nouns. Measure isolated tokens
as a stress test for clipped stems. Also attach adjacent auxiliary morphemes
and connective て, で and ば to predicates as a closer approximation of an
inflected lookup. Never use engine output to construct or edit labels.
Check token boundary, class and lemma agreement on the pinned GSD test data.

The primary transfer comparison pools distinct spellings per group across
the six works, accepting alternatives as in the Wikipedia benchmark. Show
each work separately. Also count each occurrence with its contextual label,
and report unweighted token accuracy to expose effects of repetition and
group weights. Compare with the full annotated Wikipedia set before its
vocabulary exclusions. Separately remove any CC row whose input or any
target appeared as an input or target in any previous benchmark, including
both vocabulary samples. Report changed predicates separately so easy
identities cannot mask deinflection errors. These are selected texts with
automatic labels, not a random sample of Japanese or a human gold standard.

Before scoring also reserve a boundary diagnostic. From the joined view
take the first 1,000 occurrences per group by SHA-256 of the work name,
zero-based line and start offset. Give every engine the next eight
characters starting there, stopping only at a line break. Keep truncated
targets, punctuation and following words. Score prefix lookup against
the original target. This tests a known start without giving away the end.
