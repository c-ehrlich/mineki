"""Deterministic forward morphology on previously unused JMdict keys."""
import hashlib


# Dictionary ending, continuative, past and connective. Only regular classes.
ENDINGS = {
    "v1": ("る", "", "た", "て"),
    "v5u": ("う", "い", "った", "って"),
    "v5k": ("く", "き", "いた", "いて"),
    "v5g": ("ぐ", "ぎ", "いだ", "いで"),
    "v5s": ("す", "し", "した", "して"),
    "v5t": ("つ", "ち", "った", "って"),
    "v5b": ("ぶ", "び", "んだ", "んで"),
    "v5m": ("む", "み", "んだ", "んで"),
    "v5r": ("る", "り", "った", "って"),
}


def forward(word, tags):
    classes = [tag for tag in tags if tag.startswith(("v1", "v5"))]
    if len(classes) != 1 or classes[0] not in ENDINGS:
        return ()
    ending, stem, past, connective = ENDINGS[classes[0]]
    if len(word) < 2 or not word.endswith(ending):
        return ()
    return tuple(word[:-1] + suffix for suffix in (stem, past, connective, stem + "ます"))


def vocabulary(index, previous, *, verbs=1000, nouns=4000):
    """Sample without replacement or surface/target collisions across groups."""
    seen = {w for _, term, labels in previous for w in labels | {term}}
    rows = {group: [] for group in ("changed", "plain", "nouns")}
    # Fix order independently of dictionary file order and Python hash seed.
    def order(word):
        return hashlib.sha256(word.encode()).digest()

    for word in sorted(index, key=order):
        if word in seen or any(c.isspace() for c in word):
            continue
        tags = index[word]
        forms = forward(word, tags)
        if forms and len(rows["changed"]) < verbs * 4:
            if any(form in seen for form in forms):
                continue
            rows["changed"].extend(("changed", form, {word}) for form in forms)
            seen.update(forms)
        elif forms and len(rows["plain"]) < verbs:
            rows["plain"].append(("plain", word, {word}))
        elif "n" in tags and len(rows["nouns"]) < nouns:
            rows["nouns"].append(("nouns", word, {word}))
        else:
            continue
        seen.add(word)
        if len(rows["plain"]) == verbs and len(rows["nouns"]) == nouns:
            break
    if tuple(map(len, rows.values())) != (4 * verbs, verbs, nouns):
        raise ValueError("Insufficient disjoint headwords")
    return rows
