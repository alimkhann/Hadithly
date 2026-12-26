import XCTest

final class DevelopmentContentUITests: XCTestCase {
    private let slug = "hadeethenc-pilot"

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HAD45_CONTENT_PILOT"] == "1",
            "Requires the isolated HAD-45 manifest and origin")
    }

    func testColdReader() {
        let app = openReader()
        let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 18))
        XCTAssertFalse(arabic.label.isEmpty)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.terminate()
    }

    func testUnifiedReaderComparesExactEnglishAndRussianHadeethEncTexts() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD91_HEC_COMPARISON"] == "1")
        let app = openReader(collection: "hadeethenc-pilot", seedEnglish: true)
        defer { app.terminate() }
        // The sealed source opens directly at #1751 (first row, volume/shard zero).
        let anchor = app.buttons.matching(identifier: "reader.hadithLabel")
            .matching(NSPredicate(format: "label CONTAINS %@", "1751")).firstMatch
        XCTAssertTrue(anchor.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["reader.publishedText"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(anchor.label.contains(" / "))
        XCTAssertFalse(app.buttons["Compare translation"].exists)
        capture("hec-1751-english-reader", in: app)
        let readingAssessment = anchor.label
        XCTAssertTrue(readingAssessment.contains("HadeethEnc.com:"))
        anchor.tap()
        let assessment = app.descendants(matching: .any)["reader.sourceSheet.grade.0"]
        XCTAssertTrue(assessment.waitForExistence(timeout: 5))
        XCTAssertTrue(assessment.label.contains("HadeethEnc.com"))
        XCTAssertTrue(assessment.label.contains("صحيح"))
        let english = app.staticTexts.matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "reader.publisherEdition", "HadeethEnc.com")
        ).firstMatch
        XCTAssertTrue(english.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["reader.sourceSheet.reference"].label.hasSuffix(" · 1751"))
        capture("hec-1751-english-details", in: app)
        app.buttons["Done"].tap()
        XCTAssertTrue(anchor.waitForExistence(timeout: 15))
        anchor.press(forDuration: 0.8)
        let compare = app.buttons["reader.compareTranslation"]
        XCTAssertTrue(compare.waitForExistence(timeout: 10))
        compare.tap()
        let russian = app.buttons.matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@ OR (label CONTAINS %@ AND label CONTAINS %@)",
                "reader.comparison.ru.", "Русский", "HadeethEnc.com"
            )
        ).firstMatch
        XCTAssertTrue(russian.waitForExistence(timeout: 10))
        russian.tap()
        let publisher = app.staticTexts.matching(identifier: "reader.comparisonPublisher")
            .matching(
                NSPredicate(
                    format: "label CONTAINS %@ AND label CONTAINS %@ AND label ENDSWITH %@", "RU", "HadeethEnc.com",
                    "1751")
            ).firstMatch
        XCTAssertTrue(publisher.waitForExistence(timeout: 15))
        XCTAssertTrue(publisher.label.contains("Привели Аль-Бухари и Муслим"))
        let text = app.staticTexts.matching(identifier: "reader.comparisonText").firstMatch
        XCTAssertNotNil(text.label.range(of: "[А-Яа-я]", options: .regularExpression))
        reveal(text, in: app)
        capture("hec-1751-russian-comparison", in: app)
        let close = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Compare translation")).firstMatch
        for _ in 0..<8 where !close.isHittable { app.swipeDown() }
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(text.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["reader.publishedText"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(anchor.label, readingAssessment)
    }

    func testUnifiedReaderKeepsHadeethEncPositionAcrossCJKAndRTLSelectionsAtLargeText() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD91_HEC_SCRIPTS"] == "1")
        let app = openReader(collection: "hadeethenc-pilot", seedEnglish: true, accessibilityText: true)
        defer { app.terminate() }
        jump(in: app, to: "3061")
        let variants = [
            ("ja", "v1.8.0", #"[ぁ-んァ-ン]"#),
            ("ur", "v1.36.0", #"[\p{Arabic}]"#),
            ("zh", "v1.16.0", #"[\p{Han}]"#),
        ]
        for (locale, version, script) in variants {
            let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
            for _ in 0..<8 where !arabic.isHittable { app.swipeDown() }
            openReaderMenu(in: app)
            app.buttons["reader.menu.settings"].tap()
            let settings = app.buttons["reader.settings.translation"]
            reveal(settings, in: app)
            settings.tap()
            let languageMenu = app.buttons["reader.translationLanguages"]
            reveal(languageMenu, in: app)
            languageMenu.tap()
            let language = app.buttons["reader.language.\(locale)"]
            reveal(language, in: app)
            language.tap()
            app.buttons["reader.settings.close"].tap()
            let credit = translationCredit(in: app, number: "3061", edition: version)
            XCTAssertTrue(credit.label.contains("HadeethEnc.com"), locale)
            app.buttons["Done"].tap()
            let translated = app.staticTexts.matching(identifier: "reader.publishedText").firstMatch
            XCTAssertNotNil(translated.label.range(of: script, options: .regularExpression), locale)
        }
        let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        for _ in 0..<8 where !arabic.isHittable { app.swipeDown() }
        jump(in: app, to: "2936")
        let missing = app.staticTexts["This edition does not translate this passage."]
        XCTAssertTrue(missing.waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts.matching(identifier: "reader.publishedText").firstMatch.exists)
    }

    func testPinnedHadeethEncContentsFindsAnExactPublisherReference() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD66_HEC_PUBLISHER_REFERENCE"] == "1")
        continueAfterFailure = false
        let app = openReader(collection: "hadeethenc-pilot", seedEnglish: true)
        defer { app.terminate() }
        openReaderMenu(in: app)
        app.buttons["reader.menu.contents"].tap()
        let field = app.textFields["reader.contents.jump"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let go = app.buttons["reader.contents.jumpGo"]
        let error = app.staticTexts["This number has no reviewed link. Choose a section in Contents."]
        field.tap()
        field.typeText("category-88:4303")
        go.tap()
        XCTAssertTrue(error.waitForExistence(timeout: 20))
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "category-88:4303".count) + "2")
        go.tap()
        XCTAssertTrue(error.waitForExistence(timeout: 20))
        field.tap()
        field.typeText(XCUIKeyboardKey.delete.rawValue + "4303")
        go.tap()
        let contents = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [contents], timeout: 20), .completed)
        let reference = app.buttons.matching(identifier: "reader.hadithLabel")
            .matching(NSPredicate(format: "label CONTAINS %@", "4303")).firstMatch
        XCTAssertTrue(reference.waitForExistence(timeout: 20))
    }

    func testSubmittedMeaningOpensSamtSecondVolume() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD70_MALIK"] == "1")
        let app = openPilotReader(collection: "samt-muwatta-malik")
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.waitForExistence(timeout: 20))
        openReaderMenu(in: app)
        app.buttons["reader.menu.search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["By meaning"].waitForExistence(timeout: 6))
        let hit = app.buttons["reader.search.meaning"]
        field.tap()
        field.typeText("man using his shoe to give a thirsty dog water")
        XCTAssertFalse(hit.waitForExistence(timeout: 2))
        field.typeText("\n")
        XCTAssertTrue(hit.waitForExistence(timeout: 15))
        XCTAssertTrue(hit.label.contains("ec38dd9f-2aa9-5903-8936-7739ddb3d422"))
        XCTAssertTrue(hit.label.contains("open-hadith-data by samt-qa"))
        if ProcessInfo.processInfo.environment["HAD72_TOPICS"] == "1" {
            XCTAssertFalse(hit.label.contains("AI topics"))
        }
        capture("samt-result", in: app)
        hit.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        let passage = app.staticTexts.matching(identifier: "reader.arabic")
            .matching(NSPredicate(format: "label CONTAINS %@", "فملأ خفه")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 20))
        capture("samt-open", in: app)
    }

    func testTopicOpensNawawi() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD72_TOPICS"] == "1")
        let app = openPilotReader(collection: "fawaz-ara-nawawi")
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.waitForExistence(timeout: 20))
        openReaderMenu(in: app)
        app.buttons["reader.menu.search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Anger")
        let hit = app.buttons["reader.search.result.0"]
        XCTAssertTrue(hit.waitForExistence(timeout: 15))
        XCTAssertTrue(hit.label.contains("AI topics · Anger"))
        XCTAssertFalse(app.buttons["reader.search.meaning"].exists)
        capture("topic-result", in: app)
        hit.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        let passage = app.buttons.matching(identifier: "reader.hadithLabel")
            .matching(NSPredicate(format: "label CONTAINS %@", " · 16,")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 15))
        passage.tap()
        let topics = app.staticTexts["reader.sourceSheet.topics"]
        XCTAssertTrue(topics.waitForExistence(timeout: 5))
        XCTAssertEqual(topics.label, "AI topics · Anger")
        capture("topic-source", in: app)
    }

    func testSubmittedMeaningOpensNawawi() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD70_MEANING"] == "1")
        let app = openPilotReader(collection: "fawaz-ara-nawawi")
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.waitForExistence(timeout: 20))
        openReaderMenu(in: app)
        app.buttons["reader.menu.search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["By meaning"].waitForExistence(timeout: 6))
        let hit = app.buttons["reader.search.meaning"]
        field.tap()
        let text = "what advice about anger did the Prophet keep giving?"
        field.typeText(text + "\n")
        field.buttons.firstMatch.tap()
        XCTAssertFalse(hit.waitForExistence(timeout: 2))
        field.tap()
        field.typeText(text)
        XCTAssertFalse(hit.waitForExistence(timeout: 2))
        field.typeText("\n")
        XCTAssertTrue(hit.waitForExistence(timeout: 15))
        XCTAssertTrue(hit.label.contains("16"))
        XCTAssertTrue(hit.label.contains("Fawaz Hadith API"))
        if ProcessInfo.processInfo.environment["HAD72_TOPICS"] == "1" {
            XCTAssertTrue(hit.label.contains("AI topics · Anger"))
        }
        capture("meaning-result", in: app)
        hit.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        let passage = app.buttons.matching(identifier: "reader.hadithLabel")
            .matching(NSPredicate(format: "label CONTAINS %@", " · 16,")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 15))
        capture("meaning-open", in: app)
    }

    func testPinnedBukhariOnlineSearchOpensReaderBeforeInstall() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD64_HOSTED_SEARCH_URL"] != nil)
        let app = launch(seedEnglish: true)
        defer { app.terminate() }
        app.buttons["today.settings"].tap()
        app.enterSettingsFromProfile()
        let storage = app.buttons["settings.row.offlineStorage"]
        reveal(storage, in: app)
        storage.tap()
        let collection = app.descendants(matching: .any)["settings.offline.bukhari.row"].firstMatch
        let download = collection.buttons["settings.offline.bukhari.download"]
        XCTAssertTrue(download.waitForExistence(timeout: 15))
        XCTAssertEqual(download.label, "Download Arabic")
        if app.buttons["profile.close"].exists || app.tabBars.buttons["Library"].isHittable == false {
            app.closeProfileHub()
        }
        app.tabBars.buttons["Library"].tap()
        let row = app.buttons["library.collection.bukhari"]
        reveal(row, in: app)
        row.tap()
        let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 15))
        let passage = app.buttons.matching(identifier: "reader.hadithLabel")
            .matching(NSPredicate(format: "label CONTAINS %@", "6857")).firstMatch
        XCTAssertFalse(passage.exists)
        openReaderMenu(in: app)
        app.buttons["reader.menu.search"].tap()
        XCTAssertTrue(app.staticTexts["Online"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Offline"].exists)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("6857")
        let result = app.buttons["reader.search.result.0"]
        XCTAssertTrue(result.waitForExistence(timeout: 25))
        XCTAssertTrue(result.label.contains("6857"))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        result.tap()
        let searchClosed = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in !field.exists && !result.exists }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [searchClosed], timeout: 15), .completed)
        XCTAssertTrue(passage.waitForExistence(timeout: 20))
    }

    func testPinnedBukhariSearchOpensTheExactDownloadedPassage() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD64_REAL_BUKHARI"] == "1")
        let app = launch(seedEnglish: true)
        defer { app.terminate() }
        app.buttons["today.settings"].tap()
        app.enterSettingsFromProfile()
        let storage = app.buttons["settings.row.offlineStorage"]
        reveal(storage, in: app)
        storage.tap()
        let row = app.descendants(matching: .any)["settings.offline.bukhari.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        let download = row.buttons["settings.offline.bukhari.translation"]
        XCTAssertTrue(download.waitForExistence(timeout: 15))
        if download.label == "Download translation" {
            reveal(row, in: app)
            download.tap()
            let finished = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label == %@", "Update translation"), object: download)
            XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 75), .completed)
        }
        app.terminate()

        let disconnected = try closeOwnedContentOrigin()
        let reader = openReader(collection: "bukhari", seedEnglish: true)
        defer { reader.terminate() }
        if disconnected {
            assertExactBukhariOne(in: reader)
        }
        openReaderMenu(in: reader)
        reader.buttons["reader.menu.search"].tap()
        let field = reader.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("intentions")
        let result = reader.buttons["reader.search.result.0"]
        XCTAssertTrue(result.waitForExistence(timeout: 30))
        XCTAssertTrue(result.label.contains("1"))
        result.tap()
        assertExactBukhariOne(in: reader)
    }

    private func closeOwnedContentOrigin() throws -> Bool {
        guard let path = ProcessInfo.processInfo.environment["HAD91_OFFLINE_BARRIER"] else { return false }
        let denied = path + ".denied"
        XCTAssertFalse(FileManager.default.fileExists(atPath: denied))
        try Data("content installed, app terminated".utf8).write(
            to: URL(fileURLWithPath: path + ".ready"), options: .atomic)
        let originClosed = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in FileManager.default.fileExists(atPath: denied) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [originClosed], timeout: 30), .completed)
        return true
    }

    private func assertExactBukhariOne(in reader: XCUIApplication) {
        let text = reader.staticTexts.matching(identifier: "reader.publishedText")
            .matching(NSPredicate(format: "label CONTAINS[cd] %@", "intentions")).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 20))
        let source = translationCredit(in: reader, number: "1", edition: "sunnah-now-bukhari-en")
        XCTAssertFalse(source.label.contains("sunnah-now-bukhari-en"))
        reader.buttons["Done"].tap()
    }

    func testPinnedRowadKazakhReaderAndOfflineInstall() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD60_ROWAD_KAZAKH"] == "1")
        continueAfterFailure = false
        let app = launch()
        defer { app.terminate() }
        var checkedCredit = false
        defer {
            if !checkedCredit {
                let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                screen.name = "Rowad Kazakh Reader failure"
                screen.lifetime = .keepAlways
                add(screen)
            }
        }
        let collection = "fawaz-ara-nawawi"
        app.tabBars.buttons["Library"].tap()
        let libraryRow = app.buttons["library.collection.\(collection)"]
        XCTAssertTrue(libraryRow.waitForExistence(timeout: 15))
        reveal(libraryRow, in: app)
        libraryRow.tap()
        let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 20))
        openReaderMenu(in: app)
        let readerSettings = app.buttons["reader.menu.settings"]
        XCTAssertTrue(readerSettings.waitForExistence(timeout: 10))
        readerSettings.tap()
        let translation = app.buttons["reader.settings.translation"]
        reveal(translation, in: app)
        translation.tap()
        let languages = app.buttons["reader.translationLanguages"]
        reveal(languages, in: app)
        languages.tap()
        let kazakh = app.buttons["reader.language.kk"]
        reveal(kazakh, in: app)
        kazakh.tap()
        app.buttons["reader.settings.close"].tap()
        let credit = translationCredit(in: app, edition: "rowad-kk-2020-html.2020-10-19")
        XCTAssertTrue(credit.label.contains("Rowad Translation Center"))
        XCTAssertFalse(credit.label.contains("rowad-kk-2020-html"))
        app.buttons["Done"].tap()
        checkedCredit = true
        app.terminate()

        let settings = launch()
        defer { settings.terminate() }
        settings.buttons["today.settings"].tap()
        settings.enterSettingsFromProfile()
        let storage = settings.buttons["settings.row.offlineStorage"]
        reveal(storage, in: settings)
        storage.tap()
        let row = settings.descendants(matching: .any)["settings.offline.\(collection).row"].firstMatch
        reveal(row, in: settings)
        let download = row.buttons["settings.offline.\(collection).translation"]
        XCTAssertTrue(download.waitForExistence(timeout: 15))
        reveal(download, in: settings)
        XCTAssertEqual(download.label, "Download translation")
        download.tap()
        let finished = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Update translation"), object: download)
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 75), .completed)
        XCTAssertTrue(row.buttons["Remove"].exists)
    }

    func testPinnedVocalizedArabicReaderAndOfflineInstall() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD66_VOCALIZED_ARABIC"] == "1")
        continueAfterFailure = false
        let collection = "mhashim6-darimi"
        let app = openReader(collection: collection)
        defer { app.terminate() }
        let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 20))
        XCTAssertTrue(arabic.label.unicodeScalars.contains { (0x064B...0x0652).contains($0.value) })
        let number = app.buttons["reader.hadithLabel"].firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 15))
        number.tap()
        let edition = app.staticTexts["reader.arabicEdition"]
        XCTAssertTrue(edition.waitForExistence(timeout: 10))
        XCTAssertTrue(edition.label.contains("mhashim6 Open Hadith Data"))
        app.terminate()

        let settings = launch()
        defer { settings.terminate() }
        settings.buttons["today.settings"].tap()
        settings.enterSettingsFromProfile()
        let storage = settings.buttons["settings.row.offlineStorage"]
        reveal(storage, in: settings)
        storage.tap()
        let row = settings.descendants(matching: .any)["settings.offline.\(collection).row"].firstMatch
        reveal(row, in: settings)
        let download = row.buttons["settings.offline.\(collection).download"]
        XCTAssertTrue(download.waitForExistence(timeout: 12))
        reveal(download, in: settings)
        XCTAssertEqual(download.label, "Download Arabic")
        download.tap()
        XCTAssertTrue(row.buttons["Remove"].waitForExistence(timeout: 90))
    }

    func testRussianEditionAttribution() {
        let app = openReader()
        openReaderMenu(in: app)
        let settings = app.buttons["reader.menu.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let translation = app.buttons["reader.settings.translation"]
        reveal(translation, in: app)
        translation.tap()
        let languages = app.buttons["reader.translationLanguages"]
        reveal(languages, in: app)
        languages.tap()
        let russian = app.buttons["reader.language.ru"]
        reveal(russian, in: app)
        russian.tap()
        app.buttons["reader.settings.close"].tap()
        var edition = app.staticTexts.matching(identifier: "reader.publisherEdition").firstMatch
        if !edition.waitForExistence(timeout: 5) {
            let header = app.buttons.matching(identifier: "reader.hadithLabel").firstMatch
            XCTAssertTrue(header.waitForExistence(timeout: 5))
            header.tap()
            edition =
                app.staticTexts.matching(
                    NSPredicate(
                        format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "reader.publisherEdition",
                        "HadeethEnc.com"
                    )
                ).firstMatch
        }
        XCTAssertTrue(edition.waitForExistence(timeout: 10))
        reveal(edition, in: app)
        XCTAssertTrue(edition.label.contains("HadeethEnc.com"))
        app.terminate()
    }

    func testHostedReaderDisplaysApprovedSharedTranslation() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD43_V2_TRANSLATION"] == "1")
        let app = openReader(collection: "synthetic-catalog-fixture", seedEnglish: true)
        let original = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        XCTAssertTrue(original.waitForExistence(timeout: 20))
        let text = app.staticTexts["Synthetic shared translation for the v2 Reader."]
        XCTAssertTrue(text.waitForExistence(timeout: 20))
        let source = app.staticTexts["reader.sharedTranslationSource"].firstMatch
        XCTAssertTrue(source.exists)
        XCTAssertEqual(source.label, "Hadithly AI")
        XCTAssertFalse(app.buttons["reader.generateTranslation"].exists)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "v2-approved-shared-translation"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        reveal(text, in: app)
        text.press(forDuration: 1)
        let report = app.buttons["reader.reportTranslation"].firstMatch
        XCTAssertTrue(report.waitForExistence(timeout: 5))
        report.tap()
        let editor = app.textViews["report.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("Check the final clause of the source.")
        app.buttons["report.submit"].tap()
        XCTAssertTrue(app.staticTexts["report.signIn"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.otherElements["report.confirmation"].exists)
        app.navigationBars["Report translation"].buttons["Cancel"].tap()

        reveal(text, in: app)
        text.press(forDuration: 1)
        let suggest = app.buttons["reader.suggestTranslation"].firstMatch
        XCTAssertTrue(suggest.waitForExistence(timeout: 5))
        suggest.tap()
        XCTAssertTrue(app.staticTexts["submission.signInRequired"].waitForExistence(timeout: 5))
        app.terminate()
    }

    func testDownloadedSharedTranslationRendersWithoutOnlineLookup() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD67_OFFLINE_OVERLAY"] == "1")
        let slug = "synthetic-catalog-fixture"
        let app = launch(seedEnglish: true)
        app.buttons["today.settings"].tap()
        app.enterSettingsFromProfile()
        let storage = app.buttons["settings.row.offlineStorage"]
        reveal(storage, in: app)
        storage.tap()
        let row = app.descendants(matching: .any)["settings.offline.\(slug).row"]
        reveal(row, in: app)
        let overlay = app.buttons["settings.offline.\(slug).downloadOverlay"]
        if !overlay.exists {
            let download = app.buttons["settings.offline.\(slug).download"]
            let update = app.buttons["settings.offline.\(slug).update"]
            let action = update.exists ? update : download
            XCTAssertTrue(action.waitForExistence(timeout: 10), row.debugDescription)
            action.tap()
        }
        XCTAssertTrue(overlay.waitForExistence(timeout: 25))
        reveal(overlay, in: app)
        overlay.tap()
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: overlay)
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 12), .completed)
        app.terminate()

        let reader = openReader(collection: slug, seedEnglish: true, offlineOverlayFixture: true)
        XCTAssertTrue(
            reader.staticTexts["Synthetic shared translation for the v2 Reader."].waitForExistence(timeout: 20))
        XCTAssertEqual(reader.staticTexts["reader.sharedTranslationSource"].firstMatch.label, "Hadithly AI")
        XCTAssertFalse(reader.buttons["reader.generateTranslation"].exists)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "v2-downloaded-shared-translation"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        reader.terminate()
    }

    func testPublishedCatalogOpensBothCollections() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD58_PUBLISHED_CONTENT"] == "1")
        for collection in [slug, "synthetic-catalog-fixture"] {
            let app = openReader(collection: collection)
            let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
            XCTAssertTrue(arabic.waitForExistence(timeout: 20))
            XCTAssertFalse(arabic.label.isEmpty)
            app.terminate()
        }
    }

    func testProfilePublishedReaderAndInstall() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["HAD58_PROFILE"] == "1")
        let collection = environment["HAD58_PROFILE_COLLECTION"] ?? slug
        let app = launch()
        app.tabBars.buttons["Library"].tap()
        for phase in ["cold", "warm"] {
            let row = app.buttons["library.collection.\(collection)"]
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            reveal(row, in: app)
            let start = ProcessInfo.processInfo.systemUptime
            row.tap()
            let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
            XCTAssertTrue(arabic.waitForExistence(timeout: 18))
            XCTAssertFalse(arabic.label.isEmpty)
            recordProfile(phase, beganAt: start, collection: collection)
            let close = app.buttons["reader.close"]
            if !close.isHittable { arabic.tap() }
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            close.tap()
            XCTAssertTrue(app.buttons["library.layoutToggle"].waitForExistence(timeout: 6))
        }
        app.terminate()
        downloadCollection(collection, profile: true)
    }

    private func recordProfile(_ phase: String, beganAt start: Double, collection: String) {
        let milliseconds = Int((ProcessInfo.processInfo.systemUptime - start) * 1_000)
        print("HAD58_PROFILE ios \(collection) \(phase) \(milliseconds)")
    }

    func testContentsJumpsToUncachedEntry() {
        let app = openReader()
        jump(in: app, to: ProcessInfo.processInfo.environment["HAD58_LATE_ENTRY"] ?? "4560")
        app.terminate()
    }

    func testTrialEditionsRenderAndRemainSparse() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD58_TRIAL_LOCALES"] == "1")
        let app = openReader()
        jump(in: app, to: "3061")
        for (locale, version) in [("ja", "v1.8.0"), ("ur", "v1.36.0"), ("zh", "v1.16.0")] {
            openReaderMenu(in: app)
            let settings = app.buttons["reader.menu.settings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 10))
            settings.tap()
            let translation = app.buttons["reader.settings.translation"]
            reveal(translation, in: app)
            translation.tap()
            let languages = app.buttons["reader.translationLanguages"]
            reveal(languages, in: app)
            languages.tap()
            let language = app.buttons["reader.language.\(locale)"]
            reveal(language, in: app)
            language.tap()
            app.buttons["reader.settings.close"].tap()
            let edition = translationCredit(in: app, number: "3061", edition: version)
            XCTAssertTrue(edition.label.contains("HadeethEnc.com"))
            app.buttons["Done"].tap()
        }
        jump(in: app, to: "2936")
        let missing = app.staticTexts["This edition does not translate this passage."]
        reveal(missing, in: app)
        XCTAssertTrue(missing.exists)
        app.terminate()
    }

    private func jump(in app: XCUIApplication, to target: String) {
        openReaderMenu(in: app)
        let contents = app.buttons["reader.menu.contents"]
        XCTAssertTrue(contents.waitForExistence(timeout: 10))
        contents.tap()
        let jump = app.textFields["reader.contents.jump"]
        reveal(jump, in: app)
        jump.tap()
        jump.typeText(target)
        let go = app.buttons["reader.contents.jumpGo"]
        var previous = CGRect.null
        var stableSince = Date()
        let settled = NSPredicate { _, _ in
            let frame = go.frame
            if frame != previous {
                previous = frame
                stableSince = Date()
                return false
            }
            return go.isHittable && Date().timeIntervalSince(stableSince) >= 0.5
        }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 5), .completed)
        go.tap()
        XCTAssertTrue(jump.waitForNonExistence(timeout: 8), "Go did not dismiss Contents")
        let exact = app.buttons.matching(identifier: "reader.hadithLabel")
            .matching(NSPredicate(format: "label CONTAINS %@", target)).firstMatch
        XCTAssertTrue(exact.waitForExistence(timeout: 15))
    }

    func testPublishedWithdrawalRemovesVisiblePassage() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD58_WITHDRAWAL"] == "1")
        let app = openReader(collection: "synthetic-catalog-fixture")
        let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 18))
        print("HAD58_IOS_READY_FOR_WITHDRAWAL")
        XCTAssertTrue(arabic.waitForNonExistence(timeout: 100))
        app.terminate()
    }

    func testPublishedPermanentDownload() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD58_PUBLISHED_CONTENT"] == "1")
        downloadCollection("synthetic-catalog-fixture")
        let app = openReader(collection: "synthetic-catalog-fixture")
        XCTAssertTrue(app.staticTexts.matching(identifier: "reader.arabic").firstMatch.waitForExistence(timeout: 15))
        app.terminate()
    }

    func testPermanentDownload() {
        downloadCollection(slug)
    }

    private func downloadCollection(_ slug: String, profile: Bool = false) {
        let app = launch()
        app.buttons["today.settings"].tap()
        app.enterSettingsFromProfile()
        let storage = app.buttons["settings.row.offlineStorage"]
        reveal(storage, in: app)
        storage.tap()
        let row = app.descendants(matching: .any)["settings.offline.\(slug).row"]
        reveal(row, in: app)
        let download = app.buttons["settings.offline.\(slug).download"]
        let update = app.buttons["settings.offline.\(slug).update"]
        let remove = app.buttons["settings.offline.\(slug).delete"]
        let action = remove.exists ? update : download
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        let start = ProcessInfo.processInfo.systemUptime
        action.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 25))
        let complete = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: update)
        XCTAssertEqual(XCTWaiter.wait(for: [complete], timeout: 25), .completed)
        if profile { recordProfile("install", beganAt: start, collection: slug) }
        app.terminate()
    }

    /// The real scenic launch can consume a very early dock tap while the
    /// underlying Home tab is already exposed to accessibility.
    private func openPilotReader(collection: String) -> XCUIApplication {
        let app = launch(seedEnglish: true)
        let library = app.tabBars.buttons["Library"]
        let layout = app.buttons["library.layoutToggle"]
        library.tap()
        if !layout.waitForExistence(timeout: 4) {
            library.tap()
        }
        XCTAssertTrue(layout.waitForExistence(timeout: 12), "Library did not open")
        let row = app.buttons["library.collection.\(collection)"]
        reveal(row, in: app)
        row.tap()
        return app
    }

    private func openReader(
        collection: String? = nil, seedEnglish: Bool = false, offlineOverlayFixture: Bool = false,
        accessibilityText: Bool = false
    ) -> XCUIApplication {
        let app = launch(
            seedEnglish: seedEnglish, offlineOverlayFixture: offlineOverlayFixture, accessibilityText: accessibilityText
        )
        app.tabBars.buttons["Library"].tap()
        let row = app.buttons["library.collection.\(collection ?? slug)"]
        XCTAssertTrue(row.waitForExistence(timeout: 12))
        reveal(row, in: app)
        row.tap()
        return app
    }

    private func translationCredit(in app: XCUIApplication, number: String? = nil, edition: String) -> XCUIElement {
        let headers = app.buttons.matching(identifier: "reader.hadithLabel")
        let header =
            number.map {
                headers.matching(NSPredicate(format: "label CONTAINS %@", " · \($0),")).firstMatch
            } ?? headers.firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 15))
        for _ in 0..<8 where !header.isHittable { app.swipeDown() }
        XCTAssertTrue(header.isHittable)
        header.tap()
        let credit = app.staticTexts.matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@ AND identifier CONTAINS %@", "reader.publisherEdition.", edition)
        ).firstMatch
        XCTAssertTrue(credit.waitForExistence(timeout: 15))
        return credit
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openReaderMenu(in app: XCUIApplication) {
        let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 15))
        let menu = app.buttons["reader.menu"]
        if !menu.isHittable { arabic.tap() }
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
    }

    private func launch(
        seedEnglish: Bool = false, offlineOverlayFixture: Bool = false, accessibilityText: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        if accessibilityText {
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
            ]
        }
        if seedEnglish {
            app.launchArguments += ["-reader.preferences.v1", "{}", "-user.preferredLanguage", "en"]
        }
        if offlineOverlayFixture {
            app.launchEnvironment["HADITHLY_UI_TESTING"] = "1"
            app.launchArguments.append("-reader.offlineOverlayFixture")
        }
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 30))
        return app
    }

    private func reveal(_ row: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !row.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(row.isHittable)
    }
}

