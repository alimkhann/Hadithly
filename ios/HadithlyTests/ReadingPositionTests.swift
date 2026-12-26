import XCTest
@testable import Hadithly

final class ReadingPositionTests: XCTestCase {
    private func position(
        contentVersion: String = "cv1:content-a",
        layoutSignature: String = "ls1:layout-a",
        volumeId: String = "1",
        updatedAt: Double = 2_000
    ) -> ReadingPosition {
        ReadingPosition(
            anchor: .init(provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "50"),
            contentVersion: contentVersion,
            volumeId: volumeId,
            chapterId: "10",
            pageKey: "pg1:page-a",
            displayPageIndex: 2,
            rawPageOffset: 144.5,
            normalizedOffset: 0.375,
            layoutSignature: layoutSignature,
            updatedAt: updatedAt
        )
    }

    func testWireRoundTripUsesDoubleNumbers() throws {
        let data = try JSONEncoder().encode(position())
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Double, 1)
        XCTAssertEqual(object["displayPageIndex"] as? Double, 2)
        XCTAssertEqual(object["rawPageOffset"] as? Double, 144.5)
        XCTAssertEqual(try JSONDecoder().decode(ReadingPosition.self, from: data), position())
        XCTAssertEqual(position().convexWireValue["schemaVersion"] as? Double, 1)
        XCTAssertEqual(position().convexWireValue["displayPageIndex"] as? Double, 2)
    }

    func testDecoderRejectsAnUnsupportedVersion() throws {
        let data = try JSONEncoder().encode(position())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["schemaVersion"] = 2.0
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try JSONDecoder().decode(ReadingPosition.self, from: unsupported))
    }

    func testLayoutSignatureGoldenVectorAndPaginationChange() {
        let base = ReadingLayout(
            locale: "ur-PK",
            arabicVisible: true,
            translationVisible: true,
            arabicFontId: "noto-naskh-arabic",
            arabicFontSize: 26,
            widthClass: .compact,
            paginationVersion: 1
        )
        XCTAssertEqual(base.signature, "ls1:16d26ea0d358b9843eff2a8f80ed4ece08f9be8805156771f4e41c608a9539b4")
        let margins = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationMargin: 16, arabicMargin: 12)
        XCTAssertEqual(margins.signature, "ls1:15b60a09baf606c6101ef65b5fa32d5346c116d44463b592a9e05e8c31e7878f")
        let tracked = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationTracking: 8)
        let spaced = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationWordSpacing: 24)
        let justified = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationJustified: true)
        XCTAssertEqual(justified.signature, "ls1:2ecd596afab53619a75b90dac164bf227493847c6079313bfb34217c791581a6")
        XCTAssertTrue(justified.withPaginationVersion(2).translationJustified)
        let arabicJustified = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, arabicJustified: true)
        XCTAssertEqual(
            arabicJustified.signature, "ls1:c4587fe5b41fcbf06788dfc6d937458439f0709499fcc766b1fb4e8321398e40")
        XCTAssertTrue(arabicJustified.withPaginationVersion(2).arabicJustified)
        let arabicWords = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, arabicWordSpacing: 24)
        XCTAssertEqual(arabicWords.signature, "ls1:e373c261f45d59eeb23d570ee083cdff1741faddac95a6ad02bff544064937de")
        XCTAssertEqual(arabicWords.withPaginationVersion(2).arabicWordSpacing, 24)
        XCTAssertNotEqual(base.signature, spaced.signature)
        XCTAssertEqual(spaced.withPaginationVersion(2).translationWordSpacing, 24)
        XCTAssertNotEqual(base.signature, tracked.signature)
        XCTAssertEqual(tracked.withPaginationVersion(2).translationTracking, 8)
        XCTAssertNotEqual(base.signature, base.withPaginationVersion(2).signature)
    }

    func testLocalTypographySignatureMatchesSharedContract() {
        let baseline = ReadingLayout(locale: "en", arabicVisible: true, translationVisible: true, arabicFontId: "system", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1)
        let customized = ReadingLayout(locale: "en", arabicVisible: true, translationVisible: true, arabicFontId: "system", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, arabicBold: true, arabicSpacing: 20, translationBold: true, translationSpacing: -10)
        XCTAssertEqual(baseline.signature, "ls1:5c712743f74a29461b16e18b56b30ca851ae548aa96b8213235428997a018186")
        XCTAssertEqual(customized.signature, "ls1:469c56536ab40cd56cb81da4279b4d5574102b99fda4315c3da837e4cebbd1ea")
        let changedPage = customized.withPaginationVersion(2)
        XCTAssertTrue(changedPage.arabicBold)
        XCTAssertEqual(changedPage.arabicSpacing, 20)
        XCTAssertTrue(changedPage.translationBold)
        XCTAssertEqual(changedPage.translationSpacing, -10)
        let withMargin = ReadingLayout(locale: "en", arabicVisible: true, translationVisible: true, arabicFontId: "system", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationMargin: 12)
        XCTAssertEqual(withMargin.withPaginationVersion(2).translationMargin, 12)
        XCTAssertNotEqual(withMargin.signature, withMargin.withPaginationVersion(2).signature)
        XCTAssertNotEqual(withMargin.signature, ReadingLayout(locale: "en", arabicVisible: true, translationVisible: true, arabicFontId: "system", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1).signature)
        let withArabicMargin = ReadingLayout(locale: "en", arabicVisible: true, translationVisible: true, arabicFontId: "system", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, arabicMargin: 12)
        XCTAssertNotEqual(withArabicMargin.signature, withMargin.signature)
        XCTAssertEqual(withArabicMargin.withPaginationVersion(2).arabicMargin, 12)
    }

    func testOldGeometryAndTranslationSizeUseSemanticAnchorWithoutRewritingPosition() {
        let small = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationFontSize: 14)
        let large = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationFontSize: 22)
        let otherFont = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationFontSize: 22, translationFontId: "literata")
        XCTAssertNotEqual(small.signature, large.signature)
        XCTAssertNotEqual(large.signature, otherFont.signature)
        XCTAssertEqual(otherFont.signature, "ls1:8cc7438e3f746be405f64554287b0ced2c93551bc2f2f2b951b9b147a52616b0")
        XCTAssertEqual(otherFont.withPaginationVersion(2).translationFontId, "literata")
        XCTAssertEqual(large.withPaginationVersion(2).translationFontSize, 22)
        let legacy = position(layoutSignature: "ls1:7bfbec6f3b66f12f662f28de140565cff6e4b521c0cd3f1c6deac9fb49b31b0d")
        let page = ReadingPositionPage(pageKey: legacy.pageKey, displayPageIndex: legacy.displayPageIndex, anchors: [.init(anchor: legacy.anchor, volumeId: "1", chapterId: "10")])
        for signature in [small.signature, large.signature, otherFont.signature] {
            let result = ReadingPositionResolver.resolve(legacy, topology: .init(contentVersion: legacy.contentVersion, layoutSignature: signature, pages: [page]))
            XCTAssertEqual(result.kind, .semantic)
            XCTAssertEqual(result.anchor, legacy.anchor)
            XCTAssertEqual(result.normalizedOffset, legacy.normalizedOffset)
            XCTAssertEqual(result.rawPageOffset, 0)
        }
        XCTAssertEqual(legacy.rawPageOffset, 144.5)
    }

    func testContentAndLayoutChangesUseSemanticAnchor() {
        let page = ReadingPositionPage(
            pageKey: "pg1:page-a",
            displayPageIndex: 4,
            anchors: [.init(anchor: position().anchor, volumeId: "1", chapterId: "10")]
        )
        let changedContent = ReadingPositionResolver.resolve(
            position(),
            topology: .init(contentVersion: "cv1:content-b", layoutSignature: "ls1:layout-a", pages: [page])
        )
        let changedLayout = ReadingPositionResolver.resolve(
            position(),
            topology: .init(contentVersion: "cv1:content-a", layoutSignature: "ls1:layout-b", pages: [page])
        )
        XCTAssertEqual(changedContent.kind, .semantic)
        XCTAssertEqual(changedContent.displayPageIndex, 4)
        XCTAssertEqual(changedContent.normalizedOffset, 0.375)
        XCTAssertEqual(changedLayout.kind, .semantic)
    }

    func testMissingAnchorChoosesNearestAndResetsOffset() {
        let anchors = ["1", "49", "80"].map {
            ReadingPositionAnchorLocation(
                anchor: .init(provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: $0),
                volumeId: $0 == "1" ? "1" : "2",
                chapterId: nil
            )
        }
        let resolved = ReadingPositionResolver.resolve(
            position(volumeId: "2"),
            topology: .init(
                contentVersion: "changed",
                layoutSignature: "changed",
                pages: [.init(pageKey: "pg1:new", displayPageIndex: 3, anchors: anchors)]
            )
        )
        XCTAssertEqual(resolved.kind, .nearest)
        XCTAssertEqual(resolved.anchor?.providerHadithId, "49")
        XCTAssertEqual(resolved.normalizedOffset, 0)
    }

    func testLegacyGuestProgressMigratesAtOffsetZero() {
        let legacy = GuestReadingProgressDraft(
            collectionSlug: "bukhari",
            collectionName: "Bukhari",
            hadithId: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            volumeId: "2",
            hadithNumber: "57",
            updatedAt: Date(timeIntervalSince1970: 5)
        )
        let migrated = legacy.readingPosition
        XCTAssertEqual(migrated?.anchor.providerHadithId, "57")
        XCTAssertEqual(migrated?.volumeId, "2")
        XCTAssertEqual(migrated?.rawPageOffset, 0)
        XCTAssertEqual(migrated?.updatedAt, 5_000)
        XCTAssertNotNil(ReadingPosition.legacy(
            collectionSlug: "muslim",
            providerHadithId: "0",
            volumeId: "1",
            updatedAt: 5_000
        ))
    }

    @MainActor
    func testGuestProgressKeepsSavedCurrentAcrossFolderChangesAndSyncClaim() throws {
        let store = GuestDataStore(inMemory: true)
        let library = UserLibraryModel(guestData: store)
        let id = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        store.addBookmark(draft: .init(hadithId: id, createdAt: .now, collectionSlug: "bukhari"))
        let ref = HadithRef(
            hadithId: id, collectionSlug: "bukhari", collectionName: "Bukhari", volumeId: "1",
            hadithNumber: "50", arabicText: "", englishText: nil, referenceDisplay: "Bukhari 50"
        )

        library.saveProgress(position(), ref: ref)
        XCTAssertTrue(library.isBookmarked(hadithId: id))
        let saved = library.savedItems
        library.saveProgress(position(updatedAt: 3_000), ref: ref)
        library.saveProgress(position(updatedAt: 1_000), ref: ref)
        XCTAssertEqual(library.continueReading?.position, position(updatedAt: 3_000))
        XCTAssertEqual(library.savedItems, saved)
        XCTAssertEqual(library.loadState, .ready)
        XCTAssertFalse(library.lastWriteFailed)

        let folder = try XCTUnwrap(store.createSavedFolder(name: "Study"))
        store.assignSavedFolder(hadithId: id, folderLocalId: folder.localId)
        library.saveProgress(position(updatedAt: 4_000), ref: ref)
        XCTAssertEqual(library.savedItems.first?.folderId, folder.localId)
        XCTAssertEqual(library.folders.first?.id, folder.localId)

        try store.claimGuestForSync(.init(key: "owner-a", subject: "subject-a"))
        library.saveProgress(position(updatedAt: 5_000), ref: ref)
        XCTAssertTrue(library.savedItems.isEmpty)
        XCTAssertTrue(library.folders.isEmpty)
        XCTAssertEqual(library.continueReading?.position, position(updatedAt: 5_000))
    }

    func testGuestMergeCarriesTheCompleteNewestV1Position() {
        let older = position(updatedAt: 1_000)
        let newer = position(contentVersion: "cv1:content-b", updatedAt: 2_000)
        let payload = GuestMergePlanner.makePayload(
            bookmarks: [],
            notes: [],
            progress: [
                GuestReadingProgressDraft(
                    collectionSlug: "bukhari",
                    collectionName: "Bukhari",
                    hadithId: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
                    updatedAt: Date(timeIntervalSince1970: 1),
                    position: older
                ),
                GuestReadingProgressDraft(
                    collectionSlug: "bukhari",
                    collectionName: "Bukhari",
                    hadithId: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
                    updatedAt: Date(timeIntervalSince1970: 2),
                    position: newer
                ),
            ]
        )
        XCTAssertEqual(payload.readingProgress, [.current(newer)])
    }

    func testTargetResolverRestoresOnlyTheMatchingPrivatePosition() {
        let restored = ReaderTargetResolver.resolve(.init(
            source: .continueReading,
            collectionSlug: "bukhari",
            hadithNumber: "1",
            position: position()
        ))
        XCTAssertEqual(restored.hadithNumber, "50")
        XCTAssertEqual(restored.position?.normalizedOffset, 0.375)

        let publicTarget = ReaderTargetResolver.resolve(.init(
            source: .today,
            collectionSlug: "muslim",
            hadithNumber: "7",
            position: position()
        ))
        XCTAssertEqual(publicTarget.hadithNumber, "7")
        XCTAssertNil(publicTarget.position)
        let sameCollectionDaily = ReaderTargetResolver.resolve(
            .init(
                source: .today, collectionSlug: "bukhari", hadithNumber: "7", position: position()))
        XCTAssertEqual(sameCollectionDaily.hadithNumber, "7")
        XCTAssertNil(sameCollectionDaily.position)
    }
}
