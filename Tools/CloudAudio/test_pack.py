import hashlib
from pathlib import Path
import sqlite3
import tempfile
import unittest
from unittest.mock import patch

import pack


class PackTests(unittest.TestCase):
    def test_only_indexed_japanese_and_english_are_exported(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            with sqlite3.connect(folder / "entries.db") as db:
                db.executescript("""
                    CREATE TABLE entries(id INTEGER PRIMARY KEY,expression,reading,source,file);
                    INSERT INTO entries VALUES
                    (1,'が','が','jpod','1.mp3'),
                    (2,'我','が','jpod','1.mp3'),
                    (3,'ไทย',NULL,'paiboon','skip.mp3');
                """)
            (folder / "jpod_files").mkdir()
            (folder / "jpod_files/1.mp3").write_bytes(b"pronunciation")
            (folder / "sample.flac").touch()
            output = folder / "data"
            with patch.object(pack, "english_mp3", return_value=("hi", b"hello")):
                pack.build(output, folder, folder)
            with sqlite3.connect(output / "index.sqlite") as db:
                self.assertEqual(db.execute("SELECT count(*) FROM clips").fetchone()[0], 2)
                rows = db.execute("""
                    SELECT expression,hash,start,size,digest FROM entries
                    JOIN clips ON entries.clip=clips.id JOIN packs ON clips.pack=packs.id
                    ORDER BY entries.rowid
                """).fetchall()
                self.assertEqual([row[0] for row in rows], ["が", "我", "hi"])
                for word, filename, start, size, digest in rows:
                    data = (output / filename).read_bytes()
                    self.assertEqual(hashlib.sha256(data).hexdigest(), filename)
                    clip = data[start:start + size]
                    self.assertEqual(clip, b"hello" if word == "hi" else b"pronunciation")
                    self.assertEqual(hashlib.sha256(clip).digest(), digest)

    def test_outside_collection_is_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            with sqlite3.connect(folder / "entries.db") as db:
                db.executescript("""
                    CREATE TABLE entries(id INTEGER PRIMARY KEY,expression,reading,source,file);
                    INSERT INTO entries VALUES(1,'雨',NULL,'jpod','../unrelated.mp3');
                """)
            with self.assertRaises(ValueError):
                pack.build(folder / "data", folder)


if __name__ == "__main__":
    unittest.main()
