"""Tests for tools/build_data.py. Run from the repository root:

    python3 -m unittest discover -s tests
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools"))

import build_data as b  # noqa: E402


class HashTest(unittest.TestCase):
    def test_known_values(self):
        self.assertEqual(b.sstr_hash("lol"), 0xF7F5D858)
        self.assertEqual(b.sstr_hash("hello"), 0x1895E18F)

    def test_case_and_slash(self):
        self.assertEqual(b.sstr_hash("LoL"), b.sstr_hash("lol"))
        self.assertEqual(b.sstr_hash("a/b"), b.sstr_hash("a\\b"))

    def test_lol_picks_kek_and_bur(self):
        orcish = ["Lok", "Tar", "Kaz", "Ruk", "Kek", "Mog", "Zug", "Gul", "Nuk", "Aaz", "Kil", "Ogg"]
        common = ["Vil", "Bor", "Ras", "Gol", "Nud", "Far", "Wos", "Mod", "Ver", "Ash", "Lon", "Bur", "Hir"]
        h = b.sstr_hash("lol")
        self.assertEqual(orcish[h % len(orcish)], "Kek")
        self.assertEqual(common[h % len(common)], "Bur")


class TokenizeTest(unittest.TestCase):
    def test_punctuation_splits_and_apostrophes_stay(self):
        self.assertEqual(b.tokenize("Don't stop, now!"), ["Don't", "stop", "now"])

    def test_curly_apostrophe(self):
        self.assertEqual(b.tokenize("I’m here"), ["I'm", "here"])

    def test_lone_apostrophes_and_long_words_dropped(self):
        self.assertEqual(b.tokenize("' x " + "a" * 19), ["x"])

    def test_sentences(self):
        self.assertEqual(b.split_sentences('He said, "Yeah." Then left!'), ["He said, ", "Yeah", " Then left"])


class LanguageWordsTest(unittest.TestCase):
    def test_grouped_by_length_in_id_order(self):
        rows = [
            {"ID": "3", "Word": "Kek", "LanguageID": "1"},
            {"ID": "1", "Word": "Lok", "LanguageID": "1"},
            {"ID": "2", "Word": "Ha", "LanguageID": "1"},
            {"ID": "9", "Word": "Bur", "LanguageID": "7"},
            {"ID": "5", "Word": "Siame", "LanguageID": "14"},
            {"ID": "6", "Word": "A" * 20, "LanguageID": "1"},
        ]
        g = b.group_language_words(rows)
        self.assertEqual(g[1][3], ["Lok", "Kek"])
        self.assertEqual(g[1][2], ["Ha"])
        self.assertEqual(g[1][18], ["A" * 20])
        self.assertEqual(g[7][3], ["Bur"])
        self.assertNotIn(14, g)


class CorpusTest(unittest.TestCase):
    def test_names_are_dropped_and_counts_kept(self):
        lines = ["Tom is here.", "I saw Tom today.", "Where is Tom?", "Tom left. Yeah, he did."] * 3
        lines = ["skip"] + lines  # line 0 is held out
        uni, pairs, starts, proper, heldout = b.count_corpus(lines)
        self.assertIn("tom", proper)
        self.assertNotIn("yeah", proper)
        self.assertNotIn("is", proper)
        self.assertEqual(uni["tom"], 12)
        self.assertEqual(pairs[("tom", "is")], 3)
        self.assertEqual(starts["yeah"], 3)
        self.assertEqual(heldout, [])
        self.assertNotIn("tom", b.build_vocab(uni, proper))

    def test_lua_string_escapes(self):
        self.assertEqual(b.lua_string('a"b\\c'), '"a\\"b\\\\c"')


if __name__ == "__main__":
    unittest.main()
