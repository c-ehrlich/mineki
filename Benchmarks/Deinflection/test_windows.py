import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from cc_texts import AOZORA
from competition import rank_windows, window_matches
from windows import annotated_windows, improves, validate_sources


class WindowTests(unittest.TestCase):
    def test_repeated_spellings_arrive_at_the_ranker_with_both_boundaries(self):
        ordered = {"a": ["a"], "ab": ["a", "b"]}
        hits = window_matches("ab", ordered, {"a": ["n"], "b": ["v1"]}, {"a"})
        self.assertEqual([(h["span"], h["entry"]["spelling"]) for h in hits],
                         [("ab", "a"), ("ab", "b"), ("a", "a")])
        self.assertEqual([h["entry"]["common"] for h in hits], [True, False, True])

    def test_window_ranker_may_only_reorder_distinct_spellings(self):
        inputs = ["runner", {"nouns": [("nouns", "ab", {"a"})]}, {"a": ["a"], "ab": ["a", "b"]},
                  {"a": ["n"], "b": ["v1"]}, set()]
        with patch("competition.subprocess.check_output") as rank:
            rank.return_value = json.dumps({"ab": ["b", "a"]})
            self.assertEqual(rank_windows(*inputs), {"ab": ["b", "a"]})
            for bad in (["a"], ["a", "b", "a"], ["a", "c"]):
                rank.return_value = json.dumps({"ab": bad})
                with self.assertRaises(ValueError):
                    rank_windows(*inputs)

    def test_gsd_window_continues_past_auxiliaries_and_stops_at_sentence(self):
        def token(word, pos, detail, lemma):
            return f"1\t{word}\t_\t{pos}\t{detail}\t_\t_\t_\t_\tUnidicInfo=,,,{lemma},"

        sentence = "\n".join([token("飛ん", "VERB", "動詞-一般", "飛ぶ"),
                              token("だ", "AUX", "助動詞-タ", "た"),
                              token("鳥", "NOUN", "名詞-普通名詞", "鳥")])
        with TemporaryDirectory() as d:
            path = Path(d) / "test.conllu"
            path.write_text(sentence + "\n\n" + sentence)
            self.assertEqual(list(annotated_windows(path)),
                             [("changed", "飛んだ鳥", {"飛ぶ"}), ("nouns", "鳥", {"鳥"})] * 2)

    def test_reusing_development_or_duplicate_text_is_rejected(self):
        old = next(iter(AOZORA.values()))
        for sources in ({}, {"renamed": old}, {"a": ["x", "same"], "b": ["y", "same"]}):
            with self.assertRaises(ValueError):
                validate_sources(sources)

    def test_gate_rejects_a_group_regression_even_when_average_improves(self):
        def scores(first, nouns, mrr=.95):
            return dict(balanced=dict(first=first, mrr=mrr), changed=dict(first=first),
                        plain=dict(first=first), nouns=dict(first=nouns))

        old = scores(.8, .8)
        self.assertTrue(improves(old, scores(.9, .8)))
        self.assertFalse(improves(old, scores(.9, .7)))
        self.assertFalse(improves(old, scores(.9, .9, .94)))
        self.assertFalse(improves(old, old))
