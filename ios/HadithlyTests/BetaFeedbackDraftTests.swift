import Foundation
import XCTest

@testable import Hadithly

final class BetaFeedbackDraftTests: XCTestCase {
    func testSettingsSkipsCaptureAndShakeUsesItOnce() {
        var captures = 0
        func capture() -> String? {
            captures += 1
            return "screen"
        }
        let manual = FeedbackAttachment(.settings, capture: capture)
        XCTAssertNil(manual.image)
        XCTAssertEqual(captures, 0)
        let shake = FeedbackAttachment(.shake, capture: capture)
        XCTAssertEqual(shake.image, "screen")
        shake.clear()
        XCTAssertNil(shake.image)
        XCTAssertEqual(captures, 1)
    }

    func testOnlyCurrentSelectionCanAttach() {
        let first = FeedbackAttachment<String>(.settings) { nil }
        let old = first.begin()
        first.clear()
        first.finish(old, image: "late")
        XCTAssertNil(first.image)
        let reopened = FeedbackAttachment<String>(.settings) { nil }
        let current = reopened.begin()
        reopened.finish(old, image: "previous draft")
        XCTAssertNil(reopened.image)
        reopened.finish(current, image: "chosen")
        XCTAssertEqual(reopened.image, "chosen")
        reopened.clear()
        reopened.finish(current, image: "removed")
        XCTAssertNil(reopened.image)
        reopened.finish(reopened.begin(), image: nil)
        XCTAssertTrue(reopened.failed)
        reopened.clear()
        XCTAssertFalse(reopened.failed)
    }

    func testOnlyExternalBetaEnablesFeedback() {
        XCTAssertTrue(BetaFeedbackDraft.isEnabled(in: ["HadithlyReleaseChannel": "external-beta"]))
        XCTAssertFalse(BetaFeedbackDraft.isEnabled(in: ["HadithlyReleaseChannel": "production"]))
        XCTAssertFalse(BetaFeedbackDraft.isEnabled(in: ["HadithlyReleaseChannel": "external-beta-preview"]))
        XCTAssertFalse(BetaFeedbackDraft.isEnabled(in: nil))
    }

    func testEmailDraftContainsOnlyMessageAndBuild() {
        let message = "عربي & Русский + Kazakh? #1"
        let draft = BetaFeedbackDraft(
            text: "  \(message)\n",
            info: [
                "CFBundleShortVersionString": "0.1.1",
                "CFBundleVersion": "39",
                "ClerkPublishableKey": "unexpected-private-value",
                "ConvexURL": "https://unexpected.example",
            ])
        XCTAssertEqual(draft.body, "\(message)\r\n\r\nHadithly 0.1.1 (39)")
        XCTAssertTrue(draft.canOpen)
    }

    func testWhitespaceAndOversizedDraftsStayBounded() {
        XCTAssertFalse(BetaFeedbackDraft(text: " \n ", info: nil).canOpen)
        let draft = BetaFeedbackDraft(text: String(repeating: "👨🏽‍💻", count: 1_050), info: nil)
        XCTAssertEqual(draft.text.count, BetaFeedbackDraft.maximumCharacters)
    }
}
