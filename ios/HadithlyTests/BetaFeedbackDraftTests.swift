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

    func testEmailDraftContainsOnlyMessageAndBuild() throws {
        let message = "عربي & Русский + Kazakh? #1"
        let draft = BetaFeedbackDraft(text: "  \(message)\n", info: [
            "CFBundleShortVersionString": "0.1.1",
            "CFBundleVersion": "39",
            "ClerkPublishableKey": "unexpected-private-value",
            "ConvexURL": "https://unexpected.example",
        ])
        let url = try XCTUnwrap(draft.mailURL(to: "support@hadithly.app"))
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.scheme, "mailto")
        XCTAssertEqual(parts.path, "support@hadithly.app")
        XCTAssertEqual(parts.queryItems, [
            URLQueryItem(name: "subject", value: "Hadithly beta feedback"),
            URLQueryItem(name: "body", value: "\(message)\r\n\r\nHadithly 0.1.1 (39)"),
        ])
        XCTAssertTrue(url.absoluteString.contains("%2B"))
    }

    func testWhitespaceAndOversizedDraftsStayBounded() {
        XCTAssertNil(BetaFeedbackDraft(text: " \n ", info: nil).mailURL(to: "support@hadithly.app"))
        let draft = BetaFeedbackDraft(text: String(repeating: "👨🏽‍💻", count: 1_050), info: nil)
        XCTAssertEqual(draft.text.count, BetaFeedbackDraft.maximumCharacters)
    }
}
