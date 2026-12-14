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


def group_by_file(rows, samples, candidate, reference):
    """Aggregate midpoint counts by source file, checking row alignment."""
    groups = {}
    for counts, sample in zip_longest(rows, samples):
        if counts is None or sample is None:
            raise ValueError("row count mismatch")
        group = groups.setdefault(sample["book"], {key: [0, 0] for key in (candidate, reference)})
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
    parser.add_argument("--books", type=Path, help="source fiction JSONL for midpoint file grouping")
    args = parser.parse_args()
    with args.path.open() as data:
        rows = [json.loads(line) for line in data]
    if args.books:
        with args.books.open() as samples:
            rows = group_by_file(rows, map(json.loads, samples), args.candidate, args.reference)
        differences = [row[args.candidate][1] - row[args.reference][1] for row in rows]
        print("Source files won, tied, lost:", sum(d > 0 for d in differences),
              differences.count(0), sum(d < 0 for d in differences))
    delta, rate, low, high = compare(rows, args.candidate, args.reference)
    unit = "files" if args.books else "rows"
    print(f"{len(rows)} {unit}, {delta:+d} hits, {rate:+.3f} pp, approximate 95% interval [{low:+.3f}, {high:+.3f}]")
