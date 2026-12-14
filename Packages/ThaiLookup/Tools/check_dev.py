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


def check(row, every_offset=False):
    if every_offset:
        queries, indexed, first, three, missing_hits = 75349, 65712, 58291, 65688, 8187
    else:
        queries, indexed, first, three, missing_hits = 17131, 15857, 14244, 15851, 1058
    if row["total"] != queries or row["indexed"] != indexed:
        raise SystemExit("Development query set or lexicon changed")
    for field, minimum in [("first", first), ("three", three), ("five", indexed)]:
        if row[field] < minimum:
            raise SystemExit(f"{field} regressed: {row[field]} < {minimum}")
    if row["falseOOV"] > missing_hits:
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
        command = [
            "swift", "run", "-c", "release", "thai-benchmark", args.output / "terms.json",
            args.output / "dev.jsonl", "--json"
        ]
        for flags in [[], ["--all"]]:
            result = subprocess.check_output(command + flags, cwd=ROOT)
            check(json.loads(result)["swift"], every_offset=bool(flags))
