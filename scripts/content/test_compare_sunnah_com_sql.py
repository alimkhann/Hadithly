import io
import json
import tempfile
import unittest
from pathlib import Path

from compare_sunnah_com_sql import (
    COLUMNS,
    api_rows,
    archive_scope,
    book_coverage,
    catalogue_books,
    compare,
    dump_rows,
    rendered,
    run,
    sql_rows,
)


def statement(row, terminator=";"):
    cols = "".join(f"  `{k}` text,\n" for k in COLUMNS)
    return f"CREATE TABLE `HadithTable` (\n{cols}) ENGINE=x;\nINSERT INTO `HadithTable` VALUES\n({row}){terminator}\n"


SQL_ROW = r"""'bukhari','1',1.00,'2','1','0',1,100,'<b>Heading</b>','a,\'q\'\n\\','صحيح',200,'Heading','x &amp; y','Sahih',NULL,'it''s'"""


def api_sample(languages):
    return {"collection": "bukhari", "books": [{"bookNumber": "1"}], "pages": [{
        "total": 1, "limit": 100, "previous": None, "next": None,
        "data": [{"collection": "bukhari", "bookNumber": "1", "chapterId": "1", "hadithNumber": "0",
                  "hadith": languages}],
    }]}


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
        api = api_rows(api_sample([
            {**common, "lang": "en", "urn": 200}, {**common, "lang": "ur", "urn": 100},
        ]), "bukhari")
        result = compare(api, dump)
        self.assertEqual(result["ar"]["missingAPI"], 1)
        self.assertEqual(result["ur"], {"api": 1, "status": "unsupported-by-dump-schema"})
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

    def test_api_snapshot_requires_full_page_chain_and_book_catalogue(self):
        language = {"lang": "en", "urn": 200, "chapterNumber": "2",
                    "chapterTitle": "Heading", "body": "x", "grades": []}
        payload = api_sample([language])
        payload["pages"][0].update(total=101, next=2)
        with self.assertRaises(ValueError):
            api_rows(payload, "bukhari")
        payload = api_sample([language])
        payload["books"].append({"bookNumber": "2"})
        with self.assertRaises(ValueError):
            api_rows(payload, "bukhari")

    def test_receipt_requires_official_origin_and_blank_grader_is_not_attributed(self):
        with tempfile.TemporaryDirectory() as tmp:
            capture = Path(tmp)
            (capture / "capture-receipt.json").write_text(json.dumps(
                {"source": "https://example.com", "collections": {}}
            ))
            with self.assertRaisesRegex(ValueError, "official Sunnah.com"):
                run(capture / "not-opened.gz", [capture])
        language = {"lang": "en", "urn": 200, "chapterNumber": "2",
                    "chapterTitle": "Heading", "body": "x", "grades": [
                        {"grade": "Sahih", "graded_by": "  "},
                        {"grade": "Hasan", "graded_by": ""},
                        {"grade": "Unknown", "graded_by": None},
                    ]}
        api = api_rows(api_sample([language]), "bukhari")
        dump = dump_rows(sql_rows(io.StringIO(statement(SQL_ROW))), ["bukhari"])["bukhari"]
        en = compare(api, dump)["en"]["matchedFieldDifferences"]
        self.assertEqual(en["apiNamedGraderAssertionsNotRepresentedInDump"], 0)
        self.assertEqual(en["apiWhitespaceOnlyGraders"], 1)
        self.assertEqual(en["apiEmptyGraders"], 1)
        self.assertEqual(en["apiNullGraders"], 1)

    def test_forty_archive_scopes_are_exact_and_do_not_include_book_three(self):
        row = {"bookNumber": "1"}
        d = {("ar", 101): row, ("en", 201): row, ("ar", 102): {"bookNumber": "2"},
             ("ar", 103): {"bookNumber": "3"}}
        a = {("ar", 101): row, ("en", 201): row}
        self.assertEqual(archive_scope("nawawi40", a, {"forty": d}),
                         (a, {"collection": "forty", "bookNumber": "1", "proof": "full-language-urn-set"}))
        unmatched, scope = archive_scope("nawawi40", {("ar", 101): row}, {"forty": d})
        self.assertFalse(unmatched)
        self.assertEqual(scope["proof"], "candidate-not-confirmed")

    def test_book_inventory_keeps_rows_grade_labels_and_named_graders_distinct(self):
        api = {("en", 101): {"bookNumber": "1", "body": "x", "chapterTitle": "",
                              "chapterNumber": "7", "grades": (("A", "Named"), ("B", ""), ("", "Other"))}}
        dump = {("en", 101): {"bookNumber": "2", "body": "x", "grade1": "A"}}
        c = book_coverage(api, dump)["apiByBook"]["1"]["en"]
        for key, value in {"records": 1, "bodies": 1, "chapterTitles": 0, "chapterNumbers": 1,
                           "rowsWithGradeLabel": 1, "gradeLabels": 2, "rowsWithNamedGrader": 1,
                           "namedGraderAssertions": 1, "rowsWithMultipleLabels": 1,
                           "dumpBookNumberDiffers": 1}.items():
            self.assertEqual(c[key], value)

    def test_catalogue_must_have_an_exact_terminal_page(self):
        first = {"total": 2, "limit": 1, "previous": None, "next": 2, "data": [{"bookNumber": "1"}]}
        last = {"total": 2, "limit": 1, "previous": 1, "next": None, "data": [{"bookNumber": "2"}]}
        self.assertEqual(catalogue_books([first, last]), [{"bookNumber": "1"}, {"bookNumber": "2"}])
        for pages in ([first], [first, {**last, "previous": True}], [first, {**last, "limit": True}],
                      [first, {**last, "data": []}]):
            with self.assertRaises(ValueError):
                catalogue_books(pages)
