"""Decompose midpoint disagreements in a local thai-benchmark --audit trace."""
import argparse
from collections import Counter
from itertools import zip_longest
import json
from pathlib import Path


def relation(start, end, hit):
    if "start" not in hit:
        return "absent"
    left, right = hit["start"], hit["end"]
    if not 0 <= left <= (start + end) // 2 < right:
        raise ValueError("first choice misses tap")
    if (left, right) == (start, end):
        return "same span"
    if left <= start and right >= end:
        return "longer"
    if start <= left and end >= right:
        return "shorter"
    return "crossing"


def preference(evidence, key):
    counts = evidence.get(key, {})
    delta = counts.get("whole", 0) - counts.get("split", 0)
    return (delta > 0) - (delta < 0)


def summarize(rows, traces, training=None):
    counts = Counter()
    for row, trace in zip_longest(rows, traces):
        if row is None or trace is None or len(row["gold"]) != len(trace):
            raise ValueError("unaligned trace")
        raw = row["text"].encode("utf-16-le")
        for word, hit in zip(row["gold"], trace):
            start, end = word["start"], word["end"]
            if hit["gold"] != [start, end]:
                raise ValueError("unaligned gold offsets")
            rank = hit.get("rank")
            counts["total"] += 1
            counts["indexed"] += hit["indexed"]
            counts["top three"] += rank is not None and rank <= 3
            if rank == 1:
                counts["both correct" if hit["reference"] else "Swift only"] += 1
            elif not hit["reference"]:
                counts["both missed indexed" if hit["indexed"] else "missing key"] += 1
            else:
                counts["reference only"] += 1
                counts["loss via fallback"] += not hit["aligned"]
                counts["loss at rank two"] += rank == 2
                kind = relation(start, end, hit)
                counts["loss " + kind] += 1
                if training and kind in ("longer", "shorter"):
                    key = word["key"]
                    if kind == "longer":
                        key = raw[2 * hit["start"]:2 * hit["end"]].decode("utf-16-le")
                    # Compare both corpora on the longer of the two spellings.
                    sign = 1 if kind == "longer" else -1
                    a, b = (preference(source, key) for source in training)
                    counts["first favors error"] += a == sign
                    counts["second favors gold"] += b == -sign
                    counts["opposite votes favoring error then gold"] += a == sign and b == -sign
    return dict(counts)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sample", type=Path)
    parser.add_argument("trace", type=Path)
    parser.add_argument("--evidence", type=Path, nargs=2, help="compare whole vs split counts")
    args = parser.parse_args()
    training = [json.loads(path.read_text()) for path in args.evidence] if args.evidence else None
    with args.sample.open() as rows, args.trace.open() as traces:
        print(json.dumps(summarize(map(json.loads, rows), map(json.loads, traces), training),
                         indent=2, sort_keys=True))
