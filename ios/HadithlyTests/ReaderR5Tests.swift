import ClerkConvex
import ConvexMobile
import XCTest
@testable import Hadithly

/// R5: canonical-URL builder, copy formatter, chapter-outline decoding, and
/// jump-to-reference validation. The builder round-trips through
/// `CanonicalHadithLink.parse` so share output and inbound routing can never
/// disagree.
final class ReaderR5Tests: XCTestCase {
    // MARK: - Canonical URL builder

    func testCanonicalURLBuilderProducesCleanURL() {
        let url = ReaderShare.canonicalURL(collectionSlug: "bukhari", providerHadithId: "57", provider: "sunnah_now")
        XCTAssertEqual(url?.absoluteString, "https://hadithly.app/hadith/sunnah_now/bukhari/57")
    }

    func testCanonicalURLBuilderRoundTripsThroughParser() {
        for (slug, number) in [("bukhari", "57"), ("muslim", "4.5"), ("muslim", "0"), ("sunan-nasai", "1000")] {
            let url = ReaderShare.canonicalURL(collectionSlug: slug, providerHadithId: number, provider: "sunnah_now")
            XCTAssertNotNil(url, "\(slug)/\(number)")
            let parsed = url.flatMap { CanonicalHadithLink.parse($0) }
            XCTAssertEqual(parsed?.collectionSlug, slug)
            XCTAssertEqual(parsed?.providerHadithId, number)
        }
    }

    func testCanonicalURLBuilderRejectsMalformedInput() {
        XCTAssertNil(
            ReaderShare.canonicalURL(collectionSlug: "Bukhari", providerHadithId: "57", provider: "sunnah_now"))
        XCTAssertNil(ReaderShare.canonicalURL(collectionSlug: "", providerHadithId: "57", provider: "sunnah_now"))
        XCTAssertNil(ReaderShare.canonicalURL(collectionSlug: "bukhari", providerHadithId: "0", provider: "sunnah_now"))
        XCTAssertNil(
            ReaderShare.canonicalURL(collectionSlug: "bukhari", providerHadithId: ".5", provider: "sunnah_now"))
        XCTAssertNil(
            ReaderShare.canonicalURL(collectionSlug: "bukhari", providerHadithId: "57.", provider: "sunnah_now"))
        XCTAssertNil(
            ReaderShare.canonicalURL(collectionSlug: "bukhari", providerHadithId: "abc", provider: "sunnah_now"))
        XCTAssertNil(ReaderShare.canonicalURL(collectionSlug: "bukhari", providerHadithId: "", provider: "sunnah_now"))
    }

    // MARK: - Copy formatter

    @MainActor
    func testShareRetainsExactSourceThroughGuestSavedAndPendingRoute() throws {
        let library = UserLibraryModel(guestData: GuestDataStore(inMemory: true))
        let second = hadith(provider: "sunnah_com", number: "713", text: "Another provider")
        let url = try XCTUnwrap(ReaderShare.canonicalURL(for: second))
        XCTAssertEqual(url.absoluteString, "https://hadithly.app/hadith/sunnah_com/bukhari/713")
        let ref = HadithRef(
            hadithId: second._id, collectionSlug: second.collectionSlug, collectionName: "Custom edition",
            volumeId: second.volumeId, hadithNumber: second.providerHadithId, arabicText: second.arabicText,
            englishText: second.englishText, referenceDisplay: second.referenceDisplay, provider: second.provider)
        XCTAssertTrue(library.saveNote(ref, content: "Private note"))
        let saved = try XCTUnwrap(library.savedItems.first?.hadith)
        XCTAssertEqual(ReaderShare.canonicalURL(for: saved), url)
        let first = hadith(number: "713")
        XCTAssertEqual(saved.previewCanonicalId, second.canonicalId)
        XCTAssertNil(saved.previewSource(in: [first]))
        XCTAssertEqual(saved.previewSource(in: [first, second]), second)
        var unknown = saved
        unknown.provider = nil
        XCTAssertNil(ReaderShare.canonicalURL(for: unknown))
    }

