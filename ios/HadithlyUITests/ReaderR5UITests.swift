import XCTest

/// R5 gate: contents navigation (chapters, jump field) and the per-hadith
/// native menus. Fixture tests prove the new sheet UI offline; the live test
/// proves it against development Convex with the pre-R5 outline shape
/// (volumes exactly as before, jump navigating through the canonical path).
final class ReaderR5UITests: XCTestCase {

    func testNativeDoubleSidedRightSpineProbe() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeCurlProbe"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_DOUBLE_SIDED": "1", "PAGING_SPINE_MAX": "1"]
        app.launch()
        defer { app.terminate() }
        let current = app.staticTexts["nativeCurl.page"]
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.84))
        left.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.60)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1"), object: current)],
                timeout: 5) == .completed)
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.84))
        right.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.60)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "0"), object: current)],
                timeout: 5) == .completed)
    }

    func testNativeDoubleSidedCurlProbe() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeCurlProbe"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_DOUBLE_SIDED": "1"]
        app.launch()
        defer { app.terminate() }
        let current = app.staticTexts["nativeCurl.page"]
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.84))
        right.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.60)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1"), object: current)],
                timeout: 5) == .completed)
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.84))
        left.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.60)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "0"), object: current)],
                timeout: 5) == .completed)
    }

    func testNativeCurlProbeEdgeTurn() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeCurlProbe"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1"]
        app.launch()
        defer { app.terminate() }
        let current = app.staticTexts["nativeCurl.page"]
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
        start.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1"), object: current)],
                timeout: 5) == .completed)
    }

    func testNativeCurlProbeDiagonalScrollDoesNotTurnPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeCurlProbe"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1"]
        app.launch()
        defer { app.terminate() }
        let current = app.staticTexts["nativeCurl.page"]
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        app.swipeUp()
        Thread.sleep(forTimeInterval: 2)
        let passage = app.staticTexts["nativeCurl.0.4"]
        XCTAssertTrue(passage.waitForExistence(timeout: 5))
        let before = passage.frame.minY
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.84)).press(
            forDuration: 0.1,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: 0.80)),
            withVelocity: .slow, thenHoldForDuration: 0
        )
        XCTAssertEqual(current.label, "0")
        XCTAssertLessThan(passage.frame.minY, before - 5)
    }

    func testNativeCurlProbePreservesScrolledPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeCurlProbe"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1"]
        app.launch()
        defer { app.terminate() }
        let current = app.staticTexts["nativeCurl.page"]
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        app.swipeUp()
        Thread.sleep(forTimeInterval: 2)
        let passage = app.staticTexts["nativeCurl.0.4"]
        XCTAssertTrue(passage.waitForExistence(timeout: 5))
        XCTAssertTrue(passage.isHittable)
        let before = passage.frame.minY
        let lowerRight = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.84))
        lowerRight.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.84)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertEqual(current.label, "0")
        XCTAssertEqual(passage.frame.minY, before, accuracy: 3)
        lowerRight.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.6)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1"), object: current)],
                timeout: 5) == .completed)
        let lowerLeft = app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.84))
        lowerLeft.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.6)),
            withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "0"), object: current)],
                timeout: 5) == .completed)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(passage.frame.minY, before, accuracy: 3)
    }
    private let timeout: TimeInterval = 10

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testCollectionZoomReaderIgnoresDismissalDrag() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        app.launch()
        defer { app.terminate() }

        let library = app.tabBars.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 20))
        library.tap()
        let collection = app.buttons["library.collection.bukhari"]
        XCTAssertTrue(collection.waitForExistence(timeout: 20))
        collection.tap()

        let opening = app.staticTexts["reader.opening.collection"]
        let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        XCTAssertTrue(opening.waitForExistence(timeout: 15) || arabic.exists)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.90))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(opening.exists || arabic.exists, "The reader must remain visible after the drag")
        let close = opening.exists ? app.buttons["reader.opening.close"] : app.buttons["reader.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(opening.waitForNonExistence(timeout: 5))
        XCTAssertFalse(arabic.exists)
    }

    func testCollectionOpeningTiming() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-onboarding.completed", "YES", "-AppleLanguages", "(en)", "-AppleInterfaceStyle", "Dark",
        ]
        for trial in 1...3 {
            app.launch()
            let library = app.tabBars.buttons["Library"]
            XCTAssertTrue(library.waitForExistence(timeout: 20))
            library.tap()
            let collection = app.buttons["library.collection.muslim"]
            XCTAssertTrue(collection.waitForExistence(timeout: 10))

            for temperature in ["cold", "warm"] {
                let started = ProcessInfo.processInfo.systemUptime
                collection.tap()
                let arabic = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
                XCTAssertTrue(arabic.waitForExistence(timeout: 30))
                XCTAssertFalse(arabic.label.isEmpty)
                let elapsed = (ProcessInfo.processInfo.systemUptime - started) * 1000
                print("COLLECTION_OPENING \(trial) \(temperature) \(Int(elapsed)) ms")
                app.buttons["reader.close"].tap()
                XCTAssertTrue(collection.waitForExistence(timeout: 10))
            }
            app.terminate()
        }
    }

    func testLibraryListAndTodayContinueOpenReader() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        app.launch()
        let library = app.tabBars.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 20))
        library.tap()
        app.buttons["library.layoutToggle"].tap()
        let collection = app.buttons["library.collection.muslim"]
        XCTAssertTrue(collection.waitForExistence(timeout: 10))
        collection.tap()
        let text = app.staticTexts.matching(identifier: "reader.arabic").firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 30))
        let reference = app.buttons.matching(identifier: "reader.hadithLabel").firstMatch.label
        app.buttons["reader.close"].tap()

        app.tabBars.buttons["Home"].tap()
        let resume = app.buttons["today.continueCard.muslim"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        let continueCovers = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "today.continueCard."))
        XCTAssertLessThanOrEqual(continueCovers.count, 3)
        XCTAssertEqual(Set(continueCovers.allElementsBoundByIndex.map(\.identifier)).count, continueCovers.count)
        XCTAssertTrue(resume.isHittable)
        resume.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 30))
        XCTAssertTrue(
            app.buttons.matching(identifier: "reader.hadithLabel")
                .matching(NSPredicate(format: "label == %@", reference)).firstMatch.exists)
    }

    func testStalledOpeningKeepsCollectionAndCanCloseAndReopen() {
        let app = XCUIApplication()
        app.launchArguments = ["-ReaderOpeningFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "READER_OPENING_FAILURE": "stall"]
        app.launch()
        let source = app.buttons["opening.source"]
        let close = app.buttons["reader.opening.close"]
        let identity = app.staticTexts["reader.opening.collection"]

        for attempt in 0..<2 {
            source.tap()
            XCTAssertTrue(identity.waitForExistence(timeout: 4))
            XCTAssertEqual(identity.label, "Bukhari")
            XCTAssertTrue(app.staticTexts["reader.loading"].exists)
            if attempt == 0 { attachScreenshot(app, named: "opening-stalled-book") }
            close.tap()
            XCTAssertTrue(source.waitForExistence(timeout: 4))
        }
    }

    func testOpeningOutlineFailureCanRetryAndClose() {
        checkOpeningRecovery(failure: "outline", failedRequests: "outline", retriedRequests: "outline|outline|1:0:57")
    }

    func testOpeningPageFailureCanRetryAndClose() {
        checkOpeningRecovery(
            failure: "page", failedRequests: "outline|1:0:57", retriedRequests: "outline|1:0:57|outline|1:0:57")
    }

    private func checkOpeningRecovery(failure: String, failedRequests: String, retriedRequests: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-ReaderOpeningFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "READER_OPENING_FAILURE": failure]
        app.launch()
        let source = app.buttons["opening.source"]
        let error = app.staticTexts["reader.opening.error"]
        let requests = app.staticTexts["opening.requests"]
        source.tap()
        XCTAssertTrue(error.waitForExistence(timeout: timeout))
        XCTAssertEqual(error.label, failure == "outline" ? "Can't reach Hadithly" : "Couldn't load the reading page")
        XCTAssertEqual(requests.label, failedRequests)
        let close = app.buttons["reader.opening.close"]
        let retry = app.buttons["reader.opening.retry"]
        attachScreenshot(app, named: "opening-actions-" + failure)
        XCTAssertTrue(close.exists)
        XCTAssertTrue(retry.exists)
        XCTAssertEqual(close.frame.midY, retry.frame.midY, accuracy: 1)
        XCTAssertEqual(close.frame.width, retry.frame.width, accuracy: 1)
        XCTAssertGreaterThanOrEqual(retry.frame.height.rounded(), 44)
        close.tap()
        XCTAssertTrue(source.waitForExistence(timeout: timeout))
        source.tap()
        XCTAssertTrue(error.waitForExistence(timeout: timeout))
        app.buttons["opening.reconnect"].tap()
        app.buttons["reader.opening.retry"].tap()
        let target = app.buttons.matching(identifier: "reader.hadithLabel")
            .matching(NSPredicate(format: "label CONTAINS '57'")).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        XCTAssertEqual(requests.label, retriedRequests)
        XCTAssertEqual(app.staticTexts["opening.position"].label, "2:57:0.4")
    }

    func testHighlightedSearchOpensExactHadithInReader() {
        let app = XCUIApplication()
        app.launchArguments = ["-ReaderOpeningFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "READER_OPENING_FAILURE": "none"]
        app.launch()
        app.buttons["opening.source"].tap()
        XCTAssertTrue(app.buttons["reader.hadithLabel"].firstMatch.waitForExistence(timeout: timeout))
        revealChrome(app)
        let menu = app.buttons["reader.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: timeout))
        menu.tap()
        element("reader.menu.search", in: app).tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText("show mercy")
        let result = app.buttons["reader.search.result.0"]
        XCTAssertTrue(result.waitForExistence(timeout: timeout))
        attachScreenshot(app, named: "reader-search-dark")
        result.tap()
        let target = app.buttons.matching(identifier: "reader.hadithLabel")
            .matching(NSPredicate(format: "label CONTAINS '58'")).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["opening.requests"].label.contains("1:0:58"))
    }

    func testContentsMixedDirectionLabelsStayLeftInArabicUI() {
        let app = XCUIApplication()
        app.launchArguments = ["-R5ContentsFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "R5_LOCALE": "ar", "R5_MIXED_LABELS": "1"]
        app.launch()
        func label(_ text: String) -> XCUIElement {
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }
        let volume = label("long volume title")
        let chapter = label("opening chapter")
        let arabic = label("Bukhari 57")
        XCTAssertTrue(volume.waitForExistence(timeout: timeout))
        XCTAssertTrue(chapter.exists)
        XCTAssertTrue(arabic.exists)
        XCTAssertLessThan(volume.frame.minX, chapter.frame.minX)
        XCTAssertEqual(chapter.frame.minX, arabic.frame.minX, accuracy: 2)
        XCTAssertLessThan(chapter.frame.minX, app.frame.midX)
        XCTAssertGreaterThan(volume.frame.height, 22)
        XCTAssertGreaterThan(chapter.frame.height, 22)
        attachScreenshot(app, named: "contents-mixed-arabic")

        let disclosure = app.buttons["reader.volume.1"]
        let start = app.buttons["reader.contents.volumeStart.1"]
        XCTAssertEqual(disclosure.value as? String, "موسّع")
        XCTAssertEqual(start.label, "بداية المجلد")
        disclosure.tap()
        XCTAssertEqual(disclosure.value as? String, "مطويّ")
        XCTAssertFalse(start.exists)
    }

    private func attachScreenshot(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func edgeFixture(
        rtl: Bool = false, large: Bool = false, reduceMotion: Bool = false, interrupt: Bool = false, jump: Bool = false,
        fastFade: Bool = false, curl: Bool = false, nativeCurl: Bool = false, missingNativeNeighbor: Bool = false,
        darkDoubleCurl: Bool = false, selectedCurl: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-A5ContentsNavigationFixture", "-reader.pageTransition",
            selectedCurl ? "curl" : fastFade ? "fast-fade" : "slide",
        ]
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "PAGING_EDGES": "1",
            "PAGING_EDGES_RTL": rtl ? "1" : "0",
            "A5_LOCALE": rtl ? "ar" : "en", "A5_LARGE_TEXT": large ? "1" : "0",
            "PAGING_EDGES_REDUCE_MOTION": reduceMotion ? "1" : "0",
            "PAGING_EDGES_INTERRUPT": interrupt ? "1" : "0",
            "PAGING_NATIVE_CURL": nativeCurl ? "1" : "0",
            "PAGING_NATIVE_CURL_MISSING": missingNativeNeighbor ? "1" : "0", "PAGING_JUMP": jump ? "1" : "0",
            "PAGING_JUMP_DARK": jump || darkDoubleCurl ? "1" : "0", "PAGING_NATIVE_DOUBLE": darkDoubleCurl ? "1" : "0",
            "PAGING_CURL": curl ? "1" : "0",
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["paging.location"].waitForExistence(timeout: 10))
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "ready"), object: app.staticTexts["paging.ready"])
                ], timeout: 10) == .completed)
        return app
    }

    func testNativeCurlExplicitVolumeSelectionDuringTurnWins() {
        for rtl in [false, true] {
            let app = edgeFixture(rtl: rtl, interrupt: true, nativeCurl: true, darkDoubleCurl: true)
            edgeLocation(app, "2:1")
            edgeDrag(app, forward: false, rtl: rtl, slow: true)
            XCTAssertTrue(app.staticTexts["a5.requests"].label.contains("interrupt-select"))
            edgeLocation(app, "3:0")
            Thread.sleep(forTimeInterval: 0.6)
            edgeLocation(app, "3:0")
            XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.label.contains("301"))
            app.terminate()
        }
    }

    func testNativeCurlEdgeTapsBothDirections() {
        for rtl in [false, true] {
            let app = edgeFixture(rtl: rtl, nativeCurl: true, darkDoubleCurl: true)
            edgeLocation(app, "2:1")
            let chrome = app.staticTexts["paging.chromeState"]
            let initialChrome = chrome.label
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertNotEqual(chrome.label, initialChrome, "Center tap toggles the controls")
            let trace = app.staticTexts["a5.requests"]
            let tapsAfterCenter = trace.label.components(separatedBy: "chrome-tap").count
            app.coordinate(withNormalizedOffset: CGVector(dx: rtl ? 0.08 : 0.92, dy: 0.5)).tap()
            edgeLocation(app, "3:0")
            XCTAssertEqual(
                trace.label.components(separatedBy: "chrome-tap").count, tapsAfterCenter,
                "Edge tap must not toggle the controls")
            app.coordinate(withNormalizedOffset: CGVector(dx: rtl ? 0.92 : 0.08, dy: 0.5)).tap()
            edgeLocation(app, "2:1")
            app.terminate()
        }
    }

    func testNativeLightCurlEdgeTaps() {
        let app = edgeFixture(nativeCurl: true)
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        edgeLocation(app, "3:0")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        edgeLocation(app, "2:1")
    }

    func testSelectedCurlTurnsAcrossVolumes() {
        for rtl in [false, true] {
            let app = edgeFixture(rtl: rtl, darkDoubleCurl: true, selectedCurl: true)
            edgeLocation(app, "2:1")
            edgeDrag(app, forward: true, rtl: rtl, slow: true)
            edgeLocation(app, "3:0")
            edgeDrag(app, forward: false, rtl: rtl, slow: true)
            edgeLocation(app, "2:1")
            app.terminate()
        }
    }

    func testSelectedCurlSurvivesReopeningSimplifiedSettings() {
        let app = edgeFixture(selectedCurl: true)
        defer { app.terminate() }
        func reopenSettings() {
            let menu = app.buttons["reader.menu"]
            if !menu.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            menu.tap()
            let settings = app.buttons["reader.menu.settings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["reader.menu.translation"].exists)
            XCTAssertFalse((settings.value as? String ?? "").isEmpty)
            settings.tap()
            XCTAssertTrue(app.buttons["reader.translationLanguages"].isHittable)
            let pageTurn = app.buttons["reader.pageTransition"]
            XCTAssertTrue(pageTurn.waitForExistence(timeout: 5))
            XCTAssertEqual(pageTurn.value as? String, "Curl")
            XCTAssertFalse(app.buttons["reader.quickTheme.paper"].exists)
            app.buttons["reader.settings.close"].tap()
        }
        edgeLocation(app, "2:1")
        reopenSettings()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        edgeLocation(app, "3:0")
        reopenSettings()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        edgeLocation(app, "2:1")
        reopenSettings()
    }

    func testNativeCurlExposesOnlyCommittedPageAccessibility() {
        let app = edgeFixture(nativeCurl: true)
        defer { app.terminate() }
        func assertExposedPage(_ number: String) {
            let passages = app.staticTexts.matching(identifier: "reader.arabic")
            let current = passages.matching(NSPredicate(format: "label CONTAINS %@", number)).firstMatch
            XCTAssertTrue(current.waitForExistence(timeout: 5))
            XCTAssertEqual(passages.count, 1, "Inactive curl pages must not expose passages")
        }

        edgeLocation(app, "2:1")
        assertExposedPage("202")
        edgeDrag(app, forward: true, slow: true)
        edgeLocation(app, "3:0")
        assertExposedPage("301")
        edgeDrag(app, forward: false, slow: true)
        edgeLocation(app, "2:1")
        assertExposedPage("202")
    }

    func testSelectedCurlRequestsUnpreparedPage() {
        let app = edgeFixture(missingNativeNeighbor: true, selectedCurl: true)
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        XCTAssertEqual(app.staticTexts["paging.nativeNext"].label, "missing")
        edgeDrag(app, forward: true, slow: true)
        edgeLocation(app, "3:0")
    }

    func testSelectedCurlRespectsReduceMotion() {
        let app = edgeFixture(rtl: true, large: true, reduceMotion: true, selectedCurl: true)
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        edgeDrag(app, forward: true, rtl: true, slow: true)
        edgeLocation(app, "3:0")
        edgeDrag(app, forward: false, rtl: true)
        edgeLocation(app, "2:1")
    }

    func testNativeCurlRealReaderAcrossVolumes() {
        let app = edgeFixture(nativeCurl: true)
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        let corner = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.84))
        corner.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.60)),
            withVelocity: .slow, thenHoldForDuration: 0)
        edgeLocation(app, "3:0")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.84)).press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.60)),
            withVelocity: .slow, thenHoldForDuration: 0)
        edgeLocation(app, "2:1")
    }

    func testNativeDarkDoubleSidedCurlAcrossVolumes() {
        for rtl in [false, true] {
            let app = edgeFixture(rtl: rtl, nativeCurl: true, darkDoubleCurl: true)
            edgeLocation(app, "2:1")
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: rtl ? 0.08 : 0.92, dy: 0.84))
            let destination = app.coordinate(withNormalizedOffset: CGVector(dx: rtl ? 0.88 : 0.12, dy: 0.60))
            start.press(forDuration: 0.1, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0)
            edgeLocation(app, "3:0")
            edgeDrag(app, forward: false, rtl: rtl, slow: true)
            edgeLocation(app, "2:1")
            app.terminate()
        }
    }

    func testNativeCurlRealReaderCancellationAndReturn() {
        assertNativeCurlCancellationAndReturn(darkDoubleCurl: false)
    }

    func testNativeDarkCurlCancellationAndReturn() {
        assertNativeCurlCancellationAndReturn(darkDoubleCurl: true)
    }

    func testNativeCurlDiagonalVerticalDragScrolls() {
        for rtl in [false, true] {
            let app = edgeFixture(rtl: rtl, nativeCurl: true, darkDoubleCurl: true)
            let text = app.staticTexts["reader.arabic"].firstMatch
            let initialY = text.frame.minY
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                .press(
                    forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.25)),
                    withVelocity: .slow, thenHoldForDuration: 0)
            edgeLocation(app, "2:1")
            XCTAssertLessThan(text.frame.minY, initialY - 20, "A mostly vertical drag must scroll")
            app.terminate()
        }
    }

    private func assertNativeCurlCancellationAndReturn(darkDoubleCurl: Bool) {
        for rtl in [false, true] {
            let app = edgeFixture(rtl: rtl, nativeCurl: true, darkDoubleCurl: darkDoubleCurl)
            edgeLocation(app, "2:1")
            let text = app.staticTexts["reader.arabic"].firstMatch
            let initialY = text.frame.minY
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            let before = text.frame.minY
            XCTAssertLessThan(before, initialY - 20, "Vertical scrolling must remain available during native curl")
            let fromX: CGFloat = rtl ? 0.08 : 0.92
            let sign: CGFloat = rtl ? 1 : -1
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: fromX, dy: 0.75))
            start.press(
                forDuration: 0.1,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: fromX + sign * 0.08, dy: 0.75)),
                withVelocity: .slow, thenHoldForDuration: 0)
            edgeLocation(app, "2:1")
            edgeDrag(app, forward: true, rtl: rtl, slow: true)
            edgeLocation(app, "3:0")
            edgeDrag(app, forward: false, rtl: rtl, slow: true)
            edgeLocation(app, "2:1")
            Thread.sleep(forTimeInterval: 0.5)
            XCTAssertEqual(text.frame.minY, before, accuracy: 3)
            app.terminate()
        }
    }

    func testNativeCurlEdgeTapRequestsUnpreparedNeighbor() {
        let app = edgeFixture(nativeCurl: true, missingNativeNeighbor: true)
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        XCTAssertEqual(app.staticTexts["paging.nativeNext"].label, "missing")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        edgeLocation(app, "3:0")
    }

    func testNativeCurlRequestsUnpreparedNeighborAfterRelease() {
        let app = edgeFixture(nativeCurl: true, missingNativeNeighbor: true)
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        XCTAssertEqual(app.staticTexts["paging.nativeNext"].label, "missing")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.7))
        start.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.7)),
            withVelocity: .slow, thenHoldForDuration: 0)
        edgeLocation(app, "2:1")
        edgeDrag(app, forward: true, slow: true)
        edgeLocation(app, "3:0")
    }

    private func edgeLocation(
        _ app: XCUIApplication, _ expected: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let location = app.staticTexts["paging.location"]
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", expected), object: location)
                ], timeout: 8) == .completed,
            "Expected \(expected), got \(location.label)", file: file, line: line)
    }

    private func edgeDrag(_ app: XCUIApplication, forward: Bool, rtl: Bool = false, slow: Bool = false) {
        let leftward = forward != rtl
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: leftward ? 0.83 : 0.17, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: leftward ? 0.17 : 0.83, dy: 0.5))
        start.press(
            forDuration: 0.08, thenDragTo: end,
            withVelocity: slow ? .slow : XCUIGestureVelocity(rawValue: 900), thenHoldForDuration: 0)
    }

    func testJumpPageWheelWrapsWithinSelectedVolume() {
        let app = edgeFixture(jump: true)
        defer { app.terminate() }
        let open = app.buttons["reader.jump.openPage"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), app.debugDescription)
        open.tap()
        XCTAssertTrue(app.buttons["reader.jump.go"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "reader-jump-sheet"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let page = app.pickerWheels.element(boundBy: 1)
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        let volume = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(volume.exists)
        let originalVolume = volume.value as? String
        XCTAssertEqual(originalVolume, "2")
        XCTAssertEqual(page.value as? String, "2")
        let center = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let nextRow = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.27))
        center.press(
            forDuration: 0.2, thenDragTo: nextRow,
            withVelocity: XCUIGestureVelocity(rawValue: 35), thenHoldForDuration: 1.5)
        XCTAssertEqual(volume.value as? String, originalVolume)
        page.adjust(toPickerWheelValue: "2")
        page.adjust(toPickerWheelValue: "1")
        XCTAssertEqual(page.value as? String, "1")
        XCTAssertEqual(volume.value as? String, originalVolume)
        page.adjust(toPickerWheelValue: "2")
        XCTAssertEqual(page.value as? String, "2")
        XCTAssertEqual(volume.value as? String, originalVolume)
        volume.adjust(toPickerWheelValue: "3")
        XCTAssertEqual(page.value as? String, "1")
        app.buttons["reader.jump.go"].tap()
        edgeLocation(app, "3:0")
    }

    func testPreparedEdgesBothDirectionsAndAbsoluteBoundaries() {
        let app = edgeFixture()
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        edgeDrag(app, forward: true, slow: true)
        edgeLocation(app, "3:0")
        XCTAssertTrue(element("reader.volumeHeader", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.staticTexts["reader.arabic"].firstMatch.label.contains("301"),
            "The committed text must match the displayed volume")
        edgeDrag(app, forward: false)
        edgeLocation(app, "2:1")
        edgeDrag(app, forward: false, slow: true)
        edgeLocation(app, "2:0")
        edgeDrag(app, forward: false)
        edgeLocation(app, "1:1")
        edgeDrag(app, forward: false)
        edgeLocation(app, "1:0")
        edgeDrag(app, forward: false)
        edgeLocation(app, "1:0")
        for expected in ["1:1", "2:0", "2:1", "3:0", "3:1"] {
            edgeDrag(app, forward: true)
            edgeLocation(app, expected)
        }
        edgeDrag(app, forward: true)
        edgeLocation(app, "3:1")
    }

    func testCurlPrototypeCrossVolumeCancellationAndReverse() {
        for rtl in [false, true] {
            let app = edgeFixture(rtl: rtl, curl: true)
            edgeLocation(app, "2:1")
            if !rtl { app.swipeUp() }
            let textFrame = app.staticTexts["reader.arabic"].firstMatch.frame
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(
                forDuration: 0.1,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: rtl ? 0.54 : 0.46, dy: 0.5)),
                withVelocity: .slow, thenHoldForDuration: 0)
            edgeLocation(app, "2:1")
            if !rtl {
                XCTAssertEqual(app.staticTexts["reader.arabic"].firstMatch.frame.minY, textFrame.minY, accuracy: 3)
            }
            edgeDrag(app, forward: true, rtl: rtl, slow: true)
            edgeLocation(app, "3:0")
            edgeDrag(app, forward: false, rtl: rtl)
            edgeLocation(app, "2:1")
            app.terminate()
        }
    }

    func testFastFadeKeepsPageOnCancelAndTurnsAcrossVolumes() {
        let app = edgeFixture(fastFade: true)
        defer { app.terminate() }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.46, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0)
        edgeLocation(app, "2:1")
        edgeDrag(app, forward: true, slow: true)
        edgeLocation(app, "3:0")
        edgeDrag(app, forward: false)
        edgeLocation(app, "2:1")
        let next = app.buttons["reader.nextPage"]
        for _ in 0..<8 where !next.isHittable { app.swipeUp() }
        XCTAssertTrue(next.isHittable)
        next.tap()
        edgeLocation(app, "3:0")
        edgeDrag(app, forward: false)
        edgeLocation(app, "2:1")
    }

    func testFastFadeRTLReturnsAfterCanceledAndCompletedTurns() {
        let app = edgeFixture(rtl: true, fastFade: true)
        defer { app.terminate() }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.54, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0)
        edgeLocation(app, "2:1")
        edgeDrag(app, forward: true, rtl: true, slow: true)
        edgeLocation(app, "3:0")
        edgeDrag(app, forward: false, rtl: true)
        edgeLocation(app, "2:1")
    }

    func testPreparedEdgesCancelReverseAndRTLAtLargeText() {
        let app = edgeFixture(rtl: true, large: true, reduceMotion: true)
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let short = app.coordinate(withNormalizedOffset: CGVector(dx: 0.54, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: short, withVelocity: .slow, thenHoldForDuration: 0)
        edgeLocation(app, "2:1")
        let diagonal = app.coordinate(withNormalizedOffset: CGVector(dx: 0.56, dy: 0.22))
        start.press(forDuration: 0.1, thenDragTo: diagonal, withVelocity: .slow, thenHoldForDuration: 0)
        edgeLocation(app, "2:1")
        for _ in 0..<2 {
            edgeDrag(app, forward: true, rtl: true, slow: true)
            edgeLocation(app, "3:0")
            edgeDrag(app, forward: false, rtl: true)
            edgeLocation(app, "2:1")
        }
    }

    func testReaderChildSheetDismissAndFocusedExit() {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "A5_RETURN": "1"]
        app.launch()
        defer { app.terminate() }
        let arabic = app.staticTexts["reader.arabic"].firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 10))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.90))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(arabic.exists, "A loaded reader must remain visible after the drag")
        let menu = app.buttons["reader.menu"]
        if !menu.isHittable { arabic.tap() }
        menu.tap()
        app.buttons["reader.menu.settings"].tap()
        let done = app.buttons["reader.settings.close"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        let top = app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
        top.press(
            forDuration: 0.1, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 600)), withVelocity: .fast,
            thenHoldForDuration: 0)
        XCTAssertTrue(done.waitForNonExistence(timeout: 5), "A child sheet must still dismiss by dragging")
        XCTAssertTrue(arabic.exists)
        if !app.buttons["reader.close"].isHittable { arabic.tap() }
        XCTAssertTrue(app.buttons["reader.close"].isHittable)
        arabic.tap()
        XCTAssertTrue(app.buttons["reader.close"].waitForNonExistence(timeout: 5))
        arabic.tap()
        let close = app.buttons["reader.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(app.staticTexts["a5.returned"].waitForExistence(timeout: 5))
    }

    func testReaderChromeToggleAndSettingsDetent() {
        let app = edgeFixture(reduceMotion: true)
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45))
        let menu = app.buttons["reader.menu"]
        if !menu.isHittable { center.tap() }
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
        let text = app.staticTexts["reader.arabic"].firstMatch
        let textFrame = text.frame
        center.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 3))
        XCTAssertEqual(text.frame.minY, textFrame.minY, accuracy: 1)
        center.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
        menu.tap()
        app.buttons["reader.menu.settings"].tap()
        let done = app.buttons["reader.settings.close"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        let compactY = done.frame.midY
        let arabicSettings = app.buttons["reader.settings.arabic"]
        for _ in 0..<4 where !arabicSettings.isHittable { app.swipeUp() }
        arabicSettings.tap()
        XCTAssertTrue(app.steppers["reader.arabicSize"].waitForExistence(timeout: 3))
        XCTAssertEqual(done.frame.midY, compactY, accuracy: 2)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["reader.settings.arabic"].waitForExistence(timeout: 3))
        XCTAssertEqual(done.frame.midY, compactY, accuracy: 2)
        let sheetTop = app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
        sheetTop.press(forDuration: 0.05, thenDragTo: sheetTop.withOffset(CGVector(dx: 0, dy: -240)))
        XCTAssertLessThan(done.frame.midY, compactY - 100)
        let expandedY = done.frame.midY
        app.buttons["reader.settings.arabic"].tap()
        XCTAssertTrue(app.steppers["reader.arabicSize"].waitForExistence(timeout: 3))
        XCTAssertEqual(done.frame.midY, expandedY, accuracy: 2)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertEqual(done.frame.midY, expandedY, accuracy: 2)
        done.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
    }

    func testReaderControlsRemainVisibleWhileIdleOrHolding() {
        let app = edgeFixture(reduceMotion: true)
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        let menu = app.buttons["reader.menu"]
        if !menu.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45)).tap() }
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
        let margin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        margin.press(forDuration: 9)
        XCTAssertTrue(menu.exists, "Reader controls must remain visible while touching the page")
        Thread.sleep(forTimeInterval: 5)
        XCTAssertTrue(menu.exists, "Reader controls must remain visible until a real scroll or explicit toggle")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45)).tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 3))
    }

    func testReaderRealVerticalScrollHidesAndRestoresChrome() {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_RECENT": "1"]
        app.launch()
        defer { app.terminate() }
        let menu = app.buttons["reader.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "Fresh entry must be unfocused")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        end.press(forDuration: 0.05, thenDragTo: start, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "Scroll toward the beginning restores chrome")
    }

    func testReaderOrientationLockPreservesHadithAndRestoresPortrait() throws {
        try assertReaderOrientationLock(pageTurn: "slide")
    }

    func testReaderOrientationLockWithCurl() throws {
        try assertReaderOrientationLock(pageTurn: "curl", lockBeforeClosing: true)
    }

    private func tapReaderGutter(in app: XCUIApplication) throws {
        let page = element("reader.page", in: app)
        let frame = page.frame.intersection(app.frame)
        let buttons = page.buttons.allElementsBoundByIndex.map(\.frame)
        let neutralTap = try XCTUnwrap(
            stride(from: 0.25 as CGFloat, through: 0.75, by: 0.05)
                .map { CGPoint(x: frame.midX, y: frame.minY + $0 * frame.height) }
                .first { point in !buttons.contains { $0.insetBy(dx: -4, dy: -4).contains(point) } },
            "Expected a readable part of the page outside any button"
        )
        app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: neutralTap.x - app.frame.minX, dy: neutralTap.y - app.frame.minY)
        ).tap()
    }

    private func assertReaderOrientationLock(pageTurn: String, lockBeforeClosing: Bool = false) throws {
        let device = XCUIDevice.shared
        device.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-A5ContentsNavigationFixture", "-IsolatedReaderFixture", "-reader.pageTransition", pageTurn,
        ]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_CONTINUE": "1"]
        app.launch()
        defer {
            device.orientation = .portrait
            app.terminate()
        }

        func expectLandscape(_ landscape: Bool, after step: String, line: UInt = #line) {
            let predicate = NSPredicate { _, _ in (app.frame.width > app.frame.height) == landscape }
            XCTAssertEqual(
                XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: app)], timeout: 5),
                .completed, "Expected \(landscape ? "landscape" : "portrait") after \(step)", line: line
            )
        }
        func revealControls() throws {
            let menu = app.buttons["reader.menu"]
            if !menu.isHittable {
                try tapReaderGutter(in: app)
            }
            let hittable = NSPredicate { _, _ in menu.isHittable }
            XCTAssertEqual(
                XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hittable, object: menu)], timeout: 3),
                .completed, "A page gutter tap must reveal the reader controls"
            )
        }
        let viewport = app.staticTexts["paging.continueViewport"]
        XCTAssertTrue(viewport.waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["paging.fixtureTransition"].label, pageTurn)
        expectLandscape(false, after: "opening the reader")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        let hadith = try XCTUnwrap(viewport.label.split(separator: "|").first.map(String.init))
        XCTAssertNotEqual(hadith, "1", "The test must leave the first hadith")

        device.orientation = .landscapeLeft
        let corner = app.buttons["reader.corner.orientation"]
        XCTAssertTrue(corner.waitForExistence(timeout: 4))
        corner.tap()
        expectLandscape(true, after: "locking while in landscape")
        device.orientation = .portrait
        expectLandscape(true, after: "holding the device in portrait with the lock on")
        XCTAssertEqual(viewport.label.split(separator: "|").first.map(String.init), hadith)
        XCTAssertTrue(corner.waitForNonExistence(timeout: 5))

        device.orientation = .landscapeLeft
        try revealControls()
        app.buttons["reader.menu"].tap()
        let menuLock = app.buttons["reader.menu.orientation"]
        XCTAssertTrue(menuLock.waitForExistence(timeout: 3))
        if !menuLock.isHittable { app.descendants(matching: .any)["reader.menuStack"].firstMatch.swipeUp() }
        XCTAssertEqual(menuLock.label, "Unlock orientation")
        menuLock.tap()
        device.orientation = .landscapeRight
        expectLandscape(true, after: "unlocking and rotating to landscape")
        device.orientation = .portrait
        expectLandscape(false, after: "rotating to portrait with the lock off")
        XCTAssertEqual(viewport.label.split(separator: "|").first.map(String.init), hadith)

        device.orientation = .landscapeLeft
        expectLandscape(true, after: "rotating to landscape before closing")
        if lockBeforeClosing {
            let menu = app.buttons["reader.menu"]
            XCTAssertTrue(menu.waitForExistence(timeout: 3), "Rotation must preserve visible reader controls")
            if menu.label == "Close reader menu" {
                menu.tap()
                XCTAssertTrue(menuLock.waitForNonExistence(timeout: 3))
            }
            try tapReaderGutter(in: app)
            XCTAssertTrue(menu.waitForNonExistence(timeout: 3), "Only an explicit page tap hides the controls")
            try revealControls()
            XCTAssertEqual(menu.label, "Open reader menu")
            menu.tap()
            XCTAssertTrue(menuLock.waitForExistence(timeout: 3))
            if !menuLock.isHittable { app.descendants(matching: .any)["reader.menuStack"].firstMatch.swipeUp() }
            XCTAssertEqual(menuLock.label, "Lock orientation")
            menuLock.tap()
            XCTAssertEqual(menuLock.label, "Unlock orientation")
        }
        try revealControls()
        let menu = app.buttons["reader.menu"]
        if menu.isHittable, menu.label == "Close reader menu" { menu.tap() }
        let close = app.buttons["reader.close"]
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(viewport.waitForNonExistence(timeout: 5), "Close must dismiss the reader")
        XCTAssertTrue(app.buttons["paging.continue"].isHittable)
        expectLandscape(false, after: "closing the reader while the device is still in landscape")
    }

    func testFooterControlsNavigateCachedEdgesAndChromeKeepsGeometry() {
        let app = edgeFixture()
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        func revealFooter(_ identifier: String) -> XCUIElement {
            let button = app.buttons[identifier]
            for _ in 0..<8 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            XCTAssertTrue(button.isHittable)
            XCTAssertTrue(button.isEnabled)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            return button
        }
        let next = revealFooter("reader.nextPage")
        XCTAssertTrue(next.label.contains("Next page"))
        XCTAssertTrue(next.label.contains("Volume 3"))
        let footerY = next.frame.minY
        let page = element("reader.page", in: app)
        let pageTop = page.frame.minY
        let pageBottom = page.frame.maxY
        let chrome = app.buttons["reader.close"]
        let wasVisible = chrome.exists && chrome.isHittable
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.36)).tap()
        if wasVisible {
            XCTAssertTrue(chrome.waitForNonExistence(timeout: 5))
        } else {
            XCTAssertTrue(chrome.waitForExistence(timeout: 5))
        }
        XCTAssertEqual(page.frame.minY, pageTop, accuracy: 1)
        XCTAssertEqual(page.frame.maxY, pageBottom, accuracy: 1)
        XCTAssertEqual(next.frame.minY, footerY, accuracy: 2, "Reader chrome must not shift footer content")
        next.tap()
        edgeLocation(app, "3:0")
        let previous = revealFooter("reader.previousPage")
        XCTAssertTrue(previous.label.contains("Previous page"))
        XCTAssertTrue(previous.label.contains("Volume 2"))
        previous.tap()
        edgeLocation(app, "2:1")
    }

    func testExplicitVolumeSelectionDuringSlowTurnWins() {
        let app = edgeFixture(interrupt: true)
        defer { app.terminate() }
        edgeLocation(app, "2:1")
        edgeDrag(app, forward: false, slow: true)
        XCTAssertTrue(app.staticTexts["a5.requests"].label.contains("interrupt-select"))
        edgeLocation(app, "3:0")
        Thread.sleep(forTimeInterval: 0.6)
        edgeLocation(app, "3:0")
        XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.label.contains("301"))
    }

    func testVerifiedOfflineReaderTurnsForwardAndBackWithoutLiveReads() {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture", "-forceOfflineReader"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_OFFLINE": "1"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "ready"), object: app.staticTexts["paging.ready"])
                ], timeout: 15) == .completed)
        edgeLocation(app, "2:0")
        XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.label.contains("1"))
        edgeDrag(app, forward: true, slow: true)
        edgeLocation(app, "2:1")
        XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.label.contains("11"))
        XCTAssertTrue(app.buttons["reader.hadithLabel"].firstMatch.label.contains("11"))
        XCTAssertFalse(element("reader.pageLoading", in: app).exists)
        edgeDrag(app, forward: false)
        edgeLocation(app, "2:0")
        XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.label.contains("1"))
        XCTAssertTrue(app.buttons["reader.hadithLabel"].firstMatch.label.contains("1"))
        XCTAssertFalse(app.staticTexts["a5.requests"].label.contains("live-fetch"))
    }

    func testReaderSceneryFollowsVerticalScrollInBothNavigationModes() {
        for nativeCurl in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-A5ContentsNavigationFixture"]
            app.launchEnvironment = [
                "HADITHLY_UI_TESTING": "1", "PAGING_RECENT": "1", "READER_SCENIC_SCROLL": "1",
                "PAGING_NATIVE_CURL": nativeCurl ? "1" : "0",
            ]
            app.launch()
            defer { app.terminate() }
            XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.waitForExistence(timeout: 10))
            let pose = app.staticTexts["reader.scenicPose"]
            XCTAssertTrue(pose.waitForExistence(timeout: 5))
            func screenshot(_ step: String) {
                let image = XCTAttachment(screenshot: app.screenshot())
                image.name = "reader-scene-\(nativeCurl ? "curl" : "strip")-\(step)"
                image.lifetime = .keepAlways
                add(image)
            }
            func move(from: CGFloat, to: CGFloat) {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: from))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: to))
                start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
            }
            func value() -> [Double] { pose.label.split(separator: "|").compactMap { Double($0) } }
            func artwork() -> Double { value().first ?? .nan }
            func header() -> Double {
                let values = value()
                return values.count == 3 ? values[1] : .nan
            }
            func hidden() -> Bool {
                let values = value()
                return values.count == 3 && values[1] <= -values[2] + 1
            }
            let passage = app.staticTexts["reader.arabic"].firstMatch
            let viewport = app.staticTexts["paging.viewport"]
            let volumeHeader = app.descendants(matching: .any)["reader.volumeHeader"].firstMatch
            // Recent-entry fixtures may open at the first hadith rather than the
            // physical scroll start. Establish the full volume header before recording
            // the baseline, not a different reading anchor that merely has zero parallax.
            move(from: 0.45, to: 0.80)
            var previousY: CGFloat?
            var stableSamples = 0
            let actualTop = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in
                    let leadingY = viewport.label.split(separator: "|").first.flatMap { Double($0) } ?? 0
                    guard leadingY > 1, volumeHeader.exists, abs(header()) <= 1, abs(artwork()) <= 1 else {
                        previousY = nil
                        stableSamples = 0
                        return false
                    }
                    let currentY = passage.frame.minY
                    if let previousY, abs(previousY - currentY) <= 1 {
                        stableSamples += 1
                    } else {
                        stableSamples = 0
                    }
                    previousY = currentY
                    return stableSamples >= 2
                }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [actualTop], timeout: 5), .completed)
            let initial = artwork()
            XCTAssertEqual(initial, 0, accuracy: 1)
            XCTAssertEqual(header(), 0, accuracy: 1)
            let initialY = passage.frame.minY
            screenshot("top")
            move(from: 0.70, to: 0.45)
            XCTAssertTrue(
                XCTWaiter.wait(
                    for: [
                        XCTNSPredicateExpectation(
                            predicate: NSPredicate { _, _ in artwork() < initial - 20 }, object: nil
                        )
                    ], timeout: 5) == .completed)
            let down = artwork()
            screenshot("down")
            move(from: 0.45, to: 0.58)
            XCTAssertTrue(
                XCTWaiter.wait(
                    for: [
                        XCTNSPredicateExpectation(
                            predicate: NSPredicate { _, _ in artwork() > down + 15 }, object: nil
                        )
                    ], timeout: 5) == .completed)
            screenshot("reverse")
            for _ in 0..<6 where !hidden() { move(from: 0.80, to: 0.22) }
            XCTAssertTrue(hidden(), "Deep scrolling must move the entire landscape offscreen")
            screenshot("deep-canvas")
            for _ in 0..<8 where hidden() || header() < -1 || artwork() < -1 {
                move(from: 0.22, to: 0.80)
            }
            // Scenic offsets clamp to zero during the elastic overscroll. The actual
            // passage frame must also return to its initial position after the bounce.
            let settledAtTop = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in
                    abs(header()) <= 1 && abs(artwork() - initial) <= 1
                        && abs(passage.frame.minY - initialY) <= 4
                }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [settledAtTop], timeout: 5), .completed)
            XCTAssertEqual(header(), 0, accuracy: 1)
            XCTAssertEqual(artwork(), initial, accuracy: 1)
            XCTAssertEqual(passage.frame.minY, initialY, accuracy: 4)
            screenshot("returned-top")
            XCTAssertEqual(app.staticTexts["paging.page"].label, "0")
        }
    }

    func testInactiveTranslationGrowthPreservesSemanticLanding() {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_RECENT": "1", "PAGING_TRANSLATION_GROWTH": "1"]
        app.launch()
        defer { app.terminate() }
        let translation = app.staticTexts["reader.translation"].firstMatch
        XCTAssertTrue(translation.waitForExistence(timeout: 10))
        XCTAssertEqual(translation.label, "Short private translation.")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 0.8)
        func viewport() -> (fraction: Double, height: Double) {
            let values = app.staticTexts["paging.viewport"].label.split(separator: "|").compactMap { Double($0) }
            XCTAssertEqual(values.count, 2)
            guard values.count == 2, values[1] > 0 else { return (-1, 0) }
            return (-values[0] / values[1], values[1])
        }
        let before = viewport()
        XCTAssertGreaterThan(before.fraction, 0.01)
        edgeDrag(app, forward: true)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "1"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        app.buttons["paging.expandTranslation"].tap()
        edgeDrag(app, forward: false)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "0"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label CONTAINS %@", "Expanded private translation."),
                        object: translation)
                ], timeout: 5) == .completed)
        Thread.sleep(forTimeInterval: 0.8)
        let after = viewport()
        XCTAssertGreaterThan(after.height, before.height)
        XCTAssertEqual(after.fraction, before.fraction, accuracy: 0.005)
    }

    func testQuickSizePreservesScrolledReaderPosition() {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture"]
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "PAGING_CONTINUE": "1", "PAGING_CONTINUE_TALL": "1", "PAGING_QUICK_SIZE": "1",
        ]
        app.launch()
        defer { app.terminate() }
        let geometry = app.staticTexts["paging.continueViewport"]
        XCTAssertTrue(geometry.waitForExistence(timeout: 10))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 0.8)
        func anchor() -> (String, Double) {
            let parts = geometry.label.split(separator: "|")
            guard parts.count == 5, let y = Double(parts[1]), let height = Double(parts[2]), height > 0 else {
                XCTFail("Missing viewport geometry: \(geometry.label)")
                return ("", -1)
            }
            return (String(parts[0]), max(0, -y / height))
        }
        let before = anchor()
        print("QUICK_SIZE_BEFORE \(geometry.label)")
        XCTAssertGreaterThan(before.1, 0.01)
        let menu = app.buttons["reader.menu"]
        if !menu.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap() }
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["reader.menu.settings"].tap()
        let larger = app.buttons["reader.quickSize.larger"]
        XCTAssertTrue(larger.waitForExistence(timeout: 5))
        larger.tap()
        app.buttons["reader.settings.close"].tap()
        Thread.sleep(forTimeInterval: 0.8)
        let after = anchor()
        print("QUICK_SIZE_AFTER \(geometry.label)")
        XCTAssertEqual(after.0, before.0)
        XCTAssertEqual(after.1, before.1, accuracy: 0.005)
    }

    func testContinueRestoresPersistedSemanticPositionForShortAndTallRows() throws {
        func viewport(_ label: String) -> (provider: Substring, fraction: Double)? {
            let fields = label.split(separator: "|", omittingEmptySubsequences: false)
            guard fields.count == 5, fields.allSatisfy({ !$0.isEmpty }),
                let y = Double(fields[1]), y.isFinite,
                let height = Double(fields[2]), height.isFinite, height > 0
            else { return nil }
            let fraction = max(0, -y / height)
            guard fraction.isFinite, fraction < 1 else { return nil }
            return (fields[0], fraction)
        }

        for tall in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-A5ContentsNavigationFixture"]
            app.launchEnvironment = [
                "HADITHLY_UI_TESTING": "1", "PAGING_CONTINUE": "1", "PAGING_CONTINUE_TALL": tall ? "1" : "0",
            ]
            app.launch()
            defer { app.terminate() }
            let geometry = app.staticTexts["paging.continueViewport"]
            XCTAssertTrue(geometry.waitForExistence(timeout: 10))
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: tall ? 0.25 : 0.48))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
            let scrolled = NSPredicate { _, _ in
                guard let row = viewport(geometry.label) else { return false }
                return row.fraction > 0.01
            }
            let partialRow = XCTNSPredicateExpectation(predicate: scrolled, object: geometry)
            XCTAssertEqual(XCTWaiter.wait(for: [partialRow], timeout: 5), .completed, geometry.label)
            let close = app.buttons["reader.close"]
            if !close.exists || !close.isHittable {
                try tapReaderGutter(in: app)
            }
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            close.tap()
            let resume = app.buttons["paging.continue"]
            XCTAssertTrue(resume.waitForExistence(timeout: 5))
            resume.tap()
            let persisted = app.staticTexts["paging.persisted"]
            XCTAssertTrue(persisted.waitForExistence(timeout: 10))
            let savedLabel = persisted.label
            let saved = savedLabel.split(separator: "|", omittingEmptySubsequences: false)
            guard saved.count >= 3, !saved[0].isEmpty, !saved[2].isEmpty,
                let fraction = Double(saved[1]), fraction.isFinite, fraction < 1
            else {
                XCTFail("Invalid persisted position for tall=\(tall): \(savedLabel)")
                continue
            }
            XCTAssertGreaterThan(fraction, 0.01, "The fixture must capture a partial row")
            XCTAssertTrue(geometry.waitForExistence(timeout: 10))
            let ready = app.staticTexts["paging.ready"]
            let landed = NSPredicate { _, _ in
                guard ready.label == "ready", let row = viewport(geometry.label) else { return false }
                return row.provider == saved[0] && abs(row.fraction - fraction) <= 0.01
            }
            let restored = XCTNSPredicateExpectation(predicate: landed, object: geometry)
            XCTAssertEqual(
                XCTWaiter.wait(for: [restored], timeout: 5), .completed,
                "Continue must restore provider and fraction for tall=\(tall): saved=\(savedLabel) viewport=\(geometry.label)"
            )
        }
    }

    func testUnavailableTurnKeepsOutgoingUntilReleased() {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_RECENT": "1", "PAGING_PENDING": "1"]
        app.launch()
        defer { app.terminate() }
        let arabic = app.staticTexts["reader.arabic"].firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["paging.release"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "ready"), object: app.staticTexts["paging.ready"])
                ], timeout: 5) == .completed)
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.5))
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.5))
        right.press(
            forDuration: 0.05, thenDragTo: left, withVelocity: XCUIGestureVelocity(rawValue: 500),
            thenHoldForDuration: 0)
        XCTAssertTrue(element("reader.pendingTurn", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["paging.page"].label, "0")
        XCTAssertFalse(app.staticTexts["a5.requests"].label.contains("turn-animation"))
        XCTAssertTrue(arabic.isHittable, "The outgoing reading text must remain visible while waiting")
        let waiting = XCTAttachment(screenshot: app.screenshot())
        waiting.name = "pending-outgoing-readable"
        waiting.lifetime = .keepAlways
        add(waiting)
        app.buttons["paging.release"].tap()
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "1"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        XCTAssertFalse(element("reader.pendingTurn", in: app).exists)
        let trace = app.staticTexts["a5.requests"].label
        let animation = trace.range(of: "turn-animation")
        let commit = trace.range(of: "turn-commit")
        XCTAssertNotNil(animation)
        XCTAssertNotNil(commit)
        if let animation, let commit { XCTAssertLessThan(animation.lowerBound, commit.lowerBound) }
        let landed = XCTAttachment(screenshot: app.screenshot())
        landed.name = "pending-target-landed"
        landed.lifetime = .keepAlways
        add(landed)
    }

    func testReverseGestureCancelsDelayedTurnWithoutLateLanding() {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_RECENT": "1", "PAGING_PENDING": "1"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["paging.release"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "ready"), object: app.staticTexts["paging.ready"])
                ], timeout: 5) == .completed)
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.5))
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.5))
        right.press(
            forDuration: 0.05, thenDragTo: left, withVelocity: XCUIGestureVelocity(rawValue: 500),
            thenHoldForDuration: 0)
        XCTAssertTrue(element("reader.pendingTurn", in: app).waitForExistence(timeout: 5))
        left.press(
            forDuration: 0.05, thenDragTo: right, withVelocity: XCUIGestureVelocity(rawValue: 500),
            thenHoldForDuration: 0)
        XCTAssertFalse(element("reader.pendingTurn", in: app).exists)
        app.buttons["paging.release"].tap()
        XCTAssertEqual(app.staticTexts["paging.page"].label, "0")
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(
            app.staticTexts["paging.page"].label, "0", "A reversed gesture must fence the delayed destination")
    }

    func testRecentPageReturnKeepsRenderedPosition() {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_RECENT": "1"]
        app.launch()
        defer { app.terminate() }
        let arabic = app.staticTexts["reader.arabic"].firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 10))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 1)
        let before = arabic.frame.minY
        XCTAssertLessThan(before, 0, "The actual reading text must have moved")
        let original = XCTAttachment(screenshot: app.screenshot())
        original.name = "page-A-scrolled"
        original.lifetime = .keepAlways
        add(original)
        app.buttons["paging.recreate"].tap()
        XCTAssertTrue(arabic.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(
            arabic.frame.minY, before, accuracy: 3, "A recreated active page must retain its current-reader position")
        edgeDrag(app, forward: true)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "1"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        let unseen = element("reader.volumeCorner", in: app)
        XCTAssertTrue(unseen.isHittable, "An unseen page starts at its header")
        let unseenY = unseen.frame.minY
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(unseen.frame.minY, unseenY, accuracy: 1, "The incoming header cannot shift after landing")
        edgeDrag(app, forward: false)
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "0"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(arabic.frame.minY, before, accuracy: 3, "Final landing must retain A's rendered text position")
        let returned = XCTAttachment(screenshot: app.screenshot())
        returned.name = "page-A-returned"
        returned.lifetime = .keepAlways
        add(returned)
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let short = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.5))
        left.press(forDuration: 0.1, thenDragTo: short, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertEqual(app.staticTexts["paging.page"].label, "0")
        XCTAssertEqual(arabic.frame.minY, before, accuracy: 3, "A canceled turn retains the active position")
    }

    func testPartialHeaderReturnAndInactiveLayoutChange() {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_RECENT": "1"]
        app.launch()
        defer { app.terminate() }
        let header = element("reader.volumeHeader", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 1)
        let headerY = header.frame.minY
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "partial-header-before"
        capture.lifetime = .keepAlways
        add(capture)
        app.swipeLeft()
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "1"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        app.swipeRight()
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "0"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        XCTAssertEqual(header.frame.minY, headerY, accuracy: 3)
        let returned = XCTAttachment(screenshot: app.screenshot())
        returned.name = "partial-header-returned"
        returned.lifetime = .keepAlways
        add(returned)
        start.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)),
            withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 0.6)
        func normalizedViewport() -> Double {
            let values = app.staticTexts["paging.viewport"].label.split(separator: "|").compactMap { Double($0) }
            XCTAssertEqual(values.count, 2)
            return values.count == 2 ? -values[0] / values[1] : -1
        }
        let expectedOffset = normalizedViewport()
        let beforeHeight = Double(app.staticTexts["paging.viewport"].label.split(separator: "|").last ?? "0") ?? 0
        XCTAssertGreaterThan(expectedOffset, 0.01)
        app.swipeLeft()
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "1"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        app.buttons["paging.grow"].tap()
        app.swipeRight()
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "0"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        Thread.sleep(forTimeInterval: 0.6)
        let afterHeight = Double(app.staticTexts["paging.viewport"].label.split(separator: "|").last ?? "0") ?? 0
        XCTAssertGreaterThan(
            afterHeight, beforeHeight * 1.2, "The fixture must actually reflow to larger bilingual text")
        XCTAssertEqual(
            normalizedViewport(), expectedOffset, accuracy: 0.005,
            "Large bilingual layout changes must preserve the semantic fraction, not stale pixels")
    }

    func testTranslationFontChangePreservesRecentPosition() {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "PAGING_RECENT": "1", "PAGING_FONT_TEST": "1"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["paging.systemFont"].tap()
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)),
            withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 0.6)
        func normalizedViewport() -> Double {
            let values = app.staticTexts["paging.viewport"].label.split(separator: "|").compactMap { Double($0) }
            return values.count == 2 ? -values[0] / values[1] : -1
        }
        let expected = normalizedViewport()
        XCTAssertGreaterThan(expected, 0.01)
        app.swipeLeft()
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "1"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        app.buttons["paging.translationFont"].tap()
        app.swipeRight()
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "0"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(normalizedViewport(), expected, accuracy: 0.005)
    }

    func testTranslationMarginChangePreservesRecentPosition() {
        assertMarginChangePreservesRecentPosition(arabic: false)
    }

    func testArabicMarginChangePreservesRecentPosition() {
        assertMarginChangePreservesRecentPosition(arabic: true)
    }

    func testTranslationTrackingChangePreservesRecentPosition() {
        assertMarginChangePreservesRecentPosition(arabic: false, tracking: true)
    }

    func testTranslationWordSpacingChangePreservesRecentPosition() {
        assertMarginChangePreservesRecentPosition(arabic: false, wordSpacing: true)
    }

    func testTranslationJustificationChangePreservesRecentPosition() {
        assertMarginChangePreservesRecentPosition(arabic: false, justify: true)
    }

    func testArabicJustificationChangePreservesRecentPosition() {
        assertMarginChangePreservesRecentPosition(arabic: true, justify: true)
    }

    private func assertMarginChangePreservesRecentPosition(
        arabic: Bool, tracking: Bool = false, wordSpacing: Bool = false, justify: Bool = false
    ) {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture"]
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "PAGING_RECENT": "1", justify ? "PAGING_JUSTIFY_TEST" : "PAGING_FONT_TEST": "1",
        ]
        if arabic && justify { app.launchEnvironment["PAGING_ARABIC_JUSTIFY"] = "1" }
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["reader.arabic"].firstMatch.waitForExistence(timeout: 10))
        app.buttons[
            justify
                ? "paging.resetJustify"
                : wordSpacing
                    ? "paging.resetTranslationWordSpacing"
                    : tracking
                        ? "paging.resetTranslationTracking"
                        : arabic ? "paging.resetArabicMargin" : "paging.resetTranslationMargin"
        ].tap()
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)),
            withVelocity: .slow, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 0.6)
        func normalizedViewport() -> Double {
            let values = app.staticTexts["paging.viewport"].label.split(separator: "|").compactMap { Double($0) }
            return values.count == 2 ? -values[0] / values[1] : -1
        }
        let expected = normalizedViewport()
        XCTAssertGreaterThan(expected, 0.01)
        app.swipeLeft()
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "1"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        app.buttons[
            justify
                ? "paging.justify"
                : wordSpacing
                    ? "paging.translationWordSpacing"
                    : tracking
                        ? "paging.translationTracking" : arabic ? "paging.arabicMargin" : "paging.translationMargin"
        ].tap()
        app.swipeRight()
        XCTAssertTrue(
            XCTWaiter.wait(
                for: [
                    XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@", "0"), object: app.staticTexts["paging.page"])
                ], timeout: 5) == .completed)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(normalizedViewport(), expected, accuracy: 0.005)
        if tracking { app.buttons["paging.resetTranslationTracking"].tap() }
        if wordSpacing { app.buttons["paging.resetTranslationWordSpacing"].tap() }
        if justify { app.buttons["paging.resetJustify"].tap() }
    }

    func testGuestSavingNoteUndoAndSavedReaderReturn() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-A5ContentsNavigationFixture", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL",
        ]
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "A5_LOCALE": "en", "A5_CONTROLS_ONLY": "1", "A5_CORE_SAVED": "1",
        ]
        app.launch()
        defer { app.terminate() }
        let arabic = app.staticTexts["reader.arabic"].firstMatch
        XCTAssertTrue(arabic.waitForExistence(timeout: 10))
        arabic.press(forDuration: 0.8)
        app.buttons["reader.bookmark"].tap()
        XCTAssertTrue(element("reader.savedBookmark", in: app).waitForExistence(timeout: 5))
        arabic.press(forDuration: 0.8)
        app.buttons["reader.favorite"].tap()
        XCTAssertTrue(element("reader.savedFavorite", in: app).waitForExistence(timeout: 5))
        arabic.press(forDuration: 0.8)
        app.buttons["reader.note"].tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.typeText("Private %@ note اسم")
        app.buttons["note.save"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        XCTAssertTrue(element("reader.savedNote", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["a5.savedState"].label, "b:1|f:1|n:1|rows:1|note:Private %@ note اسم")
        arabic.press(forDuration: 0.8)
        app.buttons["reader.bookmark"].tap()
        if app.buttons["Remove"].waitForExistence(timeout: 1) { app.buttons["Remove"].tap() }
        let undo = app.buttons["saved.undoButton"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        undo.tap()
        XCTAssertTrue(element("reader.savedBookmark", in: app).waitForExistence(timeout: 5))
        if !app.buttons["reader.close"].isHittable { arabic.tap() }
        app.buttons["reader.close"].tap()
        let saved = app.staticTexts["Original %@ 57"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        saved.tap()
        XCTAssertTrue(app.buttons["a5.releaseTarget"].waitForExistence(timeout: 5))
        app.buttons["a5.releaseTarget"].tap()
        let target = app.buttons.matching(identifier: "reader.hadithLabel").matching(
            NSPredicate(format: "label CONTAINS '57'")
        ).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        XCTAssertTrue(target.isHittable)
        XCTAssertTrue(app.staticTexts["a5.savedState"].label.contains("Private %@ note اسم"))
    }

    func testProgressControlsPreserveFifteenLocaleBindings() {
        for locale in ["en", "ar", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es-419", "pt-BR", "sw", "hi", "bn"]
        {
            let app = XCUIApplication()
            app.launchArguments = [
                "-A5ContentsNavigationFixture", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL",
            ]
            app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "A5_LOCALE": locale, "A5_CONTROLS_ONLY": "1"]
            app.launch()
            let progress = element("reader.unfocusedProgress", in: app)
            XCTAssertTrue(progress.waitForExistence(timeout: 10))
            let page = app.buttons["reader.jump.openPage"]
            XCTAssertTrue(page.waitForExistence(timeout: 5))
            XCTAssertTrue(page.label.contains(3.formatted(.number.locale(Locale(identifier: locale)))))
            let viewport = element("reader.page", in: app)
            XCTAssertLessThan(viewport.frame.minY, progress.frame.minY)
            let source = element("reader.volumeCorner", in: app)
            XCTAssertTrue(source.label.contains("Original %@ مصدر"))
            if source.isHittable { XCTAssertGreaterThanOrEqual(source.frame.minY, progress.frame.maxY) }
            app.terminate()
        }
    }

    func testTranslationSizeChangesActualReaderText() {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ReaderTypeFixture"]
        app.launchEnvironment["HADITHLY_UI_TESTING"] = "1"
        app.launch()
        defer { app.terminate() }
        let text = app.staticTexts["reader.translation"]
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        app.buttons["a5.type.small"].tap()
        let small = text.frame.height
        let metadata = ["reader.volumeHeader", "reader.volumeCorner", "reader.chapterHeader", "reader.narrator"].map {
            element($0, in: app)
        }
        XCTAssertTrue(metadata.allSatisfy(\.exists))
        let smallMetadata = metadata.map { $0.frame.height }
        let smallCapture = XCTAttachment(screenshot: app.screenshot())
        smallCapture.name = "a5-type-14"
        smallCapture.lifetime = .keepAlways
        add(smallCapture)
        app.buttons["a5.type.large"].tap()
        XCTAssertEqual(app.staticTexts["a5.type.value"].label, "22.0")
        let largeCapture = XCTAttachment(screenshot: app.screenshot())
        largeCapture.name = "a5-type-22"
        largeCapture.lifetime = .keepAlways
        add(largeCapture)
        let grows = NSPredicate { _, _ in text.frame.height > small + 2 }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: grows, object: nil)], timeout: 5), .completed,
            "Actual reader translation ignores selected type size: 14=\(small), 22=\(text.frame)")
        for (element, height) in zip(metadata, smallMetadata) {
            XCTAssertGreaterThan(element.frame.height, height, element.identifier)
        }
        XCTAssertEqual(text.label, "Controlled original %@ text 57")
    }

    func testGoOwnsTargetWhilePrefetchIsInFlight() { goJourney(locale: "en", large: false) }

    func testGoAtLargeTextInRTLAndLongLocales() {
        for locale in ["ar", "ur", "ru", "bn"] { goJourney(locale: locale, large: true, controls: true) }
    }

    func testGoThenCloseReturnsWithoutRetargeting() { goJourney(locale: "en", large: false, returning: true) }

    func testTopControlsDoNotOverlapAtLargeText() { goJourney(locale: "ar", large: true, controls: true) }

    private func goJourney(locale: String, large: Bool, returning: Bool = false, controls: Bool = false) {
        let app = XCUIApplication()
        app.launchArguments = ["-A5ContentsNavigationFixture"]
        if large {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launchEnvironment = [
            "HADITHLY_UI_TESTING": "1", "A5_LOCALE": locale, "A5_LARGE_TEXT": large ? "1" : "0",
            "A5_RETURN": returning ? "1" : "0",
        ]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["a5.release"].waitForExistence(timeout: 10))
        let menu = app.buttons["reader.menu"]
        if !menu.isHittable {
            element("reader.page", in: app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        }
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["reader.menu.contents"].tap()
        let jump = app.textFields["reader.contents.jump"]
        XCTAssertTrue(jump.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Original %@ مصدر"].firstMatch.exists)
        XCTAssertFalse(app.buttons["reader.contents.jumpGo"].isEnabled)
        jump.tap()
        jump.typeText("abc")
        tapSettledGo(in: app)
        let invalid = element("reader.contents.jumpError", in: app).waitForExistence(timeout: 5)
        let diagnostic = XCTAttachment(screenshot: app.screenshot())
        diagnostic.name = "a5-invalid-" + locale
        diagnostic.lifetime = .keepAlways
        add(diagnostic)
        XCTAssertTrue(
            invalid,
            "Input: \(jump.value ?? "nil"); Go: \(app.buttons["reader.contents.jumpGo"].debugDescription); Trace: "
                + app.staticTexts["a5.requests"].label)
        XCTAssertEqual(app.staticTexts["a5.requests"].label, "prefetch|submit:abc")
        jump.tap()
        jump.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "57")
        tapSettledGo(in: app)
        XCTAssertTrue(jump.waitForNonExistence(timeout: 5), "Go did not dismiss Contents")
        XCTAssertTrue(app.buttons["a5.releaseTarget"].waitForExistence(timeout: 5))
        app.buttons["a5.release"].tap()
        XCTAssertEqual(app.staticTexts["a5.loading"].label, "loading:true")
        app.buttons["a5.releaseTarget"].tap()
        let target = app.buttons.matching(identifier: "reader.hadithLabel").matching(
            NSPredicate(format: "label CONTAINS '57'")
        ).firstMatch
        let landed = target.waitForExistence(timeout: 10)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "a5-go-landing-" + locale
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(landed, "Go lost target 57. Requests: " + app.staticTexts["a5.requests"].label)
        XCTAssertTrue(target.isHittable)
        XCTAssertTrue(app.frame.contains(target.frame))
        let trace = app.staticTexts["a5.requests"].label
        XCTAssertEqual(trace.components(separatedBy: "jump:57").count - 1, 1)
        XCTAssertTrue(trace.contains("dismissed"))
        if controls {
            if !app.buttons["reader.close"].isHittable {
                app.staticTexts["reader.arabic"].firstMatch.tap()
            }
            let pills = element("reader.unfocusedProgress", in: app)
            XCTAssertTrue(pills.waitForExistence(timeout: 5))
            let corner = element("reader.volumeCorner", in: app)
            let capture = XCTAttachment(screenshot: app.screenshot())
            capture.name = "a5-controls-" + locale
            capture.lifetime = .keepAlways
            add(capture)
            let viewport = element("reader.page", in: app)
            XCTAssertLessThan(
                viewport.frame.minY, pills.frame.minY, "Reader viewport must extend behind floating controls")
            if corner.isHittable {
                XCTAssertLessThanOrEqual(pills.frame.maxY, corner.frame.minY, "Visible source overlaps progress")
            }
            XCTAssertGreaterThanOrEqual(
                target.frame.minY + 0.5, pills.frame.maxY, "Navigation target must clear floating controls")
            XCTAssertGreaterThanOrEqual(pills.frame.height, 44, "Scaled caption must fit its progress capsule")
            let headerBefore = target.frame
            let arabic = app.staticTexts["reader.arabic"].firstMatch
            arabic.tap()
            XCTAssertTrue(app.buttons["reader.close"].waitForNonExistence(timeout: 5))
            XCTAssertTrue(target.exists)
            XCTAssertEqual(target.frame.minY, headerBefore.minY, accuracy: 1, "Focus must preserve the reading anchor")
            arabic.tap()
            XCTAssertTrue(app.buttons["reader.close"].waitForExistence(timeout: 5))
            XCTAssertEqual(
                target.frame.minY, headerBefore.minY, accuracy: 1, "Revealing controls must preserve the reading anchor"
            )
        }
        if returning {
            if !app.buttons["reader.close"].isHittable {
                app.staticTexts["reader.arabic"].firstMatch.tap()
            }
            XCTAssertTrue(target.isHittable)
            app.buttons["reader.close"].tap()
            XCTAssertTrue(app.staticTexts["a5.returned"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["a5.returned"].isHittable)
        }
    }

    private func tapSettledGo(in app: XCUIApplication) {
        let go = app.buttons["reader.contents.jumpGo"]
        var previous = CGRect.null
        var stableSince = Date()
        let stable = NSPredicate { _, _ in
            let frame = go.frame
            if frame != previous {
                previous = frame
                stableSince = Date()
                return false
            }
            return go.isHittable && Date().timeIntervalSince(stableSince) >= 0.5
        }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: stable, object: nil)], timeout: 5), .completed)
        go.tap()
    }

    // MARK: - Fixture: chapters render from source-provided data

    func testContentsGuidanceAndValidationLocalizeAtRuntime() {
        for (locale, hint, error, title, volumes) in [
            ("ar", "انتقل إلى رقم حديث، مثل 57.", "أدخل رقم حديث مثل 57 أو 4.5.", "المحتويات", "المجلدات"),
            (
                "ru", "Перейти к номеру хадиса, например 57.", "Введите номер хадиса, например 57 или 4.5.",
                "Содержание", "ТОМА"
            ),
            (
                "kk", "Хадис нөміріне өту, мысалы 57.", "57 немесе 4.5 сияқты хадис нөмірін енгізіңіз.", "Мазмұны",
                "ТОМДАР"
            ),
            (
                "id", "Lompat ke nomor hadis, misalnya 57.", "Masukkan nomor hadis seperti 57 atau 4.5.", "Daftar isi",
                "VOLUME"
            ),
            ("en", "Jump to a hadith number, e.g. 57.", "Enter a hadith number like 57 or 4.5.", "Contents", "Volumes"),
            (
                "ky", "Хадис номерине өтүңүз, мисалы 57.", "57 же 4.5 сыяктуу хадис номерин киргизиңиз.", "Мазмун",
                "ТОМДОР"
            ),
            (
                "uz", "Hadis raqamiga o‘ting, masalan 57.", "57 yoki 4.5 kabi hadis raqamini kiriting.", "Mundarija",
                "JILDLAR"
            ),
            (
                "tr", "Hadis numarasına git, örneğin 57.", "57 veya 4.5 gibi bir hadis numarası girin.", "İçindekiler",
                "CİLTLER"
            ),
            ("ur", "حدیث نمبر پر جائیں، مثلاً 57۔", "57 یا 4.5 جیسا حدیث نمبر درج کریں۔", "فہرستِ مضامین", "جلدیں"),
            (
                "fr", "Aller au numéro de hadith, par exemple 57.", "Saisissez un numéro de hadith comme 57 ou 4.5.",
                "Sommaire", "TOMES"
            ),
            (
                "es-419", "Ir al número de hadiz, por ejemplo, 57.", "Ingresa un número de hadiz como 57 o 4.5.",
                "Contenido", "VOLÚMENES"
            ),
            (
                "pt-BR", "Ir para o número do hadith, por exemplo, 57.", "Digite um número de hadith como 57 ou 4.5.",
                "Conteúdo", "TOMOS"
            ),
            (
                "sw", "Nenda kwenye nambari ya hadithi, kwa mfano 57.", "Weka nambari ya hadithi kama 57 au 4.5.",
                "Yaliyomo", "JUZUU"
            ),
            ("hi", "हदीस संख्या पर जाएँ, जैसे 57।", "57 या 4.5 जैसा हदीस नंबर दर्ज करें।", "विषय-सूची", "खंड"),
            ("bn", "হাদিস নম্বরে যান, যেমন ৫৭।", "57 বা 4.5-এর মতো হাদিস নম্বর লিখুন।", "সূচিপত্র", "খণ্ড"),
        ] {
            let app = XCUIApplication()
            app.launchArguments = ["-R5ContentsFixture"]
            app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "R5_LOCALE": locale]
            app.launch()
            XCTAssertTrue(app.staticTexts[hint].waitForExistence(timeout: timeout))
            XCTAssertEqual(element("reader.contents.title", in: app).label, title)
            XCTAssertTrue(app.staticTexts[volumes].exists)
            let jump = field("reader.contents.jump", in: app)
            jump.tap()
            jump.typeText("abc")
            element("reader.contents.jumpGo", in: app).tap()
            XCTAssertTrue(app.staticTexts[error].waitForExistence(timeout: timeout))
            XCTAssertTrue(jump.exists)
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "contents-validation-" + locale
            attachment.lifetime = .keepAlways
            add(attachment)
            app.terminate()
        }
    }

    func testContentsShowsChaptersAndJumpField() {
        let app = launchContentsFixture()
        XCTAssertTrue(field("reader.contents.jump", in: app).waitForExistence(timeout: timeout))
        // Volume 1 starts expanded (it holds the selected volume): its
        // source-provided chapters render with counts, and the arabic
        // subtitle appears only where present and different.
        XCTAssertTrue(element("reader.contents.chapter.1.1", in: app).waitForExistence(timeout: timeout))
        XCTAssertTrue(element("reader.contents.chapter.1.6", in: app).exists)
        XCTAssertTrue(app.staticTexts["كتاب بدء الوحي"].exists)
        XCTAssertTrue(app.staticTexts["1. Revelation"].exists)
        XCTAssertFalse(app.buttons["Open from the start"].exists)
        // Volume 2 has no chapters entry content: it renders as a plain
        // volume row exactly like the pre-R5 sheet.
        XCTAssertTrue(element("reader.volume.2", in: app).waitForExistence(timeout: timeout))
    }

    func testContentsJumpRejectsMalformedInputInline() {
        let app = launchContentsFixture()
        let jump = field("reader.contents.jump", in: app)
        XCTAssertTrue(jump.waitForExistence(timeout: timeout))
        jump.tap()
        jump.typeText("abc")
        element("reader.contents.jumpGo", in: app).tap()
        XCTAssertTrue(element("reader.contents.jumpError", in: app).waitForExistence(timeout: timeout))
        // The sheet stays open on malformed input.
        XCTAssertTrue(field("reader.contents.jump", in: app).exists)
        XCTAssertFalse(element("r5.dismissed", in: app).exists)
    }

    func testContentsJumpAcceptsWellFormedInput() {
        let app = launchContentsFixture()
        let jump = field("reader.contents.jump", in: app)
        XCTAssertTrue(jump.waitForExistence(timeout: timeout))
        jump.tap()
        jump.typeText("57")
        element("reader.contents.jumpGo", in: app).tap()
        XCTAssertTrue(element("r5.dismissed", in: app).waitForExistence(timeout: timeout))
    }

    func testContentsChapterTapDismisses() {
        let app = launchContentsFixture()
        let chapter = element("reader.contents.chapter.1.1", in: app)
        XCTAssertTrue(chapter.waitForExistence(timeout: timeout))
        chapter.tap()
        XCTAssertTrue(element("r5.dismissed", in: app).waitForExistence(timeout: timeout))
    }

    func testContentsVolumeNameTogglesChaptersAndKeepsVolumeStartReachable() {
        let app = launchContentsFixture()
        let volume = app.buttons.matching(identifier: "reader.volume.1").firstMatch
        XCTAssertTrue(volume.waitForExistence(timeout: timeout))
        let start = app.buttons["reader.contents.volumeStart.1"]
        XCTAssertTrue(start.exists)
        volume.tap()
        XCTAssertFalse(start.exists)
        volume.tap()
        XCTAssertTrue(start.waitForExistence(timeout: timeout))
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "contents-expanded"
        capture.lifetime = .keepAlways
        add(capture)
        start.tap()
        XCTAssertTrue(element("r5.dismissed", in: app).waitForExistence(timeout: timeout))
    }

    func testContentsKeepsSourceNumbersAndDoesNotRepeatLocalizedGenericTitle() {
        let app = XCUIApplication()
        app.launchArguments = ["-R5ContentsFixture"]
        app.launchEnvironment = ["HADITHLY_UI_TESTING": "1", "R5_SPARSE_VOLUMES": "1", "R5_ARABIC_ONLY": "1"]
        app.launch()
        let source = app.buttons.matching(identifier: "reader.volume.3").firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: timeout))
        XCTAssertTrue(source.label.contains("\(3.formatted(.number.locale(Locale(identifier: "ar")))). Prayer"))
        let generic = app.buttons.matching(identifier: "reader.volume.7").firstMatch
        XCTAssertTrue(generic.exists)
        XCTAssertFalse(generic.label.contains(". "), "The localized generic title already includes its source number")
    }

    // MARK: - Live: real reader against development Convex

    func testConvexCostColdLaunchLibraryAndTenPageMoves() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        let started = Date()
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Library"].tap()
        let collection = app.buttons["library.collection.bukhari"]
        XCTAssertTrue(collection.waitForExistence(timeout: 30))
        collection.tap()
        XCTAssertTrue(element("reader.page", in: app).waitForExistence(timeout: 30))
        func showProgress() {
            let progress = element("reader.unfocusedProgress", in: app)
            if !progress.waitForExistence(timeout: 1) {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            XCTAssertTrue(progress.waitForExistence(timeout: 10))
        }
        for step in 1...10 {
            showProgress()
            let progress = element("reader.unfocusedProgress", in: app)
            XCTAssertTrue(progress.waitForExistence(timeout: 10))
            let page = app.buttons["reader.jump.openPage"]
            let previousLabel = page.label
            app.swipeLeft()
            XCTAssertTrue(progress.waitForNonExistence(timeout: 10))
            showProgress()
            let changed = NSPredicate { _, _ in page.exists && page.label != previousLabel }
            expectation(for: changed, evaluatedWith: nil)
            waitForExpectations(timeout: 30)
            print("COST_JOURNEY_STEP \(step)")
        }
        let formatter = ISO8601DateFormatter()
        let record: [String: Any] = [
            "platform": "ios", "startedAtUtc": formatter.string(from: started),
            "endedAtUtc": formatter.string(from: Date()), "pageMoves": 10, "locale": "en",
            "auth": "fresh simulator guest", "automaticGeneration": false,
        ]
        let data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
        print("COST_JOURNEY_JSON " + String(decoding: data, as: UTF8.self))
    }

    func testConvexCostContentsJumpWithGenerationOff() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarding.completed", "YES", "-AppleLanguages", "(en)"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Library"].tap()
        let collection = app.buttons["library.collection.bukhari"]
        XCTAssertTrue(collection.waitForExistence(timeout: 30))
        collection.tap()
        XCTAssertTrue(element("reader.page", in: app).waitForExistence(timeout: 30))
        revealChrome(app)
        app.buttons["reader.menu"].tap()
        let contents = app.buttons["reader.menu.contents"]
        XCTAssertTrue(contents.waitForExistence(timeout: 10))
        contents.tap()
        let jump = field("reader.contents.jump", in: app)
        XCTAssertTrue(jump.waitForExistence(timeout: 10))
        XCTAssertTrue(element("reader.volume.1", in: app).waitForExistence(timeout: 10))
        jump.tap()
        jump.typeText("57")
        tapSettledGo(in: app)
        XCTAssertTrue(jump.waitForNonExistence(timeout: 10))
        let target = app.buttons.matching(identifier: "reader.hadithLabel")
            .matching(NSPredicate(format: "label CONTAINS '57'")).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 30), "Live contents jump did not reach Hadith 57")
    }

    /// Opens Bukhari live, jumps to Hadith 57 through the contents field,
    /// and proves the quiet page (no ellipsis), the grade dot plus source
    /// label, the long-press menu with its gating, and tap-to-toggle
    /// chrome with the context menu present.
    func testLiveContentsJumpAndHadithMenus() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Library"].tap()
        let collection = app.buttons["library.collection.bukhari"]
        XCTAssertTrue(collection.waitForExistence(timeout: 20))
        collection.tap()
        XCTAssertTrue(element("reader.page", in: app).waitForExistence(timeout: 30))

        revealChrome(app)
        app.buttons["reader.menu"].tap()
        let contentsCard = app.buttons["reader.menu.contents"]
        XCTAssertTrue(contentsCard.waitForExistence(timeout: timeout), "reader menu never opened")
        contentsCard.tap()
        let jump = field("reader.contents.jump", in: app)
        XCTAssertTrue(jump.waitForExistence(timeout: timeout), "Contents sheet never opened")
        // Pre-R5 cached outline: volumes render exactly as before.
        XCTAssertTrue(element("reader.volume.1", in: app).waitForExistence(timeout: timeout))
        jump.tap()
        jump.typeText("57")
        element("reader.contents.jumpGo", in: app).tap()

        // The jump lands through the same path as canonical links: the
        // target hadith's top header (`[Bukhari – 57]`, VoiceOver label
        // "Bukhari – 57, Sahih") is on screen.
        let headers = app.buttons.matching(identifier: "reader.hadithLabel")
        let target = headers.matching(NSPredicate(format: "label CONTAINS '57'")).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 30), "Jump to Hadith 57 never landed")

        // Slice A: the ellipsis is gone with no visual replacement. Every
        // block carries one top header with its grade dot and label; the
        // bottom compact label and the dim bare-number marker are gone.
        XCTAssertFalse(app.buttons["reader.moreActions"].exists, "ellipsis must be deleted")
        XCTAssertFalse(
            app.descendants(matching: .any).matching(identifier: "reader.hadithMarker").firstMatch.exists,
            "bare-number marker must be deleted"
        )
        XCTAssertTrue(
            app.buttons["reader.hadithLabel"].firstMatch.waitForExistence(timeout: timeout),
            "top hadith header never rendered"
        )

        // Long-press is the only sighted path to actions: the full menu
        // with Report gated out in English (no loaded non-English
        // translation exists here).
        let arabic = app.staticTexts["reader.arabic"].firstMatch
        scrollUntilHittable(arabic, in: app)
        arabic.press(forDuration: 1.0)
        for identifier in [
            "reader.bookmark", "reader.favorite", "reader.note",
            "reader.copy", "reader.share", "reader.suggestTranslation",
        ] {
            XCTAssertTrue(
                app.buttons[identifier].firstMatch.waitForExistence(timeout: timeout),
                "long-press menu missing \(identifier)"
            )
        }
        XCTAssertFalse(
            app.buttons["reader.reportTranslation"].firstMatch.exists,
            "Report must stay gated without a loaded non-English translation"
        )
        app.buttons["reader.copy"].firstMatch.tap()

        // The menu opens identically from any block; Share travels with it.
        scrollUntilHittable(arabic, in: app)
        arabic.press(forDuration: 1.0)
        XCTAssertTrue(
            app.buttons["reader.bookmark"].firstMatch.waitForExistence(timeout: timeout),
            "long-press menu never appeared"
        )
        XCTAssertTrue(app.buttons["reader.share"].firstMatch.exists, "long-press menu missing Share")
        app.tap()

        // Tap-to-toggle chrome and paging still work with menus present.
        revealChrome(app)
        XCTAssertTrue(app.buttons["reader.close"].isHittable, "chrome never revealed on tap")
    }

    // MARK: - Helpers

    private func launchContentsFixture() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-R5ContentsFixture"]
        app.launchEnvironment["HADITHLY_UI_TESTING"] = "1"
        app.launch()
        return app
    }

    private func revealChrome(_ app: XCUIApplication) {
        if !app.buttons["reader.close"].isHittable {
            element("reader.page", in: app).tap()
        }
    }

    private func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 where !element.isHittable {
            app.swipeUp()
        }
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func field(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.textFields.matching(identifier: identifier).firstMatch
    }
}
