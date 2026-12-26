import XCTest

@testable import Hadithly

@MainActor final class UsageStatisticsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!
    override func setUp() {
        suite = "LA2Tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.set(true, forKey: PrivacySharingChoices.usageKey)
    }
    override func tearDown() { defaults.removePersistentDomain(forName: suite) }
    func testDevelopmentNativeTransportFixture() async throws {
        guard ProcessInfo.processInfo.environment["HADITHLY_LA2_LIVE"] == "1" else {
            throw XCTSkip("Opt-in development transport proof")
        }
        for _ in 0..<5 {
            let fixtureSuite = "LA2Live.\(UUID().uuidString)"
            let fixtureDefaults = UserDefaults(suiteName: fixtureSuite)!
            defer { fixtureDefaults.removePersistentDomain(forName: fixtureSuite) }
            fixtureDefaults.set(true, forKey: PrivacySharingChoices.usageKey)
            let store = UsageStatistics(
                cloudURL: "https://festive-cobra-664.eu-west-1.convex.cloud", defaults: fixtureDefaults)
            store.startOnboarding()
            for metric in [
                AnalyticsMetric.onboardingStepWelcomeViewed, .onboardingStepLanguageViewed, .onboardingStepDemoViewed,
                .onboardingStepDemoUsed, .onboardingStepEntryViewed,
            ] { store.record(metric) }
            store.completeOnboarding(.onboardingCompletedGuest)
            try await waitForUpload(store, fixtureDefaults)
            var reader = ReaderMeasurement()
            for metric in reader.begin(guest: true, restoration: true, notification: true) { store.record(metric) }
            for metric in reader.visible(offline: false) + reader.settleTarget(exact: true) { store.record(metric) }
            store.firstReaderSucceeded()
            try await waitForUpload(store, fixtureDefaults)
            for metric in [
                AnalyticsMetric.offlineActivationResultStarted, .offlineActivationResultActivated,
                .translationResultStarted, .translationResultQuota,
                .paywallResultShown, .paywallResultAvailable, .paywallResultPurchaseStarted,
                .purchaseResultMonthlyStarted, .purchaseResultConfirmed,
                .paywallResultConfirmed, .recoverableErrorTranslation, .recoverableErrorTranslationRecovered,
            ] { store.record(metric) }
            store.flush()
            try await waitForUpload(store, fixtureDefaults)
            XCTAssertEqual(store.clipped, 0)
            store.setSharing(false)
        }
    }
    private func waitForUpload(_ store: UsageStatistics, _ fixtureDefaults: UserDefaults) async throws {
        for _ in 0..<100 {
            if let data = fixtureDefaults.data(forKey: "analytics.counts.v1"),
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let pending = json["pending"] as? [Any], pending.isEmpty
            {
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Development fixture upload did not drain")
        store.setSharing(false)
    }
    func testSameOperationRecoveryExpiresAndClippedOrderingCannotResumeAcrossMidnight() throws {
        var time = Date(timeIntervalSince1970: 86_400 * 100 + 86_390)
        let store = UsageStatistics(cloudURL: "invalid", defaults: defaults, now: { time })
        store.record(.translationResultFailed)
        store.record(.offlineActivationResultActivated)
        store.record(.translationResultCache)
        store.record(.purchaseResultRestoreFailed)
        time.addTimeInterval(1801)
        store.record(.purchaseResultRestoreConfirmed)
        let raw = try XCTUnwrap(
            JSONSerialization.jsonObject(with: XCTUnwrap(defaults.data(forKey: "analytics.counts.v1")))
                as? [String: Any])
        let counterText = String(describing: raw)
        XCTAssertTrue(counterText.contains("recoverable_error.translation_recovered"))
        XCTAssertFalse(counterText.contains("recoverable_error.purchase_recovered"))
        store.clearPending()
        time = Date(timeIntervalSince1970: 86_400 * 200 + 86_390)
        for _ in 0..<39 { store.record(.translationResultCache) }
        store.record(.onboardingStepWelcomeViewed)
        store.record(.onboardingStepLanguageViewed)
        store.record(.onboardingStepDemoViewed)
        store.record(.onboardingStepEntryViewed)
        store.completeOnboarding(.onboardingCompletedGuest)
        time.addTimeInterval(20)
        store.record(.onboardingCompletedFirstReaderSuccess)
        let data = try XCTUnwrap(defaults.data(forKey: "analytics.counts.v1"))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("onboarding_step.ordered_first_reader"))
    }
    func testReadingActivationAndExactDayReturnSurviveRestartWithoutIdentity() throws {
        let day = 86_400.0
        var now = Date(timeIntervalSince1970: day * 100 + 100)
        let cohortKey = "analytics.readingCohort.v1"
        func counters() throws -> [String: Int] {
            let data = try XCTUnwrap(defaults.data(forKey: "analytics.counts.v1"))
            let state = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            return try XCTUnwrap(state["counts"] as? [String: Int])
        }
        let store = UsageStatistics(cloudURL: "invalid", defaults: defaults, now: { now })
        store.firstReaderSucceeded()
        XCTAssertNil(defaults.string(forKey: cohortKey))
        store.startOnboarding()
        now.addTimeInterval(60)
        store.completeOnboarding(.onboardingCompletedGuest)
        store.firstReaderSucceeded()
        store.firstReaderSucceeded()
        XCTAssertEqual(try counters()["onboarding_completed.activation_under_5m"], 1)
        XCTAssertEqual(defaults.string(forKey: cohortKey), "active:100:0")
        now.addTimeInterval(day)
        let restarted = UsageStatistics(cloudURL: "invalid", defaults: defaults, now: { now })
        restarted.firstReaderSucceeded()
        restarted.firstReaderSucceeded()
        XCTAssertEqual(try counters()["onboarding_completed.reading_return_d1"], 1)
        now.addTimeInterval(day * 2)
        restarted.firstReaderSucceeded()
        XCTAssertNil(try counters()["onboarding_completed.reading_return_d7"])
        now.addTimeInterval(day * 4)
        restarted.firstReaderSucceeded()
        restarted.firstReaderSucceeded()
        XCTAssertEqual(try counters()["onboarding_completed.reading_return_d7"], 1)
        XCTAssertEqual(defaults.string(forKey: cohortKey), "done")
        restarted.setSharing(false)
        XCTAssertNil(defaults.object(forKey: cohortKey))
        XCTAssertNil(defaults.object(forKey: "analytics.counts.v1"))
    }

    func testOnboardingReplayCountsOnlyAVisiblePostCompletionReader() throws {
        let store = UsageStatistics(cloudURL: "invalid", defaults: defaults)
        func counts() throws -> [String: Int] {
            let data = try XCTUnwrap(defaults.data(forKey: "analytics.counts.v1"))
            let state = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            return try XCTUnwrap(state["counts"] as? [String: Int])
        }
        for _ in 0..<2 {
            store.record(.onboardingStepWelcomeViewed)
            store.startOnboarding()
            store.record(.onboardingStepLanguageViewed)
        }
        store.record(.onboardingStepDemoViewed)
        store.record(.onboardingStepDemoUsed)
        store.record(.onboardingStepLanguageViewed)
        store.record(.onboardingStepDemoViewed)
        store.firstReaderSucceeded()  // An actual reader opened during the demo is still pre-completion.
        let previewOnly = try counts()
        XCTAssertEqual(previewOnly["onboarding_step.ordered_started"], 1)
        XCTAssertEqual(previewOnly["onboarding_step.ordered_language"], 1)
        XCTAssertEqual(previewOnly["onboarding_step.ordered_demo"], 1)
        XCTAssertEqual(previewOnly["onboarding_step.demo_used"], 1)
        XCTAssertNil(previewOnly["onboarding_step.ordered_completed"])
        XCTAssertNil(previewOnly["onboarding_step.ordered_first_reader"])
        XCTAssertNil(previewOnly["onboarding_completed.first_reader_success"])

        store.record(.onboardingStepEntryViewed)
        store.completeOnboarding(.onboardingCompletedGuest)
        XCTAssertEqual(try counts()["onboarding_step.ordered_completed"], 1)
        XCTAssertNil(try counts()["onboarding_step.ordered_first_reader"])  // Home is not Reader.
        var measurement = ReaderMeasurement()
        measurement.begin(guest: true, restoration: false, notification: false).forEach(store.record)
        XCTAssertNil(try counts()["onboarding_step.ordered_first_reader"])  // Loading is not visible text.
        measurement.visible(offline: false).forEach(store.record)
        XCTAssertTrue(measurement.rendered)
        store.firstReaderSucceeded()
        store.firstReaderSucceeded()
        XCTAssertEqual(try counts()["onboarding_step.ordered_first_reader"], 1)
        XCTAssertEqual(try counts()["onboarding_completed.first_reader_success"], 1)
    }

    func testAdditionalOnboardingStagesAreBoundedAnonymousReachCounts() throws {
        var now = Date(timeIntervalSince1970: 86_400 * 100 + 100)
        let store = UsageStatistics(cloudURL: "invalid", defaults: defaults, now: { now })
        store.record(.onboardingStepOrderedIntent)
        store.record(.onboardingStepWelcomeViewed)
        for _ in 0..<2 {
            store.record(.onboardingStepOrderedIntent)
            store.record(.onboardingStepOrderedSource)
            store.record(.onboardingStepOrderedAppearance)
            store.record(.onboardingStepOrderedDailyGoal)
            store.record(.onboardingStepOrderedWeeklyGoal)
        }
        now.addTimeInterval(1801)
        store.record(.onboardingStepOrderedReminder)
        let raw = try XCTUnwrap(
            JSONSerialization.jsonObject(with: XCTUnwrap(defaults.data(forKey: "analytics.counts.v1")))
                as? [String: Any])
        XCTAssertEqual(
            raw["counts"] as? [String: Int],
            [
                "onboarding_step.ordered_started": 1, "onboarding_step.ordered_intent": 1,
                "onboarding_step.ordered_source": 1, "onboarding_step.ordered_appearance": 1,
                "onboarding_step.ordered_daily_goal": 1, "onboarding_step.ordered_weekly_goal": 1,
            ])
        store.setSharing(false)
        XCTAssertNil(defaults.data(forKey: "analytics.counts.v1"))
    }
    func testPaywallSequenceRejectsOutOfOrderAndRepeatedStages() throws {
        let store = UsageStatistics(cloudURL: "invalid", defaults: defaults)
        store.record(.paywallResultConfirmed)
        for _ in 0..<2 {
            store.record(.paywallResultShown)
            store.record(.paywallResultAvailable)
            store.record(.paywallResultPurchaseStarted)
        }
        store.record(.paywallResultConfirmed)
        store.record(.paywallResultConfirmed)
        let data = try XCTUnwrap(defaults.data(forKey: "analytics.counts.v1"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(
            json["counts"] as? [String: Int],
            [
                "paywall_result.shown": 1, "paywall_result.available": 1, "paywall_result.purchase_started": 1,
                "paywall_result.confirmed": 1,
            ])
    }
    func testCorruptRetryStateCannotOverflowOrRestoreUnboundedAttempts() throws {
        let hour = Int(Date().timeIntervalSince1970 / 3600)
        let summary: [String: Any] = [
            "version": 1, "platform": "ios", "batchId": UUID().uuidString.lowercased(), "hour": hour,
            "counters": [["metric": "reader_open_result.guest_online", "count": 1]],
        ]
        for invalidHour in [hour, Int.max] {
            defaults.set(true, forKey: "analytics.sharing")
            let raw: [String: Any] = [
                "day": hour / 24, "admitted": 0, "hour": invalidHour, "counts": [:],
                "pending": [["summary": summary, "attempts": -100]],
            ]
            defaults.set(try JSONSerialization.data(withJSONObject: raw), forKey: "analytics.counts.v1")
            let store = UsageStatistics(cloudURL: "invalid", defaults: defaults)
            store.record(.readerOpenResultGuestOnline)
            let clean = try XCTUnwrap(defaults.data(forKey: "analytics.counts.v1"))
            XCTAssertFalse(String(decoding: clean, as: UTF8.self).contains("-100"))
            store.setSharing(false)
        }
    }
    func testFirstConsentStartsWithNoCollectionAndNoImplicitBacklog() {
        defaults.removeObject(forKey: PrivacySharingChoices.usageKey)
        defaults.set(Data("old implicit counters".utf8), forKey: "analytics.counts.v1")
        defaults.set("active:1:0", forKey: "analytics.readingCohort.v1")
        let store = UsageStatistics(cloudURL: "invalid", defaults: defaults)
        XCTAssertNil(store.recordedChoice)
        XCTAssertFalse(store.sharing)
        store.record(.readerOpenResultGuestOnline)
        store.flush()
        XCTAssertNil(defaults.data(forKey: "analytics.counts.v1"))
        XCTAssertNil(defaults.object(forKey: "analytics.readingCohort.v1"))
        store.setUserChoice(true)
        XCTAssertTrue(store.sharing)
        store.record(.readerOpenResultGuestOnline)
        XCTAssertNotNil(defaults.data(forKey: "analytics.counts.v1"))
        store.setUserChoice(false)
        XCTAssertFalse(UsageStatistics(cloudURL: "invalid", defaults: defaults).sharing)
        XCTAssertNil(defaults.data(forKey: "analytics.counts.v1"))
    }

    func testOneTimePromptOnlyWhenNeitherChoiceWasRecorded() {
        defaults.removeObject(forKey: PrivacySharingChoices.usageKey)
        XCTAssertTrue(PrivacySharingChoices(defaults: defaults).shouldOffer)
        defaults.set(false, forKey: PrivacySharingChoices.usageKey)
        XCTAssertFalse(PrivacySharingChoices(defaults: defaults).shouldOffer)
        defaults.removeObject(forKey: PrivacySharingChoices.usageKey)
        defaults.set(true, forKey: PrivacySharingChoices.crashKey)
        XCTAssertFalse(PrivacySharingChoices(defaults: defaults).shouldOffer)
        defaults.removeObject(forKey: PrivacySharingChoices.crashKey)
        defaults.set(true, forKey: PrivacySharingChoices.offeredKey)
        let dismissed = PrivacySharingChoices(defaults: defaults)
        XCTAssertFalse(dismissed.shouldOffer)
        XCTAssertNil(dismissed.usage)
        XCTAssertNil(dismissed.crash)
    }

    func testLocalPreviewChoicePersistsWithoutCollectionOrLegacyBacklog() {
        defaults.removeObject(forKey: PrivacySharingChoices.usageKey)
        defaults.set(Data("old implicit counters".utf8), forKey: "analytics.counts.v1")
        let store = UsageStatistics(
            cloudURL: "https://fixture.convex.cloud", defaults: defaults, collectionAllowed: false)
        store.setUserChoice(true)
        XCTAssertEqual(store.recordedChoice, true)
        XCTAssertFalse(store.sharing)
        store.record(.readerOpenResultGuestOnline)
        store.flush()
        XCTAssertNil(defaults.data(forKey: "analytics.counts.v1"))
        XCTAssertEqual(
            UsageStatistics(cloudURL: "invalid", defaults: defaults, collectionAllowed: false).recordedChoice, true)
    }

    func testMalformedPrivacyChoiceFailsClosedEvenWhenNSNumberIsOne() {
        for value in [0, 1, 2, 42] {
            defaults.removeObject(forKey: "analytics.sharing")
            defaults.set(value, forKey: "analytics.sharing")
            XCTAssertFalse(UsageStatistics(cloudURL: "invalid", defaults: defaults).sharing)
        }
        defaults.set(true, forKey: "analytics.sharing")
        XCTAssertTrue(UsageStatistics(cloudURL: "invalid", defaults: defaults).sharing)
    }
    func testExternalBetaDoesNotResumeOrChangeStoredAnalytics() {
        let pending = Data("existing counters".utf8)
        defaults.set(true, forKey: "analytics.sharing")
        defaults.set(pending, forKey: "analytics.counts.v1")
        let store = UsageStatistics(
            cloudURL: "https://fixture.convex.cloud", defaults: defaults, collectionAllowed: false)
        store.setSharing(true)
        store.record(.readerOpenResultGuestOnline)
        store.flush()
        store.clearPending()
        XCTAssertFalse(store.sharing)
        XCTAssertTrue(defaults.bool(forKey: "analytics.sharing"))
        XCTAssertEqual(defaults.data(forKey: "analytics.counts.v1"), pending)
    }

    func testClosedCatalogAndPreparedExamples() {
        XCTAssertEqual(Set(AnalyticsMetric.allCases.map { $0.rawValue.split(separator: ".")[0] }).count, 10)
        XCTAssertEqual(Set(PreparedTranslationExample.translations.keys), Set(SupportedLanguages.all.map(\.code)))
        XCTAssertEqual(PreferencesStore.suggestedLanguage(["de-DE", "kk-KZ", "en-US"]), "kk")
        XCTAssertEqual(PreferencesStore.suggestedLanguage(["zz-ZZ"]), "en")
    }
    func testReaderCancellationRecoveryAndTargetVerdictsAreDistinct() {
        var cancelled = ReaderMeasurement()
        _ = cancelled.begin(guest: true, restoration: false, notification: false)
        XCTAssertEqual(cancelled.close(), [.readerOpenResultAbandoned])
        XCTAssertEqual(cancelled.failure(), [])
        var failedTarget = ReaderMeasurement()
        _ = failedTarget.begin(guest: true, restoration: true, notification: true)
        _ = failedTarget.failure()
        XCTAssertEqual(failedTarget.close(), [.restorationResultFailed, .notificationOpenResultFailed])
        var reader = ReaderMeasurement()
        _ = reader.begin(guest: true, restoration: true, notification: true)
        XCTAssertEqual(reader.failure(), [.readerOpenResultFailed, .recoverableErrorReader])
        XCTAssertEqual(reader.failure(), [])
        XCTAssertEqual(
            reader.visible(offline: false),
            [.readerOpenResultGuestStarted, .readerOpenResultGuestOnline, .recoverableErrorReaderRecovered])
        XCTAssertEqual(
            reader.settleTarget(exact: false), [.restorationResultFallback, .notificationOpenResultFallback])
        XCTAssertEqual(reader.settleTarget(exact: true), [])
        XCTAssertEqual(reader.failure(), [.recoverableErrorReader])
        XCTAssertEqual(reader.visible(offline: true), [.recoverableErrorReaderRecovered])
    }
    func testStrictNativeDecoderRejectsUnknownFieldsAndValues() throws {
        let valid: [String: Any] = [
            "version": 1, "platform": "ios", "batchId": UUID().uuidString.lowercased(), "hour": 1,
            "counters": [["metric": "onboarding_completed.guest", "count": 1]],
        ]
        let decoder = JSONDecoder()
        XCTAssertNoThrow(try decoder.decode(AnalyticsSummary.self, from: JSONSerialization.data(withJSONObject: valid)))
        for key in ["text", "locale", "token", "email", "canonicalId", "notes", "properties"] {
            var dirty = valid
            dirty[key] = "PRIVATE_CANARY"
            XCTAssertThrowsError(
                try decoder.decode(AnalyticsSummary.self, from: JSONSerialization.data(withJSONObject: dirty)))
        }
        var nested = valid
        nested["counters"] = [["metric": "onboarding_completed.guest", "count": 1, "text": "PRIVATE_CANARY"]]
        XCTAssertThrowsError(
            try decoder.decode(AnalyticsSummary.self, from: JSONSerialization.data(withJSONObject: nested)))
        for count in [-1, 0, 41] {
            nested["counters"] = [["metric": "onboarding_completed.guest", "count": count]]
            XCTAssertThrowsError(
                try decoder.decode(AnalyticsSummary.self, from: JSONSerialization.data(withJSONObject: nested)))
        }
    }
    func testFortyFactCapAndIndependentOptOut() throws {
        let store = UsageStatistics(cloudURL: "invalid", defaults: defaults)
        for _ in 0..<50 { store.record(.readerOpenResultGuestOnline) }
        let json = try XCTUnwrap(defaults.data(forKey: "analytics.counts.v1"))
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        XCTAssertEqual(raw["admitted"] as? Int, 40)
        XCTAssertEqual(store.clipped, 11)
        defaults.set(true, forKey: "diagnostics.consent")
        store.setSharing(false)
        XCTAssertNil(defaults.data(forKey: "analytics.counts.v1"))
        XCTAssertTrue(defaults.bool(forKey: "diagnostics.consent"))
        store.record(.onboardingCompletedGuest)
        XCTAssertNil(defaults.data(forKey: "analytics.counts.v1"))
        XCTAssertFalse(UsageStatistics(cloudURL: "invalid", defaults: defaults).sharing)
    }
    func testExpiryAndSignOutErasePendingFacts() throws {
        var time = Date(timeIntervalSince1970: 3_600_000)
        let store = UsageStatistics(cloudURL: "invalid", defaults: defaults, now: { time })
        store.record(.restorationResultExact)
        time.addTimeInterval(86_400)
        store.flush()
        let data = try XCTUnwrap(defaults.data(forKey: "analytics.counts.v1"))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("restoration_result.exact"))
        store.record(.onboardingCompletedGuest)
        store.clearPending()
        XCTAssertNil(defaults.data(forKey: "analytics.counts.v1"))
    }
    func testOrderedFunnelKeepsItsStartCohortAcrossMidnight() throws {
        var time = Date(timeIntervalSince1970: 86_400 * 100 + 86_390)
        let store = UsageStatistics(cloudURL: "invalid", defaults: defaults, now: { time })
        store.record(.onboardingStepWelcomeViewed)
        time.addTimeInterval(20)
        store.record(.onboardingStepLanguageViewed)
        store.record(.onboardingStepLanguageViewed)
        let data = try XCTUnwrap(defaults.data(forKey: "analytics.counts.v1"))
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let pending = try XCTUnwrap(raw["pending"] as? [[String: Any]])
        let summaries = pending.compactMap { $0["summary"] as? [String: Any] }
        XCTAssertTrue(summaries.contains { ($0["hour"] as? Int) == 100 * 24 + 23 })
        let counts = raw["counts"] as? [String: Int]
        let counters = summaries.flatMap { $0["counters"] as? [[String: Any]] ?? [] }
        let ordered = counters.filter { ($0["metric"] as? String) == "onboarding_step.ordered_language" }
            .reduce(0) { $0 + ($1["count"] as? Int ?? 0) }
        XCTAssertEqual(ordered + (counts?["onboarding_step.ordered_language"] ?? 0), 1)
    }
    func testRetryNeverSendsAfterQueueExpiry() async throws {
        var time = Date()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AnalyticsProtocol.self]
        let first = expectation(description: "Only the original request reaches the transport")
        let retry = expectation(description: "A 503 schedules a retry")
        AnalyticsProtocol.status = 503
        AnalyticsProtocol.receive = { _ in first.fulfill() }
        let store = UsageStatistics(
            cloudURL: "https://test.convex.cloud", defaults: defaults, now: { time },
            session: URLSession(configuration: config),
            sleep: { delay in
                XCTAssertTrue((Duration.seconds(10)...Duration.seconds(12)).contains(delay))
                time.addTimeInterval(86_400)
                AnalyticsProtocol.receive = { _ in XCTFail("The expired batch reached the transport") }
                retry.fulfill()
            }
        )
        defer {
            store.setSharing(false)
            AnalyticsProtocol.receive = nil
            AnalyticsProtocol.status = 204
        }
        store.record(.restorationResultExact)
        store.flush()
        await fulfillment(of: [first, retry], timeout: 3, enforceOrder: true)
        await store.waitForCurrentUpload()
        let data = try XCTUnwrap(defaults.data(forKey: "analytics.counts.v1"))
        let state = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertTrue(try XCTUnwrap(state["pending"] as? [Any]).isEmpty)
    }
    #if DEBUG && targetEnvironment(simulator)
    func testDirectSessionReplacementCannotRecoverAnotherAccountsFailure() throws {
        let app = try XCTUnwrap(AppEnvironment.activeForStoreVerification)
        let fixture = "pk_test_" + Data("example.invalid$".utf8).base64EncodedString()
        try XCTSkipUnless(app.config.convexURL == "https://example.invalid")
        try XCTSkipUnless(app.config.clerkPublishableKey == fixture)
        try XCTSkipUnless(currentLibrarySession() == nil)
        let fixtureDefaults = UserDefaults(suiteName: "hadithly.analytics.fixture")!
        let first = "H38_PRIVATE_first"
        let second = "H38_PRIVATE_second"
        let key = "analytics.counts.v1"
        let sharing = app.analytics.sharing
        defer { app.analytics.setSharing(sharing) }
        app.analytics.setSharing(true)
        app.analytics.record(.translationResultFailed)
        let beforeFirstObservation = try XCTUnwrap(fixtureDefaults.data(forKey: key))
        app.accountSessionChanged(from: nil, to: first)
        XCTAssertEqual(fixtureDefaults.data(forKey: key), beforeFirstObservation)
        app.accountSessionChanged(from: first, to: first)
        let retained = try XCTUnwrap(fixtureDefaults.data(forKey: key))
        let retainedState = String(decoding: retained, as: UTF8.self)
        XCTAssertTrue(retainedState.contains(AnalyticsMetric.translationResultFailed.rawValue))
        app.accountSessionChanged(from: first, to: second)
        XCTAssertNil(fixtureDefaults.data(forKey: key))
        app.analytics.record(.translationResultCache)
        app.accountSessionChanged(from: second, to: second)
        let data = try XCTUnwrap(fixtureDefaults.data(forKey: key))
        let state = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(state.contains(AnalyticsMetric.translationResultCache.rawValue))
        XCTAssertFalse(state.contains("translation_recovered"))
        XCTAssertFalse(state.contains(AnalyticsMetric.translationResultFailed.rawValue))
        XCTAssertFalse(state.contains("H38_PRIVATE_"))
        app.handleSignOut()
        XCTAssertNil(fixtureDefaults.data(forKey: key))
        app.analytics.setSharing(false)
        app.accountSessionChanged(from: nil, to: first)
        app.accountSessionChanged(from: first, to: second)
        app.analytics.record(.translationResultCache)
        XCTAssertFalse(app.analytics.sharing)
        XCTAssertNil(fixtureDefaults.data(forKey: key))
    }
    #endif

    func testWithdrawalDuringRetryAndAccountChangeDiscardPriorCounts() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AnalyticsProtocol.self]
        let session = URLSession(configuration: config)
        let endpoint = "https://test.convex.cloud"
        let first = expectation(description: "first account failed")
        let retry = expectation(description: "withdraw during backoff")
        AnalyticsProtocol.status = 503
        AnalyticsProtocol.receive = { _ in first.fulfill() }
        defer {
            AnalyticsProtocol.receive = nil
            AnalyticsProtocol.status = 204
            session.invalidateAndCancel()
        }
        var original: UsageStatistics?
        original = UsageStatistics(
            cloudURL: endpoint, defaults: defaults, session: session,
            sleep: { _ in
                original?.setSharing(false)
                retry.fulfill()
            }
        )
        original?.record(.restorationResultExact)
        original?.flush()
        await fulfillment(of: [first, retry], timeout: 3, enforceOrder: true)
        original = nil
        XCTAssertNil(defaults.data(forKey: "analytics.counts.v1"))
        let next = UsageStatistics(cloudURL: endpoint, defaults: defaults, session: session)
        XCTAssertFalse(next.sharing)
        next.setSharing(true)
        next.record(.restorationResultExact)
        next.clearPending()
        next.record(.readerOpenResultGuestOnline)
        let stored = try XCTUnwrap(defaults.data(forKey: "analytics.counts.v1"))
        XCTAssertFalse(String(decoding: stored, as: UTF8.self).contains("restoration_result.exact"))
        AnalyticsProtocol.status = 204
        let sent = expectation(description: "next account sent")
        AnalyticsProtocol.receive = { request in
            Self.assertOnlyGuestCounter(request)
            sent.fulfill()
        }
        next.flush()
        await fulfillment(of: [sent], timeout: 3)
        await next.waitForCurrentUpload()
    }
    private nonisolated static func assertOnlyGuestCounter(_ request: URLRequest) {
        var bytes = request.httpBody ?? Data()
        if let stream = request.httpBodyStream, bytes.isEmpty {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                bytes.append(buffer, count: count)
            }
        }
        do {
            let summary = try JSONDecoder().decode(AnalyticsSummary.self, from: bytes)
            XCTAssertEqual(summary.counters, [AnalyticsCounter(metric: .readerOpenResultGuestOnline, count: 1)])
        } catch { XCTFail("Invalid serialized analytics summary") }
    }

    func testActualSerializedRequestHasNoAuthCookieIdentityOrContent() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AnalyticsProtocol.self]
        let captured = expectation(description: "summary sent")
        AnalyticsProtocol.receive = { request in
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            XCTAssertEqual(request.url?.path, "/analytics/summary")
            Self.assertOnlyGuestCounter(request)
            captured.fulfill()
        }
        let store = UsageStatistics(
            cloudURL: "https://test.convex.cloud", defaults: defaults, session: URLSession(configuration: config))
        store.record(.readerOpenResultGuestOnline)
        store.flush()
        await fulfillment(of: [captured], timeout: 3)
        store.setSharing(false)
        AnalyticsProtocol.receive = nil
    }
}

private final class AnalyticsProtocol: URLProtocol {
    static var receive: ((URLRequest) -> Void)?
    static var status = 204
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.receive?(request)
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!,
            cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
