"""Optional direct headwords for the coverage audit. No sentence analysis."""
import hashlib
from pathlib import Path
import io
import json
import tarfile
import shutil
import zipfile

from prepare import CACHE, fetch

GODAN = dict(zip("うくぐすつぬぶむる", ("v5u", "v5k", "v5g", "v5s", "v5t", "v5n", "v5b", "v5m", "v5r")))


def japanese_dictionary():
    from sudachipy import Dictionary
    archive = fetch(
        "https://github.com/WorksApplications/SudachiDict/releases/download/v20250129/"
        "sudachi-dictionary-20250129-full.zip",
        CACHE / "sudachi-full.zip",
        "cad0d67fe25a4754dae270198fd81f50c664e56f251762cb93dda7e835c0feb0",
    )
    path = CACHE / "sudachi.dic"
    if not path.exists():
        with zipfile.ZipFile(archive) as z:
            with z.open("sudachi-dictionary-20250129/system_full.dic") as src, path.open("wb") as out:
                shutil.copyfileobj(src, out)
    digest = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            digest.update(chunk)
    if digest.hexdigest() != "d7c4a22bbf24c7d0ff4e68b921c3e86cdc63df7f8f20c25191155dccc34756f4":
        raise ValueError(f"Bad Sudachi dictionary. Remove {path} and retry.")
    return Dictionary(dict=str(path))


def reverse_glosses():
    """Index complete English noun glosses, retaining links to JMdict IDs."""
    # dictionary() has already authenticated this exact archive.
    output = CACHE / "english-nouns.json"
    if output.exists() and output.stat().st_mtime > max(
            (CACHE / "jmdict.tgz").stat().st_mtime, Path(__file__).stat().st_mtime):
        return json.loads(output.read_text())
    index = {}
    decoder = json.JSONDecoder()
    with tarfile.open(CACHE / "jmdict.tgz") as tar:
        data = tar.extractfile("jmdict-eng-3.6.2.json")
        for line in io.TextIOWrapper(data, encoding="utf-8"):
            if not line.startswith('{"id"'):
                continue
            entry = decoder.raw_decode(line)[0]
            for sense in entry["sense"]:
                if "n" not in sense["partOfSpeech"]:
                    continue
                for gloss in sense["gloss"]:
                    key = gloss["text"]
                    if len(key) >= 2 and key.isascii() and key.isalpha():
                        index.setdefault(key.lower(), set()).add(entry["id"])
    result = {k: sorted(v) for k, v in index.items()}
    output.write_text(json.dumps(result))
    return result


def tags_for(word, records):
    tags = set()
    for record in records:
        if record.dictionary_form() != word:
            continue
        pos, _, kind, _, conjugation, form = record.part_of_speech()
        if pos == "名詞":
            tags.add("n")
            if kind.startswith("サ変"):
                tags.add("vs")
        elif pos == "形状詞":
            tags.add("adj-na")
        elif pos == "形容詞" and word.endswith("い"):
            tags.add("adj-i")
        elif pos == "動詞" and form.startswith("終止形"):
            if conjugation.startswith(("上一段", "下一段")) and word.endswith("る"):
                tags.add("v1")
            elif conjugation.startswith("五段") and word[-1] in GODAN:
                tags.add(GODAN[word[-1]])
            elif conjugation == "サ行変格" and word.endswith(("する", "ずる")):
                tags.add("vz" if word.endswith("ずる") else "vs-i")
            elif conjugation == "カ行変格":
                tags.add("vk")
            elif conjugation.startswith("文語"):
                tags.add("classical")
    return sorted(tags)


def supplement(words, index, japanese, english, raw=None):
    # Query the union of generated keys for efficiency. Neither the corpus
    # nor expected spellings participate in validating or tagging a key.
    sources = {}
    for word in sorted(words - index.keys()):
        if not word:
            continue
        records = japanese.lookup(word)
        if raw is not None and records:
            raw[word] = [dict(dictionaryForm=r.dictionary_form(), fields=r.part_of_speech())
                         for r in records]
        tags = tags_for(word, records)
        if tags:
            index[word] = tags
            sources[word] = "sudachi"
        elif word.isascii() and word.lower() in english:
            index[word] = ["gloss"]
            sources[word] = "reverse"
    return sources
