import unittest

from competition import accepted, measure, passes, summarize


class CompetitionTests(unittest.TestCase):
    def test_yomitan_masks_are_intersections(self):
        index = {"a": ["v5k-s"], "b": ["v1-s"], "c": ["adj-ix"], "d": ["n"]}
        flags = {"v1": 3, "v5": 28, "adj-i": 256}
        forms = [["t", None], ["a", 4], ["b", 4], ["c", 256], ["d", 0], ["d", None]]
        self.assertEqual(accepted("t", forms, index, flags, False), {"a", "c"})

    def test_exact_and_family_filters_are_separate(self):
        forms = [["t", None], ["a", "v5r"], ["b", "adj-i"]]
        index = {"a": ["v5r-i"], "b": ["adj-ix"]}
        self.assertEqual(accepted("t", forms, index, None, False), {"b"})
        self.assertEqual(accepted("t", forms, index, None, True), {"a", "b"})

    def test_rank_deduplicates_before_scoring_and_keeps_misses(self):
        ordered = {"a": ["x", "y", "z"], "ab": ["x"], "c": []}
        rows = [("test", "ab", {"y", "z"}), ("test", "c", {"unknown"})]
        whole = measure(rows, ordered, False)
        prefix = measure(rows, ordered, True)
        self.assertEqual(whole["mrr"], 0)
        self.assertEqual(prefix["rows"][0]["found"], ["x", "y", "z"])
        self.assertEqual(prefix["first"], 0)
        self.assertEqual(prefix["mrr"], .25)
        self.assertEqual(prefix["hit"], .5)
        self.assertEqual(prefix["extras"], .5)
        self.assertEqual(prefix["ambiguous"], .5)

    def test_group_weight_is_independent_of_size(self):
        data = {"changed": [("v", "a", {"b"})], "plain": [("v", "b", {"b"})],
                "nouns": [("n", "c", {"c"})] * 10}
        stats = summarize(data, {"a": ["b"], "b": [], "c": ["c"]}, False)
        self.assertEqual(stats["balanced"]["first"], .75)

    def test_both_orders_and_modes_must_pass(self):
        def score(n):
            return {"balanced": dict(first=n, mrr=n, hit=n)}

        report = {method: {mode: dict(swift=score(.9), jiten=score(.8), yomitan=score(.8))
                           for mode in ("whole", "prefix")} for method in ("ranked", "simple")}
        self.assertTrue(passes(report))
        report["simple"]["prefix"]["yomitan"] = score(.9)
        self.assertFalse(passes(report))
        report["simple"]["prefix"]["yomitan"] = score(.8)
        report["ranked"]["whole"]["jiten"]["balanced"]["hit"] = .95
        self.assertFalse(passes(report))


if __name__ == "__main__":
    unittest.main()
