import contextlib
import io
import unittest

from benchmark import compare, lookup, score, unseen


class BenchmarkTests(unittest.TestCase):
    def test_only_identity_can_skip_pos_check(self):
        index = {"a": ["n"], "b": ["v5u"], "c": ["adj-ix"], "d": ["v1"]}
        forms = [["a", None], ["b", "v5r"], ["c", "adj-i"], ["d", None], ["e", "v1"]]
        self.assertEqual(lookup("a", forms, index), {"a", "c"})
        with self.assertRaises(ValueError):
            lookup("a", forms[1:], index)

    def test_whole_and_prefix_count_distinct_extras_even_on_misses(self):
        rows = [("test", "abc", {"b"})]
        matches = {"a": {"a", "b"}, "ab": {"b", "c"}, "abc": {"a", "c"}}
        whole = score(rows, matches, scan=False, require_all=False)
        prefix = score(rows, matches, scan=True, require_all=False)
        self.assertEqual((whole["hits"], whole["extras"]), (0, 2))
        self.assertEqual((prefix["hits"], prefix["extras"]), (1, 2))

    def test_ambiguity_requires_all(self):
        rows = [("ambiguous", "ab", {"a", "b"})]
        self.assertEqual(score(rows, {"ab": {"b"}}, False, True)["hits"], 0)
        self.assertEqual(score(rows, {"ab": {"b", "a"}}, False, True)["hits"], 1)

    def test_no_trade_between_recall_and_extras(self):
        data = {"toy": [("test", "a", {"b"})]}
        engines = {"jiten": {"a": [["a", None]]},
                   "swift": {"a": [["a", None], ["b", "v1"], ["c", "v1"]]}}
        with contextlib.redirect_stdout(io.StringIO()):
            passed, _ = compare(data, engines, {"b": ["v1"], "c": ["v1"]})
        self.assertFalse(passed)

    def test_holdout_excludes_all_development_spellings(self):
        development = [("control", "a", {"a"}), ("other", "b", {"c", "d"})]
        rows = [("v", "a", {"x"}), ("v", "c", {"x"}), ("v", "x", {"y", "d"}),
                ("v", "x", {"b"}), ("v", "x", {"y"})]
        self.assertEqual(unseen(rows, development), [rows[-1]])


if __name__ == "__main__":
    unittest.main()
