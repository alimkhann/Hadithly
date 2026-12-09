import ConvexMobile
import XCTest
@testable import Hadithly

final class ReaderModelsTests: XCTestCase {
    func testUnifiedReadingFallbackPreservesLanguageAndBoundsReads() async throws {
        struct Vector: Decodable {
            let name: String, locale: String, primary: String, outcome: String
            let allowFallback: Bool
            let candidates: [[String]]
            let reads: [String]
        }
        let url = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: "unified-reading-selection", withExtension: "json"))
        for test in try JSONDecoder().decode([Vector].self, from: Data(contentsOf: url)) {
            var reads: [String] = []
            let choices = test.candidates.map { row in
                LayeredLocalePage.Coverage(
                    manifestSHA256: row[1], locale: row[0], editionId: row[1],
                    publisher: "Test publisher", revision: "1", passageCount: 1)
            }
            let outcome: String
            do {
                (outcome, _) = try await PublishedReadingPolicy.read(
                    locale: test.locale,
                    allowFallback: test.allowFallback, inventory: { choices },
                    fetch: { candidate in
                        let digest = candidate?.id ?? test.primary
                        reads.append(digest)
                        let row = try XCTUnwrap(test.candidates.first { $0[1] == digest })
                        if row[2] == "missingText" { throw VerifiedPublishedOmission(digest: digest) }
                        if row[2] != "ready" { throw NSError(domain: row[2], code: 1) }
                        return "ready"
                    })
            } catch is VerifiedPublishedOmission { outcome = "missingText" } catch {
                outcome = (error as NSError).domain
            }
            XCTAssertEqual(outcome, test.outcome, test.name)
            XCTAssertEqual(reads, test.reads, test.name)
        }
    }

    func testLibraryGroupsVerifiedWorksWithoutChangingEditionRoutes() throws {
        let groups = LibraryEditionGroup.visible([
            ("bukhari", "Sahih al-Bukhari"),
            ("hadeethenc", "HadeethEnc curated collection"),
            ("samt-bukhari", "Samt Bukhari, Sultaniyya edition"),
            ("hadeethenc", "Duplicate curated row"),
            ("fawaz-ara-bukhari1", "Sahih al-Bukhari"),
            ("mhashim6-bukhari", "Sahih al-Bukhari"),
            ("fawaz-ara-bukhari", "Sahih al-Bukhari"),
            ("unknown-bukhari", "Sahih al-Bukhari"),
        ])
        XCTAssertEqual(groups.map(\.id), ["bukhari", "hadeethenc", "unknown-bukhari"])
        let selected = try XCTUnwrap(LibraryEditionGroup.selection(of: "samt-bukhari", in: groups))
        XCTAssertEqual(selected.edition.slug, "samt-bukhari")
        XCTAssertEqual(selected.edition.name, "Samt Bukhari, Sultaniyya edition")
        XCTAssertEqual(selected.coverSlug, "bukhari")
        let plain = try XCTUnwrap(LibraryEditionGroup.selection(of: "fawaz-ara-bukhari1", in: groups))
        let original = try XCTUnwrap(LibraryEditionGroup.selection(of: "fawaz-ara-bukhari", in: groups))
        XCTAssertTrue(plain.edition.isUnvocalizedFawaz)
        XCTAssertFalse(original.edition.isUnvocalizedFawaz)
        XCTAssertNotEqual(plain.edition.slug, original.edition.slug)
    }

    func testLibraryDefaultUsesOnlyVisibleOriginalFawazWithoutChangingOtherRoutes() throws {
        let legacy = ("bukhari", "Sahih al-Bukhari")
        let samt = ("samt-bukhari", "Samt Bukhari")
        let unvocalized = ("fawaz-ara-bukhari1", "Fawaz Bukhari without diacritics")
        let original = ("fawaz-ara-bukhari", "Fawaz Bukhari")
        let unreviewed = ("fawaz-ara-bukhari-future", "Unreviewed alias")
        let rows = [legacy, samt, unvocalized, original, unreviewed]
        let visible = LibraryEditionGroup.visible(rows)
        let bukhari = try XCTUnwrap(visible.first)
        XCTAssertEqual(bukhari.id, legacy.0)
        XCTAssertEqual(bukhari.primary.slug, legacy.0)
        XCTAssertEqual(bukhari.readingEdition.slug, original.0)
        XCTAssertEqual(LibraryEditionGroup.selection(of: legacy.0, in: visible)?.edition.slug, legacy.0)
        XCTAssertEqual(LibraryEditionGroup.selection(of: samt.0, in: visible)?.edition.slug, samt.0)
        XCTAssertEqual(visible.count, 2)

        let afterWithdrawal = LibraryEditionGroup.visible([legacy, samt, unvocalized, unreviewed])
        XCTAssertEqual(afterWithdrawal.first?.id, bukhari.id)
        XCTAssertEqual(afterWithdrawal.first?.readingEdition.slug, legacy.0)
        XCTAssertNil(LibraryEditionGroup.selection(of: original.0, in: afterWithdrawal))
        XCTAssertEqual(LibraryEditionGroup.visible([unvocalized]).first?.readingEdition.slug, unvocalized.0)
    }

    func testLibrarySelectionDoesNotResurfaceAnEditionRemovedFromTheVisibleCatalog() {
        let phase = LibraryEditionGroup.visible([("fawaz-ara-malik", "Muwatta")])
        XCTAssertEqual(phase.first?.primary.slug, "fawaz-ara-malik")
        XCTAssertNil(LibraryEditionGroup.selection(of: "samt-muwatta-malik", in: phase))

        let next = LibraryEditionGroup.visible([("samt-muwatta-malik", "Muwatta Malik, Yahya recension")])
        XCTAssertEqual(next.first?.id, phase.first?.id)
        XCTAssertEqual(next.first?.primary.slug, "samt-muwatta-malik")
        XCTAssertNil(LibraryEditionGroup.selection(of: "fawaz-ara-malik", in: next))
    }

    func testLibraryPreservesBothCatalogPaginationInputsWhenRowsCollapse() {
        let groups = LibraryEditionGroup.visible([
            ("muslim", "Sahih Muslim"), ("samt-muslim", "Sahih Muslim, Turkish edition"),
            ("fawaz-ara-muslim", "Sahih Muslim"),
        ])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.routeSlugs, ["muslim", "samt-muslim", "fawaz-ara-muslim"])
        XCTAssertEqual(LibraryEditionGroup.layeredCursor("next", after: 0, groupCount: groups.count), "next")
        XCTAssertNil(LibraryEditionGroup.layeredCursor("next", after: 0, groupCount: 2))
        XCTAssertNil(LibraryEditionGroup.layeredCursor("next", after: -1, groupCount: 0))
    }

    func testReaderHadithInternalIdShape() throws {
        let json = """
        {
          "_id": "abc123",
          "provider": "sunnah_now",
          "canonicalId": "sunnah_now:bukhari:7",
          "providerHadithId": "7",
          "collectionSlug": "bukhari",
          "volumeId": "1",
          "arabicText": "نَمَّ",
          "englishText": "Deeds are by intentions.",
          "narrator": "Umar ibn al-Khattab",
          "referenceDisplay": "Sahih al-Bukhari · Hadith 7",
          "collectionName": "Sahih al-Bukhari",
          "chapterName": "Revelation",
          "authenticity": {
            "kind": "collection_scope",
            "normalizedGrade": "sahih",
            "claimScope": "collection",
            "sourceLabel": "Documented Sahih collection",
            "sourceName": "Sunnah.now",
            "sourceUrl": "https://sunnah.now/bukhari/about",
            "verificationMethod": "manual_collection_mapping"
          }
        }
        """
        let hadith = try JSONDecoder().decode(ReaderHadith.self, from: Data(json.utf8))
        XCTAssertEqual(hadith.internalId, "sunnah_now:bukhari:7")
        XCTAssertEqual(hadith.volumeId, "1")
        XCTAssertEqual(hadith.authenticity.displayLabel, "Sahih collection scope · Sunnah.now")
    }

    func testReaderPageDecodes() throws {
        let json = """
        {
          "items": [{
            "_id": "abc123",
            "provider": "sunnah_now",
            "canonicalId": "sunnah_now:bukhari:7",
            "providerHadithId": "7",
            "collectionSlug": "bukhari",
            "arabicText": "نَمَّ",
            "referenceDisplay": "Sahih al-Bukhari · Hadith 7",
            "collectionName": "Sahih al-Bukhari",
            "authenticity": {
              "kind": "collection_scope",
              "normalizedGrade": "sahih",
              "claimScope": "collection",
              "sourceLabel": "Documented Sahih collection",
              "sourceName": "Sunnah.now",
              "sourceUrl": "https://sunnah.now/bukhari/about",
              "verificationMethod": "manual_collection_mapping"
            }
          }],
          "page": 2,
          "pageSize": 8,
          "totalPages": 9,
          "hasMore": true
        }
        """
        let page = try JSONDecoder().decode(ReaderPageResult.self, from: Data(json.utf8))
        XCTAssertEqual(page.items.count, 1)
        XCTAssertEqual(page.page, 2)
        XCTAssertEqual(page.totalPages, 9)
        XCTAssertTrue(page.hasMore)
    }

    func testOutlineDecodes() throws {
        let json = """
        {
          "volumes": [
            { "volumeId": "1", "title": "Volume 1", "firstChapterTitle": "Revelation", "hadithCount": 100 }
          ]
        }
        """
        let outline = try JSONDecoder().decode(CollectionOutlineResult.self, from: Data(json.utf8))
        XCTAssertEqual(outline.volumes.count, 1)
        XCTAssertEqual(outline.volumes[0].volumeId, "1")
    }

    func testDailyHadithDecodesCanonicalIdentityAndCollectionScope() throws {
        let json = """
        {
          "_id": "daily1",
          "provider": "sunnah_now",
          "canonicalId": "sunnah_now:bukhari:25",
          "providerHadithId": "25",
          "collectionSlug": "bukhari",
          "collectionName": "Sahih al-Bukhari",
          "volumeId": "1",
          "arabicText": "نص",
          "englishText": "Text",
          "referenceDisplay": "Sahih al-Bukhari · Hadith 25",
          "authenticity": {
            "kind": "collection_scope",
            "normalizedGrade": "sahih",
            "claimScope": "collection",
            "sourceLabel": "Documented Sahih collection",
            "sourceName": "Sunnah.now",
            "sourceUrl": "https://sunnah.now/bukhari/about",
            "verificationMethod": "manual_collection_mapping"
          }
        }
        """

        let daily = try JSONDecoder().decode(DailyHadith.self, from: Data(json.utf8))
        XCTAssertEqual(daily.canonicalId, "sunnah_now:bukhari:25")
        XCTAssertEqual(daily.authenticity.claimScope, "collection")
        XCTAssertEqual(daily.authenticity.displayLabel, "Sahih collection scope · Sunnah.now")
    }

    func testTranslationDecodes() throws {
        let json = """
        {
          "translationId": "tx1",
          "translation": "Die Taten richten sich nach den Absichten.",
          "confidence": 0.9,
          "riskFlags": [],
          "glossaryNotes": ["niyya = Absicht"],
          "source": "gemini_ai",
          "sourceLabel": "AI",
          "aiModel": "gemini-2.5-flash-lite",
          "groundingUsed": true,
          "citations": [{ "url": "https://sunnah.now/bukhari:1", "title": "Sunnah.now", "domain": "sunnah.now" }],
          "sourceReferenceUrl": "https://sunnah.now/bukhari:1",
          "cached": false
        }
        """
        let translation = try JSONDecoder().decode(ReaderTranslation.self, from: Data(json.utf8))
        XCTAssertEqual(translation.translationId, "tx1")
        XCTAssertEqual(translation.citations.count, 1)
        XCTAssertEqual(translation.citations[0].domain, "sunnah.now")
        XCTAssertEqual(translation.sourceLabel, "AI")
    }

    func testSubmissionVerdictDecodesAndCollectsReviewNotes() throws {
        let json = """
        {
          "submissionId": "submission1",
          "status": "needs_admin",
          "aiReview": {
            "model": "gemini-2.5-flash-lite",
            "score": 0.72,
            "riskFlags": ["ambiguous pronoun"],
            "missingMeaning": ["chain attribution"],
            "addedMeaning": [],
            "glossaryIssues": ["use an established rendering"],
            "recommendation": "admin_review"
          }
        }
        """
        let result = try JSONDecoder().decode(
            TranslationSubmissionResult.self,
            from: Data(json.utf8)
        )
        XCTAssertEqual(result.status, "needs_admin")
        XCTAssertEqual(result.aiReview.recommendation, "admin_review")
        XCTAssertEqual(
            result.aiReview.reviewNotes,
            [
                "ambiguous pronoun",
                "Missing meaning: chain attribution",
                "Terminology: use an established rendering",
            ]
        )
    }

    func testTranslationFailureClassification() {
        XCTAssertEqual(
            TranslationFailure(message: "AI_GENERATION_QUOTA_EXCEEDED"),
            .quotaExceeded
        )
        XCTAssertEqual(
            TranslationFailure(message: "Unauthenticated: this function requires a signed-in user"),
            .requiresSignIn
        )
        XCTAssertEqual(
            TranslationFailure(message: "Gemini returned an empty translation"),
            .failed("Gemini returned an empty translation")
        )
    }

    func testServerErrorMessageExtraction() {
        let error = ClientError.ServerError(msg: "AI_GENERATION_QUOTA_EXCEEDED")
        XCTAssertEqual(ReaderModels.errorMessage(of: error), "AI_GENERATION_QUOTA_EXCEEDED")
    }

    func testCollectionListMatchesBackendOrder() {
        XCTAssertEqual(
            ReaderModels.collections.map(\.slug),
            ["bukhari", "muslim", "sunan-nasai", "abu-dawood", "tirmidhi", "ibn-majah", "mishkat-al-masabih"]
        )
    }
}
