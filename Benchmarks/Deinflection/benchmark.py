"""Score dictionary candidates on one or more independent suites."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import subprocess

from prepare import CACHE, ROOT, baseline, corpus, dictionary, pud


def read_tsv(path):
    for line in path.read_text().splitlines():
        group, term, lemmas = line.split("\t")
        wanted = set(lemmas.split(","))
        if not term or "" in wanted:
            raise ValueError(f"Empty input or label in {path}")
        yield group, term, wanted


def extract(paths):
    rows = defaultdict(set)
    for path in paths:
        for sentence in path.read_text().strip().split("\n\n"):
            tokens = [line.split("\t") for line in sentence.splitlines() if not line.startswith("#")]
            for i, token in enumerate(tokens):
                if token[3] not in ("VERB", "ADJ") or not token[4].startswith(("動詞-", "形容詞-")):
                    continue
                lemma = token[9].split("UnidicInfo=")[1].split("|")[0].split(",")[3]
                term = token[1]
                for following in tokens[i + 1:]:
                    if following[3] == "AUX" or (
                        following[3] == "SCONJ" and following[1] in ("て", "で", "ば")
                    ):
                        term += following[1]
                    else:
                        break
                if term != lemma:
                    rows[token[3], term].add(lemma)
    return [(group, term, lemmas) for (group, term), lemmas in rows.items()]


def unseen(rows, development):
    seen = {word for _, term, wanted in development for word in wanted | {term}}
    return [row for row in rows if seen.isdisjoint(row[2] | {row[1]})]


def suites(validate, fresh=False):
    gold = list(read_tsv(ROOT / "gold.tsv"))
    checks = ("ambiguous", "control")
    dev = {
        "targeted": [row for row in gold if row[0] not in checks],
        "synthetic": list(read_tsv(ROOT / "paradigms.tsv")),
        "corpus": extract([corpus("test")]),
        **{name: [row for row in gold if row[0] == name] for name in checks},
    }
    if validate or fresh:
        rows = extract([corpus("dev"), corpus("train")])
        known = [r for suite in dev.values() for r in suite]
        if fresh:
            return {"pud": unseen(extract([pud()]), known + rows)}
        return {"validation": unseen(rows, known)}
    return dev


def prefixes(term):
    return [term[:k] for k in range(1, len(term) + 1)]


def lookup(term, forms, index):
    if [term, None] not in forms:
        raise ValueError(f"Missing identity for {term}")
    matches = set()
    for spelling, tag in forms:
        tags = index.get(spelling)
        if tags and ((spelling == term and tag is None) or tag in tags
                     or (tag == "adj-i" and "adj-ix" in tags)):
            matches.add(spelling)
    return matches


def score(rows, matches, scan, require_all, generated, index):
    details = []
    for group, term, wanted in rows:
        spans = prefixes(term) if scan else [term]
        found = set().union(*(matches[t] for t in spans))
        raw = set().union(*(generated[t] for t in spans))
        hit = wanted <= found if require_all else bool(wanted & found)
        produced = wanted <= raw if require_all else bool(wanted & raw)
        rejected = (wanted & raw) - found
        details.append(dict(group=group, term=term, expected=sorted(wanted),
                            hit=hit, extras=sorted(found - wanted), generated=produced,
                            missing=sorted(wanted - raw),
                            absent=sorted(w for w in rejected if w not in index),
                            wrong_pos=sorted(w for w in rejected if w in index)))
    return dict(hits=sum(d["hit"] for d in details),
                generated=sum(d["generated"] for d in details),
                extras=sum(len(d["extras"]) for d in details), rows=details)


def compare(data, engines, index, challenger="swift"):
    matches = {name: {term: lookup(term, forms, index) for term, forms in results.items()}
               for name, results in engines.items()}
    generated = {name: {term: {word for word, _ in forms} for term, forms in results.items()}
                 for name, results in engines.items()}
    passed = True
    report = {}
    print(f"suite       mode        n    Jiten hit/extra    {challenger.title()} hit/extra   Generated Jiten/runner")
    for name, rows in data.items():
        if not rows:
            raise ValueError(f"Empty suite: {name}")
        report[name] = {}
        for mode in ("whole", "prefix"):
            pair = {k: score(rows, v, mode == "prefix", name == "ambiguous", generated[k], index)
                    for k, v in matches.items()}
            a, b = pair["jiten"], pair[challenger]
            ok = b["hits"] >= a["hits"] and b["extras"] <= a["extras"]
            passed &= ok
            print(f"{name:11} {mode:6} {len(rows):6}    {a['hits']:5}/{a['extras']:<7}"
                  f"      {b['hits']:5}/{b['extras']:<7}"
                  f"      {a['generated']:5}/{b['generated']:<7}   {'PASS' if ok else 'FAIL'}")
            report[name][mode] = pair
    return passed, report


def require_generated(report, engine):
    for suite, modes in report.items():
        missing = sum(len(row["missing"]) for row in modes["whole"][engine]["rows"])
        if missing:
            raise SystemExit(f"{suite}: {missing} expected spellings missing from whole-span candidates")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--validate", action="store_true", help="replay the original GSD validation split")
    source.add_argument("--pud", action="store_true", help="score disjoint Japanese PUD rows")
    source.add_argument("--suite", type=Path, help="score a custom three-column TSV instead")
    parser.add_argument("--runner", type=Path, help="candidate executable instead of SwiftPM")
    parser.add_argument("--check", action="store_true", help="fail if any guard regresses")
    parser.add_argument("--require-generated", action="store_true",
                        help="require every listed spelling among raw whole-span candidates")
    args = parser.parse_args()
    data = {"custom": list(read_tsv(args.suite))} if args.suite else suites(args.validate, args.pud)
    if not all(data.values()):
        parser.error("Each suite must contain at least one row")
    CACHE.mkdir(exist_ok=True)
    terms = sorted({p for rows in data.values() for _, term, _ in rows for p in prefixes(term)})
    inputs = CACHE / "terms.txt"
    inputs.write_text("".join(term + "\n" for term in terms))
    index = dictionary()
    jiten = baseline(inputs)
    command = [args.runner.resolve()] if args.runner else [
        "swift", "run", "--package-path", ROOT / "Runner", "-c", "release"
    ]
    result = subprocess.run(command, input=inputs.read_bytes(), stdout=subprocess.PIPE, check=True)
    candidates = json.loads(result.stdout)
    if set(terms) != jiten.keys() or set(terms) != candidates.keys():
        raise ValueError("Engine output does not cover the input terms")
    name = "challenger" if args.runner else "swift"
    passed, report = compare(data, {"jiten": jiten, name: candidates}, index, name)
    split = "custom" if args.suite else ("validation" if args.validate else "development")
    if args.pud:
        split = "pud"
    output = CACHE / f"{split}.json"
    output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    if args.require_generated:
        require_generated(report, name)
    if args.check and not passed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
