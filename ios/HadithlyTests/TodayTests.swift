import XCTest
@testable import Hadithly

final class TodayTests: XCTestCase {
    @MainActor
    func testContinueCoverUsesOnlyTheExactEdition() {
        for (index, collection) in ReaderModels.collections.enumerated() {
            XCTAssertEqual(ContinueReadingHero.coverPosition(for: collection.slug), index + 1)
        }
        XCTAssertEqual(ContinueReadingHero.coverPosition(for: "samt-bukhari"), 0)
        XCTAssertEqual(ContinueReadingHero.coverPosition(for: "samt-muwatta-malik"), 0)
    }

    func testContinueHeroSelectsNewestUsableEntryAndHidesAnEmptyHistory() {
        let hadith = HadithRef(hadithId: "h1", collectionSlug: "bukhari", collectionName: "Sahih al-Bukhari",
                              volumeId: "v1", hadithNumber: "1", arabicText: "", englishText: nil,
                              referenceDisplay: "Sahih al-Bukhari 1")
        let earlier = ProgressEntry(collectionSlug: "bukhari", hadith: hadith, updatedAt: Date(timeIntervalSince1970: 1))
        let newest = ProgressEntry(collectionSlug: "bukhari", hadith: hadith, updatedAt: Date(timeIntervalSince1970: 2))
        let missing = ProgressEntry(collectionSlug: "muslim", hadith: nil, updatedAt: Date(timeIntervalSince1970: 3))
        XCTAssertNil(ContinueReadingHero.newest(in: []))
        XCTAssertNil(ContinueReadingHero.newest(in: [missing]))
        XCTAssertEqual(ContinueReadingHero.newest(in: [missing, earlier, newest]), newest)
    }

    func testContinueHeroProgressRequiresAVerifiedWholeHadithOrdinalAndTotal() throws {
        let progress = try XCTUnwrap(ContinueReadingProgress(ordinal: "4", total: 10))
        XCTAssertEqual(progress.fraction, 0.4, accuracy: 0.0001)
        XCTAssertEqual(ContinueReadingProgress(ordinal: "10", total: 10)?.fraction, 1)
        XCTAssertNil(ContinueReadingProgress(ordinal: "4a", total: 10))
        XCTAssertNil(ContinueReadingProgress(ordinal: "٤", total: 10))
        XCTAssertNil(ContinueReadingProgress(ordinal: "4", total: nil))
        XCTAssertNil(ContinueReadingProgress(ordinal: "4", total: .infinity))
        XCTAssertNil(ContinueReadingProgress(ordinal: "4", total: 3))
    }

    func testWelcomeStripEmphasisIsContinuousInBothDirections() {
        XCTAssertEqual(WelcomeStrip.volumes[WelcomeStrip.middle % WelcomeStrip.volumes.count], 1)
        let stride: CGFloat = 174
        func scale(_ x: CGFloat) -> CGFloat { WelcomeStrip.scale(offset: x, stride: stride, reduced: false) }
        XCTAssertEqual(scale(0), 1)
        XCTAssertEqual(scale(stride / 2), scale(-stride / 2))
        XCTAssertEqual(scale(stride / 2), 0.94, accuracy: 0.001)
        XCTAssertEqual(scale(stride), scale(2 * stride))
        XCTAssertEqual(WelcomeStrip.scale(offset: stride, stride: stride, reduced: true), 1)
    }

    func testWelcomeDemoNeverReclaimsTheStripAfterTouch() {
        var strip = WelcomeStrip()
        XCTAssertEqual(strip.nextDemoSlot(after: WelcomeStrip.middle), WelcomeStrip.middle + 1)
        strip.takeControl()
        XCTAssertNil(strip.nextDemoSlot(after: WelcomeStrip.middle))
        XCTAssertNil(strip.nextDemoSlot(after: WelcomeStrip.middle - 2))
    }

