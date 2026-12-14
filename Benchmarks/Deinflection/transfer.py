"""Cross-text audit of Japanese dictionary lookup. See Transfer.md for the frozen protocol."""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path

from benchmark import unseen
from cc_texts import agreement, analyzer, labels, texts, tokens
from competition import WEIGHTS, development, evaluate, holdout, measure, wikipedia
from examples import examples
from prepare import CACHE, dictionary
from vocabulary import vocabulary


def grouped(rows):
    groups = {g: [] for g in WEIGHTS}
    for row in rows:
        groups[row[0]].append(row)
    return groups


def distinct(rows):
    targets = defaultdict(set)
    for group, term, wanted in rows:
        targets[group, term].update(wanted)
    return [(g, t, targets[g, t]) for g, t in sorted(targets)]


def collect(tagger, sources=None):
    works = {}
    sample = defaultdict(list)
    if sources is None:
        sources = texts()
    for name, text in sources:
        views = {"bare": [], "joined": []}
        for number, line in enumerate(text.splitlines()):
            words = list(tokens(tagger, line))
            for view, rows in views.items():
                for start, end, group, base in labels(line, words, view == "joined"):
                    row = (group, line[start:end], {base})
                    rows.append(row)
                    if view == "joined":
                        key = hashlib.sha256(f"{name}:{number}:{start}".encode()).digest()
                        sample[group].append((key, row, (group, line[start:start + 8], {base})))
        works[name] = views
    pairs = [pair for g in WEIGHTS for pair in sorted(sample[g])[:1000]]
    return works, [x[1] for x in pairs], [x[2] for x in pairs]


def prior_rows():
    wiki = wikipedia({}, exclude_previous=False)
    previous = [row for dataset in (development(), holdout({}), wiki, examples([]))
                for rows in dataset.values() for row in rows]
    index = dictionary()
    for _ in range(2):
        sample = vocabulary(index, previous)
        previous.extend(row for rows in sample.values() for row in rows)
    return previous, [row for rows in wiki.values() for row in rows]


def suites(works, previous, wiki, exact, windows):
    yield "wiki-published", [row for rows in wikipedia(development()).values() for row in rows]
    yield "wiki-full", wiki
    for view in ("bare", "joined"):
        pooled = []
        for name, views in works.items():
            rows = views[view]
            pooled.extend(rows)
            yield f"{view}-{name}", distinct(rows)
        forms = distinct(pooled)
        yield view, forms
        yield view + "-novel", unseen(forms, previous)
        yield view + "-occurrences", pooled
        yield view + "-without-books", distinct(row for name, views in works.items()
                                                if name != "books" for row in views[view])
    yield "sample-exact", exact
    yield "sample-window", windows


def answers(report, engine, method="ranked"):
    # A spelling always receives the same answer, independent of its group.
    return {mode: {row["term"]: row["found"] for g in WEIGHTS for row in results[engine][g]["rows"]}
            for mode, results in report[method].items()}


def metrics(rows, ordered):
    # The input lists already include prefix scanning and deduplication.
    stats = {}
    by_group = grouped(rows)
    for g, items in by_group.items():
        if items:
            group = measure(items, ordered, False)
            del group["rows"]
            stats[g] = group
    if len(stats) == len(WEIGHTS):
        stats["balanced"] = {m: sum(stats[g][m] * w for g, w in WEIGHTS.items())
                             for m in ("first", "hit", "mrr", "extras", "ambiguous")}
    stats["micro"] = sum(s["n"] * s["first"] for s in stats.values() if "n" in s) / len(rows)
    return stats


def score(rows, outputs):
    return {mode: {name: metrics(rows, answers[mode]) for name, answers in outputs.items()}
            for mode in ("whole", "prefix")}


def paired_first(rows, left, right):
    counts = {g: dict(wins=0, losses=0) for g in WEIGHTS}
    for g, term, wanted in rows:
        a = bool(left[term]) and left[term][0] in wanted
        b = bool(right[term]) and right[term][0] in wanted
        if a != b:
            counts[g]["wins" if a else "losses"] += 1
    return counts


def boundary_changes(exact, windows, prefix):
    if len(exact) != len(windows):
        raise ValueError("Unpaired inputs")
    counts = {g: Counter() for g in WEIGHTS}
    for (g, term, wanted), (other, window, labels) in zip(exact, windows):
        if g != other or labels != wanted or not window.startswith(term[:8]):
            raise ValueError("Unpaired labels or boundaries")
        before, after = prefix[term], prefix[window]
        if before and before[0] in wanted:
            if not after or after[0] not in wanted:
                counts[g]["lost"] += 1
                if wanted.intersection(after):
                    counts[g]["lost_but_present"] += 1
        elif after and after[0] in wanted:
            counts[g]["gained"] += 1
        counts[g]["truncated"] += len(term) > len(window)
    return counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--previous", type=Path, required=True, help="PR #15 Runner")
    args = parser.parse_args()
    tagger = analyzer()
    calibration = agreement(tagger)
    works, exact, windows = collect(tagger)
    previous, wiki = prior_rows()
    tests = dict(suites(works, previous, wiki, exact, windows))
    union = grouped(distinct(row for rows in tests.values() for row in rows))
    print("Label calibration", calibration, flush=True)
    print("Preparing union of inputs for all views. Only per-suite scores below are meaningful.")
    old = evaluate(union, "transfer", "japanese", args.previous)
    outputs = {"previous": answers(old, "swift")}
    del old
    current = evaluate(union, "transfer", "japanese")
    outputs.update({name: answers(current, name) for name in ("swift", "jiten", "yomitan")})
    outputs.update({name + "-simple": answers(current, name, "simple")
                    for name in ("swift", "jiten", "yomitan")})
    del current
    pairs = {}
    changes = boundary_changes(exact, windows, outputs["swift"]["prefix"])
    report = {}
    for name, rows in tests.items():
        report[name] = result = score(rows, outputs)
        pairs[name] = {mode: {engine: paired_first(rows, outputs["swift"][mode], outputs[engine][mode])
                              for engine in ("previous", "jiten", "yomitan")}
                       for mode in result}
        print(name, [len(items) for items in grouped(rows).values()])
        for mode, engines in result.items():
            print(mode, " ".join(f"{k} {s['balanced']['first']:.4%}" if "balanced" in s else f"{k} n/a"
                                 for k, s in engines.items() if not k.endswith("-simple")))
    path = CACHE / "transfer.json"
    audit = dict(calibration=calibration, suites=report, paired=pairs, boundary=changes)
    path.write_text(json.dumps(audit, indent=2) + "\n")
    print(path)


if __name__ == "__main__":
    main()
