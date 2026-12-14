"""Convert ThaiReader v52 senses.tsv to the bundled offline Yomitan v3 dictionary."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import zipfile


def convert(source, credits, output):
    if hashlib.sha256(source.read_bytes()).hexdigest() != (
        "b9bd9b84160dfc71d21e7e472d1b4b919d3673ce5c81b235ac6477da742d45a6"
    ):
        raise ValueError("expected https://thaireader.app/learner/v52/senses.tsv")
    index = dict(title="ThaiReader (Thai–English)", revision="v52", format=3,
                 sourceLanguage="th", targetLanguage="en", author="ThaiReader",
                 url="https://thaireader.app/words/downloads",
                 attribution=credits.read_text(encoding="utf-8"))
    rows = []
    with source.open(encoding="utf-8", newline="") as data:
        for sense in csv.DictReader(data, delimiter="\t"):
            # Separate sense rows keep choices independent. A blank reading
            # allows matching headwords to group with LEXiTRON definitions.
            gloss = f"[{sense['pos']}] {sense['gloss']}"
            rows.append([sense["word"], "", "", "", 1 - int(sense["n"]), [gloss], -1, ""])
    with zipfile.ZipFile(output, "w") as archive:
        for name, value in [("index.json", index), ("term_bank_1.json", rows)]:
            info = zipfile.ZipInfo(name, (2026, 12, 1, 0, 0, 0))
            payload = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
            archive.writestr(info, payload.encode("utf-8"), compress_type=zipfile.ZIP_DEFLATED)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    args = parser.parse_args()
    app = Path(__file__).resolve().parents[1] / "Apps/Mineki/Mineki"
    convert(args.source, app / "ThaiReader-Credits.txt",
            app / "BundledDictionaries/thaireader-th-en.zip")
