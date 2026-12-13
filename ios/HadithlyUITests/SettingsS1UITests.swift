import XCTest

/// S1 gate: signed-out Settings shows every row, each row opens a finished
/// destination (no dead placeholders), and the admin queue stays out of the
/// consumer app. One pass walks all ten signed-out destinations.
final class SettingsS1UITests: XCTestCase {
    private let timeout: TimeInterval = 10

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testTodaySettingsOpensRowsDirectlyAndBackPopsOneScreen() {
        let app = XCUIApplication()
        app.launchArguments += ["-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        app.launch()

        let todayProfile = app.buttons["today.settings"]
        XCTAssertTrue(todayProfile.waitForExistence(timeout: timeout))
        XCTAssertFalse(app.tabBars.buttons["Settings"].exists)
        todayProfile.tap()

        let settings = app.navigationBars["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        let rows = [
            ("settings.row.appearance", "settings.appearance.target"),
            ("settings.row.appLanguage", "settings.uiLanguage.search"),
            ("settings.row.hadithTranslation", "settings.language.search"),
        ]
        for (id, target) in rows {
            let row = app.buttons[id]
            XCTAssertTrue(row.waitForExistence(timeout: timeout), id)
            scrollUntilHittable(row, in: app)
            row.tap()

            let destination = app.descendants(matching: .any)[target].firstMatch
            XCTAssertTrue(destination.waitForExistence(timeout: timeout), id)
            XCTAssertTrue(destination.isHittable, id)
            XCTAssertFalse(settings.isHittable, id)

            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(settings.waitForExistence(timeout: timeout), id)
            XCTAssertTrue(row.isHittable, id)
        }

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(todayProfile.waitForExistence(timeout: timeout))
        XCTAssertTrue(todayProfile.isHittable)
    }

    func testSignedOutSettingsNavigatesEveryDestination() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        app.launch()

        let tabs = app.buttons["today.settings"]
        XCTAssertTrue(tabs.waitForExistence(timeout: timeout))
        takeScreenshot(named: "s1-today-after")
        tabs.tap()

        // Guest card offers sign-in; profile stays a signed-in destination.
        XCTAssertTrue(app.buttons["settings.signin"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["settings.row.profile"].exists)

        let rows: [(row: String, probe: String)] = [
            ("settings.row.appearance", "settings.appearance.target"),
            ("settings.row.appLanguage", "settings.uiLanguage.en"),
            ("settings.row.hadithTranslation", "settings.language.en"),
            ("settings.row.readingAndType", "settings.visibility.arabic"),
            ("settings.row.offlineStorage", "settings.offline.learnMore"),
            ("settings.row.notifications", "settings.notifications.signedOut"),
            ("settings.row.subscription", "settings.subscription.signedOut"),
            ("settings.row.privacyAndData", "settings.deletionInfo"),
            ("settings.row.helpAndSupport", "settings.help.contact"),
            ("settings.row.aboutAndLegal", "Privacy Policy"),
        ]

        for (row, probe) in rows {
            // List rows virtualize: scroll until the row enters the hierarchy.
            var rowButton = app.buttons[row]
            var found = rowButton.waitForExistence(timeout: 2)
            for _ in 0..<10 where !found {
                app.swipeUp()
                found = rowButton.waitForExistence(timeout: 2)
            }
            XCTAssertTrue(found, "missing row \(row)")
            rowButton = app.buttons[row]
            scrollUntilHittable(rowButton, in: app)
            rowButton.tap()
            XCTAssertTrue(
                app.descendants(matching: .any)[probe].waitForExistence(timeout: timeout),
                "row \(row) opened no finished content (\(probe))"
            )
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(
                app.buttons[row].waitForExistence(timeout: timeout),
                "back from \(row) did not return to Settings"
            )
        }

        // The admin queue must not ship in consumer Settings.
        XCTAssertFalse(app.buttons["settings.translationReview"].exists)
        takeScreenshot(named: "s1-settings-after")
    }

    private func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 {
            if element.isHittable { return }
            app.swipeUp()
        }
    }

