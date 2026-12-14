"""Build Mineki's General and Fiction archives from local, pinned inputs."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "Packages/ThaiLookup"
sys.path.insert(0, str(PACKAGE / "Tools"))
import evidence
import fiction


def require_digest(path, digest):
    checksum = hashlib.sha256()
    with path.open("rb") as data:
        for chunk in iter(lambda: data.read(1 << 20), b""):
            checksum.update(chunk)
    if checksum.hexdigest() != digest:
        raise ValueError(f"unexpected revision of {path}")


def identity(text):
    return hashlib.sha256("".join(text.split()).encode()).digest()


def learner_holdout(examples, training):
    """One literal target per unique example, holding out ~20% of the words."""
    require_digest(examples, "d56126066f11abaa1fea74f0bc60c1d4099f87864582f4025b2907d97ad87803")
    seen = set()
    for path in training:
        with path.open() as data:
            seen.update(identity("".join(words)) for words in evidence.segmented(data))
    with examples.open(encoding="utf-8", newline="") as data:
        for row in csv.DictReader(data, delimiter="\t"):
            text, word = row["thai"], row["word"]
            if row["tokens"].replace("|", "") != text or identity(word)[0] >= 51:
                continue
            if text.count(word) != 1 or identity(text) in seen:
                continue
            seen.add(identity(text))
            start = len(text[:text.index(word)].encode("utf-16-le")) // 2
            end = start + len(word.encode("utf-16-le")) // 2
            gold = dict(start=start, end=end, key=word, lemma=word, pos="")
            yield dict(text=text, gold=[gold], others={})


def spoken_rows(source):
    import pyarrow.parquet as pq

    require_digest(source, "bae55d74202738164346b3c956105d8d5277a3488048e0d27d6ca5a739624fb6")
    seen = set()
    documents = pq.ParquetFile(source).iter_batches(batch_size=12, columns=["segmented_text", "text"])
    for i, row in enumerate(row for batch in documents for row in batch.to_pylist()):
        if i % 10:
            continue
        segmented = row["segmented_text"]
        if segmented.replace("|", "") != row["text"]:
            raise ValueError(f"unaligned spoken document {i}")
        for line in segmented.splitlines():
            words = [word for word in line.split("|") if word]
            key = identity("".join(words))
            if words and key not in seen:
                seen.add(key)
                yield words


# Zero-based, after deduplication. These transcripts match evaluation lines
# ignoring whitespace. Pin positions so rebuilding needs no benchmark text.
EXCLUDED = {
    437, 632, 2290, 4421, 4446, 4919, 40110, 41549, 45910, 50007, 72378, 86935,
    89586, 90969, 91356, 93825, 104242, 107164, 110861, 111725, 114061, 123705,
    123983, 155436, 165111, 166231, 187706, 222687, 226192, 229251, 251418,
    257320, 260872, 265103, 265848, 268566,
}


def verify_exclusions(source, paths):
    excluded = set()
    for path in paths:
        with path.open() as data:
            excluded.update(identity(json.loads(line)["text"]) for line in data)
    matches = {i for i, words in enumerate(spoken_rows(source)) if identity("".join(words)) in excluded}
    if matches != EXCLUDED:
        raise ValueError(f"unexpected overlap at deduplicated indices {sorted(matches ^ EXCLUDED)}")


def adjust_general(archive, spoken):
    """Bound the extra votes, leaving both adaptive boundary models intact."""
    primary = archive["primary"]["counts"]
    alternate = archive["alternate"]["counts"]
    for key, counts in spoken.items():
        old = primary.get(key, {})
        whole, split = counts["whole"], counts["split"]
        total = whole + split
        if total < 8 or max(whole, split) < 0.9 * total:
            continue
        if not (split or old.get("split") or alternate.get(key, {}).get("split")):
            continue
        if old and old["whole"] + old["split"] >= 5:
            if (old["whole"] > old["split"]) == (whole > split):
                continue
        scale = min(1, 32 / total)
        primary[key] = dict(old, whole=old.get("whole", 0) + round(scale * whole),
                            split=old.get("split", 0) + round(scale * split),
                            fragment=old.get("fragment", 0))


def app_keys():
    keys = set()
    for name in ("lexitron-th-en", "thaireader-th-en"):
        with zipfile.ZipFile(ROOT / f"Apps/Mineki/Mineki/BundledDictionaries/{name}.zip") as archive:
            for bank in archive.namelist():
                if bank.startswith("term_bank_") and bank.endswith(".json"):
                    keys.update(row[0] for row in json.loads(archive.read(bank)) if row[0])
    return sorted(keys)


def build(args):
    # Refuse a previously adjusted archive to prevent accumulating votes.
    require_digest(args.base, "a33e04f555613b231d91293e2e06d9f9b4d5a40713d89c78f46b89a91c8702e6")
    out = args.output
    out.mkdir(parents=True, exist_ok=True)
    if args.audit:
        examples, tud, vistec, *tests = args.audit
        learner = out / "learner.jsonl"
        fiction.write_rows(learner, learner_holdout(examples, (tud, vistec)))
        verify_exclusions(args.spoken, [learner, *tests])
    keys = app_keys()
    terms = [dict(spelling=key, tags=["unknown"], variants=[]) for key in keys]
    (out / "terms.json").write_text(json.dumps(terms, ensure_ascii=False))
    rows = out / "speech.rows"
    with rows.open("w") as data:
        stream = (words for i, words in enumerate(spoken_rows(args.spoken)) if i not in EXCLUDED)
        counts = evidence.collect(keys, evidence.write_sentences(stream, data))
    require_digest(rows, "288fde8cf19399c10d02157de3a5bebfaeb6c6bd33f5e9ef4edc716116556d46")
    (out / "speech.json").write_text(json.dumps(counts, ensure_ascii=False))
    model = out / "speech.bin"
    subprocess.run([PACKAGE / ".build/release/thai-benchmark", "--train", rows, model], check=True)
    base = plistlib.loads(args.base.read_bytes())
    adjust_general(base, counts)
    for name, data in [("ThaiAdaptive", base), ("ThaiFiction", dict(model=model.read_bytes(), counts=counts))]:
        (out / f"{name}.thaimodel").write_bytes(plistlib.dumps(data, fmt=plistlib.FMT_BINARY))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("base", "spoken", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--audit", type=Path, nargs="+",
                        help="verify exclusions with examples.tsv, TUD and VISTEC training rows, then evaluation JSONLs")
    args = parser.parse_args()
    if args.audit and len(args.audit) < 4:
        parser.error("--audit requires examples, two training sets and evaluation files")
    build(args)
