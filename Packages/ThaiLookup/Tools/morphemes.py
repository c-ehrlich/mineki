"""Build a separate short-unit training set from the pinned khammoon Wangchan source."""
import argparse
import hashlib
import json
from pathlib import Path
import re

import fiction


def training_rows(documents, excluded):
    seen = set()
    for doc in documents:
        if doc["license"] != "cc-by-sa-4.0":
            continue
        if "".join(doc["tokens"]) != doc["text"]:
            raise ValueError("unaligned training segmentation")
        lines = [[]]
        for word in doc["tokens"]:
            for i, part in enumerate(word.split("\n")):
                if i:
                    lines.append([])
                if part:
                    lines[-1].append(part)
        for words in lines:
            key = "".join(words).strip()
            if key in excluded or key in seen or not re.search("[ก-ฮ]", key):
                continue
            seen.add(key)
            yield words


def prepare(source, test, output):
    digest = hashlib.sha256()
    with source.open("rb") as data:
        for chunk in iter(lambda: data.read(1 << 20), b""):
            digest.update(chunk)
    if digest.hexdigest() != "bd22db4ce095d55448a8eb48d9382f05aad4d112f26fee49faf3744095deca6d":
        raise ValueError("unexpected Wangchan training revision")
    with test.open() as data:
        excluded = {json.loads(line)["text"].strip() for line in data}
    with source.open() as data:
        fiction.write_rows(output, training_rows(map(json.loads, data), excluded))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="llm_labelled/wangchan.jsonl")
    parser.add_argument("test", type=Path, help="khm.jsonl from openthai.py")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    prepare(args.source, args.test, args.output)
