import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import Hadithly

final class BetaFeedbackDraftTests: XCTestCase {
    func testSettingsSkipsCaptureAndShakeUsesItOnce() {
        var captures = 0
        func capture() -> String? {
            captures += 1
            return "screen"
        }
        let general = FeedbackAttachment(.feedback, capture: capture)
        XCTAssertNil(general.image)
        let manual = FeedbackAttachment(.settings, capture: capture)
        XCTAssertNil(manual.image)
        XCTAssertEqual(captures, 0)
        let shake = FeedbackAttachment(.shake, capture: capture)
        XCTAssertEqual(shake.image, "screen")
        shake.clear()
        XCTAssertNil(shake.image)
        XCTAssertEqual(captures, 1)
    }

    func testRequestIdentityIsStableOnRetryAndChangesOnlyAfterEdit() {
        var identity = FeedbackRequestIdentity()
        let original = identity.requestID
        XCTAssertEqual(identity.requestID, original)
        identity.contentChanged()
        XCTAssertNotEqual(identity.requestID, original)
        let edited = identity.requestID
        XCTAssertEqual(identity.requestID, edited)
    }

    func testOnlyExplicitBetaChannelsEnableFeedback() {
        for channel in ["external-beta", "testflight-beta"] {
            XCTAssertTrue(BetaFeedbackDraft.isEnabled(in: ["HadithlyReleaseChannel": channel]))
        }
        for channel in ["production", "external-beta-preview", "testflight-beta-preview", "", "TESTFLIGHT-BETA"] {
            XCTAssertFalse(BetaFeedbackDraft.isEnabled(in: ["HadithlyReleaseChannel": channel]))
        }
        XCTAssertFalse(BetaFeedbackDraft.isEnabled(in: nil))
    }

    func testFunctionalLocalPreviewCanReportWithoutBetaChannel() {
        var info: [String: Any] = ["CFBundleIdentifier": "com.hadithly.live-preview.functional"]
        XCTAssertFalse(BetaFeedbackDraft.isEnabled(in: info))
        XCTAssertTrue(BetaFeedbackDraft.isEnabled(in: info, functionalLocalPreview: true))
        XCTAssertFalse(BetaFeedbackDraft.canDictate(in: info, functionalLocalPreview: true))
        info["NSMicrophoneUsageDescription"] = "Record a draft"
        info["NSSpeechRecognitionUsageDescription"] = "Transcribe on this device"
        XCTAssertTrue(BetaFeedbackDraft.canDictate(in: info, functionalLocalPreview: true))
        info["CFBundleIdentifier"] = "com.hadithly.app"
        XCTAssertFalse(BetaFeedbackDraft.isEnabled(in: info, functionalLocalPreview: true))
        XCTAssertFalse(BetaFeedbackDraft.canDictate(in: info, functionalLocalPreview: true))
        XCTAssertFalse(BetaFeedbackDraft.isEnabled(in: nil, functionalLocalPreview: true))
    }

    func testDictationRequiresBothPrivacyDescriptionsWithoutDisablingFeedback() {
        for channel in ["external-beta", "testflight-beta"] {
            var info: [String: Any] = ["HadithlyReleaseChannel": channel]
            XCTAssertTrue(BetaFeedbackDraft.isEnabled(in: info))
            XCTAssertFalse(BetaFeedbackDraft.canDictate(in: info))
            info["NSMicrophoneUsageDescription"] = "Record a draft"
            XCTAssertFalse(BetaFeedbackDraft.canDictate(in: info))
            info["NSSpeechRecognitionUsageDescription"] = "Transcribe on this device"
            XCTAssertTrue(BetaFeedbackDraft.canDictate(in: info))
            for malformed in ["  ", "$(UNRESOLVED)", "${UNRESOLVED}"] {
                info["NSMicrophoneUsageDescription"] = malformed
                XCTAssertFalse(BetaFeedbackDraft.canDictate(in: info))
                XCTAssertTrue(BetaFeedbackDraft.isEnabled(in: info))
            }
            info["NSMicrophoneUsageDescription"] = 1
            XCTAssertFalse(BetaFeedbackDraft.canDictate(in: info))
            info["NSMicrophoneUsageDescription"] = "Record a draft"
            info["HadithlyReleaseChannel"] = "production"
            XCTAssertFalse(BetaFeedbackDraft.canDictate(in: info))
        }
    }

    func testDraftContainsOnlyMessageAndAppVersion() {
        let message = "عربي & Русский + Kazakh? #1"
        let draft = BetaFeedbackDraft(
            text: "  \(message)\n",
            info: [
                "CFBundleShortVersionString": "0.1.1", "CFBundleVersion": "39",
                "ClerkPublishableKey": "unexpected-private-value", "ConvexURL": "https://unexpected.example",
            ])
        XCTAssertEqual(draft.text, message)
        XCTAssertEqual(draft.appVersion, "0.1.1 (39)")
        XCTAssertTrue(draft.canSubmit)
    }

