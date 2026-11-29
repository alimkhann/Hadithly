import XCTest

final class DevelopmentContentUITests: XCTestCase {
    private let slug = "hadeethenc-pilot"

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD45_CONTENT_PILOT"] == "1",
                          "Requires the isolated HAD-45 manifest and origin")
    }

    func testColdReader() {
        let app = launch()
        app.tabBars.buttons["Library"].tap()
        let row = app.buttons["library.collection.\(slug)"]
        reveal(row, in: app)
        row.tap()
        let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 18))
        XCTAssertFalse(arabic.label.isEmpty)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.terminate()
    }

    func testPermanentDownload() {
        let app = launch()
        app.tabBars.buttons["Settings"].tap()
        let storage = app.buttons["settings.row.offlineStorage"]
        reveal(storage, in: app)
        storage.tap()
        let download = app.buttons["settings.offline.\(slug).download"]
        reveal(download, in: app)
        download.tap()
        XCTAssertTrue(app.buttons["settings.offline.\(slug).delete"].waitForExistence(timeout: 25))
        app.terminate()
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 15))
        return app
    }

    private func reveal(_ row: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !row.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(row.isHittable)
    }
}
