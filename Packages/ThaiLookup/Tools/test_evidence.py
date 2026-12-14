"""Synthetic tests for learning and independently supplied benchmark boundaries."""
import gzip
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import evidence
import openthai


class CorpusTests(unittest.TestCase):
    def test_counts_overlaps_and_resets_at_sentence_boundaries(self):
        samples = [["โรงเรียน"], ["โรง", "เรียน"], ["โรง"], ["เรียน"]]
        result = evidence.collect(["โรงเรียน", "โรง", "เรียน", "รง"], samples)
        self.assertEqual(result["โรงเรียน"], dict(whole=1, split=1, fragment=0))
        self.assertEqual(result["โรง"], dict(whole=2, split=0, fragment=1))
        self.assertEqual(result["เรียน"], dict(whole=2, split=0, fragment=1))
        self.assertEqual(result["รง"], dict(whole=0, split=0, fragment=3))

    def test_context_is_learned_only_with_repeated_evidence(self):
        samples = [["ก", "ตาก", "ลม"]] * 12 + [["ข", "ตา", "กลม"]] * 12
        result = evidence.collect(["ตาก"], samples)
        weights = result["ตาก"]["contexts"]
        self.assertGreater(weights["<ก"], 0)
        self.assertLess(weights["<ข"], 0)
        self.assertNotIn(">ล", weights)
        self.assertNotIn("contexts", evidence.collect(["ตาก"], samples[:2])["ตาก"])

    def test_honor_conllu_whitespace(self):
        rows = ["# comment", "1\tกิน\t_\tSpaceAfter=No", "2\tข้าว\t_\t_",
                "3\tแล้ว\t_\t_", "", "1\tไทย\t_\tSpaceAfter=No"]
        self.assertEqual(list(evidence.conllu(rows)), [["กิน", "ข้าว", " ", "แล้ว", " "], ["ไทย"]])

    def test_keep_written_forms_and_entity_boundaries(self):
        line = '<compound><ne>สมชาย</ne>|ไป</compound>|<msp value="ไหม">มั้ย</msp>'
        self.assertEqual(list(evidence.vistec([line])), [["สมชาย", "ไป", "มั้ย"]])

    def test_conversion_checks_offsets(self):
        for invalid in [[[2, 1]], [[0, 3]], [[0, 1], [0, 2]]]:
            with self.assertRaises(ValueError):
                list(openthai.convert("ab", invalid, [0, 1, 2]))

    def test_external_prediction_alignment_and_astral_text(self):
        with TemporaryDirectory() as directory:
            folder = Path(directory)
            (folder / "data").mkdir()
            path = folder / "predictions" / "test" / "tud.words.jsonl.gz"
            path.parent.mkdir(parents=True)
            output = folder / "out"
            source = dict(id=1, text="📚ไทย", gold=[[0, 1], [1, 4]])
            (folder / "data" / "tud.jsonl").write_text(json.dumps(source))
            for ids in [[1], [2], [1, 2]]:
                with gzip.open(path, "wt") as data:
                    for i in ids:
                        print(json.dumps(dict(id=i, words=[[1, 4]])), file=data)
                if ids == [1]:
                    openthai.prepare(folder, "tud", output)
                    row = json.loads(output.read_text())
                    self.assertEqual(row["others"]["test"], [[2, 5]])
                    self.assertEqual(row["gold"][0]["start"], 2)
                    self.assertEqual(row["gold"][0]["end"], 5)
                else:
                    with self.assertRaises(ValueError):
                        openthai.prepare(folder, "tud", output)
