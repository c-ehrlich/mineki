"""Prepare a fixed passage and all BEST novel lines in OpenThai's bestdd split.

Use local files only. Keep the source, derived text and profiles outside Git.
"""
import argparse
import collections
import hashlib
import json
from pathlib import Path
import random
import re

import openthai
from prepare import units


def source_rows(path):
    import pyarrow.parquet as parquet
    columns = ["fname", "char", "is_beginning"]
    for batch in parquet.ParquetFile(path).iter_batches(batch_size=1024, columns=columns):
        for item in batch.to_pylist():
            chars = item["char"]
            starts = item["is_beginning"]
            if len(chars) != len(starts) or any(len(c) != 1 for c in chars):
                raise ValueError("invalid BEST character alignment")
            text = "".join(chars)
            if text.strip():
                yield item["fname"], text, starts


def words(text, starts):
    cuts = [0] + [i for i, flag in enumerate(starts) if i and flag] + [len(text)]
    return [text[i:j] for i, j in zip(cuts, cuts[1:])]


def passage_row(text, starts):
    offset = 0
    gold = []
    for word in words(text, starts):
        for token in re.finditer(r"\S+", word):
            key = token.group()
            if any("ก" <= c <= "ฮ" for c in key):
                start = offset + units(word[:token.start()])
                gold.append(dict(start=start, end=start + units(key), key=key, lemma=key, pos=""))
        offset += units(word)
    return dict(text=text, gold=gold, others={})


def partition(rows, minimum=500, training=False):
    # Preserve source order for reading. Separately reconstruct OpenThai's
    # seeded split. The published src_id indexes its final tenth before
    # deduplication. Text alone cannot identify a book when lines repeat.
    source = []
    passage = []
    total = 0
    first = None
    for name, text, starts in rows:
        novel = name.startswith("novel_")
        if novel:
            if first is None:
                first = name
            if name == first and total < minimum:
                row = passage_row(text, starts)
                passage.append(row)
                total += len(row["gold"])
        tokens = words(text, starts) if training and not novel else None
        source.append((name, hashlib.sha256(text.encode()).digest(), tokens))
    if not total:
        raise ValueError("no fiction targets")
    random.Random(112).shuffle(source)
    train = source[:int(0.8 * len(source))]
    test = source[int(0.9 * len(source)):]
    return first, passage, train, test


def identify(test, sample):
    index = sample["src_id"]
    if not 0 <= index < len(test):
        raise ValueError("invalid BEST source index")
    name, digest, _ = test[index]
    if digest != hashlib.sha256(sample["text"].encode()).digest():
        raise ValueError("unaligned BEST source row")
    return name


def control(train, excluded):
    for _, _, tokens in train:
        if tokens and "".join(tokens).strip() not in excluded:
            yield tokens


def align(text, tokens):
    """Allow tokenizers to omit whitespace. Reject any changed content."""
    spans = []
    p = 0
    for token in tokens:
        if not token.strip():
            continue
        start = text.index(token, p)
        if text[p:start].strip():
            raise ValueError("skipped content")
        p = start + len(token)
        spans.append([units(text[:start]), units(text[:p])])
    if text[p:].strip():
        raise ValueError("truncated prediction")
    return spans


def local_predictions(row, latte):
    from pythainlp.tokenize import word_tokenize
    text = row["text"]
    for engine in ("newmm", "newmm-safe", "longest", "mm"):
        tokens = word_tokenize(text, engine=engine, keep_whitespace=True)
        row["others"][engine] = align(text, tokens)
    if latte:
        from openthai_latte_wordseg_lite import tokenize
        for unit in ("short", "minimal", "long"):
            row["others"]["latte-" + unit] = align(text, tokenize(text, unit=unit))


def write_rows(path, rows):
    with path.open("w", encoding="utf-8") as out:
        for row in rows:
            print(json.dumps(row, ensure_ascii=False, separators=(",", ":")), file=out)


def prepare(source, folder, output, latte=False, nonfiction=False, other_genres=False):
    def verify(path, expected):
        if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
            raise ValueError(f"unexpected revision of {path}")

    verify(source, "8fcc077d023b90cb389f2ffd9341b4fb87f56c34cd7cd540ca0b4deff28e71f1")
    verify(folder / "data/bestdd.jsonl", "6058a8cf99b2094c1fe1b6960ba099739a470a4679108c44f701961b9aadf225")
    paths = list((folder / "predictions").glob("*/bestdd.words.jsonl.gz"))
    if len(paths) != 18:
        raise ValueError("expected 18 published configurations")
    output.mkdir(parents=True, exist_ok=True)
    first, passage, train, test = partition(source_rows(source), training=nonfiction)
    for row in passage:
        local_predictions(row, latte)
    print(first, len(passage), "source rows,", sum(len(r["gold"]) for r in passage), "targets")
    write_rows(output / "passage.jsonl", (r for r in passage if r["gold"]))

    excluded = {r["text"].strip() for r in passage}
    counts = collections.Counter()

    def novel(sample):
        name = identify(test, sample)
        if name.startswith("novel_"):
            excluded.add(sample["text"].strip())
            if any("ก" <= c <= "ฮ" for c in sample["text"]):
                counts[name] += 1
            return {"book": name}
        return None

    openthai.prepare(folder, "bestdd", output / "fiction.jsonl", metadata=novel)
    print(len(counts), "source files,", sum(counts.values()), "fiction rows")
    if other_genres:
        def other(sample):
            name = identify(test, sample)
            return None if name.startswith("novel_") else {"book": name}

        openthai.prepare(folder, "bestdd", output / "other.jsonl", metadata=other)
    if nonfiction:
        write_rows(output / "nonfiction.rows", control(train, excluded))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("folder", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--latte", action="store_true", help="run the installed LATTE wheel")
    parser.add_argument("--nonfiction", action="store_true", help="export non-novel training rows")
    parser.add_argument("--other-genres", action="store_true", help="export non-novel test rows")
    args = parser.parse_args()
    prepare(args.source, args.folder, args.output, args.latte, args.nonfiction, args.other_genres)