    @MainActor
    func testColdAndWarmRouterOpenOnlyTheRequestedProvider() async throws {
        let first = hadith(number: "713")
        let second = hadith(provider: "sunnah_com", number: "713", text: "Another provider")
        let router = LinkRouter()
        for (source, returned) in [
            (second, [second]), (first, [first]), (second, [first]), (second, [first, second]),
            (second, [second, first]),
        ] {
            XCTAssertTrue(router.handle(try XCTUnwrap(ReaderShare.canonicalURL(for: source))))
            let route = ReaderOpenTarget.link(try XCTUnwrap(router.consumePending()))
            let target = try XCTUnwrap(route.dailyTarget)
            XCTAssertEqual(route.source, .canonicalLink)
            XCTAssertEqual(target.canonicalId, source.canonicalId)
            let reader = ReaderModel(
                convex: ConvexClientWithAuth(
                    deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider()),
                collectionSlug: route.slug, collectionName: route.name, language: "ar", isSignedIn: { false },
                openHadithNumber: route.hadithNumber, targetSource: route.source)
            defer { reader.stop() }
            reader.dailyTarget = target
            reader.outlineFetchForUITest = {
                CollectionOutlineResult(volumes: [.init(volumeId: "2", title: "Volume 2", hadithCount: 713)])
            }
            reader.pageFetchForUITest = { _, _, number in
                XCTAssertEqual(number, "713")
                return ReaderPageResult(
                    items: returned, page: 1, pageSize: returned.count, totalPages: 1, hasMore: false,
                    contentVersion: "cv1:shared", paginationVersion: 1, pageKey: "pg1:shared")
            }
            reader.start()
            let deadline = ContinuousClock.now + .seconds(5)
            while reader.phase == .loadingOutline, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            if returned == [source] {
                XCTAssertEqual(reader.phase, .reading)
                XCTAssertEqual(reader.currentPageHadiths.first?.englishText, source.englishText)
            } else {
                XCTAssertEqual(reader.phase, .failed(.page))
                XCTAssertTrue(reader.currentPageHadiths.isEmpty)
            }
        }
    }

    func testMismatchedAndUnmappedRowsHaveNoShareLink() {
        XCTAssertNil(ReaderShare.canonicalURL(for: hadith(provider: "sunnah_com", canonical: "sunnah_now:bukhari:57")))
        XCTAssertNil(ReaderShare.canonicalURL(for: hadith(provider: "layered")))
    }

