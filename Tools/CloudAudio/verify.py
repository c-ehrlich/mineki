"""Check the private index and generate a pack inventory for publication."""
from pathlib import Path
import json
import sqlite3
import sys


def manifest(index):
    with sqlite3.connect(index.resolve().as_uri() + "?mode=ro", uri=True) as db:
        if db.execute("PRAGMA quick_check").fetchone() != ("ok",):
            raise ValueError("Damaged SQLite index")
        if db.execute("PRAGMA user_version").fetchone() != (1,):
            raise ValueError("Unrecognized index version")
        if db.execute("""SELECT 1 FROM entries e LEFT JOIN clips c ON e.clip=c.id
                        LEFT JOIN packs p ON c.pack=p.id
                        WHERE p.hash IS NULL OR c.start<0 OR c.size NOT BETWEEN 1 AND 4194304
                        OR length(c.digest)!=32 OR e.language NOT IN ('th','ja','en') LIMIT 1""").fetchone():
            raise ValueError("Incomplete or invalid pronunciation")
        packs = dict(db.execute("""SELECT hash,max(start+size) FROM packs
                                   JOIN clips ON packs.id=clips.pack GROUP BY packs.id"""))
        languages = dict(db.execute("SELECT language,count(*) FROM entries GROUP BY language"))
        if not packs or not languages:
            raise ValueError("Empty index")
        return dict(packs=packs, languages=languages)


if __name__ == "__main__":
    print(json.dumps(manifest(Path(sys.argv[1]))))
