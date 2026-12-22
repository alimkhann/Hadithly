import ClerkKit
import XCTest
@testable import Hadithly

/// S1 gate: every Settings row resolves to a finished destination, deletion
/// keeps its separate subscription warning, and export filenames stay stable.
final class SettingsS1Tests: XCTestCase {
    @MainActor
    func testProfilePhotoCannotFollowAnAccountSwitchDuringLoading() async throws {
        let owner = LibrarySyncSession(id: "first", subject: "reader-a")
        var current: LibrarySyncSession? = owner
        var uploads = 0
        for replacement in [
            nil, LibrarySyncSession(id: "second", subject: "reader-b"),
            LibrarySyncSession(id: "third", subject: owner.subject), owner,
        ] {
            current = owner
            let result = try await ProfilePhotoChange.upload(
                owner: owner, current: { current },
                load: {
                    current = replacement
                    return Data([42])
                }, send: { _ in uploads += 1 })
            XCTAssertEqual(result, replacement == owner ? "Profile photo updated." : nil)
        }
        XCTAssertEqual(uploads, 1)
    }

    @MainActor
    func testPasswordRecoveryRetriesPasswordWithoutReusingTheCode() async throws {
        enum Rejection: Error { case weak }
        let recovery = PasswordRecovery(attemptID: "first")
        var current = SignIn(id: "first", status: .needsFirstFactor)
        var verifications = 0
        var resets = 0
        func submit() async throws -> SignIn {
            try await recovery.submit(
                current: { current },
                verify: { attempt in
                    verifications += 1
                    current = SignIn(id: attempt.id, status: .needsNewPassword)
                    return current
                },
                reset: { attempt in
                    resets += 1
                    if resets == 1 { throw Rejection.weak }
                    return SignIn(id: attempt.id, status: .complete, createdSessionId: "session")
                })
        }
        do {
            _ = try await submit()
            XCTFail("The first password must be rejected.")
        } catch Rejection.weak {}
        let result = try await submit()
        XCTAssertEqual(result.createdSessionId, "session")
        XCTAssertEqual(verifications, 1)
        XCTAssertEqual(resets, 2)
    }

    @MainActor
    func testPasswordRecoveryRejectsReplacedAttemptsAndAdditionalFactors() async throws {
        let recovery = PasswordRecovery(attemptID: "first")
        for status in [SignIn.Status.needsNewPassword, .needsSecondFactor] {
            var current = SignIn(id: "first", status: .needsFirstFactor)
            do {
                _ = try await recovery.submit(
                    current: { current },
                    verify: { attempt in
                        current = SignIn(id: status == .needsNewPassword ? "second" : attempt.id, status: status)
                        return SignIn(id: attempt.id, status: status)
                    },
                    reset: { attempt in
                        XCTFail("Password reset must not be attempted.")
                        return attempt
                    })
                XCTFail("Expected recovery to stop.")
            } catch let error as AuthFailureMessage {
                XCTAssertEqual(error, status == .needsNewPassword ? .session : .step)
            }
        }
    }

    func testOfflineNoticeBoundaryKeepsArgumentsAndBoundsDiagnostics() {
        let locale = Locale(identifier: "en")
        let opaque = "Original %lld %@ اسم"
        XCTAssertTrue(OfflineCopy.removed(opaque, locale: locale).contains(opaque))
        XCTAssertEqual(OfflineCopy.message("Not enough storage: need 12 MB, 8 MB free.", locale: locale), "Not enough storage: need 12 MB, 8 MB free.")
        XCTAssertEqual(OfflineCopy.message("The new file is missing 2 of your saved hadiths. Your copy stays active.", locale: locale), "The new file is missing 2 of your saved hadiths. Your copy stays active.")
        XCTAssertEqual(OfflineCopy.message("Could not check for updates (Private diagnostic %@). Your downloads keep working offline.", locale: locale), OfflineCopy.keys[13])
        for source in ["Private diagnostic %@", "Not enough storage: need private, name free.", "The new file is missing 99999999999999999999999 of your saved hadiths. Your copy stays active."] {
            XCTAssertEqual(OfflineCopy.message(source, locale: locale), "Download failed.")
        }
    }

