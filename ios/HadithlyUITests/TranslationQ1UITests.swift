import XCTest

final class TranslationQ1UITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch(_ state: String? = nil, theme: String = "dark", locale: String = "en") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["HADITHLY_UI_TESTING"] = "1"
        app.launchArguments = ["-R6AReaderFixture"]
        app.launchEnvironment["Q1_LANGUAGE"] = "ru"
        app.launchEnvironment["Q1_STATE"] = state
        app.launchEnvironment["Q1_UI_LOCALE"] = locale
        app.launchEnvironment["POLISH_THEME"] = theme
        app.launchEnvironment["R6A_ARABIC_VISIBLE"] = "false"
        app.launch()
        return app
    }

    private func launchInk(_ fixture: String, arabic: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-R6AReaderFixture"]
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "INK_FIXTURE": fixture, "POLISH_THEME": "paper",
            "R6A_ARABIC_VISIBLE": arabic ? "true" : "false",
        ]
        app.launch()
        return app
    }

    func testCachedTranslationShowsOnlyRetainedSources() {
        let app = launch("sources")
        let sources = app.buttons["reader.translationSources"].firstMatch
        XCTAssertTrue(sources.waitForExistence(timeout: 10))
        capture("cached-sources", app)
        sources.tap()
        XCTAssertTrue(app.descendants(matching: .any)["reader.sourceSheet"].firstMatch.waitForExistence(timeout: 5))
        capture("translation-source-sheet", app)
    }

    func testInkReadingRecording() {
        for (fixture, arabic, number, prefix) in [
            ("short", true, "1", "I heard the Messenger"), ("long", false, "3", "Aisha related"),
        ] {
            let app = launchInk(fixture, arabic: arabic)
            let label = app.buttons.matching(identifier: "reader.hadithLabel").firstMatch
            let generate = app.buttons.matching(identifier: "reader.generateTranslation").firstMatch
            XCTAssertTrue(generate.waitForExistence(timeout: 20))
            XCTAssertTrue(label.label.contains(number))
            let original = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
            XCTAssertEqual(original.exists, arabic)
            let anchor = label.frame.minY
            let originalFrame = arabic ? original.frame : .zero
            generate.tap()
            let result = app.staticTexts.matching(identifier: "reader.aiTranslation").firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 8))
            XCTAssertTrue(result.label.hasPrefix(prefix))
            XCTAssertEqual(label.frame.minY, anchor, accuracy: 1)
            if arabic { XCTAssertEqual(original.frame, originalFrame) }
            let frame = result.frame
            Thread.sleep(forTimeInterval: 0.8)
            XCTAssertEqual(result.frame, frame)
            capture("ink-" + fixture, app)
            app.swipeUp()
            XCTAssertLessThan(result.frame.minY, frame.minY)
            app.swipeDown()
            XCTAssertTrue(result.exists)
            app.terminate()
        }
    }

    func testInkFeedbackRecording() {
        let app = launchInk("feedback", arabic: false)
        let generate = app.buttons.matching(identifier: "reader.generateTranslation").firstMatch
        XCTAssertTrue(generate.waitForExistence(timeout: 20))
        generate.tap()
        XCTAssertTrue(app.staticTexts.matching(identifier: "reader.aiTranslation").firstMatch.waitForExistence(timeout: 8))
        let next = app.buttons["reader.nextPage"].firstMatch
        XCTAssertTrue(next.exists)
        if next.isHittable { next.tap() }
        else { app.swipeLeft() }
        XCTAssertTrue(generate.waitForExistence(timeout: 12))
        generate.tap()
        let retry = app.buttons.matching(identifier: "reader.retryTranslation").firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Translation couldn’t finish"].exists)
        XCTAssertTrue(retry.isEnabled)
        retry.tap()
        XCTAssertTrue(app.staticTexts["reader.translationRetryAt"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Translation temporarily unavailable"].exists)
        XCTAssertFalse(retry.isEnabled)
        let retryEnabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: retry)
        XCTAssertEqual(XCTWaiter.wait(for: [retryEnabled], timeout: 24), .completed)
        retry.tap()
        let plans = app.buttons.matching(identifier: "reader.quotaPaywall").firstMatch
        XCTAssertTrue(plans.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Translation allowance used"].exists)
        XCTAssertTrue(app.staticTexts["reader.translationRetryAt"].firstMatch.exists)
        plans.tap()
        XCTAssertTrue(app.buttons["paywall.close"].waitForExistence(timeout: 8))
        app.buttons["paywall.close"].tap()
        XCTAssertTrue(plans.waitForExistence(timeout: 8))
    }

    func testOpeningAndPagingWaitForExplicitHadithAction() {
        let app = launch()
        let generate = app.buttons.matching(identifier: "reader.generateTranslation").firstMatch
        XCTAssertTrue(generate.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(generate.frame.height, 44)
        XCTAssertFalse(app.buttons["reader.quotaPaywall"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["reader.translationAllowance"].exists)
        app.buttons["reader.nextPage"].tap()
        XCTAssertTrue(generate.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["reader.quotaPaywall"].exists)
        generate.tap()
        XCTAssertTrue(app.staticTexts["Sign in from Settings to translate this hadith."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["reader.quotaPaywall"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["reader.translationAllowance"].exists)
    }

    func testCooldownHasOneDateAndDisablesPrematureRetry() {
        let app = launch("cooldown")
        let retry = app.buttons["reader.retryTranslation"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertFalse(retry.isEnabled)
        XCTAssertEqual(app.staticTexts.matching(identifier: "reader.translationRetryAt").count, 1)
        XCTAssertTrue(app.staticTexts["Translation temporarily unavailable"].exists)
        XCTAssertFalse(app.buttons["reader.quotaPaywall"].exists)
        capture("cooldown", app)
    }

    func testProLimitHasAvailabilityWithoutAnotherUpgradeOffer() {
        let app = launch("paid-quota")
        XCTAssertTrue(app.staticTexts["Translation allowance used"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["reader.translationRetryAt"].exists)
        XCTAssertFalse(app.buttons["reader.quotaPaywall"].exists)
        capture("pro-limit", app)
    }

    func testElapsedQuotaAvailabilityOffersRetry() {
        let app = launch("quota-ready")
        let retry = app.buttons["reader.retryTranslation"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertTrue(retry.isEnabled)
        XCTAssertFalse(app.buttons["reader.quotaPaywall"].exists)
        XCTAssertFalse(app.staticTexts["reader.translationRetryAt"].exists)
    }

    func testReaderStatusGalleryAcrossThemesAndArabic() {
        for (state, theme, locale) in [("", "light", "en"), ("loading", "paper", "en"), ("rate", "dark", "en"), ("quota", "light", "en"), ("quota", "paper", "ar")] {
            let app = launch(state, theme: theme, locale: locale)
            XCTAssertTrue(app.descendants(matching: .any)["reader.translationStatus"].firstMatch.waitForExistence(timeout: 10))
            if locale == "ar" {
                XCTAssertTrue(app.staticTexts["reader.translationAllowance"].label.contains("ترجمة"))
                XCTAssertTrue(app.staticTexts["reader.translationRetryAt"].label.contains("المحاولة"))
            }
            capture("\(state.isEmpty ? "missing" : state)-\(theme)-\(locale)", app)
            app.terminate()
        }
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "reader-status-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testQuotaShowsAllowanceRetryAndPlansOnlyForRejectedHadith() {
        let app = launch("quota")
        XCTAssertTrue(app.buttons["reader.quotaPaywall"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["reader.translationAllowance"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["reader.translationRetryAt"].exists)
    }

    func testQuotaWithUnavailableAllowanceStillOffersAnExplicitPlanAction() {
        let app = launch("quota-unknown")
        XCTAssertTrue(app.buttons["reader.quotaPaywall"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["reader.translationAllowance"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["paywall.quota"].exists)
    }

    func testRateFailureDoesNotOfferPaywall() {
        let app = launch("rate")
        XCTAssertTrue(app.buttons["reader.retryTranslation"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["reader.quotaPaywall"].exists)
    }

    func testCachedExactLocaleRendersForGuest() {
        let app = launch("cached")
        XCTAssertTrue(app.staticTexts["Cached exact-locale text"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["reader.quotaPaywall"].exists)
        XCTAssertFalse(app.staticTexts["reader.translationAllowance"].exists)
    }

    func testQ2QuotaPaywallShowsFiniteAllowanceOwnAccountAndNoWeeklyProduct() {
        let app = launch("quota")
        let plans = app.buttons["reader.quotaPaywall"]
        XCTAssertTrue(plans.waitForExistence(timeout: 10))
        plans.tap()
        for _ in 0..<5 where !app.staticTexts["5"].isHittable { app.swipeUp() }
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label == %@", "New AI translations per rolling 7 days."))
                .firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["5"].exists)
        XCTAssertTrue(app.staticTexts["100"].exists)
        XCTAssertTrue(
            app.staticTexts.matching(
                NSPredicate(
                    format: "label == %@",
                    "Use Hadithly+ on your own iOS and Android devices with the same Hadithly account. Family Sharing is off."
                )
            ).firstMatch.exists)
        for _ in 0..<6 where !app.buttons["paywall.restore"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["paywall.restore"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Weekly"].exists)
        let restore = app.buttons["paywall.restore"]
        if !restore.isHittable { app.swipeUp() }
        restore.tap()
        XCTAssertTrue(
            app.staticTexts["Use your original Hadithly account to finish or restore this purchase."].waitForExistence(
                timeout: 5))
        app.buttons["paywall.close"].tap()
        XCTAssertTrue(plans.waitForExistence(timeout: 5))
    }
}
