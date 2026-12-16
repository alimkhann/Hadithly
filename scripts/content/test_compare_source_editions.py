import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from compare_source_editions import audit, compare, normalize, read_pages


class ParityTests(unittest.TestCase):
    def test_changes_are_localized_without_exporting_text(self):
        dump = {"sourceRecordId": "0", "language": {"ar": "ع", "en": "private text"},
                "chapter": {"en": "old"}, "refs": {"volume": "1"}}
        api = {**dump, "language": {"ar": "ع", "ru": "translated"}, "chapter": {"en": "new"},
               "volume": {"ar": "title"}, "grades": [{"authority": "a", "scope": "collection", "grade": "g"}]}
        result = compare([api], [dump])
        self.assertEqual(result["changes"], {
            "missing_api": {"language.en": 1}, "conflict": {"chapter.en": 1},
            "missing_dump": {"language.ru": 1, "grades": 1, "volume.ar": 1}})
        self.assertNotIn("private text", json.dumps(result))
        self.assertEqual(result["matched"], 1)

    def test_distinct_source_ids_despite_same_label_and_text(self):
        row = {"number": "123", "text": "same"}
        report = compare([{**row, "sourceRecordId": "alpha"}], [{**row, "sourceRecordId": "beta"}])
        self.assertEqual(report["matched"], 0)
        self.assertEqual(report["changes"], {"missing_dump": {"$record": 1}, "missing_api": {"$record": 1}})
        self.assertEqual(report["examples"]["missing_api"]["$record"], ["beta"])

    def test_prevents_duplicate_ids_and_detects_order(self):
        rows = [{"sourceRecordId": 0}, {"sourceRecordId": 1}]
        self.assertTrue(compare(rows, reversed(rows))["commonOrderChanged"])
        for invalid in ([], rows + [{"sourceRecordId": "0"}], [{"sourceRecordId": True}]):
            with self.assertRaises(ValueError):
                compare(rows, invalid)

    def test_fawaz_preserves_number_variants_grade_authority_and_reference(self):
        def edition(grader, section, reference):
            raw = {"metadata": {"sections": {"1": section}}, "hadiths": [
                {"hadithnumber": "1.1", "text": "a", "grades": [{"name": grader, "grade": "same"}],
                 "reference": {"book": 1, "hadith": reference}}]}
            return normalize("fawaz", "abudawud", raw)

        result = compare(edition("a", "b", 10), edition("c", "d", 11))
        self.assertEqual(result["changes"]["conflict"], {"grades": 1, "section": 1, "reference.hadith": 1})

    def test_fawaz_detects_standalone_section_range_and_edition_title_drift(self):
        from hashlib import sha256

        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            identity = {"provider": "fawaz", "collection": "abudawud", "edition": "ara-abudawud"}
            entry = dict(identity)
            for side, first, title in (("api", 3, "Private title"), ("dump", 2, "Original title")):
                payload = {"metadata": {"name": title, "sections": {"1": "A", "2": "B"},
                                        "section_details": {"2": {"hadithnumber_first": first}}},
                           "hadiths": [{"hadithnumber": 1, "text": "unchanged",
                                        "reference": {"book": 1, "hadith": 1}}]}
                data = json.dumps(payload).encode()
                (directory / side).write_bytes(data)
                entry[side] = {**identity, "revision": side, "complete": True,
                               "path": side, "sha256": sha256(data).hexdigest()}
            report = audit(entry, directory)
            self.assertEqual(report["changedRecords"], 0)
            self.assertEqual(report["metadataChanges"], {"conflict": {"name": 1, "section_details.2.hadithnumber_first": 1}})
            self.assertNotIn("Private title", json.dumps(report))
            manifest = directory / "manifest.json"
            manifest.write_text(json.dumps([entry]))
            command = Path(__file__).with_name("compare_source_editions.py")
            proc = subprocess.run([sys.executable, "-B", str(command), "--manifest", str(manifest)],
                                  capture_output=True, text=True)
            self.assertEqual(proc.returncode, 1)

    def test_sunnah_com_uses_arabic_urn_and_localized_fields(self):
        def edition(title, scope):
            row = {"collection": "muslim", "bookNumber": "1", "hadithNumber": "8a",
                   "hadith": [{"lang": "ar", "urn": 101, "body": "ع"},
                              {"lang": "en", "urn": 201, "chapterTitle": title,
                               "grades": [{"grade": "same", "scope": scope}]}]}
            return normalize("sunnah-com", "muslim", {
                "collection": "muslim", "books": [{"bookNumber": 1, "book": []}], "pages": [{"data": [row]}]})

        result = compare(edition("a", "passage"), edition("b", "collection"))
        self.assertEqual(result["examples"]["conflict"], {"hadith.en.chapterTitle": ["101"],
                                                          "hadith.en.grades": ["101"]})

    def test_rejects_detail_route_and_truncated_lists(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "bukhari-page-0001.json"
            path.write_text("[{}]")
            request = {"status": 200, "bytes": 4}
            for route in ("/book/bukhari/hadith/1", "/book/bukhari/hadith?page=1&pageSize=100"):
                with self.assertRaises(ValueError):
                    read_pages(Path(tmp), "bukhari", {path.name: {**request, "path": route}})

    def test_manifest_cli_distinguishes_unavailable_and_enforces_pins_and_scope(self):
        import hashlib

        def run():
            manifest.write_text(json.dumps([entry]))
            return subprocess.run([sys.executable, "-B", str(Path(__file__).with_name("compare_source_editions.py")),
                                   "--manifest", str(manifest)], capture_output=True, text=True)

        with tempfile.TemporaryDirectory() as tmp:
            manifest = Path(tmp) / "manifest.json"
            path = Path(tmp) / "snapshot.json"
            path.write_text('[{"sourceRecordId": "abc", "language": {"ar": "private"}}]')
            identity = {"provider": "sample", "collection": "bukhari", "edition": "first"}
            capture = {**identity, "revision": "old", "complete": True,
                       "path": path.name, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
            entry = {**identity, "api": {"unavailable": "not_configured"}, "dump": capture}
            result = run()
            self.assertEqual(result.returncode, 1)
            self.assertEqual(json.loads(result.stdout)[0]["status"], "not_compared")
            entry["api"] = {**capture, "revision": "new"}
            result = run()
            self.assertEqual(result.returncode, 0)
            self.assertEqual(json.loads(result.stdout)[0]["apiRevision"], "new")
            self.assertNotIn("private", result.stdout)
            for key, value in (("provider", "other"), ("edition", "other"), ("collection", "other"),
                               ("sha256", "bad"), ("complete", False)):
                entry["api"] = {**capture, key: value}
                self.assertEqual(run().stdout, "")

    def test_exact_type_drift_inside_grade_records(self):
        row = {"sourceRecordId": "x", "language": {"ar": "passage"}}
        result = compare([{**row, "grades": [{"authority": True, "scope": 1}]}],
                         [{**row, "grades": [{"authority": 1, "scope": 1}]}])
        self.assertEqual(result["changes"], {"conflict": {"grades": 1}})

    def test_page_digest_detects_same_length_replacement_and_labels_legacy_receipts(self):
        import hashlib

        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            page = directory / "muslim-page-0001.json"
            last = directory / "muslim-page-0002.json"
            requests = {}
            for index, path, body in ((1, page, b'[{"id":1}]'), (2, last, b'[]')):
                path.write_bytes(body)
                requests[path.name] = {"status": 200, "bytes": len(body),
                                       "path": f"/book/muslim/hadith?page={index}&pageSize=100",
                                       "sha256": hashlib.sha256(body).hexdigest()}

            self.assertEqual(read_pages(directory, "muslim", requests)[1]["pagesBoundToReceiptSHA256"], 2)
            page.write_bytes(b'[{"id":2}]')
            with self.assertRaisesRegex(ValueError, "checksum"):
                read_pages(directory, "muslim", requests)
            for receipt in requests.values():
                del receipt["sha256"]
            rows, evidence = read_pages(directory, "muslim", requests)
            self.assertEqual(rows, [{"id": 2}])
            self.assertEqual(evidence["apiReceiptVerification"], "path-status-size-only")

    def test_can_require_fawaz_metadata_name_without_claiming_authoritative_scope(self):
        import hashlib

        from compare_source_editions import audit, audit

        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            path = directory / "edition.json"
            data = {"metadata": {"sections": {}, "name": "Sahih Muslim"}, "hadiths": [
                {"hadithnumber": 1, "reference": {"book": 1, "hadith": 1}, "text": "a"}]}
            path.write_text(json.dumps(data))
            identity = {"provider": "fawaz", "collection": "muslim", "edition": "ara-muslim"}
            capture = {**identity, "revision": "revision", "complete": True, "path": path.name,
                       "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
            pair = {**identity, "api": capture, "dump": capture}
            self.assertEqual(audit(pair, directory)["scopeEvidence"], "manifest-attested")
            report = audit({**pair, "fawazMetadataName": "Sahih Muslim"}, directory)
            self.assertEqual(report["scopeEvidence"], "manifest-attested+fawaz-metadata-name")
            with self.assertRaisesRegex(ValueError, "metadata"):
                audit({**pair, "fawazMetadataName": "Sahih al-Bukhari"}, directory)
