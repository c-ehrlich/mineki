import contextlib
import io
import unittest

from benchmark import compare, lookup, require_generated, score, unseen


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
        whole = score(rows, matches, False, False, matches, {})
        prefix = score(rows, matches, True, False, matches, {})
        self.assertEqual((whole["hits"], whole["extras"]), (0, 2))
        self.assertEqual((prefix["hits"], prefix["extras"]), (1, 2))

    def test_ambiguity_requires_all(self):
        rows = [("ambiguous", "ab", {"a", "b"})]
        self.assertEqual(score(rows, {"ab": {"b"}}, False, True, {"ab": {"b"}}, {})["hits"], 0)
        self.assertEqual(score(rows, {"ab": {"b", "a"}}, False, True, {"ab": {"b", "a"}}, {})["hits"], 1)

    def test_raw_coverage_never_bypasses_lookup(self):
        rows = [("test", "surface", {"absent", "wrong", "missing"})]
        generated = {"surface": {"absent", "wrong"}}
        result = score(rows, {"surface": set()}, False, False, generated, {"wrong": ["n"]})
        self.assertEqual((result["generated"], result["hits"]), (1, 0))
        row = result["rows"][0]
        self.assertEqual(row["missing"], ["missing"])
        self.assertEqual(row["absent"], ["absent"])
        self.assertEqual(row["wrong_pos"], ["wrong"])

    def test_full_generation_guard_includes_alternative_spellings(self):
        rows = [("test", "a", {"b", "c"})]
        matches = {"a": {"b"}}
        result = score(rows, matches, False, False, matches, {"b": ["v1"]})
        self.assertEqual(result["hits"], 1)
        with self.assertRaisesRegex(SystemExit, "1 expected"):
            require_generated({"test": {"whole": {"swift": result}}}, "swift")
        result = score(rows, matches, False, False, {"a": {"b", "c"}}, {"b": ["v1"]})
        require_generated({"test": {"whole": {"swift": result}}}, "swift")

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
