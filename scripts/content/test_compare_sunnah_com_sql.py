import io
import unittest

from compare_sunnah_com_sql import (
    COLUMNS,
    api_rows,
    compare,
    dump_rows,
    rendered,
    sql_rows,
)


def statement(row, terminator=";"):
    cols = "".join(f"  `{k}` text,\n" for k in COLUMNS)
    return f"CREATE TABLE `HadithTable` (\n{cols}) ENGINE=x;\nINSERT INTO `HadithTable` VALUES\n({row}){terminator}\n"


SQL_ROW = r"""'bukhari','1',1.00,'2','1','0',1,100,'<b>Heading</b>','a,\'q\'\n\\','صحيح',200,'Heading','x &amp; y','Sahih',NULL,'it''s'"""


class SunnahComSqlTests(unittest.TestCase):
    def test_parses_mysql_literals_without_running_sql(self):
        parsed = list(sql_rows(io.StringIO(statement(SQL_ROW))))[0]
        self.assertEqual(parsed["arabicText"], "a,'q'\n\\")
        self.assertIsNone(parsed["last_updated"])
        self.assertEqual(parsed["xrefs"], "it's")
        self.assertEqual(parsed["hadithNumber"], "0")

    def test_rejects_unknown_escapes_missing_fields_and_truncated_batches(self):
        inputs = (statement(SQL_ROW.replace(r"\n", r"\q")), statement(SQL_ROW.split(",", 1)[1]),
                  statement(SQL_ROW, ","), statement(SQL_ROW).replace("`collection`", "`other`"))
        for invalid in inputs:
            with self.assertRaises(ValueError):
                list(sql_rows(io.StringIO(invalid)))

    def test_identity_is_exact_language_and_urn_chapter_and_body_have_separate_comparisons(self):
        dump = dump_rows(sql_rows(io.StringIO(statement(SQL_ROW))), ["bukhari"])["bukhari"]
        common = {"chapterNumber": "2", "chapterTitle": "Heading", "body": "x & y",
                  "grades": [{"grade": "Sahih", "graded_by": "Named"},
                             {"grade": "Hasan", "graded_by": "Other"}]}
        api = api_rows({"collection": "bukhari", "pages": [{"data": [{
            "collection": "bukhari", "bookNumber": "1", "chapterId": "1", "hadithNumber": "0",
            "hadith": [{**common, "lang": "en", "urn": 200}, {**common, "lang": "ur", "urn": 100}],
        }]}]}, "bukhari")
        result = compare(api, dump)
        self.assertEqual(result["ar"]["missingAPI"], 1)
        self.assertEqual(result["ur"]["missingDump"], 1)
        en = result["en"]["matchedFieldDifferences"]
        self.assertEqual(en["bodyRawDifferent"], 1)
        self.assertEqual(en["bodyRenderedDifferent"], 0)
        self.assertEqual(en["chapterIdNumericDifferent"], 0)
        self.assertEqual(en["primaryGradeLabelDifferent"], 0)
        self.assertEqual(en["apiNamedGraderAssertionsNotRepresentedInDump"], 2)
        self.assertEqual(en["apiAdditionalGradeLabels"], 1)
        self.assertEqual(en["gradeLabelSequenceDifferent"], 1)
        self.assertEqual(rendered("One<br>Two &amp; Three"), "One Two & Three")

    def test_order_and_duplicate_protection(self):
        fields = {"body": "", "bookNumber": "", "chapterNumber": "", "chapterTitle": "",
                  "chapterId": "", "hadithNumber": ""}
        api = {("en", k): {**fields, "grades": ()} for k in (1, 2)}
        dump = {("en", k): {**fields, "grade1": ""} for k in (2, 1)}
        self.assertTrue(compare(api, dump)["en"]["commonSourceOrderChanged"])
        row = next(sql_rows(io.StringIO(statement(SQL_ROW))))
        with self.assertRaises(ValueError):
            dump_rows([row, row], ["bukhari"])
