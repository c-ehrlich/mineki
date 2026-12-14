"""Rank Japanese text windows. See Windows.md for the development and release checks."""
import argparse
import json
from pathlib import Path

from cc_texts import AOZORA, analyzer, aozora_texts
from competition import WEIGHTS, evaluate
from prepare import CACHE, corpus
from transfer import answers, collect, distinct, grouped, metrics, paired_first


def annotated_windows(path):
    """Use GSD offsets and conventional UD predicate plus AUX/SCONJ joining."""
    for sentence in path.read_text().strip().split("\n\n"):
        tokens = [line.split("\t") for line in sentence.splitlines() if line[:1].isdigit()]
        text = "".join(t[1] for t in tokens)
        offset = 0
        for i, t in enumerate(tokens):
            term = t[1]
            window = text[offset:offset + 8]
            offset += len(term)
            base = t[9].split("UnidicInfo=")[1].split("|")[0].split(",")[3]
            if t[3] == "NOUN" and t[4].startswith("名詞-普通名詞") and term == base:
                yield "nouns", window, {base}
            elif t[3] in ("VERB", "ADJ") and t[4].startswith(("動詞-", "形容詞-")):
                for following in tokens[i + 1:]:
                    if following[3] == "AUX" or (
                            following[3] == "SCONJ" and following[1] in ("て", "で", "ば")):
                        term += following[1]
                    else:
                        break
                yield "plain" if term == base else "changed", window, {base}


def validate_sources(sources):
    seen = {digest for _, digest in AOZORA.values()}
    if not sources:
        raise ValueError("The fresh text manifest is empty")
    for name, (_, digest) in sources.items():
        if name in AOZORA or name == "scp" or digest in seen:
            raise ValueError(f"Repeated development name or duplicate text in manifest: {name}")
        seen.add(digest)


def improves(old, new):
    return (new["balanced"]["first"] > old["balanced"]["first"]
            and new["balanced"]["mrr"] >= old["balanced"]["mrr"]
            and all(new[g]["first"] >= old[g]["first"] for g in WEIGHTS))


def run(suites):
    union = grouped(distinct(row for rows in suites.values() for row in rows))
    report = evaluate(union, "windows", "japanese", windows=True)
    result = {}
    for engine in ("swift", "jiten", "yomitan"):
        ordered = answers(report, engine)
        for name, rows in suites.items():
            old, new = ordered["prefix"], ordered["window"]
            stats = {mode: metrics(rows, ordered[mode]) for mode in ("prefix", "window")}
            stats["paired"] = paired_first(rows, new, old)
            result.setdefault(name, {})[engine] = stats
            print(name, engine, *(f"{stats[m]['balanced']['first']:.4%}" for m in ("prefix", "window")),
                  stats["paired"])
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fresh", type=Path, help="pinned Aozora manifest for another set of texts")
    parser.add_argument("--check", action="store_true", help="require improvement on development and fresh works")
    args = parser.parse_args()
    if args.check and not args.fresh:
        parser.error("--check requires --fresh MANIFEST. Omit both while tuning.")
    tagger = analyzer()
    _, exact, development = collect(tagger)
    suites = {"development": development, "exact": exact, "gsd": list(annotated_windows(corpus("test")))}
    if args.fresh:
        sources = json.loads(args.fresh.read_text())
        validate_sources(sources)
        works = list(aozora_texts(sources))
        _, _, fresh = collect(tagger, works)
        seen = {t for _, t, _ in development}
        suites["fresh"] = fresh
        suites["new-windows"] = [row for row in fresh if row[1] not in seen]
        # Sensitivity check only. A single long work can dominate the sample.
        if len(works) > 1:
            largest = max(works, key=lambda item: len(item[1]))
            _, _, smaller = collect(tagger, (item for item in works if item != largest))
            if all(grouped(smaller).values()):
                suites["without-largest"] = smaller
    for name, rows in suites.items():
        if not all(grouped(rows).values()):
            raise ValueError(f"Empty group in {name}")
    results = run(suites)
    output = CACHE / ("windows-audit.json" if args.fresh else "windows-dev.json")
    output.write_text(json.dumps(results, indent=2) + "\n")
    if args.check:
        for name in ("development", "fresh", "new-windows"):
            scores = results[name]["swift"]
            if not improves(scores["prefix"], scores["window"]):
                raise SystemExit(f"No consistent window improvement on {name}")


if __name__ == "__main__":
    main()
