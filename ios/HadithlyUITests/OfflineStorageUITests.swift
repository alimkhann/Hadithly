import XCTest

final class OfflineStorageUITests: XCTestCase {
    private let timeout: TimeInterval = 15

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testOfflineStorageRowsAndLiveDownload() throws {
        let app = XCUIApplication()
        app.launch()

        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: timeout))
        settingsTab.tap()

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

        for slug in ["bukhari", "muslim", "sunan-nasai", "abu-dawood", "tirmidhi", "ibn-majah", "mishkat-al-masabih"] {
            let row = app.descendants(matching: .any)["settings.offline.\(slug).row"]
            var found = row.waitForExistence(timeout: 3)
            for _ in 0 ..< 10 where !found {
                app.swipeUp()
                found = row.waitForExistence(timeout: 2)
            }
            XCTAssertTrue(found, "missing offline row for \(slug)")
        }
        takeScreenshot(named: "o2-offline-rows")

        let bukhariRow = app.descendants(matching: .any)["settings.offline.bukhari.row"]
        var topFound = bukhariRow.waitForExistence(timeout: 3)
        for _ in 0 ..< 12 where !topFound {
            app.swipeDown()
            topFound = bukhariRow.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(topFound, "lost the Bukhari row scrolling back up")

        let deleteButton = app.buttons["settings.offline.bukhari.delete"]
        if deleteButton.waitForExistence(timeout: 5) {
            takeScreenshot(named: "o2-offline-already-installed")
            return
        }
        let downloadButton = app.buttons["settings.offline.bukhari.download"]
        XCTAssertTrue(downloadButton.waitForExistence(timeout: timeout))
        downloadButton.tap()
        XCTAssertTrue(
            deleteButton.waitForExistence(timeout: 180),
            "Bukhari download never activated on the simulator"
        )
        takeScreenshot(named: "o2-offline-installed")
    }

    private func takeScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
