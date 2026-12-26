import ClerkConvex
import ClerkKit
import Combine
import ConvexMobile
import CryptoKit
import Foundation
import UserNotifications

/// Reads deployment configuration from Info.plist (populated via Secrets.xcconfig).
struct AppConfig {
    let convexURL: String
    let clerkPublishableKey: String
    let revenueCatAPIKey: String
    let privacyPolicyURL: URL?
    let termsOfUseURL: URL?
    let protectedCorpusEnabled: Bool
    let languageRequestsEnabled: Bool
    let isExternalTestFlight: Bool

    static func hasBackendEndpoint(_ endpoint: String) -> Bool {
        guard let url = URLComponents(string: endpoint),
            let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
            let hostName = url.host?.lowercased()
        else { return false }
        let host = hostName.hasSuffix(".") ? String(hostName.dropLast()) : hostName
        return !host.isEmpty && host != "invalid" && !host.hasSuffix(".invalid")
    }

    #if DEBUG && HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
    private static func isValidOptionalOwnerQaKey(_ value: Any?) -> Bool {
        guard let value else { return true }
        guard let key = value as? String else { return false }
        return key.utf8.count == 64 && key.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    private static func isFunctionalPreviewEndpoint(_ endpoint: String) -> Bool {
        guard let url = URLComponents(string: endpoint), url.scheme == "http",
            url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
            url.path.isEmpty, let port = url.port, (1024..<65535).contains(port), let host = url.host
        else { return false }
        #if targetEnvironment(simulator)
        if host == "127.0.0.1" { return true }
        #endif
        let address = host.split(separator: ".", omittingEmptySubsequences: false)
        let octets = address.compactMap { UInt8($0) }
        guard address.count == 4, octets.count == 4, octets.map(String.init).joined(separator: ".") == host else {
            return false
        }
        return octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
    }
    #endif

    init(infoDictionary: [String: Any]? = Bundle.main.infoDictionary) {
        let info = infoDictionary ?? [:]
        guard
            let convexURL = info["ConvexURL"] as? String,
            !convexURL.isEmpty,
            let clerkPublishableKey = info["ClerkPublishableKey"] as? String,
            !clerkPublishableKey.isEmpty
        else {
            fatalError(
                "Missing ConvexURL or ClerkPublishableKey in Info.plist. "
                    + "Copy ios/Secrets.xcconfig.example to ios/Secrets.xcconfig."
            )
        }
        #if DEBUG && HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
        guard Bundle.main.bundleIdentifier == "com.hadithly.live-preview.functional",
            Self.isFunctionalPreviewEndpoint(convexURL),
            clerkPublishableKey.hasPrefix("pk_test_"),
            (info["RevenueCatAPIKey"] as? String ?? "").isEmpty,
            (info["DiagnosticsDSN"] as? String ?? "").isEmpty,
            info["ProtectedCorpusEnabled"] as? String == "NO",
            Self.isValidOptionalOwnerQaKey(info["LocalQaKey"])
        else {
            fatalError("The functional preview requires its own bundle and a local Development configuration.")
        }
        #endif
        self.convexURL = convexURL
        self.clerkPublishableKey = clerkPublishableKey
        self.revenueCatAPIKey = info["RevenueCatAPIKey"] as? String ?? ""
        self.privacyPolicyURL = (info["PrivacyPolicyURL"] as? String).flatMap(URL.init(string:))
        self.termsOfUseURL = (info["TermsOfUseURL"] as? String).flatMap(URL.init(string:))
        self.protectedCorpusEnabled = info["ProtectedCorpusEnabled"] as? String == "YES"
        self.languageRequestsEnabled = info["LanguageRequestsEnabled"] as? String == "YES"
        self.isExternalTestFlight = info["HadithlyReleaseChannel"] as? String == "testflight-beta"
    }
}

enum AppMode {
    static let isFunctionalLocalPreview: Bool = {
        #if DEBUG && HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
        true
        #else
        false
        #endif
    }()

    static let isPrivatePreview: Bool = {
        #if FAWAZ_PREVIEW
        true
        #else
        false
        #endif
    }()
}

struct CurrentPreferencesRow: Decodable {
    let readerPreferences: ReaderPreferences?
    let translationFontSupported: Bool?
}

struct InitialNotificationPreferences: Decodable {
    let enabled: Bool
    let dailyTime: String
    let initialized: Bool
}

enum OnboardingNotificationGrant {
    static let key = "notifications.onboardingGrantOwner"
    private static let generationKey = "notifications.onboardingGrantGeneration"

    struct Claim: Equatable {
        fileprivate let subject: String
        fileprivate let generation: String

        func isCurrent(defaults: UserDefaults = .standard) -> Bool {
            defaults.string(forKey: OnboardingNotificationGrant.key) == subject
                && defaults.string(forKey: OnboardingNotificationGrant.generationKey) == generation
        }
    }

    static func record(subject: String?, defaults: UserDefaults = .standard) {
        defaults.set(UUID().uuidString, forKey: generationKey)
        defaults.set(subject ?? "guest", forKey: key)
    }

    static func claim(subject: String, defaults: UserDefaults = .standard) -> Bool {
        guard let owner = defaults.string(forKey: key), owner == "guest" || owner == subject else { return false }
        if defaults.string(forKey: generationKey) == nil {
            defaults.set(UUID().uuidString, forKey: generationKey)
        }
        if owner == "guest" { defaults.set(subject, forKey: key) }
        return true
    }

    static func claimForSync(subject: String, defaults: UserDefaults = .standard) -> Claim? {
        guard claim(subject: subject, defaults: defaults) else { return nil }
        return capture(subject: subject, defaults: defaults)
    }

    static func capture(subject: String, defaults: UserDefaults = .standard) -> Claim? {
        guard defaults.string(forKey: key) == subject,
            let generation = defaults.string(forKey: generationKey)
        else { return nil }
        return Claim(subject: subject, generation: generation)
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
        defaults.removeObject(forKey: generationKey)
    }

