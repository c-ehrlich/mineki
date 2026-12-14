"""Prepare local evaluation inputs. Never downloads or bundles a corpus or dictionary."""
import argparse
import collections
import hashlib
import json
from pathlib import Path
import zipfile


def units(s):
    return len(s.encode("utf-16-le")) // 2


def lexicon(path):
    entries = {}
    with zipfile.ZipFile(path) as archive:
        for name in sorted(archive.namelist()):
            if not name.startswith("term_bank_") or not name.endswith(".json"):
                continue
            for key, _, tags, _, _, glosses, _, _ in json.loads(archive.read(name)):
                if not key:
                    continue
                entry = entries.setdefault(key, dict(spelling=key, tags=[], variants=[]))
                for item in glosses:
                    if isinstance(item, list):
                        target, rules = item
                        if any(r in ("alt-of", "alternative", "misspelling", "alternative abbreviation")
                               for r in rules):
                            entry["variants"].append(target)
                    else:
                        entry["tags"].append((tags or "unknown").split()[0])
    if not entries:
        raise ValueError("no Yomitan terms")
    for item in entries.values():
        item["variants"] = sorted(set(item["variants"]).intersection(entries))
    return entries


def corpus(path, split):
    if split == "social":
        for line in path.read_text().splitlines():
            words = line.split("|")
            yield "".join(words), [(w, w, "") for w in words if w]
        return
    for paragraph in path.read_text().strip().split("\n\n"):
        lines = paragraph.splitlines()
        sid = next(l[12:] for l in lines if l.startswith("# sent_id = "))
        # PUD sentence IDs end with a sentence number within the source document.
        reserved = int(hashlib.sha256(sid[:-2].encode()).hexdigest(), 16) % 5 == 0
        if (split == "test") != reserved:
            continue
        text = next(l[9:] for l in lines if l.startswith("# text = "))
        yield text, [tuple(l.split("\t")[1:4]) for l in lines if l.split("\t")[0].isdigit()]


def prepare(args):
    entries = lexicon(args.archive)
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / "terms.json").write_text(json.dumps(list(entries.values()), ensure_ascii=False))
    engines = {}
    if args.compare:
        from pythainlp.tokenize import word_tokenize
        from pythainlp.util import Trie
        custom = Trie(list(entries))
        engines = {"newmm": {}, "newmm+keys": {"custom_dict": custom}, "longest": {"engine": "longest"}}
    totals = collections.Counter()
    with (args.output / (args.split + ".jsonl")).open("w") as out:
        for text, words in corpus(args.corpus, args.split):
            i = 0
            gold = []
            for w, lemma, pos in words:
                if args.split != "social":
                    while i < len(text) and text[i].isspace():
                        i += 1
                if not text.startswith(w, i):
                    raise ValueError("unaligned input")
                if any("ก" <= c <= "ฮ" for c in w):
                    start = units(text[:i])
                    gold.append(dict(start=start, end=start+units(w), key=w, lemma=lemma, pos=pos))
                i += len(w)
            if text[i:].strip():
                raise ValueError("unconsumed input")
            if not gold:
                continue
            others = {}
            for engine, options in engines.items():
                tokens = word_tokenize(text, keep_whitespace=True, **options)
                # Some engines lowercase Latin. Require identical boundaries in source units.
                if "".join(tokens).lower() != text.lower() or units("".join(tokens)) != units(text):
                    totals[engine + " unaligned"] += 1
                    others[engine] = []
                else:
                    j = 0
                    others[engine] = []
                    for token in tokens:
                        n = j + units(token)
                        others[engine].append([j, n])
                        j = n
            print(json.dumps(dict(text=text, gold=gold, others=others), ensure_ascii=False), file=out)
            totals["sentences"] += 1
            totals["words"] += len(gold)
    print(len(entries), "keys", dict(totals))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("corpus", type=Path)
    parser.add_argument("split", choices=["dev", "test", "social"])
    parser.add_argument("output", type=Path)
    parser.add_argument("--compare", action="store_true", help="also run PyThaiNLP")
    prepare(parser.parse_args())
