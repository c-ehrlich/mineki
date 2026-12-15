"""Compile the offline build database into byte-addressable JSON for the Worker."""
import hashlib
from itertools import groupby
import json
from pathlib import Path
import sqlite3
import sys

from pack import PACK_SIZE
from verify import manifest

PAGE_COUNT = 4096


def page_number(key):
    return int.from_bytes(hashlib.sha256(key.encode()).digest()[:2], "big") % PAGE_COUNT


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode()


def compile_lookup(index, output):
    inventory = manifest(index)
    output.mkdir(parents=True, exist_ok=True)
    pages = [None] * PAGE_COUNT
    files = []
    data = bytearray()

    def flush():
        name = hashlib.sha256(data).hexdigest()
        (output / name).write_bytes(data)
        files.append(name)
        data.clear()

    with sqlite3.connect(index.resolve().as_uri() + "?mode=ro", uri=True) as db:
        packs = dict(db.execute("SELECT id,hash FROM packs"))
        sources = {}
        for lang, source in db.execute("""
                SELECT language,source FROM entries GROUP BY language,source ORDER BY min(rowid)"""):
            sources.setdefault(lang, []).append(source)
        # Sort once on the build machine. The first matching row per source wins.
        db.create_function("page_number", 1, page_number)
        rows = db.execute("""
            SELECT page_number(language || ':' || expression) AS page,
                   language || ':' || expression, source, reading, pack, start, size, digest
            FROM entries e JOIN clips c ON e.clip=c.id ORDER BY page, e.reading, e.rowid""")
        for number, group in groupby(rows, lambda row: row[0]):
            words = {}
            for _, key, source, reading, pack, start, size, digest in group:
                words.setdefault(key, []).append([source, reading, pack, start, size, digest.hex()])
            page = encode(words)
            if data and len(data) + len(page) > PACK_SIZE:
                flush()
            pages[number] = [len(files), len(data), len(page)]
            data.extend(page)
        if data:
            flush()
    catalog = dict(sources=sources, packs=packs, pages=pages, files=files)
    (output / "lookup.json").write_bytes(encode(catalog))
    return dict(**inventory, files=files)


if __name__ == "__main__":
    print(json.dumps(compile_lookup(Path(sys.argv[1]), Path(sys.argv[2]))))