    @MainActor static func synchronize(
        _ grant: Claim, defaults: UserDefaults = .standard,
        capability: @MainActor () throws -> String,
        authorization: @MainActor () async -> Bool,
        initialize: @MainActor (String) async throws -> InitialNotificationPreferences,
        setSyncFailed: @MainActor (Bool) -> Void
    ) async {
        @MainActor func currentCapability() -> String? {
            guard !Task.isCancelled, grant.isCurrent(defaults: defaults) else { return nil }
            return try? capability()
        }

        guard currentCapability() != nil else { return }
        let authorized = await authorization()
        guard let ownedCapability = currentCapability() else { return }
        guard authorized else {
            clear(defaults: defaults)
            setSyncFailed(false)
            return
        }
        do {
            let result = try await initialize(ownedCapability)
            guard currentCapability() != nil else { return }
            defaults.set(result.enabled, forKey: "notifications.dailyEnabled")
            defaults.set(result.dailyTime, forKey: "notifications.dailyTime")
            clear(defaults: defaults)
            setSyncFailed(false)
        } catch {
            guard currentCapability() != nil else { return }
            setSyncFailed(true)
        }
    }
}

/// Process-wide dependency container.
/// Owns the Clerk-configured Convex client; views observe auth through `Clerk.shared`.
@MainActor
@Observable
final class AppEnvironment {
    #if DEBUG
    static weak var activeForStoreVerification: AppEnvironment?
    #endif
    let config: AppConfig
    let hasConfiguredBackend: Bool
    let convex: ConvexClientWithAuth<String>
    let readerPages: ReaderPageContentStore
    let guestData: GuestDataStore
    let library: UserLibraryModel
    let librarySync: LibrarySync
    let push: PushNotificationManager
    let purchases: PurchaseManager
    let preferences: PreferencesStore
    let analytics: UsageStatistics
    let readerExperience: ReaderExperiencePreferences
    let savedSafety: SavedSafetyPreferences
    let offline: OfflineStore
    let widgetProgress = LibraryModel()
    let readingActivity = ReadingActivity()
    private let dailyWidgetWrites = DailyWidgetWriteFence()
    let links = LinkRouter()

    /// Summary of the last completed sign-in sync, surfaced in Settings.
    private(set) var lastSyncSummary: String?
    private var translationFontSyncSession: LibrarySyncSession?
    private(set) var notificationSyncFailed = false
    @ObservationIgnored private var notificationSessionGeneration = UUID()

    private var authStateCancellable: AnyCancellable?
    @ObservationIgnored private var localSignInSync: (
        id: UUID, session: LibrarySyncSession, notificationGrant: OnboardingNotificationGrant.Claim?,
        task: Task<Void, Never>
    )?
    @ObservationIgnored private var widgetAccessOwner: LibrarySyncSession?
    @ObservationIgnored private var widgetAccessPurchaseRevision: Int?
    @ObservationIgnored private var widgetAccessExpiry: Date?
    @ObservationIgnored private var widgetAccessVerification: Task<Void, Never>?
    @ObservationIgnored private var widgetAccessRetryAt: Date?

