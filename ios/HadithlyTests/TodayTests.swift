import XCTest
@testable import Hadithly

final class TodayTests: XCTestCase {
    func testHomePlusMotionAndRoutingNeverCarryAnotherAccountOrActiveEntitlement() {
        let guest = ReadingActivityScope.guest
        let a = ReadingActivityScope.localAccount(.init(id: "a-session", subject: "A"))
        let renewed = ReadingActivityScope.localAccount(.init(id: "a-new", subject: "A"))
        let b = ReadingActivityScope.localAccount(.init(id: "b-session", subject: "B"))
        XCTAssertTrue(HomePlusMotionPolicy.isVisible(scope: guest, confirmedPlus: false, privatePreview: false))
        XCTAssertTrue(HomePlusMotionPolicy.isVisible(scope: a, confirmedPlus: false, privatePreview: false))
        XCTAssertFalse(HomePlusMotionPolicy.isVisible(scope: a, confirmedPlus: true, privatePreview: false))
        XCTAssertFalse(HomePlusMotionPolicy.isVisible(scope: nil, confirmedPlus: false, privatePreview: false))
        XCTAssertFalse(HomePlusMotionPolicy.isVisible(scope: guest, confirmedPlus: false, privatePreview: true))
        XCTAssertTrue(HomePlusMotionPolicy.permits(requested: a, current: a, confirmedPlus: false, homeVisible: true))
        XCTAssertFalse(HomePlusMotionPolicy.permits(requested: a, current: b, confirmedPlus: false, homeVisible: true))
        XCTAssertFalse(
            HomePlusMotionPolicy.permits(requested: a, current: renewed, confirmedPlus: false, homeVisible: true))
        XCTAssertFalse(
            HomePlusMotionPolicy.permits(requested: guest, current: a, confirmedPlus: false, homeVisible: true))
        XCTAssertFalse(HomePlusMotionPolicy.permits(requested: a, current: a, confirmedPlus: true, homeVisible: true))
        XCTAssertFalse(HomePlusMotionPolicy.permits(requested: a, current: a, confirmedPlus: false, homeVisible: false))
        XCTAssertTrue(HomePlusMotionPolicy.allowsMotion(reduced: false, lowPower: false, homeVisible: true))
        XCTAssertFalse(HomePlusMotionPolicy.allowsMotion(reduced: true, lowPower: false, homeVisible: true))
        XCTAssertFalse(HomePlusMotionPolicy.allowsMotion(reduced: false, lowPower: true, homeVisible: true))
        XCTAssertFalse(HomePlusMotionPolicy.allowsMotion(reduced: false, lowPower: false, homeVisible: false))
        XCTAssertLessThanOrEqual(HomePlusMotionPolicy.tapDuration, 0.35)
        XCTAssertEqual(HomePlusMotionPolicy.revealHold, 0.10)
        XCTAssertLessThanOrEqual(HomePlusMotionPolicy.tapDuration + HomePlusMotionPolicy.revealHold, 0.42)
        XCTAssertEqual(142 * HomePlusMotionPolicy.visibleWordmarkRatio, 17.24, accuracy: 0.01)
    }

    func testHomePlusReturnOnlyReversesForTheSameVisibleUnentitledScopeWithMotion() {
        let account = ReadingActivityScope.localAccount(.init(id: "a-session", subject: "A"))
        let renewed = ReadingActivityScope.localAccount(.init(id: "a-new", subject: "A"))
        func reverses(
            opened: ReadingActivityScope?, current: ReadingActivityScope?,
            member: Bool = false, header: Bool = true, motion: Bool = true
        ) -> Bool {
            HomePlusMotionPolicy.reversesOnReturn(
                opened: opened, current: current, member: member, headerOnscreen: header, motionAllowed: motion)
        }
        XCTAssertTrue(reverses(opened: account, current: account))
        XCTAssertTrue(reverses(opened: .guest, current: .guest))
        XCTAssertFalse(reverses(opened: nil, current: nil))
        XCTAssertFalse(reverses(opened: .guest, current: account))
        XCTAssertFalse(reverses(opened: account, current: renewed))
        XCTAssertFalse(reverses(opened: account, current: nil))
        XCTAssertFalse(reverses(opened: account, current: account, member: true))
        XCTAssertFalse(reverses(opened: account, current: account, header: false))
        XCTAssertFalse(reverses(opened: account, current: account, motion: false))
        XCTAssertGreaterThan(HomePlusMotionPolicy.dismissDuration, 0)
        XCTAssertLessThan(HomePlusMotionPolicy.dismissDuration, HomePlusMotionPolicy.tapDuration)
    }

