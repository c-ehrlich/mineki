"""Build optional ThaiEvidence counts from locally supplied segmented training data."""
import argparse
import collections
import json
import math
from pathlib import Path
import re


def conllu(lines):
    words = []
    for line in lines:
        if not line.strip():
            if words:
                yield words
                words = []
        elif line.partition("\t")[0].isdigit():
            fields = line.rstrip("\n").split("\t")
            words.append(fields[1])
            if "SpaceAfter=No" not in fields[-1]:
                words.append(" ")
    if words:
        yield words


def vistec(lines):
    # Keep the original misspellings. Discard the corrections and entity labels.
    markup = re.compile(r"</?(?:msp|ne|compound)(?: [^>]*)?>")
    for line in lines:
        yield [word for word in markup.sub("", line.rstrip("\n")).split("|") if word]


def collect(keys, sentences):
    trie = {}
    for key in keys:
        node = trie
        for c in key:
            node = node.setdefault(c, {})
        node[None] = key

    counts = collections.defaultdict(lambda: dict(whole=0, split=0, fragment=0))
    contexts = collections.defaultdict(lambda: collections.defaultdict(lambda: [0, 0]))
    for words in sentences:
        text = "".join(words)
        end = {}
        pos = 0
        for word in words:
            end[pos] = pos + len(word)
            pos += len(word)
        for start, c in enumerate(text):
            node = trie.get(c)
            stop = start
            while node:
                stop += 1
                if None in node:
                    if end.get(start) == stop:
                        kind = "whole"
                    elif start in end and (stop == len(text) or stop in end):
                        kind = "split"
                    else:
                        kind = "fragment"
                    counts[node[None]][kind] += 1
                    if len(node[None]) > 1:
                        left = text[start - 1] if start else " "
                        right = text[stop] if stop < len(text) else " "
                        for context in ("<" + left, ">" + right):
                            contexts[node[None]][context][int(kind == "whole")] += 1
                node = node.get(text[stop]) if stop < len(text) else None
    for key, observations in contexts.items():
        weights = context_weights(counts[key], observations)
        if weights:
            counts[key]["contexts"] = weights
    return counts


def context_weights(row, observations):
    """Estimate the change in log odds of a standalone token given one neighbor."""
    total = sum(row.values())
    if total < 8 or row["whole"] in (0, total):
        return {}
    prior = (row["whole"] + 1) / (total + 2)
    weights = {}
    for context, (other, whole) in observations.items():
        if whole + other < 3:
            continue
        # Smooth each neighborhood with four observations at the global rate.
        rate = (whole + 4 * prior) / (whole + other + 4)
        change = math.log(rate / (1 - rate)) - math.log(prior / (1 - prior))
        if abs(change) >= 0.35:
            weights[context] = round(10 * max(-3, min(3, change)))
    return weights


def segmented(lines):
    for line in lines:
        words = json.loads(line)
        if not isinstance(words, list) or not all(isinstance(w, str) and w for w in words):
            raise ValueError("expected an array of nonempty tokens")
        yield words


def write_sentences(sentences, out):
    """Export exactly the rows used by the word counts, including spaces."""
    for words in sentences:
        print(json.dumps(words, ensure_ascii=False, separators=(",", ":")), file=out)
        yield words


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("terms", type=Path)
    parser.add_argument("format", choices=["conllu", "vistec", "jsonl"])
    parser.add_argument("train", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--sentences", type=Path, help="also write segmented JSONL for --train")
    parser.add_argument("--skip", type=int, default=0, help="reserve initial training rows for dev")
    args = parser.parse_args()
    keys = [t["spelling"] for t in json.loads(args.terms.read_text())]
    parse = {"conllu": conllu, "vistec": vistec, "jsonl": segmented}[args.format]
    with args.train.open() as data:
        sentences = parse(data)
        for _ in range(args.skip):
            next(sentences)
        if args.sentences:
            with args.sentences.open("w", encoding="utf-8") as out:
                counts = collect(keys, write_sentences(sentences, out))
        else:
            counts = collect(keys, sentences)
    args.output.write_text(json.dumps(counts, ensure_ascii=False, sort_keys=True))