final class LayeredCorpusUITests: XCTestCase {
    func testLibraryOpensLayeredReaderAndReviewedReference() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD66_NATIVE_UI"] == "1")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-onboarding.completed", "YES", "-AppleLanguages", "(en)",
            "-reader.preferences.v1", #"{"readingDirection":"ltr"}"#, "-user.preferredLanguage", "en",
        ]
        app.launch()
        defer { app.terminate() }
        let library = app.tabBars.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 15))
        library.tap()
        let collection = app.buttons["library.collection.synthetic-corpus"]
        XCTAssertTrue(collection.waitForExistence(timeout: 15))
        for _ in 0..<8 where !collection.isHittable { app.swipeUp() }
        let began = ProcessInfo.processInfo.systemUptime
        collection.tap()
        let arabic = syntheticPassage(1, in: app)
        XCTAssertTrue(arabic.waitForExistence(timeout: 18))
        print("HAD66_UI ios coldReaderMs=\(Int((ProcessInfo.processInfo.systemUptime - began) * 1000))")
        let turns = (2...11).map { passage in
            let start = ProcessInfo.processInfo.systemUptime
            app.swipeLeft()
            XCTAssertTrue(syntheticPassage(passage, in: app).waitForExistence(timeout: 12))
            return Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
        }.sorted()
        print("HAD66_UI ios renderedTurnP50Ms=\(turns[4]) renderedTurnP95Ms=\(turns[9])")
        openContents(in: app, from: 11)
        let field = app.textFields["reader.contents.jump"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("7")
        app.buttons["reader.contents.jumpGo"].tap()
        XCTAssertTrue(syntheticPassage(3640, in: app).waitForExistence(timeout: 12))

        openContents(in: app, from: 3640)
        let firstVolume = app.buttons["reader.volume.volume-1"]
        XCTAssertTrue(firstVolume.waitForExistence(timeout: 8))
        firstVolume.tap()
        let start = app.buttons["reader.contents.volumeStart.volume-1"]
        let list = app.collectionViews.firstMatch
        for _ in 0..<3 where !start.isHittable { list.swipeUp() }
        XCTAssertTrue(start.isHittable)
        start.tap()
        XCTAssertTrue(syntheticPassage(1, in: app).waitForExistence(timeout: 12))

        let label = app.buttons["reader.hadithLabel"].firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: 12))
        label.tap()
        let edition = app.staticTexts["reader.arabicEdition"]
        XCTAssertTrue(edition.waitForExistence(timeout: 8))
        XCTAssertEqual(edition.label, "Synthetic publisher")
        XCTAssertFalse(edition.label.contains("ar-1"))
    }

    private func openContents(in app: XCUIApplication, from passage: Int) {
        let menu = app.buttons["reader.menu"]
        if !menu.isHittable { syntheticPassage(passage, in: app).tap() }
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        menu.tap()
        let contents = app.buttons["reader.menu.contents"]
        XCTAssertTrue(contents.waitForExistence(timeout: 8))
        contents.tap()
    }

    private func syntheticPassage(_ number: Int, in app: XCUIApplication) -> XCUIElement {
        let token = (UInt64(number) * 0x9e37_79b1) & 0xffff_ffff
        return app.staticTexts.matching(identifier: "reader.arabic").matching(
            NSPredicate(format: "label CONTAINS %@", String(token))
        ).firstMatch
    }
}

