"""Build a private pronunciation catalog from installed sources or MP3 manifests."""
import argparse
import csv
import hashlib
import re
import shutil
import sqlite3
import subprocess
import unicodedata
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

JAPANESE = ("nhk16", "shinmeikai8", "jpod", "taas", "forvo", "forvo_ext", "forvo_ext2")
PACK_SIZE = 32 * 1024 * 1024
SCHEMA = """
CREATE TABLE packs(id INTEGER PRIMARY KEY, hash TEXT NOT NULL);
CREATE TABLE clips(id INTEGER PRIMARY KEY, pack INTEGER, start INTEGER, size INTEGER, digest BLOB);
CREATE TABLE entries(language TEXT, expression TEXT, reading TEXT, source TEXT, clip INTEGER);
CREATE INDEX lookup ON entries(language,expression,source,reading);
PRAGMA user_version=1;
"""


def normalize(text):
    return unicodedata.normalize("NFC", text) if text else None


class Catalog:
    def __init__(self, db, output):
        self.db = db
        self.output = output
        self.data = bytearray()
        self.pack = db.execute("SELECT coalesce(max(id),0)+1 FROM packs").fetchone()[0]

    def flush(self):
        if not self.data:
            return
        name = hashlib.sha256(self.data).hexdigest()
        (self.output / name).write_bytes(self.data)
        self.db.execute("INSERT INTO packs VALUES (?,?)", (self.pack, name))
        self.pack += 1
        self.data.clear()

    def add(self, data):
        if not 0 < len(data) <= 4 * 1024 * 1024:
            raise ValueError("Empty or oversized pronunciation")
        if len(self.data) + len(data) > PACK_SIZE:
            self.flush()
        row = self.db.execute("INSERT INTO clips(pack,start,size,digest) VALUES (?,?,?,?)",
                              (self.pack, len(self.data), len(data), hashlib.sha256(data).digest()))
        self.data.extend(data)
        return row.lastrowid

    def check_source(self, language, name):
        if language not in ("th", "ja", "en") or not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", name):
            raise ValueError("Expected th, ja or en and a simple source ID")
        if self.db.execute("SELECT 1 FROM entries WHERE language=? AND source=? LIMIT 1",
                           (language, name)).fetchone():
            raise ValueError("Duplicate source: " + name)

    def recordings(self, language, name, folder, rows):
        self.check_source(language, name)
        folder = folder.resolve()
        clips = {}
        for term, reading, filename in rows:
            if not term or not term.strip() or not filename or Path(filename).is_absolute():
                raise ValueError("Expected a word and relative filename in " + name)
            key = normalize(filename)
            if key not in clips:
                path = (folder / filename).resolve()
                if folder not in path.parents or path.suffix.lower() != ".mp3":
                    raise ValueError("Expected an MP3 under " + str(folder))
                clips[key] = self.add(path.read_bytes())
            if language == "en":
                term, reading = term.lower(), None
            self.db.execute("INSERT INTO entries VALUES (?,?,?,?,?)",
                            (language, normalize(term), normalize(reading), name, clips[key]))
        print(name, len(clips), flush=True)

    def installed(self, language, names, directory):
        uri = (directory / "entries.db").resolve().as_uri() + "?mode=ro"
        with sqlite3.connect(uri, uri=True) as source:
            for name in names:
                rows = source.execute(
                    "SELECT expression,reading,file FROM entries WHERE source=? ORDER BY id", (name,))
                self.recordings(language, name, directory / (name + "_files"), rows)

    def manifest(self, language, name, path):
        with path.open(encoding="utf-8-sig", newline="") as stream:
            rows = csv.reader(stream, delimiter="\t")
            if next(rows, None) != ["word", "reading", "file"]:
                raise ValueError("Expected TSV columns: word, reading, file")
            self.recordings(language, name, path.parent, rows)

    def english(self, directory):
        self.check_source("en", "wcp-us")
        files = sorted(directory.glob("*.flac"))
        if not files:
            raise ValueError("Expected the eng-wcp-us FLAC folder")
        with ThreadPoolExecutor(max_workers=4) as pool:
            for word, data in pool.map(english_mp3, files):
                self.db.execute("INSERT INTO entries VALUES ('en',?,NULL,'wcp-us',?)",
                                (word, self.add(data)))


def english_mp3(path):
    # Use the word tag, since filenames can include disambiguators. Retain attribution.
    term = subprocess.check_output([
        "ffprobe", "-v", "error", "-show_entries", "format_tags=SWAC_TEXT",
        "-of", "default=noprint_wrappers=1:nokey=1", str(path)
    ]).decode().strip()
    if not term:
        raise ValueError("Missing SWAC_TEXT in " + str(path))
    data = subprocess.check_output([
        "ffmpeg", "-v", "error", "-xerror", "-nostdin", "-i", str(path), "-map", "0:a:0",
        "-map_metadata", "0", "-codec:a", "libmp3lame", "-q:a", "4", "-f", "mp3", "-"
    ])
    return normalize(term.lower()), data


def build(output, japanese=None, english=None, base=None, sources=(), thai=None):
    output.mkdir(parents=True, exist_ok=True)
    final = output / "index.sqlite"
    pending = output / "index.tmp"
    if final.exists() or pending.exists():
        raise ValueError("Use a fresh output directory")
    if base:
        shutil.copyfile(base, pending)
    with sqlite3.connect(pending) as db:
        if not base:
            db.executescript(SCHEMA)
        catalog = Catalog(db, output)
        if thai:
            catalog.installed("th", ("paiboon",), thai)
        if japanese:
            catalog.installed("ja", JAPANESE, japanese)
        if english:
            catalog.english(english)
        for language, name, manifest in sources:
            catalog.manifest(language, name, Path(manifest))
        catalog.flush()
        counts = db.execute("SELECT language,count(*) FROM entries GROUP BY language").fetchall()
        if not counts:
            raise ValueError("No entries found")
        print(counts)
    db.close()
    pending.rename(final)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--thai", type=Path, help="Add-on user_files with Paiboon ThaiDict")
    parser.add_argument("--japanese", type=Path, help="Add-on user_files directory")
    parser.add_argument("--english", type=Path, help="eng-wcp-us flac directory")
    parser.add_argument("--base", type=Path, help="Existing index to extend (keep its packs)")
    parser.add_argument("--source", nargs=3, action="append", default=[],
                        metavar=("LANG", "ID", "TSV"), help="Additional MP3 source, repeatable")
    args = parser.parse_args()
    build(args.output, args.japanese, args.english, args.base, args.source, args.thai)
