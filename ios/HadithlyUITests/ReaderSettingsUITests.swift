import XCTest
import UIKit

final class ReaderSettingsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testReadingLanguageIsAvailableWithoutScrolling() {
        let app = launch(context: "reader", locale: "ar", isolated: true)
        let language = app.buttons["reader.translationLanguages"]
        XCTAssertTrue(language.isHittable)
        let brightness = app.sliders["reader.brightness"]
        XCTAssertTrue(brightness.isHittable)
        XCTAssertGreaterThan(language.frame.minY, brightness.frame.maxY)
        XCTAssertEqual(language.label, "لغة القراءة")
        XCTAssertEqual(language.value as? String, "English")
        language.tap()
        let russian = app.buttons["reader.language.ru"]
        let search = app.textFields["reader.language.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Russian")
        XCTAssertTrue(russian.waitForExistence(timeout: 5))
        russian.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        XCTAssertEqual(language.value as? String, "Русский")
        XCTAssertEqual(language.label, "لغة القراءة")
        XCTAssertTrue(app.buttons["reader.settings.close"].isHittable)
        language.tap()
        XCTAssertTrue(russian.waitForExistence(timeout: 5))
        XCTAssertTrue(russian.isHittable)
        XCTAssertTrue(russian.isSelected)
        let reopenedSearch = app.textFields["reader.language.search"]
        reopenedSearch.tap()
        reopenedSearch.typeText("English")
        let english = app.buttons["reader.language.en"]
        XCTAssertTrue(english.waitForExistence(timeout: 5))
        english.tap()
        XCTAssertEqual(language.value as? String, "English")
    }

    func testReaderBrightnessSliderResponds() {
        let app = launch(context: "reader", isolated: true)
        let slider = app.sliders["reader.brightness"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0.4)
        XCTAssertNotNil(slider.value)
        screenshot("reader-brightness")
        app.buttons["reader.settings.close"].tap()
        XCTAssertFalse(slider.exists)
    }

    func testReselectingAppearancePreservesCustomizedFont() {
        let app = launch(context: "reader")
        revealReaderSettings(app)
        app.buttons["reader.settings.arabic"].tap()
        expandPicker("reader.fonts", in: app)
        let system = app.buttons["reader.font.system"]
        for _ in 0..<4 where !system.isHittable { app.swipeUp() }
        system.tap()
        app.buttons["reader.settings.close"].tap()
        chooseReaderAppearance("paper", in: app)
        app.buttons["Open reader settings"].tap()
        revealReaderSettings(app)
        XCTAssertTrue(app.staticTexts["System · 26 pt"].exists)
        app.buttons["reader.settings.close"].tap()
        chooseReaderAppearance("classic", in: app)
        app.buttons["Open reader settings"].tap()
        revealReaderSettings(app)
        XCTAssertTrue(app.staticTexts["System · 26 pt"].exists)
    }

    func testResetRestoresPresetFonts() {
        let app = launch(context: "reader", preset: "paper")
        revealReaderSettings(app)
        app.buttons["reader.settings.arabic"].tap()
        let customize = app.buttons["reader.type.customize"]
        customize.tap()
        app.buttons["reader.customize.fonts"].tap()
        app.buttons["reader.customize.font.system"].tap()
        for _ in 0..<4 where !app.buttons["reader.customize.reset"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["reader.customize.reset"].isEnabled)
        app.buttons["reader.customize.reset"].tap()
        app.buttons["reader.customize.done"].tap()
        expandPicker("reader.fonts", in: app)
        for _ in 0..<4 where !app.buttons["reader.font.amiri"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["reader.font.amiri"].isSelected)
        app.navigationBars["Arabic type"].buttons.element(boundBy: 0).tap()
        app.buttons["reader.settings.translation"].tap()
        customize.tap()
        app.buttons["reader.customize.fonts"].tap()
        app.buttons["reader.customize.font.system"].tap()
        for _ in 0..<4 where !app.buttons["reader.customize.reset"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["reader.customize.reset"].isEnabled)
        app.buttons["reader.customize.reset"].tap()
        app.buttons["reader.customize.done"].tap()
        expandPicker("reader.translationFonts", in: app)
        for _ in 0..<4 where !app.buttons["reader.translationFont.literata"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["reader.translationFont.literata"].isSelected)
    }

    func testTypeCustomizationCanCancelApplyAndResetEachLayer() {
        let app = launch(context: "reader")
        revealReaderSettings(app)
        app.buttons["reader.settings.arabic"].tap()
        let customize = app.buttons["reader.type.customize"]
        XCTAssertTrue(customize.waitForExistence(timeout: 5))
        customize.tap()
        let preview = app.staticTexts["reader.customize.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let originalPreview = preview.screenshot().pngRepresentation
        app.buttons["reader.customize.fonts"].tap()
        screenshot("font-choice-samples")
        app.buttons["reader.customize.font.amiri"].tap()
        app.steppers["reader.customize.size"].buttons["reader.customize.size-Increment"].tap()
        XCTAssertNotEqual(originalPreview, preview.screenshot().pngRepresentation)
        screenshot("customize-arabic-preview")
        app.buttons["reader.customize.cancel"].tap()
        XCTAssertTrue(app.buttons["reader.fonts"].label.contains("System"))
        XCTAssertTrue(app.staticTexts["26 pt"].exists)

        customize.tap()
        app.buttons["reader.customize.fonts"].tap()
        app.buttons["reader.customize.font.amiri"].tap()
        app.steppers["reader.customize.size"].buttons["reader.customize.size-Increment"].tap()
        app.buttons["reader.customize.done"].tap()
        XCTAssertTrue(app.buttons["reader.fonts"].label.contains("Amiri"))
        XCTAssertTrue(app.staticTexts["30 pt"].exists)

        app.navigationBars["Arabic type"].buttons.element(boundBy: 0).tap()
        app.buttons["reader.settings.translation"].tap()
        customize.tap()
        app.buttons["reader.customize.fonts"].tap()
        app.buttons["reader.customize.font.literata"].tap()
        app.steppers["reader.customize.size"].buttons["reader.customize.size-Increment"].tap()
        app.buttons["reader.customize.done"].tap()
        XCTAssertTrue(app.buttons["reader.translationFonts"].label.contains("Literata"))
        XCTAssertTrue(app.staticTexts["18 pt"].exists)

        customize.tap()
        for _ in 0..<4 where !app.buttons["reader.customize.reset"].isHittable { app.swipeUp() }
        app.buttons["reader.customize.reset"].tap()
        app.buttons["reader.customize.done"].tap()
        XCTAssertTrue(app.buttons["reader.translationFonts"].label.contains("System"))
        XCTAssertTrue(app.staticTexts["16 pt"].exists)
        app.navigationBars["Translation"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Amiri · 30 pt"].exists, "Resetting translation must preserve Arabic settings")

        app.buttons["reader.settings.arabic"].tap()
        customize.tap()
        for _ in 0..<4 where !app.buttons["reader.customize.reset"].isHittable { app.swipeUp() }
        app.buttons["reader.customize.reset"].tap()
        app.buttons["reader.customize.done"].tap()
        XCTAssertTrue(app.buttons["reader.fonts"].label.contains("System"))
        XCTAssertTrue(app.staticTexts["24 pt"].exists)
    }

    func testArabicJustificationPreviewCancelApplyAndReset() throws {
        let app = launch(context: "reader")
        revealReaderSettings(app)
        app.buttons["reader.settings.arabic"].tap()
        let customize = app.buttons["reader.type.customize"]
        customize.tap()
        let preview = app.staticTexts["reader.customize.preview"]
        let natural = preview.screenshot().pngRepresentation
        let justify = app.switches["reader.customize.justify"]
        app.swipeUp()
        for _ in 0..<5 where !justify.isHittable { app.swipeUp() }
        justify.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        if justify.value as? String != "1" {
            app.swipeUp()
            justify.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        XCTAssertEqual(justify.value as? String, "1")
        XCTAssertNotEqual(natural, preview.screenshot().pngRepresentation)
        let previewImage = preview.screenshot().image
        let previewPixels = try XCTUnwrap(previewImage.cgImage)
        let width = previewPixels.width
        let height = previewPixels.height
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        try rgba.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(previewPixels, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        func brightPixels(_ xRange: Range<Int>) -> Int {
            (height * 3 / 4..<height).reduce(0) { total, y in
                total + xRange.filter { x in
                    let index = (y * width + x) * 4
                    return rgba[index] > 150 && rgba[index + 1] > 150 && rgba[index + 2] > 150
                }.count
            }
        }
        XCTAssertGreaterThan(brightPixels(width * 2 / 3..<width), brightPixels(0..<width / 3) * 2)
        screenshot("arabic-justified-preview")
        app.buttons["reader.customize.cancel"].tap()
        customize.tap()
        app.swipeUp()
        for _ in 0..<5 where !justify.isHittable { app.swipeUp() }
        XCTAssertEqual(justify.value as? String, "0")
        justify.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        app.buttons["reader.customize.done"].tap()
        customize.tap()
        app.swipeUp()
        for _ in 0..<5 where !justify.isHittable { app.swipeUp() }
        XCTAssertEqual(justify.value as? String, "1")
        let reset = app.buttons["reader.customize.reset"]
        for _ in 0..<5 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        XCTAssertEqual(justify.value as? String, "0")
        app.buttons["reader.customize.done"].tap()
    }

    func testArabicWordSpacingPreviewCancelApplyAndReset() {
        let app = launch(context: "reader")
        revealReaderSettings(app)
        app.buttons["reader.settings.arabic"].tap()
        let customize = app.buttons["reader.type.customize"]
        customize.tap()
        let preview = app.staticTexts["reader.customize.preview"]
        let slider = app.sliders["reader.customize.wordSpacing"]
        app.swipeUp()
        for _ in 0..<5 where !slider.isHittable { app.swipeUp() }
        let original = preview.screenshot().pngRepresentation
        slider.adjust(toNormalizedSliderPosition: 1)
        XCTAssertEqual(slider.value as? String, "4.0")
        XCTAssertNotEqual(original, preview.screenshot().pngRepresentation)
        screenshot("arabic-word-spacing-preview")
        app.buttons["reader.customize.cancel"].tap()
        customize.tap()
        app.swipeUp()
        for _ in 0..<5 where !slider.isHittable { app.swipeUp() }
        XCTAssertEqual(slider.value as? String, "0.0")
        slider.adjust(toNormalizedSliderPosition: 1)
        app.buttons["reader.customize.done"].tap()
        customize.tap()
        app.swipeUp()
        for _ in 0..<5 where !slider.isHittable { app.swipeUp() }
        XCTAssertEqual(slider.value as? String, "4.0")
        let reset = app.buttons["reader.customize.reset"]
        for _ in 0..<5 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        XCTAssertEqual(slider.value as? String, "0.0")
        app.buttons["reader.customize.done"].tap()
    }

    func testTranslationJustificationPreviewCancelApplyAndReset() {
        let app = launch(context: "reader")
        revealReaderSettings(app)
        app.buttons["reader.settings.translation"].tap()
        let customize = app.buttons["reader.type.customize"]
        customize.tap()
        let preview = app.staticTexts["reader.customize.preview"]
        let natural = preview.screenshot().pngRepresentation
        let justify = app.switches["reader.customize.justify"]
        app.swipeUp()
        for _ in 0..<5 where !justify.isHittable { app.swipeUp() }
        justify.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        if justify.value as? String != "1" {
            app.swipeUp()
            justify.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        XCTAssertEqual(justify.value as? String, "1")
        XCTAssertNotEqual(natural, preview.screenshot().pngRepresentation)
        screenshot("translation-justified-preview")
        app.buttons["reader.customize.cancel"].tap()
        customize.tap()
        app.swipeUp()
        for _ in 0..<5 where !justify.isHittable { app.swipeUp() }
        XCTAssertEqual(justify.value as? String, "0")
        justify.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        if justify.value as? String != "1" {
            app.swipeUp()
            justify.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        XCTAssertEqual(justify.value as? String, "1")
        app.buttons["reader.customize.done"].tap()
        customize.tap()
        app.swipeUp()
        for _ in 0..<5 where !justify.isHittable { app.swipeUp() }
        XCTAssertEqual(justify.value as? String, "1")
        let reset = app.buttons["reader.customize.reset"]
        for _ in 0..<5 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        XCTAssertEqual(justify.value as? String, "0")
        app.buttons["reader.customize.done"].tap()
    }

    func testTypeLayoutDraftCancelApplyAndReset() {
        let app = launch(context: "reader")
        revealReaderSettings(app)
        app.buttons["reader.settings.arabic"].tap()
        let customize = app.buttons["reader.type.customize"]
        customize.tap()
        let bold = app.switches["reader.customize.bold"]
        let spacing = app.sliders["reader.customize.spacing"]
        let margin = app.sliders["reader.customize.margin"]
        for _ in 0..<4 where !spacing.isHittable { app.swipeUp() }
        XCTAssertFalse(bold.exists)
        let preview = app.staticTexts["reader.customize.preview"]
        let originalPreview = preview.screenshot().pngRepresentation
        spacing.adjust(toNormalizedSliderPosition: 0.67)
        XCTAssertNotEqual(spacing.value as? String, "0%")
        XCTAssertNotEqual(originalPreview, preview.screenshot().pngRepresentation)
        for _ in 0..<4 where !margin.isHittable { app.swipeUp() }
        let beforeArabicMargin = preview.screenshot().pngRepresentation
        margin.adjust(toNormalizedSliderPosition: 1)
        XCTAssertNotEqual(beforeArabicMargin, preview.screenshot().pngRepresentation)
        screenshot("customize-arabic-margins")
        screenshot("customize-line-spacing")
        app.buttons["reader.customize.cancel"].tap()

        customize.tap()
        for _ in 0..<4 where !spacing.isHittable { app.swipeUp() }
        XCTAssertFalse(bold.exists)
        XCTAssertEqual(spacing.value as? String, "0%")
        for _ in 0..<4 where !margin.isHittable { app.swipeUp() }
        XCTAssertTrue((margin.value as? String)?.contains("0") == true)
        spacing.adjust(toNormalizedSliderPosition: 0.67)
        let changedSpacing = spacing.value as? String
        margin.adjust(toNormalizedSliderPosition: 0.5)
        app.buttons["reader.customize.done"].tap()

        app.navigationBars["Arabic type"].buttons.element(boundBy: 0).tap()
        app.buttons["reader.settings.translation"].tap()
        customize.tap()
        for _ in 0..<4 where !margin.isHittable { app.swipeUp() }
        XCTAssertTrue(margin.exists)
        let wordSpacing = app.sliders["reader.customize.wordSpacing"]
        for _ in 0..<4 where !wordSpacing.isHittable { app.swipeUp() }
        wordSpacing.adjust(toNormalizedSliderPosition: 0)
        let originalWordPreview = preview.screenshot().pngRepresentation
        wordSpacing.adjust(toNormalizedSliderPosition: 1)
        XCTAssertEqual(wordSpacing.value as? String, "4.0")
        XCTAssertNotEqual(originalWordPreview, preview.screenshot().pngRepresentation)
        let tracking = app.sliders["reader.customize.tracking"]
        for _ in 0..<4 where !tracking.isHittable { app.swipeUp() }
        tracking.adjust(toNormalizedSliderPosition: 0)
        let originalTrackingPreview = preview.screenshot().pngRepresentation
        tracking.adjust(toNormalizedSliderPosition: 1)
        XCTAssertEqual(tracking.value as? String, "1.0")
        XCTAssertNotEqual(originalTrackingPreview, preview.screenshot().pngRepresentation)
        for _ in 0..<4 where !margin.isHittable { app.swipeUp() }
        let originalMarginPreview = preview.screenshot().pngRepresentation
        margin.adjust(toNormalizedSliderPosition: 1)
        XCTAssertNotEqual(originalMarginPreview, preview.screenshot().pngRepresentation)
        screenshot("customize-translation-margins")
        app.buttons["reader.customize.cancel"].tap()
        customize.tap()
        for _ in 0..<4 where !margin.isHittable { app.swipeUp() }
        XCTAssertTrue((margin.value as? String)?.contains("0") == true)
        margin.adjust(toNormalizedSliderPosition: 1)
        for _ in 0..<4 where !tracking.isHittable { app.swipeUp() }
        tracking.adjust(toNormalizedSliderPosition: 0.8)
        for _ in 0..<4 where !spacing.isHittable { app.swipeUp() }
        XCTAssertEqual(bold.value as? String, "0")
        XCTAssertEqual(spacing.value as? String, "0%")
        bold.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(bold.value as? String, "1")
        spacing.adjust(toNormalizedSliderPosition: 0.67)
        app.buttons["reader.customize.done"].tap()
        customize.tap()
        for _ in 0..<4 where !spacing.isHittable { app.swipeUp() }
        XCTAssertEqual(bold.value as? String, "1")
        for _ in 0..<4 where !margin.isHittable { app.swipeUp() }
        XCTAssertTrue((margin.value as? String)?.contains("24") == true)
        let reset = app.buttons["reader.customize.reset"]
        for _ in 0..<4 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        XCTAssertEqual(bold.value as? String, "0")
        XCTAssertEqual(spacing.value as? String, "0%")
        XCTAssertTrue((margin.value as? String)?.contains("0") == true)
        app.buttons["reader.customize.done"].tap()

        app.navigationBars["Translation"].buttons.element(boundBy: 0).tap()
        app.buttons["reader.settings.arabic"].tap()
        customize.tap()
        for _ in 0..<4 where !spacing.isHittable { app.swipeUp() }
        XCTAssertFalse(bold.exists)
        XCTAssertEqual(spacing.value as? String, changedSpacing)
        for _ in 0..<4 where !margin.isHittable { app.swipeUp() }
        XCTAssertTrue((margin.value as? String)?.contains("12") == true)
        for _ in 0..<4 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        app.buttons["reader.customize.done"].tap()
    }

    func testArabicMarginsAtAccessibilitySize() {
        let app = launch(context: "reader", locale: "ar", largeText: true)
        revealReaderSettings(app)
        app.buttons["reader.settings.arabic"].tap()
        app.buttons["reader.type.customize"].tap()
        let margin = app.sliders["reader.customize.margin"]
        for _ in 0..<8 where !margin.isHittable { app.swipeUp() }
        XCTAssertTrue(margin.isHittable)
        margin.adjust(toNormalizedSliderPosition: 1)
        XCTAssertNotNil(margin.value)
        app.buttons["reader.customize.done"].tap()
    }

    func testQuickSizeChangesVisibleText() {
        let app = launch(context: "reader")
        let larger = app.buttons["reader.quickSize.larger"]
        XCTAssertTrue(larger.waitForExistence(timeout: 5))
        larger.tap()
        XCTAssertEqual(larger.value as? String, "Arabic type: 30 pt, Translation: 18 pt")
        screenshot("quick-size-feedback")
        revealReaderSettings(app)
        XCTAssertTrue(app.staticTexts["System · 30 pt"].exists)
        let translationRow = app.buttons["reader.settings.translation"]
        for _ in 0..<5 where !translationRow.isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["18 pt"].exists)
    }

    func testQuickSizeValueWithTranslationOnly() {
        let app = launch(context: "translationOnly")
        let smaller = app.buttons["reader.quickSize.smaller"]
        smaller.tap()
        XCTAssertEqual(smaller.value as? String, "14 pt")
    }

    func testQuickSizeValueUsesArabicLabels() {
        let app = launch(context: "reader", locale: "ar")
        let value = app.buttons["reader.quickSize.larger"].value as? String ?? ""
        XCTAssertTrue(value.contains("الخط العربي"))
        XCTAssertTrue(value.contains("الترجمة"))
    }

    func testBothEntryPointsKeepSettingsAndNativeNavigation() {
        for context in ["reader", "global"] {
            let app = launch(context: context)
            let prefix = context == "reader" ? "reader" : "settings"
            if context == "global" {
                app.buttons["settings.row.readingAndType"].tap()
            } else {
                screenshot("reader-quick-settings")
                revealReaderSettings(app)
            }
            let arabic = app.switches["\(prefix).visibility.arabic"]
            for _ in 0..<5 where !arabic.isHittable {
                if context == "reader" { app.scrollViews.firstMatch.swipeUp() } else { app.swipeUp() }
            }
            XCTAssertTrue(arabic.waitForExistence(timeout: 10))
            XCTAssertEqual(arabic.value as? String, "1")
            arabic.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            XCTAssertEqual(arabic.value as? String, "0")
            let translation = app.switches["\(prefix).visibility.translation"]
            for _ in 0..<5 where !translation.isHittable { app.swipeUp() }
            translation.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            XCTAssertEqual(translation.value as? String, "1", "The last layer must stay visible")
            screenshot("\(context)-switches")
            for _ in 0..<5 where !arabic.isHittable { app.swipeDown() }
            arabic.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            XCTAssertEqual(arabic.value as? String, "1")
            screenshot("\(context)-root")

            let typeRow = app.buttons["\(prefix).settings.arabic"]
            for _ in 0..<5 where !typeRow.isHittable { app.swipeDown() }
            XCTAssertLessThanOrEqual(typeRow.frame.height, 64)
            typeRow.tap()
            XCTAssertTrue(app.steppers["\(prefix).arabicSize"].waitForExistence(timeout: 5))
            let stepper = app.steppers["\(prefix).arabicSize"]
            stepper.buttons["\(prefix).arabicSize-Increment"].tap()
            XCTAssertTrue(app.staticTexts["30 pt"].exists)
            app.buttons["\(prefix).font.amiri"].tap()
            screenshot("\(context)-arabic")
            app.navigationBars["Arabic type"].buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.staticTexts["Amiri · 30 pt"].exists)

            app.buttons["\(prefix).settings.translation"].tap()
            app.steppers["\(prefix).translationSize"].buttons["\(prefix).translationSize-Increment"].tap()
            XCTAssertTrue(app.staticTexts["18 pt"].exists)
            let previewBeforeFont = context == "reader" ? app.staticTexts["\(prefix).translationPreview"].screenshot().pngRepresentation : nil
            app.buttons["\(prefix).translationFont.literata"].tap()
            XCTAssertTrue(app.buttons["\(prefix).translationFont.literata"].isSelected)
            if let previewBeforeFont {
                XCTAssertNotEqual(previewBeforeFont, app.staticTexts["\(prefix).translationPreview"].screenshot().pngRepresentation)
            }
            selectReadingLanguage("ru", name: "Russian", prefix: prefix, in: app)
            XCTAssertEqual(app.staticTexts["\(prefix).translationPreview"].label, "Читайте оригинал и понимайте его смысл на своём языке.")
            if context == "reader" { XCTAssertTrue(app.staticTexts["reader.translationPreview"].isHittable) }
            screenshot("\(context)-translation")
            app.navigationBars["Translation"].buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.staticTexts["18 pt"].exists)

            XCTAssertFalse(app.buttons["\(prefix).settings.appearance"].exists)
            XCTAssertFalse(app.buttons["reader.quickTheme.paper"].exists)
            if context == "reader" {
                app.buttons["reader.settings.close"].tap()
                XCTAssertFalse(app.switches["reader.visibility.arabic"].exists)
            }
            app.terminate()
        }
    }

    func testPageTransitionPersistsAcrossRelaunch() {
        var app = launch(context: "reader")
        app.buttons["reader.pageTransition"].tap()
        let fastFade = app.buttons["Fast Fade"]
        XCTAssertTrue(fastFade.waitForExistence(timeout: 5))
        fastFade.tap()
        XCTAssertEqual(app.buttons["reader.pageTransition"].value as? String, "Fast Fade")
        app.terminate()
        app = launch(context: "reader")
        XCTAssertEqual(app.buttons["reader.pageTransition"].value as? String, "Fast Fade")
        app.buttons["reader.pageTransition"].tap()
        app.buttons["Curl"].tap()
        XCTAssertEqual(app.buttons["reader.pageTransition"].value as? String, "Curl")
        screenshot("reader-curl-selected")
        app.buttons["reader.pageTransition"].tap()
        screenshot("reader-curl-menu")
        app.terminate()
        app = launch(context: "reader")
        XCTAssertEqual(app.buttons["reader.pageTransition"].value as? String, "Curl")
        app.buttons["reader.pageTransition"].tap()
        app.buttons["Slide"].tap()
        XCTAssertEqual(app.buttons["reader.pageTransition"].value as? String, "Slide")
        app.terminate()
    }

    func testPageTurnMenuAtArabicAccessibilitySize() {
        let app = launch(context: "reader", locale: "ar", largeText: true)
        let control = app.buttons["reader.pageTransition"]
        for _ in 0..<5 where !control.isHittable { app.swipeDown() }
        XCTAssertTrue(control.isHittable)
        XCTAssertGreaterThanOrEqual(control.frame.height, 44)
        screenshot("page-turn-arabic-large")
        control.tap()
        let fastFade = app.buttons["تلاشي سريع"]
        XCTAssertTrue(fastFade.waitForExistence(timeout: 5))
        screenshot("page-turn-menu-arabic-large")
        fastFade.tap()
        XCTAssertEqual(control.value as? String, "تلاشي سريع")
        control.tap()
        app.buttons["انزلاق"].tap()
    }

    func testDisabledDarkSwitchKeepsItsRoleAndValue() {
        let app = launch(context: "disabled")
        let arabic = app.switches["settings.visibility.arabic"]
        XCTAssertTrue(arabic.waitForExistence(timeout: 5))
        XCTAssertFalse(arabic.isEnabled)
        XCTAssertEqual(arabic.value as? String, "1")
        screenshot("reading-type-disabled-switches")
    }

    func testMainAppearanceKeepsAppAndReaderIndependent() {
        let app = launch(context: "profile", theme: "dark")
        app.buttons["settings.row.appearance"].tap()
        let target = app.segmentedControls["settings.appearance.target"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings.theme.original"].isSelected)
        XCTAssertFalse(app.switches["settings.appearance.separateReader"].exists)
        XCTAssertFalse(app.switches["Match Device"].exists)
        screenshot("appearance-app")
        target.buttons["Reader"].tap()
        let toggle = app.switches["settings.appearance.separateReader"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        let dimming = app.sliders["settings.readerAppearance.dim"]
        XCTAssertTrue(dimming.waitForExistence(timeout: 3))
        XCTAssertGreaterThan(toggle.frame.minY, dimming.frame.maxY)
        for _ in 0..<4 where !dimming.isHittable { app.swipeUp() }
        dimming.adjust(toNormalizedSliderPosition: 0.6)
        let readerDim = dimming.value as? String
        XCTAssertNotNil(readerDim)
        XCTAssertEqual(toggle.value as? String, "0")
        for _ in 0..<4 where !target.isHittable { app.swipeDown() }
        target.buttons["App"].tap()
        let appDunes = app.buttons["settings.theme.paper"]
        XCTAssertTrue(appDunes.waitForExistence(timeout: 5))
        appDunes.tap()
        target.buttons["Reader"].tap()
        XCTAssertTrue(app.buttons["settings.readerTheme.paper"].isSelected)
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertEqual(dimming.value as? String, readerDim)
        target.buttons["App"].tap()
        app.buttons["settings.theme.original"].tap()
        target.buttons["Reader"].tap()
        XCTAssertTrue(app.buttons["settings.readerTheme.original"].isSelected)
        XCTAssertEqual(dimming.value as? String, readerDim)
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "1")
        let dunes = app.buttons["settings.readerTheme.paper"]
        XCTAssertTrue(dunes.waitForExistence(timeout: 5))
        dunes.tap()
        XCTAssertTrue(dunes.isSelected)
        let image = app.switches["settings.readerAppearance.image"]
        XCTAssertTrue(image.waitForExistence(timeout: 5))
        let original = image.value as? String
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertNotEqual(image.value as? String, original)
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        screenshot("appearance-reader")
        target.buttons["App"].tap()
        XCTAssertTrue(app.buttons["settings.theme.original"].isSelected)
        target.buttons["Reader"].tap()
        XCTAssertTrue(dunes.isSelected)
        XCTAssertEqual(dunes.frame.midX, app.frame.midX, accuracy: 3)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertTrue(app.buttons["settings.readerTheme.original"].isSelected)
    }

    func testAppearanceHandsetIsDisplayOnlyAndBackgroundControlStillWorks() {
        let app = launch(context: "profile", theme: "dark", isolated: true)
        app.buttons["settings.row.appearance"].tap()
        let target = app.segmentedControls["settings.appearance.target"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["today.settings"].exists)
        XCTAssertFalse(app.buttons["today.plus"].exists)
        screenshot("appearance-live-home-preview")
        let image = app.switches["settings.appearance.image"]
        for _ in 0..<3 where !image.isHittable { app.swipeUp() }
        XCTAssertTrue(image.isHittable)
        let original = image.value as? String
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertNotEqual(image.value as? String, original)
        XCTAssertEqual(app.sliders["settings.appearance.dim"].exists, image.value as? String == "1")
        screenshot("appearance-preview-background-toggled")
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(image.value as? String, original)
    }

    func testAppearanceReopensCenteredOnSelectedAppScene() {
        let app = launch(context: "profile", theme: "dark", isolated: true)
        let appearance = app.buttons["settings.row.appearance"]
        appearance.tap()
        let dunes = app.buttons["settings.theme.paper"]
        XCTAssertTrue(dunes.waitForExistence(timeout: 5))
        dunes.tap()
        XCTAssertTrue(dunes.isSelected)
        app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        appearance.tap()
        XCTAssertTrue(dunes.waitForExistence(timeout: 5))
        XCTAssertTrue(dunes.isSelected)
        XCTAssertEqual(dunes.frame.midX, app.frame.midX, accuracy: 3)
    }

    func testReaderSettingsKeepAppPaletteWhenReaderAppearanceChanges() {
        let app = launch(context: "reader")
        let language = app.buttons["reader.translationLanguages"]
        XCTAssertTrue(language.isHittable)
        let original = rowSurface(language)
        XCTAssertFalse(app.buttons["reader.quickTheme.paper"].exists)
        app.buttons["reader.settings.close"].tap()
        chooseReaderAppearance("paper", in: app)
        app.buttons["Open reader settings"].tap()
        XCTAssertTrue(language.waitForExistence(timeout: 5))
        let updated = rowSurface(language)
        XCTAssertEqual(original.count, 3)
        XCTAssertEqual(updated.count, 3)
        for (before, after) in zip(original, updated) {
            XCTAssertLessThanOrEqual(abs(Int(before) - Int(after)), 5)
        }
        screenshot("reader-settings-app-palette")
    }

    func testTranslationTogglesAreDirectWithoutAdvancedDisclosure() {
        let app = launch(context: "reader")
        let automatic = app.switches["reader.automaticTranslation"]
        let publisher = app.switches["reader.publisherExplanation"]
        // Expand from the sheet chrome; an application swipe starts on the brightness slider.
        let close = app.buttons["reader.settings.close"]
        let compactY = close.frame.midY
        let sheetTop = app.navigationBars["Settings"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
        sheetTop.press(forDuration: 0.05, thenDragTo: sheetTop.withOffset(CGVector(dx: 0, dy: -240)))
        XCTAssertLessThan(close.frame.midY, compactY - 100)
        let content = app.scrollViews.firstMatch
        XCTAssertTrue(content.exists)
        for _ in 0..<4 where !automatic.isHittable { content.swipeUp() }
        XCTAssertTrue(automatic.isHittable)
        let before = automatic.value as? String
        XCTAssertNotNil(before)
        for _ in 0..<4 where !publisher.isHittable { content.swipeUp() }
        XCTAssertTrue(publisher.isHittable)
        XCTAssertFalse(app.buttons["reader.settings.advanced"].exists)
        XCTAssertFalse(app.buttons["reader.automaticTranslation.details"].exists)
        XCTAssertTrue(app.staticTexts["AI translations may contain errors."].exists)
        XCTAssertEqual(automatic.value as? String, before)
    }

    func testStoredPaperPresetKeepsFontPairs() {
        let app = launch(context: "reader", preset: "paper")
        XCTAssertFalse(app.buttons["reader.quickTheme.paper"].exists)
        XCTAssertFalse(app.buttons["Light"].exists)
        screenshot("reader-paper-dark")
        revealReaderSettings(app)
        XCTAssertTrue(app.staticTexts["Amiri · 26 pt"].exists)
        app.buttons["reader.settings.translation"].tap()
        let fontPicker = app.buttons["reader.translationFonts"]
        XCTAssertTrue(fontPicker.waitForExistence(timeout: 5))
        XCTAssertEqual(fontPicker.value as? String, "Collapsed")
        screenshot("translation-collapsed")
        expandPicker("reader.translationFonts", in: app)
        XCTAssertTrue(app.buttons["reader.translationFont.literata"].isSelected)
        let monospace = app.buttons["reader.translationFont.monospace"]
        for _ in 0..<5 where !monospace.isHittable { app.swipeUp() }
        XCTAssertTrue(monospace.isHittable)
        screenshot("translation-fonts-expanded")
    }

    func testReaderTypePreviewAtAccessibilitySize() {
        let app = launch(context: "reader", largeText: true)
        revealReaderSettings(app)
        let translation = app.buttons["reader.settings.translation"]
        for _ in 0..<5 where !translation.isHittable { app.swipeUp() }
        translation.tap()
        XCTAssertTrue(app.staticTexts["reader.translationPreview"].waitForExistence(timeout: 5))
        selectReadingLanguage("ru", name: "Russian", prefix: "reader", in: app)
        app.swipeDown()
        XCTAssertEqual(app.staticTexts["reader.translationPreview"].label, "Читайте оригинал и понимайте его смысл на своём языке.")
        screenshot("reader-translation-accessibility")
        app.navigationBars["Translation"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["reader.settings.close"].isHittable)
    }

    func testTranslationDisclosuresUseArabicAtAccessibilitySize() {
        let app = launch(context: "reader", locale: "ar", largeText: true)
        let translation = app.buttons["reader.settings.translation"]
        for _ in 0..<5 where !translation.isHittable { app.swipeUp() }
        translation.tap()
        XCTAssertEqual(app.buttons["reader.type.customize"].label, "تخصيص")

        let font = app.buttons["reader.translationFonts"]
        for _ in 0..<5 where !font.isHittable { app.swipeUp() }
        XCTAssertTrue(font.label.contains("خط الترجمة"))
        XCTAssertEqual(font.value as? String, "مطويّ")
        font.tap()
        XCTAssertEqual(font.value as? String, "موسّع")
        let monospace = app.buttons["reader.translationFont.monospace"]
        for _ in 0..<5 where !monospace.isHittable { app.swipeUp() }
        XCTAssertTrue(monospace.isHittable)
        XCTAssertTrue(monospace.label.contains("خط أحادي المسافة"))

        let language = app.buttons["reader.translationLanguages"]
        for _ in 0..<5 where !language.isHittable { app.swipeUp() }
        XCTAssertTrue(language.label.contains("لغة القراءة"))
        language.tap()
        XCTAssertTrue(app.textFields["reader.language.search"].waitForExistence(timeout: 5))
        screenshot("reader-translation-language-arabic")

    }

    func testTranslationFontAndLanguageSurviveInterfaceSwitchAndRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarding.completed", "YES", "-IsolatedReaderFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1"]
        app.launch()
        defer { app.terminate() }

        func reveal(_ button: XCUIElement) {
            for _ in 0..<5 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable)
        }
        func tap(_ button: XCUIElement) {
            reveal(button)
            button.tap()
        }
        func goBack() { app.navigationBars.buttons.element(boundBy: 0).tap() }
        func setInterface(_ code: String) {
            tap(app.buttons["settings.row.appLanguage"])
            tap(app.buttons["settings.uiLanguage.\(code)"])
            goBack()
        }
        func openTranslation() {
            tap(app.buttons["settings.row.readingAndType"])
            tap(app.buttons["settings.settings.translation"])
        }

        XCTAssertTrue(app.buttons["today.settings"].waitForExistence(timeout: 10))
        app.buttons["today.settings"].tap()
        app.enterSettingsFromProfile()
        setInterface("en")
        openTranslation()
        let fonts = app.buttons["settings.translationFonts"]
        let languages = app.buttons["settings.translationLanguages"]
        let monospace = app.buttons["settings.translationFont.monospace"]
        let urdu = app.buttons["settings.language.ur"]
        tap(fonts)
        tap(monospace)
        XCTAssertTrue(monospace.isSelected)
        tap(fonts)
        selectReadingLanguage("ur", name: "Urdu", prefix: "settings", in: app)
        XCTAssertEqual(languages.value as? String, "اردو")
        goBack()
        goBack()

        setInterface("ar")
        openTranslation()
        XCTAssertTrue(fonts.label.contains("خط الترجمة"))
        XCTAssertTrue(fonts.label.contains("خط أحادي المسافة"))
        XCTAssertEqual(languages.value as? String, "اردو")
        XCTAssertEqual(fonts.value as? String, "مطويّ")
        screenshot("translation-preferences-live-arabic")

        app.terminate()
        app.launch()
        let settings = app.buttons["today.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        app.enterSettingsFromProfile()
        openTranslation()
        XCTAssertTrue(fonts.label.contains("خط أحادي المسافة"))
        XCTAssertEqual(languages.value as? String, "اردو")
        XCTAssertEqual(fonts.value as? String, "مطويّ")
        screenshot("translation-preferences-relaunch-arabic")
        tap(fonts)
        reveal(monospace)
        XCTAssertTrue(monospace.isSelected)
        tap(fonts)
        tap(languages)
        let search = app.textFields["settings.language.search"]
        search.tap()
        search.typeText("Urdu")
        reveal(urdu)
        XCTAssertTrue(urdu.isSelected)
        goBack()
        goBack()
        goBack()
        setInterface("en")
        openTranslation()
        XCTAssertTrue(fonts.label.contains("Monospace"))
        XCTAssertEqual(languages.value as? String, "اردو")
        XCTAssertEqual(fonts.value as? String, "Collapsed")
        screenshot("translation-preferences-restored-english")
    }

    @MainActor
    func testVoiceOverAnnouncesTranslationDisclosures() throws {
        guard #available(iOS 27, *) else { throw XCTSkip("VoiceOver automation requires iOS 27") }
        #if targetEnvironment(simulator)
        let voiceOver = XCUIDevice.shared.voiceOverService
        guard !voiceOver.isEnabled else { throw XCTSkip("The fixture starts with VoiceOver off") }
        let app = launch(context: "reader", locale: "ar", isolated: true)
        let translation = app.buttons["reader.settings.translation"]
        for _ in 0..<5 where !translation.isHittable { app.swipeUp() }
        translation.tap()
        let font = app.buttons["reader.translationFonts"]
        for _ in 0..<5 where !font.isHittable { app.swipeUp() }
        XCTAssertTrue(font.isHittable)

        try voiceOver.enable()
        defer { if voiceOver.isEnabled { try? voiceOver.disable() } }

        var announcements = [try voiceOver.currentSpeech().utterance]
        let titles = ["خط الترجمة", "لغة القراءة"]
        let collapsed = "مطويّ"
        for _ in 0..<18 {
            if announcements.contains(where: { $0.contains(titles[0]) && $0.contains(collapsed) })
                && announcements.contains(where: { $0.contains(titles[1]) })
            {
                break
            }
            announcements.append(try voiceOver.moveForward().utterance)
        }
        try voiceOver.disable()
        for announcement in announcements { print("VoiceOver: \(announcement)") }
        let evidence = XCTAttachment(string: announcements.joined(separator: "\n"))
        evidence.name = "voiceover-translation-disclosures-arabic"
        evidence.lifetime = .keepAlways
        add(evidence)
        XCTAssertTrue(announcements.contains { $0.contains(titles[0]) && $0.contains(collapsed) })
        XCTAssertTrue(
            announcements.contains { $0.contains(titles[1]) }, "VoiceOver must announce the reading-language control")
        #else
        throw XCTSkip("This fixture controls VoiceOver on the simulator")
        #endif
    }

    func testThemeCycleDoesNotRetainPaperDividers() {
        let app = launch(context: "reader", theme: "paper")
        revealReaderSettings(app)
        app.buttons["reader.settings.arabic"].tap()
        for theme in ["original", "serene"] {
            app.buttons["reader.settings.close"].tap()
            chooseReaderAppearance(theme, in: app)
            app.buttons["Open reader settings"].tap()
            revealReaderSettings(app)
            app.buttons["reader.settings.arabic"].tap()
            expandPicker("reader.fonts", in: app)
            let row = app.buttons["reader.font.system"]
            for _ in 0..<5 where !row.isHittable { app.swipeUp() }
            XCTAssertTrue(row.isHittable)
            screenshot("theme-cycle-\(theme)-before-reentry")
            XCTAssertLessThan(warmPixelsNearDivider(row), 0.02,
                              "Paper's tan separator must not survive a theme change")
            app.navigationBars["Arabic type"].buttons.element(boundBy: 0).tap()
            app.buttons["reader.settings.arabic"].tap()
            expandPicker("reader.fonts", in: app)
            for _ in 0..<5 where !row.isHittable { app.swipeUp() }
            screenshot("theme-cycle-\(theme)-after-reentry")
            XCTAssertLessThan(warmPixelsNearDivider(row), 0.02)
        }
    }

    private func expandPicker(_ identifier: String, in app: XCUIApplication) {
        let picker = app.buttons[identifier]
        for _ in 0..<5 where !picker.isHittable { app.swipeUp() }
        if picker.value as? String != "Expanded" { picker.tap() }
    }

    private func warmPixelsNearDivider(_ row: XCUIElement) -> Double {
        let image = row.screenshot().image.cgImage!
        let scale = CGFloat(image.width) / row.frame.width
        let band = max(1, Int(4 * scale))
        let rect = CGRect(x: image.width / 2, y: max(0, image.height - band), width: image.width / 5, height: band)
        guard let crop = image.cropping(to: rect) else {
            XCTFail("The font row must be visible in the screenshot")
            return 1
        }
        let width = crop.width, height = crop.height
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(data: &rgba, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        let warm = stride(from: 0, to: rgba.count, by: 4).filter { Int(rgba[$0]) - Int(rgba[$0 + 2]) > 20 && Int(rgba[$0 + 1]) - Int(rgba[$0 + 2]) > 10 }.count
        return Double(warm) / Double(width * height)
    }

    func testThemesAndLargeTextRemainScrollable() {
        for locale in ["en", "ar", "ur"] {
            for theme in ["system", "light", "paper", "dark"] {
                let app = launch(context: "reader", theme: theme, locale: locale)
                screenshot("reader-\(locale)-\(theme)")
                app.terminate()
            }
        }
        let app = launch(context: "global", largeText: true)
        let saved = app.switches["settings.confirmSavedRemoval"]
        for _ in 0..<8 where !saved.exists { app.swipeUp() }
        XCTAssertTrue(saved.exists)
        screenshot("global-accessibility")
    }

    private func launch(
        context: String, theme: String = "dark", locale: String = "en", largeText: Bool = false, isolated: Bool = false,
        preset: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ReaderSettingsFixture"]
        if isolated { app.launchArguments.append("-IsolatedReaderFixture") }
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "READER_SETTINGS_CONTEXT": context, "READER_SETTINGS_THEME": theme,
            "READER_SETTINGS_LOCALE": locale,
        ]
        if let preset { app.launchEnvironment["READER_SETTINGS_PRESET"] = preset }
        app.launch()
        let probe =
            context == "profile"
            ? "settings.row.appearance"
            : context == "global" ? "settings.row.readingAndType" : "reader.quickSize.larger"
        if context == "global" {
            for _ in 0..<5 where !app.buttons[probe].exists { app.swipeUp() }
        }
        if context != "disabled" {
            XCTAssertTrue(app.buttons[probe].waitForExistence(timeout: 10))
        }
        return app
    }

    private func rowSurface(_ element: XCUIElement) -> [UInt8] {
        guard let image = element.screenshot().image.cgImage,
            let crop = image.cropping(
                to: CGRect(
                    x: CGFloat(image.width) * 0.08, y: CGFloat(image.height) * 0.20,
                    width: 1, height: 1))
        else {
            XCTFail("Settings row surface must be measurable")
            return []
        }
        var rgba = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Array(rgba.prefix(3))
    }

    private func selectReadingLanguage(_ code: String, name: String, prefix: String, in app: XCUIApplication) {
        let row = app.buttons["\(prefix).translationLanguages"]
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        row.tap()
        let search = app.textFields["\(prefix).language.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText(name)
        let language = app.buttons["\(prefix).language.\(code)"]
        XCTAssertTrue(language.waitForExistence(timeout: 5))
        language.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
    }

    private func chooseReaderAppearance(_ preset: String, in app: XCUIApplication) {
        app.buttons["Open profile"].tap()
        let appearance = app.buttons["settings.row.appearance"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        appearance.tap()
        let target = app.segmentedControls["settings.appearance.target"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        target.buttons["Reader"].tap()
        let scene = app.buttons["settings.readerTheme.\(preset)"]
        XCTAssertTrue(scene.waitForExistence(timeout: 5))
        scene.tap()
        XCTAssertTrue(scene.isSelected)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["profile.close"].tap()
    }

    private func revealReaderSettings(_ app: XCUIApplication) {
        let button = app.buttons["reader.settings.arabic"]
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.waitForExistence(timeout: 5))
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