    func testRuntimeNoticeBoundaryPreservesKnownGuidanceAndBoundsDetails() {
        for tag in ["en", "ar", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es-419", "pt-BR", "sw", "hi", "bn"] {
            let locale = Locale(identifier: tag)
            for (source, key) in RuntimeCopy.aliases {
                XCTAssertEqual(RuntimeCopy.text(source, locale: locale), AppLocalization.string(key, locale: locale), tag)
            }
            for source in ["Private diagnostic %@", "Export saved: 999999999999999999999999 saved items, 1 reading positions."] {
                XCTAssertEqual(RuntimeCopy.text(source, locale: locale), AppLocalization.string("This action could not be completed. Please try again.", locale: locale), tag)
            }
            XCTAssertEqual(RuntimeCopy.text("Each file must be 10 MB or smaller.", locale: locale), AppLocalization.string("Each file must be 10 MB or smaller.", locale: locale))
            XCTAssertEqual(RuntimeCopy.text("e4.appeal_error", locale: locale), AppLocalization.string("e4.appeal_error", locale: locale))
        }
        XCTAssertEqual(AppLocalization.string("Export failed. Please try again.", locale: Locale(identifier: "xx-YY")), "Export failed. Please try again.")
    }

    func testProfileUsernameFailuresUseCodesAndBoundUnknownDetails() {
        XCTAssertEqual(ProfileNotice.usernameFailure(code: "form_username_in_use"), .unavailable)
        XCTAssertEqual(ProfileNotice.usernameFailure(code: "form_identifier_exists"), .unavailable)
        for code in [nil, "unknown_provider_code", "Private diagnostic %@"] {
            XCTAssertEqual(ProfileNotice.usernameFailure(code: code), .retry)
        }
    }

    func testEveryDestinationHasTitleSubtitleIconAndAccessibilityID() {
        for destination in SettingsDestination.allCases {
            XCTAssertFalse(destination.title.isEmpty, destination.rawValue)
            XCTAssertFalse(destination.subtitle.isEmpty, destination.rawValue)
            XCTAssertFalse(destination.systemImage.isEmpty, destination.rawValue)
            XCTAssertEqual(destination.accessibilityID, "settings.row.\(destination.rawValue)")
        }
    }

    func testRequiredS1DestinationsExist() {
        let ids = Set(SettingsDestination.allCases.map(\.rawValue))
        for required in [
            "profile", "appearance", "appLanguage", "hadithTranslation",
            "offlineStorage", "notifications", "subscription",
            "privacyAndData", "helpAndSupport", "aboutAndLegal",
            "readingAndType",
        ] {
            XCTAssertTrue(ids.contains(required), "missing destination \(required)")
        }
    }

    func testDeletionKeepsSeparateSubscriptionWarning() {
        XCTAssertTrue(
            SettingsDeletionCopy.subscriptionWarning.localizedCaseInsensitiveContains("subscription")
        )
        XCTAssertTrue(
            SettingsDeletionCopy.message.localizedCaseInsensitiveContains("cannot be undone")
        )
        // The generic message must not absorb the store warning: they are
        // shown as two separate blocks in PrivacyDataView.
        XCTAssertFalse(SettingsDeletionCopy.message.contains("App Store"))
    }