    func testLandscapeFadesToCanvasAndDoesNotMoveWithReducedMotion() {
        let start = ScenicScroll(offset: 0, height: 400, reduceMotion: false)
        XCTAssertEqual(start.translation, 0)
        XCTAssertEqual(start.opacity, 1)
        let midpoint = ScenicScroll(offset: 200, height: 400, reduceMotion: false)
        XCTAssertEqual(midpoint.translation, -96, accuracy: 0.001)
        XCTAssertEqual(midpoint.opacity, 0.5, accuracy: 0.001)
        XCTAssertEqual(ScenicScroll(offset: 500, height: 400, reduceMotion: false).opacity, 0)
        XCTAssertGreaterThan(ScenicScroll(offset: -40, height: 400, reduceMotion: false).scale, 1)
        XCTAssertEqual(ScenicScroll(offset: -40, height: 400, reduceMotion: true).scale, 1)
        let reduced = ScenicScroll(offset: 400, height: 400, reduceMotion: true)
        XCTAssertEqual(reduced.translation, 0)
        XCTAssertEqual(reduced.opacity, 0)
    }

    func testOnboardingNotificationPromptOnlyOnUncoveredToday() {
        XCTAssertTrue(OnboardingNotificationPrompt.shouldRequest(pending: true, todayVisible: true, routePending: false))
        XCTAssertFalse(OnboardingNotificationPrompt.shouldRequest(pending: false, todayVisible: true, routePending: false))
        XCTAssertFalse(OnboardingNotificationPrompt.shouldRequest(pending: true, todayVisible: false, routePending: false))
        XCTAssertFalse(OnboardingNotificationPrompt.shouldRequest(pending: true, todayVisible: true, routePending: true))
    }

    func testGuestNotificationGrantIsDurablyBoundToFirstAccount() {
        let suite = "notification-grant-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertFalse(OnboardingNotificationGrant.claim(subject: "user-a", defaults: defaults))
        OnboardingNotificationGrant.record(subject: nil, defaults: defaults)
        XCTAssertTrue(OnboardingNotificationGrant.claim(subject: "user-a", defaults: defaults))
        let reopened = UserDefaults(suiteName: suite)!
        XCTAssertFalse(OnboardingNotificationGrant.claim(subject: "user-b", defaults: reopened))
        XCTAssertTrue(OnboardingNotificationGrant.claim(subject: "user-a", defaults: reopened))
    }
    func testShortDailyReadingDoesNotCollapse() {
        XCTAssertFalse(TodayContentPolicy.needsCollapsedPreview(
            arabic: "نص قصير",
            translation: "A short translation."
        ))
    }

    func testExtremeDailyReadingUsesBoundedExpansion() {
        XCTAssertTrue(TodayContentPolicy.needsCollapsedPreview(
            arabic: String(repeating: "نص ", count: 300),
            translation: String(repeating: "translation ", count: 300)
        ))
        XCTAssertEqual(TodayContentPolicy.expandedScrollHeight, 420)
    }

    func testDailyPayloadKeepsAITranslationLabelSeparateFromProviderEnglish() throws {
        let json = """
        {
          "_id":"h1", "provider":"sunnah_now", "canonicalId":"sunnah_now:bukhari:1",
          "providerHadithId":"1", "collectionSlug":"bukhari", "collectionName":"Sahih al-Bukhari",
          "volumeId":"1", "arabicText":"نص", "englishText":"Provider English",
          "translation":{"text":"اردو", "language":"ur", "source":"gemini_ai", "sourceLabel":"AI translation", "isAI":true},
          "referenceDisplay":"Sahih al-Bukhari · Hadith 1",
          "authenticity":{"kind":"collection_scope", "normalizedGrade":"sahih", "claimScope":"collection", "sourceLabel":"Documented Sahih collection", "sourceName":"Sunnah.com", "sourceUrl":"https://sunnah.com/bukhari/about", "verificationMethod":"manual_collection_mapping"}
        }
        """
        let hadith = try JSONDecoder().decode(DailyHadith.self, from: Data(json.utf8))
        XCTAssertNil(hadith.readingReference)
        XCTAssertEqual(hadith.translation?.language, "ur")
        XCTAssertEqual(hadith.translation?.sourceLabel, "AI translation")
        XCTAssertTrue(hadith.translation?.isAI == true)
    }
}