    private func hadith(
        provider: String = "sunnah_now", number: String = "57", text: String = "Deeds are by intentions.",
        canonical: String? = nil
    ) -> ReaderHadith {
        ReaderHadith(
            _id: provider,
            provider: provider,
            canonicalId: canonical ?? "\(provider):bukhari:\(number)",
            providerHadithId: number,
            collectionSlug: "bukhari",
            volumeId: "2",
            chapterId: nil,
            arabicText: "نَصّ الحديث",
            englishText: text,
            narrator: nil,
            referenceDisplay: "Sahih al-Bukhari · Hadith \(number)",
            collectionName: "Sahih al-Bukhari",
            chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "collection_scope",
                normalizedGrade: "sahih",
                claimScope: "collection",
                sourceLabel: "Documented Sahih collection",
                sourceName: "Sunnah.now",
                sourceUrl: "https://sunnah.now/bukhari/about",
                verificationMethod: "manual_collection_mapping"
            )
        )
    }

    func testLocalizedCopyKeepsOpaqueBodyAndFolderNames() {
        let opaque = "Original %lld %@ اسم"
        for tag in ["en","ar","ru","kk","ky","uz","tr","id","ur","fr","es-419","pt-BR","sw","hi","bn"] {
            let locale = Locale(identifier: tag)
            let copied = ReaderShare.copyText(for: hadith(), arabicVisible: true, translationVisible: true, translationText: opaque, translationIsAI: true, locale: locale)
            XCTAssertTrue(copied.hasPrefix("نَصّ الحديث\n\n" + opaque + "\n\n"), tag)
            XCTAssertTrue(copied.contains("Sahih al-Bukhari")); XCTAssertTrue(copied.contains("Sunnah.now"))
            XCTAssertEqual(savedFolderFilterTitle(opaque, locale: locale), opaque)
            XCTAssertEqual(savedFolderFilterTitle("All folders", locale: locale), "All folders")
            XCTAssertEqual(savedFolderFilterTitle(nil, locale: locale), AppLocalization.string("All folders", locale: locale))
            let line = CopyAttribution.line(collection: opaque, id: "4.5", source: opaque, isAI: false, locale: locale)
            XCTAssertTrue(line.contains(opaque)); XCTAssertTrue(line.contains("4.5"))
        }
    }

    func testCopyArabicOnly() {
        let text = ReaderShare.copyText(
            for: hadith(),
            arabicVisible: true,
            translationVisible: false,
            translationText: nil,
            translationIsAI: false,
            locale: Locale(identifier: "en")
        )
        XCTAssertEqual(text, "نَصّ الحديث\n\n— Sahih al-Bukhari · Hadith 57 · Sunnah.now")
    }

    func testCopyMixedArabicAndProviderEnglish() {
        let text = ReaderShare.copyText(
            for: hadith(),
            arabicVisible: true,
            translationVisible: true,
            translationText: "Deeds are by intentions.",
            translationIsAI: false,
            locale: Locale(identifier: "en")
        )
        XCTAssertEqual(
            text,
            "نَصّ الحديث\n\nDeeds are by intentions.\n\n— Sahih al-Bukhari · Hadith 57 · Sunnah.now"
        )
    }

    func testCopyAddsAILabelOnlyForAITranslations() {
        let ai = ReaderShare.copyText(
            for: hadith(),
            arabicVisible: true,
            translationVisible: true,
            translationText: "Taten richten sich nach Absichten.",
            translationIsAI: true,
            locale: Locale(identifier: "en")
        )
        XCTAssertTrue(ai.hasSuffix("· AI translation"), ai)

        let provider = ReaderShare.copyText(
            for: hadith(),
            arabicVisible: true,
            translationVisible: true,
            translationText: "Deeds are by intentions.",
            translationIsAI: false,
            locale: Locale(identifier: "en")
        )
        XCTAssertFalse(provider.contains("AI translation"), provider)
    }

    func testCopySelectionUsesVisibleBodyAndItsActualProvenance() {
        let row = hadith()
        let ai = ReaderTranslation(
            translationId: "ai", translation: "Generated", confidence: nil, riskFlags: [], glossaryNotes: [],
            source: "gemini_ai", sourceLabel: "Hadithly AI", aiModel: nil, groundingUsed: false, citations: [],
            sourceReferenceUrl: nil, cached: true)
        let locale = Locale(identifier: "en")
        func visible(_ language: String, _ enabled: Bool) -> ReaderCopyTranslation? {
            ReaderShare.visibleTranslation(
                for: row, language: language, visible: enabled, loaded: ai,
                curated: nil, draft: nil, opened: nil, now: 1, locale: locale)
        }
        XCTAssertEqual(visible("en", true), .init(text: row.englishText!, source: "Sunnah.now", isAI: false))
        XCTAssertEqual(visible("ru", true), .init(text: "Generated", source: "Hadithly AI", isAI: true))
        XCTAssertNil(visible("ru", false))
        XCTAssertNil(visible("ar", true))
        XCTAssertEqual(
            CopyAttribution.line(collection: "Book", id: nil, source: "Publisher", isAI: false, locale: locale),
            "— Book · Publisher")
        XCTAssertTrue(
            row.matchesSavedEntry(id: "sunnah_now", collection: "bukhari", number: "57", provider: "sunnah_now"))
        XCTAssertFalse(
            row.matchesSavedEntry(id: "sunnah_now", collection: "muslim", number: "57", provider: "sunnah_now"))
        XCTAssertFalse(
            row.matchesSavedEntry(id: "sunnah_now", collection: "bukhari", number: "57", provider: "sunnah_com"))
        XCTAssertFalse(row.matchesSavedEntry(id: "different", collection: "bukhari", number: "57", provider: nil))
    }

    func testCopyNeverIncludesURL() {
        let text = ReaderShare.copyText(
            for: hadith(),
            arabicVisible: true,
            translationVisible: true,
            translationText: "Deeds are by intentions.",
            translationIsAI: false,
            locale: Locale(identifier: "en")
        )
        XCTAssertFalse(text.contains("hadithly.app"))
        XCTAssertFalse(text.contains("https://"))
    }

    func testCopyTranslationOnlyOmitsArabic() {
        let text = ReaderShare.copyText(
            for: hadith(),
            arabicVisible: false,
            translationVisible: true,
            translationText: "Deeds are by intentions.",
            translationIsAI: false,
            locale: Locale(identifier: "en")
        )
        XCTAssertEqual(text, "Deeds are by intentions.\n\n— Sahih al-Bukhari · Hadith 57 · Sunnah.now")
    }

    // MARK: - Chapter decoding

    func testChapterDecodeWithDoubleCounts() throws {
        let json = """
        {
          "volumes": [
            {
              "volumeId": "1",
              "title": "Volume 1",
              "firstChapterTitle": "Revelation",
              "hadithCount": 7.0,
              "chapters": [
                {
                  "chapterId": "1",
                  "title": "Revelation",
                  "arabicTitle": "كتاب بدء الوحي",
                  "hadithCount": 7.0,
                  "firstProviderHadithId": "1"
                }
              ]
            }
          ]
        }
        """
        let outline = try JSONDecoder().decode(CollectionOutlineResult.self, from: Data(json.utf8))
        XCTAssertEqual(outline.volumes.count, 1)
        XCTAssertEqual(outline.volumes[0].hadithCount, 7)
        let chapters = try XCTUnwrap(outline.volumes[0].chapters)
        XCTAssertEqual(chapters.count, 1)
        XCTAssertEqual(chapters[0].chapterId, "1")
        XCTAssertEqual(chapters[0].title, "Revelation")
        XCTAssertEqual(chapters[0].arabicTitle, "كتاب بدء الوحي")
        XCTAssertEqual(chapters[0].hadithCount, 7)
        XCTAssertEqual(chapters[0].firstProviderHadithId, "1")
    }

    func testChapterMissingKeepsPreR5BackCompat() throws {
        let json = """
        {
          "volumes": [
            { "volumeId": "1", "title": "Volume 1", "firstChapterTitle": "Revelation", "hadithCount": 100 }
          ]
        }
        """
        let outline = try JSONDecoder().decode(CollectionOutlineResult.self, from: Data(json.utf8))
        XCTAssertEqual(outline.volumes.count, 1)
        XCTAssertNil(outline.volumes[0].chapters)
    }

    func testChapterWithoutIdDecodes() throws {
        let json = """
        {
          "volumes": [
            {
              "volumeId": "2",
              "title": "Volume 2",
              "hadithCount": 51,
              "chapters": [
                { "title": "Belief", "hadithCount": 51, "firstProviderHadithId": "8" }
              ]
            }
          ]
        }
        """
        let outline = try JSONDecoder().decode(CollectionOutlineResult.self, from: Data(json.utf8))
        let chapters = try XCTUnwrap(outline.volumes[0].chapters)
        XCTAssertNil(chapters[0].chapterId)
        XCTAssertNil(chapters[0].arabicTitle)
        XCTAssertEqual(chapters[0].firstProviderHadithId, "8")
    }

    // MARK: - Jump validation

    func testJumpValidationAcceptsWellFormedNumbers() {
        XCTAssertTrue(ReaderShare.isValidReferenceNumber("57"))
        XCTAssertTrue(ReaderShare.isValidReferenceNumber("1"))
        XCTAssertTrue(ReaderShare.isValidReferenceNumber("4.5"))
    }

    func testJumpValidationRejectsMalformedNumbers() {
        for bad in ["0", ".5", "57.", "abc", "", "0.5", "57abc", " 57"] {
            XCTAssertFalse(ReaderShare.isValidReferenceNumber(bad), "should reject \(bad)")
        }
    }
}
