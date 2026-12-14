"""Materialize pinned evaluation dependencies only inside the ignored cache."""
from collections import defaultdict
import hashlib
import io
import json
from pathlib import Path
import shutil
import subprocess
import tarfile

ROOT = Path(__file__).resolve().parent
CACHE = ROOT / ".cache"
JITEN = "4e375cb6765694888027deeb6b0facf73fb37581"
GSD = "0f221451aaee08fa03949888ab9d37d0c929299b"
SPLITS = {
    "test": "c65d2e7473493cfb3b918638885a4059aa1ffe6848fbe7fae39cd4f9a6fa03e7",
    "dev": "01a371062c5a1cf1ef6cb2c80e9ae53349354cad835ee7c3f3204edd86d18e80",
    "train": "ccc2ae8c190a33ca69dce2538c69eb28d9b8b4facb90d8b1e4aa6b077b9d1c23",
}
SOURCE = {
    "Jiten.Parser/Deconjugator.cs": "19bd535abdc8fec09d1157cbc8c76abd3fbeb942e44e896b53cb066bf3b08e41",
    "Jiten.Parser/Deconjugation/DeconjugationForm.cs": "675b9ccd7b049d7ba621152eff2e11f09afaa1912d722776326a2aa77878552e",
    "Jiten.Parser/Deconjugation/DeconjugationRule.cs": "c4d9e03223d0f86f8ef1879cba7eb9af1e06a645543768c377f60ceb648a1eb1",
    "Jiten.Parser/Deconjugation/DeconjugationVirtualRule.cs": "87b598bbc5dd1018024f3cee071bc0d800d1f044c70c1cd8a6eaf3a01d9fb082",
    "Jiten.Parser/Deconjugation/StringArrayConverter.cs": "5f4b7cf5e964bbdfbfdd717d53321b5e8e4dbf87ff00c03c2ce1ef8b8e8c82e7",
    "Shared/resources/deconjugator.json": "0d718ac82d2728d65a798baeb0fe92244339b2554b87070e46e654124cc46a7f",
}


def fetch(url, path, digest):
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists():
        tmp = path.with_suffix(".part")
        subprocess.run(["curl", "-fsSL", "--retry", "3", url, "-o", tmp], check=True)
        tmp.replace(path)
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Checksum mismatch for {path}. Remove it and retry.")
    return path


def corpus(split):
    url = f"https://raw.githubusercontent.com/UniversalDependencies/UD_Japanese-GSD/{GSD}/ja_gsd-ud-{split}.conllu"
    return fetch(url, CACHE / f"{split}.conllu", SPLITS[split])


def pud():
    revision = "1008051ad13cff4a06d0a1cc2cba25c0764c8d5f"
    return fetch(
        f"https://raw.githubusercontent.com/UniversalDependencies/UD_Japanese-PUD/{revision}/ja_pud-ud-test.conllu",
        CACHE / "pud.conllu",
        "bcf4ecf12eefa0365a2e5c2b6540cc682b43fe429ad36cc95a6a3cec0f60d41b",
    )


def dictionary():
    version = "3.6.2%2B20261208010459"
    archive = fetch(
        f"https://github.com/scriptin/jmdict-simplified/releases/download/{version}/jmdict-eng-{version}.json.tgz",
        CACHE / "jmdict.tgz",
        "e7c338cdec0beea69fc26d6274a41ad9db1a94719ad9b3285df9f2efd41419d0",
    )
    index = CACHE / "dictionary.json"
    if not index.exists() or index.stat().st_mtime < max(archive.stat().st_mtime, Path(__file__).stat().st_mtime):
        tags = defaultdict(set)
        with tarfile.open(archive) as tar:
            data = tar.extractfile("jmdict-eng-3.6.2.json")
            for line in io.TextIOWrapper(data, encoding="utf-8"):
                if not line.startswith('{"id"'):
                    continue
                entry = json.JSONDecoder().raw_decode(line)[0]
                pos = {p for s in entry["sense"] for p in s["partOfSpeech"]}
                for form in entry["kanji"] + entry["kana"]:
                    tags[form["text"]].update(pos)
                    if "vs" in pos:
                        tags[form["text"] + "する"].add("vs-i")
        index.write_text(json.dumps({k: sorted(v) for k, v in tags.items()}, ensure_ascii=False))
    result = json.loads(index.read_text())
    if len(result) != 497310:
        raise ValueError("Unexpected spelling count in pinned JMdict")
    return result


def baseline(terms):
    project = CACHE / "Baseline"
    for source, digest in SOURCE.items():
        target = project / Path(source).name
        if source.endswith(".json"):
            target = project / "resources" / target.name
        fetch(f"https://raw.githubusercontent.com/Sirush/Jiten/{JITEN}/{source}", target, digest)

    key = hashlib.sha256(terms.read_bytes() + JITEN.encode())
    for name in ("Baseline.csproj", "Program.cs"):
        path = ROOT / "Baseline" / name
        shutil.copyfile(path, project / path.name)
        key.update(path.read_bytes())
    output = CACHE / f"jiten-{key.hexdigest()}.json"
    if not output.exists():
        subprocess.run(["dotnet", "run", "-c", "Release", "--", terms, output],
                       cwd=project, check=True)
    return json.loads(output.read_text())
