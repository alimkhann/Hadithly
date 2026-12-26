import XCTest

extension XCUIApplication {
    func enterSettingsFromProfile(file: StaticString = #filePath, line: UInt = #line) {
        if buttons["settings.row.appLanguage"].exists { return }
        let row = buttons["profile.settings"]
        for _ in 0..<6 where !row.isHittable { swipeUp() }
        XCTAssertTrue(row.isHittable, file: file, line: line)
        row.tap()
        XCTAssertTrue(buttons["settings.row.appLanguage"].waitForExistence(timeout: 5), file: file, line: line)
    }

    func closeProfileHub(file: StaticString = #filePath, line: UInt = #line) {
        let close = buttons["profile.close"]
        for _ in 0..<5 where !close.isHittable {
            let back = navigationBars.buttons.firstMatch
            if back.isHittable { back.tap() }
        }
        XCTAssertTrue(close.isHittable, file: file, line: line)
        close.tap()
        XCTAssertTrue(buttons["today.settings"].waitForExistence(timeout: 5), file: file, line: line)
    }
}

/// S1 gate: signed-out Settings shows every row, each row opens a finished
/// destination (no dead placeholders), and the admin queue stays out of the
/// consumer app. One pass walks all ten signed-out destinations.
final class SettingsS1UITests: XCTestCase {
    private let timeout: TimeInterval = 10

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testTodayProfileOpensAppearanceAndSeparateSettings() {
        let app = XCUIApplication()
        app.launchArguments += ["-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        app.launch()
        let todayProfile = app.buttons["today.settings"]
        XCTAssertTrue(todayProfile.waitForExistence(timeout: timeout))
        XCTAssertFalse(app.tabBars.buttons["Settings"].exists)
        todayProfile.tap()
        let appearance = app.buttons["settings.row.appearance"]
        scrollUntilHittable(appearance, in: app)
        appearance.tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings.appearance.target"].waitForExistence(timeout: timeout))
        app.navigationBars.buttons.firstMatch.tap()
        app.enterSettingsFromProfile()
        let settings = app.buttons["settings.row.appLanguage"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        XCTAssertFalse(appearance.exists, "Appearance already has its own route in Profile")
        for (id, target) in [
            ("settings.row.appLanguage", "settings.uiLanguage.search"),
            ("settings.row.hadithTranslation", "settings.language.search"),
        ] {
            let row = app.buttons[id]
            scrollUntilHittable(row, in: app)
            row.tap()
            XCTAssertTrue(app.descendants(matching: .any)[target].waitForExistence(timeout: timeout))
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        }
        app.closeProfileHub()
        XCTAssertTrue(todayProfile.isHittable)
    }

    func testSimulatedPlusManagementIsPreviewOnly() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-NativeFinishingFixture", "-IsolatedReaderFixture", "-NoLiveInjection",
            "-debug.simulatedPlan", "pro",
        ]
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "FINISH_SCREEN": "settings-auth",
            "FINISH_THEME": "dark", "FINISH_LOCALE": "en",
        ]
        app.launch()
        let avatar = app.buttons["today.settings"]
        XCTAssertTrue(avatar.waitForExistence(timeout: timeout))
        avatar.tap()
        app.enterSettingsFromProfile()
        let subscription = app.buttons["settings.row.subscription"]
        scrollUntilHittable(subscription, in: app)
        subscription.tap()
        let preview = app.descendants(matching: .any)["settings.subscription.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: timeout))
        let manage = app.buttons["settings.subscription.manage"]
        let restore = app.buttons["settings.subscription.restore"]
        XCTAssertTrue(manage.waitForExistence(timeout: timeout))
        XCTAssertTrue(restore.exists)
        XCTAssertFalse(manage.isEnabled)
        XCTAssertFalse(restore.isEnabled)
        XCTAssertFalse(app.descendants(matching: .any)["settings.subscription.active"].exists)
        app.terminate()
    }

