"""Check the portable ranker against the original PUD development experiment."""
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

from prepare import prepare

ROOT = Path(__file__).resolve().parent.parent


def verify(path, expected):
    if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
        raise SystemExit(f"Unexpected input revision for {path}. See README for pinned files.")


def check(row):
    if row["total"] != 17131 or row["indexed"] != 15857:
        raise SystemExit("Development query set or lexicon changed")
    for field, minimum in [("first", 14216), ("three", 15849), ("five", 15857)]:
        if row[field] < minimum:
            raise SystemExit(f"{field} regressed: {row[field]} < {minimum}")
    if row["falseOOV"] > 1058:
        raise SystemExit("More missing targets produced suggestions")
    print("Development checks passed", row)


if __name__ == "__main__":
    from argparse import ArgumentParser
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("corpus", type=Path)
    args = parser.parse_args()
    verify(args.archive, "871902075e46268d8ca90b2250376aa15a6fd6b160b45b91fdeb22ab1c5bacc6")
    verify(args.corpus, "0eeeaf5cf4352df2fe0b7f114e29d5ab5c1f54476faf64e99313de14d588a31b")
    with tempfile.TemporaryDirectory() as folder:
        args.output = Path(folder)
        args.split = "dev"
        args.compare = False
        prepare(args)
        result = subprocess.check_output([
            "swift", "run", "-c", "release", "thai-benchmark", args.output / "terms.json",
            args.output / "dev.jsonl", "--json"
        ], cwd=ROOT)
        check(json.loads(result)["swift"])