final class RedEarthLocalCorpusUITests: XCTestCase {
    func testLibraryReadsAndJumpsWithinLocalBukhari() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Local loopback corpus verification runs on an iOS simulator")
        #else
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HADITHLY_REDEARTH_LOCAL_CORPUS"] == "1",
            "Requires an explicitly verified loopback app build"
        )
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-onboarding.completed", "YES", "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US", "-user.preferredLanguage", "en",
        ]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1"]
        app.launch()
        defer { app.terminate() }

        let library = app.tabBars.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 45))
        library.tap()
        let bukhari = app.buttons["library.collection.bukhari"].firstMatch
        for _ in 0..<4 where !bukhari.isHittable {
            if bukhari.waitForExistence(timeout: 3) && bukhari.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(bukhari.isHittable)
        bukhari.tap()

        let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 40))
        XCTAssertNotNil(arabic.label.range(of: #"\p{Arabic}"#, options: .regularExpression))
        capture("local-reader-opening", in: app)

        let menu = app.buttons["reader.menu"].firstMatch
        if !menu.isHittable { arabic.tap() }
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        menu.tap()
        let contents = app.buttons["reader.menu.contents"].firstMatch
        XCTAssertTrue(contents.waitForExistence(timeout: 8))
        contents.tap()

        let number = app.textFields["reader.contents.jump"].firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 12))
        capture("local-reader-contents", in: app)
        number.tap()
        number.typeText("57")
        app.buttons["reader.contents.jumpGo"].firstMatch.tap()
        let reference = app.buttons.matching(identifier: "reader.hadithLabel")
            .matching(NSPredicate(format: "label MATCHES %@", #".*\b57\b.*"#)).firstMatch
        XCTAssertTrue(reference.waitForExistence(timeout: 40))
        XCTAssertFalse(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "partial edition")).firstMatch.exists
        )
        capture("local-reader-bukhari-57", in: app)

        let close = app.buttons["reader.close"].firstMatch
        if !close.isHittable { arabic.tap() }
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        close.tap()
        XCTAssertTrue(bukhari.waitForExistence(timeout: 8))
        XCTAssertTrue(bukhari.isHittable)
        capture("local-reader-return-to-library", in: app)
        #endif
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

