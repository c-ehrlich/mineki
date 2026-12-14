"""Run the built Swift engine against unmodified UD sentences or bracketed examples."""
import argparse
import collections
import json
import pathlib
import re
import subprocess
import sys


def units(text):
    return len(text.encode("utf-16-le")) // 2


def corpus(source):
    skipped = 0
    for block in source.read_text().strip().split("\n\n"):
        lines = block.splitlines()
        text = next(line[9:] for line in lines if line.startswith("# text = "))
        words = {}
        end = skip = 0
        for line in lines:
            if line.startswith("#"):
                continue
            i, word, lemma, pos, _, _, head, dep, _, _ = line.split("\t")
            if "." in i:
                continue
            if "-" in i:
                skip = int(i.split("-")[1])
            elif int(i) <= skip:
                continue
            while end < len(text) and text[end].isspace():
                end += 1
            if not text.startswith(word, end):
                end = -1
                break
            if "-" not in i:
                words[i] = word, lemma, pos, head, dep, units(text[:end])
            end += len(word)
        if end < 0 or text[end:].strip():
            skipped += 1
            continue
        verbs = set()
        for i, (word, lemma, pos, head, dep, start) in words.items():
            if dep != "compound:prt" or head not in words:
                continue
            verb, base, _, _, _, before = words[head]
            if before >= start:
                continue
            verbs.add(head)
            spans = [before, units(verb), start, units(word)]
            if int(i) == int(head) + 1:
                spans = [before, start + units(word) - before]
            for tap in (before, start):
                yield "particle", text, tap, spans, [base + " " + lemma], None
        for i, (word, lemma, pos, _, _, start) in words.items():
            if i in verbs or pos not in {"NOUN", "ADJ", "ADV", "VERB", "AUX"}:
                continue
            if not all(t.isalpha() for t in [word, lemma]):
                continue
            group = "unchanged" if word.lower() == lemma.lower() else "changed"
            yield group, text, start + units(word)//2, [start, units(word)], [lemma], None
    print("Unaligned sentences skipped:", skipped, file=sys.stderr)


def examples(source):
    for line in source.read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        group, marked, targets = line.split("\t")
        text = marked.replace("[", "").replace("]", "")
        spans = []
        for m in re.finditer(r"\[([^]]+)\]", marked):
            spans += [units(marked[:m.start()]) - len(spans), units(m[1])]
        assert spans, line
        for start, size in zip(spans[::2], spans[1::2]):
            for tap in range(start, start + size):
                yield group, text, tap, spans, targets.split("|"), None
        if len(spans) == 2:
            yield "selection", text, spans[0], spans, targets.split("|"), spans[1]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("database")
    parser.add_argument("source", type=pathlib.Path)
    parser.add_argument("--runner", default=".build/release/EnglishBenchmark")
    parser.add_argument("--no-apple", action="store_true")
    parser.add_argument("--errors", type=pathlib.Path)
    args = parser.parse_args()
    cases = list((corpus if args.source.suffix == ".conllu" else examples)(args.source))
    assert cases
    request = "".join(json.dumps(dict(text=t, tap=i, length=n)) + "\n"
                      for _, t, i, _, _, n in cases)
    cmd = [args.runner, args.database] + (["--no-apple"] if args.no_apple else [])
    output = subprocess.run(cmd, input=request, text=True, stdout=subprocess.PIPE, check=True)
    lines = output.stdout.splitlines()
    assert len(lines) == len(cases)
    totals = collections.defaultdict(collections.Counter)
    by_form = collections.defaultdict(lambda: collections.defaultdict(list))
    times, errors = [], []
    for (group, text, tap, spans, targets, _), line in zip(cases, lines):
        result = json.loads(line)
        times.append(result["micros"])
        normalize = str.lower if args.source.suffix == ".conllu" else str
        gold = {normalize(s) for s in targets}
        pairs = [(normalize(w), r) for w, r in zip(result["words"], result["ranges"])]
        heads = list(dict.fromkeys(w for w, _ in pairs))
        span = bool(pairs and pairs[0][1] == spans)
        first = bool(heads and heads[0] in gold)
        joint = first and span
        many = any(w in gold and r == spans for w, r in pairs[:3])
        totals[group].update(n=1, span=span, top1=first, top3=bool(gold.intersection(heads[:3])),
                             any=bool(gold.intersection(heads)), joint=joint, joint3=many,
                             displaced=not joint and any(w in gold and r == spans for w, r in pairs))
        encoded = text.encode("utf-16-le")
        surface = tuple(encoded[2*i:2*(i+n)].decode("utf-16-le").lower()
                        for i, n in zip(spans[::2], spans[1::2]))
        by_form[group][surface, tuple(targets)].append(joint)
        if not joint:
            errors.append(json.dumps([group, targets, spans, pairs[:4], text], ensure_ascii=False))
    for name, counts in sorted(totals.items()):
        forms = by_form[name]
        macro = sum(sum(xs) / len(xs) for xs in forms.values()) / len(forms)
        print(name, " ".join(f"{k}={v}" for k, v in counts.items()),
              f"types={len(forms)} macro_joint={macro:.2%}")
    if args.errors:
        args.errors.write_text("\n".join(errors))
    print("Microseconds: first %.0f p50 %.0f p95 %.0f" %
          (times[0], sorted(times)[len(times)//2], sorted(times)[len(times)*95//100]))


if __name__ == "__main__":
    main()
