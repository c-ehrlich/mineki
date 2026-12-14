import hashlib
import unittest

import morphemes
import transfer


class TransferTests(unittest.TestCase):
    def test_prefix_and_previous_inputs_are_excluded(self):
        choose = transfer.held_out({"แมว"}, prefix=1)
        rows = [" บ้าน ", "บ้าน", "แมว ", "รถ", "รถ"]
        self.assertEqual([choose(dict(id=i, text=text)) for i, text in enumerate(rows)],
                         [None, None, None, {}, {}])
        with self.assertRaises(ValueError):
            choose(dict(id=4, text="รถ"))

    def test_source_file_is_verified_by_position(self):
        digest = hashlib.sha256("ไทย".encode()).digest()
        files = [("novel_1", digest, None), ("article_1", digest, None)]
        choose = transfer.held_out(set(), files, prefix=0)
        self.assertEqual(choose(dict(id=0, text="ไทย")), {"book": "novel_1"})
        self.assertEqual(choose(dict(id=1, text="ไทย")), {"book": "article_1"})
        with self.assertRaises(ValueError):
            transfer.held_out(set(), files, prefix=0)(dict(id=0, text="จีน"))

    def test_license_filter_fails_closed_and_keeps_only_aligned_distinct_lines(self):
        rows = [
            dict(license="cc-by-nc-4.0", text="ไทย", tokens=["ไทย"]),
            dict(license="unknown", text="แมว", tokens=["แมว"]),
            dict(license="cc-by-sa-4.0", text="รถไฟ\nบ้าน\n123", tokens=["รถ", "ไฟ\nบ้าน", "\n123"]),
            dict(license="cc-by-sa-4.0", text=" รถไฟ ", tokens=[" ", "รถไฟ", " "]),
        ]
        self.assertEqual(list(morphemes.training_rows(rows, {"บ้าน"})), [["รถ", "ไฟ"]])
        bad = dict(license="cc-by-sa-4.0", text="รถไฟ", tokens=["รถ"])
        with self.assertRaises(ValueError):
            list(morphemes.training_rows([bad], set()))
