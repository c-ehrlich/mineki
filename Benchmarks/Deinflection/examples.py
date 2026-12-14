"""Dictionary-linked, disjoint Tanaka example lookups. No sentence context."""
from collections import defaultdict
import io
import json
import tarfile

from benchmark import unseen
from prepare import CACHE, fetch


def example_rows(entries, previous):
    rows = {key: defaultdict(set) for key in ("changed", "plain", "nouns")}
    for entry in entries:
        for sense in entry["sense"]:
            tags = sense["partOfSpeech"]
            predicate = any(t.startswith(("v1", "v5", "adj-i")) or t in ("vk", "vs-i", "vs-s", "vz")
                            for t in tags)
            if not predicate and "n" not in tags:
                continue
            spellings = {item["text"] for key, limit in (("kanji", "appliesToKanji"),
                                                          ("kana", "appliesToKana"))
                         for item in entry[key]
                         if "*" in sense[limit] or item["text"] in sense[limit]}
            if not spellings:
                continue
            for ex in sense.get("examples", []):
                term = ex["text"]
                if not term or not any(s["lang"] == "jpn" and term in s["text"]
                                       for s in ex["sentences"]):
                    continue
                if predicate:
                    group = "plain" if term in spellings else "changed"
                elif term in spellings:
                    group = "nouns"
                else:
                    continue
                rows[group][term].update(spellings)
    return {name: unseen([(name, t, ls) for t, ls in sorted(group.items())], previous)
            for name, group in rows.items()}


def examples(previous):
    version = "3.6.2%2B20261208010459"
    archive = fetch(
        f"https://github.com/scriptin/jmdict-simplified/releases/download/{version}/"
        f"jmdict-examples-eng-{version}.json.tgz", CACHE / "examples.tgz",
        "7c4b429dbfda6f48c7761657eed3bf98bb699c03372c9a6aa853cff72ce32823",
    )
    decoder = json.JSONDecoder()
    with tarfile.open(archive) as tar:
        data = tar.extractfile("jmdict-examples-eng-3.6.2.json")
        entries = (decoder.raw_decode(line)[0] for line in io.TextIOWrapper(data, encoding="utf-8")
                   if line.startswith('{"id"'))
        return example_rows(entries, previous)
