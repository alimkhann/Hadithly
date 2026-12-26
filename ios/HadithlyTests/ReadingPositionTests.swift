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
        XCTAssertEqual(base.signature, "ls1:324f02d0222d25b14b33ac33e3f409d48d042d041e38bdf9b987b93a29ba7442")
        let margins = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationMargin: 16, arabicMargin: 12)
        XCTAssertEqual(margins.signature, "ls1:5e6477f966a2823a901d1c220b3b49996345a4faf2a666ba4320f7ff3e5e997d")
        let tracked = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationTracking: 8)
        let spaced = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationWordSpacing: 24)
        let justified = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, translationJustified: true)
        XCTAssertEqual(justified.signature, "ls1:ab78f84d4b04c2011f6bac355af370962ed42d215130c19fd13baab92ddc2721")
        XCTAssertTrue(justified.withPaginationVersion(2).translationJustified)
        let arabicJustified = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, arabicJustified: true)
        XCTAssertEqual(arabicJustified.signature, "ls1:55b8520f19a94dde67b6fa4f01c41f9cb2c86c9449fb5c4d6b615524209819c3")
        XCTAssertTrue(arabicJustified.withPaginationVersion(2).arabicJustified)
        let arabicWords = ReadingLayout(locale: "ur-PK", arabicVisible: true, translationVisible: true, arabicFontId: "noto-naskh-arabic", arabicFontSize: 26, widthClass: .compact, paginationVersion: 1, arabicWordSpacing: 24)
        XCTAssertEqual(arabicWords.signature, "ls1:93a03a87ea9480e94b16c62f0bf4f979102c3ad01cc9a244fd23e05edc43631d")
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
        XCTAssertEqual(baseline.signature, "ls1:15ac9c73f6fbb522e619d4e258a879ce3cd6d088aa7209e6d6c176fa7518c9d6")
        XCTAssertEqual(customized.signature, "ls1:79f2863553112e3604dbe9f8e83212cc53c605694d7f28d2d19f75413806760b")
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
        XCTAssertEqual(otherFont.signature, "ls1:389ae8670db5f8169ecaf67324ffaa6df9c8c2a4fadfdad80a22f511d4519dd8")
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
