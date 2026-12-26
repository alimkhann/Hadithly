import XCTest

/// Download Bukhari, then relaunch with the reader's network fetch disabled.
final class OfflineReaderUITests: XCTestCase {
    private let timeout: TimeInterval = 20

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testDownloadedCollectionOpensOffline() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-forceOfflineReader", "-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["HADITHLY_UI_TESTING"] = "1"
        app.launch()

        // 1. Download Bukhari through the real online pipeline.
        XCTAssertTrue(app.buttons["today.settings"].waitForExistence(timeout: timeout))
        app.buttons["today.settings"].tap()
        app.enterSettingsFromProfile()
        var offlineRow = app.buttons["settings.row.offlineStorage"]
        var found = offlineRow.waitForExistence(timeout: 5)
        for _ in 0 ..< 10 where !found {
            app.swipeUp()
            found = offlineRow.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(found, "missing offline storage row")
        offlineRow = app.buttons["settings.row.offlineStorage"]
        for _ in 0 ..< 6 where !offlineRow.isHittable {
            app.swipeUp()
        }
        offlineRow.tap()
        let bukhariRow = app.descendants(matching: .any)["settings.offline.bukhari.row"]
        XCTAssertTrue(bukhariRow.waitForExistence(timeout: timeout))
        let deleteButton = app.buttons["settings.offline.bukhari.delete"]
        if !deleteButton.waitForExistence(timeout: 5) {
            let downloadButton = app.buttons["settings.offline.bukhari.download"]
            XCTAssertTrue(downloadButton.waitForExistence(timeout: timeout))
            downloadButton.tap()
            XCTAssertTrue(
                deleteButton.waitForExistence(timeout: 180),
                "Bukhari download never activated"
            )
        }

        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: timeout))
        app.tabBars.buttons["Library"].tap()
        let collection = app.buttons["library.collection.bukhari"]
        XCTAssertTrue(collection.waitForExistence(timeout: timeout))
        collection.tap()
        let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        if !arabic.waitForExistence(timeout: 30) {
            let failShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            failShot.name = "o2-offline-reader-FAIL"
            failShot.lifetime = .keepAlways
            add(failShot)
            let loading = app.descendants(matching: .any)["reader.loading"].exists
            let failedTexts = app.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label)
            XCTFail("downloaded Bukhari never rendered offline; loading=\(loading) texts=\(failedTexts)")
        }
        XCTAssertFalse(arabic.label.isEmpty)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Bukhari")).firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["reader.loading"].exists)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "o2-offline-reader"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