    init(config: AppConfig = AppConfig(), guestData: GuestDataStore? = nil) {
        // A rotation fixture may run in the installed app's container on a paired phone.
        let isolatedReading = AutomationContext.allows("-IsolatedReaderFixture") || AppMode.isPrivatePreview
        let fixtureNamespace = "com.hadithly.app.reader-fixture"
        let defaults =
            isolatedReading && !AppMode.isPrivatePreview ? UserDefaults(suiteName: fixtureNamespace)! : .standard
        let dataURL =
            AppMode.isPrivatePreview
            ? "http://127.0.0.1:1" : isolatedReading ? "https://example.invalid" : config.convexURL
        self.hasConfiguredBackend = AppConfig.hasBackendEndpoint(dataURL)
        #if DEBUG
        if AutomationContext.allows("-FreshInstallForUITest"), let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        #endif
        #if DEBUG || DIAGNOSTICS_VERIFICATION
        if AutomationContext.allows("-LA1DisableCrashReports") { CrashReporting.shared.setConsent(false) }
        if AutomationContext.allows("-LA1SyntheticCrash") { CrashReporting.shared.setConsent(true) }
        #endif
        #if DEBUG
        if !AppMode.isPrivatePreview, !AppMode.isFunctionalLocalPreview,
            !AutomationContext.isActive || AutomationContext.allows("-LA1SyntheticCrash")
        {
            CrashReporting.shared.startIfConsented()
        }
        #else
        CrashReporting.shared.startIfConsented()
        #endif
        #if DEBUG || DIAGNOSTICS_VERIFICATION
        if AutomationContext.allows("-LA1SyntheticCrash") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { fatalError("LA1SyntheticFailure") }
        }
        #endif
        let evidenceDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "EvidenceDrafts", directoryHint: .isDirectory)
        if !isolatedReading,
            let files = try? FileManager.default.contentsOfDirectory(
                at: evidenceDirectory, includingPropertiesForKeys: [.contentModificationDateKey])
        {
            for file in files {
                if let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                   Date().timeIntervalSince(modified) > 7 * 24 * 60 * 60 {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }
        self.config = config
        #if DEBUG || DIAGNOSTICS_VERIFICATION
        let analyticsFixture =
            config.convexURL == "https://example.invalid"
            && config.clerkPublishableKey == "pk_test_" + Data("example.invalid$".utf8).base64EncodedString()
            && !AppMode.isFunctionalLocalPreview && !AppMode.isPrivatePreview
        let analyticsDefaults = analyticsFixture ? UserDefaults(suiteName: "hadithly.analytics.fixture")! : defaults
        let analyticsAllowed = analyticsFixture
        #else
        let analyticsDefaults = defaults
        let analyticsAllowed = !AppMode.isPrivatePreview
        #endif
        self.analytics = UsageStatistics(
            cloudURL: dataURL, defaults: analyticsDefaults,
            collectionAllowed: analyticsAllowed && !config.isExternalTestFlight)
        self.guestData = guestData ?? GuestDataStore(inMemory: isolatedReading)
        if !AppMode.isPrivatePreview {
            Clerk.configure(
                publishableKey: config.clerkPublishableKey,
                options: isolatedReading
                    ? .init(
                        telemetryEnabled: false, keychainConfig: .init(service: fixtureNamespace), proxyUrl: dataURL)
                    : .init(telemetryEnabled: false))
        }
        self.purchases = PurchaseManager(
            apiKey: isolatedReading ? "" : config.revenueCatAPIKey,
            pendingStore: PendingPurchaseStore(defaults: defaults))
        self.purchases.analytics = self.analytics
        let store = PreferencesStore(userDefaults: defaults)
        self.preferences = store
        self.readerExperience = ReaderExperiencePreferences(defaults: defaults)
        if !isolatedReading {
            WidgetSnapshotStore.saveUILocale(store.preferences.uiLocale)
        }
        self.savedSafety = SavedSafetyPreferences(defaults: defaults)
        #if FAWAZ_PREVIEW
        self.convex = ConvexClientWithAuth(deploymentUrl: dataURL, authProvider: PrivatePreviewAuthProvider())
        #else
        let provider = ClerkConvexAuthProvider()
        self.convex = ConvexClientWithAuth(deploymentUrl: dataURL, authProvider: provider)
        provider.bind(client: convex)
        #endif
        self.readerPages = ReaderPageContentStore(convex: self.convex)
        let purchaseClient = self.convex
        purchases.verifyBackendAccess = { owner in
            try await purchaseClient.action("actions/subscriptions:refresh", with: ["expectedAccountId": owner])
        }
        let libraryClient = self.convex
        self.librarySync = LibrarySync(store: self.guestData, transport: .init(namespace: dataURL, open: {
            let _: String? = try await libraryClient.mutation("users:ensureCurrentUser", with: [:])
            return try await libraryClient.mutation("librarySync:openManifestBinding", with: [:])
        }, acknowledge: { capability, acknowledgement in
            try await libraryClient.mutation("librarySync:acknowledge", with: ["capability": capability, "acknowledgement": acknowledgement])
        }, send: { capability, frame in
            try await libraryClient.mutation("librarySync:applyBatch", with: ["capability": capability, "frame": frame])
        }, retireInvalid: { capability, frame in
            try await libraryClient.mutation("librarySync:retireInvalidFrame", with: ["capability": capability, "clientKey": frame.clientKey, "sequence": frame.sequence])
        }, poll: { capability, pending in
            for try await value in libraryClient.subscribe(to: "librarySync:pollPending", with: ["capability": capability, "pending": pending], yielding: SyncExchange.self).values { return value }
            throw LibrarySyncFailure.invalidReceipt
        }, outcomePage: { capability, request in
            for try await value in libraryClient.subscribe(to: "librarySync:outcomePage", with: ["capability": capability, "request": request], yielding: SyncOutcomePage.self).values { return value }
            throw LibrarySyncFailure.invalidReceipt
        }, savedHeads: { capability in
            libraryClient.subscribe(to: "librarySync:savedHead", with: ["capability": capability], yielding: SavedReadHead.self).mapError { value -> Error in value }.eraseToAnyPublisher()
        }, savedFacts: { capability, continuation in
            var arguments: [String: ConvexEncodable?] = ["capability": capability]
            if let continuation { arguments["continuation"] = continuation }
            for try await value in libraryClient.subscribe(to: "librarySync:savedFactsPage", with: arguments, yielding: SavedFactsReply.self).values { return value }
            throw LibrarySyncFailure.invalidReceipt
        }, savedReference: { capability, hadithID in
            for try await value in libraryClient.subscribe(to: "librarySync:savedReference", with: ["capability": capability, "hadithId": hadithID], yielding: SavedReferenceReply.self).values { return value }
            throw LibrarySyncFailure.invalidReceipt
        }, savedText: { capability, hadithID in
            for try await value in libraryClient.subscribe(to: "librarySync:savedText", with: ["capability": capability, "hadithId": hadithID], yielding: SavedTextReply.self).values { return value }
            throw LibrarySyncFailure.invalidReceipt
        }), currentSession: currentLibrarySession)
        self.library =
            AppMode.isPrivatePreview
            ? UserLibraryModel(guestData: self.guestData)
            : UserLibraryModel(
                convex: convex, guestData: self.guestData, sync: self.librarySync, currentSession: currentLibrarySession
            )
        store.translationAudience = { [weak sync = self.librarySync] in
            guard !AppMode.isPrivatePreview, Clerk.shared.isLoaded, let sync else { return nil }
            guard Clerk.shared.session != nil else { return sync.owner == nil ? .guest : nil }
            guard let session = currentLibrarySession(), sync.owner?.subject == session.subject,
                let context = try? sync.captureWriteContext(), (try? sync.capability(for: context)) != nil
            else { return nil }
            return .account(session)
        }
        let privateLibrary = self.library
        self.librarySync.onOwnerChange = { [weak privateLibrary] _ in privateLibrary?.refresh() }
        self.librarySync.onPartitionChange = { [weak privateLibrary] owner in privateLibrary?.partitionChanged(owner) }
        if !isolatedReading { SettingsExport.clearTemporaryFiles() }
        try? self.guestData.clearAbandonedOutcomeExports()
        let client = convex
        let probeURL = URL(string: dataURL)
        let fixtureOfflineRoot =
            isolatedReading
            ? FileManager.default.temporaryDirectory.appendingPathComponent(fixtureNamespace, isDirectory: true)
            : nil
        let developmentProvider: (@Sendable () async throws -> OfflineManifest?)?
        let layeredLocalAPI: URL?
        #if DEBUG
        layeredLocalAPI = isolatedReading ? nil : probeURL
        if !AppMode.isPrivatePreview, DevelopmentContent.isLocalBackend(probeURL) {
            developmentProvider = {
                for try await manifest in client.subscribe(
                    to: "offlineDumps:getDevelopmentContentManifest", with: [:],
                    yielding: Optional<OfflineManifest>.self
                ).values { return manifest }
                throw OfflineDownloadError.noData
            }
        } else {
            developmentProvider = nil
        }
        #else
        developmentProvider = nil
        layeredLocalAPI = nil
        #endif
        self.offline = OfflineStore(
            rootURL: fixtureOfflineRoot,
            manifestProvider: { locale in
                var args: [String: ConvexEncodable?] = [:]
                if let locale {
                    args["translationLocale"] = locale as ConvexEncodable?
                }
                for try await response in client.subscribe(
                    to: "offlineDumps:getOfflineManifests",
                    with: args,
                    yielding: OfflineManifestsResponse.self
                ).values {
                    return response
                }
                throw OfflineDownloadError.noData
            }, probeBaseURL: probeURL, developmentManifestProvider: developmentProvider,
            publishedContentProvider: isolatedReading
                ? nil
                : PublishedContentProvider(
                    catalog: { after in
                        var args: [String: ConvexEncodable?] = [:]
                        if let after { args["after"] = after }
                        if config.protectedCorpusEnabled { args["accountRestricted"] = true }
                        for try await page in client.subscribe(
                            to: "contentReleases:listPublishedCatalog", with: args,
                            yielding: PublishedContentCatalog.self
                        ).values { return page }
                        throw OfflineDownloadError.noData
                    },
                    manifest: { slug in
                        var args: [String: ConvexEncodable?] = ["collectionSlug": slug]
                        if config.protectedCorpusEnabled { args["accountRestricted"] = true }
                        for try await manifest in client.subscribe(
                            to: "contentReleases:getPublishedManifest", with: args,
                            yielding: Optional<OfflineManifest>.self
                        ).values { return manifest }
                        throw OfflineDownloadError.noData
                    },
                    installedAccess: { slug, version in
                        AsyncThrowingStream { continuation in
                            let task = Task {
                                do {
                                    var args: [String: ConvexEncodable?] = [
                                        "collectionSlug": slug, "contentVersion": version,
                                    ]
                                    if config.protectedCorpusEnabled { args["accountRestricted"] = true }
                                    for try await grant in client.subscribe(
                                        to: "contentReleases:getInstalledAccess",
                                        with: args,
                                        yielding: Optional<InstalledContentAccess>.self
                                    ).values {
                                        continuation.yield(grant)
                                    }
                                    continuation.finish()
                                } catch { continuation.finish(throwing: error) }
                            }
                            continuation.onTermination = { _ in task.cancel() }
                        }
                    },
                    translationOverlay: { slug, version, locale, knownVersion in
                        var args: [String: ConvexEncodable?] = [
                            "collectionSlug": slug, "contentVersion": version, "locale": locale,
                        ]
                        if let knownVersion { args["knownVersion"] = knownVersion }
                        for try await response in client.subscribe(
                            to: "v2TranslationOverlays:download", with: args,
                            yielding: OfflineTranslationOverlayResponse.self
                        ).values { return response }
                        throw OfflineDownloadError.noData
                    },
                    accountSubject: { config.protectedCorpusEnabled ? currentLibrarySession()?.subject : nil },
                    accountToken: { subject in
                        guard config.protectedCorpusEnabled, let session = currentLibrarySession(),
                            session.subject == subject, let token = try await Clerk.shared.session?.getToken(),
                            currentLibrarySession() == session
                        else { return nil }
                        return token
                    }),
            layeredLocalAPI: layeredLocalAPI,
            layeredHostedAPI: isolatedReading
                ? nil
                : probeURL.flatMap {
                    if $0.scheme == "https" { return $0 }
                    guard config.clerkPublishableKey.hasPrefix("pk_test_") else { return nil }
                    return LayeredContentClient.accountOrigins(for: $0)?.api
                },
            layeredHostedAccount: {
                guard let session = currentLibrarySession() else { return nil }
                return LayeredContentClient.Account(
                    sessionID: session.id, subject: session.subject,
                    isCurrent: { await currentLibrarySession() == session },
                    token: {
                        guard await currentLibrarySession() == session else { return nil }
                        return try await Clerk.shared.session?.getToken()
                    })
            })
        let library = self.library
        let offline = self.offline
        if !AppMode.isPrivatePreview { offline.analytics = analytics }
        for slug in ReaderModels.collections.map(\.slug) + [DevelopmentContent.slug] {
            offline.setAnchorProvider(for: slug) { [weak library, weak offline] in
                let content = offline?.installedCuratedManifest(for: slug)
                return Self.offlineAnchors(for: slug, library: library, content: content)
            }
        }
        offline.publishedAnchorProvider = { [weak library, weak offline] slug in
            Self.offlineAnchors(for: slug, library: library, content: offline?.installedCuratedManifest(for: slug))
        }
        self.push = PushNotificationManager.shared
        if !isolatedReading, currentLibrarySession() != nil {
            self.widgetProgress.start(convex: convex, scope: library.actionScope)
        } else {
            self.widgetProgress.stop()
        }
        self.push.uploadHandler = { [weak self] token in
            guard !isolatedReading, !AppMode.isFunctionalLocalPreview, let self, Clerk.shared.session != nil else {
                return
            }
            let prefs = self.preferences.preferences
            let tzOffsetMinutes = Double(-TimeZone.current.secondsFromGMT() / 60)
            try? await self.convex.mutation(
                "library:savePushToken",
                with: [
                    "token": token as ConvexEncodable?,
                    "platform": "ios" as ConvexEncodable?,
                    "timezone": TimeZone.current.identifier as ConvexEncodable?,
                    "uiLocale": prefs.uiLocale as ConvexEncodable?,
                    "translationLocale": prefs.translationLocale as ConvexEncodable?,
                    "tzOffsetMinutes": tzOffsetMinutes as ConvexEncodable?,
                ]
            )
        }
        self.push.openHandler = { [weak self] payload in
            self?.links.handleNotification(payload)
        }

        // Explicit preference changes sync to Convex while signed in; while
        // signed out they stay device-local and merge on the next sign-in.
        store.onPreferencesChanged = { [weak self] updated in
            guard !isolatedReading, let self else { return }
            WidgetSnapshotStore.saveUILocale(updated.uiLocale)
#if DEBUG
            if AutomationContext.allows("-NativePolishFixture") || AutomationContext.allows("-NativeFinishingFixture") { return }
#endif
            self.syncPreferences(updated)
            self.startDailyWidgetRefresh()
        }

        if !isolatedReading {
            readingActivity.invalidateWidgetSnapshot = { WidgetSnapshotStore.saveReadingActivity(nil) }
        }

        // Personal-data subscriptions must follow the Convex session: a
        // subscription opened before authentication errors and stays empty.
        if !AppMode.isPrivatePreview {
            authStateCancellable = convex.authState
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard let self else { return }
                    self.library.refresh()
                    let layeredAccountChanged = self.offline.layeredAccountChanged()
                    if self.config.protectedCorpusEnabled {
                        self.offline.publishedAccountChanged()
                    }
                    if layeredAccountChanged || self.config.protectedCorpusEnabled {
                        Task { await self.offline.refreshContentCatalog() }
                    }
                }
        }
        #if DEBUG
        Self.activeForStoreVerification = self
        #endif
    }

