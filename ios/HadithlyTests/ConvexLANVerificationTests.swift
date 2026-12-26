import Foundation
import XCTest

@testable import Hadithly

final class ConvexLANVerificationTests: XCTestCase {

    func testBackendEndpointRejectsPlaceholdersWithoutRejectingDevelopmentHosts() {
        let cases = [
            ("https://example.invalid", false),
            ("https://a.EXAMPLE.INVALID.", false),
            ("https://invalid", false),
            ("https://invalid.example", true),
            ("http://127.0.0.1:3210", true),
            ("https://deployment.convex.cloud", true),
            ("https://", false),
            ("file:///tmp", false),
            ("", false),
        ]
        for (endpoint, expected) in cases {
            XCTAssertEqual(AppConfig.hasBackendEndpoint(endpoint), expected, endpoint)
        }
    }

    func testLanguageRequestHostedClientRequiresExplicitTrustedOrigin() {
        let valid = "https://deployment.convex.cloud"
        XCTAssertTrue(LanguageRequestTransport.hostedAvailable(configured: valid, enabled: true))
        XCTAssertFalse(LanguageRequestTransport.hostedAvailable(configured: valid, enabled: false))
        for invalid in [
            nil, "", "http://deployment.convex.cloud", "https://deployment.convex.cloud.evil.example",
            "https://example.invalid", "https://deployment.convex.cloud:443", "https://deployment.convex.cloud/path",
            "https://user@deployment.convex.cloud", "https://deployment.convex.cloud?x=1",
        ] {
            XCTAssertFalse(LanguageRequestTransport.hostedAvailable(configured: invalid, enabled: true))
        }
    }

    func testLanguageRequestPickerOffersOnlyUnrestrictedExplicitContexts() {
        XCTAssertTrue(
            LanguageRequestTransport.pickerPermits(
                unrestricted: true, completed: false,
                websitePreview: false, onboarding: false, settings: true))
        XCTAssertTrue(
            LanguageRequestTransport.pickerPermits(
                unrestricted: true, completed: false,
                websitePreview: false, onboarding: true, settings: false))
        XCTAssertFalse(
            LanguageRequestTransport.pickerPermits(
                unrestricted: false, completed: false,
                websitePreview: false, onboarding: false, settings: true))
        XCTAssertFalse(
            LanguageRequestTransport.pickerPermits(
                unrestricted: true, completed: true,
                websitePreview: false, onboarding: true, settings: false))
        XCTAssertFalse(
            LanguageRequestTransport.pickerPermits(
                unrestricted: true, completed: false,
                websitePreview: false, onboarding: false, settings: false))
    }

    func testLanguageRequestTimeoutAndDismissalRejectLateCompletion() {
        var fence = LanguageRequestSendAttempt()
        let timedOut = fence.begin()
        XCTAssertTrue(fence.finish(timedOut))
        let retry = fence.begin()
        XCTAssertFalse(fence.finish(timedOut))
        fence.cancel()
        XCTAssertFalse(fence.finish(retry))
        let fresh = fence.begin()
        XCTAssertTrue(fence.finish(fresh))
        XCTAssertFalse(fence.finish(fresh))
    }

    func testPhysicalDebugBuildReadsFromPrivateLAN() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Requires an iPhone connected to the Mac's local network")
        #else
        let config = AppConfig()
        guard let base = URL(string: config.convexURL),
            base.scheme == "http",
            let host = base.host,
            Self.isPrivateIPv4(host)
        else {
            throw XCTSkip("Set the Debug Convex URL to the Mac's private IPv4 address")
        }

        var request = URLRequest(url: base.appending(path: "api/query"), timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "path": "hadiths:resolveCanonicalLink",
            "args": ["collectionSlug": "bukhari", "providerHadithId": "57"],
        ])

        let (data, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        XCTAssertEqual(reply.status, "success")
        XCTAssertEqual(reply.value.status, "resolved")
        XCTAssertEqual(reply.value.providerHadithId, "57")
        #endif
    }

    private struct Reply: Decodable {
        struct Value: Decodable {
            let status: String
            let providerHadithId: String
        }

        let status: String
        let value: Value
    }

    private static func isPrivateIPv4(_ host: String) -> Bool {
        let components = host.split(separator: ".", omittingEmptySubsequences: false)
        let octets = components.compactMap { UInt8($0) }
        guard components.count == 4, octets.count == 4 else { return false }
        return octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
    }
}
