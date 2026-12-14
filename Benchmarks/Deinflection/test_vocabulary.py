import unittest

from vocabulary import forward, vocabulary


class VocabularyTests(unittest.TestCase):
    def test_regular_forms_and_exceptions(self):
        self.assertEqual(forward("稼ぐ", ["v5g"]), ("稼ぎ", "稼いだ", "稼いで", "稼ぎます"))
        self.assertEqual(forward("起きる", ["v1"]), ("起き", "起きた", "起きて", "起きます"))
        self.assertFalse(forward("帰る", ["v5r", "v1"]))
        self.assertFalse(forward("行く", ["v5k-s"]))

    def test_exclusions_apply_to_generated_forms_and_labels(self):
        index = {"書く": ["v5k"], "飛ぶ": ["v5b"], "泳ぐ": ["v5g"], "聞く": ["v5k"],
                 "秋": ["n"], "冬": ["n"]}
        previous = [("old", "書いた", {"飛ぶ"}), ("old", "秋", {"秋"})]

        def sample(d):
            return vocabulary(d, previous, verbs=1, nouns=1)

        rows = sample(index)
        self.assertEqual(rows, sample(dict(reversed(list(index.items())))))
        self.assertEqual(rows["nouns"], [("nouns", "冬", {"冬"})])
        self.assertNotEqual(rows["changed"][0][2], rows["plain"][0][2])
        self.assertTrue({"書いた", "飛ぶ", "秋"}.isdisjoint(
            w for group in rows.values() for _, term, wanted in group for w in wanted | {term}))
