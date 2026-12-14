import hashlib
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest

import audit
import novels


class AuditTests(unittest.TestCase):
    def test_overlap_types(self):
        for span, kind in [((2, 6), "same span"), ((2, 7), "longer"),
                           ((3, 5), "shorter"), ((3, 7), "crossing")]:
            self.assertEqual(audit.relation(2, 6, dict(start=span[0], end=span[1])), kind)
        self.assertEqual(audit.relation(2, 6, {}), "absent")
        with self.assertRaises(ValueError):
            audit.relation(2, 6, dict(start=0, end=4))

    def test_uses_original_utf16_range_and_distinguishes_missing_from_wrong(self):
        row = dict(text="📚รถไฟ", gold=[dict(start=2, end=4, key="รถ"), dict(start=4, end=6, key="ไฟ")])
        trace = [dict(gold=[2, 4], start=2, end=6, rank=2, indexed=True, reference=True, aligned=False),
                 dict(gold=[4, 6], start=2, end=6, indexed=False, reference=False)]
        votes = [{"รถไฟ": dict(whole=2, split=1)}, {"รถไฟ": dict(split=2)}]
        result = audit.summarize([row], [trace], votes)
        for name in ("loss via fallback", "loss longer", "loss at rank two", "missing key",
                     "opposite votes favoring error then gold"):
            self.assertEqual(result[name], 1)
        for traces in ([], [trace[:1]], [trace[::-1]], [trace, trace]):
            with self.assertRaises(ValueError):
                audit.summarize([row], traces)

    def test_control_budget_keeps_whole_rows(self):
        rows = [[" รถ", "ไฟ "], ["ไป"], ["มา"]]
        self.assertEqual(list(novels.prefix(rows, 4)), rows[:1])
        self.assertEqual(list(novels.prefix(rows, 5)), rows[:2])
        with self.assertRaises(ValueError):
            list(novels.prefix(rows, 9))

    def test_novel_sampling_excludes_known_text_and_whitespace_variants(self):
        # Both copies of ไป5 land in the first 80%. ไป4 also occurs in nonfiction.
        rows = [("novel_a", "ไป" + str(i), [1, 0, 1]) for i in range(10)]
        rows += [("article_b", "ไป 4", [1, 0, 1, 1]), rows[5]]
        result = []
        for bucket in range(8):
            for row in novels.sample(rows.copy(), {"ไป1"}, bucket):
                self.assertEqual(hashlib.sha256(row["text"].encode()).digest()[0] // 32, bucket)
                result.append(row["text"])
        self.assertEqual(len(result), len(set(result)))
        self.assertNotIn("ไป1", result)
        self.assertNotIn("ไป4", result)
        self.assertNotIn("ไป 4", result)
        self.assertEqual(set(result), {"ไป0", "ไป2", "ไป3", "ไป5", "ไป6", "ไป8"})

    def test_cli_agrees_with_report_and_rejects_unknown_engine(self):
        root = Path(__file__).resolve().parents[1]
        subprocess.run(["swift", "build", "--product", "thai-benchmark"], cwd=root, check=True)
        folder = subprocess.check_output(["swift", "build", "--show-bin-path"], cwd=root, text=True)
        bench = Path(folder.strip()) / "thai-benchmark"
        terms = [dict(spelling=s, tags=["unknown"], variants=[]) for s in ("รถไฟ", "รถ", "ไฟ")]
        words = [dict(start=a, end=b, key=w, lemma=w, pos="") for a, b, w in
                 [(2, 4, "รถ"), (4, 6, "ไฟ"), (7, 11, "รถไฟ")]]
        row = dict(text="📚รถไฟ รถไฟ", gold=words, others={"probe": [[2, 4], [4, 6]]})
        with TemporaryDirectory() as folder:
            args = [bench, Path(folder) / "terms.json", Path(folder) / "rows.jsonl"]
            args[1].write_text(json.dumps(terms))
            args[2].write_text(json.dumps(row))
            report = json.loads(subprocess.check_output([*args, "--json"]))
            trace = json.loads(subprocess.check_output([*args, "--audit", "probe"]))
            self.assertEqual(sum(d.get("rank") == 1 for d in trace), report["swift"]["first"])
            self.assertEqual(sum(d["reference"] for d in trace), report["probe + fallback"]["first"])
            self.assertEqual([d["aligned"] for d in trace], [True, True, False])
            self.assertTrue(trace[-1]["reference"])
            bad = subprocess.run([*args, "--audit", "missing"], capture_output=True)
            self.assertNotEqual(bad.returncode, 0)
            row["others"]["probe"] = [[4, 3]]
            args[2].write_text(json.dumps(row))
            malformed = subprocess.run([*args, "--audit", "probe"], capture_output=True)
            self.assertIn(b"invalidPredictions", malformed.stderr)