    private func takeScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

final class ClerkDevelopmentAcceptanceUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testDevelopmentClerkOrdinaryAccountSwitchABA() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["HADITHLY_QA_CLERK_ISOLATED"] == "1" else {
            throw XCTSkip("Requires isolated native Development Clerk acceptance")
        }
        let a = try XCTUnwrap(env["HADITHLY_QA_EMAIL_A"])
        let b = try XCTUnwrap(env["HADITHLY_QA_EMAIL_B"])
        let passwordA = try XCTUnwrap(env["HADITHLY_QA_PASSWORD_A"])
        let passwordB = try XCTUnwrap(env["HADITHLY_QA_PASSWORD_B"])
        let reserved = a.contains("+clerk_test@") && b.contains("+clerk_test@")
        guard a != b && reserved && !passwordA.isEmpty && !passwordB.isEmpty else {
            XCTFail("Only distinct reserved Development Clerk test accounts are allowed")
            return
        }

        let app = XCUIApplication()
        app.launchArguments += [
            "-onboarding.completed", "YES", "-AppleLanguages", "(en)", "-ClerkDevelopmentPasswordAcceptance",
        ]
        app.launch()
        let settings = app.buttons["today.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 30))
        settings.tap()

        func signIn(email: String, password: String) {
            let signIn = app.buttons["settings.signin"]
            XCTAssertTrue(signIn.waitForExistence(timeout: 20))
            signIn.tap()
            let method = app.buttons["signin.email"]
            XCTAssertTrue(method.waitForExistence(timeout: 10))
            method.tap()
            let field = app.textFields["signin.identifier.field"]
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.tap()
            field.typeText(email)
            let secret = app.secureTextFields["signin.password.field"]
            secret.tap()
            secret.typeText(password)
            app.buttons["signin.password.submit"].tap()
            XCTAssertTrue(app.staticTexts[email].waitForExistence(timeout: 25))
        }

        func signUp(email: String, password: String) {
            app.buttons["settings.signin"].tap()
            let create = app.buttons["signin.createAccount"]
            XCTAssertTrue(create.waitForExistence(timeout: 10))
            create.tap()
            let field = app.textFields["signup.email.field"]
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.tap()
            field.typeText(email)
            for id in ["signup.password.field", "signup.confirmPassword.field"] {
                let secret = app.secureTextFields[id]
                secret.tap()
                secret.typeText(password)
            }
            let submit = app.buttons["signup.submit"]
            if !submit.isHittable { app.swipeUp() }
            submit.tap()
            let code = app.textFields["signin.code.field"]
            XCTAssertTrue(code.waitForExistence(timeout: 25), "Reserved test mode must offer code verification")
            code.tap()
            code.typeText("424242")
            app.buttons["signin.code.verify"].tap()
            XCTAssertTrue(app.staticTexts[email].waitForExistence(timeout: 25))
        }

        func signOut() {
            let profile = app.buttons["settings.row.profile"]
            XCTAssertTrue(profile.waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["settings.signout"].exists)
            profile.tap()
            XCTAssertTrue(app.buttons["settings.profile.saveName"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["settings.profile.saveUsername"].exists)
            let button = app.buttons["settings.signout"]
            for _ in 0..<8 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable)
            XCTAssertTrue(app.buttons["settings.deleteAccount"].exists)
            button.tap()
            let guest = app.buttons["settings.signin"]
            for _ in 0..<8 where !guest.isHittable { app.swipeDown() }
            XCTAssertTrue(guest.waitForExistence(timeout: 20))
        }

        XCTAssertTrue(
            app.buttons["settings.signin"].waitForExistence(timeout: 10),
            "Refusing to sign out an existing session")
        if env["HADITHLY_QA_CREATE_RESERVED_IDENTITIES"] == "1" {
            XCTAssertTrue(a.hasSuffix("+clerk_test@example.com") && b.hasSuffix("+clerk_test@example.com"))
            signUp(email: a, password: passwordA)
            signOut()
            signUp(email: b, password: passwordB)
        } else {
            signIn(email: a, password: passwordA)
            signOut()
            signIn(email: b, password: passwordB)
        }
        XCTAssertFalse(app.staticTexts[a].exists)
        signOut()
        signIn(email: a, password: passwordA)
        XCTAssertFalse(app.staticTexts[b].exists)
        signOut()
    }
}