    func testWhitespaceAndOversizedDraftsStayBounded() {
        XCTAssertFalse(BetaFeedbackDraft(text: " \n ", info: nil).canSubmit)
        XCTAssertFalse(BetaFeedbackDraft(text: "hello\u{0000}", info: nil).canSubmit)
        let draft = BetaFeedbackDraft(text: String(repeating: "👨🏽‍💻", count: 2_050), info: nil)
        XCTAssertLessThanOrEqual(draft.text.unicodeScalars.count, BetaFeedbackDraft.maximumCharacters)
        XCTAssertTrue(draft.text.hasSuffix("👨🏽‍💻"))
    }

    func testEndpointRefusesArbitraryOriginsAndNeverSendsLocalKeyToHosted() throws {
        var info: [String: Any] = ["HadithlyReleaseChannel": "testflight-beta"]
        XCTAssertNil(FeedbackEndpoint.configured(in: info, functionalLocalPreview: false))
        for untrusted in [
            "https://evil.example", "https://feedback.hadithly.app.evil.example",
            "https://feedback.hadithly.app/redirect", "https://evil@feedback.hadithly.app",
            "http://feedback.hadithly.app", "https://feedback.hadithly.app:444",
        ] {
            info["FeedbackServiceURL"] = untrusted
            XCTAssertNil(FeedbackEndpoint.configured(in: info, functionalLocalPreview: false))
        }
        info["FeedbackServiceURL"] = "https://feedback.hadithly.app"
        info["LocalQaKey"] = String(repeating: "a", count: 64)
        let hosted = try XCTUnwrap(FeedbackEndpoint.configured(in: info, functionalLocalPreview: false))
        XCTAssertEqual(hosted.url.absoluteString, "https://feedback.hadithly.app/feedback/v1/report")
        XCTAssertNil(hosted.localQAKey)
        var local: [String: Any] = [
            "CFBundleIdentifier": "com.hadithly.live-preview.functional",
            "ConvexURL": "http://192.168.1.25:3210", "LocalQaKey": String(repeating: "b", count: 64),
        ]
        let qa = try XCTUnwrap(FeedbackEndpoint.configured(in: local, functionalLocalPreview: true))
        XCTAssertEqual(qa.url.absoluteString, "http://192.168.1.25:3211/feedback/v1/report")
        XCTAssertEqual(qa.maximumBytes, FeedbackLimits.localBytes)
        local["ConvexURL"] = "http://203.0.113.1:3210"
        XCTAssertNil(FeedbackEndpoint.configured(in: local, functionalLocalPreview: true))
    }