    func testSignedOutSettingsNavigatesEveryDestination() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        app.launch()
        let avatar = app.buttons["today.settings"]
        XCTAssertTrue(avatar.waitForExistence(timeout: timeout))
        avatar.tap()
        XCTAssertTrue(app.buttons["settings.signin"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["settings.row.profile"].exists)
        let plus = app.buttons["profile.hadithlyPlus"]
        scrollUntilHittable(plus, in: app)
        plus.tap()
        XCTAssertTrue(app.buttons["signin.close"].waitForExistence(timeout: timeout))
        app.buttons["signin.close"].tap()
        app.enterSettingsFromProfile()
        let rows = [
            ("settings.row.appLanguage", "settings.uiLanguage.en"),
            ("settings.row.hadithTranslation", "settings.language.en"),
            ("settings.row.readingAndType", "settings.visibility.arabic"),
            ("settings.row.offlineStorage", "settings.offline.learnMore"),
            ("settings.row.notifications", "settings.notifications.signedOut"),
            ("settings.row.accessibility", "Accessibility"),
            ("settings.row.privacyAndData", "settings.privacy.exportDetails"),
            ("settings.row.helpAndSupport", "settings.help.email"),
            ("settings.row.aboutAndLegal", "Privacy Policy"),
        ]
        for (row, probe) in rows {
            let rowButton = app.buttons[row]
            scrollUntilHittable(rowButton, in: app)
            XCTAssertTrue(rowButton.isHittable, "missing row \(row)")
            rowButton.tap()
            let destinationProbe = app.descendants(matching: .any)[probe]
            XCTAssertTrue(destinationProbe.waitForExistence(timeout: timeout), row)
            if row == "settings.row.appLanguage" {
                // The simulator may retain an earlier locale test's app-level
                // preference; AppleLanguages alone does not override it.
                scrollUntilHittable(destinationProbe, in: app)
                destinationProbe.tap()
                XCTAssertTrue(app.staticTexts["settings.scrollTitle"].waitForExistence(timeout: timeout))
            }
            if row == "settings.row.privacyAndData" {
                XCTAssertFalse(app.buttons["settings.deleteAccount"].exists)
            }
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["settings.row.appLanguage"].waitForExistence(timeout: timeout))
        }
        XCTAssertFalse(app.buttons["settings.translationReview"].exists)
        XCTAssertFalse(app.buttons["settings.deleteAccount"].exists)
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
            let profile = app.buttons["settings.row.profile"]
            XCTAssertTrue(profile.waitForExistence(timeout: 25))
            XCTAssertEqual(profile.value as? String, email)
            profile.tap()
            let nameField = app.textFields["settings.profile.nameField"]
            XCTAssertTrue(nameField.waitForExistence(timeout: 10))
            nameField.typeText("\n")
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
            let profile = app.buttons["settings.row.profile"]
            XCTAssertTrue(profile.waitForExistence(timeout: 25))
            XCTAssertEqual(profile.value as? String, email)
            profile.tap()
            let nameField = app.textFields["settings.profile.nameField"]
            XCTAssertTrue(nameField.waitForExistence(timeout: 10))
            nameField.typeText("\n")
        }

        func cancelDeletion() {
            let delete = app.buttons["settings.deleteAccount"]
            for _ in 0..<8 where !delete.isHittable { app.swipeUp() }
            XCTAssertTrue(delete.isHittable)
            delete.tap()
            let confirm = app.buttons["settings.confirmDeletion"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            app.buttons["settings.cancelDeletion"].tap()
            XCTAssertTrue(delete.waitForExistence(timeout: 5))
            XCTAssertFalse(confirm.exists)
        }

        func signOut() {
            let profile = app.buttons["settings.row.profile"]
            XCTAssertTrue(profile.waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["settings.signout"].exists)
            profile.tap()
            let nameField = app.textFields["settings.profile.nameField"]
            XCTAssertTrue(nameField.waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["settings.profile.saveUsername"].exists)
            nameField.typeText("\n")
            app.enterSettingsFromProfile()
            XCTAssertFalse(app.buttons["settings.deleteAccount"].exists)
            let privacy = app.buttons["settings.row.privacyAndData"]
            for _ in 0..<8 where !privacy.isHittable { app.swipeUp() }
            XCTAssertTrue(privacy.isHittable)
            privacy.tap()
            cancelDeletion()
            XCTAssertTrue(app.buttons["settings.export"].exists)
            app.navigationBars.buttons.firstMatch.tap()
            let button = app.buttons["settings.signout"]
            for _ in 0..<8 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable)
            XCTAssertFalse(app.buttons["settings.deleteAccount"].exists)
            button.tap()
            let confirm = app.buttons["settings.confirmSignOut"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            confirm.tap()
            app.navigationBars.buttons.firstMatch.tap()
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
