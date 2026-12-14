"""Compare three generators under the same ranking and dictionary policies."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import statistics
import subprocess
import tarfile

from benchmark import extract, lookup, prefixes, read_tsv, unseen
from prepare import CACHE, ROOT, baseline, corpus, dictionary, fetch, pud, yomitan

WEIGHTS = {"changed": .5, "plain": .25, "nouns": .25}
METRICS = ("hit", "first", "mrr", "extras", "ambiguous")


def development():
    paths = [corpus(s) for s in ("test", "dev", "train")] + [pud()]
    data = {"changed": extract(paths)}
    controls = {"plain": set(), "nouns": set()}
    for path in paths:
        for line in path.read_text().splitlines():
            if not line[:1].isdigit():
                continue
            t = line.split("\t")
            if t[3] == "NOUN" and t[4].startswith("名詞-普通名詞"):
                group = "nouns"
            elif t[3] in ("VERB", "ADJ") and t[4].startswith(("動詞-", "形容詞-")):
                group = "plain"
            else:
                continue
            if t[1] == t[9].split("UnidicInfo=")[1].split("|")[0].split(",")[3]:
                controls[group].add(t[1])
    for group, words in controls.items():
        data[group] = [(group, w, {w}) for w in sorted(words)]
    for name in ("gold", "paradigms", "conversation"):
        data[name] = list(read_tsv(ROOT / f"{name}.tsv"))
    return data


def holdout(dev):
    revision = "c6ae49d29eca4e1134c6676d682adf5ed6a25f5a"
    archive = fetch(
        f"https://codeload.github.com/ku-nlp/KWDLC/tar.gz/{revision}",
        CACHE / "kwdlc.tar.gz",
        "0aec50c1ae4e01258567cdd5edbc794e9885cd776603b05d7da5462dcda6b81f",
    )
    return knp_rows(archive, dev)


def wikipedia(dev, *, exclude_previous=True):
    revision = "3e1d28b2120fed7e8f6c30b9ad6e18906fc3a1e7"
    archive = fetch(
        f"https://codeload.github.com/ku-nlp/WikipediaAnnotatedCorpus/tar.gz/{revision}",
        CACHE / "wikipedia.tar.gz",
        "82633a5e6872d26fae0393ff6b8e08db0c5a1bee9052c8c43ac9bd8554fbf3f9",
    )
    if not exclude_previous:
        return knp_rows(archive, {})
    known = dict(dev)
    known.update({f"kwdlc-{k}": rows for k, rows in holdout({}).items()})
    return knp_rows(archive, known)


def knp_rows(archive, dev):
    groups = {name: defaultdict(set) for name in WEIGHTS}
    with tarfile.open(archive) as tar:
        for member in tar:
            if not member.name.endswith(".knp"):
                continue
            for line in tar.extractfile(member):
                f = line.decode().split()
                if len(f) < 11 or f[0] in ("*", "+", "@", "#"):
                    continue
                surface, lemma = f[0], f[2]
                if f[3] == "動詞" or (f[3] == "形容詞" and f[7].startswith("イ形容詞")):
                    group = "changed" if surface != lemma else "plain"
                elif f[3] == "名詞" and f[5] == "普通名詞" and surface == lemma:
                    group = "nouns"
                else:
                    continue
                groups[group][surface].add(lemma)
    known = [row for suite in dev.values() for row in suite]
    return {name: unseen([(name, t, ls) for t, ls in sorted(rows.items())], known)
            for name, rows in groups.items()}


def family(tag):
    for pos in ("v1", "v5", "vs", "adj-i"):
        if tag.startswith(pos):
            return pos
    return tag


def accepted(term, forms, index, flags, broad):
    if not broad and not flags:
        return lookup(term, forms, index)
    if [term, None] not in forms:
        raise ValueError(f"Missing identity for {term}")
    matches = set()
    for word, tag in forms:
        if word not in index:
            continue
        if tag is None:
            if word == term:
                matches.add(word)
            continue
        classes = {family(pos) for pos in index[word]}
        if flags:
            if any(flags.get(pos, 0) & tag for pos in classes):
                matches.add(word)
        elif family(tag) in classes:
            matches.add(word)
    return matches


def include_fragments(primary, fragments, index, broad):
    """Mirror native lookup before ranking. Every added form still passes through accepted()."""
    for term, extra in fragments.items():
        if not accepted(term, primary[term], index, None, broad):
            primary[term].extend(extra)


def measure(rows, ordered, scan):
    details = []
    for group, term, wanted in rows:
        spans = reversed(prefixes(term)) if scan else [term]
        found = list(dict.fromkeys(w for t in spans for w in ordered[t]))
        hit = next((i for i, w in enumerate(found, 1) if w in wanted), 0)
        others = len(set(found) - wanted)
        details.append(dict(group=group, term=term, expected=sorted(wanted), found=found,
                            hit=int(bool(hit)), first=int(hit == 1), mrr=1 / hit if hit else 0,
                            extras=others, ambiguous=int(others > 0)))
    means = {m: statistics.fmean(row[m] for row in details) for m in METRICS}
    return {"n": len(details), **means, "rows": details}


def summarize(data, ordered, scan):
    stats = {k: measure(rows, ordered, scan) for k, rows in data.items()}
    stats["balanced"] = {m: sum(w * stats[k][m] for k, w in WEIGHTS.items()) for m in METRICS}
    return stats


def rank(runner, matches, index, common):
    # Send only spelling, POS and priority. Each spelling is scored independently
    # of its source engine and of the evaluation labels.
    words = {t: sorted(set().union(*(engine[t] for engine in matches.values())))
             for t in next(iter(matches.values()))}
    payload = {term: [dict(spelling=w, tags=index[w], common=w in common) for w in choices]
               for term, choices in words.items()}
    ranked = json.loads(subprocess.check_output([runner, "--rank"], input=json.dumps(payload).encode()))
    if any(sorted(ranked[t]) != choices for t, choices in words.items()):
        raise ValueError("Ranker changed the available spellings")
    return ranked


def verify_lookup(runner, data, forms, index, common, ranked, raw=None):
    # Replay the public lookup API independently of the Python filter.
    # Include rejected spellings so a POS mismatch cannot go unnoticed.
    terms = sorted({t for rows in data.values() for _, t, _ in rows})
    keys = {w for candidates in forms.values() for w, _ in candidates}
    entries = {w: dict(spelling=w, tags=index[w], common=w in common) for w in keys if w in index}
    headwords = {k: v for k, v in raw.items() if k in keys} if raw else None
    batch = json.dumps(dict(terms=terms, entries=entries, headwords=headwords)).encode()
    modes = ["whole", "prefix"]
    command = [runner, "--lookup"]
    if "window" in ranked:
        command.append("--windows")
        modes.append("window")
    results = json.loads(subprocess.check_output(command, input=batch))
    for position, mode in enumerate(modes):
        for group in data:
            for row in ranked[mode]["swift"][group]["rows"]:
                if results[row["term"]][position] != row["found"]:
                    raise ValueError(f"Swift lookup differs from benchmark for {row['term']} ({mode})")


def passes(results):
    for mode in ("whole", "prefix"):
        best = results["ranked"][mode]["swift"]["balanced"]
        conversation = results["ranked"][mode]["swift"].get("conversation")
        if conversation and conversation["first"] < 1:
            return False
        for engine in ("jiten", "yomitan"):
            for ordering in results.values():
                reference = ordering[mode][engine]["balanced"]
                if any(best[k] < reference[k] for k in ("hit", "first", "mrr")):
                    return False
                if best["first"] == reference["first"] and best["mrr"] == reference["mrr"]:
                    return False
    return True


def paired(current, reference):
    """Return first-hit wins and losses against a previous run on identical rows."""
    if len(current) != len(reference):
        raise ValueError("Different row counts")
    wins = losses = 0
    for new, old in zip(current, reference):
        if any(new[k] != old[k] for k in ("group", "term", "expected")):
            raise ValueError("Reference labels or row order changed")
        wins += new["first"] > old["first"]
        losses += new["first"] < old["first"]
    return wins, losses


def compare_reference(report, reference):
    passed = True
    for mode in ("whole", "prefix"):
        new = report["ranked"][mode]["swift"]
        old = reference["ranked"][mode]["swift"]
        for group in WEIGHTS:
            rows = new[group]["rows"]
            wins, losses = paired(rows, old[group]["rows"])
            print(mode, group, len(rows), "rows, first hits", sum(row["first"] for row in rows),
                  "wins", wins, "losses", losses)
        for metric in ("first", "mrr", "hit"):
            delta = new["balanced"][metric] - old["balanced"][metric]
            print(mode, metric, f"{delta:+.6f}")
            if delta < 0:
                passed = False
    return passed


def window_matches(term, ordered, index, common):
    # Keep all spans until the ranker chooses a boundary.
    return [dict(span=p, entry=dict(spelling=w, tags=index[w], common=w in common))
            for p in reversed(prefixes(term)) for w in ordered[p]]


def rank_windows(runner, data, ordered, index, common):
    terms = sorted({t for rows in data.values() for _, t, _ in rows})
    payload = {t: window_matches(t, ordered, index, common) for t in terms}
    results = json.loads(subprocess.check_output([runner, "--rank-windows"], input=json.dumps(payload).encode()))
    for term, matches in payload.items():
        if sorted(results[term]) != sorted({m["entry"]["spelling"] for m in matches}):
            raise ValueError(f"Window ranking changed the spellings for {term}")
    return results


def compete(data, engines, flags, index, common, runner, broad, windows=False):
    matches = {name: {t: accepted(t, forms, index, flags if name == "yomitan" else None, broad)
                      for t, forms in forms_by_term.items()}
               for name, forms_by_term in engines.items()}
    ranking = rank(runner, matches, index, common)
    results = {}
    print("order    mode    engine        recall    top-1     MRR    extra   any extra")
    for method in ("simple", "ranked"):
        results[method] = modes = {"whole": {}, "prefix": {}}
        if windows and method == "ranked":
            modes["window"] = {}
        for name, by_term in matches.items():
            if method == "simple":
                ordered = {t: sorted(ws, key=lambda w: (w != t, w not in common, w))
                           for t, ws in by_term.items()}
            else:
                ordered = {t: [w for w in ranking[t] if w in ws] for t, ws in by_term.items()}
            for mode in modes:
                inputs = rank_windows(runner, data, ordered, index, common) if mode == "window" else ordered
                stats = summarize(data, inputs, mode == "prefix")
                modes[mode][name] = stats
                print(f"{method:8} {mode:7} {name:10} " +
                      " ".join(f"{stats['balanced'][m]:8.4f}" for m in METRICS))
    return results


def time_engines(runner, path, n, include_cache):
    commands = [
        ("jiten", lambda: baseline(path, timing=True)),
        ("yomitan", lambda: yomitan(path, timing=True)),
        ("swift", lambda: subprocess.check_output([runner, "--time"], input=path.read_text(), text=True))
    ]
    if include_cache:
        commands.append(("swift-cached", lambda: subprocess.check_output(
            [runner, "--time-cached"], input=path.read_text(), text=True)))
    for name, invoke in commands:
        samples = [list(map(int, s.split())) for s in invoke().splitlines() if s[:1].isdigit()]
        if (len(samples) != 16 or sum(size for _, _, size in samples[:9]) != n
                or {(count, size) for _, count, size in samples[9:]} != {(samples[-1][1], n)}
                or sum(count for _, count, _ in samples[:9]) != samples[-1][1]):
            raise ValueError(f"Unstable output for {name}")
        if name == "swift":
            uncached = [count for _, count, _ in samples]
        if name == "swift-cached" and uncached != [count for _, count, _ in samples]:
            raise ValueError("The cache changed the candidate counts")
        times = [ns / (1000 * size) for ns, count, size in samples]
        print(name, "µs/span, first visit", round(statistics.median(times[2:9]), 3),
              "repeat", round(statistics.median(times[9:]), 3),
              "forms/span", round(samples[-1][1] / n, 2), flush=True)


def coverage_audit(report, index, sources):
    ceiling = 0
    for group, weight in WEIGHTS.items():
        rows = report["ranked"]["whole"]["swift"][group]["rows"]
        missing = sum(not any(t in index for t in row["expected"]) for row in rows)
        ceiling += weight * (1 - missing / len(rows))
        first = defaultdict(int)
        for row in rows:
            if row["first"]:
                first[sources.get(row["found"][0], "jmdict")] += 1
        print(group, len(rows), "rows, missing", missing, "first hits by source", dict(first))
    nouns = report["ranked"]["whole"]["swift"]["nouns"]["rows"]
    wrong = sum(bool(row["found"]) and not row["first"] for row in nouns)
    empty = sum(not row["found"] for row in nouns)
    print("Whole noun wrong first", wrong, "empty", empty, "extras", sum(r["extras"] for r in nouns))
    print(f"Dictionary ceiling {ceiling:.4%}")
    return ceiling


def evaluate(data, split, lexicon, reference=None, broad=False, timing=False, *, windows=False):
    """Run all engines once for the union of requested spellings and their prefixes."""
    terms = sorted({p for rows in data.values() for _, t, _ in rows for p in prefixes(t)})
    path = CACHE / f"competition-{split}.txt"
    path.write_text("".join(t + "\n" for t in terms))
    runner = reference
    if not runner:
        project = ROOT / "Runner"
        build = ["swift", "build", "-c", "release", "--package-path", project]
        subprocess.run(build, check=True)
        runner = Path(subprocess.check_output(build + ["--show-bin-path"], text=True).strip()) / "Runner"
    if timing:
        time_engines(runner, path, len(terms), not reference)
        return None
    index = dictionary()
    common = set(json.loads((CACHE / "common.json").read_text()))
    yt = yomitan(path)
    swift = json.loads(subprocess.check_output([runner, "--with-fragments"], input=path.read_bytes()))
    # Earlier runners ignore the switch and return the original flat map.
    if isinstance(swift.get("primary"), dict):
        swift, fragments = swift["primary"], swift["fragments"]
    else:
        fragments = {}
    engines = {"jiten": baseline(path), "yomitan": yt["results"], "swift": swift}
    if any(forms.keys() != set(terms) for forms in engines.values()):
        raise ValueError("Missing terms")
    sources = {}
    raw = None
    if lexicon != "jmdict":
        from lexicon import reverse_glosses, japanese_dictionary, supplement
        japanese = japanese_dictionary()
        english = reverse_glosses() if lexicon == "combined" else {}
        keys = {word for engine in engines.values() for forms in engine.values() for word, _ in forms}
        keys.update(word for forms in fragments.values() for word, _ in forms)
        if not reference and not broad:
            raw = {}
        sources = supplement(keys, index, japanese, english, raw)
    include_fragments(swift, fragments, index, broad)
    report = compete(data, engines, yt["flags"], index, common, runner, broad, windows)
    if not broad:
        verify_lookup(runner, data, engines["swift"], index, common, report["ranked"], raw)
    # Only after ranking, check whether a missing target would have a
    # dictionary entry. These audit-only lookups cannot affect any results.
    if lexicon != "jmdict":
        targets = {w for rows in data.values() for _, _, labels in rows for w in labels}
        sources.update(supplement(targets, index, japanese, english))
    coverage_audit(report, index, sources)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    corpus_choice = parser.add_mutually_exclusive_group()
    corpus_choice.add_argument("--holdout", action="store_true", help="replay KWDLC")
    corpus_choice.add_argument("--wikipedia", action="store_true", help="exclude both prior suites")
    corpus_choice.add_argument("--examples", action="store_true", help="disjoint dictionary examples")
    corpus_choice.add_argument("--vocabulary", type=int, choices=(1, 2), nargs="?", const=1,
                               help="disjoint forward morphology sample (default 1)")
    parser.add_argument("--lexicon", default="jmdict", choices=("jmdict", "japanese", "combined"),
                        help="optional additional dictionary headwords (see Coverage.md)")
    reference = parser.add_mutually_exclusive_group()
    reference.add_argument("--runner", type=Path, help="save results for a reference Swift executable")
    reference.add_argument("--compare", action="store_true", help="compare with saved --runner results")
    parser.add_argument("--family", action="store_true", help="collapse all POS subtypes")
    parser.add_argument("--time", action="store_true", help="measure warmed generation instead")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.time and (args.check or args.family or args.compare or args.lexicon != "jmdict"):
        parser.error("--time measures generation only")
    data = development()
    split = "dev"
    if args.holdout:
        split, data = "blind", holdout(data)
    elif args.wikipedia:
        split, data = "wikipedia", wikipedia(data)
    elif args.examples or args.vocabulary:
        from examples import examples
        previous = [row for suites in (data, holdout({}), wikipedia({}, exclude_previous=False))
                    for rows in suites.values() for row in rows]
        if args.vocabulary:
            from vocabulary import vocabulary
            previous.extend(row for rows in examples([]).values() for row in rows)
            index = dictionary()
            split, data = "vocabulary", vocabulary(index, previous)
            if args.vocabulary == 2:
                previous.extend(row for rows in data.values() for row in rows)
                split, data = "vocabulary2", vocabulary(index, previous)
        else:
            split, data = "examples", examples(previous)
    if not all(data.values()):
        raise ValueError(f"Empty group in {split}")
    report = evaluate(data, split, args.lexicon, args.runner, args.family, args.time)
    if args.time:
        return
    passed = passes(report)
    suffix = "" if args.lexicon == "jmdict" else f"-{args.lexicon}"
    if args.family:
        suffix += "-family"
    if args.compare:
        path = CACHE / f"competition-{split}{suffix}-reference.json"
        if not path.exists():
            parser.error("Run with --runner first to generate the corresponding reference report")
        passed = compare_reference(report, json.loads(path.read_text())) and passed
    if args.runner:
        suffix += "-reference"
    output = CACHE / f"competition-{split}{suffix}.json"
    output.write_text(json.dumps(report, ensure_ascii=False) + "\n")
    print("PASS" if passed else "FAIL", output)
    if args.check and not passed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
