import Foundation
import XCTest

@testable import Hadithly

final class BetaFeedbackDraftTests: XCTestCase {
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
