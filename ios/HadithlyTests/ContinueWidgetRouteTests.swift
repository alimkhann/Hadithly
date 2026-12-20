import XCTest

@testable import Hadithly

final class ContinueWidgetRouteTests: XCTestCase {
    func testGenericWidgetRequestUsesCurrentLibraryPosition() {
        let position = ReadingPosition.legacy(
            collectionSlug: "bukhari", providerHadithId: "57", volumeId: "2", updatedAt: 1_000
        )!
        let entry = ProgressEntry(
            collectionSlug: "bukhari",
            hadith: HadithRef(
                hadithId: "local-only", collectionSlug: "bukhari", collectionName: "Sahih al-Bukhari",
                volumeId: "2", hadithNumber: "57", arabicText: "", englishText: "",
                referenceDisplay: "Bukhari · Hadith 57"
            ), position: position, updatedAt: Date(timeIntervalSince1970: 1_000)
        )
        let target = ContinueWidgetRoute.target(from: [entry])
        XCTAssertEqual(target?.source, .continueReading)
        XCTAssertEqual(target?.position?.anchor.providerHadithId, "57")
        XCTAssertEqual(target?.position?.normalizedOffset, position.normalizedOffset)
    }

    func testGenericWidgetRequestPrefersTheNewestSyncedPosition() {
        func entry(number: String, updatedAt: TimeInterval) -> ProgressEntry {
            ProgressEntry(
                collectionSlug: "bukhari",
                hadith: HadithRef(
                    hadithId: "local-\(number)", collectionSlug: "bukhari", collectionName: "Sahih al-Bukhari",
                    volumeId: "2", hadithNumber: number, arabicText: "", englishText: "",
                    referenceDisplay: "Bukhari · Hadith \(number)"
                ),
                position: ReadingPosition.legacy(
                    collectionSlug: "bukhari", providerHadithId: number, volumeId: "2", updatedAt: updatedAt)!,
                updatedAt: Date(timeIntervalSince1970: updatedAt)
            )
        }
        let expected = entry(number: "57", updatedAt: 2_000)
        var numberOnly = entry(number: "92", updatedAt: 3_000)
        numberOnly.position = nil
        var wrongCollection = entry(number: "93", updatedAt: 4_000)
        wrongCollection.position = ReadingPosition.legacy(
            collectionSlug: "muslim", providerHadithId: "93", volumeId: "2", updatedAt: 4_000)
        let history = [numberOnly, wrongCollection, entry(number: "21", updatedAt: 1_000), expected]

        XCTAssertEqual(ContinueWidgetRoute.exactLibraryEntries(from: history).count, 2)
        XCTAssertEqual(ContinueWidgetRoute.target(from: history)?.position, expected.position)
    }
    func testOlderPositionsSnapshotStillDecodesWithoutUnavailableTargets() throws {
        let data = Data(#"{"ownerKey":"owner","version":1,"rows":[]}"#.utf8)
        let snapshot = try JSONDecoder().decode(SyncPositionsSnapshot.self, from: data)
        XCTAssertNil(snapshot.unavailableTargets)
    }

    @MainActor
    func testUnavailableNewestPositionIsPreservedButNeverReplacedByAnOlderCard() throws {
        let store = GuestDataStore(inMemory: true)
        let first = LibrarySyncOwner(key: "reader-owner-a", subject: "reader-subject-a")
        let second = LibrarySyncOwner(key: "reader-owner-b", subject: "reader-subject-b")
        try store.claimGuestForSync(first)
        try store.claimGuestForSync(second)
        let old = try XCTUnwrap(
            ReadingPosition.legacy(
                collectionSlug: "muslim", providerHadithId: "3", volumeId: "1", updatedAt: 1_000))
        let summary = SyncHadithSummary(
            _id: "muslim-3", providerHadithId: "3", collectionSlug: "muslim", collectionName: "Muslim",
            volumeId: "1", arabicText: "نص", englishText: nil, referenceDisplay: "Muslim 3", provider: nil)
        let ready = SyncPositionRow(
            collectionSlug: "muslim", hadithId: summary._id, updatedAt: 1_000, position: old, readerTarget: nil,
            hadith: summary)
        let unavailablePosition = ReadingPosition(
            anchor: .init(provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "57"),
            contentVersion: "cv1:fixture", volumeId: "2", pageKey: "pg1:fixture", displayPageIndex: 1,
            rawPageOffset: 42, normalizedOffset: 0.25, layoutSignature: "ls1:fixture", updatedAt: 2_000)
        let blocked = SyncPositionsSnapshotUnavailableTargetsItem(
            readerTarget: .init(
                canonicalId: "sunnah_now:bukhari:57",
                reference: .init(
                    kind: "provider", provider: .sunnahNow, collectionSlug: "bukhari", providerHadithId: "57")),
            position: unavailablePosition)
        let snapshot = SyncPositionsSnapshot(
            ownerKey: first.key, version: 1, rows: [ready], unavailableTargets: [blocked])
        let decoded = try JSONDecoder().decode(SyncPositionsSnapshot.self, from: JSONEncoder().encode(snapshot))
        try store.cachePositionsSnapshot(decoded, owner: first)
        let a = try store.libraryProjection(first)
        let b = try store.libraryProjection(second)
        XCTAssertEqual(a.unavailableTargets.first?.position, unavailablePosition)
        XCTAssertNil(ContinueWidgetRoute.target(from: a.progress, unavailable: a.unavailableTargets))
        XCTAssertTrue(b.unavailableTargets.isEmpty)

        try store.cachePositionsSnapshot(
            .init(ownerKey: first.key, version: 2, rows: [ready], unavailableTargets: nil), owner: first)
        let restored = try store.libraryProjection(first)
        XCTAssertTrue(restored.unavailableTargets.isEmpty)
        XCTAssertEqual(ContinueWidgetRoute.target(from: restored.progress)?.position, old)

        let newer = try XCTUnwrap(
            ReadingPosition.legacy(
                collectionSlug: "muslim", providerHadithId: "3", volumeId: "1", updatedAt: 3_000))
        let newest = SyncPositionRow(
            collectionSlug: "muslim", hadithId: summary._id, updatedAt: 3_000, position: newer, readerTarget: nil,
            hadith: summary)
        try store.cachePositionsSnapshot(
            .init(ownerKey: first.key, version: 3, rows: [newest], unavailableTargets: [blocked]), owner: first)
        let resumed = try store.libraryProjection(first)
        XCTAssertEqual(
            ContinueWidgetRoute.target(
                from: resumed.progress, unavailable: resumed.unavailableTargets)?.position, newer)
    }

}
