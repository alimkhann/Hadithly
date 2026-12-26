import XCTest
import UIKit

final class LanguageSwitchUITests: XCTestCase {
    func testSettingsPickersOpenAtTheActualCurrentLanguages() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-NativeFinishingFixture", "-IsolatedReaderFixture", "-NoLiveInjection"]
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "settings-auth",
            "FINISH_THEME": "dark", "FINISH_LOCALE": "fr", "FINISH_TRANSLATION_LOCALE": "ur",
        ]
        app.launch()
        let settings = app.buttons["today.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        app.enterSettingsFromProfile()

        let choices = [
            ("settings.row.appLanguage", "settings.uiLanguage.fr"),
            ("settings.row.hadithTranslation", "settings.language.ur"),
        ]
        for (rowID, selectedID) in choices {
            let row = app.buttons[rowID]
            for _ in 0..<5 where !row.isHittable { app.swipeUp() }
            XCTAssertTrue(row.isHittable)
            row.tap()
            let selected = NSPredicate { _, _ in
                app.buttons.matching(identifier: selectedID).allElementsBoundByIndex.contains {
                    $0.isSelected && $0.isHittable
                }
            }
            let expectation = XCTNSPredicateExpectation(predicate: selected, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 8), .completed, selectedID)
            XCTAssertTrue(selected.evaluate(with: nil))
            capture("settings-current-\(selectedID)")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(row.waitForExistence(timeout: 6))
        }
        app.terminate()
    }

    func testHadithTranslationSwitchDoesNotMirrorEnglishInterface() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        app.launch()
        let settings = app.buttons["today.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        app.enterSettingsFromProfile()
        let languageRow = app.buttons["settings.row.hadithTranslation"]
        XCTAssertTrue(languageRow.waitForExistence(timeout: 10))
        languageRow.tap()
        let urdu = app.buttons["settings.language.ur"]
        XCTAssertTrue(urdu.waitForExistence(timeout: 10))
        urdu.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.closeProfileHub()
        capture("language-english-interface-urdu-translation")
        XCTAssertLessThan(
            app.tabBars.buttons["Home"].frame.midX,
            app.tabBars.buttons["Library"].frame.midX)
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        app.enterSettingsFromProfile()
        XCTAssertTrue(languageRow.waitForExistence(timeout: 10))
        languageRow.tap()
        let english = app.buttons["settings.language.en"]
        XCTAssertTrue(english.waitForExistence(timeout: 10))
        english.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.closeProfileHub()
    }

    func testLiveLanguageSwitchKeepsEnglishLTRAndArabicLabels() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["HADITHLY_UI_TESTING"] = "1"
        app.launchArguments = ["-onboarding.completed", "YES"]
        app.launch()
        let settings = app.buttons["today.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(app.buttons["settings.signin"].waitForExistence(timeout: 5), "This regression must run as a guest")
        app.enterSettingsFromProfile()
        app.buttons["settings.row.appLanguage"].tap()
        app.buttons["settings.uiLanguage.en"].tap()
        capture("language-english-picker")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.closeProfileHub()
        XCTAssertTrue(app.tabBars.buttons["Home"].exists)
        XCTAssertLessThan(
            app.tabBars.buttons["Home"].frame.midX,
            app.tabBars.buttons["Library"].frame.midX)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["today.settings"].waitForExistence(timeout: 10))
        app.buttons["today.settings"].tap()
        app.enterSettingsFromProfile()
        capture("language-english-settings")
        let englishRow = app.buttons["settings.row.appLanguage"].screenshot().image
        app.buttons["settings.row.appLanguage"].tap()
        app.buttons["settings.uiLanguage.ar"].tap()
        capture("language-arabic-picker")
        let pickerTitleLocalized = app.navigationBars["لغة التطبيق"].exists
        app.navigationBars.buttons.element(boundBy: 0).tap()
        capture("language-arabic-settings")
        app.closeProfileHub()
        let localizedHome = app.tabBars.buttons["الرئيسية"]
        // Always restore English, even when the regression assertion fails.
        let hasArabicLabel = localizedHome.exists
        if hasArabicLabel {
            XCTAssertGreaterThan(
                localizedHome.frame.midX,
                app.tabBars.buttons["المكتبة"].frame.midX)
        }
        settings.tap()
        app.enterSettingsFromProfile()
        app.buttons["settings.row.appLanguage"].tap()
        app.buttons["settings.uiLanguage.en"].tap()
        capture("language-english-picker-restored")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.closeProfileHub()
        capture("language-english-restored")
        XCTAssertTrue(hasArabicLabel, "Arabic app language still displays English shell labels")
        XCTAssertTrue(pickerTitleLocalized, "Navigation title retained the previous language")
        XCTAssertLessThan(
            app.tabBars.buttons["Home"].frame.midX,
            app.tabBars.buttons["Library"].frame.midX)
        app.buttons["today.settings"].tap()
        app.enterSettingsFromProfile()
        XCTAssertTrue(app.buttons["settings.row.appLanguage"].waitForExistence(timeout: 5))
        capture("language-english-settings-return")
        assertEnglishRowOrientation(app.buttons["settings.row.appLanguage"].screenshot().image, baseline: englishRow)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["today.settings"].waitForExistence(timeout: 10))
        app.buttons["today.settings"].tap()
        app.enterSettingsFromProfile()
        XCTAssertTrue(app.buttons["settings.row.appLanguage"].waitForExistence(timeout: 5))
        capture("language-english-settings-relaunch")
        assertEnglishRowOrientation(app.buttons["settings.row.appLanguage"].screenshot().image, baseline: englishRow)
    }

    private func assertEnglishRowOrientation(_ returned: UIImage, baseline: UIImage) {
        let width = 256, height = 64
        func pixels(_ image: UIImage) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image.cgImage!, in: CGRect(x: 0, y: 0, width: width, height: height))
            return bytes
        }
        let expected = pixels(baseline), actual = pixels(returned)
        var direct = 0, mirrored = 0
        for y in 0..<height {
            for x in 0..<width {
                for channel in 0..<3 {
                    let index = (y * width + x) * 4 + channel
                    let flipped = (y * width + width - 1 - x) * 4 + channel
                    direct += abs(Int(expected[index]) - Int(actual[index]))
                    mirrored += abs(Int(expected[index]) - Int(actual[flipped]))
                }
            }
        }
        XCTAssertLessThan(direct, mirrored, "English Settings ink is mirrored after returning: direct=\(direct), flipped=\(mirrored)")
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