// Opt in only on a disposable simulator with the functional app and the
// existing private owner capability. Never launch on a physical device.
final class OwnerPrivateMuslimOfflineUITests: XCTestCase {
    func testActualFawazRussianAndSamtArabicDownloads() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HADITHLY_OWNER_QA_MUSLIM"] == "1")
        #if !targetEnvironment(simulator)
        throw XCTSkip("Requires a disposable owner-local simulator")
        #else
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.hadithly.live-preview.functional")
        app.launchArguments = ["-onboarding.completed", "YES", "-AppleLanguages", "(en)", "-NoLiveInjection"]
        app.launch()
        defer { app.terminate() }
        let profile = app.buttons["today.settings"]
        XCTAssertTrue(profile.waitForExistence(timeout: 30))
        profile.tap()
        let guest = app.staticTexts["Guest"]
        XCTAssertTrue(guest.waitForExistence(timeout: 30), "Use a disposable confirmed guest simulator")
        app.enterSettingsFromProfile()
        XCTAssertFalse(app.buttons["settings.signout"].exists)
        // Select and verify the real reading preference; AppleLanguages does not
        // set it and NSArgumentDomain may decode a JSON argument as a dictionary.
        let language = app.buttons["settings.row.hadithTranslation"]
        reveal(language, in: app)
        language.tap()
        let russian = app.buttons["settings.language.ru"]
        let search = app.textFields["settings.language.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 12))
        if !russian.isHittable {
            search.tap()
            search.typeText("russian")
        }
        XCTAssertTrue(russian.waitForExistence(timeout: 10))
        russian.tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: russian)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 8), .completed)
        if app.buttons["settings.language.cancel"].isHittable {
            app.buttons["settings.language.cancel"].tap()
        }
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(language.waitForExistence(timeout: 10))
        let storage = app.buttons["settings.row.offlineStorage"]
        reveal(storage, in: app)
        storage.tap()
        let loadingSources = app.descendants(matching: .any)["settings.offline.sources.loading"].firstMatch
        if loadingSources.waitForExistence(timeout: 3) {
            XCTAssertTrue(loadingSources.waitForNonExistence(timeout: 30))
        }

        let fawaz = "fawaz-ara-muslim"
        let samt = "samt-muslim"
        let variants = [fawaz, "muslim", "fawaz-ara-muslim1", samt, "sunnah-com-muslim"]
        var current: String?
        for _ in 0..<25 {
            current = variants.first { row($0, in: app).exists }
            if current != nil { break }
            app.swipeUp()
        }
        var visible = try XCTUnwrap(current)
        func selectEdition(_ exact: String, prefix: String) {
            if visible != exact {
                let more = app.buttons["settings.offline.\(visible).more"]
                reveal(more, in: app)
                more.tap()
                let source = app.buttons["Source"]
                XCTAssertTrue(source.waitForExistence(timeout: 8))
                source.tap()
                let identified = app.buttons["settings.offline.edition.\(exact)"]
                let named = app.buttons.matching(
                    NSPredicate(
                        format: "label BEGINSWITH %@ AND NOT label CONTAINS %@",
                        prefix, "Without diacritics")
                ).firstMatch
                let option = identified.waitForExistence(timeout: 3) ? identified : named
                XCTAssertTrue(option.waitForExistence(timeout: 8), "Missing admitted source: \(prefix)")
                option.tap()
                visible = exact
            }
            XCTAssertTrue(row(exact, in: app).waitForExistence(timeout: 12))
        }
        selectEdition(fawaz, prefix: "Fawaz")
        XCTAssertTrue(
            row(fawaz, in: app).staticTexts.matching(
                NSPredicate(
                    format:
                        "label BEGINSWITH %@", "Fawaz")
            ).firstMatch.exists)
        let coverage = row(fawaz, in: app).staticTexts.matching(
            NSPredicate(
                format:
                    "label CONTAINS %@ AND label CONTAINS %@", "2,668", "7,344")
        ).firstMatch
        if !coverage.waitForExistence(timeout: 3) {
            let base = app.buttons["settings.offline.\(fawaz).download"]
            let translation = app.buttons["settings.offline.\(fawaz).translation"]
            let download = base.exists ? base : translation
            reveal(download, in: app)
            XCTAssertEqual(download.label, "Download translation", "Russian download is required")
            download.tap()
        }
        XCTAssertTrue(coverage.waitForExistence(timeout: 150))

        selectEdition(samt, prefix: "Samt")
        let installed = row(samt, in: app).staticTexts.matching(
            NSPredicate(
                format:
                    "label CONTAINS %@ AND label CONTAINS %@", "Downloaded", "Arabic only")
        ).firstMatch
        if !installed.waitForExistence(timeout: 3) {
            let more = app.buttons["settings.offline.\(samt).more"]
            reveal(more, in: app)
            more.tap()
            let arabic = app.buttons["Arabic only"]
            XCTAssertTrue(arabic.waitForExistence(timeout: 8))
            arabic.tap()
        }
        XCTAssertTrue(installed.waitForExistence(timeout: 150))
        #endif
    }

    private func row(_ slug: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["settings.offline.\(slug).row"].firstMatch
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<25 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }
}