    func testMultipartExactReplayAndGuestHeadersWithMockReceipt() throws {
        let image = try media(.image, bytes: 64)
        let id = UUID()
        let installation = UUID()
        let draft = BetaFeedbackDraft(text: "Feedback sample", info: ["CFBundleShortVersionString": "1.0"])
        let body = try FeedbackUpload.multipart(
            draft: draft, media: [image], requestID: id,
            installID: installation, maximumBytes: FeedbackLimits.hostedBytes)
        let raw = String(decoding: try Data(contentsOf: body.file.url), as: UTF8.self)
        XCTAssertTrue(raw.contains(id.uuidString.lowercased()))
        XCTAssertTrue(raw.contains(installation.uuidString.lowercased()))
        XCTAssertTrue(raw.contains("name=\"metadata\""))
        XCTAssertTrue(raw.contains("name=\"attachment0\""))
        XCTAssertTrue(raw.contains("Content-Type: image/jpeg"))
        XCTAssertFalse(raw.contains("email"))
        let hosted = try XCTUnwrap(
            FeedbackEndpoint.configured(
                in: [
                    "HadithlyReleaseChannel": "external-beta", "FeedbackServiceURL": "https://feedback.hadithly.app",
                ], functionalLocalPreview: false))
        let guest = FeedbackUpload.makeRequest(body: body, endpoint: hosted, token: nil)
        XCTAssertNil(guest.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(guest.value(forHTTPHeaderField: "X-Hadithly-Local-QA"))
        XCTAssertEqual(
            FeedbackUpload.makeRequest(body: body, endpoint: hosted, token: "fixture").value(
                forHTTPHeaderField: "Authorization"), "Bearer fixture")
        let opaque = UUID().uuidString
        let data = Data("{\"status\":\"accepted\",\"reportId\":\"\(opaque)\"}".utf8)
        XCTAssertEqual(try FeedbackUpload.accepted(data, status: 201).reportId, opaque)
        XCTAssertEqual(try FeedbackUpload.accepted(data, status: 200).reportId, opaque)
        XCTAssertThrowsError(try FeedbackUpload.accepted(data, status: 503))
        XCTAssertThrowsError(try FeedbackUpload.accepted(Data("{}".utf8), status: 200))
    }

    func testOnlyDefinitiveReferenceRejectionPermitsManualFallback() {
        let explicit = Data(#"{"status":"rejected","code":"reference_unavailable"}"#.utf8)
        XCTAssertThrowsError(try FeedbackUpload.accepted(explicit, status: 422)) {
            XCTAssertEqual($0 as? FeedbackError, .referenceUnavailable)
        }
        for status in [200, 400, 401, 403, 409, 429, 500, 503] {
            XCTAssertThrowsError(try FeedbackUpload.accepted(explicit, status: status)) {
                XCTAssertEqual($0 as? FeedbackError, .rejected)
            }
        }
        for body in [#"{"code":"reference_unavailable"}"#, #"{"status":"rejected","code":"invalid"}"#, "{}"] {
            XCTAssertThrowsError(try FeedbackUpload.accepted(Data(body.utf8), status: 422)) {
                XCTAssertEqual($0 as? FeedbackError, .rejected)
            }
        }
    }

    func testGeneralFeedbackRequiresSeparateBoundedFieldsAndNoAttachments() throws {
        let draft = BetaFeedbackDraft(text: " Message ", subject: " Subject ", info: nil)
        XCTAssertTrue(draft.canSubmit)
        XCTAssertEqual(draft.subject, "Subject")
        XCTAssertEqual(draft.text, "Message")
        for invalid in ["", " ", "line\nbreak", "bad\u{0080}", String(repeating: "x", count: 121)] {
            XCTAssertFalse(BetaFeedbackDraft(text: "Message", subject: invalid, info: nil).canSubmit)
        }
        XCTAssertFalse(BetaFeedbackDraft(text: " ", subject: "Subject", info: nil).canSubmit)
        XCTAssertTrue(BetaFeedbackDraft(text: "line\r\nline", subject: "Subject", info: nil).canSubmit)
        XCTAssertFalse(BetaFeedbackDraft(text: "line\r\nline", info: nil).canSubmit)
        XCTAssertFalse(BetaFeedbackDraft(text: "line\u{000B}line", subject: "Subject", info: nil).canSubmit)
        XCTAssertFalse(BetaFeedbackDraft(text: String(repeating: "x", count: 1998), subject: "A", info: nil).canSubmit)
        XCTAssertTrue(BetaFeedbackDraft(text: String(repeating: "x", count: 1997), subject: "A", info: nil).canSubmit)
        let body = try FeedbackUpload.multipart(
            draft: draft, media: [], requestID: UUID(),
            installID: UUID(), maximumBytes: FeedbackLimits.hostedBytes)
        let raw = String(decoding: try Data(contentsOf: body.file.url), as: UTF8.self)
        XCTAssertTrue(raw.contains("\"kind\":\"general\""))
        XCTAssertTrue(raw.contains("\"subject\":\"Subject\""))
        XCTAssertTrue(raw.contains("\"text\":\"Message\""))
        XCTAssertTrue(raw.contains("\"attachments\":[]"))
        XCTAssertThrowsError(
            try FeedbackUpload.multipart(
                draft: draft, media: [media(.image, bytes: 64)],
                requestID: UUID(), installID: UUID(), maximumBytes: FeedbackLimits.hostedBytes))
    }

    func testFloatingSheetFitCapsContentAndKeyboardAvailableHeight() {
        XCTAssertEqual(
            FloatingSheetHeight.resolve(fullHeight: 800, available: 800, fraction: 0.62, measuredContent: 280), 280)
        XCTAssertEqual(
            FloatingSheetHeight.resolve(fullHeight: 800, available: 800, fraction: 0.62, measuredContent: 1000), 752)
        XCTAssertEqual(
            FloatingSheetHeight.resolve(fullHeight: 800, available: 340, fraction: 0.62, measuredContent: 440), 324)
        XCTAssertEqual(
            FloatingSheetHeight.resolve(fullHeight: 800, available: 800, fraction: 0.62, measuredContent: 0), 496)
    }

    func testTranslationReportKeepsExactTaggedLocatorAndRejectsAttachments() throws {
        let ar = String(repeating: "a", count: 64)
        let tr = String(repeating: "b", count: 64)
        let exact = FeedbackTranslationTarget.layered(
            collectionId: "bukhari", canonicalId: "source-1",
            language: "pt-BR", arabicManifestSHA256: ar, translationManifestSHA256: tr)
        XCTAssertTrue(exact.isValid)
        XCTAssertFalse(
            FeedbackTranslationTarget.layered(
                collectionId: "bukhari", canonicalId: "source-1",
                language: "pt-br", arabicManifestSHA256: ar, translationManifestSHA256: tr
            ).isValid)
        XCTAssertFalse(
            FeedbackTranslationTarget.layered(
                collectionId: "bukhari", canonicalId: "source-1",
                language: "en", arabicManifestSHA256: ar + "\n", translationManifestSHA256: tr
            ).isValid)
        let manual = FeedbackTranslationTarget.manual(
            collection: " Source · Edition ", reference: " 1a ", language: "en")
        XCTAssertEqual(manual.collection, "Source · Edition")
        XCTAssertEqual(manual.reference, "1a")
        XCTAssertTrue(manual.isValid)
        XCTAssertFalse(
            FeedbackTranslationTarget.manual(collection: "Book", reference: "line\nline", language: "ru").isValid)
        XCTAssertTrue(FeedbackTranslationTarget.legacy(translationId: "abc123", language: "ru").isValid)
        XCTAssertFalse(FeedbackTranslationTarget.legacy(translationId: "synthetic-id", language: "ru").isValid)
        let report = BetaFeedbackDraft(text: "Meaning concern", translation: exact, info: nil)
        XCTAssertTrue(report.canSubmit)
        XCTAssertFalse(
            BetaFeedbackDraft(text: String(repeating: "x", count: 2001), translation: exact, info: nil).canSubmit)
        let body = try FeedbackUpload.multipart(
            draft: report, media: [], requestID: UUID(), installID: UUID(),
            maximumBytes: FeedbackLimits.hostedBytes)
        let raw = String(decoding: try Data(contentsOf: body.file.url), as: UTF8.self)
        XCTAssertTrue(raw.contains("\"kind\":\"translation\""))
        XCTAssertTrue(raw.contains("\"kind\":\"layered\""))
        XCTAssertTrue(raw.contains("\"translationManifestSHA256\":\"\(tr)\""))
        XCTAssertTrue(raw.contains("\"attachments\":[]"))
        XCTAssertFalse(raw.contains("\"subject\""))
        XCTAssertThrowsError(
            try FeedbackUpload.multipart(
                draft: report, media: [media(.image, bytes: 64)],
                requestID: UUID(), installID: UUID(), maximumBytes: FeedbackLimits.hostedBytes))
    }

    func testAttachmentLimitsAndLocalAggregate() throws {
        let image = try media(.image, bytes: FeedbackLimits.imageBytes)
        let video = try media(.video, bytes: FeedbackLimits.videoBytes, duration: 30)
        XCTAssertTrue(FeedbackMedia.validate([image, image, video], maximumBytes: FeedbackLimits.hostedBytes))
        XCTAssertFalse(FeedbackMedia.validate([image, image, video], maximumBytes: FeedbackLimits.localBytes))
        XCTAssertFalse(FeedbackMedia.validate([image, image, image, image], maximumBytes: FeedbackLimits.hostedBytes))
        XCTAssertFalse(FeedbackMedia.validate([video, video], maximumBytes: FeedbackLimits.hostedBytes))
        XCTAssertFalse(
            FeedbackMedia.validate(
                [try media(.video, bytes: 1, duration: 31)], maximumBytes: FeedbackLimits.hostedBytes))
        XCTAssertFalse(
            FeedbackMedia.validate(
                [try media(.image, bytes: FeedbackLimits.imageBytes + 1)], maximumBytes: FeedbackLimits.hostedBytes))
    }

    func testImageTranscodeDropsGPSMetadata() throws {
        let source = try FeedbackTemporaryFile(extension: "jpg")
        let bitmap = try XCTUnwrap(
            CGContext(
                data: nil, width: 64, height: 64, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )?.makeImage())
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithURL(source.url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(
            destination, bitmap,
            [
                kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 51.0, kCGImagePropertyGPSLongitude: 71.0]
            ] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let sanitized = try FeedbackMediaProcessor.photo(source.url)
        let output = try XCTUnwrap(CGImageSourceCreateWithURL(sanitized.file.url as CFURL, nil))
        let properties = CGImageSourceCopyPropertiesAtIndex(output, 0, nil) as? [CFString: Any]
        XCTAssertNil(properties?[kCGImagePropertyGPSDictionary])
        XCTAssertEqual(sanitized.mimeType, "image/jpeg")
    }

    private func media(_ kind: FeedbackMedia.Kind, bytes: Int, duration: Double? = nil) throws -> FeedbackMedia {
        let file = try FeedbackTemporaryFile(extension: kind == .image ? "jpg" : "mp4")
        XCTAssertTrue(FileManager.default.createFile(atPath: file.url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: file.url)
        try handle.truncate(atOffset: UInt64(bytes))
        try handle.close()
        return FeedbackMedia(
            kind: kind, mimeType: kind == .image ? "image/jpeg" : "video/mp4",
            byteSize: bytes, file: file, thumbnail: nil, duration: duration)
    }
}
