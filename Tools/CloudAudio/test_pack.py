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
                with self.assertRaisesRegex(ValueError, "Duplicate source: wcp-us"):
                    pack.build(folder / "repeat", english=folder, base=output / "index.sqlite")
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

    def test_thai_exports_paiboon_without_japanese(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            with sqlite3.connect(folder / "entries.db") as db:
                db.executescript("""
                    CREATE TABLE entries(id INTEGER PRIMARY KEY,expression,reading,source,file);
                    INSERT INTO entries VALUES(1,'แมว',NULL,'paiboon','media/cat.mp3'),
                                              (2,'猫',NULL,'jpod','skip.mp3');
                """)
            media = folder / "paiboon_files/media"
            media.mkdir(parents=True)
            (media / "cat.mp3").write_bytes(b"Thai cat")
            pack.build(folder / "data", thai=folder)
            with sqlite3.connect(folder / "data/index.sqlite") as db:
                rows = db.execute("SELECT language,expression,source FROM entries").fetchall()
                self.assertEqual(rows, [("th", "แมว", "paiboon")])

    def test_can_add_a_second_source_without_repacking_existing_clips(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            tsv = root / "source.tsv"
            tsv.write_text("word\treading\tfile\nHello\t\thello.mp3\n")
            (root / "hello.mp3").write_bytes(b"first clip")
            pack.build(root / "first", sources=[("en", "first", tsv)])
            (root / "hello.mp3").write_bytes(b"another clip")
            previous = root / "first/index.sqlite"
            pack.build(root / "second", base=previous, sources=[("en", "second", tsv)])
            with sqlite3.connect(root / "second/index.sqlite") as db:
                rows = db.execute("SELECT expression,source,clip FROM entries ORDER BY rowid")
                self.assertEqual(rows.fetchall(), [("hello", "first", 1), ("hello", "second", 2)])
                self.assertEqual(db.execute("SELECT count(*) FROM packs").fetchone(), (2,))
            with self.assertRaises(ValueError):
                pack.build(root / "invalid", base=previous, sources=[("en", "first", tsv)])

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
