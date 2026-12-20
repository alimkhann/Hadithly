import XCTest

final class FawazPreviewUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testPrivateCatalogInHadithlyLibraryAndReader() {
        let app = XCUIApplication()
        app.launch()
        waitFor(app.tabBars.buttons["Library"])
        waitFor(app.tabBars.buttons["Home"])
        waitFor(app.tabBars.buttons["Saved"])
        importFixture(in: app)
        let collection = app.buttons["library.collection.fawaz-example"]
        waitFor(collection)
        capture("Hadithly Library with the synthetic Fawaz collection")

        openSettings(in: app)
        XCTAssertFalse(app.buttons["settings.signin"].exists)
        let importButton = app.buttons["fawaz.import"]
        reveal(importButton, in: app)
        importButton.tap()
        let brokenFile = app.buttons["fawaz.file.Broken.fawazpreview"]
        waitFor(brokenFile)
        brokenFile.tap()
        waitFor(app.descendants(matching: .any)["fawaz.import.error"].firstMatch)
        app.buttons["Cancel"].tap()

        app.terminate()
        app.launch()
        waitFor(collection)
        collection.tap()
        waitFor(app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Fawaz #1,")).firstMatch)
        waitFor(app.staticTexts["reader.arabic"].firstMatch)
        setRussian(in: app)
        waitFor(app.staticTexts["reader.translation"].firstMatch)
        capture("Hadithly Reader with synthetic Arabic and Russian")
        app.buttons["reader.hadithLabel"].firstMatch.tap()
        waitFor(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Example translator")).firstMatch)
        app.buttons["Done"].tap()

        let nextBook = app.buttons["reader.nextPage"].firstMatch
        reveal(nextBook, in: app)
        XCTAssertTrue(nextBook.label.contains("Book 0"))
        nextBook.tap()
        waitFor(app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Fawaz #1.25,")).firstMatch)
        let previousBook = app.buttons["reader.previousPage"].firstMatch
        reveal(previousBook, in: app)
        previousBook.tap()
        waitFor(app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Fawaz #1,")).firstMatch)

        tryJump("1.25", in: app)
        waitFor(app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Fawaz #1.25")).firstMatch)
        waitFor(app.staticTexts["fawaz.translation.missing"].firstMatch)
        waitFor(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Arabic source number 16")).firstMatch)
        capture("Hadithly Reader with a missing translation")
        tryJump("3", in: app)
        waitFor(app.staticTexts["fawaz.arabic.missing"].firstMatch)
        waitFor(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Arabic source number 17")).firstMatch)

        revealChrome(in: app)
        app.buttons["reader.close"].tap()
        waitFor(collection)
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
        let importButton = app.buttons["fawaz.import"]
        waitFor(importButton)
        importButton.tap()
        let file = app.buttons["fawaz.file.Synthetic.fawazpreview"]
        waitFor(file)
        file.tap()
    }

    private func openSettings(in app: XCUIApplication) {
        app.tabBars.buttons["Home"].tap()
        let settings = app.buttons["today.settings"]
        waitFor(settings)
        settings.tap()
    }

    private func remove(in app: XCUIApplication) {
        openSettings(in: app)
        let remove = app.buttons["fawaz.remove"]
        reveal(remove, in: app)
        remove.tap()
        let confirmation = app.sheets.buttons["Remove imported copy"].firstMatch
        waitFor(confirmation)
        confirmation.tap()
        app.tabBars.buttons["Library"].tap()
        waitFor(app.buttons["fawaz.import"])
    }

    private func setRussian(in app: XCUIApplication) {
        openMenu(in: app)
        XCTAssertFalse(app.buttons["reader.menu.saved"].exists)
        XCTAssertFalse(app.buttons["reader.menu.bookmark"].exists)
        app.buttons["reader.menu.settings"].tap()
        let translation = app.buttons["reader.settings.translation"]
        reveal(translation, in: app)
        translation.tap()
        let languagePicker = app.buttons["reader.translationLanguages"]
        reveal(languagePicker, in: app)
        languagePicker.tap()
        let russian = app.buttons["reader.language.ru"]
        reveal(russian, in: app)
        russian.tap()
        app.buttons["reader.settings.close"].tap()
    }

    private func tryJump(_ number: String, in app: XCUIApplication) {
        openMenu(in: app)
        app.buttons["reader.menu.contents"].tap()
        let field = app.textFields["reader.contents.jump"]
        waitFor(field)
        field.tap()
        field.typeText(number)
        app.buttons["reader.contents.jumpGo"].tap()
        XCTAssertTrue(app.staticTexts["reader.contents.title"].waitForNonExistence(timeout: 10))
    }

    private func revealChrome(in app: XCUIApplication) {
        let button = app.buttons["reader.menu"]
        for y in [0.72, 0.62, 0.80] where !button.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)).tap()
            if button.waitForExistence(timeout: 1) { break }
        }
        waitFor(button)
    }

    private func openMenu(in app: XCUIApplication) {
        revealChrome(in: app)
        app.buttons["reader.menu"].tap()
        waitFor(app.buttons["reader.menu.contents"])
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }

    private func waitFor(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 20), file: file, line: line)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
