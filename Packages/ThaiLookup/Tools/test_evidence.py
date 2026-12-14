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


class CalibrationTests(unittest.TestCase):
    def test_segmented_export_preserves_rows(self):
        import io
        sentences = [["วันนี้", " ", "🌧️"], ["วัน", "นี้", "ฝน", "ตก"]]
        stream = io.StringIO()
        emitted = evidence.write_sentences(iter(sentences), stream)
        self.assertEqual(evidence.collect(["วันนี้"], emitted),
                         evidence.collect(["วันนี้"], sentences))
        self.assertEqual([json.loads(s) for s in stream.getvalue().splitlines()], sentences)

    def test_paired_weighting_and_shape(self):
        import paired
        rows = [{"a": [2, 1], "b": [2, 0]}, {"a": [6, 4], "b": [6, 1]}]
        self.assertEqual(paired.compare(rows, "a", "b"), (4, 50, 50, 50))
        rows[1]["b"] = [6, 5]
        delta, rate, low, high = paired.compare(rows, "a", "b")
        self.assertEqual((delta, rate), (0, 0))
        self.assertLess(low, 0)
        self.assertAlmostEqual(low, -high)
        rows[0]["a"] = [0, 0]
        for invalid in [[], rows[:1], rows, [rows[0]] * 2]:
            with self.assertRaises(ValueError):
                paired.compare(invalid, "a", "b")

    def test_pairing_runs_with_repeated_documents(self):
        import paired
        a = [{"swift": [1, 1]}, {"swift": [2, 0]}, {"swift": [1, 1]}]
        b = [{"swift": [1, 0]}, {"swift": [2, 1]}, {"swift": [1, 0]}]
        rows = paired.pair_runs(a, b, "swift", "swift")
        samples = [dict(doc=doc, gold=[{}] * size) for doc, size in [(0, 1), (1, 2), (0, 1)]]
        grouped = paired.group_by_file(rows, samples, "current", "previous", "doc")
        self.assertEqual(grouped, [{"current": [2, 2], "previous": [2, 0]},
                                   {"current": [2, 0], "previous": [2, 1]}])
        for invalid in [b[:-1], b + b, b[1:] + b[:1]]:
            with self.assertRaises(ValueError):
                paired.pair_runs(a, invalid, "swift", "swift")

    def test_swift_training_and_reloaded_model(self):
        import subprocess
        root = Path(__file__).resolve().parent.parent
        subprocess.run(["swift", "build", "--product", "thai-benchmark"], cwd=root, check=True)
        folder = subprocess.check_output(["swift", "build", "--show-bin-path"],
                                         cwd=root, text=True).strip()
        binary = Path(folder) / "thai-benchmark"
        examples = [
            (["เขา", "นั่ง", "ตาก", "ลม", "อยู่"], "ตาก"),
            (["เธอ", "มี", "ตา", "กลม", "โต"], "กลม"),
        ]
        with TemporaryDirectory() as directory:
            d = Path(directory)
            terms = sorted({word for words, _ in examples for word in words})
            (d / "terms").write_text(json.dumps([
                dict(spelling=word, tags=["unknown"], variants=[]) for word in terms]))
            with (d / "train").open("w") as out:
                for words, _ in examples * 10:
                    print(json.dumps(words), file=out)
            with (d / "queries").open("w") as out:
                for words, key in examples:
                    text = "".join(words)
                    start = text.index(key)  # These fixtures contain only BMP characters.
                    token = dict(start=start, end=start + len(key), key=key, lemma=key, pos="")
                    print(json.dumps(dict(text=text, gold=[token], others={})), file=out)
            subprocess.run([binary, "--train", "train", "model"], cwd=d, check=True)
            command = [binary, "terms", "queries", "--model", "model", "--all"]
            output = subprocess.check_output(command + ["--by-row"], cwd=d, text=True)
            self.assertEqual([json.loads(row)["swift"] for row in output.splitlines()],
                             [[3, 3], [3, 3]])
            counts = json.loads(subprocess.check_output(command + ["--json"], cwd=d))
            self.assertEqual(counts["swift"]["first"], 6)
            self.assertEqual(counts["swift"]["candidates"], counts["dictionary"]["candidates"])

            (d / "counts").write_text("{}")
            (d / "other").write_text(json.dumps(["เธอ", "มี", "ตา", "กลม", "โต"]))
            train = [binary, "--train-adaptive", "train", "counts", "other", "counts", "adaptive"]
            subprocess.run(train, cwd=d, check=True)
            adaptive = [binary, "terms", "queries", "--adaptive", "adaptive", "--all", "--json"]
            result = json.loads(subprocess.check_output(adaptive, cwd=d))
            self.assertEqual(result["swift"]["first"], 6)
            self.assertEqual(result["swift"]["candidates"], counts["swift"]["candidates"])
            for option in ["--evidence", "--model"]:
                bad = subprocess.run(adaptive + [option, "unused"], cwd=d, capture_output=True)
                self.assertEqual(bad.returncode, 2)
            # Identical local context around the ambiguous span. Only the
            # distant prefix can select the appropriate boundary model.
            with (d / "queries").open("w") as out:
                for name, prefix, parts, key in [
                    ("train", "ก", ["ตาก", "ลม"], "ตาก"),
                    ("other", "ข", ["ตา", "กลม"], "กลม"),
                ]:
                    words = [prefix * 40, " " * 8] + parts
                    (d / name).write_text((json.dumps(words) + "\n") * 16)
                    text = "".join(words)
                    start = text.index(key)
                    token = dict(start=start, end=start + len(key), key=key, lemma=key, pos="")
                    print(json.dumps(dict(text=text, gold=[token], others={})), file=out)
            subprocess.run(train, cwd=d, check=True)
            result = json.loads(subprocess.check_output(adaptive, cwd=d))
            self.assertEqual(result["swift"]["first"], 6)
            (d / "other").write_text("[]")
            self.assertNotEqual(subprocess.run(train, cwd=d, capture_output=True).returncode, 0)
