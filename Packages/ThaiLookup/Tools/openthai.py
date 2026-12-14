"""Convert local OpenThai2.0 word spans and optional predictions for ThaiBenchmark."""
import argparse
import collections
import contextlib
import gzip
import json
from pathlib import Path


def convert(text, spans, offsets):
    last = 0
    for start, end in spans:
        if not last <= start < end <= len(text):
            raise ValueError("invalid or overlapping span")
        yield offsets[start], offsets[end], text[start:end]
        last = end


def prepare(folder, name, output, metadata=None):
    totals = collections.Counter()
    with contextlib.ExitStack() as stack:
        source = stack.enter_context((folder / "data" / f"{name}.jsonl").open())
        systems = {}
        for path in sorted((folder / "predictions").glob(f"*/{name}.words.jsonl.gz")):
            systems[path.parent.name] = stack.enter_context(gzip.open(path, "rt"))
        out = stack.enter_context(output.open("w"))
        for line in source:
            sample = json.loads(line)
            text = sample["text"]
            offsets = [0]
            for c in text:
                offsets.append(offsets[-1] + (2 if ord(c) > 0xffff else 1))
            gold = []
            for start, end, key in convert(text, sample["gold"], offsets):
                if any("ก" <= c <= "ฮ" for c in key):
                    gold.append(dict(start=start, end=end, key=key, lemma=key, pos=""))
            others = {}
            for engine, stream in systems.items():
                row = json.loads(stream.readline())
                if row["id"] != sample["id"]:
                    raise ValueError(f"misaligned prediction from {engine}")
                others[engine] = [[a, b] for a, b, _ in convert(text, row["words"], offsets)]
            extra = metadata(sample) if metadata else {}
            if gold and extra is not None:
                print(json.dumps(dict(text=text, gold=gold, others=others, **extra),
                                 ensure_ascii=False, separators=(",", ":")), file=out)
                totals["queries"] += len(gold)
                totals["sentences"] += 1
        if any(stream.readline() for stream in systems.values()):
            raise ValueError("unused predictions")
    print(name, len(systems), "prediction files", dict(totals))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("dataset", choices=["tud", "vistec", "orchidndd", "khm"])
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    prepare(args.folder, args.dataset, args.output,
            (lambda row: {"doc": row["doc"]}) if args.dataset == "khm" else None)
