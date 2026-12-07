import sqlite3
from unittest import TestCase

from ingest_layered_search import search


class LayeredSearchTest(TestCase):
    def test_cjk_phrase_does_not_match_across_an_intervening_word(self):
        with sqlite3.connect(":memory:") as db:
            db.executescript("""
                CREATE TABLE passages(
                    ordinal INTEGER PRIMARY KEY, canonicalId TEXT, volumeId TEXT, indexSHA256 TEXT, shardRow INT
                );
                CREATE VIRTUAL TABLE lexical USING fts4(tokens, characters, content="", tokenize=unicode61);
                INSERT INTO passages VALUES (1, 'passage-one', 'volume-one', 'index-one', 0);
                INSERT INTO lexical(docid, tokens, characters) VALUES (1, '人 gap が', '人 が');
            """)
            self.assertEqual(search(db, "人 が", "ja"), [])
            self.assertEqual(search(db, "人", "ja"), [("passage-one", "volume-one", "index-one", 0)])