    /// Guest data is claimed and settled by the captured account's LibrarySync.
    /// Completion never clears the guest store.
    func completeSignIn() async {
        guard let session = currentLibrarySession() else { return }
        if AppMode.isFunctionalLocalPreview {
            // The local onboarding route and restored-session observer may arrive
            // together. Join one owned sync rather than write twice.
            if let active = localSignInSync, active.session == session {
                let requestedGrant = OnboardingNotificationGrant.claimForSync(subject: session.subject)
                let generation = notificationSessionGeneration
                await active.task.value
                if let requestedGrant, requestedGrant != active.notificationGrant, requestedGrant.isCurrent(),
                    !Task.isCancelled, notificationSessionGeneration == generation, currentLibrarySession() == session,
                    let task = scheduleLocalSignInSync(for: session)
                {
                    await task.value
                }
            } else if let task = scheduleLocalSignInSync(for: session) {
                await task.value
            }
        } else {
            await performSignInSync(
                session, pendingNotification: OnboardingNotificationGrant.claimForSync(subject: session.subject),
                notificationGeneration: notificationSessionGeneration)
        }
    }

    /// A verified Clerk session may enter the local app while its backend
    /// synchronization is unavailable. This never grants corpus/purchase access.
    @discardableResult
    func scheduleLocalSignInSync(for session: LibrarySyncSession) -> Task<Void, Never>? {
        guard AppMode.isFunctionalLocalPreview, currentLibrarySession() == session else { return nil }
        if let active = localSignInSync, active.session == session { return active.task }
        localSignInSync?.task.cancel()
        let id = UUID()
        let pendingNotification = OnboardingNotificationGrant.claimForSync(subject: session.subject)
        let notificationGeneration = notificationSessionGeneration
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            self.traceLocalSignInSync("background sync started")
            defer {
                if self.localSignInSync?.id == id { self.localSignInSync = nil }
                self.traceLocalSignInSync("background sync ended")
            }
            await self.performSignInSync(
                session, pendingNotification: pendingNotification, notificationGeneration: notificationGeneration)
        }
        localSignInSync = (id, session, pendingNotification, task)
        return task
    }

    private func traceLocalSignInSync(_ stage: String) {
        #if DEBUG
        if AppMode.isFunctionalLocalPreview { print("Functional preview account sync: \(stage)") }
        #endif
    }

    private func localSyncMayContinue(_ session: LibrarySyncSession) -> Bool {
        currentLibrarySession() == session && (!AppMode.isFunctionalLocalPreview || !Task.isCancelled)
    }

    private func performSignInSync(
        _ session: LibrarySyncSession, pendingNotification: OnboardingNotificationGrant.Claim?,
        notificationGeneration: UUID
    ) async {
        guard localSyncMayContinue(session) else { return }
        @MainActor func ownsNotificationGrant() -> Bool {
            !Task.isCancelled && notificationSessionGeneration == notificationGeneration
                && currentLibrarySession() == session && pendingNotification?.isCurrent() == true
        }
        traceLocalSignInSync("waiting for Convex authentication")
        guard await waitForConvexAuthentication(), localSyncMayContinue(session) else {
            if ownsNotificationGrant() { notificationSyncFailed = true }
            if AppMode.isFunctionalLocalPreview && localSyncMayContinue(session) {
                lastSyncSummary = String(localized: "Saved items could not load")
            }
            traceLocalSignInSync("Convex authentication unavailable or session changed")
            return
        }
        traceLocalSignInSync("activating library sync")
        await librarySync.activate(session)
        guard localSyncMayContinue(session), librarySync.owner?.subject == session.subject else {
            if ownsNotificationGrant() { notificationSyncFailed = true }
            return
        }
        do {
            let context = try librarySync.captureWriteContext()
            let capability = try librarySync.capability(for: context)
            traceLocalSignInSync("ensuring account")
            let _: String? = try await convex.mutation(
                "users:ensureCurrentUser",
                with: [
                    "capability": capability,
                    "preferredLanguage": preferences.preferences.translationLocale,
                    "readerPreferences": Self.wireDict(for: preferences.preferences),
                ])
            guard localSyncMayContinue(session) else { return }
            traceLocalSignInSync("adopting preferences")
            await adoptServerPreferences(capability: capability, session: session)
            guard localSyncMayContinue(session) else { return }
            traceLocalSignInSync("reconciling purchase identity")
            await purchases.logIn(appUserID: session.subject)
            guard localSyncMayContinue(session) else { return }
            lastSyncSummary = nil
            library.refresh()
            traceLocalSignInSync("syncing notifications")
            await push.uploadTokenIfNeeded()
            guard localSyncMayContinue(session) else { return }
            if let pendingNotification, ownsNotificationGrant() {
                await syncOnboardingNotification(
                    grant: pendingNotification, context: context, generation: notificationGeneration)
            }
            traceLocalSignInSync("sync complete")
        } catch {
            if localSyncMayContinue(session) {
                lastSyncSummary = String(localized: "Saved items could not load")
                if ownsNotificationGrant() { notificationSyncFailed = true }
            }
            traceLocalSignInSync("sync unavailable")
        }
    }

    /// A pending durable account deletion withholds all local reading stats,
    /// including across relaunch. An unreadable deletion ledger fails closed.
    private static func legacyReadingWidgetAppearanceKey(_ subject: String) -> String {
        let digest = SHA256.hash(data: Data(subject.utf8)).map { String(format: "%02x", $0) }.joined()
        return "readingWidget.appearance.v1.\(digest)"
    }

    var canCustomizeReadingWidgets: Bool {
        guard case .localAccount(let session)? = currentReadingActivityScope(Clerk.shared),
            session == currentLibrarySession(), permitsReadingActivity(.localAccount(session))
        else { return false }
        return purchases.hasProEntitlement
    }

    var currentWidgetAppearance: ReadingWidgetAppearance {
        switch preferences.preferences.appScenery(systemDark: false) {
        case .original: .wadiRum
        case .paper: .ergChebbi
        case .quiet: .alAhsa
        case .classic: .petra
        case .bold: .sinai
        case .serene: .musandam
        }
    }

    var currentWidgetShowsScenery: Bool {
        UserDefaults.standard.object(forKey: "scenery.app.image") as? Bool ?? true
    }

    func updateWidgetStyle() {
        guard readingActivity.invalidateWidgetSnapshot != nil else { return }
        WidgetSnapshotStore.saveWidgetStyle(
            .init(appearance: currentWidgetAppearance, showsScenery: currentWidgetShowsScenery))
    }

    func updateReadingWidget(scope: ReadingActivityScope?) {
        guard readingActivity.invalidateWidgetSnapshot != nil else { return }
        updateWidgetStyle()
        guard let scope, permitsReadingActivity(scope), currentReadingActivityScope(Clerk.shared) == scope else {
            clearWidgetPremiumAccess()
            WidgetSnapshotStore.saveReadingActivity(nil)
            return
        }
        updateWidgetAccess(scope: scope)
        // Styling is shared across all widget providers, independently from
        // reading history. Never persist an unbounded paid color in a snapshot.
        WidgetSnapshotStore.saveReadingActivity(
            readingActivity.widgetSnapshot(scope: scope, locale: preferences.preferences.uiLocale))
    }

    private func clearWidgetPremiumAccess() {
        widgetAccessVerification?.cancel()
        widgetAccessVerification = nil
        widgetAccessOwner = nil
        widgetAccessPurchaseRevision = nil
        widgetAccessExpiry = nil
        widgetAccessRetryAt = nil
        if readingActivity.invalidateWidgetSnapshot != nil { WidgetSnapshotStore.savePremiumWidgetAccess(nil) }
    }

    private func widgetAccessIsCurrent(_ session: LibrarySyncSession, revision: Int) -> Bool {
        widgetAccessOwner == session && widgetAccessPurchaseRevision == revision
            && purchases.operationRevision == revision && currentLibrarySession() == session
            && currentReadingActivityScope(Clerk.shared) == .localAccount(session) && canCustomizeReadingWidgets
    }

    private func publishWidgetAccess() {
        guard let owner = widgetAccessOwner, let revision = widgetAccessPurchaseRevision,
            widgetAccessIsCurrent(owner, revision: revision),
            let expiry = widgetAccessExpiry, expiry > .now
        else {
            WidgetSnapshotStore.savePremiumWidgetAccess(nil)
            return
        }
        WidgetSnapshotStore.savePremiumWidgetAccess(.init(expiresAt: expiry))
    }

    private func updateWidgetAccess(scope: ReadingActivityScope) {
        guard case .localAccount(let session) = scope, canCustomizeReadingWidgets else {
            clearWidgetPremiumAccess()
            return
        }
        let revision = purchases.operationRevision
        if widgetAccessOwner != session || widgetAccessPurchaseRevision != revision {
            clearWidgetPremiumAccess()
            widgetAccessOwner = session
            widgetAccessPurchaseRevision = revision
        }
        publishWidgetAccess()
        guard widgetAccessVerification == nil, widgetAccessRetryAt.map({ $0 <= .now }) ?? true else { return }
        // Only one owner-scoped status stream. It gates the paid widget types
        // independently of the chosen device appearance.
        widgetAccessVerification = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let stream = self.convex.subscribe(to: "subscriptions:getStatus", yielding: SubscriptionStatus.self)
                for try await status in stream.values {
                    guard !Task.isCancelled, self.widgetAccessIsCurrent(session, revision: revision) else { return }
                    let now = Date.now.timeIntervalSince1970 * 1000
                    if status.accountId == session.subject, status.subscriptionTier == "pro",
                        let expiry = status.entitlementExpiresAt, expiry.isFinite, expiry > now
                    {
                        self.widgetAccessExpiry = Date(timeIntervalSince1970: expiry / 1000)
                    } else {
                        self.widgetAccessExpiry = nil
                    }
                    self.publishWidgetAccess()
                }
            } catch {
                guard !Task.isCancelled, self.widgetAccessIsCurrent(session, revision: revision) else { return }
            }
            guard !Task.isCancelled, self.widgetAccessIsCurrent(session, revision: revision) else { return }
            // Keep an already verified, finite grant valid offline until its
            // actual expiry. A server "free" event clears it immediately.
            self.widgetAccessVerification = nil
            self.widgetAccessRetryAt = .now.addingTimeInterval(30)
            self.publishWidgetAccess()
        }
    }

    func permitsReadingActivity(_ scope: ReadingActivityScope) -> Bool {
        guard case .localAccount(let session) = scope else { return true }
        guard currentLibrarySession() == session else { return false }
        do {
            return try guestData.deletionPhase(subject: session.subject, namespace: config.convexURL) == nil
        } catch {
            return false
        }
    }

    func commitOnboardingGoal(_ goal: ReadingGoal, audience: AutomaticTranslationAudience) -> Bool {
        guard let scope = currentReadingActivityScope(Clerk.shared),
            permitsReadingActivity(scope)
        else { return false }
        return readingActivity.commitOnboardingGoal(goal, audience: audience, verifiedScope: scope)
    }

    func acceptOnboardingNotificationGrant(subject: String?) async {
        guard currentLibrarySession()?.subject == subject else { return }
        OnboardingNotificationGrant.record(subject: subject)
        await completeSignIn()
    }

    func clearOnboardingNotificationGrant() {
        OnboardingNotificationGrant.clear()
        notificationSyncFailed = false
    }

    private func syncOnboardingNotification(
        grant: OnboardingNotificationGrant.Claim, context: LibraryWriteContext, generation: UUID
    ) async {
        await OnboardingNotificationGrant.synchronize(
            grant,
            capability: {
                guard self.notificationSessionGeneration == generation else { throw LibrarySyncFailure.sessionChanged }
                return try self.librarySync.capability(for: context)
            },
            authorization: {
                let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                return status == .authorized || status == .provisional || status == .ephemeral
            },
            initialize: { capability in
                let prefs = self.preferences.preferences
                return try await self.convex.mutation("library:initializeDailyNotification", with: [
                    "capability": capability as ConvexEncodable?,
                    "timezone": TimeZone.current.identifier as ConvexEncodable?,
                    "uiLocale": prefs.uiLocale as ConvexEncodable?,
                    "translationLocale": prefs.translationLocale as ConvexEncodable?,
                    "tzOffsetMinutes": Double(-TimeZone.current.secondsFromGMT() / 60) as ConvexEncodable?,
                ])
            },
            setSyncFailed: { self.notificationSyncFailed = $0 })
    }

    func accountSessionChanged(from previousSubject: String?, to nextSubject: String?) {
        notificationSessionGeneration = UUID()
        clearWidgetPremiumAccess()
        if case .localAccount(let bound)? = readingActivity.boundScope, currentLibrarySession() != bound {
            readingActivity.unbind()
        }
        if let active = localSignInSync, currentLibrarySession() != active.session {
            active.task.cancel()
            localSignInSync = nil
        }
        if let previousSubject, let nextSubject, previousSubject != nextSubject { analytics.clearPending() }
        purchases.clearAccount()
        notificationSyncFailed = false
        SettingsExport.clearTemporaryFiles()
        librarySync.deactivate()
        library.refresh()
        widgetProgress.stop()
        if currentLibrarySession() != nil {
            widgetProgress.start(convex: convex, scope: library.actionScope)
        }
    }

    /// Rendering is invalidated before account-specific background work stops.
    func handleSignOut() {
        notificationSessionGeneration = UUID()
        clearWidgetPremiumAccess()
        if case .localAccount? = readingActivity.boundScope { readingActivity.unbind() }
        localSignInSync?.task.cancel()
        localSignInSync = nil
        offline.layeredAccountChanged()
        notificationSyncFailed = false
        SettingsExport.clearTemporaryFiles()
        librarySync.deactivate()
        analytics.clearPending()
        library.refresh()
        widgetProgress.stop()
        purchases.logOut()
    }

    /// Durable phases allow a retry even after the backend account is gone.
    func deleteAccount(_ captured: LibrarySyncSession) async throws {
        guard currentLibrarySession() == captured, let user = Clerk.shared.session?.user,
              user.id == captured.subject else { throw LibrarySyncFailure.sessionChanged }
        let client = convex
        let flow = LibraryAccountDeletion(store: guestData, namespace: config.convexURL,
            currentSession: currentLibrarySession,
            invalidate: { [self] in
                clearWidgetPremiumAccess()
                analytics.setUserChoice(false)
                SettingsExport.clearTemporaryFiles()
                if case .localAccount(let bound)? = readingActivity.boundScope, bound == captured {
                    readingActivity.unbind()
                }
                librarySync.deactivate()
                library.refresh()
            },
            prepare: {
                try await client.mutation("users:prepareAccountDeletion", with: [:])
            }, erase: { authorization in
                try await client.mutation("users:deleteCurrentUser", with: ["authorization": authorization])
            },
            cleanup: { subject in
                try EvidenceLocalDrafts.clear(for: subject)
                guard self.readingActivity.delete(account: ReadingActivityScope.accountStorageKey(subject)) else {
                    throw LibrarySyncFailure.storeUnavailable
                }
                UserDefaults.standard.removeObject(forKey: Self.legacyReadingWidgetAppearanceKey(subject))
                self.preferences.clearAutomaticTranslation(subject: subject)
                UserDefaults.standard.removeObject(forKey: "q1.appAttest.\(subject)")
            }, deleteIdentity: { expected in
                guard currentLibrarySession() == expected else { throw LibrarySyncFailure.sessionChanged }
                try await user.delete()
            })
        try await flow.run(captured)
        if currentLibrarySession() == nil { handleSignOut() }
    }

    private func syncPreferences(_ updated: ReaderPreferences) {
        guard let session = currentLibrarySession(), let context = try? librarySync.captureWriteContext() else { return }
        Task { [weak self] in
            guard let self, currentLibrarySession() == session, let capability = try? librarySync.capability(for: context) else { return }
            try? await self.convex.mutation(
                "users:updateReaderPreferences",
                with: ["capability": capability, "readerPreferences": Self.wireDict(for: updated, includeTranslationFont: translationFontSyncSession == session)]
            )
            guard currentLibrarySession() == session else { return }
            // N1: a locale change must also reach this device's push row so
            // the next notification is materialized in the new translation.
            // No-ops when no APNs token is registered yet.
            await self.push.uploadTokenIfNeeded()
        }
    }

    private var dailyWidgetProjection: DailyWidgetProjection {
        let prefs = preferences.preferences
        return DailyWidgetProjection(
            locale: prefs.translationLocale, timezone: TimeZone.current.identifier,
            arabicVisible: prefs.arabicVisible, translationVisible: prefs.translationVisible
        )
    }

    func observeDailyWidgetProjection() -> DailyWidgetWriteFence.Request {
        dailyWidgetWrites.observe(dailyWidgetProjection)
    }

    @discardableResult
    func startDailyWidgetRefresh(after observation: DailyWidgetWriteFence.Request? = nil) -> Task<Void, Never>? {
        let projection = dailyWidgetProjection
        if let observation, !dailyWidgetWrites.isCurrent(observation, projection: projection) { return nil }
        let request = dailyWidgetWrites.begin(projection)
        return Task { await refreshDailyWidget(request) }
    }

    /// Match the existing dailyReadingReference backend contract; never derive a
    /// new printed number or change the exact Reader tap target.
    private func dailyWidgetDisplayReference(_ payload: DailyWidgetPayload) -> String {
        guard let target = payload.readerTarget,
            target.reference.kind == "provider",
            target.reference.collectionSlug == payload.collectionSlug,
            target.reference.providerHadithId == payload.providerHadithId,
            target.canonicalId == "\(target.reference.provider):\(payload.collectionSlug):\(payload.providerHadithId)"
        else { return payload.reference }
        let title = LibraryEditionGroup.collectionDisplayTitle(for: payload.collectionSlug, original: payload.reference)
        guard title != payload.reference else { return payload.reference }
        let id = payload.providerHadithId
        let canonical = "sunnah_now:\(payload.collectionSlug):\(id)"
        if target.reference.provider == "sunnah_now", target.canonicalId == canonical,
            id.range(of: "^[1-9][0-9]{0,11}$", options: .regularExpression) != nil
        {
            let suffix = " · \(id)"
            return payload.reference.hasSuffix(suffix) ? title + suffix : payload.reference
        }
        return title
    }

    private func refreshDailyWidget(_ request: DailyWidgetWriteFence.Request) async {
        defer { dailyWidgetWrites.finish(request) }
        guard dailyWidgetWrites.isCurrent(request, projection: dailyWidgetProjection) else { return }
        let projection = request.projection
        do {
            let payload: DailyWidgetPayload? = try await convex.action(
                "actions/daily:getDailyWidgetPayload",
                with: [
                    "timezone": projection.timezone,
                    "translationLocale": projection.locale,
                    "arabicVisible": projection.arabicVisible,
                    "translationVisible": projection.translationVisible,
                ]
            )
            dailyWidgetWrites.applyIfCurrent(request, projection: dailyWidgetProjection) {
                let snapshot = payload.map { $0.snapshot(displayReference: dailyWidgetDisplayReference($0)) }
                guard snapshot.map(projection.matches) ?? true else { return }
                WidgetSnapshotStore.saveDaily(snapshot)
            }
        } catch is CancellationError {
            return
        } catch {
            dailyWidgetWrites.applyIfCurrent(request, projection: dailyWidgetProjection) {
                _ = WidgetSnapshotStore.markDailyOffline(projection)
            }
        }
    }

    func markDailyWidgetOffline(after observation: DailyWidgetWriteFence.Request) {
        dailyWidgetWrites.applyOfflineIfIdle(observation, projection: dailyWidgetProjection) {
            _ = WidgetSnapshotStore.markDailyOffline(observation.projection)
        }
    }

    /// Adopts the authoritative stored preferences when the server row is
    /// newer than the device (another device made the latest explicit change).
    private func adoptServerPreferences(capability: String, session: LibrarySyncSession) async {
        guard
            let row = try? await convex
                .subscribe(to: "users:getCurrentUserPreferences", with: ["capability": capability], yielding: CurrentPreferencesRow.self)
                .values
                .first(where: { _ in true }),
            currentLibrarySession() == session,
            let server = row.readerPreferences
        else { return }
        let supported = row.translationFontSupported == true
        translationFontSyncSession = supported ? session : nil
        let localIsNewer = preferences.preferences.updatedAt >= server.updatedAt
        preferences.adoptServer(server, preserveTranslationFont: !supported)
        if supported && localIsNewer { syncPreferences(preferences.preferences) }
        WidgetSnapshotStore.saveUILocale(preferences.preferences.uiLocale)
    }

    /// Wire encoding for the platform-neutral preference payload. All numbers
    /// travel as Double because Convex `v.number()` rejects integer wrappers.
    private static func wireDict(for prefs: ReaderPreferences, includeTranslationFont: Bool = false) -> [String: ConvexEncodable?] {
        var result: [String: ConvexEncodable?] = [
            "schemaVersion": Double(prefs.schemaVersion) as ConvexEncodable?,
            "uiLocale": prefs.uiLocale as ConvexEncodable?,
            "translationLocale": prefs.translationLocale as ConvexEncodable?,
            "readingDirection": prefs.readingDirection.rawValue as ConvexEncodable?,
            "appTheme": prefs.appTheme.rawValue as ConvexEncodable?,
            "readerTheme": prefs.readerTheme.rawValue as ConvexEncodable?,
            "usesSeparateReaderTheme": prefs.usesSeparateReaderTheme as ConvexEncodable?,
            "arabicFont": prefs.arabicFont.rawValue as ConvexEncodable?,
            "arabicFontSize": prefs.arabicFontSize as ConvexEncodable?,
            "translationFontSize": prefs.translationFontSize as ConvexEncodable?,
            "arabicVisible": prefs.arabicVisible as ConvexEncodable?,
            "translationVisible": prefs.translationVisible as ConvexEncodable?,
            "updatedAt": prefs.updatedAt as ConvexEncodable?,
        ]
        if includeTranslationFont && !prefs.translationFont.isDeviceOnly {
            result["translationFont"] = prefs.translationFont.rawValue
        }
        return result
    }

    /// Saved and reading position anchors that a base update protects when the installed version covers them.
    private static func offlineAnchors(for slug: String, library: UserLibraryModel?, content: OfflineManifest?) -> Set<
        String
    > {
        guard let library else { return [] }
        var anchors = Set<String>()
        func canonicalId(collectionSlug: String, hadithNumber: String?) -> String? {
            guard collectionSlug == slug, let hadithNumber, !hadithNumber.isEmpty else { return nil }
            if let content {
                return content.chunks.first { $0.number == hadithNumber }?.canonicalId
            }
            return "sunnah_now:\(slug):\(hadithNumber)"
        }
        for item in library.savedItems {
            if let id = canonicalId(collectionSlug: item.hadith?.collectionSlug ?? "", hadithNumber: item.hadith?.hadithNumber) {
                anchors.insert(id)
            }
        }
        for entry in [library.bookmarks, library.favorites, library.notes].joined() {
            if let id = canonicalId(collectionSlug: entry.hadith?.collectionSlug ?? "", hadithNumber: entry.hadith?.hadithNumber) {
                anchors.insert(id)
            }
        }
        for entry in library.progress where entry.collectionSlug == slug {
            if let position = entry.position {
                if content != nil {
                    if let id = canonicalId(collectionSlug: slug, hadithNumber: position.anchor.providerHadithId) {
                        anchors.insert(id)
                    }
                } else {
                    anchors.insert("\(position.anchor.provider):\(slug):\(position.anchor.providerHadithId)")
                }
            } else if let hadith = entry.hadith,
                      let id = canonicalId(collectionSlug: slug, hadithNumber: hadith.hadithNumber)
            {
                anchors.insert(id)
            }
        }
        return anchors
    }



    private func waitForConvexAuthentication(timeout: TimeInterval = 15) async -> Bool {
        for _ in 0..<Int(timeout * 4) {
            if AppMode.isFunctionalLocalPreview && Task.isCancelled { return false }
            if case .authenticated = await currentAuthState() {
                return true
            }
            // Session sync normally logs Convex in via the auth provider;
            // this nudge covers races right after sign-in.
            _ = await convex.loginFromCache()
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    private func currentAuthState() async -> AuthState<String> {
        // A CurrentValueSubject replays its current value immediately, so
        // this returns without waiting for a state change.
        await convex.authState.values.first(where: { _ in true }) ?? .unauthenticated
    }
}


@MainActor
func currentLibrarySession() -> LibrarySyncSession? {
    guard !AppMode.isPrivatePreview else { return nil }
    guard let session = Clerk.shared.session, session.status == .active, let subject = session.user?.id else { return nil }
    return .init(id: session.id, subject: subject)
}

@MainActor
func currentReadingActivityScope(_ clerk: Clerk?) -> ReadingActivityScope? {
    guard let clerk else { return nil }
    return ReadingActivityScope.verified(
        loaded: clerk.isLoaded, privateFixture: AppMode.isPrivatePreview,
        activeSession: currentLibrarySession(),
        publishedSessionID: clerk.session?.id, publishedUserSubject: clerk.user?.id)
}
