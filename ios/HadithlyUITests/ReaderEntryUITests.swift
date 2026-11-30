import XCTest

final class ReaderEntryUITests: XCTestCase {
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
}
