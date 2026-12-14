"""Regression checks for the app's Thai data builders. No corpus downloads."""
import copy
import json
from pathlib import Path
import tempfile
import unittest
import zipfile

from Tools import thai_ranking, thaireader


def votes(whole, split):
    return dict(whole=whole, split=split, fragment=0)


class ThaiRankingTests(unittest.TestCase):
    def test_general_ignores_weak_evidence_and_aligned_majorities(self):
        base = dict(primary=dict(counts={"aligned": votes(4, 1)}), alternate=dict(counts={}))
        expected = copy.deepcopy(base)
        thai_ranking.adjust_general(base, {
            "rare": votes(0, 7), "divided": votes(8, 2),
            "never split": votes(9, 0), "aligned": votes(9, 1),
        })
        self.assertEqual(base, expected)

    def test_general_bounds_votes_and_preserves_context(self):
        old = dict(whole=1, split=5, fragment=42, contexts={"<ก": 2})
        base = dict(primary=dict(counts={"compound": old}, model=b"first"),
                    alternate=dict(counts={"new": votes(1, 1)}, model=b"second"))
        expected = copy.deepcopy(base)
        expected["primary"]["counts"].update({
            "compound": dict(old, whole=33), "new": votes(8, 0), "parts": votes(1, 9),
        })
        thai_ranking.adjust_general(base, {
            "compound": votes(1000, 0), "new": votes(8, 0), "parts": votes(1, 9),
        })
        self.assertEqual(base, expected)

    def test_dictionary_inventory_and_credits(self):
        folder = thai_ranking.ROOT / "Apps/Mineki/Mineki"
        with zipfile.ZipFile(folder / "BundledDictionaries/thaireader-th-en.zip") as archive:
            index = json.loads(archive.read("index.json"))
            terms = json.loads(archive.read("term_bank_1.json"))
        self.assertEqual(index["attribution"], (folder / "ThaiReader-Credits.txt").read_text())
        self.assertEqual(len(terms), 7721)
        self.assertEqual(len({row[0] for row in terms}), 5166)
        self.assertEqual(len(thai_ranking.app_keys()), 33163)

    def test_converter_rejects_unpinned_source_before_writing(self):
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "senses.tsv"
            source.write_text("unknown revision")
            target = Path(folder) / "output.zip"
            with self.assertRaises(ValueError):
                thaireader.convert(source, source, target)
            self.assertFalse(target.exists())
