from types import SimpleNamespace
import unittest

from examples import example_rows
from lexicon import supplement, tags_for


def record(word, pos):
    return SimpleNamespace(dictionary_form=lambda: word, part_of_speech=lambda: pos)


class LexiconTests(unittest.TestCase):
    def test_conjugated_records_never_supply_a_lemma(self):
        records = [record("読める", ["動詞", "一般", "*", "*", "下一段-マ行", "終止形-一般"])]
        self.assertEqual(tags_for("読める", records), ["v1"])
        self.assertEqual(tags_for("読めた", records), [])
        clipped = record("読む", ["動詞", "一般", "*", "*", "五段-マ行", "連用形-一般"])
        self.assertEqual(tags_for("読む", [clipped]), [])

    def test_priorities_and_exact_reverse_lookup(self):
        noun = record("輸出", ["名詞", "普通名詞", "サ変可能", "*", "*", "*"])
        dictionary = SimpleNamespace(lookup=lambda word: [noun] if word == "輸出" else [])
        index = {"export": ["n"]}
        sources = supplement({"輸出", "export", "EXPORT", "exports", "xport", "unknown"},
                             index, dictionary, {"export": ["123"]})
        self.assertEqual(sources, {"輸出": "sudachi", "EXPORT": "reverse"})
        self.assertEqual(index, {"輸出": ["n", "vs"], "export": ["n"], "EXPORT": ["gloss"]})

    def test_examples_keep_sense_restrictions_and_drop_known_aliases(self):
        entry = dict(kanji=[dict(text="飛ぶ"), dict(text="跳ぶ")], kana=[dict(text="とぶ")],
                     sense=[dict(partOfSpeech=["v5b"], appliesToKanji=["飛ぶ"], appliesToKana=["*"],
                                 examples=[dict(text=t, sentences=[dict(lang="jpn", text="飛んだ。")])
                                           for t in ("飛んだ", "飛べ")])])
        self.assertEqual(example_rows([entry], [])["changed"],
                         [("changed", "飛んだ", {"飛ぶ", "とぶ"})])
        previous = [("other", "とぶ", {"別"})]
        self.assertEqual(example_rows([entry], previous)["changed"], [])
