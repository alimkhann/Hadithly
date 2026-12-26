import UIKit
import XCTest

final class ReaderEntryUITests: XCTestCase {
    func testSharedSourceOnLaunchAndMissingSavedSourceWhileRunning() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ReaderEntryJourneyFixture", "-IsolatedReaderFixture", "-OpenSharedPassage"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1"]
        app.launch()
        defer { app.terminate() }

        let page = app.descendants(matching: .any)["reader.page"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 12))
        let shared = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Shared source text 713"))
        XCTAssertTrue(shared.firstMatch.waitForExistence(timeout: 5))
        let close = app.buttons["reader.close"]
        if !close.isHittable { page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap() }
        close.tap()
        let saved = app.buttons["reader.entry.shared"]
        XCTAssertTrue(saved.waitForExistence(timeout: 8))
        saved.tap()
        XCTAssertTrue(app.staticTexts["reader.opening.error"].waitForExistence(timeout: 10))
        XCTAssertFalse(page.exists)
    }

    func testEntryTargetsLandAndReturnToTheirSource() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ReaderEntryJourneyFixture", "-IsolatedReaderFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1"]
        app.launch()
        defer { app.terminate() }

        let entries = [
            ("collection", "1"), ("collection", "57"), ("continue", "57"), ("saved", "57"), ("link", "19955"),
        ]
        for (entry, hadith) in entries {
            if entry == "collection", hadith == "57" { app.buttons["reader.entry.seed"].tap() }
            let source = app.buttons["reader.entry." + entry]
            XCTAssertTrue(source.waitForExistence(timeout: 8))
            source.tap()
            let label = app.buttons.matching(identifier: "reader.hadithLabel")
                .matching(NSPredicate(format: "label CONTAINS %@", hadith)).firstMatch
            XCTAssertTrue(label.waitForExistence(timeout: 8), entry)
            let close = app.buttons["reader.close"]
            if !close.isHittable {
                let page = app.descendants(matching: .any)["reader.page"].firstMatch
                page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
            }
            XCTAssertTrue(close.waitForExistence(timeout: 5), entry)
            close.tap()
            XCTAssertTrue(label.waitForNonExistence(timeout: 8), entry)
            XCTAssertTrue(source.isHittable, entry)
        }
    }

    func testSavedRejectsSameNumberFromWrongProviderThenRetriesExactSource() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-ReaderEntryJourneyFixture", "-IsolatedReaderFixture", "-RejectSavedProviderOnce",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1"]
        app.launch()
        defer { app.terminate() }

        let saved = app.buttons["reader.entry.saved"]
        XCTAssertTrue(saved.waitForExistence(timeout: 8))
        saved.tap()
        let retry = app.buttons["reader.opening.retry"]
        let passage = app.buttons.matching(identifier: "reader.hadithLabel").firstMatch
        let incorrect = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Controlled original %@ text 57")
        ).firstMatch
        let correct = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Shared source text 57")
        ).firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 8))
        XCTAssertFalse(passage.exists)
        XCTAssertFalse(incorrect.exists)
        retry.tap()
        XCTAssertTrue(correct.waitForExistence(timeout: 10))
        XCTAssertTrue(passage.waitForExistence(timeout: 5))
        XCTAssertFalse(incorrect.exists)
        XCTAssertFalse(retry.exists)
    }

    func testDailyRoutesVerifyTheProviderBeforeOpeningTheReader() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ReaderEntryJourneyFixture", "-IsolatedReaderFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1"]
        app.launch()
        defer { app.terminate() }

        let reference = app.buttons.matching(identifier: "reader.hadithLabel")
            .matching(NSPredicate(format: "label MATCHES %@", #".*\b57\b.*"#)).firstMatch
        for route in ["daily", "dailyWidget"] {
            let source = app.buttons["reader.entry." + route]
            XCTAssertTrue(source.waitForExistence(timeout: 8), route)
            source.tap()
            XCTAssertTrue(reference.waitForExistence(timeout: 10), route)
            let close = app.buttons["reader.close"]
            if !close.isHittable {
                app.descendants(matching: .any)["reader.page"].firstMatch
                    .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
            }
            XCTAssertTrue(close.isHittable, route)
            close.tap()
            XCTAssertTrue(source.waitForExistence(timeout: 8), route)
        }

        let injectedPush = app.buttons["reader.entry.dailyPushWrongProvider"]
        XCTAssertTrue(injectedPush.isHittable)
        injectedPush.tap()
        let error = app.staticTexts["reader.opening.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 8))
        XCTAssertFalse(reference.exists)
        XCTAssertFalse(app.descendants(matching: .any)["reader.page"].firstMatch.exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "daily-push-falsely-matching-provider-number-rejected"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testNumberedVolumeJumpAndContentsUseVolumeLabels() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-ReaderEntryJourneyFixture", "-IsolatedReaderFixture", "-OpenNumericSection",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1"]
        app.launch()
        defer { app.terminate() }

        app.buttons["reader.entry.collection"].tap()
        let header = app.descendants(matching: .any)["reader.volumeHeader"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        XCTAssertTrue(header.label.contains("Volume 4"))
        XCTAssertTrue(header.label.contains("كتاب التجربة"))

        let jump = app.buttons["reader.jump.openVolume"]
        XCTAssertTrue(jump.waitForExistence(timeout: 8))
        jump.tap()

        let division = app.staticTexts["reader.jump.division"]
        XCTAssertTrue(division.waitForExistence(timeout: 5))
        XCTAssertEqual(division.label.lowercased(), "volume")
        let wheel = app.pickerWheels.element(boundBy: 0)
        XCTAssertEqual(wheel.value as? String, "4")
        wheel.adjust(toPickerWheelValue: "Introduction")
        let contentsDivision = NSPredicate(format: "label ==[c] %@", "contents")
        expectation(for: contentsDivision, evaluatedWith: division)
        waitForExpectations(timeout: 5)
        app.buttons["reader.jump.close"].tap()

        let menu = app.buttons["reader.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["reader.menu.contents"].tap()
        let start = app.buttons["reader.contents.volumeStart.volume-4"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(start.label.contains("Start of volume"))
    }

    func testFirstReadingRejectsWrongProviderAndRetriesExactPassage() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ReaderEntryJourneyFixture", "-IsolatedReaderFixture", "-OpenFirstReading"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1"]
        app.launch()
        defer { app.terminate() }

        let credits = app.buttons["onboarding.readingCredits"]
        XCTAssertTrue(credits.waitForExistence(timeout: 8))
        credits.tap()
        app.buttons["onboarding.openReading"].tap()

        let retry = app.buttons["reader.opening.retry"]
        let label = app.buttons.matching(identifier: "reader.hadithLabel").firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 8))
        XCTAssertFalse(label.exists)
        retry.tap()
        XCTAssertTrue(label.waitForExistence(timeout: 8))
        XCTAssertTrue(label.label.contains("1"))
        XCTAssertFalse(retry.exists)
    }

    /// Exercise the real sheet and Liquid Glass controls, not only the Paper swatch or palette.
    func testPaperNativeReaderChromeRemainsReadableAfterRelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ReaderEntryJourneyFixture", "-IsolatedReaderFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_DEVICE_SCHEME": "1"]
        app.launch()
        defer { app.terminate() }

        func capture(_ stage: String, _ screen: String) {
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "ios-native-paper-\(stage)-\(screen)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }

        func openReader() throws -> String {
            let source = app.buttons["reader.entry.collection"]
            try requireVisible(source)
            source.tap()
            let systemScheme = app.staticTexts["reader.deviceScheme"]
            try requireVisible(systemScheme)
            try requireVisible(app.buttons["reader.hadithLabel"])
            return systemScheme.label
        }

        func openSettings() throws {
            let menu = app.buttons["reader.menu"]
            // Tap unobstructed page space if the Reader has hidden its transient chrome.
            for y in [0.72, 0.62, 0.80] where !menu.exists {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)).tap()
                if menu.waitForExistence(timeout: 1) { break }
            }
            try requireVisible(menu)
            menu.tap()
            app.buttons["reader.menu.settings"].tap()
            try requireVisible(app.buttons["reader.quickTheme.paper"])
        }

        func checkPreview(_ stage: String) throws {
            XCTAssertFalse(app.buttons["reader.appearance"].exists)
            XCTAssertTrue(app.buttons["reader.quickTheme.paper"].isSelected)
            capture(stage, "settings")
            let settings = app.navigationBars["Settings"]
            let close = app.buttons["reader.settings.close"]
            try requireVisible(settings)
            try requireVisible(close)
            try assertChromeContrast(
                settings, name: "Settings title", sample: .systemGlyph,
                region: CGRect(x: 0.30, y: 0.18, width: 0.40, height: 0.66), minimum: 4.5)
            try assertChromeContrast(close, name: "Settings close", sample: .paperPrimary, minimum: 3)

            for (id, title) in [("arabic", "Arabic type"), ("translation", "Translation")] {
                let destination = app.buttons["reader.settings.\(id)"]
                for _ in 0..<4 where !destination.isHittable { app.swipeUp() }
                XCTAssertTrue(destination.isHittable)
                destination.tap()
                let back = app.navigationBars[title].buttons.element(boundBy: 0)
                try requireVisible(back)
                capture(stage, "nested-" + id)
                try assertChromeContrast(back, name: title + " back", sample: .systemGlyph, minimum: 3)
                back.tap()
                try requireVisible(settings)
            }
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 8))
        }

        func checkPage(_ stage: String) throws {
            capture(stage, "reader")
            for (id, title) in [
                ("reader.jump.openPage", "Page progress"), ("reader.jump.openVolume", "Volume progress"),
            ] {
                let pill = app.buttons[id]
                try requireVisible(pill)
                // Exclude the larger counter at the leading edge: the suffix was the unreadable label.
                try assertChromeContrast(
                    pill, name: title, sample: .paperPrimary,
                    region: CGRect(x: 0.43, y: 0.39, width: 0.35, height: 0.22), minimum: 4.5)
            }
            let next = app.buttons["reader.nextPage"]
            try requireVisible(next)
            try assertChromeContrast(next, name: "Next page", sample: .paperSecondary, minimum: 4.5)
            for (id, title) in [("reader.close", "Reader close"), ("reader.menu", "Reader menu")] {
                let control = app.buttons[id]
                try requireVisible(control)
                try assertChromeContrast(control, name: title, sample: .paperPrimary, minimum: 3)
            }
        }

        let systemScheme = try openReader()
        XCTAssertTrue(systemScheme == "dark" || systemScheme == "light")
        try openSettings()
        app.buttons["reader.quickTheme.paper"].tap()
        try checkPreview("before-close")
        try checkPage("before-close")
        app.terminate()
        XCTAssertEqual(app.state, .notRunning)
        app.launch()
        XCTAssertEqual(try openReader(), systemScheme)
        try openSettings()
        try checkPreview("after-relaunch")
        try checkPage("after-relaunch")
    }

    private enum ChromeGlyph { case systemGlyph, paperPrimary, paperSecondary }

    private struct RGB: Hashable {
        let r: Int
        let g: Int
        let b: Int

        var luminance: Double {
            func linear(_ component: Int) -> Double {
                let srgb = Double(component) / 255
                return srgb <= 0.04045 ? srgb / 12.92 : pow((srgb + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }

        func isNear(_ red: Int, _ green: Int, _ blue: Int) -> Bool {
            abs(r - red) <= 8 && abs(g - green) <= 8 && abs(b - blue) <= 8
        }
    }

    /// Use the rendered pixel colors, not the app's resolver or scheme, as the regression oracle.
    private func assertChromeContrast(
        _ element: XCUIElement, name: String, sample: ChromeGlyph,
        region: CGRect = CGRect(x: 0.15, y: 0.39, width: 0.70, height: 0.22),
        minimum: Double, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let original = try XCTUnwrap(element.screenshot().image.cgImage)
        let box = CGRect(
            x: CGFloat(original.width) * region.minX, y: CGFloat(original.height) * region.minY,
            width: CGFloat(original.width) * region.width, height: CGFloat(original.height) * region.height
        ).integral
        let image = try XCTUnwrap(original.cropping(to: box))
        let width = image.width
        let height = image.height
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        try rgba.withUnsafeMutableBytes { data in
            let context = try XCTUnwrap(
                CGContext(
                    data: data.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }

        var colors: [RGB: Int] = [:]
        for index in stride(from: 0, to: rgba.count, by: 4) {
            let pixel = RGB(r: Int(rgba[index]), g: Int(rgba[index + 1]), b: Int(rgba[index + 2]))
            colors[pixel, default: 0] += 1
        }
        let foregroundCandidates = colors.filter { pixel, _ in
            switch sample {
            case .systemGlyph: return pixel.luminance > 0.58
            case .paperPrimary: return pixel.isNear(241, 231, 210)
            case .paperSecondary: return pixel.isNear(184, 170, 144)
            }
        }
        let foreground = foregroundCandidates.max { $0.value < $1.value }
        let backgroundCandidates = colors.filter { foregroundCandidates[$0.key] == nil }
        let backdrop = try XCTUnwrap(backgroundCandidates.max { $0.value < $1.value }?.key)
        let ratio: Double
        if let foreground, foregroundCandidates.values.reduce(0, +) >= 8 {
            let light = foreground.key.luminance
            let dark = backdrop.luminance
            ratio = (max(light, dark) + 0.05) / (min(light, dark) + 0.05)
        } else {
            ratio = 1
        }
        print("HAD27_CONTRAST \(name): \(ratio):1")
        XCTAssertGreaterThanOrEqual(ratio, minimum, "Rendered contrast for \(name)", file: file, line: line)
    }

    private func requireVisible(_ element: XCUIElement) throws {
        _ = try XCTUnwrap(
            element.waitForExistence(timeout: 10) ? element : nil,
            "Cannot check Reader chrome: \(element)")
    }

}
