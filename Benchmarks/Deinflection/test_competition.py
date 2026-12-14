import io
import tarfile
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from competition import accepted, include_fragments, knp_rows, measure, paired, passes, summarize


class CompetitionTests(unittest.TestCase):
    def test_knp_splits_and_excludes_surface_or_lemma_overlap(self):
        data = """# S-ID:demo
泳いだ およいだ 泳ぐ 動詞 2 * 0 * 0 * 0
遊んだ あそんだ 遊ぶ 動詞 2 * 0 * 0 * 0
紅く あかく 紅い 形容詞 3 * 0 イ形容詞 1 * 0
飛ぶ とぶ 飛ぶ 動詞 2 * 0 * 0 * 0
庭 にわ 庭 名詞 6 普通名詞 1 * 0 * 0
@ 別 べつ 別 名詞 6 普通名詞 1 * 0 * 0
EOS""".encode()
        with TemporaryDirectory() as directory:
            path = Path(directory) / "test.tar"
            with tarfile.open(path, "w") as archive:
                member = tarfile.TarInfo("demo.knp")
                member.size = len(data)
                archive.addfile(member, io.BytesIO(data))
            previous = {"old": [("v", "泳ぐ", {"遊んだ"})]}
            groups = knp_rows(path, previous)
        self.assertEqual(groups["changed"], [("changed", "紅く", {"紅い"})])
        self.assertEqual(groups["plain"], [("plain", "飛ぶ", {"飛ぶ"})])
        self.assertEqual(groups["nouns"], [("nouns", "庭", {"庭"})])

    def test_paired_requires_identical_examples(self):
        old = [dict(group="v", term=str(i), expected=["a"], first=i % 2) for i in range(4)]
        new = [dict(row, first=i != 1) for i, row in enumerate(old)]
        self.assertEqual(paired(new, old), (2, 1))
        with self.assertRaises(ValueError):
            paired(new[::-1], old)
        with self.assertRaises(ValueError):
            paired(new, old[:-1])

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

    def test_fragment_retry_uses_the_same_dictionary_and_exact_pos(self):
        primary = {"a": [["a", None]], "b": [["b", None], ["v", "v5k"]], "c": [["c", None]]}
        fragments = {t: [["v", "v5r"], ["n", "v5r"]] for t in primary}
        index = {"a": ["n"], "v": ["v5r"], "n": ["n"]}
        include_fragments(primary, fragments, index, False)
        self.assertEqual(accepted("a", primary["a"], index, None, False), {"a"})
        self.assertEqual(accepted("b", primary["b"], index, None, False), {"v"})
        self.assertEqual(accepted("c", primary["c"], index, None, False), {"v"})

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
        report["ranked"]["whole"]["swift"]["conversation"] = {"first": .99}
        self.assertFalse(passes(report))
        report["ranked"]["whole"]["swift"]["conversation"] = {"first": 1}
        report["simple"]["prefix"]["yomitan"] = score(.9)
        self.assertFalse(passes(report))
        report["simple"]["prefix"]["yomitan"] = score(.8)
        report["ranked"]["whole"]["jiten"]["balanced"]["hit"] = .95
        self.assertFalse(passes(report))


if __name__ == "__main__":
    unittest.main()
