import AppIntents
import XCTest

@testable import Hadithly

final class ContinueWidgetRouteTests: XCTestCase {
    @MainActor func testShortcutInboxWaitsForVerifiedForegroundAndConsumesOnlyOnce() {
        let inbox = ReadingShortcutInbox()
        inbox.enqueue(.daily)
        XCTAssertNil(inbox.take(active: false, verified: true))
        XCTAssertNil(inbox.take(active: true, verified: false))
        XCTAssertEqual(inbox.take(active: true, verified: true), .daily)
        XCTAssertNil(inbox.take(active: true, verified: true))
        inbox.enqueue(.daily)
        inbox.enqueue(.resume)
        XCTAssertEqual(inbox.take(active: true, verified: true), .resume)
        XCTAssertNil(inbox.take(active: true, verified: true))
    }

    @MainActor func testNavigationOnlyShortcutsUseExistingTabsAndNoTargetData() async throws {
        let inbox = ReadingShortcutInbox.shared
        _ = try await OpenHadithLibraryIntent().perform()
        XCTAssertNil(inbox.take(active: false, verified: true))
        XCTAssertEqual(inbox.take(active: true, verified: true), .library)
        XCTAssertEqual(ReadingShortcut.library.tab, 1)
        _ = try await OpenSavedHadithsIntent().perform()
        XCTAssertEqual(inbox.take(active: true, verified: true), .saved)
        XCTAssertEqual(ReadingShortcut.saved.tab, 2)
        _ = try await ShowReadingGoalIntent().perform()
        XCTAssertNil(inbox.take(active: true, verified: false))
        XCTAssertEqual(inbox.take(active: true, verified: true), .goal)
        XCTAssertEqual(ReadingShortcut.goal.tab, 0)
        XCTAssertNil(inbox.take(active: true, verified: true))
    }

    @MainActor func testContinueShortcutUsesExistingRouteWithoutTargetData() {
        let router = LinkRouter()
        router.requestContinue()
        XCTAssertNil(router.pendingLink)
        XCTAssertTrue(router.consumeContinueRequest())
        XCTAssertFalse(router.consumeContinueRequest())
    }

    func testProfileDismissalDoesNotResumeUnderAnotherVerifiedAccount() {
        let a = ReadingActivityScope.localAccount(.init(id: "session-a", subject: "reader-a"))
        let renewed = ReadingActivityScope.localAccount(.init(id: "session-a2", subject: "reader-a"))
        let b = ReadingActivityScope.localAccount(.init(id: "session-b", subject: "reader-b"))
        XCTAssertTrue(ProfileReadingRequestGate.permits(captured: a, current: a))
        XCTAssertFalse(ProfileReadingRequestGate.permits(captured: a, current: renewed))
        XCTAssertFalse(ProfileReadingRequestGate.permits(captured: a, current: b))
        XCTAssertFalse(ProfileReadingRequestGate.permits(captured: a, current: .guest))
        XCTAssertFalse(ProfileReadingRequestGate.permits(captured: .guest, current: a))
        XCTAssertTrue(ProfileReadingRequestGate.permits(captured: nil, current: a))
    }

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

