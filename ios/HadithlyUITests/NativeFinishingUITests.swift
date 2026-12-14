import AppIntents
import XCTest
import UIKit

final class NativeFinishingUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDownWithError() throws { XCUIApplication().terminate(); XCUIApplication(bundleIdentifier: "com.apple.Preferences").terminate() }

    func testFirstReadingAbsenceOffersLanguageChoiceWithoutFalseContent() {
        let app = launch("first-reading-unavailable-ru", theme: "light", locale: "ru")
        let choose = app.buttons["onboarding.chooseReadingLanguage"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["onboarding.dailyRetry"].exists)
        XCTAssertFalse(element("onboarding.dailyText", app).exists)
        capture("first-reading-unavailable-ru", app)
        choose.tap()
        XCTAssertTrue(element("firstReading.fixture.language", app).exists)
    }

    func testFirstReadingRecoveryShowsExactTextAndTarget() {
        let app = launch("first-reading-failed", theme: "paper")
        let retry = app.buttons["onboarding.dailyRetry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        capture("first-reading-failed", app)
        retry.tap()
        XCTAssertTrue(app.staticTexts["Exact ru translation"].waitForExistence(timeout: 5))
        XCTAssertFalse(retry.exists)
        XCTAssertFalse(app.buttons["onboarding.openReading"].exists)
        XCTAssertTrue(element("hadith.text.arabic", app).waitForExistence(timeout: 5))
        app.buttons["onboarding.readingCredits"].tap()
        XCTAssertTrue(element("onboarding.translationSource", app).exists)
        XCTAssertTrue(app.links["Fixture display permission"].waitForExistence(timeout: 5))
        capture("first-reading-ready", app)
        app.buttons["onboarding.openReading"].tap()
        XCTAssertEqual(app.staticTexts["firstReading.fixture.target"].label, "sunnah_now:bukhari:1")
    }

    func testDailyFirstReadingShowsExactSourceAndArabic() {
        let app = launch("first-reading-daily-ru", theme: "light")
        let reference = element("onboarding.reference", app)
        XCTAssertTrue(reference.waitForExistence(timeout: 10))
        XCTAssertTrue(reference.label.contains("2"))
        XCTAssertTrue(element("hadith.text.arabic", app).exists)
        app.buttons["onboarding.readingCredits"].tap()
        XCTAssertTrue(element("onboarding.translationSource", app).exists)
        capture("first-reading-daily", app)
    }

    func testFirstReadingArabicOriginalIsNotDuplicatedAsTranslation() {
        let app = launch("first-reading-original-ar", theme: "paper", locale: "ar")
        XCTAssertTrue(element("hadith.text.arabic", app).waitForExistence(timeout: 10))
        XCTAssertFalse(element("hadith.text.translation", app).exists)
        XCTAssertFalse(app.buttons["onboarding.dailyRetry"].exists)
        capture("first-reading-original-ar", app)
    }

    func testFirstReadingSubscriptionWithdrawalClearsText() {
        let app = launch("first-reading-stream-withdrawal", theme: "light")
        XCTAssertTrue(app.staticTexts["Exact ru translation"].waitForExistence(timeout: 10))
        app.buttons["firstReading.fixture.withdraw"].tap()
        XCTAssertTrue(element("onboarding.readingUnavailable", app).waitForExistence(timeout: 5))
        XCTAssertFalse(element("onboarding.dailyText", app).exists)
    }

    func testFirstReadingExpiresWithoutAnotherServerEmission() {
        let app = launch("first-reading-stream-expiry", theme: "light")
        XCTAssertTrue(app.staticTexts["Exact ru translation"].waitForExistence(timeout: 10))
        XCTAssertTrue(element("onboarding.readingUnavailable", app).waitForExistence(timeout: 10))
        XCTAssertFalse(element("onboarding.dailyText", app).exists)
    }

    func testFirstReadingLanguageChangeCancelsOldSubscription() {
        let app = launch("first-reading-stream-language", theme: "light")
        XCTAssertTrue(app.staticTexts["Exact ru translation"].waitForExistence(timeout: 10))
        app.buttons["firstReading.fixture.switch"].tap()
        XCTAssertTrue(app.staticTexts["Existing English 1"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["firstReading.fixture.stopped"].label, "ru")
        app.buttons["firstReading.fixture.withdraw"].tap()
        XCTAssertTrue(app.staticTexts["Existing English 1"].exists)
        XCTAssertFalse(app.staticTexts["Exact ru translation"].exists)
    }

    @MainActor func testLiveFirstReadingsOpenTheirActualCanonicalTargets() async throws {
        for locale in ["en", "ar", "ru", "kk"] {
            var request = URLRequest(url: URL(string: "https://festive-cobra-664.eu-west-1.convex.cloud/api/query")!)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["path": "firstReading:get", "args": ["translationLocale": locale, "timezone": TimeZone.current.identifier], "format": "json"])
            let (data, _) = try await URLSession.shared.data(for: request)
            let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let ready = try XCTUnwrap(envelope["value"] as? [String: Any])
            XCTAssertEqual(ready["kind"] as? String, "ready")
            let reading = try XCTUnwrap(ready["reading"] as? [String: Any])
            let text = try XCTUnwrap(reading["text"] as? [String: Any])
            let number = try XCTUnwrap(reading["providerHadithId"] as? String)
            let slug = try XCTUnwrap(reading["collectionSlug"] as? String)
            let app = XCUIApplication()
            app.launchArguments = ["-NativeFinishingFixture"]
            app.launchEnvironment = [
                "HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "demo", "FINISH_THEME": "light", "FINISH_LOCALE": "en",
                "FINISH_TRANSLATION_LOCALE": locale,
            ]
            app.launch()
            let open = app.buttons["onboarding.openReading"]
            XCTAssertTrue(
                element("onboarding.reference", app).waitForExistence(timeout: 20), "Live first reading for \(locale)")
            if locale != "ar" {
                XCTAssertTrue(element("hadith.text.translation", app).waitForExistence(timeout: 6))
                XCTAssertEqual(element("hadith.text.translation", app).label, text["text"] as? String)
                XCTAssertTrue(element("hadith.text.translation", app).isHittable)
            }
            capture("live-first-reading-\(locale)", app)
            if app.buttons["onboarding.readingCredits"].exists {
                app.buttons["onboarding.readingCredits"].tap()
            } else {
                element("onboarding.reference", app).press(forDuration: 1)
                app.buttons["Sources"].tap()
            }
            XCTAssertTrue(open.waitForExistence(timeout: 5))
            open.tap()
            let name = slug == "bukhari" ? "Bukhari" : "Muslim"
            let target = app.buttons.matching(identifier: "reader.hadithLabel").matching(NSPredicate(format: "label CONTAINS %@", "\(name) – \(number)")).firstMatch
            XCTAssertTrue(target.waitForExistence(timeout: 30), "Reader opened exact target \(slug):\(number)")
            XCTAssertTrue(target.isHittable)
            capture("live-first-reading-target-\(locale)", app)
            app.terminate()
        }
    }

    func testWelcomeShelfReturnsToLanguageSelection() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeFinishingFixture", "-AppleLanguages", "(ru-RU)", "-AppleLocale", "ru_RU"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "welcome", "FINISH_LOCALE": "en"]
        app.launch()
        let start = app.buttons["onboarding.getStarted"]
        XCTAssertTrue(start.waitForExistence(timeout: 30))
        let origin = start.frame
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.4))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.4))
        right.press(forDuration: 0.12, thenDragTo: left)
        left.press(forDuration: 0.12, thenDragTo: right)
        XCTAssertEqual(start.frame, origin)
        start.tap()
        let back = app.buttons["onboarding.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboarding.language.en"].exists)
        let english = app.buttons["onboarding.language.en"]
        let russian = app.buttons["onboarding.language.ru"]
        XCTAssertTrue(english.isSelected)
        russian.tap()
        XCTAssertTrue(russian.isSelected)
        english.tap()
        XCTAssertTrue(english.isSelected)
        back.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }

    func testAnnualTotalRemainsVisibleWhenSwitchingPlans() {
        let app = launch("paywall-total")
        let annual = app.buttons["paywall.annual"]
        XCTAssertTrue(annual.waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["$24.99"].exists)
        app.buttons["paywall.monthly"].tap()
        XCTAssertTrue(app.buttons["paywall.monthly"].isSelected)
        XCTAssertTrue(app.staticTexts["$24.99"].exists)
        annual.tap()
        XCTAssertTrue(annual.isSelected)
    }

    func testWelcomeDetectsSystemLanguageBeforeAnySelection() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeFinishingFixture", "-AppleLanguages", "(ru-RU)", "-AppleLocale", "ru_RU"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "fresh-install"]
        app.launch()
        let start = app.buttons["onboarding.getStarted"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertEqual(start.label, "Начать")
        capture("fresh-welcome-system-russian", app)
    }

    func testWadiLanguageDragMirrorsAfterSettle() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeFinishingFixture", "-AppleLanguages", "(ar-SA)", "-AppleLocale", "ar_SA"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "language", "FINISH_LOCALE": "en"]
        app.launch()
        let back = app.buttons["onboarding.back"]
        let english = app.buttons["onboarding.language.en"]
        let arabic = app.buttons["onboarding.language.ar"]
        XCTAssertTrue(english.waitForExistence(timeout: 20))
        XCTAssertTrue(english.isSelected)
        XCTAssertTrue(arabic.isHittable)
        XCTAssertLessThan(back.frame.midX, app.frame.midX)
        let center = CGVector(dx: 0.5, dy: 0.5)
        for (target, previous, rtl) in [(arabic, english, true), (english, arabic, false)] {
            target.coordinate(withNormalizedOffset: center).press(
                forDuration: 0.1, thenDragTo: previous.coordinate(withNormalizedOffset: center),
                withVelocity: .slow, thenHoldForDuration: 0.3
            )
            let mirrored = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in
                    target.isSelected && (back.frame.midX > app.frame.midX) == rtl
                }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [mirrored], timeout: 5), .completed)
            capture(rtl ? "wadi-rtl-release" : "wadi-ltr-release", app)
        }
    }

    func testWadiGlassDrag() {
        let app = launch("language")
        let next = app.buttons["onboarding.continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 20))
        let initial = next.frame
        capture("glass-idle", app)
        let center = next.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let outside = center.withOffset(CGVector(dx: 96, dy: -132))
        center.press(forDuration: 0.55, thenDragTo: outside, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(app.buttons["onboarding.language.en"].exists)
        XCTAssertEqual(next.frame.minY, initial.minY, accuracy: 1)
        capture("glass-released", app)
        next.tap()
        XCTAssertTrue(app.buttons["onboarding.theme.original"].waitForExistence(timeout: 10))
        let back = app.buttons["onboarding.back"]
        let origin = back.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        origin.press(
            forDuration: 0.5, thenDragTo: origin.withOffset(CGVector(dx: 128, dy: 36)),
            withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(app.buttons["onboarding.theme.original"].exists)
        back.tap()
        XCTAssertTrue(app.buttons["onboarding.language.en"].waitForExistence(timeout: 5))
    }

    func testWadiOnboardingProgression() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeFinishingFixture", "-WadiFirstReadingDelay"]
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "welcome",
            "FINISH_THEME": "dark", "FINISH_LOCALE": "en",
            "FINISH_TRANSLATION_LOCALE": "en",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["onboarding.getStarted"].waitForExistence(timeout: 35))
        capture("wadi-01-welcome", app)
        app.buttons["onboarding.getStarted"].tap()
        let english = app.buttons["onboarding.language.en"]
        XCTAssertTrue(english.waitForExistence(timeout: 10))
        XCTAssertTrue(english.isSelected)
        XCTAssertTrue(english.isHittable)
        XCTAssertEqual(english.frame.midY, app.frame.midY, accuracy: app.frame.height * 0.13)
        capture("wadi-02-language", app)
        let next = app.buttons["onboarding.continue"]
        next.tap()
        XCTAssertTrue(app.buttons["onboarding.theme.original"].waitForExistence(timeout: 10))
        capture("wadi-03-themes", app)
        XCTAssertFalse(app.buttons["onboarding.skip"].exists)
        let sand = app.buttons["onboarding.theme.paper"]
        XCTAssertTrue(sand.waitForExistence(timeout: 5))
        sand.tap()
        XCTAssertTrue(sand.isSelected)
        capture("wadi-03b-sand", app)
        next.tap()
        let reference = element("onboarding.reference", app)
        XCTAssertTrue(reference.waitForExistence(timeout: 10))
        capture("wadi-04a-reveal", app)
        reference.tap()
        XCTAssertFalse(app.buttons["onboarding.openReading"].exists)
        XCTAssertTrue(element("hadith.text.translation", app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["The reward of deeds depends upon the intentions."].waitForExistence(timeout: 6))
        capture("wadi-04-reading", app)
        next.tap()
        XCTAssertTrue(element("onboarding.weeklyGoal", app).waitForExistence(timeout: 10))
        let monday = app.buttons["onboarding.day.1"]
        let wasActive = monday.isSelected
        monday.tap()
        XCTAssertNotEqual(monday.isSelected, wasActive)
        capture("wadi-05-goal", app)
        monday.tap()
        next.tap()
        XCTAssertTrue(element("onboarding.reminder.title", app).waitForExistence(timeout: 10))
        capture("wadi-06-reminder", app)
        next.tap()  // The automation fixture simulates a denial without prompting iOS.
        XCTAssertTrue(app.buttons["onboarding.notNow"].waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "Open Settings")
        app.buttons["onboarding.notNow"].tap()
        XCTAssertTrue(app.buttons["onboarding.guest"].waitForExistence(timeout: 10))
        capture("wadi-07-account", app)
        app.buttons["onboarding.signIn"].tap()
        XCTAssertTrue(app.buttons["signin.close"].waitForExistence(timeout: 5))
        capture("wadi-08-sign-in", app)
        app.buttons["signin.close"].tap()
        app.buttons["onboarding.back"].tap()
        XCTAssertTrue(element("onboarding.reminder.title", app).waitForExistence(timeout: 10))
    }

    func testRedEarthLanguageSearchOnboardingAndSettings() {
        continueAfterFailure = false

        let onboarding = launch("language")
        let onboardingField = onboarding.textFields["onboarding.language.search"]
        XCTAssertTrue(onboardingField.waitForExistence(timeout: 18))
        onboardingField.tap()
        onboardingField.typeText("kaz")
        let kazakh = onboarding.buttons["onboarding.language.kk"]
        XCTAssertTrue(kazakh.waitForExistence(timeout: 5))
        capture("review-onboarding-language-search", onboarding)
        kazakh.tap()
        XCTAssertTrue(kazakh.isSelected)
        onboarding.terminate()

        let settings = launch("wadi-settings")
        let examples = [
            ("appLanguage", "settings.uiLanguage", "arab", "ar"),
            ("hadithTranslation", "settings.language", "russian", "ru"),
        ]
        for (route, prefix, query, code) in examples {
            let destination = settings.buttons["settings.row." + route].firstMatch
            XCTAssertTrue(destination.waitForExistence(timeout: 15), route)
            destination.tap()
            let field = settings.textFields[prefix + ".search"]
            XCTAssertTrue(field.waitForExistence(timeout: 10), route)
            field.tap()
            field.typeText("qzxxqz")
            XCTAssertTrue(element(prefix + ".empty", settings).waitForExistence(timeout: 5), route)
            settings.buttons[prefix + ".clear"].tap()
            field.typeText(query)
            XCTAssertTrue(settings.buttons[prefix + "." + code].waitForExistence(timeout: 5), route)
            capture("review-settings-search-" + route, settings)
            settings.buttons[prefix + ".cancel"].tap()
            settings.navigationBars.buttons.firstMatch.tap()
        }
    }

    func testRedEarthStorageSummaryAndDownloadAction() {
        continueAfterFailure = false
        let app = launch("wadi-settings")
        let row = app.buttons["settings.row.offlineStorage"]
        XCTAssertTrue(row.waitForExistence(timeout: 18))
        row.tap()
        let downloads = element("settings.offline.downloadSize", app)
        let available = element("settings.offline.freeSpace", app)
        XCTAssertTrue(downloads.waitForExistence(timeout: 10))
        XCTAssertTrue(available.exists)
        XCTAssertLessThan(downloads.frame.maxY, available.frame.midY)
        XCTAssertLessThan(available.frame.maxY - downloads.frame.minY, 160)
        let download = app.buttons["settings.offline.bukhari.download"].firstMatch
        XCTAssertTrue(download.waitForExistence(timeout: 10))
        XCTAssertTrue(download.label.localizedCaseInsensitiveContains("download"))
        capture("review-storage-summary-actions", app)
    }

    func testRedEarthSettingsGallery() {
        let app = launch("wadi-settings")
        XCTAssertTrue(app.buttons["settings.signin"].waitForExistence(timeout: 18))
        capture("review-settings", app)
        let routes = [
            ("appearance", "settings.appearance.target"),
            ("appLanguage", "settings.uiLanguage.en"),
            ("hadithTranslation", "settings.language.en"),
            ("readingAndType", "settings.visibility.arabic"),
            ("offlineStorage", "settings.offline.learnMore"),
            ("notifications", "settings.notifications.signedOut"),
            ("subscription", "settings.subscription.signedOut"),
            ("privacyAndData", "settings.deletionInfo"),
            ("helpAndSupport", "settings.help.contact"),
            ("aboutAndLegal", "Privacy Policy"),
        ]
        for (route, destination) in routes {
            let row = app.buttons["settings.row." + route].firstMatch
            for _ in 0..<3 where !row.isHittable { app.swipeUp() }
            XCTAssertTrue(row.isHittable, route)
            guard row.isHittable else { return }
            row.tap()
            XCTAssertTrue(element(destination, app).waitForExistence(timeout: 8), route)
            capture("review-settings-" + route, app)
            let back = app.navigationBars.firstMatch.buttons.firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 4), route)
            guard back.exists else { return }
            back.tap()
        }
    }

    func testRedEarthReadingMinutesCanBeChanged() {
        let app = launch("goal")
        let stepper = app.steppers["onboarding.readingMinutes"]
        XCTAssertTrue(stepper.waitForExistence(timeout: 10))
        let increment = stepper.buttons["onboarding.readingMinutes-Increment"]
        XCTAssertTrue(increment.exists)
        let initialValue = element("onboarding.readingMinutes", app).value as? String
        increment.tap()
        XCTAssertNotEqual(stepper.value as? String, initialValue)
        capture("review-goal-minutes", app)
    }

    func testRedEarthShelfScrollsAndReturnsToGrid() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeFinishingFixture"]
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "wadi-library",
            "FINISH_THEME": "dark", "FINISH_LOCALE": "en", "WADI_LIBRARY_SHELF": "1",
        ]
        app.launch()
        let shelf = element("library.shelf", app)
        XCTAssertTrue(shelf.waitForExistence(timeout: 35))
        let initial = try? XCTUnwrap(shelf.value as? String)
        XCTAssertNotNil(initial)
        capture("review-shelf-initial", app)
        let start = shelf.coordinate(withNormalizedOffset: CGVector(dx: 0.77, dy: 0.52))
        let end = shelf.coordinate(withNormalizedOffset: CGVector(dx: 0.23, dy: 0.52))
        start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.22)
        let touched = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                shelf.value as? String != initial
            }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [touched], timeout: 5), .completed)
        capture("review-shelf-scrolled", app)

        XCTAssertFalse(app.buttons["library.shelf.next"].exists)
        XCTAssertFalse(app.buttons["library.shelf.previous"].exists)
        let center = shelf.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let step = max(80, min(shelf.frame.width * 0.36, shelf.frame.height * 0.46))
        func move(_ direction: CGFloat) {
            let origin = center.withOffset(CGVector(dx: direction * step / 2, dy: 0))
            let target = center.withOffset(CGVector(dx: -direction * step / 2, dy: 0))
            origin.press(forDuration: 0.08, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        let first = "1 of 7"
        let last = "7 of 7"
        for _ in 0..<7 where shelf.value as? String != last { move(1) }
        XCTAssertEqual(shelf.value as? String, last)
        move(1)
        XCTAssertEqual(shelf.value as? String, first)
        move(-1)
        XCTAssertEqual(shelf.value as? String, last)
        capture("review-shelf-loop", app)

        for _ in 0..<7 where shelf.value as? String != initial { move(1) }
        XCTAssertEqual(shelf.value as? String, initial)
        capture("review-cover-matched-shelf", app)
        let toggle = app.buttons["library.layoutToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        XCTAssertFalse(shelf.waitForExistence(timeout: 2))
        let cover = app.buttons["library.collection.abu-dawood"]
        for _ in 0..<3 where !cover.isHittable { app.swipeUp() }
        XCTAssertTrue(cover.isHittable)
        capture("review-cover-matched-grid", app)
    }

    func testRedEarthContentsAndArabicStyle() {
        let contents = launch("reader-contents")
        XCTAssertTrue(element("reader.contents.title", contents).waitForExistence(timeout: 12))
        XCTAssertTrue(contents.textFields["reader.contents.jump"].exists)
        capture("review-contents-live", contents)
        contents.buttons["reader.contents.close"].tap()
        XCTAssertTrue(element("reader.volumeHeader", contents).waitForExistence(timeout: 6))
        contents.terminate()
        let arabic = launch("reader-arabic")
        XCTAssertTrue(element("reader.typePreview", arabic).waitForExistence(timeout: 12))
        XCTAssertTrue(element("reader.arabicSize", arabic).exists)
        capture("review-reader-arabic", arabic)
        arabic.buttons["reader.type.customize"].tap()
        XCTAssertTrue(element("reader.customize.size", arabic).waitForExistence(timeout: 6))
        capture("review-reader-arabic-custom", arabic)
    }

    func testRedEarthWideReview() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad gallery") }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for (screen, probe) in [
            ("wadi-today", "Today"), ("wadi-library", "Library"), ("wadi-settings", "settings.signin"),
            ("welcome", "onboarding.getStarted"),
        ] {
            let app = launch(screen)
            XCTAssertTrue(
                element(probe, app).waitForExistence(timeout: 15)
                    || app.staticTexts[probe].firstMatch.waitForExistence(timeout: 4), screen)
            XCTAssertGreaterThan(app.frame.width, app.frame.height, screen)
            capture("review-ipad-" + screen, app)
            app.terminate()
        }
    }

    func testFirstInstallAndAccountRoutes() {
        let app = launch("install")
        XCTAssertTrue(app.buttons["onboarding.getStarted"].waitForExistence(timeout: 10))
        capture("01-welcome", app)
        app.buttons["onboarding.getStarted"].tap()
        let next = app.buttons["onboarding.continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        capture("02-language", app)
        next.tap()
        XCTAssertTrue(app.buttons["onboarding.theme.original"].waitForExistence(timeout: 5))
        next.tap()
        XCTAssertTrue(waitForOnboardingDailyResult(app))
        capture("04-first-reading", app)
        next.tap()
        XCTAssertTrue(element("onboarding.weeklyGoal", app).waitForExistence(timeout: 5))
        next.tap()
        XCTAssertTrue(element("onboarding.reminder.title", app).waitForExistence(timeout: 5))
        app.buttons["onboarding.notNow"].tap()
        XCTAssertTrue(app.buttons["onboarding.guest"].waitForExistence(timeout: 5))
        capture("07-account", app)
        app.buttons["onboarding.signIn"].tap()
        XCTAssertTrue(app.buttons["signin.apple"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["signin.google"].exists)
        XCTAssertFalse(app.buttons["signin.email"].exists)
        XCTAssertFalse(app.buttons["signin.createAccount"].exists)
        XCTAssertFalse(app.buttons["onboarding.guest"].exists)
        capture("08-auth-methods", app)
        app.buttons["signin.close"].tap()
        app.buttons["onboarding.guest"].tap()
        XCTAssertTrue(element("finishing.complete", app).waitForExistence(timeout: 5))
    }

    func testAvatarOpensSettingsAndSignInCancelRestoresSettings() {
        let app = launch("settings-auth", theme: "light")
        let settings = app.buttons["today.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        app.buttons["settings.signin"].tap()
        assertSocialChoices(in: app)
        capture("settings-inline-sign-in", app)
        app.buttons["signin.close"].tap()
        XCTAssertTrue(app.buttons["settings.signin"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings.signin"].isHittable)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.buttons["Settings"].exists)
        XCTAssertTrue(app.tabBars.buttons["Today"].isSelected)
    }

    func testLegacyAccountRecoveryCanCloseWithoutSubmitting() {
        let app = launch("settings-auth", theme: "light")
        let settings = app.buttons["today.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let help = app.buttons["settings.row.helpAndSupport"]
        for _ in 0..<6 where !help.isHittable { app.swipeUp() }
        XCTAssertTrue(help.isHittable)
        help.tap()
        let recover = app.buttons["settings.help.recover"]
        XCTAssertTrue(recover.waitForExistence(timeout: 5))
        recover.tap()
        XCTAssertTrue(app.textFields["signin.forgotEmail.field"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["signin.createAccount"].exists)
        app.buttons["signin.close"].tap()
        XCTAssertTrue(recover.waitForExistence(timeout: 5))
    }

    private func assertSocialChoices(in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["signin.apple"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["signin.google"].exists)
        XCTAssertTrue(app.buttons["signin.close"].exists)
        XCTAssertFalse(app.buttons["signin.email"].exists)
        XCTAssertFalse(app.buttons["signin.createAccount"].exists)
        XCTAssertFalse(app.buttons["Keep reading as a guest"].exists)
        XCTAssertFalse(app.staticTexts["Google sign-in opens in your browser and returns here."].exists)
    }

    func testAnnualPricingPrototypeShowsMonthlyEquivalentAndNativeSelection() {
        for theme in ["light", "dark"] {
            let app = launch("paywall", theme: theme)
            let annual = app.buttons["paywall.annual"]
            XCTAssertTrue(annual.waitForExistence(timeout: 10))
            XCTAssertTrue(annual.isSelected)
            XCTAssertTrue(app.staticTexts["paywall.quotaReason"].exists)
            XCTAssertTrue(app.staticTexts["$2.08"].exists)
            XCTAssertFalse(app.staticTexts["$24.99"].exists)
            app.buttons["paywall.monthly"].tap()
            XCTAssertTrue(app.buttons["paywall.monthly"].isSelected)
            annual.tap()
            capture("paywall-prototype-" + theme, app)
            app.terminate()
        }
    }

    func testPaywallPrototypeKeepsPricesReadableAtLargeRTLSize() {
        let app = launch("paywall", theme: "light", large: true, locale: "ar")
        let annualPrice = app.staticTexts["$2.08"]
        XCTAssertTrue(annualPrice.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "وفّر")).firstMatch.exists)
        let readableViewport = app.frame.insetBy(dx: 0, dy: 70)
        for _ in 0..<6 where !readableViewport.contains(annualPrice.frame) { app.swipeUp() }
        XCTAssertTrue(readableViewport.contains(annualPrice.frame))
        capture("paywall-prototype-large-rtl-annual", app)
        let monthly = app.buttons["paywall.monthly"]
        for _ in 0..<6 where !monthly.isHittable { app.swipeUp() }
        monthly.tap()
        XCTAssertTrue(monthly.isSelected)
        let monthlyPrice = app.staticTexts["$2.99"]
        for _ in 0..<6 where !readableViewport.contains(monthlyPrice.frame) { app.swipeUp() }
        XCTAssertTrue(readableViewport.contains(monthlyPrice.frame))
        XCTAssertFalse(app.staticTexts["$24.99"].exists)
        capture("paywall-prototype-large-rtl-monthly", app)
    }

    func testAuthPreviewStatesAndKeyboard() {
        for screen in ["auth-methods", "auth-code", "auth-reset", "auth-signup"] {
            let app = launch(screen, theme: "light")
            XCTAssertTrue(app.buttons["signin.close"].waitForExistence(timeout: 10))
            if screen == "auth-methods" {
                assertSocialChoices(in: app)
            }
            capture(screen, app)
            if screen == "auth-signup" {
                app.textFields["signup.email.field"].tap()
                app.textFields["signup.email.field"].typeText("reader@example.org")
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
                app.swipeUp()
                XCTAssertTrue(app.buttons["signup.submit"].isHittable)
                capture("sign-up-keyboard", app)
            }
            app.terminate()
        }
    }

    func testNativeReaderSheetGalleryAndGlassControlSize() {
        for screen in ["contents", "search", "saved", "saved-main", "bookmark", "reader"] {
            let app = launch(screen, theme: "paper")
            let probe =
                switch screen {
                case "bookmark": app.buttons["Start of page"]
                case "reader": element("reader.volumeHeader", app)
                case "saved-main": app.buttons["saved.filter"]
                default: app.navigationBars.firstMatch
                }
            XCTAssertTrue(probe.waitForExistence(timeout: 10), screen)
            if screen == "search" {
                let field = app.searchFields.firstMatch
                XCTAssertTrue(field.waitForExistence(timeout: 5))
                if app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Speed up your typing")).firstMatch.exists { app.buttons["Continue"].tap() }
                capture("reader-search-ready", app)
                field.tap(); field.typeText("zzz-no-match")
                XCTAssertTrue(element("reader.search.empty", app).waitForExistence(timeout: 5))
            }
            if screen == "saved-main" {
                XCTAssertLessThan(probe.frame.maxY, app.frame.midY)
                probe.tap()
                let notes = app.buttons["Notes"].firstMatch
                XCTAssertTrue(notes.waitForExistence(timeout: 5))
                notes.tap()
                XCTAssertTrue(app.staticTexts["No notes yet"].waitForExistence(timeout: 5))
                let canvas = pixel(app, at: CGPoint(x: 4, y: app.frame.midY))
                XCTAssertGreaterThan(Int(canvas[0]) - Int(canvas[2]), 10, "Saved must retain the warm Paper canvas, not the system white background")
            }
            capture("reader-" + screen, app)
            if screen == "reader" {
                let control = app.buttons["reader.menu"]
                XCTAssertTrue(control.exists)
                XCTAssertEqual(control.frame.width, 52, accuracy: 1)
            }
            app.terminate()
        }
    }

    func testLargeRTLWelcomeAndAccount() {
        for screen in ["welcome", "account", "auth-methods"] {
            let app = launch(screen, theme: "light", large: true, locale: "ar")
            let probe =
                screen == "auth-methods"
                ? "signin.google" : screen == "account" ? "onboarding.guest" : "onboarding.getStarted"
            XCTAssertTrue(app.buttons[probe].waitForExistence(timeout: 10))
            for _ in 0..<4 where !app.buttons[probe].isHittable { app.swipeUp() }
            XCTAssertTrue(app.buttons[probe].isHittable)
            capture(screen + "-large-rtl", app)
            app.terminate()
        }
    }

    func testExistingSavedPreviewUsesReaderPreferencesOnPaper() {
        for mode in ["translation", "arabic", "both"] {
            let app = XCUIApplication()
            app.launchArguments = ["-NativeFinishingFixture"]
            app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "saved-preview",
                "FINISH_THEME": "paper", "FINISH_LOCALE": "en", "FINISH_TRANSLATION_LOCALE": "ru",
                "FINISH_SAVED_MODE": mode]
            app.launch()
            let preview = app.buttons["saved.preview.sunnah_now:bukhari:7"]
            XCTAssertTrue(preview.waitForExistence(timeout: 10))
            preview.tap()
            let arabic = app.staticTexts["reader.arabic"]
            let translation = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "(?s).*[А-Яа-яЁё].*")).firstMatch
            if mode == "arabic" {
                XCTAssertTrue(arabic.waitForExistence(timeout: 20), "A reference-only bookmark should load Arabic")
                XCTAssertFalse(translation.exists)
            } else {
                XCTAssertTrue(translation.waitForExistence(timeout: 20), "Saved should show the stored Russian translation")
                if mode == "both" { XCTAssertTrue(arabic.waitForExistence(timeout: 20)) }
                else { XCTAssertFalse(arabic.exists) }
            }
            let canvas = pixel(app, at: CGPoint(x: 4, y: app.frame.midY))
            XCTAssertGreaterThan(Int(canvas[0]) - Int(canvas[2]), 10)
            capture("saved-preview-\(mode)", app)
            app.terminate()
        }
    }

    func testSavedArabicPreviewUsesReaderMargins() {
        var heights: [CGFloat] = []
        for margin in [0, 24] {
            let app = XCUIApplication()
            app.launchArguments = ["-NativeFinishingFixture"]
            app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "saved-preview",
                "FINISH_THEME": "paper", "FINISH_LOCALE": "en", "FINISH_SAVED_MODE": "arabic",
                "FINISH_ARABIC_MARGIN": String(margin)]
            app.launch()
            let preview = app.buttons["saved.preview.sunnah_now:bukhari:7"]
            XCTAssertTrue(preview.waitForExistence(timeout: 10))
            preview.tap()
            let arabic = app.staticTexts["reader.arabic"]
            XCTAssertTrue(arabic.waitForExistence(timeout: 20))
            heights.append(arabic.frame.height)
            app.terminate()
        }
        XCTAssertGreaterThan(heights[1], heights[0])
    }

    func testSavedPreviewUsesArabicJustification() {
        var captures: [Data] = []
        for justified in ["0", "1"] {
            let app = XCUIApplication()
            app.launchArguments = ["-NativeFinishingFixture"]
            app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "saved-preview",
                "FINISH_THEME": "light", "FINISH_LOCALE": "en", "FINISH_SAVED_MODE": "arabic",
                "FINISH_SAVED_PRESET": "paper-dark", "FINISH_ARABIC_JUSTIFY": justified]
            app.launch()
            let preview = app.buttons["saved.preview.sunnah_now:bukhari:7"]
            XCTAssertTrue(preview.waitForExistence(timeout: 10))
            preview.tap()
            let arabic = app.staticTexts["reader.arabic"]
            XCTAssertTrue(arabic.waitForExistence(timeout: 10))
            captures.append(arabic.screenshot().pngRepresentation)
            app.terminate()
        }
        XCTAssertNotEqual(captures[0], captures[1])
    }

    func testSavedPreviewUsesTranslationJustification() {
        var captures: [Data] = []
        for justified in ["0", "1"] {
            let app = XCUIApplication()
            app.launchArguments = ["-NativeFinishingFixture"]
            app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "saved-preview",
                "FINISH_THEME": "light", "FINISH_LOCALE": "en", "FINISH_TRANSLATION_LOCALE": "en",
                "FINISH_SAVED_MODE": "translation", "FINISH_SAVED_PRESET": "paper-dark", "FINISH_JUSTIFY": justified]
            app.launch()
            let preview = app.buttons["saved.preview.sunnah_now:bukhari:7"]
            XCTAssertTrue(preview.waitForExistence(timeout: 10))
            preview.tap()
            let translation = app.staticTexts["reader.translation"]
            XCTAssertTrue(translation.waitForExistence(timeout: 10))
            captures.append(translation.screenshot().pngRepresentation)
            app.terminate()
        }
        XCTAssertNotEqual(captures[0], captures[1])
    }

    func testSavedPreviewKeepsCardPaletteWithSeparateDarkReader() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeFinishingFixture"]
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "saved-preview",
            "FINISH_THEME": "paper", "FINISH_LOCALE": "en", "FINISH_SAVED_MODE": "arabic",
            "FINISH_SAVED_PRESET": "paper-dark",
        ]
        app.launch()
        let preview = app.buttons["saved.preview.sunnah_now:bukhari:7"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        preview.tap()
        let arabic = app.staticTexts["reader.arabic"]
        XCTAssertTrue(arabic.waitForExistence(timeout: 20))
        let canvas = pixel(app, at: CGPoint(x: 4, y: app.frame.midY))
        let inset = pixel(app, at: CGPoint(x: arabic.frame.midX, y: arabic.frame.minY - 5))
        XCTAssertGreaterThan(canvas[0], 200)
        XCTAssertGreaterThan(inset[0], 160)
        capture("saved-paper-card-dark-reader", app)
    }

    func testSavedCanSwitchBetweenRecentAndCollectionGroups() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeFinishingFixture"]
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "saved-preview",
            "FINISH_THEME": "paper", "FINISH_LOCALE": "en", "FINISH_SAVED_COLLECTIONS": "1",
        ]
        app.launch()
        let filter = app.buttons["saved.filter"]
        let bukhari = app.buttons["saved.preview.sunnah_now:bukhari:7"]
        let muslim = app.buttons["saved.preview.sunnah_now:muslim:55"]
        let headings = app.staticTexts.matching(identifier: "saved.collectionHeading")
        XCTAssertTrue(bukhari.waitForExistence(timeout: 10))
        XCTAssertTrue(muslim.exists)
        XCTAssertTrue(filter.isHittable)
        XCTAssertEqual(headings.count, 0)
        XCTAssertLessThan(muslim.frame.minY, bukhari.frame.minY)
        capture("saved-recent-order", app)

        filter.tap()
        let byCollection = app.buttons["By collection"].firstMatch
        XCTAssertTrue(byCollection.waitForExistence(timeout: 5))
        byCollection.tap()
        let firstHeading = headings.matching(NSPredicate(format: "label == %@", "Sahih al-Bukhari")).firstMatch
        XCTAssertTrue(firstHeading.waitForExistence(timeout: 5))
        let secondHeading = headings.matching(NSPredicate(format: "label == %@", "Sahih Muslim")).firstMatch
        for _ in 0..<3 where !secondHeading.exists { app.swipeUp() }
        XCTAssertTrue(secondHeading.exists)
        XCTAssertTrue(muslim.exists)
        for _ in 0..<3 where !filter.isHittable { app.swipeDown() }
        XCTAssertLessThan(bukhari.frame.minY, muslim.frame.minY)
        capture("saved-collection-order", app)

        filter.tap()
        let recent = app.buttons["Recent"].firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        recent.tap()
        XCTAssertTrue(bukhari.waitForExistence(timeout: 5))
        XCTAssertTrue(muslim.exists)
        XCTAssertEqual(headings.count, 0)
        XCTAssertLessThan(muslim.frame.minY, bukhari.frame.minY)
    }

    func testSavedFiltersAdaptToLargeText() {
        let app = launch("saved", theme: "light", large: true, locale: "ar")
        let filter = app.buttons["reader.savedShortcut.filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 10))
        XCTAssertTrue(filter.isHittable)
        filter.tap()
        capture("reader-saved-large-rtl", app)
    }

    func testReducedTransparencyKeepsReaderControlsUsable() {
        let original = setReducedTransparency(true)
        defer { _ = setReducedTransparency(original) }
        let app = launch("reader", theme: "light")
        XCTAssertTrue(app.buttons["reader.menu"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["reader.menu"].frame.width, 52, accuracy: 1)
        capture("reader-reduced-transparency", app)
        app.buttons["reader.menu"].tap()
        XCTAssertTrue(app.buttons["reader.menu.contents"].waitForExistence(timeout: 5))
        app.terminate()
    }

    private func setReducedTransparency(_ enabled: Bool) -> Bool {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        let toggle = settings.switches["Reduce Transparency"]
        if !toggle.waitForExistence(timeout: 2) {
            for _ in 0..<6 {
                if settings.cells.containing(.staticText, identifier: "Accessibility").firstMatch.exists { break }
                let back = settings.navigationBars.buttons.element(boundBy: 0)
                if back.exists && back.isHittable { back.tap() } else { break }
            }
            let accessibility = settings.cells.containing(.staticText, identifier: "Accessibility").firstMatch
            for _ in 0..<8 where !accessibility.isHittable { settings.swipeUp() }
            XCTAssertTrue(accessibility.exists)
            accessibility.tap()
            settings.staticTexts["Display & Text Size"].tap()
            for _ in 0..<5 where !toggle.isHittable { settings.swipeUp() }
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let original = toggle.value as? String == "1"
        if original != enabled { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap() }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", enabled ? "1" : "0"), object: toggle)], timeout: 5), .completed)
        return original
    }

    func testReaderUndoStaysAboveBottomControlsAndRestoresBookmark() {
        let app = launch("reader-undo", theme: "dark")
        let close = app.buttons["reader.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        let controlsTop = close.frame.minY
        let arabic = app.staticTexts["reader.arabic"].firstMatch
        arabic.press(forDuration: 0.8)
        let bookmark = app.buttons["reader.bookmark"]
        XCTAssertTrue(bookmark.waitForExistence(timeout: 5))
        bookmark.tap()
        if app.buttons["Remove"].waitForExistence(timeout: 1) { app.buttons["Remove"].tap() }
        let undo = app.buttons["saved.undoButton"]
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        XCTAssertLessThanOrEqual(undo.frame.maxY, controlsTop)
        XCTAssertTrue(undo.isHittable)
        capture("reader-undo-safe-area", app)
        undo.tap()
        XCTAssertFalse(undo.exists)
        XCTAssertTrue(element("reader.savedBookmark", app).exists)
    }

    func testReaderFocusRemovesGlassControlsAndSystemStatusBar() {
        let app = launch("reader", theme: "dark")
        let close = app.buttons["reader.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        let statusVisible = statusBarWhiteFraction(app)
        XCTAssertGreaterThan(statusVisible, 0.02)
        capture("reader-chrome-visible", app)
        let readingText = app.staticTexts["reader.arabic"].firstMatch
        XCTAssertTrue(readingText.waitForExistence(timeout: 5))
        readingText.tap()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: close)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed)
        XCTAssertFalse(app.buttons["reader.menu"].exists)
        XCTAssertLessThan(statusBarWhiteFraction(app), statusVisible * 0.3)
        capture("reader-focused", app)
        readingText.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in self.statusBarWhiteFraction(app) > statusVisible * 0.7 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 8), .completed)
        capture("reader-chrome-restored", app)
    }

    func testReaderScrollingDoesNotRebuildThePageStrip() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeFinishingFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "reader", "FINISH_THEME": "dark", "PAGING_RENDER": "interactive", "READER_PERFORMANCE_PROBE": "1"]
        app.launch()
        let probe = app.staticTexts["reader.performance.root"]
        XCTAssertTrue(probe.waitForExistence(timeout: 10))
        let initial = Int(probe.label.split(separator: ":").first!)!
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        let finish = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        start.press(forDuration: 0.1, thenDragTo: finish)
        let final = Int(probe.label.split(separator: ":").first!)!
        let text = "Reader root evaluations during one vertical drag: \(final - initial)"
        let report = XCTAttachment(string: text); report.name = "reader-render-count"; report.lifetime = .keepAlways; add(report)
        XCTAssertLessThanOrEqual(final - initial, 5, text)
    }

    func testReaderSavedSelectionCanBeDraggedInBothDirections() {
        for locale in ["en", "ar"] {
            let app = launch("saved", theme: "dark", locale: locale)
            let all = app.buttons["reader.savedShortcut.filter.all"]
            let notes = app.buttons["reader.savedShortcut.filter.notes"]
            XCTAssertTrue(all.waitForExistence(timeout: 10))
            XCTAssertLessThanOrEqual(abs(notes.frame.midX - all.frame.midX), 260)
            all.press(forDuration: 0.1, thenDragTo: notes)
            XCTAssertTrue(notes.isSelected)
            notes.press(forDuration: 0.1, thenDragTo: all)
            XCTAssertTrue(all.isSelected)
            capture("saved-drag-\(locale)", app)
            app.terminate()
        }
    }

    func testNormalRTLReaderAndEntryGallery() {
        for locale in ["ar", "ur"] {
            for screen in ["welcome", "account", "reader", "contents", "saved"] {
                let app = launch(screen, theme: "light", locale: locale)
                let probe = screen == "welcome" ? app.buttons["onboarding.getStarted"] : screen == "account" ? app.buttons["onboarding.signIn"] : screen == "reader" ? element("reader.volumeHeader", app) : app.navigationBars.firstMatch
                XCTAssertTrue(probe.waitForExistence(timeout: 10))
                capture("normal-\(locale)-\(screen)", app)
                app.terminate()
            }
        }
    }

    private func launch(_ screen: String, theme: String = "dark", large: Bool = false, locale: String = "en") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeFinishingFixture"]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": screen, "FINISH_THEME": theme, "FINISH_LOCALE": locale, "POLISH_THEME": theme, "PAGING_RENDER": "interactive"]
        if screen == "reader-undo" { app.launchEnvironment["READER_UNDO_PROBE"] = "1" }
        app.launch()
        return app
    }
    private func element(_ id: String, _ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    @discardableResult
    private func waitForOnboardingDailyResult(_ app: XCUIApplication) -> Bool {
        let text = element("onboarding.dailyText", app)
        let retry = app.buttons["onboarding.dailyRetry"]
        let unavailable = element("onboarding.readingUnavailable", app)
        let result = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in text.exists || retry.exists || unavailable.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [result], timeout: 20), .completed)
        return text.exists || retry.exists || unavailable.exists
    }
    private func statusBarWhiteFraction(_ app: XCUIApplication) -> Double {
        let original = app.screenshot().image.cgImage!
        let scale = CGFloat(original.width) / app.frame.width
        let image = original.cropping(to: CGRect(x: 45 * scale, y: 20 * scale, width: 70 * scale, height: 25 * scale))!
        var rgba = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(data: &rgba, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let white = stride(from: 0, to: rgba.count, by: 4).filter { rgba[$0] > 180 && rgba[$0 + 1] > 180 && rgba[$0 + 2] > 180 }.count
        return Double(white) / Double(image.width * image.height)
    }

    private func pixel(_ app: XCUIApplication, at point: CGPoint) -> [UInt8] {
        let image = app.screenshot().image.cgImage!
        let scale = CGFloat(image.width) / app.frame.width
        let sample = image.cropping(to: CGRect(x: point.x * scale, y: point.y * scale, width: 1, height: 1))!
        var rgba = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return rgba
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "finishing-" + name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
