"""Prepare disjoint novel samples and size-matched nonfiction controls locally."""
import argparse
import hashlib
import json
from pathlib import Path
import random

import evidence
import fiction


def identity(text):
    return "".join(text.split())


def sample(rows, excluded, bucket):
    """Use novel lines from the unused first 80% of the original BEST shuffle."""
    random.Random(112).shuffle(rows)
    cut = int(0.8 * len(rows))
    seen = set(excluded)
    seen.update(identity(text) for i, (name, text, _) in enumerate(rows)
                if i >= cut or not name.startswith("novel_"))
    for name, text, starts in rows[:cut]:
        key = identity(text)
        if key in seen or hashlib.sha256(key.encode()).digest()[0] // 32 != bucket:
            continue
        seen.add(key)
        row = fiction.passage_row(text, starts)
        if row["gold"]:
            yield dict(row, book=name)


def prefix(rows, budget):
    used = 0
    for words in rows:
        used += len("".join(words).strip())
        yield words
        if used >= budget:
            return
    raise ValueError("not enough nonfiction to match the requested training size")


def controls(tud, nonfiction, output):
    with tud.open() as stream:
        budget = sum(len("".join(row).strip()) for row in evidence.segmented(stream))
    with nonfiction.open() as stream:
        rows = list(evidence.segmented(stream))
    for i in range(5):
        fiction.write_rows(output / f"control{i}.rows", prefix(rows[i::5], budget))


def predictions(rows):
    from openthai_latte_wordseg_lite import tokenize_batch

    for unit in ("minimal", "short", "long"):
        for i in range(0, len(rows), 64):
            batch = rows[i:i + 64]
            results = tokenize_batch([row["text"] for row in batch], unit=unit)
            if len(results) != len(batch):
                raise ValueError("missing predictions")
            for row, words in zip(batch, results):
                row["others"][unit] = fiction.align(row["text"], words)


def prepare(args):
    digest = hashlib.sha256(args.source.read_bytes()).hexdigest()
    if digest != "8fcc077d023b90cb389f2ffd9341b4fb87f56c34cd7cd540ca0b4deff28e71f1":
        raise ValueError("unexpected BEST revision")
    args.output.mkdir(parents=True, exist_ok=True)
    controls(args.tud, args.nonfiction, args.output)
    with args.passage.open() as data:
        excluded = {identity(json.loads(line)["text"]) for line in data}
    for path in [args.tud, *args.training]:
        with path.open() as data:
            excluded.update(identity("".join(row)) for row in evidence.segmented(data))
    rows = list(sample(list(fiction.source_rows(args.source)), excluded, args.bucket))
    if args.latte:
        predictions(rows)
    fiction.write_rows(args.output / f"novels{args.bucket}.jsonl", rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("source", "output", "tud", "nonfiction", "passage"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--training", nargs="+", type=Path, required=True)
    parser.add_argument("--bucket", type=int, choices=range(8), required=True)
    parser.add_argument("--latte", action="store_true")
    prepare(parser.parse_args())
