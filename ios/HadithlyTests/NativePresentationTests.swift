import XCTest
import ConvexMobile
import ClerkConvex
@testable import Hadithly

@MainActor
final class NativePresentationTests: XCTestCase {
    func testReaderExperiencePersistsManualChoiceAndOffersHintOnce() {
        let name = "reader-experience-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = ReaderExperiencePreferences(defaults: defaults)
        XCTAssertEqual(preferences.pageTransition, .slide)
        preferences.pageTransition = .fastFade
        XCTAssertEqual(ReaderExperiencePreferences(defaults: defaults).pageTransition, .fastFade)
        preferences.pageTransition = .curl
        XCTAssertEqual(ReaderExperiencePreferences(defaults: defaults).pageTransition, .curl)
        defaults.set("unknown", forKey: "reader.pageTransition")
        XCTAssertEqual(ReaderExperiencePreferences(defaults: defaults).pageTransition, .slide)
        preferences.offerActionHint()
        XCTAssertTrue(preferences.showsActionHint)
        preferences.dismissActionHint()
        preferences.offerActionHint()
        XCTAssertFalse(preferences.showsActionHint)
        let relaunched = ReaderExperiencePreferences(defaults: defaults)
        relaunched.offerActionHint()
        XCTAssertFalse(relaunched.showsActionHint)
    }

    func testVisibleMissingTranslationWaitsForExplicitRequest() async throws {
        let client = ConvexClientWithAuth(deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider())
        let model = ReaderModel(convex: client, collectionSlug: "bukhari", collectionName: "Prepared", language: "ru", isSignedIn: { true })
        let hadith = ReaderSavedFixtureHadith.hadith57
        let frames = [hadith.internalId: ReaderAnchorFrame(minY: 20, height: 300)]
        let fired = expectation(description: "Explicit translation request")
        var calls = 0
        model.translationFixture = { _ in
            calls += 1
            fired.fulfill()
            return (.failed(.failed("fixture")), nil)
        }
        defer { model.stop() }
        model.observeVisibleContent(hadiths: [hadith], frames: frames, viewport: 800)
        try await Task.sleep(for: .milliseconds(550))
        XCTAssertEqual(calls, 0)
        model.retryTranslation(for: hadith)
        await fulfillment(of: [fired], timeout: 2)
        XCTAssertEqual(calls, 1)
    }

    func testGuestSavedLoadingEndsWithTheActualLocalSnapshot() {
        let guest = GuestDataStore(inMemory: true)
        let model = UserLibraryModel(guestData: guest)
        XCTAssertEqual(model.loadState, .loading)
        model.refresh()
        XCTAssertEqual(model.loadState, .ready)
        XCTAssertTrue(model.savedItems.isEmpty)
        guest.addBookmark(draft: GuestBookmarkDraft(hadithId: "local-preview", createdAt: .now,
            collectionName: "Prepared interface preview", referenceDisplay: "Prepared interface preview",
            volumeId: nil, hadithNumber: "1"))
        model.refresh()
        XCTAssertEqual(model.loadState, .ready)
        XCTAssertEqual(model.savedItems.count, 1)
        model.refresh()
        XCTAssertEqual(model.loadState, .ready)
        XCTAssertEqual(model.savedItems.count, 1)
    }
}
