"""Synthetic data only. Run from this directory with python3 -m unittest."""
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
import zipfile

from prepare import corpus, lexicon, prepare


class PrepareTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.folder = Path(directory.name)
        self.archive = self.folder / "synthetic.zip"
        self.data = self.folder / "input"
        with zipfile.ZipFile(self.archive, "w") as z:
            z.writestr("term_bank_1.json", json.dumps([
                ["ไหม", "", "ptcl", "", 0, ["question"], 0, ""],
                ["มั้ย", "", "non-lemma", "", 0, [["ไหม", ["alt-of"]]], 0, ""],
                ["โรง", "", "non-lemma", "", 0, [["โรงเรียน", ["classifier"]]], 0, ""],
                ["ความรัก", "", "non-lemma", "", 0, [["รัก", ["abstract-noun"]]], 0, ""],
                ["เด็ก", "", "non-lemma", "", 0, [["absent", ["alternative"]]], 0, ""],
            ]))
            z.writestr("term_bank_2.json", json.dumps([
                ["โรงเรียน", "", "n", "", 0, [{"type":"structured-content","content":"school"}], 0, ""],
                ["รัก", "", "v", "", 0, ["love"], 0, ""],
                ["ไหม", "", "n", "", 0, ["silk"], 0, ""],
            ]))

    def test_tags_and_variant_whitelist(self):
        entries = lexicon(self.archive)
        self.assertEqual(entries["ไหม"]["tags"], ["ptcl", "n"])
        self.assertEqual(entries["มั้ย"]["variants"], ["ไหม"])
        self.assertEqual(entries["โรงเรียน"]["tags"], ["n"])
        for key in ("โรง", "ความรัก", "เด็ก"):
            self.assertEqual(entries[key]["variants"], [])

    def test_social_offsets_after_astral_text(self):
        self.data.write_text("📚| |โรงเรียน|ไหม\n123\n")
        prepare(SimpleNamespace(archive=self.archive, output=self.folder, corpus=self.data,
                                split="social", compare=False))
        row = json.loads((self.folder / "social.jsonl").read_text())
        self.assertEqual(row["text"], "📚 โรงเรียนไหม")
        self.assertEqual([(w["start"], w["end"]) for w in row["gold"]], [(3, 11), (11, 14)])

    def test_split_keeps_documents_together(self):
        self.data.write_text("\n\n".join(
            f"# sent_id = n0100{doc:03d}{idx:02d}\n# text = {doc}.{idx}\n1\t{doc}.{idx}\t_\tNUM"
            for doc in range(100) for idx in range(2)))
        groups = [{text.partition(".")[0] for text, _ in corpus(self.data, split)}
                  for split in ["dev", "test"]]
        self.assertTrue(all(groups))
        self.assertEqual(len(groups[0] | groups[1]), 100)
        self.assertFalse(groups[0] & groups[1])

    def test_bad_alignment_aborts(self):
        self.data.write_text("# sent_id = n00001\n# text = แมว\n1\tหมา\tหมา\tNOUN")
        with self.assertRaisesRegex(ValueError, "unaligned"):
            for split in ["dev", "test"]:
                prepare(SimpleNamespace(archive=self.archive, output=self.folder, corpus=self.data,
                                        split=split, compare=False))


if __name__ == "__main__":
    unittest.main()
