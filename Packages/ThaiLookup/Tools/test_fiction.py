import gzip
import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import evidence
import fiction
import openthai
import paired


class FictionTests(unittest.TestCase):
    def test_reading_order_and_complete_final_line(self):
        rows = [
            ("news_1", "ขาว", [1, 0, 0]),
            ("novel_a", "๑", [1]),
            ("novel_a", "แมว", [1, 0, 0]),
            ("novel_a", "ไปหา", [1, 0, 1, 0]),
            ("novel_a", "บ้าน", [1, 0, 0, 0]),
            ("novel_b", "หมา", [1, 0, 0]),
        ]
        first, passage, _, _ = fiction.partition(rows, minimum=2)
        self.assertEqual(first, "novel_a")
        self.assertEqual([r["text"] for r in passage], ["๑", "แมว", "ไปหา"])
        self.assertEqual([len(r["gold"]) for r in passage], [0, 1, 2])
        self.assertEqual(len(fiction.partition(rows)[1]), 4)
        with self.assertRaises(ValueError):
            fiction.partition(rows[:1])

    def test_original_offsets_and_spaces(self):
        text = "🍵 กินข้าว"
        starts = [1, 0, 0, 0, 0, 1, 0, 0, 0]
        gold = fiction.passage_row(text, starts)["gold"]
        self.assertEqual([(w["key"], w["start"], w["end"]) for w in gold],
                         [("กิน", 3, 6), ("ข้าว", 6, 10)])
        self.assertEqual(fiction.align(text, ["🍵", "กิน", "ข้าว"]), [[0, 2], [3, 6], [6, 10]])
        for bad in [["กิน", "ข้าว"], ["🍵", "กิน"], ["🍵", "กิน", "ข่าว"]]:
            with self.assertRaises(ValueError):
                fiction.align(text, bad)

    def test_repeated_lines_use_source_position(self):
        text = "กลับบ้าน"
        digest = hashlib.sha256(text.encode()).digest()
        test = [("novel_a", digest, None), ("novel_b", digest, None)]
        self.assertEqual(fiction.identify(test, dict(src_id=1, text=text)), "novel_b")
        for i, s in [(-1, text), (2, text), (0, "อื่น")]:
            with self.assertRaises(ValueError):
                fiction.identify(test, dict(src_id=i, text=s))

    def test_control_excludes_all_novels_and_matching_lines(self):
        rows = [("novel_a", "บ้าน", [1, 0, 0, 0]), ("news", "บ้าน ", [1, 0, 0, 0, 1]),
                ("article", "แมว", [1, 0, 0])] * 10
        _, _, train, test = fiction.partition(rows, training=True)
        self.assertEqual((len(train), len(test)), (24, 3))
        self.assertTrue(all(tokens is None for name, _, tokens in train if name == "novel_a"))
        output = list(fiction.control(train, {"บ้าน"}))
        self.assertTrue(output)
        self.assertTrue(all(tokens == ["แมว"] for tokens in output))
        self.assertEqual(list(evidence.segmented(map(json.dumps, output))), output)
        for invalid in ["null", '"word"', '[1]', '[""]']:
            with self.assertRaises(ValueError):
                list(evidence.segmented([invalid]))

    def test_filter_preserves_prediction_alignment(self):
        with TemporaryDirectory() as directory:
            folder = Path(directory)
            (folder / "data").mkdir()
            source = [dict(id=i, text="ไทย", gold=[[0, 3]]) for i in range(2)]
            fiction.write_rows(folder / "data/fixture.jsonl", source)
            path = folder / "predictions/example/fixture.words.jsonl.gz"
            path.parent.mkdir(parents=True)
            with gzip.open(path, "wt") as out:
                for i in range(2):
                    print(json.dumps(dict(id=i, words=[[i, 3]])), file=out)
            output = folder / "result"
            openthai.prepare(folder, "fixture", output,
                             metadata=lambda row: {"book": "b"} if row["id"] == 1 else None)
            row = json.loads(output.read_text())
            self.assertEqual(row["book"], "b")
            self.assertEqual(row["others"], {"example": [[1, 3]]})

    def test_cluster_by_file_rejects_bad_pairs(self):
        counts = [{"a": [1, 1], "b": [1, 0]}] * 3
        samples = [dict(book=name, gold=[{}]) for name in ["a", "b", "a"]]
        grouped = paired.group_by_file(counts, samples, "a", "b")
        self.assertEqual(grouped, [{"a": [2, 2], "b": [2, 0]}, {"a": [1, 1], "b": [1, 0]}])
        for bad in [samples[:2], samples + samples, [dict(book="x", gold=[])] * 3]:
            with self.assertRaises(ValueError):
                paired.group_by_file(counts, bad, "a", "b")
