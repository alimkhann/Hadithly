import XCTest

final class FawazPreviewUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testImportBrowseReopenRemoveAndReimportSyntheticFile() {
        let app = XCUIApplication()
        app.launch()
        waitFor(app.buttons["fawaz.import"])
        importFixture(in: app)
        let collection = app.buttons["fawaz.collection.example"]
        waitFor(collection)
        app.buttons["fawaz.manage"].tap()
        app.buttons["Import from Files"].firstMatch.tap()
        let brokenFile = app.buttons["fawaz.file.Broken.fawazpreview"]
        waitFor(brokenFile)
        brokenFile.tap()
        waitFor(app.descendants(matching: .any)["fawaz.import.error"].firstMatch)
        app.buttons["Cancel"].tap()
        waitFor(collection)
        app.terminate()
        app.launch()
        waitFor(collection)
        collection.tap()

        let translation = app.buttons["fawaz.translation.edition"]
        waitFor(translation)
        translation.tap()
        app.buttons["Russian"].tap()
        app.buttons["fawaz.read"].tap()
        expectNumber("1", in: app)
        waitFor(app.staticTexts["reader.arabic"])
        waitFor(app.staticTexts["fawaz.translation.text"])
        capture("Synthetic Arabic and Russian")

        app.buttons["fawaz.contents"].tap()
        let book = app.buttons["fawaz.book.1"]
        waitFor(book)
        book.tap()
        let entry = app.buttons["fawaz.jump.1.25"]
        waitFor(entry)
        entry.tap()
        expectNumber("1.25", in: app)
        waitFor(app.staticTexts["fawaz.translation.missing"])
        capture("Synthetic missing translation")
        app.buttons["fawaz.next"].tap()
        expectNumber("3", in: app)
        waitFor(app.staticTexts["fawaz.arabic.missing"])
        waitFor(app.staticTexts["fawaz.translation.text"])
        waitFor(app.staticTexts["Arabic source number in this edition: 17"])
        XCTAssertFalse(app.buttons["fawaz.next"].isEnabled)

        goBack(in: app, from: "Example collection")
        goBack(in: app, from: "Example collection")
        remove(in: app)
        app.terminate()
        app.launch()
        waitFor(app.buttons["fawaz.import"])
        XCTAssertFalse(collection.exists)
        importFixture(in: app)
        waitFor(collection)
        remove(in: app)
    }

    private func importFixture(in app: XCUIApplication) {
        app.buttons["fawaz.import"].tap()
        let file = app.buttons["fawaz.file.Synthetic.fawazpreview"]
        waitFor(file)
        file.tap()
    }

    private func remove(in app: XCUIApplication) {
        app.buttons["fawaz.manage"].tap()
        app.buttons["Remove imported copy"].firstMatch.tap()
        let confirmation = app.sheets.buttons["Remove imported copy"].firstMatch
        waitFor(confirmation)
        confirmation.tap()
        waitFor(app.buttons["fawaz.import"])
    }

    private func expectNumber(_ number: String, in app: XCUIApplication) {
        let heading = app.staticTexts["fawaz.number"]
        waitFor(heading)
        XCTAssertEqual(heading.label, "Fawaz #\(number)")
    }

    private func goBack(in app: XCUIApplication, from title: String) {
        app.navigationBars[title].buttons.firstMatch.tap()
    }

    private func waitFor(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), file: file, line: line)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