    @MainActor func testWidgetProgressRequiresExactSupportedAnchorAndCount() throws {
        func destination(provider: String, ordinal: String, printed: String) -> ContinueWidgetRoute.Destination {
            let position = ReadingPosition.legacy(
                provider: provider, collectionSlug: "bukhari", providerHadithId: ordinal,
                volumeId: "2", updatedAt: 1_000)!
            let hadith = HadithRef(
                hadithId: "exact", collectionSlug: "bukhari", collectionName: "Bukhari",
                volumeId: "2", hadithNumber: printed, arabicText: "", englishText: nil,
                referenceDisplay: "Bukhari \(printed)", provider: provider)
            return .library(
                .init(
                    collectionSlug: "bukhari", hadith: hadith, position: position,
                    updatedAt: Date(timeIntervalSince1970: 1)), hadith)
        }
        let summaries = [
            "bukhari": LibraryModel.ProgressSummary(
                collectionSlug: "bukhari", state: "in_progress",
                totalHadiths: 100, readOrdinal: 57)
        ]
        let good = try XCTUnwrap(
            ContinueWidgetRoute.snapshot(
                for: destination(provider: "sunnah_now", ordinal: "57", printed: "812"), locale: "en",
                summaries: summaries))
        XCTAssertEqual(good.progressOrdinal, 57)
        XCTAssertEqual(good.progressTotal, 100)
        XCTAssertEqual(good.progressFraction, 0.57)
        for destination in [
            destination(provider: "sunnah-com", ordinal: "57", printed: "57"),
            destination(provider: "sunnah_now", ordinal: "101", printed: "1"),
            destination(provider: "sunnah_now", ordinal: "57.1", printed: "57"),
        ] {
            let held = try XCTUnwrap(ContinueWidgetRoute.snapshot(for: destination, locale: "en", summaries: summaries))
            XCTAssertNil(held.progressOrdinal)
            XCTAssertNil(held.progressTotal)
            XCTAssertNil(held.progressFraction)
        }
        XCTAssertNil(
            ContinueWidgetRoute.snapshot(
                for: destination(provider: "sunnah_now", ordinal: "57", printed: "57"),
                locale: "en", summaries: [:])?.progressFraction)
    }

    func testContinueExcerptRequiresExactPositionRevisionLanguageAndExpiry() throws {
        let position = try XCTUnwrap(
            ReadingPosition.legacy(
                collectionSlug: "bukhari",
                providerHadithId: "57", volumeId: "2", updatedAt: 1_000))
        let hadith = HadithRef(
            hadithId: "test", collectionSlug: "bukhari", collectionName: "Bukhari",
            volumeId: "2", hadithNumber: "57", arabicText: "", englishText: nil, referenceDisplay: "Bukhari 57")
        let entry = ProgressEntry(
            collectionSlug: "bukhari", hadith: hadith, position: position, updatedAt: Date(timeIntervalSince1970: 1))
        let expiry = Date.now.addingTimeInterval(60)
        let excerpt = try XCTUnwrap(
            WidgetContinueExcerpt(
                text: String(repeating: "a", count: 1_000),
                language: "en", isAI: true, authenticityMark: "unknown", expiresAt: expiry))
        XCTAssertEqual(excerpt.text.count, 801)
        XCTAssertNil(excerpt.authenticityMark)
        let binding = ContinueWidgetExcerptBinding(
            target: .library(position.anchor, contentVersion: position.contentVersion),
            updatedAt: position.updatedAt, excerpt: excerpt)
        func snapshot(
            _ candidate: ContinueWidgetExcerptBinding, language: String? = "en", showsTranslation: Bool = true
        ) -> WidgetContinueSnapshot? {
            ContinueWidgetRoute.snapshot(
                for: .library(entry, hadith), locale: "en", summaries: [:],
                renderedExcerpt: candidate, readingLanguage: language, showsTranslation: showsTranslation)
        }
        let visible = try XCTUnwrap(snapshot(binding))
        XCTAssertEqual(visible.visibleExcerpt(at: .now), excerpt)
        XCTAssertNil(visible.visibleExcerpt(at: expiry))
        XCTAssertNil(snapshot(binding, language: "ru")?.excerpt)
        XCTAssertNil(snapshot(binding, showsTranslation: false)?.excerpt)
        XCTAssertNil(
            snapshot(.init(target: binding.target, updatedAt: binding.updatedAt + 1, excerpt: excerpt))?.excerpt)
        XCTAssertNil(
            snapshot(
                .init(
                    target: .library(position.anchor, contentVersion: "different"), updatedAt: binding.updatedAt,
                    excerpt: excerpt))?.excerpt)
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
