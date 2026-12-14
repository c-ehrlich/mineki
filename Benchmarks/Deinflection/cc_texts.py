"""Pinned CC text extraction and provisional labels, independent of the lookup engines."""
import hashlib
import html
from importlib.metadata import version
import re
import subprocess

from prepare import CACHE, corpus, fetch

AOZORA = {
    "books": ("000055/files/56499_51225", "a2f7ead85f4ff4d871b024fcc5dfa622460ba596a04204fa1e44c8b58d14a6f5"),
    "game": ("001955/files/58807_63585", "c1fde85609e318e8f13687493d2e799b91f6a54d1f97574f24a58861579d8b69"),
    "holmes": ("000009/files/55882_50046", "4126fa108f83211f939332a50f6f95ca129e7a3c2d897a5ca5ead2c4cec48ac8"),
    "moppet": ("001505/files/54918_53258", "796a9a5b1def7e30765797c7d5ef818332db78785725fb43059082085799fdb1"),
    "poem": ("001960/files/58821_62674", "7644547fa6c6ec01dbcd576e36c3bd212c8e7f1a35f5aa720be25f6b95fa91fb"),
}
SCP = "https://scp-jp.wikidot.com/scp-040-jp"
SCP_DIGEST = "c76344ef1bd7b5b580c441069424a1983ca08646d104d2243c48d391e74e384e"
TEXTS = CACHE / "texts"


def clean(markup):
    markup = re.sub(r"<(rt|rp)>.*?</\1>|［＃[^］]*］", "", markup, flags=re.S)
    markup = re.sub(r"<br\s*/?>|</(?:div|h[1-6])>", "\n", markup)
    text = html.unescape(re.sub(r"<[^>]+>", "", markup))
    return "\n".join(line.strip() for line in text.splitlines() if line.strip())


def aozora_body(page):
    body = page.split('<div class="main_text">', 1)[1]
    return clean(re.split(r'<div class="(?:after_text|bibliographical_information)">', body)[0])


def scp_body(page):
    # Exclude credits and the illustration caption. Site chrome varies per request.
    body = page.split('id="page-content">', 1)[1].split('id="page-info-break"', 1)[0]
    paragraphs = re.findall("<p>(.*?)</p>", body, re.S)
    start = next(i for i, p in enumerate(paragraphs) if clean(p).startswith("アイテム番号"))
    return clean("\n".join(paragraphs[start:]))


def aozora_texts(sources):
    for name, (key, digest) in sources.items():
        path = fetch(f"https://www.aozora.gr.jp/cards/{key}.html", TEXTS / (key.split("/")[-1] + ".html"), digest)
        yield name, aozora_body(path.read_text(encoding="cp932"))


def texts():
    yield from aozora_texts(AOZORA)
    path = TEXTS / "scp.html"
    if not path.exists():
        subprocess.run(["curl", "-fsSL", "--retry", "3", SCP, "-o", path], check=True)
    text = scp_body(path.read_text(encoding="utf-8"))
    if hashlib.sha256(text.encode()).hexdigest() != SCP_DIGEST:
        raise ValueError("SCP article changed. Check revision 31 before evaluating.")
    yield "scp", text


def analyzer():
    import fugashi
    import unidic_lite
    if version("fugashi") != "1.4.0" or version("unidic-lite") != "1.0.8":
        raise ValueError("Use the pinned dependencies in Transfer.md")
    return fugashi.Tagger(f'-r "{unidic_lite.DICDIR}/mecabrc" -d "{unidic_lite.DICDIR}"')


def tokens(tagger, line):
    # Keep offsets for the agreement check and never join across whitespace.
    end = 0
    for word in tagger(line):
        start = line.index(word.surface, end)
        end = start + len(word.surface)
        f = word.feature
        yield start, end, f.pos1, f.pos2, f.orthBase


def labels(line, words, joined=False):
    for i, (start, end, pos, sub, base) in enumerate(words):
        text = line[start:end]
        if (pos, sub) == ("名詞", "普通名詞") and base in (text, None):
            yield start, end, "nouns", text
        elif pos in ("動詞", "形容詞") and base:
            if joined:
                for j in range(i + 1, len(words)):
                    left, right, following, kind, _ = words[j]
                    if left != end or not (following == "助動詞" or
                            (kind == "接続助詞" and line[left:right] in ("て", "で", "ば"))):
                        break
                    end = right
            yield start, end, "plain" if line[start:end] == base else "changed", base


def agreement(tagger):
    # Compare character offsets, group and orthographic target. UniDic POS
    # fields in GSD match our unit more closely than universal POS (AUX etc.).
    matches = gold = predicted = 0
    for block in corpus("test").read_text().strip().split("\n\n"):
        text = ""
        words = []
        for row in block.splitlines():
            if not row[:1].isdigit():
                continue
            f = row.split("\t")
            pos = f[4].split("-")
            base = f[9].split("UnidicInfo=")[1].split("|")[0].split(",")[3]
            words.append((len(text), len(text) + len(f[1]), pos[0], pos[1] if len(pos) > 1 else "", base))
            text += f[1]
        expected = set(labels(text, words))
        actual = set(labels(text, list(tokens(tagger, text))))
        matches += len(expected & actual)
        gold += len(expected)
        predicted += len(actual)
    return dict(matches=matches, gold=gold, predicted=predicted)
