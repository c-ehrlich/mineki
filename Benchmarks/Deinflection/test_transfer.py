import unittest

from cc_texts import aozora_body, labels, scp_body
from transfer import boundary_changes, distinct, metrics, paired_first


class TransferTests(unittest.TestCase):
    def test_prose_only_with_ruby_and_nested_sections(self):
        page = ('<div class="main_text">犬<div>白<ruby><rb>猫</rb><rp>（</rp>'
                '<rt>ねこ</rt><rp>）</rp></ruby></div>［＃改ページ］空<br />'
                '雲</div><div class="bibliographical_information">底本')
        self.assertEqual(aozora_body(page), "犬白猫\n空\n雲")
        story = ('<div id="page-content"><p>credits</p><p><strong>アイテム番号:</strong> X</p>'
                 '<p>本文</p></div><div id="page-info-break"></div><p>footer</p>')
        self.assertEqual(scp_body(story), "アイテム番号: X\n本文")

    def test_join_preserves_character_offsets_and_whitespace(self):
        line = "泳いでました ば猫"
        words = [(0, 2, "動詞", "一般", "泳ぐ"), (2, 3, "助詞", "接続助詞", "で"),
                 (3, 5, "助動詞", "*", "ます"), (5, 6, "助動詞", "*", "た"),
                 (7, 8, "助詞", "接続助詞", "ば"), (8, 9, "名詞", "普通名詞", None)]
        self.assertEqual(list(labels(line, words))[0], (0, 2, "changed", "泳ぐ"))
        self.assertEqual(list(labels(line, words, True)), [(0, 6, "changed", "泳ぐ"),
                                                          (8, 9, "nouns", "猫")])

    def test_ambiguity_counts_per_occurrence_or_distinct_form(self):
        rows = [("changed", "きた", {w}) for w in ("くる", "くる", "きる")]
        forms = distinct(rows)
        self.assertEqual(forms, [("changed", "きた", {"くる", "きる"})])
        answers = {"きた": ["きる"]}
        self.assertEqual(metrics(forms, answers)["micro"], 1)
        self.assertEqual(metrics(rows, answers)["micro"], 1 / 3)
        self.assertNotIn("balanced", metrics(rows, answers))
        self.assertEqual(paired_first(rows, answers, {"きた": ["くる"]})["changed"],
                         {"wins": 1, "losses": 2})

    def test_window_rank_loss_and_recovery_are_different(self):
        exact = [("nouns", "車", {"車"}), ("changed", "買った", {"買う"})]
        windows = [("nouns", "車道", {"車"}), ("changed", "買ったよ", {"買う"})]
        answers = {"車": ["車"], "車道": ["車道", "車"], "買った": [], "買ったよ": ["買う"]}
        changes = boundary_changes(exact, windows, answers)
        self.assertEqual(changes["nouns"]["lost_but_present"], 1)
        self.assertEqual(changes["changed"]["gained"], 1)
        with self.assertRaises(ValueError):
            boundary_changes(exact, windows[::-1], answers)