    @MainActor
    func testHomeCoverUsesArtworkForTheActualWork() {
        for (index, collection) in ReaderModels.collections.enumerated() {
            XCTAssertEqual(HomeReadingHistory.coverPosition(for: collection.slug), index + 1)
        }
        XCTAssertEqual(HomeReadingHistory.coverPosition(for: "samt-bukhari"), 1)
        XCTAssertEqual(HomeReadingHistory.coverPosition(for: "fawaz-bukhari"), 1)
        XCTAssertEqual(HomeReadingHistory.coverPosition(for: "samt-muwatta-malik"), 0)
    }

    @MainActor
    func testHomeHistoryKeepsThreeDistinctWorksByRecencyAndExactReaderPositions() throws {
        func entry(_ slug: String, _ time: Double, _ hadith: String) throws -> ProgressEntry {
            let date = Date(timeIntervalSince1970: time)
            let position = try XCTUnwrap(
                ReadingPosition.legacy(
                    collectionSlug: slug, providerHadithId: hadith, volumeId: "1",
                    updatedAt: date.millisecondsSinceEpoch))
            return ProgressEntry(
                collectionSlug: slug,
                hadith: HadithRef(
                    hadithId: slug + ":" + hadith, collectionSlug: slug, collectionName: slug,
                    volumeId: "1", hadithNumber: hadith, arabicText: "", englishText: nil, referenceDisplay: hadith),
                position: position, updatedAt: date)
        }
        let bukhari = try entry("bukhari", 60, "89")
        let bukhariOther = try entry("samt-bukhari", 70, "90")
        let muslim = try entry("muslim", 50, "25")
        let dawud = try entry("abu-dawood", 40, "11")
        let old = try entry("tirmidhi", 30, "17")
        let missing = ProgressEntry(collectionSlug: "ibn-majah", hadith: nil, updatedAt: .now)
        let recent = HomeReadingHistory.recent(
            entries: [muslim, bukhari, old, bukhariOther, missing, dawud], guest: [])
        XCTAssertEqual(recent.map(\.slug), ["samt-bukhari", "muslim", "abu-dawood"])
        XCTAssertEqual(recent.map { $0.target.position }, [bukhariOther.position, muslim.position, dawud.position])
        XCTAssertTrue(recent.allSatisfy { $0.target.guestPosition == nil })
        XCTAssertEqual(HomeReadingHistory.recommendations, ["bukhari", "muslim", "abu-dawood"])
        XCTAssertTrue(HomeReadingHistory.recent(entries: [missing], guest: []).isEmpty)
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

    @MainActor
    func testTabSceneryUsesIdenticalFramingAndKeepsIndependentScrollPoses() {
        let motion = TabSceneryTransition(selection: ScenicTab.home.rawValue)
        motion.recordOffset(80, tab: .home)
        motion.recordOffset(30, tab: .library)
        let home = motion.pose(for: .home)
        motion.select(ScenicTab.library.rawValue)
        XCTAssertEqual(motion.selected, .library)
        let library = motion.pose(for: .library)
        XCTAssertEqual(library.fraction, home.fraction)
        XCTAssertEqual(library.visibility, home.visibility)
        XCTAssertEqual(library.offset, 30)
        XCTAssertEqual(motion.pose(for: .home), home)
        motion.select(ScenicTab.saved.rawValue)
        XCTAssertEqual(motion.pose(for: .saved).opacity, 0)
        motion.select(ScenicTab.home.rawValue)
        XCTAssertEqual(motion.pose(for: .home), home)
    }

    func testReaderDimmingRemainsIndependentOfAppSceneryEvenWhenInherited() {
        XCTAssertEqual(ReaderSceneryMotion.defaultDim, 0.35)
        XCTAssertEqual(ReaderSceneryMotion.displayDim(isReader: true, appDim: 0.1, readerDim: 0.35), 0.35)
        XCTAssertEqual(ReaderSceneryMotion.displayDim(isReader: true, appDim: 0.9, readerDim: 0), 0)
        XCTAssertEqual(ReaderSceneryMotion.displayDim(isReader: false, appDim: 0.9, readerDim: 0.35), 0.9)
        XCTAssertEqual(ReaderSceneryMotion.displayDim(isReader: true, appDim: 0.9, readerDim: 2), 1)
    }

    @MainActor
    func testReaderParallaxUsesBoundedScrollRetainsNearbyPagesAndDoesNotMoveWithReducedMotion() {
        XCTAssertEqual(ReaderSceneryMotion.defaultDim, 0.35)
        XCTAssertEqual(ReaderSceneryParallax.height(800), 448, accuracy: 0.001)
        XCTAssertEqual(ReaderSceneryParallax.height(1600), 640)
        XCTAssertLessThan(ReaderSceneryParallax.visibility, TabSceneryPose.settled(.home).visibility)
        let start = ReaderSceneryParallax(offset: 0, height: 448, stationary: false)
        XCTAssertEqual(start.translation, 0)
        XCTAssertEqual(start.headerTranslation, 0)
        XCTAssertEqual(start.overscan, 134.4, accuracy: 0.001)
        let moved = ReaderSceneryParallax(offset: 100, height: 448, stationary: false)
        XCTAssertEqual(moved.translation, -48, accuracy: 0.001)
        XCTAssertEqual(moved.headerTranslation, 0)
        XCTAssertEqual(moved.overscan, start.overscan)
        let partway = ReaderSceneryParallax(offset: 600, height: 448, stationary: false)
        XCTAssertLessThan(partway.headerTranslation, 0)
        XCTAssertGreaterThan(partway.headerTranslation, -448)
        let pastHeader = ReaderSceneryParallax(offset: 1000, height: 448, stationary: false)
        XCTAssertEqual(pastHeader.translation, -134.4, accuracy: 0.001)
        XCTAssertEqual(pastHeader.overscan, start.overscan)
        XCTAssertEqual(pastHeader.headerTranslation, -448, accuracy: 0.001)
        XCTAssertEqual(
            ReaderSceneryParallax(offset: 600, height: 448, stationary: false).headerTranslation,
            partway.headerTranslation)
        let stationary = ReaderSceneryParallax(offset: 1000, height: 448, stationary: true)
        XCTAssertEqual(stationary.translation, 0)
        XCTAssertEqual(stationary.headerTranslation, 0)
        XCTAssertEqual(stationary.overscan, start.overscan)
        let motion = ReaderSceneryMotion()
        motion.record(120, pageID: "one")
        motion.record(30, pageID: "two")
        XCTAssertEqual(motion.offset(for: "one"), 120)
        XCTAssertEqual(motion.offset(for: "two"), 30)
        XCTAssertEqual(motion.offset(for: "next"), 0)
        motion.record(2_000, pageID: "one")
        XCTAssertEqual(motion.offset(for: "one"), 1400)
        motion.record(1_950, pageID: "one")
        XCTAssertEqual(motion.offset(for: "one"), 1400)
        motion.record(600, pageID: "one")
        XCTAssertEqual(motion.offset(for: "one"), 600)
        motion.record(0, pageID: "one")
        XCTAssertEqual(motion.offset(for: "one"), 0)
        motion.record(31, pageID: "two")
        motion.record(10, pageID: "three")
        motion.record(20, pageID: "four")
        XCTAssertEqual(motion.offset(for: "one"), 0)
        XCTAssertEqual(motion.offset(for: "two"), 31)
    }

    func testOnboardingNotificationPromptOnlyOnUncoveredToday() {
        XCTAssertTrue(
            OnboardingNotificationPrompt.shouldRequest(pending: true, todayVisible: true, routePending: false))
        XCTAssertFalse(
            OnboardingNotificationPrompt.shouldRequest(pending: false, todayVisible: true, routePending: false))
        XCTAssertFalse(
            OnboardingNotificationPrompt.shouldRequest(pending: true, todayVisible: false, routePending: false))
        XCTAssertFalse(
            OnboardingNotificationPrompt.shouldRequest(pending: true, todayVisible: true, routePending: true))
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