    func testExportFileNameIsStableAndDated() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(from: DateComponents(year: 2026, month: 9, day: 17))!
        XCTAssertEqual(SettingsExport.fileName(date: date), "hadithly-export-2026-09-17.json")
    }

    func testExportCleanupRemovesOnlyManagedTemporaryFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let managed = directory.appendingPathComponent("hadithly-export-2026-10-19.json")
        let unrelated = directory.appendingPathComponent("personal-notes.json")
        let almost = directory.appendingPathComponent("hadithly-export-2026-10-19.json.backup")
        for url in [managed, unrelated, almost] { try Data("Private fixture".utf8).write(to: url) }
        SettingsExport.clearTemporaryFiles(in: directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: managed.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: almost.path))
    }

    func testExportForbiddenFragmentsCoverDeviceAndForeignData() {
        XCTAssertTrue(SettingsExport.forbiddenFragments.contains("pushTokens"))
        XCTAssertTrue(SettingsExport.forbiddenFragments.contains("adminAuditLog"))
    }

    func testExternalLinksStayOnHadithlyApp() {
        for url in [SettingsLinks.privacy, SettingsLinks.terms, SettingsLinks.support, SettingsLinks.deleteAccountInfo] {
            XCTAssertEqual(url.host, "hadithly.app")
            XCTAssertEqual(url.scheme, "https")
        }
    }

    func testSubscriptionPlanIsBoundToTheSessionAndFiniteDeadline() throws {
        let owner = LibrarySyncSession(id: "session-a", subject: "owner")
        let other = LibrarySyncSession(id: "session-b", subject: "other")
        let paid = SubscriptionStatus(
            accountId: "owner", subscriptionTier: "pro", entitlementExpiresAt: 1000,
            phase: "grace", store: "play_store")
        let plan = SettingsPlan(session: owner, status: paid)
        XCTAssertEqual(plan.visible(in: owner, at: 999)?.subscriptionTier, "pro")
        XCTAssertEqual(plan.visible(in: owner, at: 999)?.phase, "grace")
        XCTAssertEqual(plan.visible(in: owner, at: 1000)?.subscriptionTier, "free")
        XCTAssertNil(plan.visible(in: owner, at: 1000)?.store)
        XCTAssertNil(plan.visible(in: nil, at: 999))
        XCTAssertNil(plan.visible(in: other, at: 999))
        XCTAssertNil(plan.visible(in: LibrarySyncSession(id: "new", subject: "owner"), at: 999))
        XCTAssertNil(SettingsPlan(session: other, status: paid).visible(in: other, at: 999))
        let legacy = try JSONDecoder().decode(
            SubscriptionStatus.self, from: Data(#"{"subscriptionTier":"pro","entitlementExpiresAt":1000}"#.utf8))
        XCTAssertEqual(legacy.visible(to: owner.subject, at: 999)?.subscriptionTier, "pro")
        XCTAssertEqual(legacy.visible(to: owner.subject, at: 1000)?.subscriptionTier, "free")
    }

    func testSubscriptionDisplayNames() {
        XCTAssertEqual(SettingsSubscription.displayName(tier: "pro"), "Hadithly Pro")
        XCTAssertEqual(SettingsSubscription.displayName(tier: "trial"), "Pro trial")
        XCTAssertEqual(SettingsSubscription.displayName(tier: "free"), "Free")
        XCTAssertEqual(SettingsSubscription.displayName(tier: nil), "Free")
    }

    func testPlanPickerRequiresTestFlightAndServerFreeStatusForTheCurrentSession() {
        let owner = LibrarySyncSession(id: "session-a", subject: "owner")
        let other = LibrarySyncSession(id: "session-b", subject: "other")
        let renewedSession = LibrarySyncSession(id: "new-session", subject: "owner")
        let appInfo = ["ConvexURL": "https://example.invalid", "ClerkPublishableKey": "fixture"]
        let release = AppConfig(infoDictionary: appInfo)
        let preview = AppConfig(
            infoDictionary: appInfo.merging(["HadithlyReleaseChannel": "external-beta"]) { _, new in new })
        let testFlight = AppConfig(
            infoDictionary: appInfo.merging(["HadithlyReleaseChannel": "testflight-beta"]) { _, new in new })
        let free = SubscriptionStatus(accountId: "owner", subscriptionTier: "free", phase: "free")
        let plan = SettingsPlan(session: owner, status: free.visible(to: owner.subject, at: 0))
        XCTAssertTrue(plan.canShowTestFlightPlans(in: owner, config: testFlight))
        XCTAssertFalse(plan.canShowTestFlightPlans(in: owner, config: release))
        XCTAssertFalse(plan.canShowTestFlightPlans(in: owner, config: preview))
        XCTAssertFalse(plan.canShowTestFlightPlans(in: nil, config: testFlight))
        XCTAssertFalse(plan.canShowTestFlightPlans(in: other, config: testFlight))
        XCTAssertFalse(plan.canShowTestFlightPlans(in: renewedSession, config: testFlight))

        let pro = SubscriptionStatus(
            accountId: "owner", subscriptionTier: "pro",
            entitlementExpiresAt: Date().timeIntervalSince1970 * 1000 + 60_000, phase: "paid")
        let conflict = SubscriptionStatus(accountId: "owner", subscriptionTier: "free", phase: "account_conflict")
        for status in [pro, conflict, SubscriptionStatus(subscriptionTier: "free", phase: "free")] {
            let plan = SettingsPlan(session: owner, status: status.visible(to: owner.subject, at: 0))
            XCTAssertFalse(plan.canShowTestFlightPlans(in: owner, config: testFlight))
        }
        XCTAssertFalse(SettingsPlan(session: owner).canShowTestFlightPlans(in: owner, config: testFlight))
    }

}
