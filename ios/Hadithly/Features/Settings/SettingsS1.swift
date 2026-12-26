import Foundation

enum SettingsLanguageDisplay {
    static func name(for code: String) -> String {
        SupportedLanguages.websiteAll.first(where: { $0.code == code })?.name
            ?? SupportedLanguages.language(for: code).name
    }
}

/// S1 Settings information architecture. Every row in the Settings root maps
/// to exactly one destination or one immediate action — no dead placeholders.
/// The enum drives both the UI and the navigation unit tests so a row without
/// a finished destination fails the gate instead of shipping silently.
enum SettingsDestination: String, CaseIterable, Identifiable {
    case appearance
    case appLanguage
    case hadithTranslation
    case readingAndType
    case offlineStorage
    case notifications
    case subscription
    case privacyAndData
    case helpAndSupport
    case aboutAndLegal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: "Appearance"
        case .appLanguage: "App language"
        case .hadithTranslation: "Hadith translation"
        case .readingAndType: "Reading & type"
        case .offlineStorage: "Offline storage"
        case .notifications: "Notifications"
        case .subscription: "Subscription"
        case .privacyAndData: "Privacy & data"
        case .helpAndSupport: "Contact support"
        case .aboutAndLegal: "About & legal"
        }
    }

    var subtitle: String {
        switch self {
        case .appearance: "Landscapes and color"
        case .appLanguage: "Interface language"
        case .hadithTranslation: "Translation language"
        case .readingAndType: "Direction, visibility, Arabic type"
        case .offlineStorage: "Collections, updates, usage"
        case .notifications: "Daily hadith reminder"
        case .subscription: "Free or Hadithly+"
        case .privacyAndData: "Export and policies"
        case .helpAndSupport: "Feedback and reports"
        case .aboutAndLegal: "Version, licenses, terms"
        }
    }

    var systemImage: String {
        switch self {
        case .appearance: "photo.on.rectangle.angled"
        case .appLanguage: "globe"
        case .hadithTranslation: "book.closed"
        case .readingAndType: "textformat"
        case .offlineStorage: "arrow.down.circle"
        case .notifications: "bell"
        case .subscription: "star.circle"
        case .privacyAndData: "lock.shield"
        case .helpAndSupport: "bubble.left"
        case .aboutAndLegal: "info.circle"
        }
    }

    var accessibilityID: String { "settings.row.\(rawValue)" }
}

/// Canonical external destinations. The site pages are live on hadithly.app
/// (docs/PLAN.md); the client never invents a policy URL.
enum SettingsLinks {
    static let privacy = URL(string: "https://hadithly.app/privacy")!
    static let terms = URL(string: "https://hadithly.app/terms")!
    static let support = URL(string: "https://hadithly.app/support")!
    static let deleteAccountInfo = URL(string: "https://hadithly.app/delete-account")!
    static let appleSubscriptions = URL(string: "https://apps.apple.com/account/subscriptions")!
    static let googleSubscriptions = URL(string: "https://play.google.com/store/account/subscriptions")!
    static let supportEmail = "support@hadithly.app"
    static let shareURL = "https://hadithly.app"

    static func shareMessage(locale: Locale) -> String {
        AppLocalization.string("Hadithly helps me read hadiths every day. Give it a try.", locale: locale)
            + "\n" + shareURL
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

/// Deletion keeps its own subscription warning, separate from the generic
/// data-removal copy, so a Pro reader never deletes without knowing the
/// store subscription survives.
enum SettingsDeletionCopy {
    static let title = "Delete account permanently?"
    static let message =
        "This removes your synced bookmarks, favorites, notes, reading " +
        "progress, submissions, and sign-in. It cannot be undone."
    static let subscriptionWarning =
        "Your App Store subscription is separate: deleting your Hadithly " +
        "account does not cancel it. Manage or cancel it in your Apple " +
        "Account subscriptions first if you do not want to keep paying."
}

/// Portable-export helpers. The payload comes from the identity-scoped
/// `users:exportCurrentUserData` query — callers never add device tokens,
/// other users, or audit rows.
enum SettingsExport {
    static func fileName(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en-US-POSIX")
        return "hadithly-export-\(formatter.string(from: date)).json"
    }

    static func clearTemporaryFiles(in directory: URL = FileManager.default.temporaryDirectory) {
        for url in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            if url.lastPathComponent.range(of: "^hadithly-export-[0-9]{4}-[0-9]{2}-[0-9]{2}\\.json$", options: .regularExpression) != nil {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// Structural keys excluded from the portable export.
    static let forbiddenFragments = ["pushTokens", "adminAuditLog", "revenueCatAppUserId"]
}

/// Subscription display derived from the `users:getCurrentUser` row.
enum ProfilePlusEntryPolicy {
    /// Only an explicit guest offer request can continue after authentication.
    /// The session captured before asynchronous completion must still match.
    static func authenticatedOwner(
        requested: UUID?, pending: UUID?, captured: LibrarySyncSession?,
        current: ReadingActivityScope?, signInVisible: Bool
    ) -> LibrarySyncSession? {
        guard signInVisible, let requested, requested == pending, let captured,
            current == .localAccount(captured)
        else { return nil }
        return captured
    }
}

enum SettingsSubscription {
    /// The general offer may only open for a verified account whose current
    /// backend phase is free, never a conflict, unknown or already-paid account.
    static func canOpenOffer(plan: SettingsPlan, session: LibrarySyncSession?, hasStoreEntitlement: Bool) -> Bool {
        guard let session, !hasStoreEntitlement, let status = plan.visible(in: session),
            status.accountId == session.subject
        else { return false }
        return status.subscriptionTier == "free" && status.phase == "free"
    }

    static func verifiedMemberStatus(
        plan: SettingsPlan, session: LibrarySyncSession?, at now: Double = Date.now.timeIntervalSince1970 * 1000
    ) -> SubscriptionStatus? {
        guard let session, let status = plan.visible(in: session, at: now),
            status.accountId == session.subject, status.subscriptionTier == "pro",
            let expiry = status.entitlementExpiresAt, expiry.isFinite, expiry > now
        else { return nil }
        return status
    }

    static func showsMember(
        plan: SettingsPlan, session: LibrarySyncSession?, hasStoreEntitlement: Bool,
        at now: Double = Date.now.timeIntervalSince1970 * 1000
    ) -> Bool {
        guard session != nil else { return false }
        if verifiedMemberStatus(plan: plan, session: session, at: now) != nil { return true }
        // A verified current-account purchase may be known before the status
        // subscription arrives; never use it to contradict explicit server denial.
        return plan.visible(in: session, at: now) == nil && hasStoreEntitlement
    }

    static func managementURL(for store: String?) -> URL? {
        switch store {
        case "app_store": SettingsLinks.appleSubscriptions
        case "play_store": SettingsLinks.googleSubscriptions
        default: nil
        }
    }

    static func displayName(tier: String?) -> String {
        switch tier {
        case "pro": "Hadithly+"
        case "trial": "Hadithly+ trial"
        default: "Free"
        }
    }


}
