"""Compare exact top-1 counts from thai-benchmark --by-row, clustered by row or source file."""
import argparse
import json
from itertools import zip_longest
import math
from pathlib import Path


def compare(rows, candidate, reference):
    if len(rows) < 2:
        raise ValueError("need at least two independent rows")
    pairs = []
    for row in rows:
        n, a = row[candidate]
        m, b = row[reference]
        if n != m or not 0 <= a <= n or not 0 <= b <= n:
            raise ValueError("inconsistent paired counts")
        pairs.append((n, a - b))
    total = sum(n for n, _ in pairs)
    if not total:
        raise ValueError("empty sample")
    delta = sum(d for _, d in pairs)
    rate = delta / total
    # Ratio-of-sums standard error. All taps in a post are one observation.
    residual = sum((d - rate * n) ** 2 for n, d in pairs)
    se = math.sqrt(residual * len(rows) / (len(rows) - 1)) / total
    return delta, 100 * rate, 100 * (rate - 1.96 * se), 100 * (rate + 1.96 * se)


def pair_runs(rows, other, candidate, reference):
    """Pair two --by-row outputs for the same inputs in the same order."""
    result = []
    for a, b in zip_longest(rows, other):
        if a is None or b is None or a[candidate][0] != b[reference][0]:
            raise ValueError("unaligned benchmark runs")
        result.append({"current": a[candidate], "previous": b[reference]})
    return result


def group_by_file(rows, samples, candidate, reference, field="book"):
    """Aggregate midpoint counts by source file, checking row alignment."""
    groups = {}
    for counts, sample in zip_longest(rows, samples):
        if counts is None or sample is None:
            raise ValueError("row count mismatch")
        group = groups.setdefault(sample[field], {key: [0, 0] for key in (candidate, reference)})
        for key in group:
            total, correct = counts[key]
            if total != len(sample["gold"]) or not 0 <= correct <= total:
                raise ValueError("expected matching midpoint counts")
            group[key][0] += total
            group[key][1] += correct
    return list(groups.values())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path)
    parser.add_argument("reference")
    parser.add_argument("--candidate", default="swift")
    parser.add_argument("--against", type=Path, help="reference --by-row output on the same inputs")
    grouping = parser.add_mutually_exclusive_group()
    grouping.add_argument("--books", type=Path, help="source fiction JSONL for midpoint file grouping")
    grouping.add_argument("--documents", type=Path, help="source khm JSONL for midpoint document grouping")
    args = parser.parse_args()
    with args.path.open() as data:
        rows = [json.loads(line) for line in data]
    if args.against:
        with args.against.open() as other:
            rows = pair_runs(rows, map(json.loads, other), args.candidate, args.reference)
            args.candidate, args.reference = "current", "previous"
    source = args.books or args.documents
    if source:
        with source.open() as samples:
            rows = group_by_file(rows, map(json.loads, samples), args.candidate, args.reference,
                                 "book" if args.books else "doc")
        differences = [row[args.candidate][1] - row[args.reference][1] for row in rows]
        print("Groups won, tied, lost:", sum(d > 0 for d in differences),
              differences.count(0), sum(d < 0 for d in differences))
    delta, rate, low, high = compare(rows, args.candidate, args.reference)
    unit = "files" if args.books else "documents" if args.documents else "rows"
    print(f"{len(rows)} {unit}, {delta:+d} hits, {rate:+.3f} pp, approximate 95% interval [{low:+.3f}, {high:+.3f}]")
