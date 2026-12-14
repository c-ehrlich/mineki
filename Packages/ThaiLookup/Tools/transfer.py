"""Prepare local held-out portions of the OpenThai BEST and ORCHID development sets."""
import argparse
import hashlib
import json
from pathlib import Path
import random

import evidence
import fiction
import openthai


CHECKSUMS = {
    "bestdev": "ee96e1697c36d1ae84a99a424077e404f284f9fe7b04b5958b912d61cf79cd7a",
    "orchiddev": "114c338304f29cc2df41ea094304f7bd32df6a217c074950d0cffe20e443f473",
}


def best_files(path):
    # Match the middle tenth of the same seeded shuffle as the fiction audit.
    source = [(name, hashlib.sha256(text.encode()).digest(), None)
              for name, text, _ in fiction.source_rows(path)]
    random.Random(112).shuffle(source)
    return source[int(0.8 * len(source)):int(0.9 * len(source))]


def held_out(previous, files=None, prefix=800):
    development = set()
    next_id = 0

    def select(sample):
        nonlocal next_id
        if sample["id"] != next_id:
            raise ValueError("expected consecutive row ids")
        next_id += 1
        text = sample["text"].strip()
        if sample["id"] < prefix:
            development.add(text)
            return None
        if text in previous or text in development:
            return None
        if files is None:
            return {}
        name = fiction.identify(files, {"src_id": sample["id"], "text": sample["text"]})
        return {"book": name}

    return select


def prepare(folder, output, parquet, training, earlier):
    previous = set()
    for path in training:
        with path.open() as data:
            previous.update("".join(words).strip() for words in evidence.segmented(data))
    for path in earlier:
        with path.open() as data:
            previous.update(json.loads(line)["text"].strip() for line in data)
    output.mkdir(parents=True, exist_ok=True)
    for name, digest in CHECKSUMS.items():
        path = folder / "data" / f"{name}.jsonl"
        if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError(f"unexpected revision of {path}")
        files = best_files(parquet) if name == "bestdev" else None
        openthai.prepare(folder, name, output / f"{name}.jsonl", held_out(previous, files))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("parquet", type=Path)
    parser.add_argument("--training", type=Path, nargs="+", required=True)
    parser.add_argument("--earlier", type=Path, nargs="+", required=True)
    args = parser.parse_args()
    prepare(args.folder, args.output, args.parquet, args.training, args.earlier)
