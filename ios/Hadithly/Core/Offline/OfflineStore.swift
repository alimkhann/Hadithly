import Foundation
import Network
import Observation

/// Wire shape of `offlineDumps:getOfflineManifests`. Decoded from the first
/// subscription emission (the SDK has no one-shot query call).
struct OfflineManifestsResponse: Decodable, Sendable {
    let bases: [OfflineManifest]
    let packs: [OfflineManifest]
}

enum OfflineEnqueueResult: Equatable, Sendable {
    case started
    case alreadyActive
    case blocked(reason: String)
}

/// O2 download manager. Owns the on-disk layout, the device-local registry,
/// and the verify → stage → migrate-check → activate pipeline:
///
///     <root>/<slug>/base/<od1-hex>/dump.json (+ manifest.json)
///     <root>/<slug>/pack-<locale>/<od1-hex>/pack.json (+ manifest.json)
///     <root>/registry.json
///
/// The reader only ever touches the registry's `activeBase` pointer. Every
/// mutation is idempotent: re-running boot, refresh, download, activation,
/// or deletion converges to the same end state, and a crash at any point
/// leaves the previous version usable.
@MainActor
@Observable
final class OfflineStore {
    var analytics: UsageStatistics?
    typealias ManifestProvider = (String?) async throws -> OfflineManifestsResponse

    private(set) var registry: OfflineRegistry
    private(set) var bases: [String: OfflineManifest] = [:]
    private(set) var packs: [String: OfflineManifest] = [:] // "slug#locale" -> manifest
    private(set) var progress: [String: Double] = [:]
    private enum Notice: Equatable {
        case message(String)
        case translationRollback(collection: String, digest: String)
        case collectionRollback(collection: String, locale: String)

        var label: String {
            switch self {
            case .message(let label): label
            case .translationRollback: "Could not update the selected edition."
            case .collectionRollback: "The previous edition is unavailable."
            }
        }

        var isRollback: Bool {
            switch self {
            case .message: false
            case .translationRollback, .collectionRollback: true
            }
        }
    }

    private var notice: Notice?
    private(set) var lastError: String? {
        get { notice?.label }
        set { notice = newValue.map(Notice.message) }
    }

    private let rootURL: URL
    private let chunkDirectory: URL
    private let transport: OfflineDownloadTransport
    private let manifestProvider: ManifestProvider?
    private let developmentManifestProvider: (@Sendable () async throws -> OfflineManifest?)?
    private(set) var developmentManifest: OfflineManifest?
    private let publishedContentProvider: PublishedContentProvider?
    private(set) var publishedCollections: [PublishedContentCollection] = []
    private var catalogCursor: String?
    private var catalogRequest: (id: UUID, account: String?)?
    private var publishedManifests: [String: OfflineManifest] = [:]
    private var publisherManifestsRefreshedSinceCatalog: Set<String> = []
    private var deniedVersions: Set<String> = []
    private var publishedRefreshGenerations: [String: Int] = [:]
    var publishedAnchorProvider: ((String) -> Set<String>)?
    private var developmentRefreshGeneration = 0
    private let appVersion: String
    private var layeredClient: LayeredContentClient?
    private var layeredInstallation: LayeredInstallation?
    private var layeredCatalogURL: URL?
    private let layeredLocalAPI: URL?
    private let layeredDownloadOnCellular: @MainActor () -> Bool
    private let guestLayeredPositionURL: URL?
    private var recentLayeredWindowURL: URL? {
        guestLayeredPositionURL?.deletingLastPathComponent().appendingPathComponent("recent-window-v1.json")
    }
    private var latestRecentCapture = Date.distantPast
    private(set) var guestLayeredPositions: [GuestLayeredReadingPosition] = []
    var guestLayeredPosition: GuestLayeredReadingPosition? { guestLayeredPositions.first }
    private let layeredHostedAPI: URL?
    private let layeredHostedAccount: @MainActor () -> LayeredContentClient.Account?
    private var layeredSession: LibrarySyncSession?
    private var publisherTopicAccountEpoch = UUID()
    private var layeredCatalog: [LayeredCatalogPage.Item] = []
    private(set) var layeredCursor: String?
    private var layeredCatalogRequest: UUID?
    private var layeredCatalogLoaded = false
    private struct LayeredRun {
        let id: UUID
        let task: Task<Void, Never>
    }

    private var layeredRuns: [String: LayeredRun] = [:]
    private var retiringLayeredRuns: [String: LayeredRun] = [:]
    private var layeredMutations: Set<String?> = []
    private var layeredProgress: [String: OfflineCollectionStatus] = [:]
    private struct LayeredInterruptedDownload {
        let locale: String?
        let pinned: LayeredSelection?
        let status: OfflineCollectionStatus
    }
    private var interruptedLayeredDownloads: [String: LayeredInterruptedDownload] = [:]
    private var loadedRetainedCollections = false
    private(set) var layeredCatalogOffline = false
    private var installedLayered: [String: LayeredSelection] = [:]
    private var translationSlots: [String: [LayeredInstallation.TranslationSlot]] = [:]
    private var layeredRollback = Set<String>()
    private(set) var retainedLayeredCollections: [(slug: String, name: String)] = []
    /// Base URL for the pool-independent reachability probe (see
    /// OfflineProbe). When set, manifest fetches check it first so a
    /// stalled network fails the run visibly instead of queueing forever.
    private let probeBaseURL: URL?
    private let fileManager = FileManager.default
    /// One live run per collection: starting a second collection must never
    /// cancel the first. A single shared task meant only one collection
    /// could download at a time.
    private var runTasks: [String: Task<Void, Never>] = [:]
    private var dumpCache: [String: OfflineBaseDump] = [:]
    private var packCache: [String: OfflineTranslationPack] = [:]
    private var overlaySyncs: Set<URL> = []

    init(
        rootURL: URL? = nil,
        chunkDirectory: URL? = nil,
        transport: OfflineDownloadTransport = URLSessionOfflineTransport(),
        appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0",
        manifestProvider: ManifestProvider? = nil,
        probeBaseURL: URL? = nil,
        developmentManifestProvider: (@Sendable () async throws -> OfflineManifest?)? = nil,
        publishedContentProvider: PublishedContentProvider? = nil,
        layeredLocalAPI: URL? = nil,
        layeredHostedAPI: URL? = nil,
        layeredDownloadOnCellular: (@MainActor () -> Bool)? = nil,
        layeredHostedAccount: @escaping @MainActor () -> LayeredContentClient.Account? = { nil }
    ) {
        let base = rootURL ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("offline", isDirectory: true)
        self.rootURL = base
        self.chunkDirectory =
            chunkDirectory
            ?? fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("reading-cache", isDirectory: true)
        self.transport = transport
        self.appVersion = appVersion
        self.manifestProvider = manifestProvider
        self.developmentManifestProvider = developmentManifestProvider
        self.publishedContentProvider = publishedContentProvider
        self.probeBaseURL = probeBaseURL
        self.registry = OfflineRegistry.empty()
        let layeredClient = LayeredContentClient(localAPI: layeredLocalAPI)
        self.layeredClient = layeredClient
        self.layeredLocalAPI = layeredLocalAPI
        self.layeredHostedAPI = layeredHostedAPI
        self.layeredDownloadOnCellular =
            layeredDownloadOnCellular ?? {
                let path = Self.layeredDownloadPath.currentPath
                return path.usesInterfaceType(.cellular) && !path.usesInterfaceType(.wifi)
                    && !path.usesInterfaceType(.wiredEthernet)
            }
        self.layeredHostedAccount = layeredHostedAccount
        if layeredClient != nil, let layeredLocalAPI {
            let namespace = LayeredContent.digest(Data(layeredLocalAPI.absoluteString.utf8))
            let directory = base.appendingPathComponent("layered", isDirectory: true)
                .appendingPathComponent(namespace, isDirectory: true)
            layeredInstallation = LayeredInstallation(root: directory, appVersion: appVersion)
            layeredCatalogURL = directory.appendingPathComponent("catalog")
            guestLayeredPositionURL = directory.appendingPathComponent("guest-position-v1.json")
        } else {
            layeredInstallation = nil
            layeredCatalogURL = nil
            guestLayeredPositionURL = nil
        }
        if let url = guestLayeredPositionURL,
            let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            (1...GuestLayeredPositionHistory.maximumBytes).contains(size),
            let bytes = try? Data(contentsOf: url), bytes.count == size
        {
            guestLayeredPositions = GuestLayeredPositionHistory.decode(bytes)
        }
        if let layeredCatalogURL, let bytes = try? Data(contentsOf: layeredCatalogURL), bytes.count <= 256 * 1024 {
            layeredCatalog = (try? JSONDecoder().decode([LayeredCatalogPage.Item].self, from: bytes)) ?? []
        }
        try? fileManager.createDirectory(at: base, withIntermediateDirectories: true)
        if developmentManifestProvider != nil, let bytes = try? Data(contentsOf: developmentManifestURL),
            let manifest = try? JSONDecoder().decode(OfflineManifest.self, from: bytes), manifest.schemaVersion == 2,
            !manifest.chunks.isEmpty
        {
            developmentManifest = manifest
            bases[DevelopmentContent.slug] = manifest
        }
        if publishedContentProvider != nil, let bytes = try? Data(contentsOf: publishedCatalogURL) {
            publishedCollections = (try? JSONDecoder().decode([PublishedContentCollection].self, from: bytes)) ?? []
        }
        loadRegistry()
        reconcile()
    }

    private var layeredScopeIsCurrent: Bool {
        layeredHostedAPI == nil || layeredSession == currentLayeredSession
    }

    private var currentLayeredSession: LibrarySyncSession? {
        layeredHostedAccount().map { .init(id: $0.sessionID, subject: $0.subject) }
    }

    @discardableResult
    func layeredAccountChanged() -> Bool {
        guard let api = layeredHostedAPI, !layeredScopeIsCurrent else { return false }
        let account = layeredHostedAccount()
        let previousSession = layeredSession
        publisherTopicAccountEpoch = UUID()
        layeredSession = account.map { .init(id: $0.sessionID, subject: $0.subject) }
        if notice?.isRollback == true { notice = nil }
        layeredCatalog = []
        layeredCursor = nil
        layeredCatalogRequest = nil
        layeredCatalogLoaded = false
        loadedRetainedCollections = false
        layeredCatalogOffline = false
        installedLayered.removeAll()
        layeredRollback.removeAll()
        translationSlots.removeAll()
        retainedLayeredCollections = []
        if let subject = previousSession?.subject, let run = layeredRuns.values.first {
            retiringLayeredRuns[subject] = run
        }
        for run in layeredRuns.values { run.task.cancel() }
        layeredRuns.removeAll()
        layeredProgress.removeAll()
        if let lastError,
            interruptedLayeredDownloads.values.contains(where: {
                if case .failed(let reason) = $0.status { return reason == lastError }
                return false
            })
        {
            self.lastError = nil
        }
        interruptedLayeredDownloads.removeAll()
        layeredInstallation = nil
        layeredCatalogURL = nil
        layeredClient = nil
        let client: LayeredContentClient
        let scope: String
        if let account {
            guard let signedIn = LayeredContentClient(accountAPI: api, account: account) else { return true }
            client = signedIn
            scope = api.absoluteString + "|" + account.subject
        } else {
            guard let layeredLocalAPI, let guest = LayeredContentClient(localAPI: layeredLocalAPI) else { return true }
            client = guest
            scope = layeredLocalAPI.absoluteString
        }
        let namespace = LayeredContent.digest(Data(scope.utf8))
        let directory = rootURL.appendingPathComponent("layered", isDirectory: true)
            .appendingPathComponent(namespace, isDirectory: true)
        layeredClient = client
        layeredInstallation = LayeredInstallation(root: directory, appVersion: appVersion)
        let catalog = directory.appendingPathComponent("catalog")
        layeredCatalogURL = catalog
        if let bytes = try? Data(contentsOf: catalog), bytes.count <= 256 * 1024,
            let items = try? JSONDecoder().decode([LayeredCatalogPage.Item].self, from: bytes)
        {
            layeredCatalog = items.filter { client.permits(subject: $0.protectedAccountSubject) }
        }
        return true
    }

    // MARK: - Registry persistence (atomic)

    private var registryURL: URL { rootURL.appendingPathComponent("registry.json") }

    private var registryBackupURL: URL { rootURL.appendingPathComponent("registry.backup.json") }

    private func loadRegistry() {
        if let saved = readRegistry(registryURL) {
            registry = saved
            return
        }
        if fileManager.fileExists(atPath: registryURL.path) {
            let aside = rootURL.appendingPathComponent("registry.corrupt-\(UUID().uuidString)")
            try? fileManager.moveItem(at: registryURL, to: aside)
        }
        if let backup = readRegistry(registryBackupURL) {
            registry = backup
            return
        }
        registry = OfflineRegistry.empty()
        rebuildRegistryByScanning()
    }

    private func readRegistry(_ url: URL) -> OfflineRegistry? {
        guard let bytes = try? Data(contentsOf: url),
            let record = try? JSONDecoder().decode(OfflineRegistry.self, from: bytes),
            record.version == OfflineRegistry.currentVersion
        else { return nil }
        return record
    }

    @discardableResult
    private func saveRegistry() -> Bool {
        do {
            let data = try JSONEncoder().encode(registry)
            try data.write(to: registryURL, options: .atomic)
            do {
                try data.write(to: registryBackupURL, options: .atomic)
            } catch {
                try? fileManager.removeItem(at: registryBackupURL)
            }
            return true
        } catch {
            return false
        }
    }

    private func setRecord(_ slug: String, _ update: (inout OfflineCollectionRecord) -> Void) {
        var record = registry.record(for: slug)
        update(&record)
        registry.collections[slug] = record
        saveRegistry()
    }

    /// A corrupt or missing registry never loses data: scan version dirs,
    /// adopt the newest decodable dump per slug as active. Staged work is
    /// dropped because its manifest pairing cannot be proven.
    private func rebuildRegistryByScanning() {
        guard let slugs = try? fileManager.contentsOfDirectory(
            at: rootURL, includingPropertiesForKeys: nil
        ) else { return }
        for slugURL in slugs where slugURL.hasDirectoryPath {
            let slug = slugURL.lastPathComponent
            guard OfflineDumpValidation.validCollectionSlug(slug) else { continue }
            let baseRoot = slugURL.appendingPathComponent("base", isDirectory: true)
            guard let versions = try? fileManager.contentsOfDirectory(at: baseRoot, includingPropertiesForKeys: nil) else { continue }
            var newest: (version: String, generatedAt: Double)?
            for versionURL in versions where versionURL.hasDirectoryPath {
                let dumpURL = versionURL.appendingPathComponent("dump.json")
                guard let data = try? Data(contentsOf: dumpURL),
                      let dump = try? JSONDecoder().decode(OfflineBaseDump.self, from: data)
                else { continue }
                guard dump.schemaVersion == 1 else { continue }
                if newest == nil || dump.generatedAt > newest!.generatedAt {
                    newest = (dump.contentVersion, dump.generatedAt)
                }
            }
            if let newest {
                setRecord(slug) {
                    $0.activeBase = newest.version
                    $0.activeBaseGeneratedAt = newest.generatedAt
                }
            }
        }
    }

    // MARK: - Boot reconciliation (idempotent)

    /// Convergent startup: orphan `.tmp` files without a download record are
    /// removed; interrupted downloads become `paused` (partial bytes kept
    /// for resume); staged entries without their manifest pairing are
    /// re-verified or dropped. The active pointer is never touched here.
    func reconcile() {
        guard let slugs = try? fileManager.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: nil) else { return }
        for slugURL in slugs where slugURL.hasDirectoryPath {
            let slug = slugURL.lastPathComponent
            guard OfflineDumpValidation.validCollectionSlug(slug) else { continue }
            var record = registry.record(for: slug)
            if let download = record.download {
                switch download.state {
                case .downloading, .verifying, .queued:
                    record.download?.state = .paused
                    record.download?.reason = nil
                case .paused, .failed:
                    break
                }
            } else {
                removeOrphanTmpFiles(under: slugURL)
            }
            if let staged = record.stagedBase, stagedManifest(for: slug, kind: "base", version: staged) == nil {
                record.stagedBase = nil
            }
            for (locale, version) in record.stagedPacks where stagedManifest(for: slug, kind: "pack", version: version, locale: locale) == nil {
                record.stagedPacks.removeValue(forKey: locale)
            }
            registry.collections[slug] = record
        }
        saveRegistry()
    }

    private func removeOrphanTmpFiles(under slugURL: URL) {
        guard let enumerator = fileManager.enumerator(at: slugURL, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in enumerator where url.pathExtension == "tmp" {
            try? fileManager.removeItem(at: url)
        }
    }

    // MARK: - Manifests

    /// Manifest fetches share the reader's bounded-wait discipline: a hung
    /// subscription must surface "could not reach the server", never a
    /// permanently queued download.
    private static let manifestTimeoutSeconds = 15.0

    private func backendUnreachable() async -> Bool {
        guard let probeBaseURL else { return false }
        return await OfflineProbe.shared.isReachable(probeBaseURL) == false
    }

    func refresh(translationLocale: String?) async {
        await refreshRetainedLayeredCollections()
        await refreshLayeredCatalog()
        guard let manifestProvider else { return }
        if await backendUnreachable() {
            lastError = "You're offline. Showing your downloaded content."
            return
        }
        do {
            let response = try await OfflineModels.withFetchTimeout(seconds: Self.manifestTimeoutSeconds) {
                try await manifestProvider(translationLocale)
            }
            bases = Dictionary(uniqueKeysWithValues: response.bases.map { ($0.collectionSlug, $0) })
            if let developmentManifest { bases[DevelopmentContent.slug] = developmentManifest }
            bases.merge(publishedManifests) { _, published in published }
            await refreshLegacyCatalog()
            var nextPacks: [String: OfflineManifest] = [:]
            for pack in response.packs {
                nextPacks[Self.packKey(slug: pack.collectionSlug, locale: pack.locale ?? translationLocale ?? "")] = pack
            }
            packs = nextPacks
            registry.lastManifestCheck = Date.now.timeIntervalSince1970
            saveRegistry()
            lastError = nil
        } catch {
            lastError = "Could not check for updates. Your downloads keep working offline."
            CrashReporting.shared.failure(.offlineManifest)
        }
    }

    private var developmentManifestURL: URL { rootURL.appendingPathComponent("development-content.json") }

    func clearReadingCache() {
        try? fileManager.removeItem(at: chunkDirectory)
    }

    func readingCacheBytes() -> Int64 {
        let files =
            (try? fileManager.contentsOfDirectory(at: chunkDirectory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    private var publishedCatalogURL: URL { rootURL.appendingPathComponent("published-catalog.json") }
    private var publishedAccountSubject: String? { publishedContentProvider?.accountSubject?() }

    func allowsPublishedAccount(_ manifest: OfflineManifest) -> Bool {
        guard manifest.restrictedToAccount == true else { return manifest.protectedAccountSubject == nil }
        return manifest.protectedAccountSubject.map { $0 == publishedAccountSubject } == true
    }

    func publishedAccountChanged() {
        publisherManifestsRefreshedSinceCatalog.removeAll()
        let foreignDownloads = registry.collections.filter { _, record in
            record.download?.protectedAccountSubject.map { $0 != publishedAccountSubject } ?? false
        }
        let foreignManifests = publishedManifests.filter { !allowsPublishedAccount($0.value) }
        for slug in Set(foreignDownloads.keys).union(foreignManifests.keys) {
            pause(slug: slug)
        }
        publishedCollections.removeAll { entry in
            entry.protectedAccountSubject != nil && entry.protectedAccountSubject != publishedAccountSubject
        }
    }

    var curatedCollections: [(slug: String, name: String)] {
        let active = publishedCollections.filter {
            $0.isAvailable
                && ($0.protectedAccountSubject == nil || $0.protectedAccountSubject == publishedAccountSubject)
        }
        var collections = active.map { ($0.collectionSlug, $0.collectionName) }
        if layeredScopeIsCurrent {
            collections += layeredCatalog.filter {
                $0.offlineAccessUntil > Date.now.timeIntervalSince1970 * 1000
                    && layeredClient?.permits(subject: $0.protectedAccountSubject) == true
            }.map { ($0.collectionId, $0.collectionName) }
            for slug in installedLayered.keys.sorted() {
                if let active = readableInstall(slug) {
                    collections.append((slug, active.arabic.manifest.collectionName))
                }
            }
        }
        if let developmentManifest, !isPublishedCollection(developmentManifest.collectionSlug) {
            collections.append((developmentManifest.collectionSlug, developmentManifest.developmentDisplayName))
        }
        var seen = Set<String>()
        return collections.filter { seen.insert($0.0).inserted }
    }

    func isLayeredCollection(_ slug: String) -> Bool {
        layeredScopeIsCurrent
            && (layeredCatalog.contains { $0.collectionId == slug } || installedLayered[slug] != nil
                || retainedLayeredCollections.contains { $0.slug == slug })
    }

    var usesAuthoritativeReaderCatalog: Bool {
        publishedContentProvider != nil || layeredLocalAPI != nil || layeredHostedAPI != nil
    }

    var permitsLocalLayeredDiscovery: Bool { layeredHostedAPI == nil && layeredClient != nil }

    private func loadLayeredCatalog(after: String?, singlePage: Bool = false) async {
        layeredAccountChanged()
        guard let layeredClient, layeredCatalogRequest == nil else { return }
        let request = UUID()
        layeredCatalogRequest = request
        defer { if layeredCatalogRequest == request { layeredCatalogRequest = nil } }
        var cursor = after
        var visible = after == nil ? [] : layeredCatalog
        var seen = Set(visible.map(\.collectionId))
        do {
            for _ in 0..<(singlePage ? 1 : 8) {
                let page = try await layeredClient.catalog(
                    after: cursor, timeout: singlePage ? 1.5 : nil)
                try Task.checkCancellation()
                let additions = page.items.filter { seen.insert($0.collectionId).inserted }
                visible += additions
                let next = page.next
                guard next != cursor || next == nil else { throw LayeredContentError.invalidManifest }
                cursor = next
                if !additions.isEmpty || cursor == nil { break }
            }
            guard layeredCatalogRequest == request, layeredScopeIsCurrent else { return }
            layeredCatalogOffline = false
            layeredCatalogLoaded = true
            layeredCursor = cursor
            layeredCatalog = visible
            if let layeredCatalogURL, let data = try? JSONEncoder().encode(visible), data.count <= 256 * 1024 {
                try LayeredInstallation.prepareRoot(
                    layeredCatalogURL.deletingLastPathComponent(), fileManager: fileManager)
                try data.write(to: layeredCatalogURL, options: [.atomic, .completeFileProtection])
            }
        } catch {
            if !singlePage, layeredCatalogRequest == request, layeredScopeIsCurrent, isLayeredNetworkUnavailable(error)
            {
                layeredCatalogOffline = true
            }
        }
    }

    struct ReaderCoverage {
        let translated: Int?
        let total: Int
        let downloaded: Bool

        /// The requested locale is only a preference until an exact layer is verified.
        func displayLocale(requested: String) -> String {
            guard requested != "ar", let translated, translated > 0, translated <= total else { return "ar" }
            return requested
        }
    }

    func readingInstallIdentity(_ slug: String) -> String? {
        guard layeredScopeIsCurrent, let install = installedLayered[slug] else { return nil }
        return
            ([install.arabic.access.manifestSHA256]
            + installedTranslationSlots(slug).flatMap { slot in
                [slot.current, slot.previous].compactMap { $0?.access.manifestSHA256 }
            }).joined(separator: ":")
    }

    func readingCatalogDigest(_ slug: String) -> String? {
        guard layeredScopeIsCurrent else { return nil }
        return layeredCatalog.first {
            $0.collectionId == slug && $0.offlineAccessUntil > Date.now.timeIntervalSince1970 * 1000
        }?.manifestSHA256
    }

    func collectionTranslationCoverage(_ slug: String, includeExactCoverage: Bool = false) async
        -> CollectionCoverageSnapshot?
    {
        guard let client = layeredClient, let installation = layeredInstallation, layeredScopeIsCurrent
        else { return nil }
        let session = layeredSession
        let base = readableInstall(slug)
        let catalog = layeredCatalog.first {
            $0.collectionId == slug && $0.offlineAccessUntil > Date.now.timeIntervalSince1970 * 1000
                && client.permits(subject: $0.protectedAccountSubject)
        }
        guard let digest = base?.arabic.access.manifestSHA256 ?? catalog?.manifestSHA256,
            let total = base?.arabic.manifest.passageCount ?? catalog?.passageCount,
            (1...131_072).contains(total), !installation.isDenied(digest)
        else { return nil }

        func current() -> Bool {
            guard !Task.isCancelled, layeredScopeIsCurrent, session == layeredSession,
                installation === layeredInstallation, !installation.isDenied(digest)
            else { return false }
            if base != nil { return readableInstall(slug)?.arabic.access.manifestSHA256 == digest }
            return readingCatalogDigest(slug) == digest
        }
        func installedSnapshot() -> CollectionCoverageSnapshot? {
            guard current(), let base, base.arabic.access.allowsReading(at: .now) else { return nil }
            var expiresAt = base.arabic.access.expiresAt
            let packs = installedTranslationSlots(slug).compactMap { slot -> LayeredLocalePage.Coverage? in
                guard slot.isCompatible, slot.arabicDigest == digest, let layer = slot.current,
                    layer.access.allowsReading(at: .now), client.permits(layer.access),
                    !installation.isDenied(layer.access.manifestSHA256)
                else { return nil }
                expiresAt = min(expiresAt, layer.access.expiresAt)
                let manifest = layer.manifest
                return .init(
                    manifestSHA256: layer.access.manifestSHA256, isDefault: slot.isDefault,
                    locale: manifest.locale, editionId: manifest.edition.editionId,
                    publisher: manifest.edition.publisher, revision: manifest.edition.revision,
                    passageCount: manifest.passageCount)
            }
            return .init(arabicDigest: digest, total: total, packs: packs, installedOnly: true, expiresAt: expiresAt)
        }
        if layeredCatalogOffline { return installedSnapshot() }
        do {
            guard current(), let initial = try await client.check(arabicDigest: digest, translationDigest: nil),
                initial.arabic.manifestSHA256 == digest, initial.arabic.allowsReading(at: .now)
            else { return nil }
            var rows: [LayeredLocalePage.Coverage] = []
            var aggregate: [LayeredLocalePage.PublisherCoverage] = []
            var cursor: String?
            for _ in 0..<16 {
                guard current() else { return nil }
                let page = try await client.localeCoverage(
                    arabicDigest: digest, after: cursor, includeAlternatives: true,
                    includeCoverage: includeExactCoverage)
                let accepted = page.items.filter { row in
                    guard let id = row.manifestSHA256, LayeredContent.isDigest(id) else { return false }
                    return !installation.isDenied(id) && (1...total).contains(row.passageCount)
                }
                rows += accepted
                if includeExactCoverage {
                    let now = Date.now.timeIntervalSince1970 * 1000
                    let matching = (page.coverage ?? []).filter { summary in
                        !summary.manifests.isEmpty
                            && Set(summary.manifests) == Set(accepted.filter { $0.locale == summary.locale }.map(\.id))
                    }
                    guard matching.allSatisfy({ $0.validUntil.isFinite && $0.validUntil > now }) else { return nil }
                    aggregate += matching
                }
                if page.next == nil {
                    try await client.requireCurrentAccount()
                    guard let access = try await client.check(arabicDigest: digest, translationDigest: nil),
                        current(), access.arabic.manifestSHA256 == digest, access.arabic.allowsReading(at: .now)
                    else { return nil }
                    let now = Date.now.timeIntervalSince1970 * 1000
                    let expiresAt = min(
                        access.arabic.expiresAt, now + 300_000, aggregate.map(\.validUntil).min() ?? .infinity)
                    guard expiresAt > now else { return nil }
                    return .init(
                        arabicDigest: digest, total: total, packs: rows, installedOnly: false,
                        expiresAt: expiresAt, publisherCoverage: aggregate)
                }
                guard page.next != cursor else { return nil }
                cursor = page.next
            }
            return nil
        } catch  where isLayeredNetworkUnavailable(error) { return installedSnapshot() } catch { return nil }
    }

    func enqueueLibraryDownload(
        _ slug: String, arabicDigest: String,
        pack: LayeredLocalePage.Coverage?
    ) async -> OfflineEnqueueResult {
        let unavailable = OfflineEnqueueResult.blocked(reason: "No offline file is published for this collection yet.")
        guard let client = layeredClient, layeredScopeIsCurrent, !layeredCatalogOffline,
            !layeredDownloadNeedsWiFi
        else { return layeredDownloadNeedsWiFi ? .blocked(reason: "Wi-Fi only") : unavailable }
        let scope = layeredSession
        let installed = readableInstall(slug)
        do {
            guard
                let base = try await client.selection(
                    collection: slug, locale: nil,
                    expectedArabicDigest: installed?.arabicContentSHA256),
                base.arabic.access.manifestSHA256 == arabicDigest
            else { return unavailable }
            var exact: AuthorizedLayer?
            if let pack {
                guard let digest = pack.manifestSHA256 else { return unavailable }
                exact = try await client.readingTranslation(
                    arabic: base.arabic,
                    contentDigest: base.arabicContentSHA256, locale: pack.locale,
                    expectedDigest: digest, appVersion: appVersion)
            }
            try await client.requireCurrentAccount()
            guard !Task.isCancelled, layeredScopeIsCurrent, layeredSession == scope,
                (readableInstall(slug)?.arabic.access.manifestSHA256 ?? readingCatalogDigest(slug)) == arabicDigest
            else { return unavailable }
            let selection = LayeredSelection(
                arabic: base.arabic, arabicContentSHA256: base.arabicContentSHA256,
                translation: exact, artifactPath: base.artifactPath)
            try selection.validate(collection: slug, locale: pack?.locale, appVersion: appVersion, now: .now)
            return downloadLayered(slug, locale: pack?.locale, pinned: selection)
        } catch { return unavailable }
    }

    /// Read metadata for one visible card. Never opens a Reader or downloads text or indexes.
    func readingCoverage(_ slug: String, language: String, preferred: PublishedLayerChoice?) async -> ReaderCoverage? {
        guard let client = layeredClient, let installation = layeredInstallation, layeredScopeIsCurrent else {
            return nil
        }
        let session = layeredSession
        let installed = try? await installation.active(
            collection: slug, locale: language, translationDigest: preferred?.digest)
        let active = installed.flatMap { client.permits($0.arabic.access) ? $0 : nil }
        let catalog = layeredCatalog.first {
            $0.collectionId == slug && $0.offlineAccessUntil > Date.now.timeIntervalSince1970 * 1000
        }
        guard let total = active?.arabic.manifest.passageCount ?? catalog?.passageCount,
            !Task.isCancelled, layeredScopeIsCurrent, session == layeredSession
        else { return nil }
        if language == "ar" { return .init(translated: total, total: total, downloaded: active != nil) }
        if let pack = active?.translation, client.permits(pack.access), preferred?.accepts(pack) != false {
            return .init(translated: pack.manifest.passageCount, total: total, downloaded: true)
        }
        // Catalog pages do not include per-language counts. Unknown is not zero or unavailable.
        return .init(translated: nil, total: total, downloaded: false)
    }

    var readableGuestLayeredPositions: [GuestLayeredReadingPosition] {
        guard permitsLocalLayeredDiscovery, currentLibrarySession() == nil, let installer = layeredInstallation
        else { return [] }
        let now = Date()
        return guestLayeredPositions.filter { position in
            guard let base = readableInstall(position.collection) else { return false }
            let pack = position.translation.flatMap { edition in
                installedTranslationSlots(position.collection).first {
                    $0.isCompatible && $0.arabicDigest == position.arabic.manifestDigest
                        && $0.current?.access.manifestSHA256 == edition.manifestDigest
                        && !installer.isDenied(edition.manifestDigest)
                }?.current
            }
            return position.matches(
                .init(
                    arabic: base.arabic, arabicContentSHA256: base.arabicContentSHA256,
                    translation: pack, artifactPath: base.artifactPath), now: now)
        }
    }

    var readableGuestLayeredPosition: GuestLayeredReadingPosition? {
        readableGuestLayeredPositions.first
    }

    func storeGuestLayeredPosition(_ position: GuestLayeredReadingPosition) {
        guard permitsLocalLayeredDiscovery, layeredScopeIsCurrent, currentLibrarySession() == nil,
            let next = GuestLayeredPositionHistory.inserting(position, into: guestLayeredPositions)
        else { return }
        persistGuestLayeredPositions(next)
    }

    private func persistGuestLayeredPositions(_ positions: [GuestLayeredReadingPosition]) {
        guard let url = guestLayeredPositionURL else { return }
        do {
            if positions.isEmpty {
                if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
            } else {
                guard let bytes = GuestLayeredPositionHistory.encode(positions) else { return }
                try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bytes.write(to: url, options: [.atomic, .completeFileProtection])
                var protected = url
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try protected.setResourceValues(values)
            }
            guestLayeredPositions = positions
        } catch {}
    }

    func openLayeredReader(
        _ slug: String, locale: String, installedOnly: Bool = false, guestPosition: GuestLayeredReadingPosition? = nil,
        hasExplicitTranslation: Bool = false
    ) async throws -> LayeredReaderSession? {
        layeredAccountChanged()
        guard let layeredClient, let layeredInstallation else { return nil }
        let translationDigest = guestPosition?.translation?.manifestDigest
        let installedLocale = guestPosition != nil && translationDigest == nil ? nil : locale
        if let guestPosition {
            guard currentLibrarySession() == nil, readableGuestLayeredPositions.contains(guestPosition) else {
                return nil
            }
        }
        let installed = try await layeredInstallation.active(
            collection: slug, locale: installedLocale, translationDigest: translationDigest)
        if installedOnly, installed == nil { return nil }
        let authorized: LayeredSelection?
        var usingOfflineReceipt = false
        if let installed {
            do {
                authorized = try await layeredInstallation.reauthorize(
                    collection: slug, locale: installedLocale, expectedArabic: guestPosition?.arabic.manifestDigest,
                    translationDigest: translationDigest, check: layeredClient.check
                )
            } catch  where isLayeredNetworkUnavailable(error) {
                guard
                    let retained = try await layeredInstallation.active(
                        collection: slug, locale: installedLocale, translationDigest: translationDigest),
                    retained.arabic.access.manifestSHA256 == installed.arabic.access.manifestSHA256
                else { return nil }
                authorized = retained
                usingOfflineReceipt = true
            }
        } else {
            authorized = nil
        }
        let selection: LayeredSelection?
        if let authorized {
            if !installedOnly, !usingOfflineReceipt, guestPosition == nil, layeredClient.canRefreshLocalTitleVariant,
                authorized.canRefreshLocalTitleVariant(locale: locale, hasExplicitTranslation: hasExplicitTranslation),
                let candidate = try? await layeredClient.readingTranslation(
                    arabic: authorized.arabic, contentDigest: authorized.arabicContentSHA256,
                    locale: locale, expectedDigest: nil, appVersion: appVersion),
                !layeredInstallation.isDenied(candidate.access.manifestSHA256),
                let compatible = authorized.adoptingLocalTitleVariant(candidate)
            {
                selection = compatible
            } else {
                selection = authorized
            }
            try Task.checkCancellation()
        } else if installedOnly {
            return nil
        } else {
            selection = try await layeredClient.selection(collection: slug, locale: locale)
        }
        guard let selection else { return nil }
        if let guestPosition {
            guard guestPosition.matches(selection, now: Date()), currentLibrarySession() == nil else { return nil }
        }
        try selection.validate(collection: slug, locale: installedLocale, appVersion: appVersion, now: Date())
        try await layeredClient.requireCurrentAccount()
        guard layeredClient.permits(selection.arabic.access) else { return nil }
        let source: LayeredReaderSession.Source
        if usingOfflineReceipt {
            source = .offlineReceipt
        } else {
            source = authorized == nil ? .remote : .reauthorizedInstall
        }
        return LayeredReaderSession(
            selection: selection, installation: layeredInstallation, client: layeredClient, appVersion: appVersion,
            source: source, recordsRecentWindow: permitsLocalLayeredDiscovery && currentLibrarySession() == nil)
    }

    func saveRecentLayeredWindow(_ window: RecentLayeredWindow) {
        guard permitsLocalLayeredDiscovery, currentLibrarySession() == nil,
            window.capturedAt >= latestRecentCapture, layeredInstallation?.writeRecentWindow(window) == true
        else { return }
        latestRecentCapture = window.capturedAt
    }

    func discardRecentLayeredWindow(capturedAt: Date) {
        layeredInstallation?.discardRecentWindow { $0.capturedAt == capturedAt }
    }

    /// Guest-local cache, not an installed collection. Only an exact Continue route may use it,
    /// and only while a live authorization check cannot reach the configured backend.
    func openRecentLayeredReader(
        anchor: ReadingPositionAnchor, contentVersion: String, pageKey: String, locale: String?,
        preferred: PublishedLayerChoice?
    ) async throws -> LayeredReaderSession? {
        guard permitsLocalLayeredDiscovery, currentLibrarySession() == nil,
            let client = layeredClient, let installation = layeredInstallation, let url = recentLayeredWindowURL,
            let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            (1...RecentLayeredWindow.fileLimit).contains(size),
            let reader = try? FileHandle(forReadingFrom: url)
        else { return nil }
        defer { try? reader.close() }
        // Full installs retain their ordinary navigation and authorization path.
        if try await installation.active(collection: anchor.collectionSlug, locale: nil) != nil { return nil }
        try Task.checkCancellation()
        guard currentLibrarySession() == nil, layeredInstallation === installation else { return nil }
        let bytes = try reader.read(upToCount: size + 1) ?? Data()
        guard bytes.count == size, let window = try? JSONDecoder().decode(RecentLayeredWindow.self, from: bytes),
            "cv1:layered:" + window.selection.arabicContentSHA256 == contentVersion,
            preferred.map({ choice in window.selection.translation.map(choice.accepts) == true }) != false
        else { return nil }
        let now = Date()
        if window.deadline <= now.timeIntervalSince1970 * 1000 {
            discardRecentLayeredWindow(capturedAt: window.capturedAt)
            return nil
        }
        try window.validate(for: anchor, pageKey: pageKey, locale: locale, appVersion: appVersion, now: now)
        let arabic = window.selection.arabic.access.manifestSHA256
        let translation = window.selection.translation?.access.manifestSHA256
        do {
            let checked = try await client.check(arabicDigest: arabic, translationDigest: translation)
            try Task.checkCancellation()
            guard currentLibrarySession() == nil, layeredInstallation === installation else { return nil }
            let checkedAt = Date()
            let deniedArabic =
                checked?.arabic.manifestSHA256 != arabic
                || checked?.arabic.allowsReading(at: checkedAt) != true
            let deniedTranslation =
                translation.map { digest in
                    checked?.translation?.manifestSHA256 != digest
                        || checked?.translation?.allowsReading(at: checkedAt) != true
                } ?? false
            if deniedArabic { installation.markDenied(arabic) }
            if !deniedArabic, deniedTranslation, let translation { installation.markDenied(translation) }
            return nil
        } catch  where isLayeredNetworkUnavailable(error) {
            try Task.checkCancellation()
            guard currentLibrarySession() == nil, layeredInstallation === installation,
                !installation.isDenied(arabic), translation.map({ !installation.isDenied($0) }) != false
            else { return nil }
            try window.validate(for: anchor, pageKey: pageKey, locale: locale, appVersion: appVersion, now: Date())
            return LayeredReaderSession(
                selection: window.selection, installation: installation, client: client,
                appVersion: appVersion, source: .offlineReceipt, recentWindow: window)
        }
    }

    private func refreshRetainedLayeredCollections() async {
        layeredAccountChanged()
        let session = layeredSession
        let installer = layeredInstallation
        let collections = await installer?.retainedCollections() ?? []
        if session == layeredSession, installer === layeredInstallation, layeredScopeIsCurrent {
            loadedRetainedCollections = true
            retainedLayeredCollections = collections.map { ($0.slug, $0.name) }
            for item in collections where translationSlots[item.slug] == nil {
                guard let base = item.active, layeredClient?.permits(base.arabic.access) == true else { continue }
                installedLayered[item.slug] = base
                translationSlots[item.slug] = item.slots
            }
        }
    }

    func updateLayeredInstallStatus(_ slug: String) async {
        layeredAccountChanged()
        let session = layeredSession
        let installer = layeredInstallation
        let active = try? await installer?.active(collection: slug, locale: nil)
        let previous = await installer?.hasPrevious(collection: slug) == true
        let slots = (try? await installer?.translationSlots(collection: slug)) ?? []
        guard session == layeredSession, installer === layeredInstallation, layeredScopeIsCurrent else { return }
        installedLayered[slug] = active
        translationSlots[slug] = slots
        if previous {
            layeredRollback.insert(slug)
        } else {
            layeredRollback.remove(slug)
        }
    }

    func canRollbackLayered(_ slug: String) -> Bool { layeredScopeIsCurrent && layeredRollback.contains(slug) }

    func installedTranslationSlots(_ slug: String) -> [LayeredInstallation.TranslationSlot] {
        guard layeredScopeIsCurrent, let layeredClient else { return [] }
        return (translationSlots[slug] ?? []).filter { layeredClient.permits($0.layer.access) }
    }

    private func beginLayeredMutation(for subject: String?) -> Bool {
        guard layeredRuns.isEmpty, subject.flatMap({ retiringLayeredRuns[$0] }) == nil,
            layeredMutations.insert(subject).inserted
        else {
            lastError = "Another collection is downloading."
            return false
        }
        return true
    }

    func manageTranslation(_ slug: String, slot: LayeredInstallation.TranslationSlot, rollback: Bool)
        async
    {
        layeredAccountChanged()
        guard layeredScopeIsCurrent, let layeredInstallation, let layeredClient,
            slot.installation === layeredInstallation, layeredClient.permits(slot.layer.access)
        else { return }
        let subject = layeredSession?.subject
        guard beginLayeredMutation(for: subject) else { return }
        defer { layeredMutations.remove(subject) }
        let rollbackLayer: AuthorizedLayer?
        if rollback {
            guard let previous = slot.previous, layeredClient.permits(previous.access) else { return }
            rollbackLayer = previous
        } else {
            rollbackLayer = nil
        }
        let retryNotice = rollbackLayer.map {
            Notice.translationRollback(collection: slug, digest: $0.access.manifestSHA256)
        }
        do {
            if let previous = rollbackLayer {
                guard
                    try await layeredInstallation.rollbackTranslation(
                        collection: slug, arabicDigest: slot.arabicDigest,
                        currentDigest: slot.current?.access.manifestSHA256,
                        previousDigest: previous.access.manifestSHA256, check: layeredClient.check)
                else { throw OfflineDownloadError.changedRevision }
            } else {
                try await layeredInstallation.removeTranslation(
                    collection: slug, arabicDigest: slot.arabicDigest,
                    currentDigest: slot.current?.access.manifestSHA256,
                    previousDigest: slot.previous?.access.manifestSHA256)
            }
            guard layeredScopeIsCurrent, self.layeredInstallation === layeredInstallation else { return }
            await updateLayeredInstallStatus(slug)
            guard layeredScopeIsCurrent, self.layeredInstallation === layeredInstallation else { return }
            if let retryNotice, notice == retryNotice { notice = nil }
        } catch {
            guard layeredScopeIsCurrent, self.layeredInstallation === layeredInstallation else { return }
            notice = retryNotice ?? .message("Could not update the selected edition.")
        }
    }

    func rollbackLayered(_ slug: String, locale: String) async {
        layeredAccountChanged()
        let subject = layeredSession?.subject
        guard let layeredClient, let layeredInstallation, beginLayeredMutation(for: subject) else { return }
        defer { layeredMutations.remove(subject) }
        let retryNotice = Notice.collectionRollback(collection: slug, locale: locale)
        do {
            guard try await layeredInstallation.rollback(collection: slug, locale: locale, check: layeredClient.check)
            else { throw OfflineDownloadError.changedRevision }
            guard layeredScopeIsCurrent, self.layeredInstallation === layeredInstallation else { return }
            await updateLayeredInstallStatus(slug)
            guard layeredScopeIsCurrent, self.layeredInstallation === layeredInstallation else { return }
            if notice == retryNotice { notice = nil }
        } catch {
            guard layeredScopeIsCurrent, self.layeredInstallation === layeredInstallation else { return }
            notice = retryNotice
        }
    }

    func removeLayered(_ slug: String) async {
        layeredAccountChanged()
        let subject = layeredSession?.subject
        guard let layeredInstallation, beginLayeredMutation(for: subject) else { return }
        defer { layeredMutations.remove(subject) }
        do {
            try await layeredInstallation.remove(collection: slug)
            guard layeredScopeIsCurrent, self.layeredInstallation === layeredInstallation else { return }
            if guestLayeredPositions.contains(where: { $0.collection == slug }), currentLibrarySession() == nil {
                persistGuestLayeredPositions(guestLayeredPositions.filter { $0.collection != slug })
            }
            await refreshRetainedLayeredCollections()
            guard layeredScopeIsCurrent, self.layeredInstallation === layeredInstallation else { return }
            interruptedLayeredDownloads[slug] = nil
            await updateLayeredInstallStatus(slug)
        } catch {
            guard layeredScopeIsCurrent, self.layeredInstallation === layeredInstallation else { return }
            lastError = "Could not remove the selected edition."
        }
    }

    private static let layeredDownloadPath: NWPathMonitor = {
        let monitor = NWPathMonitor()
        monitor.start(queue: .global(qos: .utility))
        return monitor
    }()

    private var layeredDownloadNeedsWiFi: Bool {
        registry.wifiOnly && layeredDownloadOnCellular()
    }

    private func permittedLayeredDownloadClient(_ client: LayeredContentClient) throws -> LayeredContentClient {
        if layeredDownloadNeedsWiFi { throw OfflineDownloadError.wifiOnly }
        return client.forOfflineDownload(wifiOnly: registry.wifiOnly)
    }

    @discardableResult
    func downloadLayered(_ slug: String, locale: String?, pinned: LayeredSelection? = nil) -> OfflineEnqueueResult {
        layeredAccountChanged()
        let subject = layeredSession?.subject
        guard let layeredClient, let layeredInstallation, layeredRuns.isEmpty,
            !layeredMutations.contains(subject)
        else {
            return .blocked(reason: "Another collection is downloading.")
        }
        guard !layeredDownloadNeedsWiFi else { return .blocked(reason: "Wi-Fi only") }
        lastError = nil
        interruptedLayeredDownloads[slug] = nil
        let id = UUID()
        let prior = subject.flatMap { retiringLayeredRuns[$0]?.task }
        let task = Task {
            defer {
                if layeredRuns[slug]?.id == id {
                    layeredProgress[slug] = nil
                    layeredRuns[slug] = nil
                }
                if let subject, retiringLayeredRuns[subject]?.id == id {
                    retiringLayeredRuns[subject] = nil
                }
            }
            await prior?.value
            do {
                try Task.checkCancellation()
                let old = try await layeredInstallation.active(collection: slug, locale: nil)
                let expected = locale != nil ? old?.arabicContentSHA256 : nil
                let selection: LayeredSelection
                if let pinned {
                    guard pinned.arabic.manifest.collectionId == slug, layeredClient.permits(pinned.arabic.access),
                        pinned.translation.map({ layeredClient.permits($0.access) }) != false,
                        old?.arabic.access.manifestSHA256 == nil
                            || old?.arabic.access.manifestSHA256 == pinned.arabic.access.manifestSHA256
                    else { throw OfflineDownloadError.changedRevision }
                    guard pinned.translation.map({ $0.manifest.locale == locale }) != false,
                        old.map({ $0.arabicContentSHA256 == pinned.arabicContentSHA256 }) != false
                    else { throw OfflineDownloadError.changedRevision }
                    selection = pinned
                } else {
                    let client = try permittedLayeredDownloadClient(layeredClient)
                    guard
                        let current = try await client.selection(
                        collection: slug, locale: locale, expectedArabicDigest: expected)
                    else { throw OfflineDownloadError.changedRevision }
                    selection = current
                }
                if let locale, locale != "ar", selection.translation == nil {
                    throw OfflineDownloadError.noData
                }
                try await layeredInstallation.install(
                    selection, locale: locale,
                    fetch: { receipt, arabic, layer in
                        let client = try await self.permittedLayeredDownloadClient(layeredClient)
                        return try await client.artifact(receipt, arabic: arabic, layer: layer)
                    },
                    check: { arabic, translation in
                        let client = try await self.permittedLayeredDownloadClient(layeredClient)
                        return try await client.check(arabicDigest: arabic, translationDigest: translation)
                    },
                    reviews: { arabic, after in
                        let client = try await self.permittedLayeredDownloadClient(layeredClient)
                        return try await client.reviewedAliases(arabicDigest: arabic, after: after)
                    }
                ) { [weak self] status in
                    await self?.recordLayeredProgress(status, slug: slug, installation: layeredInstallation)
                }
                guard layeredInstallation === self.layeredInstallation, layeredScopeIsCurrent else { return }
                await updateLayeredInstallStatus(slug)
            } catch {
                guard layeredInstallation === self.layeredInstallation, layeredScopeIsCurrent,
                    layeredRuns[slug]?.id == id
                else { return }
                let status: OfflineCollectionStatus
                if Task.isCancelled {
                    let progress: Double
                    if case .downloading(let value) = layeredProgress[slug] { progress = value } else { progress = 0 }
                    status = .paused(progress: progress)
                } else {
                    let reason: String
                    if (error as? OfflineDownloadError) == .wifiOnly || layeredDownloadNeedsWiFi
                        || (error as? URLError)?.networkUnavailableReason == .cellular
                    {
                        reason = "Wi-Fi only"
                    } else if (error as? OfflineDownloadError) == .noData {
                        reason = "No translation yet"
                    } else if (error as? LayeredInstallation.Failure) == .insufficientSpace {
                        reason = "Not enough storage"
                    } else {
                        reason =
                            error is LayeredContentError
                            ? "Could not verify the selected edition." : "Could not download the selected edition."
                    }
                    status = .failed(reason: reason)
                    lastError = reason
                }
                interruptedLayeredDownloads[slug] = .init(locale: locale, pinned: pinned, status: status)
            }
        }
        layeredRuns[slug] = LayeredRun(id: id, task: task)
        return .started
    }

    func downloadFromReader(_ selection: LayeredSelection) async throws {
        let slug = selection.arabic.manifest.collectionId
        let locale = selection.translation?.manifest.locale ?? "ar"
        guard let installer = layeredInstallation, layeredScopeIsCurrent else {
            throw LayeredInstallation.Failure.denied
        }
        if let active = try await installer.active(collection: slug, locale: nil) {
            guard active.arabic.access.manifestSHA256 == selection.arabic.access.manifestSHA256,
                active.arabicContentSHA256 == selection.arabicContentSHA256
            else { throw OfflineDownloadError.changedRevision }
        }
        try Task.checkCancellation()
        guard installer === layeredInstallation, layeredScopeIsCurrent, let client = layeredClient,
            client.permits(selection.arabic.access), selection.translation.map({ client.permits($0.access) }) != false
        else { throw LayeredInstallation.Failure.denied }
        if layeredDownloadNeedsWiFi { throw OfflineDownloadError.wifiOnly }
        guard downloadLayered(slug, locale: locale, pinned: selection) == .started,
            let task = layeredRuns[slug]?.task
        else { throw LayeredInstallation.Failure.busy }
        await task.value
        if lastError == "Wi-Fi only" { throw OfflineDownloadError.wifiOnly }
        let retained = try await installer.active(
            collection: slug, locale: locale, translationDigest: selection.translation?.access.manifestSHA256)
        guard layeredScopeIsCurrent, installer === layeredInstallation,
            retained?.arabic.access.manifestSHA256 == selection.arabic.access.manifestSHA256,
            retained?.translation?.access.manifestSHA256 == selection.translation?.access.manifestSHA256
        else { throw OfflineDownloadError.noData }
    }

    private func recordLayeredProgress(
        _ status: OfflineCollectionStatus, slug: String, installation: LayeredInstallation
    ) {
        guard layeredInstallation === installation, layeredScopeIsCurrent else { return }
        layeredProgress[slug] = status
    }

    func pauseLayered(_ slug: String) { layeredRuns[slug]?.task.cancel() }

    func retryLayered(_ slug: String) -> OfflineEnqueueResult {
        layeredAccountChanged()
        guard layeredScopeIsCurrent, let interrupted = interruptedLayeredDownloads[slug] else {
            return .blocked(reason: "Download failed.")
        }
        return downloadLayered(slug, locale: interrupted.locale, pinned: interrupted.pinned)
    }

    func displaysLayeredFailure(_ reason: String) -> Bool {
        layeredScopeIsCurrent
            && interruptedLayeredDownloads.values.contains {
                if case .failed(let failure) = $0.status { return failure == reason }
                return false
            }
    }

    func dismissLayeredInterruption(_ slug: String) {
        layeredAccountChanged()
        guard layeredScopeIsCurrent, layeredRuns[slug] == nil else { return }
        if let interrupted = interruptedLayeredDownloads[slug], case .failed(let reason) = interrupted.status,
            lastError == reason
        {
            lastError = nil
        }
        interruptedLayeredDownloads[slug] = nil
    }

    func readableInstall(_ slug: String) -> LayeredSelection? {
        let now = Date()
        guard layeredScopeIsCurrent, let client = layeredClient, let installer = layeredInstallation,
            let active = installedLayered[slug], client.permits(active.arabic.access),
            active.arabic.access.allowsReading(at: now), !installer.isDenied(active.arabic.access.manifestSHA256)
        else { return nil }
        return active
    }

    func publisherTopicScope(
        _ slug: String, locale: String, preferredDigest: String?
    ) -> InstalledPublisherTopics.Scope? {
        guard let base = readableInstall(slug)?.arabic, base.manifest.edition.publisher == "HadeethEnc.com",
            let installation = layeredInstallation
        else { return nil }
        let layer: AuthorizedLayer
        if locale == "ar" {
            layer = base
        } else {
            guard
                let slot = installedTranslationSlots(slug).first(where: { slot in
                    slot.installation === installation && slot.arabicDigest == base.access.manifestSHA256
                        && slot.isCompatible
                        && slot.layer.manifest.locale == locale
                        && (preferredDigest.map { slot.layer.access.manifestSHA256 == $0 } ?? slot.isDefault)
                }), let current = slot.current, current.manifest.edition.publisher == "HadeethEnc.com",
                current.access.allowsReading(at: .now), !installation.isDenied(current.access.manifestSHA256)
            else { return nil }
            layer = current
        }
        return .init(
            collection: slug, arabicDigest: base.access.manifestSHA256, locale: locale,
            topicDigest: layer.access.manifestSHA256, accountEpoch: publisherTopicAccountEpoch)
    }

    func installedPublisherTopics(_ scope: InstalledPublisherTopics.Scope) async throws -> InstalledPublisherTopics? {
        guard let installer = layeredInstallation,
            publisherTopicScope(scope.collection, locale: scope.locale, preferredDigest: scope.topicDigest) == scope
        else { return nil }
        let topics = try await installer.installedPublisherTopics(scope)
        guard installer === layeredInstallation, !Task.isCancelled,
            publisherTopicScope(scope.collection, locale: scope.locale, preferredDigest: scope.topicDigest) == scope
        else { return nil }
        return topics
    }

    func installedPublisherTopicLocation(
        _ scope: InstalledPublisherTopics.Scope, canonicalID: String
    ) async throws -> LayeredPassageLocation? {
        guard let installer = layeredInstallation, let base = readableInstall(scope.collection)?.arabic,
            publisherTopicScope(scope.collection, locale: scope.locale, preferredDigest: scope.topicDigest) == scope
        else { return nil }
        let location = try await installer.installedCanonicalLocation(canonicalID, arabic: base, volumeHint: nil)
        guard installer === layeredInstallation, !Task.isCancelled,
            publisherTopicScope(scope.collection, locale: scope.locale, preferredDigest: scope.topicDigest) == scope,
            location?.canonicalId == canonicalID
        else { return nil }
        return location
    }

    func openInstalledPublisherTopic(
        _ landing: InstalledPublisherTopics.Landing
    ) async throws -> (LayeredReaderSession, LayeredPassageLocation)? {
        layeredAccountChanged()
        let scope = landing.scope
        guard let installer = layeredInstallation, let client = layeredClient,
            publisherTopicScope(scope.collection, locale: scope.locale, preferredDigest: scope.topicDigest) == scope,
            let location = try await installedPublisherTopicLocation(scope, canonicalID: landing.location.canonicalId),
            landing.matches(location), let selection = try await installer.installedTopicSelection(scope),
            let topicLayer = scope.layer(in: selection)
        else { return nil }
        try await client.requireCurrentAccount()
        guard !Task.isCancelled, installer === layeredInstallation,
            publisherTopicScope(scope.collection, locale: scope.locale, preferredDigest: scope.topicDigest) == scope,
            client.permits(selection.arabic.access), client.permits(topicLayer.access)
        else { return nil }
        return (
            LayeredReaderSession(
                selection: selection, installation: installer, client: client, appVersion: appVersion,
                source: .offlineReceipt, requiresInstalledArtifacts: true),
            location
        )
    }

    struct FreshOpenCoverage: Sendable {
        let coverage: TranslationCoverage
        let arabicAccess: LayeredAccess
        let translationAccess: LayeredAccess
        let installed: Bool
    }

    /// One small metadata request for the requested work; no corpus or full pack reads.
    func freshOpenCoverages(_ slugs: [String], locale: String) async -> [String: FreshOpenCoverage] {
        var seen = Set<String>()
        let candidates = Array(slugs.filter { seen.insert($0).inserted }.prefix(8))
        var result = Dictionary(
            uniqueKeysWithValues: candidates.compactMap { slug in
                installedFreshOpenCoverage(slug, locale: locale).map { (slug, $0) }
            })
        guard let client = layeredClient, layeredScopeIsCurrent, !layeredCatalogOffline else { return result }
        let session = layeredSession
        let remote = Dictionary(
            uniqueKeysWithValues: candidates.compactMap { slug -> (String, String)? in
                guard result[slug] == nil, let digest = readingCatalogDigest(slug),
                    readableInstall(slug).map({ $0.arabic.access.manifestSHA256 == digest }) != false
                else { return nil }
                return (slug, digest)
            })
        guard !remote.isEmpty else { return result }
        do {
            let rows = try await client.defaultTranslationCoverage(candidates: remote, locale: locale)
            guard !Task.isCancelled, layeredScopeIsCurrent, layeredSession == session else { return [:] }
            for row in rows {
                guard row.locale == locale, let digest = remote[row.collectionId],
                    row.arabicAccess.manifestSHA256 == digest,
                    layeredCatalog.first(where: { $0.collectionId == row.collectionId })?.passageCount == row.total,
                    OfflineModels.appVersion(appVersion, satisfiesMinimum: row.arabicMinAppVersion),
                    OfflineModels.appVersion(appVersion, satisfiesMinimum: row.translationMinAppVersion),
                    let coverage = TranslationCoverage(translated: row.translated, total: row.total)
                else { continue }
                let reading = FreshOpenCoverage(
                    coverage: coverage, arabicAccess: row.arabicAccess,
                    translationAccess: row.translationAccess, installed: false)
                if isCurrentFreshOpenCoverage(reading, slug: row.collectionId, locale: locale) {
                    result[row.collectionId] = reading
                }
            }
        } catch LayeredContentError.defaultCoverageUnavailable {
            // Older backends support the same exact selection as full manifest metadata.
            // A denial, malformed response, or transient server failure must not fan out requests.
            guard !Task.isCancelled, layeredScopeIsCurrent, layeredSession == session else { return [:] }
            let legacy = await withTaskGroup(of: (String, FreshOpenCoverage?).self) { tasks in
                for slug in remote.keys {
                    tasks.addTask { @MainActor in (slug, await self.freshOpenCoverage(slug, locale: locale)) }
                }
                var found: [String: FreshOpenCoverage] = [:]
                for await (slug, reading) in tasks { found[slug] = reading }
                return found
            }
            result.merge(legacy) { first, _ in first }
        } catch {}
        guard !Task.isCancelled, layeredScopeIsCurrent, layeredSession == session else { return [:] }
        for slug in candidates {
            if let reading = installedFreshOpenCoverage(slug, locale: locale) { result[slug] = reading }
        }
        return result.filter { isCurrentFreshOpenCoverage($0.value, slug: $0.key, locale: locale) }
    }

    func freshOpenCoverage(_ slug: String, locale: String) async -> FreshOpenCoverage? {
        if let installed = installedFreshOpenCoverage(slug, locale: locale) { return installed }
        guard let client = layeredClient, layeredScopeIsCurrent, !layeredCatalogOffline,
            let digest = readingCatalogDigest(slug),
            readableInstall(slug).map({ $0.arabic.access.manifestSHA256 == digest }) != false
        else { return nil }
        let session = layeredSession
        guard
            let selection = try? await client.selection(
                collection: slug, locale: locale, timeout: 1.5),
            !Task.isCancelled, layeredScopeIsCurrent, layeredSession == session,
            selection.arabic.access.manifestSHA256 == digest,
            let pack = selection.translation, client.permits(selection.arabic.access),
            let coverage = TranslationCoverage(
                translated: pack.manifest.passageCount, total: selection.arabic.manifest.passageCount),
            (try? selection.validate(collection: slug, locale: locale, appVersion: appVersion, now: Date())) != nil
        else { return nil }
        let result = FreshOpenCoverage(
            coverage: coverage, arabicAccess: selection.arabic.access, translationAccess: pack.access, installed: false)
        return isCurrentFreshOpenCoverage(result, slug: slug, locale: locale) ? result : nil
    }

    func isCurrentFreshOpenCoverage(_ reading: FreshOpenCoverage, slug: String, locale: String) -> Bool {
        if reading.installed {
            guard let current = installedFreshOpenCoverage(slug, locale: locale) else { return false }
            return current.arabicAccess.manifestSHA256 == reading.arabicAccess.manifestSHA256
                && current.translationAccess.manifestSHA256 == reading.translationAccess.manifestSHA256
                && current.coverage == reading.coverage
        }
        guard let client = layeredClient, layeredScopeIsCurrent, !layeredCatalogOffline,
            readingCatalogDigest(slug) == reading.arabicAccess.manifestSHA256,
            readableInstall(slug).map({ $0.arabic.access.manifestSHA256 == reading.arabicAccess.manifestSHA256 })
                != false
        else { return false }
        let now = Date()
        return [reading.arabicAccess, reading.translationAccess].allSatisfy {
            client.permits($0) && $0.allowsReading(at: now)
                && layeredInstallation?.isDenied($0.manifestSHA256) != true
        }
    }

    func installedFreshOpenCoverage(_ slug: String, locale: String) -> FreshOpenCoverage? {
        guard let base = readableInstall(slug),
            let pack = installedReadingTranslation(slug, base: base, locale: locale),
            let coverage = TranslationCoverage(
                translated: pack.manifest.passageCount, total: base.arabic.manifest.passageCount)
        else { return nil }
        return .init(
            coverage: coverage, arabicAccess: base.arabic.access,
            translationAccess: pack.access, installed: true)
    }

    func hasLayeredTranslation(_ slug: String, locale: String, preferred: PublishedLayerChoice? = nil) -> Bool {
        guard let base = readableInstall(slug) else { return false }
        return installedReadingTranslation(slug, base: base, locale: locale, preferred: preferred) != nil
    }

    private func installedReadingTranslation(
        _ slug: String, base: LayeredSelection, locale: String, preferred: PublishedLayerChoice? = nil
    ) -> AuthorizedLayer? {
        guard let client = layeredClient, let installer = layeredInstallation else { return nil }
        let now = Date()
        return installedTranslationSlots(slug).lazy.compactMap { slot -> AuthorizedLayer? in
            guard slot.isCompatible, let pack = slot.current, slot.arabicDigest == base.arabic.access.manifestSHA256,
                preferred?.accepts(pack) ?? slot.isDefault, pack.manifest.locale == locale,
                pack.manifest.arabicContentSHA256 == base.arabicContentSHA256,
                client.permits(pack.access), pack.access.allowsReading(at: now),
                !installer.isDenied(pack.access.manifestSHA256)
            else { return nil }
            return pack
        }.first
    }

    func layeredStatus(_ slug: String) -> OfflineCollectionStatus {
        guard layeredScopeIsCurrent else { return .notInstalled }
        if layeredRuns[slug] != nil { return layeredProgress[slug] ?? .verifying }
        if let interrupted = interruptedLayeredDownloads[slug] { return interrupted.status }
        guard let installed = installedLayered[slug], installed.arabic.access.allowsReading(at: Date()) else {
            return .notInstalled
        }
        let current = layeredCatalog.first { $0.collectionId == slug }
        return .active(
            version: installed.arabic.access.manifestSHA256,
            updateAvailable: current.map { $0.manifestSHA256 != installed.arabic.access.manifestSHA256 } ?? false,
            stalePack: false
        )
    }

    func isPublishedCollection(_ slug: String) -> Bool {
        guard publishedContentProvider != nil, OfflineDumpValidation.validCollectionSlug(slug) else { return false }
        return publishedCollections.contains { $0.collectionSlug == slug }
            || publishedManifests[slug] != nil || fileManager.fileExists(atPath: publishedManifestURL(for: slug).path)
    }

    func refreshContentCatalog() async {
        layeredAccountChanged()
        if !loadedRetainedCollections { await refreshRetainedLayeredCollections() }
        await refreshLayeredCatalog()
        await refreshLegacyCatalog()
    }

    /// Let a cold local collection tap use the active catalog before choosing an edition.
    func prepareLocalReadingCatalog() async {
        guard permitsLocalLayeredDiscovery, layeredScopeIsCurrent, !layeredCatalogOffline else { return }
        let session = layeredSession
        for _ in 0..<6 where layeredCatalogRequest != nil {
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
        }
        guard !Task.isCancelled, layeredScopeIsCurrent, layeredSession == session,
            layeredCatalogRequest == nil, !layeredCatalogOffline
        else { return }
        if !layeredCatalogLoaded {
            await loadLayeredCatalog(after: nil, singlePage: true)
        } else if let cursor = layeredCursor {
            await loadLayeredCatalog(after: cursor, singlePage: true)
        }
    }

    private func refreshLayeredCatalog() async {
        await loadLayeredCatalog(after: layeredCatalog.isEmpty ? layeredCursor : nil)
    }

    private func refreshLegacyCatalog() async {
        await loadContentCatalogPage(after: nil)
        if !isPublishedCollection(DevelopmentContent.slug) { await refreshDevelopmentManifest() }
    }

    func loadMoreContentCollections(after slug: String) async {
        if let catalogCursor, slug == publishedCollections.last?.collectionSlug {
            await loadContentCatalogPage(after: catalogCursor)
        }
    }

    func loadMoreLayeredCollections(after cursor: String) async {
        guard cursor == layeredCursor else { return }
        await loadLayeredCatalog(after: cursor)
        guard cursor == layeredCursor else { return }
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
        guard cursor == layeredCursor else { return }
        await loadLayeredCatalog(after: cursor)
    }

    /// Explicit Settings discovery: fetch at most six lightweight catalog pages
    /// per visit/retry. Never query every edition's manifest to populate menus.
    /// A cached taxonomy is not proof that the current admitted catalog ended.
    /// Only a successful catalog fetch with a nil continuation proves exhaustion.
    var layeredCatalogIncomplete: Bool {
        layeredScopeIsCurrent && layeredClient != nil
            && (!layeredCatalogLoaded || layeredCursor != nil || layeredCatalogOffline)
    }

    func discoverSettingsSources() async {
        layeredAccountChanged()
        guard layeredClient != nil, layeredScopeIsCurrent else { return }
        let session = layeredSession
        let installation = layeredInstallation
        func remainsCurrent() -> Bool {
            !Task.isCancelled && layeredScopeIsCurrent && layeredSession == session
                && layeredInstallation === installation
        }
        // A navigation refresh may be finishing; don't race it or reset its page.
        for _ in 0..<6 where layeredCatalogRequest != nil {
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
        }
        guard remainsCurrent(), layeredCatalogRequest == nil else { return }
        var visited = Set<String>()
        for _ in 0..<6 {
            guard remainsCurrent(), layeredCatalogRequest == nil else { return }
            let cursor = layeredCursor
            guard layeredCatalogIncomplete else { return }
            guard visited.insert(cursor ?? "").inserted else { return }
            await loadLayeredCatalog(after: cursor, singlePage: true)
            guard remainsCurrent(), layeredCursor != cursor else { return }
        }
    }

    private func loadContentCatalogPage(after: String?) async {
        guard let provider = publishedContentProvider else { return }
        let account = publishedAccountSubject
        if let catalogRequest, catalogRequest.account == account { return }
        let id = UUID()
        catalogRequest = (id, account)
        defer { if catalogRequest?.id == id { catalogRequest = nil } }
        do {
            let page = try await OfflineModels.withFetchTimeout(seconds: 3) { try await provider.catalog(after) }
            guard !Task.isCancelled, catalogRequest?.id == id, publishedAccountSubject == account else { return }
            if after == nil {
                publishedCollections = []
                publisherManifestsRefreshedSinceCatalog.removeAll()
            }
            let existing = Set(publishedCollections.map(\.collectionSlug))
            let incoming = page.items.filter { $0.isAvailable && !existing.contains($0.collectionSlug) }
            publisherManifestsRefreshedSinceCatalog.subtract(incoming.map(\.collectionSlug))
            publishedCollections += incoming
            catalogCursor = page.next
            try JSONEncoder().encode(publishedCollections).write(to: publishedCatalogURL, options: .atomic)
        } catch {
            // Offline discovery retains the last verified catalog.
        }
    }

    private func publishedManifestURL(for slug: String) -> URL {
        rootURL.appendingPathComponent(slug, isDirectory: true).appendingPathComponent("published-manifest.json")
    }

    private func readPublishedManifest(_ slug: String) -> OfflineManifest? {
        if let manifest = publishedManifests[slug] { return manifest }
        guard let data = try? Data(contentsOf: publishedManifestURL(for: slug)),
            let manifest = try? JSONDecoder().decode(OfflineManifest.self, from: data),
            manifest.collectionSlug == slug, manifest.offlineAccessUntil != nil, !manifest.chunks.isEmpty
        else { return nil }
        return manifest
    }

    @discardableResult
    func refreshPublishedManifest(_ slug: String) async -> Bool {
        guard let provider = publishedContentProvider, OfflineDumpValidation.validCollectionSlug(slug)
        else { return false }
        let generation = (publishedRefreshGenerations[slug] ?? 0) + 1
        publishedRefreshGenerations[slug] = generation
        let cached = readPublishedManifest(slug)
        do {
            let requestedAccount = publishedAccountSubject
            let response = try await OfflineModels.withFetchTimeout(seconds: 3) { try await provider.manifest(slug) }
            guard !Task.isCancelled, publishedRefreshGenerations[slug] == generation,
                publishedAccountSubject == requestedAccount
            else { return false }
            let path = publishedManifestURL(for: slug)
            guard var manifest = response else {
                if (try? Data("null".utf8).write(to: path, options: .atomic)) == nil {
                    try? fileManager.removeItem(at: path)
                }
                publishedManifests[slug] = nil
                publisherManifestsRefreshedSinceCatalog.insert(slug)
                bases[slug] = nil
                return false
            }
            guard manifest.collectionSlug == slug, manifest.offlineAccessUntil != nil,
                manifest.isWithinOfflineAccessWindow(), allowsPublishedAccount(manifest), let index = manifest.index
            else { return false }
            if let cached, cached.matchesDevelopmentAuthorization(manifest) {
                publishedManifests[slug] = cached
                publisherManifestsRefreshedSinceCatalog.insert(slug)
                bases[slug] = cached
                return true
            }
            let indexAuthorization = try await protectedAuthorization(
                manifest,
                permitted: ProtectedContentOrigin.permitsObject(index.downloadUrl, kind: "index", digest: index.sha256))
            let indexBytes = try await Self.fetchDevelopmentObject(
                index.downloadUrl, size: index.byteSize, authorization: indexAuthorization)
            let references = try await fetchDevelopmentReferences(manifest.savedReferences, manifest: manifest)
            try manifest.attachDevelopmentIndex(indexBytes, referenceBytes: references)
            let known = Dictionary(uniqueKeysWithValues: (cached?.chunks ?? []).map { ($0.number, $0) })
            guard !Task.isCancelled, publishedRefreshGenerations[slug] == generation,
                publishedAccountSubject == requestedAccount,
                manifest.isWithinOfflineAccessWindow(), allowsPublishedAccount(manifest),
                manifest.chunks.allSatisfy({ entry in
                    guard let prior = known[entry.number] else { return true }
                    return prior.canonicalId == entry.canonicalId
                        && (prior.savedHadithId == nil || prior.savedHadithId == entry.savedHadithId)
                })
            else { return false }
            try fileManager.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(manifest).write(to: path, options: .atomic)
            publishedManifests[slug] = manifest
            publisherManifestsRefreshedSinceCatalog.insert(slug)
            bases[slug] = manifest
            return true
        } catch {
            if !Task.isCancelled, publishedRefreshGenerations[slug] == generation,
                let cached, cached.isWithinOfflineAccessWindow(), allowsPublishedAccount(cached)
            {
                publishedManifests[slug] = cached
                bases[slug] = cached
            }
            return false
        }
    }

    private func denialURL(for manifest: OfflineManifest) -> URL {
        rootURL.appendingPathComponent(".content-access", isDirectory: true)
            .appendingPathComponent(manifest.collectionSlug, isDirectory: true)
            .appendingPathComponent(OfflineModels.directoryName(for: manifest.contentVersion))
    }

    private func hasPublishedAccess(_ manifest: OfflineManifest) -> Bool {
        let path = denialURL(for: manifest)
        return allowsPublishedAccount(manifest) && manifest.isWithinOfflineAccessWindow()
            && !deniedVersions.contains(path.path)
            && !fileManager.fileExists(atPath: path.path)
    }

    private func noteInstalledAccess(_ access: InstalledContentAccess?, for manifest: OfflineManifest) {
        let path = denialURL(for: manifest)
        if access?.matches(manifest) == true {
            deniedVersions.remove(path.path)
            try? fileManager.removeItem(at: path)
        } else {
            deniedVersions.insert(path.path)
            do {
                try fileManager.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data().write(to: path, options: .atomic)
            } catch {
                try? fileManager.removeItem(at: publishedManifestURL(for: manifest.collectionSlug))
                try? fileManager.removeItem(
                    at: stagedManifestURL(
                        for: manifest.collectionSlug, kind: "base", version: manifest.contentVersion, locale: nil))
            }
        }
    }

    private func currentInstalledAuthorization(_ manifest: OfflineManifest) -> OfflineManifest {
        guard let selected = publishedManifests[manifest.collectionSlug],
            selected.contentVersion == manifest.contentVersion,
            selected.protectedAccountSubject == manifest.protectedAccountSubject,
            (selected.offlineAccessUntil ?? 0) > (manifest.offlineAccessUntil ?? 0)
        else { return manifest }
        return selected
    }

    private func refreshInstalledAccess(
        _ manifest: OfflineManifest, requirePublisherSelection: Bool = false
    ) async -> Bool {
        guard let provider = publishedContentProvider, manifest.isWithinOfflineAccessWindow(),
            allowsPublishedAccount(manifest)
        else { return false }
        let requested = currentInstalledAuthorization(manifest)
        do {
            let access = try await OfflineModels.withFetchTimeout(seconds: 3) {
                for try await access in provider.installedAccess(manifest.collectionSlug, manifest.contentVersion) {
                    return access
                }
                throw OfflineDownloadError.noData
            }
            guard !Task.isCancelled, allowsPublishedAccount(manifest),
                currentInstalledAuthorization(manifest) == requested
            else { return false }
            if requirePublisherSelection,
                publishedManifests[manifest.collectionSlug] != manifest || access?.matches(manifest) != true
            {
                return false
            }
            noteInstalledAccess(access, for: requested)
        } catch {
            // A transport failure retains a still-current prior decision.
        }
        return hasPublishedAccess(manifest)
    }

    func awaitPublishedDenial(_ manifest: OfflineManifest) async -> Bool {
        guard let provider = publishedContentProvider, manifest.offlineAccessUntil != nil else { return false }
        if !allowsPublishedAccount(manifest) { return true }
        let requested = currentInstalledAuthorization(manifest)
        do {
            for try await access in provider.installedAccess(manifest.collectionSlug, manifest.contentVersion) {
                guard !Task.isCancelled else { return false }
                if !allowsPublishedAccount(manifest) { return true }
                let current = currentInstalledAuthorization(manifest)
                if current != requested {
                    _ = await refreshInstalledAccess(current)
                    return true
                }
                noteInstalledAccess(access, for: requested)
                if access?.matches(manifest) != true { return true }
            }
        } catch {
            // Published content remains subject to its deadline during network loss.
        }
        return false
    }

    func publishedReaderManifest(_ slug: String) async -> OfflineManifest? {
        guard OfflineDumpValidation.validCollectionSlug(slug), publishedContentProvider != nil else { return nil }
        await refreshPublishedManifest(slug)
        let record = registry.record(for: slug)
        for version in [record.activeBase, record.previousBase].compactMap({ $0 }) {
            guard let installed = stagedManifest(for: slug, kind: "base", version: version),
                installed.collectionSlug == slug, installed.offlineAccessUntil != nil,
                OfflineModels.appVersion(appVersion, satisfiesMinimum: installed.minAppVersion),
                await refreshInstalledAccess(installed),
                let first = installed.chunks.first, (try? indexedDevelopmentRow(installed, chunk: first)) != nil
            else { continue }
            return installed
        }
        guard let manifest = publishedManifests[slug], hasPublishedAccess(manifest),
            OfflineModels.appVersion(appVersion, satisfiesMinimum: manifest.minAppVersion)
        else { return nil }
        return manifest
    }

    func refreshDevelopmentManifest() async {
        guard let provider = developmentManifestProvider, !(await backendUnreachable()) else { return }
        developmentRefreshGeneration += 1
        let generation = developmentRefreshGeneration
        do {
            let response = try await OfflineModels.withFetchTimeout(seconds: 3, work: provider)
            let slug = DevelopmentContent.slug
            if var manifest = response {
                guard manifest.schemaVersion == 2 else { return }
                if let index = manifest.index {
                    if developmentManifest?.matchesDevelopmentAuthorization(manifest) == true { return }
                    let indexBytes = try await Self.fetchDevelopmentObject(index.downloadUrl, size: index.byteSize)
                    let referenceBytes = try await fetchDevelopmentReferences(manifest.savedReferences)
                    try manifest.attachDevelopmentIndex(indexBytes, referenceBytes: referenceBytes)
                }
                guard generation == developmentRefreshGeneration, !Task.isCancelled else { return }
                if let previous = developmentManifest {
                    let known = Dictionary(uniqueKeysWithValues: previous.chunks.map { ($0.number, $0) })
                    guard
                        manifest.chunks.allSatisfy({ entry in
                            guard let prior = known[entry.number] else { return true }
                            return prior.canonicalId == entry.canonicalId
                                && (prior.savedHadithId == nil || prior.savedHadithId == entry.savedHadithId)
                        })
                    else { return }
                }
                if developmentManifest == manifest { return }
                let data = try JSONEncoder().encode(manifest)
                try data.write(to: developmentManifestURL, options: .atomic)
                developmentManifest = manifest
                bases[slug] = manifest
                let keep = Set(manifest.chunks.map(\.sha256))
                for url in (try? fileManager.contentsOfDirectory(at: chunkDirectory, includingPropertiesForKeys: nil))
                    ?? []
                where !keep.contains(url.lastPathComponent) {
                    try? fileManager.removeItem(at: url)
                }
            } else {
                guard generation == developmentRefreshGeneration, !Task.isCancelled else { return }
                developmentManifest = nil
                bases[slug] = nil
                try? Data("null".utf8).write(to: developmentManifestURL, options: .atomic)
                try? fileManager.removeItem(at: chunkDirectory)
                if registry.collections[slug] != nil { delete(slug: slug) }
            }
        } catch {
            // A missing response retains the last verified access decision for offline reading.
        }
    }

    func developmentReaderManifest() -> OfflineManifest? {
        guard let authorized = developmentManifest else { return nil }
        let slug = DevelopmentContent.slug
        let record = registry.record(for: slug)
        if let version = record.activeBase, let installed = readableDevelopmentManifest(version, authorized: authorized)
        {
            return installed
        }
        if let version = record.previousBase,
            let previous = readableDevelopmentManifest(version, authorized: authorized)
        {
            setRecord(slug) {
                $0.activeBase = version
                $0.activeBaseGeneratedAt = previous.generatedAt
                $0.previousBase = nil
            }
            dumpCache[slug] = nil
            return previous
        }
        return authorized
    }

    private func readableDevelopmentManifest(_ version: String, authorized: OfflineManifest) -> OfflineManifest? {
        let slug = authorized.collectionSlug
        guard let installed = stagedManifest(for: slug, kind: "base", version: version),
            installed.license == authorized.license, installed.collectionSlug == slug,
            installed.contentVersion == version, let first = installed.chunks.first
        else { return nil }
        if first.packRecord != nil {
            return (try? indexedDevelopmentRow(installed, chunk: first)) == nil ? nil : installed
        }
        guard let dump = readBaseDump(slug: slug, version: version) else { return nil }
        dumpCache[slug] = dump
        return installed
    }

    private func indexedDevelopmentRow(_ manifest: OfflineManifest, chunk: DevelopmentContentChunk) throws
        -> OfflineDumpHadith
    {
        guard let slice = chunk.packRecord else { throw OfflineDownloadError.noData }
        let path = versionDir(for: manifest.collectionSlug, kind: "base", version: manifest.contentVersion, locale: nil)
            .appendingPathComponent("dump.json")
        let handle = try FileHandle(forReadingFrom: path)
        defer { try? handle.close() }
        guard Double(try handle.seekToEnd()) == manifest.byteSize else { throw OfflineDownloadError.noData }
        try handle.seek(toOffset: UInt64(slice.offset))
        guard let bytes = try handle.read(upToCount: slice.byteSize), bytes.count == slice.byteSize,
            OfflineDumpValidation.sha256Hex(bytes) == slice.sha256
        else {
            throw OfflineDumpError.checksumMismatch("installed passage")
        }
        let row = try JSONDecoder().decode(OfflineDumpHadith.self, from: bytes)
        guard row.canonicalId == chunk.canonicalId, row.providerHadithId == chunk.number,
            row.collectionSlug == manifest.collectionSlug, manifest.permitsReleaseEditions(in: row)
        else { throw OfflineDownloadError.noData }
        return row
    }

    func developmentPage(manifest: OfflineManifest, volume: String, index: Int, target: String?) async throws
        -> ReaderPageResult
    {
        guard canReadCuratedManifest(manifest), volume == "1" else { throw OfflineDownloadError.noData }
        let pageIndex = target == nil ? index : manifest.chunks.firstIndex { $0.number == target } ?? -1
        guard manifest.chunks.indices.contains(pageIndex) else { throw OfflineDownloadError.noData }
        let chunk = manifest.chunks[pageIndex]
        let slug = manifest.collectionSlug
        let record = registry.record(for: slug)
        if record.activeBase == manifest.contentVersion || record.previousBase == manifest.contentVersion {
            let row: OfflineDumpHadith?
            if chunk.packRecord != nil {
                row = try? indexedDevelopmentRow(manifest, chunk: chunk)
            } else {
                let installed = dumpCache[slug] ?? readBaseDump(slug: slug, version: manifest.contentVersion)
                row =
                    installed?.contentVersion == manifest.contentVersion
                        && installed?.hadiths.indices.contains(pageIndex) == true
                    ? installed?.hadiths[pageIndex] : nil
            }
            if let row {
                return DevelopmentContent.page(
                    readerHadith(from: row, packContent: nil, savedHadithId: chunk.savedHadithId),
                    at: pageIndex, manifest: manifest)
            }
        }
        let path = chunkDirectory.appendingPathComponent(chunk.sha256)
        if let bytes = try? Data(contentsOf: path),
            let row = try? developmentRow(bytes, manifest: manifest, chunk: chunk)
        {
            try? fileManager.setAttributes([.modificationDate: Date.now], ofItemAtPath: path.path)
            return DevelopmentContent.page(
                readerHadith(from: row, packContent: nil, savedHadithId: chunk.savedHadithId), at: pageIndex,
                manifest: manifest)
        }
        let authorization = try await protectedAuthorization(
            manifest,
            permitted: ProtectedContentOrigin.permitsObject(chunk.downloadUrl, kind: "chunk", digest: chunk.sha256))
        let bytes = try await Self.fetchDevelopmentObject(
            chunk.downloadUrl, size: chunk.byteSize, authorization: authorization)
        guard canReadCuratedManifest(manifest) else { throw OfflineDownloadError.noData }
        let row = try developmentRow(bytes, manifest: manifest, chunk: chunk)
        if bases[slug]?.contentVersion == manifest.contentVersion {
            try? fileManager.createDirectory(at: chunkDirectory, withIntermediateDirectories: true)
            try? bytes.write(to: path, options: .atomic)
            trimDevelopmentCache()
        }
        return DevelopmentContent.page(
            readerHadith(from: row, packContent: nil, savedHadithId: chunk.savedHadithId), at: pageIndex,
            manifest: manifest)
    }

    private func canReadCuratedManifest(_ manifest: OfflineManifest) -> Bool {
        if manifest.offlineAccessUntil == nil { return developmentManifest != nil }
        let record = registry.record(for: manifest.collectionSlug)
        return hasPublishedAccess(manifest)
            && (publishedManifests[manifest.collectionSlug]?.contentVersion == manifest.contentVersion
                || record.activeBase == manifest.contentVersion || record.previousBase == manifest.contentVersion)
    }

    private func fetchDevelopmentReferences(_ reference: DevelopmentSavedReferences?, manifest: OfflineManifest? = nil)
        async throws -> Data?
    {
        guard let reference else { return nil }
        if let manifest, manifest.restrictedToAccount == true {
            let permitted = ProtectedContentOrigin.permitsSaved(
                reference.downloadUrl, deployment: probeBaseURL, slug: manifest.collectionSlug,
                version: manifest.contentVersion)
            let authorization = try await protectedAuthorization(manifest, permitted: permitted)
            return try await Self.fetchDevelopmentObject(
                reference.downloadUrl, size: reference.byteSize, authorization: authorization)
        }
        guard reference.isAllowed(on: probeBaseURL) else {
            throw OfflineDumpError.badReference("Saved references origin")
        }
        return try await Self.fetchDevelopmentObject(reference.downloadUrl, size: reference.byteSize)
    }

    private func protectedAuthorization(_ manifest: OfflineManifest, permitted: Bool) async throws -> String? {
        guard manifest.restrictedToAccount == true else { return nil }
        guard permitted, allowsPublishedAccount(manifest), let account = manifest.protectedAccountSubject,
            let token = try await publishedContentProvider?.accountToken?(account), !token.isEmpty,
            allowsPublishedAccount(manifest)
        else { throw OfflineDownloadError.noData }
        return "Bearer \(token)"
    }

    private static func fetchDevelopmentObject(_ value: String, size: Int, authorization: String? = nil) async throws
        -> Data
    {
        guard let url = URL(string: value) else { throw OfflineDownloadError.noData }
        return try await URLSessionOfflineTransport.fetchBoundedArtifact(
            from: url, decodedSize: size, authorization: authorization)
    }

    private func trimDevelopmentCache() {
        let urls =
            (try? fileManager.contentsOfDirectory(
                at: chunkDirectory,
                includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        guard urls.count > 64 else { return }
        let dated = urls.map { url in
            (
                url,
                (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                    ?? .distantPast
            )
        }
        for (url, _) in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(64) {
            try? fileManager.removeItem(at: url)
        }
    }

    private func developmentRow(_ bytes: Data, manifest: OfflineManifest, chunk: DevelopmentContentChunk) throws
        -> OfflineDumpHadith
    {
        guard bytes.count == chunk.byteSize, OfflineDumpValidation.sha256Hex(bytes) == chunk.sha256 else {
            throw OfflineDumpError.checksumMismatch("content chunk")
        }
        let dump = try JSONDecoder().decode(OfflineBaseDump.self, from: bytes)
        guard dump.schemaVersion == 2, dump.collectionSlug == manifest.collectionSlug,
            manifest.index != nil || dump.contentVersion == manifest.contentVersion, dump.license == manifest.license,
            dump.hadiths.count == 1, let row = dump.hadiths.first,
            row.canonicalId == chunk.canonicalId, row.providerHadithId == chunk.number,
            manifest.permitsReleaseEditions(in: row)
        else {
            throw OfflineDumpError.badReference("content chunk")
        }
        return row
    }

    private func verifiedBase(_ bytes: Data, manifest: OfflineManifest) throws -> OfflineBaseDump {
        let dump = try JSONDecoder().decode(OfflineBaseDump.self, from: bytes)
        if manifest.schemaVersion == 2 {
            guard dump.schemaVersion == 2, dump.collectionSlug == manifest.collectionSlug,
                dump.contentVersion == manifest.contentVersion, dump.license == manifest.license,
                dump.hadiths.map(\.canonicalId) == manifest.chunks.map(\.canonicalId),
                dump.hadiths.map(\.providerHadithId) == manifest.chunks.map(\.number)
            else {
                throw OfflineDumpError.badReference("content pack")
            }
        } else if dump.schemaVersion != 1 {
            throw OfflineDumpError.unsupportedSchema(dump.schemaVersion)
        }
        return dump
    }

    static func packKey(slug: String, locale: String) -> String { "\(slug)#\(locale)" }

    /// Test and preview support: swaps the cached manifests (as if the
    /// server published a new generation) without a network round trip.
    func noteManifests(bases: [OfflineManifest], packs: [OfflineManifest] = []) {
        for manifest in bases { self.bases[manifest.collectionSlug] = manifest }
        for manifest in packs {
            self.packs[Self.packKey(slug: manifest.collectionSlug, locale: manifest.locale ?? "")] = manifest
        }
    }

    func setWifiOnly(_ value: Bool) {
        registry.wifiOnly = value
        if !value && lastError == "Wi-Fi only" { lastError = nil }
        saveRegistry()
    }

    func baseManifest(for slug: String) -> OfflineManifest? { bases[slug] }

    func curatedManifest(for slug: String) -> OfflineManifest? {
        publishedManifests[slug] ?? (slug == DevelopmentContent.slug ? developmentManifest : nil)
    }

    func installedCuratedManifest(for slug: String) -> OfflineManifest? {
        guard let version = registry.record(for: slug).activeBase,
            let manifest = stagedManifest(for: slug, kind: "base", version: version), manifest.schemaVersion == 2
        else { return curatedManifest(for: slug) }
        return manifest
    }

    func canSyncTranslationOverlay(slug: String, locale: String) -> Bool {
        guard let manifest = installedCuratedManifest(for: slug), locale != "ar" else { return false }
        let publishedCount = manifest.editions?.first { $0.locale == locale }?.count ?? 0
        return publishedCount < manifest.chunks.count && installedOverlayAccess(manifest)
            && publishedContentProvider?.translationOverlay != nil
    }

    private func installedOverlayAccess(_ manifest: OfflineManifest) -> Bool {
        manifest.offlineAccessUntil != nil && hasPublishedAccess(manifest)
            && registry.record(for: manifest.collectionSlug).activeBase == manifest.contentVersion
    }

    private func overlayURL(manifest: OfflineManifest, locale: String) -> URL {
        let directory = versionDir(
            for: manifest.collectionSlug, kind: "base", version: manifest.contentVersion, locale: nil)
        let localeKey = OfflineDumpValidation.sha256Hex(Data(locale.utf8))
        return directory.appendingPathComponent("translation-overlay-\(localeKey)")
    }

    private func readOverlay(manifest: OfflineManifest, locale: String) -> (String, InstalledTranslationOverlay)? {
        let url = overlayURL(manifest: manifest, locale: locale)
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            size <= InstalledTranslationOverlay.maxBytes + 65,
            let bytes = try? Data(contentsOf: url), bytes.count > 65, bytes[64] == 10,
            let version = String(data: bytes.prefix(64), encoding: .utf8),
            let overlay = try? InstalledTranslationOverlay.verified(
                Data(bytes.dropFirst(65)), version: version, manifest: manifest, locale: locale)
        else { return nil }
        return (version, overlay)
    }

    func syncTranslationOverlay(slug: String, locale: String) async throws -> OfflineTranslationOverlayResponse.State {
        guard canSyncTranslationOverlay(slug: slug, locale: locale),
            let manifest = installedCuratedManifest(for: slug), let fetch = publishedContentProvider?.translationOverlay
        else { return .unavailable }
        let url = overlayURL(manifest: manifest, locale: locale)
        guard overlaySyncs.insert(url).inserted else { return .unavailable }
        defer { overlaySyncs.remove(url) }
        let known = readOverlay(manifest: manifest, locale: locale)?.0
        var response = try await OfflineModels.withFetchTimeout(seconds: 6) {
            try await fetch(slug, manifest.contentVersion, locale, known)
        }
        try Task.checkCancellation()
        guard installedOverlayAccess(manifest) else { return .unavailable }
        if response.state == .changed {
            if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
            response = try await OfflineModels.withFetchTimeout(seconds: 6) {
                try await fetch(slug, manifest.contentVersion, locale, nil)
            }
            try Task.checkCancellation()
            guard installedOverlayAccess(manifest) else { return .unavailable }
        }
        switch response.state {
        case .ready:
            guard let version = response.version, let payload = response.payload,
                payload.utf8.count <= InstalledTranslationOverlay.maxBytes
            else { throw OfflineDownloadError.noData }
            let bytes = Data(payload.utf8)
            _ = try InstalledTranslationOverlay.verified(bytes, version: version, manifest: manifest, locale: locale)
            var saved = Data((version + "\n").utf8)
            saved.append(bytes)
            try saved.write(to: url, options: .atomic)
        case .absent:
            if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
        case .unchanged:
            guard known != nil else { throw OfflineDownloadError.noData }
        case .unavailable:
            break
        case .changed:
            throw OfflineDownloadError.noData
        }
        return response.state
    }

    func installedSharedTranslations(
        manifest: OfflineManifest, locale: String, hadiths: [ReaderHadith]
    ) -> [String: CuratedTranslationState] {
        guard installedOverlayAccess(manifest), let (_, overlay) = readOverlay(manifest: manifest, locale: locale)
        else { return [:] }
        let rows = Dictionary(uniqueKeysWithValues: overlay.translations.map { ($0.canonicalId, $0) })
        return Dictionary(
            uniqueKeysWithValues: hadiths.compactMap { hadith in
                guard let row = rows[hadith.canonicalId],
                    row.originalRevision == OfflineDumpValidation.sha256Hex(Data(hadith.arabicText.utf8))
                else { return nil }
                return (
                    hadith.internalId,
                    CuratedTranslationState(
                        state: .shared,
                        translation: .init(
                            revisionId: row.revisionId, originalRevision: row.originalRevision, locale: locale,
                            kind: row.kind,
                            content: row.content, validUntil: overlay.offlineAccessUntil))
                )
            })
    }

    func packManifest(for slug: String, locale: String) -> OfflineManifest? {
        packs[Self.packKey(slug: slug, locale: locale)]
    }

    // MARK: - Status derivation

    func status(for slug: String, translationLocale: String?) -> OfflineCollectionStatus {
        let record = registry.record(for: slug)
        if let download = record.download {
            let key = Self.progressKey(slug: slug, kind: download.kind, locale: download.locale)
            let fraction = progress[key] ?? 0
            switch download.state {
            case .queued: return .queued(progress: fraction)
            case .downloading: return .downloading(progress: fraction)
            case .paused: return .paused(progress: fraction)
            case .verifying: return .verifying
            case .failed: return .failed(reason: download.reason ?? "Download failed.")
            }
        }
        let published = publishedCollections.first {
            !publisherManifestsRefreshedSinceCatalog.contains(slug) && $0.collectionSlug == slug && $0.isAvailable
                && ($0.protectedAccountSubject == nil || $0.protectedAccountSubject == publishedAccountSubject)
        }
        let manifest = bases[slug]
        if let manifest, published == nil || published?.contentVersion == manifest.contentVersion,
            !OfflineModels.appVersion(appVersion, satisfiesMinimum: manifest.minAppVersion)
        {
            return .appUpdateRequired(minVersion: manifest.minAppVersion)
        }
        guard let active = record.activeBase else { return .notInstalled }
        let offeredVersion = published?.contentVersion ?? manifest?.contentVersion
        let updateAvailable = offeredVersion.map { $0 != active } ?? false
        if manifest == nil { return .active(version: active, updateAvailable: updateAvailable, stalePack: false) }
        var stalePack = false
        if let locale = translationLocale,
           let activePack = record.activePacks[locale],
           let packManifest = packManifest(for: slug, locale: locale)
        {
            stalePack = packManifest.contentVersion != activePack
                || packManifest.baseContentVersion != active
        } else if translationLocale != nil, packManifest(for: slug, locale: translationLocale!) != nil,
                  record.activePacks[translationLocale!] == nil, record.activeBase != nil
        {
            stalePack = true
        }
        return .active(version: active, updateAvailable: updateAvailable, stalePack: stalePack)
    }

    // MARK: - Storage accounting

    func offlineBytes() -> Int64 {
        Self.offlineBytes(at: rootURL)
    }

    struct StorageUsage: Equatable, Sendable {
        let downloads: Int64
        let free: Int64?
    }

    func storageUsage() async -> StorageUsage {
        let root = rootURL
        let worker = Task.detached(priority: .utility) {
            StorageUsage(downloads: Self.offlineBytes(at: root), free: Self.freeBytes(at: root))
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private nonisolated static func offlineBytes(at rootURL: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        let metadata: Set<String> = [
            "registry.json", "registry.backup.json", "development-content.json",
            "published-catalog.json", "published-manifest.json",
        ]
        guard
            let enumerator = FileManager.default.enumerator(
                at: rootURL, includingPropertiesForKeys: Array(keys)
        ) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            if Task.isCancelled { return total }
            let layeredCatalog =
                url.lastPathComponent == "catalog"
                && url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "layered"
            guard url.pathExtension != "tmp", !metadata.contains(url.lastPathComponent), !layeredCatalog,
                let values = try? url.resourceValues(forKeys: keys),
                values.isRegularFile == true, let size = values.fileSize
            else { continue }
            total += Int64(size)
        }
        return total
    }

    func freeBytes() -> Int64? {
        Self.freeBytes(at: rootURL)
    }

    private nonisolated static func freeBytes(at rootURL: URL) -> Int64? {
        (try? rootURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))
            .flatMap { $0.volumeAvailableCapacityForImportantUsage.map { Int64($0) } }
    }

    /// A download uses one file, which is renamed after verification.
    func storageError(for manifest: OfflineManifest, retainedBytes: Int64 = 0) -> String? {
        let headroom: Int64 = 8 * 1024 * 1024
        guard let size = Int64(exactly: manifest.byteSize), size > 0, size <= Int64.max - headroom else {
            return "The download size is invalid."
        }
        let retained = (0...size).contains(retainedBytes) ? retainedBytes : 0
        let need = size - retained + headroom
        guard let free = freeBytes() else { return nil }
        if free < need {
            return
                "Not enough storage: need \(OfflineModels.format(bytes: need)), \(OfflineModels.format(bytes: free)) free."
        }
        return nil
    }

    // MARK: - Download lifecycle

    static func progressKey(slug: String, kind: String, locale: String?) -> String {
        "\(slug)#\(kind)#\(locale ?? "-")"
    }

    @discardableResult
    func enqueue(slug: String, kind: String, locale: String?) -> OfflineEnqueueResult {
        enqueue(slug: slug, kind: kind, locale: locale, publisherSelectionVerified: false)
    }

    private func enqueue(
        slug: String, kind: String, locale: String?, publisherSelectionVerified: Bool
    ) -> OfflineEnqueueResult {
        let record = registry.record(for: slug)
        if let download = record.download {
            if let account = download.protectedAccountSubject, account != publishedAccountSubject {
                return .blocked(reason: "No offline file is published for this collection yet.")
            }
            return .started
        }
        let manifest: OfflineManifest?
        let activeVersion: String?
        if kind == "pack" {
            guard let locale else { return .blocked(reason: "Pick a translation language first.") }
            manifest = packManifest(for: slug, locale: locale)
            activeVersion = record.activePacks[locale]
        } else {
            manifest = bases[slug]
            activeVersion = record.activeBase
        }
        guard let manifest, allowsPublishedAccount(manifest) else {
            return .blocked(reason: "No offline file is published for this collection yet.")
        }
        if activeVersion == manifest.contentVersion { return .alreadyActive }
        if !OfflineModels.appVersion(appVersion, satisfiesMinimum: manifest.minAppVersion) {
            return .blocked(reason: "Update Hadithly to download this collection.")
        }
        if kind == "base",
            let reason = baseUpdateBlock(
                manifest, record: record, publisherSelectionVerified: publisherSelectionVerified)
        {
            return .blocked(reason: reason)
        }
        if let storageReason = storageError(for: manifest) {
            return .blocked(reason: storageReason)
        }
        if registry.wifiOnly {
            // The caller checks reachability before starting; the flag is
            // honored at start time, not enqueue time.
        }
        setRecord(slug) {
            $0.download = OfflineDownloadRecord(
                kind: kind, contentVersion: manifest.contentVersion,
                locale: locale, state: .queued, reason: nil,
                updatedAt: Date.now.timeIntervalSince1970, protectedAccountSubject: manifest.protectedAccountSubject
            )
        }
        startRun(slug: slug)
        analytics?.record(.offlineActivationResultStarted)
        return .started
    }

    func pause(slug: String) {
        guard registry.record(for: slug).download != nil else { return }
        invalidateRun(slug: slug)
        setRecord(slug) {
            if $0.download?.state == .downloading || $0.download?.state == .queued || $0.download?.state == .verifying {
                $0.download?.state = .paused
            }
        }
    }

    func cancel(slug: String) {
        invalidateRun(slug: slug)
        let record = registry.record(for: slug)
        if let download = record.download {
            analytics?.record(.offlineActivationResultCancelled)
            progress[Self.progressKey(slug: slug, kind: download.kind, locale: download.locale)] = nil
        }
        if let tmp = tmpURL(for: slug, record: record) {
            try? fileManager.removeItem(at: tmp)
            let previous = runTasks[slug]
            let generation = runGenerations[slug, default: 0]
            runTasks[slug] = Task {
                await previous?.value
                try? fileManager.removeItem(at: tmp)
                finishRun(slug: slug, generation: generation)
            }
        }
        setRecord(slug) { $0.download = nil }
    }

    func retry(slug: String) {
        guard var download = registry.record(for: slug).download else { return }
        if let account = download.protectedAccountSubject, account != publishedAccountSubject { return }
        if let manifest = currentManifest(for: slug, download: download), !allowsPublishedAccount(manifest) { return }
        download.state = .queued
        download.reason = nil
        download.updatedAt = Date.now.timeIntervalSince1970
        setRecord(slug) { $0.download = download }
        startRun(slug: slug)
    }

    /// Deletes downloaded files only. Saved items, folders, notes, reading
    /// positions, and preferences live in other stores and are untouched.
    func delete(slug: String) {
        invalidateRun(slug: slug)
        let slugURL = rootURL.appendingPathComponent(slug, isDirectory: true)
        try? fileManager.removeItem(at: slugURL)
        registry.collections.removeValue(forKey: slug)
        dumpCache.removeValue(forKey: slug)
        for key in packCache.keys where key.hasPrefix("\(slug)#") {
            packCache.removeValue(forKey: key)
        }
        saveRegistry()
    }

    private func isRetainedProtectedVersion(_ manifest: OfflineManifest, record: OfflineCollectionRecord) -> Bool {
        manifest.schemaVersion == 2 && manifest.restrictedToAccount == true
            && manifest.protectedAccountSubject != nil && manifest.contentVersion == record.previousBase
    }

    private func restoreRetainedVersionAccess(_ manifest: OfflineManifest) async -> Bool {
        let slug = manifest.collectionSlug
        let generation = publishedRefreshGenerations[slug]
        guard publishedManifests[slug] == manifest else { return false }
        if !hasPublishedAccess(manifest) {
            _ = await refreshInstalledAccess(manifest, requirePublisherSelection: true)
        }
        return !Task.isCancelled && generation == publishedRefreshGenerations[slug]
            && publishedManifests[slug] == manifest && hasPublishedAccess(manifest)
    }

    private func baseUpdateBlock(
        _ manifest: OfflineManifest, record: OfflineCollectionRecord, publisherSelectionVerified: Bool
    ) -> String? {
        guard let activeAt = record.activeBaseGeneratedAt, record.activeBase != nil, manifest.generatedAt < activeAt
        else { return nil }
        guard isRetainedProtectedVersion(manifest, record: record) else {
            return "The server offers an older file than your installed copy. Your copy stays active."
        }
        return publisherSelectionVerified && hasPublishedAccess(manifest)
            ? nil : "This file's license could not be verified."
    }

    func update(slug: String, translationLocale: String?) async -> OfflineEnqueueResult {
        let publisherSelectionVerified =
            if isPublishedCollection(slug) {
                await refreshPublishedManifest(slug)
            } else {
                false
            }
        if publisherSelectionVerified, let selected = publishedManifests[slug],
            isRetainedProtectedVersion(selected, record: registry.record(for: slug))
        {
            guard await restoreRetainedVersionAccess(selected) else {
                return .blocked(reason: "The publisher's selected release could not be verified.")
            }
        }
        return enqueue(
            slug: slug, kind: "base", locale: translationLocale,
            publisherSelectionVerified: publisherSelectionVerified)
    }

    // MARK: - Download runner (idempotent)

    /// A cancelled run must never clobber a newer run's state (the stale
    /// catch resumes after `retry` re-queued). Every run carries the
    /// generation captured at start; stale runs exit without mutating.
    private var runGenerations: [String: Int] = [:]

    private func invalidateRun(slug: String) {
        runGenerations[slug, default: 0] += 1
        runTasks[slug]?.cancel()
    }

    private func startRun(slug: String) {
        let previous = runTasks[slug]
        invalidateRun(slug: slug)
        let generation = runGenerations[slug, default: 0]
        runTasks[slug] = Task { [weak self] in
            await previous?.value
            await self?.runLoop(slug: slug, generation: generation)
            self?.finishRun(slug: slug, generation: generation)
        }
    }

    private func finishRun(slug: String, generation: Int) {
        // Only the current run clears its own handle; a newer run's task
        // for the same slug must survive.
        if isCurrentRun(slug: slug, generation: generation) {
            runTasks[slug] = nil
        }
    }

    private func isCurrentRun(slug: String, generation: Int) -> Bool {
        runGenerations[slug, default: 0] == generation
    }

    private func runLoop(slug: String, generation: Int) async {
        while var download = registry.record(for: slug).download,
            download.state == .queued,
            isCurrentRun(slug: slug, generation: generation)
        {
            if let account = download.protectedAccountSubject, account != publishedAccountSubject {
                pause(slug: slug)
                return
            }
            if await backendUnreachable() {
                if isCurrentRun(slug: slug, generation: generation) {
                    setRecord(slug) {
                        $0.download?.state = .failed
                        $0.download?.reason = "You're offline. Reconnect and retry — your installed copy still works."
                    }
                }
                return
            }
            // Fresh signed URL: the cached manifest URL may have expired.
            // getOfflineManifests returns every base plus the packs for one
            // locale, so a single call serves both kinds. Bounded: a hung
            // subscription fails the run instead of queueing forever.
            let publisherSelectionVerified: Bool
            if download.kind == "base", isPublishedCollection(slug) {
                let expectedRefresh = (publishedRefreshGenerations[slug] ?? 0) + 1
                publisherSelectionVerified = await refreshPublishedManifest(slug)
                guard isCurrentRun(slug: slug, generation: generation) else { return }
                if publishedRefreshGenerations[slug] != expectedRefresh {
                    setRecord(slug) { $0.download?.state = .paused }
                    return
                }
            } else {
                publisherSelectionVerified = false
                guard await refreshDownloadManifests(download: download, slug: slug, generation: generation)
                else { return }
            }
            guard isCurrentRun(slug: slug, generation: generation) else { return }
            let record = registry.record(for: slug)
            let selectedManifest = currentManifest(for: slug, download: download)
            if download.kind == "base", download.protectedAccountSubject != nil,
                download.contentVersion == record.previousBase
            {
                var canRestore = false
                if publisherSelectionVerified, let selectedManifest,
                    isRetainedProtectedVersion(selectedManifest, record: record)
                {
                    canRestore = await restoreRetainedVersionAccess(selectedManifest)
                }
                guard isCurrentRun(slug: slug, generation: generation) else { return }
                guard canRestore else {
                    setRecord(slug) {
                        $0.download?.state = .failed
                        $0.download?.reason = "The publisher's selected release could not be verified."
                    }
                    return
                }
            }
            guard let manifest = selectedManifest, manifest.offlineAccessUntil == nil || hasPublishedAccess(manifest)
            else {
                setRecord(slug) {
                    $0.download?.state = .failed
                    $0.download?.reason = "No offline file is published for this collection yet."
                }
                return
            }
            let installed =
                download.kind == "base" ? record.activeBase : download.locale.flatMap { record.activePacks[$0] }
            if installed == manifest.contentVersion {
                setRecord(slug) { $0.download = nil }
                return
            }
            guard OfflineModels.appVersion(appVersion, satisfiesMinimum: manifest.minAppVersion) else {
                setRecord(slug) {
                    $0.download?.state = .failed
                    $0.download?.reason = "Update Hadithly to download this collection."
                }
                return
            }
            let selectionIsCurrent = publisherSelectionVerified && download.contentVersion == manifest.contentVersion
            if download.kind == "base",
                let reason = baseUpdateBlock(
                    manifest, record: record, publisherSelectionVerified: selectionIsCurrent)
            {
                setRecord(slug) {
                    $0.download?.state = .failed
                    $0.download?.reason = reason
                }
                return
            }
            if manifest.contentVersion != download.contentVersion {
                if let partial = tmpURL(for: slug, record: record) {
                    try? fileManager.removeItem(at: partial)
                }
                download.contentVersion = manifest.contentVersion
                setRecord(slug) { $0.download = download }
            }
            await downloadBytes(slug: slug, download: download, manifest: manifest, generation: generation)
            guard isCurrentRun(slug: slug, generation: generation) else { return }
            // After a base run, chain a pending pack update when it targets the just-staged base.
            if download.kind == "base", let locale = download.locale ?? packLocaleHint(for: slug) {
                chainPackIfNeeded(slug: slug, locale: locale)
            }
        }
    }

    private func refreshDownloadManifests(
        download: OfflineDownloadRecord, slug: String, generation: Int
    ) async -> Bool {
        guard let manifestProvider else { return false }
        do {
            let locale = download.locale
            let response = try await OfflineModels.withFetchTimeout(seconds: Self.manifestTimeoutSeconds) {
                try await manifestProvider(locale)
            }
            guard isCurrentRun(slug: slug, generation: generation) else { return false }
            if download.kind == "base" {
                for manifest in response.bases { bases[manifest.collectionSlug] = manifest }
            } else {
                for manifest in response.packs {
                    packs[Self.packKey(slug: manifest.collectionSlug, locale: manifest.locale ?? "")] = manifest
                }
            }
        } catch {
            if isCurrentRun(slug: slug, generation: generation) {
                setRecord(slug) {
                    $0.download?.state = .failed
                    $0.download?.reason = "Could not reach the server. Try again when you are online."
                }
            }
            return false
        }
        return true
    }

    private func packLocaleHint(for slug: String) -> String? {
        packs.keys.first { $0.hasPrefix("\(slug)#") }.map { String($0.dropFirst(slug.count + 1)) }
    }

    private func chainPackIfNeeded(slug: String, locale: String) {
        let record = registry.record(for: slug)
        guard record.download == nil,
              let pack = packManifest(for: slug, locale: locale),
              record.activePacks[locale] != pack.contentVersion,
              pack.baseContentVersion == (record.stagedBase ?? record.activeBase)
        else { return }
        setRecord(slug) {
            $0.download = OfflineDownloadRecord(
                kind: "pack", contentVersion: pack.contentVersion, locale: locale,
                state: .queued, reason: nil, updatedAt: Date.now.timeIntervalSince1970
            )
        }
    }

    private func currentManifest(for slug: String, download: OfflineDownloadRecord) -> OfflineManifest? {
        if download.kind == "pack", let locale = download.locale {
            return packManifest(for: slug, locale: locale)
        }
        return bases[slug]
    }

    private func versionDir(for slug: String, kind: String, version: String, locale: String?) -> URL {
        let leaf = kind == "pack" ? "pack-\(locale ?? "unknown")" : "base"
        return rootURL.appendingPathComponent(slug, isDirectory: true)
            .appendingPathComponent(leaf, isDirectory: true)
            .appendingPathComponent(OfflineModels.directoryName(for: version), isDirectory: true)
    }

    private func tmpURL(for slug: String, record: OfflineCollectionRecord) -> URL? {
        guard let download = record.download else { return nil }
        return versionDir(for: slug, kind: download.kind, version: download.contentVersion, locale: download.locale)
            .appendingPathComponent("download.tmp")
    }

    private func downloadBytes(
        slug: String, download: OfflineDownloadRecord, manifest: OfflineManifest, generation: Int
    ) async {
        guard isCurrentRun(slug: slug, generation: generation) else { return }
        let dir = versionDir(for: slug, kind: download.kind, version: download.contentVersion, locale: download.locale)
        let tmp = dir.appendingPathComponent("download.tmp")
        let retained = (try? fileManager.attributesOfItem(atPath: tmp.path)[.size] as? Int64) ?? 0
        if let reason = storageError(for: manifest, retainedBytes: retained) {
            setRecord(slug) {
                $0.download?.state = .failed
                $0.download?.reason = reason
            }
            return
        }
        setRecord(slug) { $0.download?.state = .downloading }
        let key = Self.progressKey(slug: slug, kind: download.kind, locale: download.locale)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let url = URL(string: manifest.downloadUrl ?? "") else {
            if isCurrentRun(slug: slug, generation: generation) {
                setRecord(slug) {
                    $0.download?.state = .failed
                    $0.download?.reason = "The download link is invalid. Try again."
                }
            }
            return
        }
        do {
            let reportProgress: @Sendable (Double) -> Void = { [weak self] fraction in
                Task { @MainActor in
                    guard let self, self.isCurrentRun(slug: slug, generation: generation),
                        self.registry.record(for: slug).download?.state == .downloading
                    else { return }
                    self.progress[key] = fraction
                }
            }
            if let authorization = try await protectedAuthorization(
                manifest,
                permitted: ProtectedContentOrigin.permitsObject(
                    url.absoluteString, kind: "pack", digest: manifest.sha256))
            {
                try await URLSessionOfflineTransport().download(
                    from: url, to: tmp, byteSize: Int64(manifest.byteSize), authorization: authorization,
                    progress: reportProgress)
            } else {
                try await transport.download(
                    from: url, to: tmp, byteSize: Int64(manifest.byteSize), progress: reportProgress)
            }
            guard isCurrentRun(slug: slug, generation: generation) else { return }
            guard allowsPublishedAccount(manifest) else {
                pause(slug: slug)
                return
            }
            progress[key] = 1
            setRecord(slug) { $0.download?.state = .verifying }
            await verifyAndStage(slug: slug, download: download, manifest: manifest, tmp: tmp)
        } catch is CancellationError {
            if isCurrentRun(slug: slug, generation: generation) {
                setRecord(slug) { $0.download?.state = .paused }
            }
        } catch {
            if isCurrentRun(slug: slug, generation: generation) {
                analytics?.record(.offlineActivationResultFailed)
                setRecord(slug) {
                    $0.download?.state = .failed
                    $0.download?.reason = "The download was interrupted. Your installed copy still works."
                }
            }
        }
    }

    // MARK: - Verify, stage, activate, rollback

    private func stagedManifestURL(for slug: String, kind: String, version: String, locale: String?) -> URL {
        versionDir(for: slug, kind: kind, version: version, locale: locale)
            .appendingPathComponent("manifest.json")
    }

    private func stagedManifest(for slug: String, kind: String, version: String, locale: String? = nil)
        -> OfflineManifest?
    {
        guard
            let data = try? Data(
                contentsOf: stagedManifestURL(for: slug, kind: kind, version: version, locale: locale)),
            let manifest = try? JSONDecoder().decode(OfflineManifest.self, from: data)
        else { return nil }
        if version.hasPrefix("od2:"),
            manifest.collectionSlug != slug || manifest.contentVersion != version || manifest.kind != kind
                || manifest.locale != locale
        {
            return nil
        }
        return manifest
    }

    private func verifyAndStage(slug: String, download: OfflineDownloadRecord, manifest: OfflineManifest, tmp: URL) async {
        let record = registry.record(for: slug)
        let expectedBase = download.kind == "pack"
            ? (record.stagedBase ?? record.activeBase)
            : nil
        do {
            let bytes = try Data(contentsOf: tmp, options: .mappedIfSafe)
            try manifest.assertValid(for: bytes, expectedBaseContentVersion: expectedBase)
            var stagedBase: OfflineBaseDump?
            if download.kind == "base" {
                stagedBase = try verifiedBase(bytes, manifest: manifest)
                try Self.verifyDevelopmentRanges(in: bytes, manifest: manifest)
            } else {
                let pack = try JSONDecoder().decode(OfflineTranslationPack.self, from: bytes)
                let baseVersion = record.stagedBase ?? record.activeBase
                guard pack.baseContentVersion == baseVersion else {
                    throw OfflineDumpError.incompatiblePack("pack targets \(pack.baseContentVersion)")
                }
            }
            if manifest.offlineAccessUntil != nil, !hasPublishedAccess(manifest) {
                throw OfflineDumpError.missingLicense(manifest.license.sourceName)
            }
            let anchors = pendingAnchors(for: slug)
            if let stagedDump = stagedBase, let activeVersion = record.activeBase, !anchors.isEmpty {
                let ids = Set(stagedDump.hadiths.map(\.canonicalId))
                // Narrow coverage only when the installed bytes match the manifest.
                let installed = readBaseDump(slug: slug, version: activeVersion, verifyIntegrity: true)
                let coveredAnchors =
                    installed.map { anchors.intersection($0.hadiths.map(\.canonicalId)) } ?? anchors
                let missing = coveredAnchors.subtracting(ids)
                if !missing.isEmpty {
                    setRecord(slug) {
                        $0.download?.state = .failed
                        $0.download?.reason =
                            "The new file is missing \(missing.count) of your saved hadiths. Your copy stays active."
                        $0.stagedBase = nil
                    }
                    try? fileManager.removeItem(at: tmp)
                    return
                }
            }
            if download.kind == "base", isRetainedProtectedVersion(manifest, record: record) {
                let refreshed = await refreshPublishedManifest(slug)
                let current = registry.record(for: slug)
                guard !Task.isCancelled, current.download == record.download else { return }
                guard refreshed, publishedManifests[slug] == manifest, hasPublishedAccess(manifest) else {
                    setRecord(slug) {
                        $0.download?.state = .failed
                        $0.download?.reason = "The publisher's selected release could not be verified."
                    }
                    return
                }
            }
            let dir = versionDir(
                for: slug, kind: download.kind, version: download.contentVersion, locale: download.locale)
            let finalName = download.kind == "base" ? "dump.json" : "pack.json"
            let final = dir.appendingPathComponent(finalName)
            if fileManager.fileExists(atPath: final.path) {
                _ = try fileManager.replaceItemAt(final, withItemAt: tmp)
            } else {
                try fileManager.moveItem(at: tmp, to: final)
            }
            let manifestData = try JSONEncoder().encode(manifest)
            try manifestData.write(
                to: stagedManifestURL(
                    for: slug, kind: download.kind, version: download.contentVersion, locale: download.locale),
                options: .atomic
            )
            setRecord(slug) {
                if download.kind == "base" {
                    $0.stagedBase = download.contentVersion
                } else if let locale = download.locale {
                    $0.stagedPacks[locale] = download.contentVersion
                }
                $0.download = nil
            }
            activateStaged(slug: slug)
        } catch let error as OfflineDumpError {
            setRecord(slug) {
                $0.download?.state = .failed
                switch error {
                case .checksumMismatch: $0.download?.reason = "The file failed its checksum. Your installed copy still works."
                case .unsupportedSchema: $0.download?.reason = "This file needs a newer Hadithly. Update the app and try again."
                case .incompatiblePack: $0.download?.reason = "This translation does not match the installed Arabic file."
                case .missingLicense, .unlicensedSource: $0.download?.reason = "This file's license could not be verified."
                case .badReference: $0.download?.reason = "This file failed validation. Your installed copy still works."
                }
            }
            try? fileManager.removeItem(at: tmp)
        } catch {
            setRecord(slug) {
                $0.download?.state = .failed
                $0.download?.reason = "This file failed validation. Your installed copy still works."
            }
            try? fileManager.removeItem(at: tmp)
        }
    }

    private static func verifyDevelopmentRanges(in bytes: Data, manifest: OfflineManifest) throws {
        for chunk in manifest.chunks {
            guard let record = chunk.packRecord else { continue }
            let range = record.offset..<record.offset + record.byteSize
            guard OfflineDumpValidation.sha256Hex(bytes[range]) == record.sha256,
                let row = try? JSONDecoder().decode(OfflineDumpHadith.self, from: bytes[range]),
                row.canonicalId == chunk.canonicalId, row.providerHadithId == chunk.number,
                row.collectionSlug == manifest.collectionSlug, manifest.permitsReleaseEditions(in: row)
            else {
                throw OfflineDumpError.badReference("installed passage index")
            }
        }
    }

    /// Anchors the UI supplies for the migration check (Saved canonical ids
    /// + R1 position anchors). Empty means "no user data to protect".
    private var anchorProviders: [String: () -> Set<String>] = [:]

    func setAnchorProvider(for slug: String, provider: @escaping () -> Set<String>) {
        anchorProviders[slug] = provider
    }

    private func pendingAnchors(for slug: String) -> Set<String> {
        if isPublishedCollection(slug), let publishedAnchorProvider { return publishedAnchorProvider(slug) }
        return anchorProviders[slug]?() ?? []
    }

    /// Flips the active pointer to the staged version. The previous version
    /// stays on disk for rollback; older generations are pruned.
    func activateStaged(slug: String) {
        var record = registry.record(for: slug)
        let hadStaged = record.stagedBase != nil || !record.stagedPacks.isEmpty
        let previousBase = record.activeBase
        if let staged = record.stagedBase {
            if staged.hasPrefix("od2:") {
                guard let manifest = stagedManifest(for: slug, kind: "base", version: staged),
                    manifest.restrictedToAccount != true || hasPublishedAccess(manifest)
                else { return }
            }
            if staged.hasPrefix("od1:") || slug == DevelopmentContent.slug || bases[slug]?.schemaVersion == 2 {
                record.previousBase = previousBase
            }
            record.activeBase = staged
            if let manifest = bases[slug], manifest.contentVersion == staged {
                record.activeBaseGeneratedAt = manifest.generatedAt
            } else if let manifest = stagedManifest(for: slug, kind: "base", version: staged) {
                record.activeBaseGeneratedAt = manifest.generatedAt
            }
            record.stagedBase = nil
            dumpCache.removeValue(forKey: slug)
        }
        for (locale, version) in record.stagedPacks {
            record.activePacks[locale] = version
            packCache.removeValue(forKey: "\(slug)#\(locale)")
        }
        record.stagedPacks = [:]
        let oldRegistry = registry
        registry.collections[slug] = record
        guard saveRegistry() else {
            registry = oldRegistry
            return
        }
        // Keep the previous version on disk for rollback; only generations
        // older than both are pruned.
        var keep = [record.activeBase].compactMap { $0 }
        if let previous = previousBase, previous != record.activeBase {
            keep.append(previous)
        }
        prune(slug: slug, keeping: keep)
        if hadStaged {
            analytics?.record(previousBase == nil ? .offlineActivationResultActivated : .offlineActivationResultUpdated)
            analytics?.flush()
        }
    }

    /// Rollback is a pointer flip back to the retained previous version.
    /// Used when post-activation reads prove the new bytes unreadable.
    @discardableResult
    func rollback(slug: String, to version: String) -> Bool {
        if version.hasPrefix("od2:") {
            guard let manifest = stagedManifest(for: slug, kind: "base", version: version),
                manifest.restrictedToAccount != true || hasPublishedAccess(manifest)
            else { return false }
        }
        let dir = versionDir(for: slug, kind: "base", version: version, locale: nil)
        guard fileManager.fileExists(atPath: dir.appendingPathComponent("dump.json").path) else { return false }
        setRecord(slug) {
            $0.activeBase = version
            $0.stagedBase = nil
        }
        dumpCache.removeValue(forKey: slug)
        return true
    }

    private func prune(slug: String, keeping: [String]) {
        let baseRoot = rootURL.appendingPathComponent(slug, isDirectory: true).appendingPathComponent("base", isDirectory: true)
        guard let versions = try? fileManager.contentsOfDirectory(at: baseRoot, includingPropertiesForKeys: nil) else { return }
        let keepDirs = Set(keeping.map(OfflineModels.directoryName(for:)))
        for versionURL in versions where versionURL.hasDirectoryPath {
            if !keepDirs.contains(versionURL.lastPathComponent) {
                try? fileManager.removeItem(at: versionURL)
            }
        }
    }

    // MARK: - Reader fallback (offline-tolerant, read-first)

    struct ReaderSnapshot: Sendable {
        fileprivate let dump: OfflineBaseDump
        var version: String { dump.contentVersion }

        func volume(for number: String) -> String? {
            guard let row = dump.hadiths.first(where: { $0.providerHadithId == number }) else { return nil }
            return row.volumeId ?? "1"
        }

        func search(_ text: String, limit: Int) -> [EnglishSearchResult] {
            var hits: [EnglishSearchResult] = []
            for row in dump.hadiths {
                guard let english = row.englishText, english.localizedCaseInsensitiveContains(text) else { continue }
                hits.append(
                    .init(
                        hadithId: row.canonicalId, canonicalId: row.canonicalId, collectionSlug: dump.collectionSlug,
                        providerHadithId: row.providerHadithId, referenceDisplay: row.referenceDisplay,
                        snippet: String(english.prefix(180))))
                if hits.count == limit { break }
            }
            return hits
        }
    }

    #if DEBUG
    @ObservationIgnored var snapshotBytes: @Sendable (URL, Int) async throws -> Data = { url, size in
        try await URLSessionOfflineTransport.fetchBoundedArtifact(from: url, decodedSize: size)
    }

    func developmentReaderSnapshot(slug: String) async throws -> ReaderSnapshot? {
        let origin = "https://festive-cobra-664.eu-west-1.convex.cloud"
        guard probeBaseURL?.absoluteString == origin, let manifestProvider,
            ReaderModels.collections.contains(where: { $0.slug == slug }),
            !isCollectionActive(slug), !isLayeredCollection(slug), !isPublishedCollection(slug)
        else { return nil }
        let catalog = try await OfflineModels.withFetchTimeout(seconds: 5) { try await manifestProvider(nil) }
        guard let manifest = catalog.bases.first(where: { $0.collectionSlug == slug }),
            manifest.schemaVersion == 1, manifest.kind == "base", manifest.restrictedToAccount != true,
            manifest.protectedAccountSubject == nil, manifest.license.permitsOfflineUse,
            manifest.license.sourceKey == "sunnah_now",
            OfflineModels.appVersion(appVersion, satisfiesMinimum: manifest.minAppVersion),
            let size = Int(exactly: manifest.byteSize), (1...9_000_000).contains(size),
            let source = manifest.downloadUrl, let url = URL(string: source),
            source == origin + "/api/storage/" + url.lastPathComponent, !url.lastPathComponent.isEmpty
        else { return nil }
        try Task.checkCancellation()
        let bytes = try await snapshotBytes(url, size)
        return try await Self.verifySnapshot(bytes, manifest: manifest)
    }

    private nonisolated static func verifySnapshot(_ bytes: Data, manifest: OfflineManifest) async throws
        -> ReaderSnapshot
    {
        try Task.checkCancellation()
        try manifest.assertValid(for: bytes)
        let dump = try JSONDecoder().decode(OfflineBaseDump.self, from: bytes)
        guard dump.schemaVersion == 1, dump.collectionSlug == manifest.collectionSlug,
            dump.contentVersion == manifest.contentVersion, dump.license == manifest.license,
            dump.generatedAt == manifest.generatedAt, !dump.hadiths.isEmpty,
            Set(dump.hadiths.map(\.canonicalId)).count == dump.hadiths.count,
            dump.hadiths.allSatisfy({ $0.provider == "sunnah_now" })
        else { throw OfflineDumpError.badReference("Reader snapshot") }
        return ReaderSnapshot(dump: dump)
    }
    #endif

    func loadActiveDump(slug: String) -> OfflineBaseDump? {
        if slug == DevelopmentContent.slug, developmentManifest == nil { return nil }
        let record = registry.record(for: slug)
        guard let version = record.activeBase else { return nil }
        if version.hasPrefix("od2:") {
            guard let manifest = stagedManifest(for: slug, kind: "base", version: version),
                manifest.restrictedToAccount != true || hasPublishedAccess(manifest)
            else { return nil }
        }
        if let cached = dumpCache[slug] { return cached }
        let dump: OfflineBaseDump?
        if version.hasPrefix("od1:") {
            guard let active = stagedManifest(for: slug, kind: "base", version: version),
                active.schemaVersion == 1, active.kind == "base", active.collectionSlug == slug,
                active.contentVersion == version, active.license.permitsOfflineUse
            else { return nil }
            dump = verifiedLegacyDump(active) ?? recoverLegacyBase(record, from: active)
        } else {
            dump = readBaseDump(slug: slug, version: version)
            if dump == nil, slug == DevelopmentContent.slug { return recoverDevelopmentPack(excluding: version) }
        }
        dumpCache[slug] = dump
        return dump
    }

    private func verifiedLegacyDump(_ manifest: OfflineManifest) -> OfflineBaseDump? {
        let dir = versionDir(for: manifest.collectionSlug, kind: "base", version: manifest.contentVersion, locale: nil)
        guard let bytes = try? Data(contentsOf: dir.appendingPathComponent("dump.json")),
            (try? manifest.assertValid(for: bytes)) != nil,
            let dump = try? verifiedBase(bytes, manifest: manifest),
            dump.collectionSlug == manifest.collectionSlug, dump.contentVersion == manifest.contentVersion,
            dump.license == manifest.license
        else { return nil }
        return dump
    }

    private func recoverLegacyBase(
        _ record: OfflineCollectionRecord, from active: OfflineManifest
    ) -> OfflineBaseDump? {
        let slug = active.collectionSlug
        guard let version = record.previousBase, version != active.contentVersion, version.hasPrefix("od1:"),
            let previous = stagedManifest(for: slug, kind: "base", version: version),
            previous.schemaVersion == 1, previous.kind == "base", previous.collectionSlug == slug,
            previous.contentVersion == version, previous.license == active.license,
            let dump = verifiedLegacyDump(previous)
        else { return nil }
        setRecord(slug) {
            $0.activeBase = version
            $0.activeBaseGeneratedAt = previous.generatedAt
            $0.previousBase = nil
        }
        return dump
    }

    private func readBaseDump(slug: String, version: String, verifyIntegrity: Bool = false) -> OfflineBaseDump? {
        let url = versionDir(for: slug, kind: "base", version: version, locale: nil).appendingPathComponent("dump.json")
        let authorization = version.hasPrefix("od2:") ? stagedManifest(for: slug, kind: "base", version: version) : nil
        if version.hasPrefix("od2:") && authorization == nil { return nil }
        if let authorization, authorization.restrictedToAccount == true, !hasPublishedAccess(authorization) {
            return nil
        }
        guard let bytes = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        if verifyIntegrity || slug == DevelopmentContent.slug {
            guard let manifest = stagedManifest(for: slug, kind: "base", version: version),
                manifest.kind == "base", manifest.collectionSlug == slug, manifest.contentVersion == version,
                (try? manifest.assertValid(for: bytes)) != nil
            else { return nil }
            return try? verifiedBase(bytes, manifest: manifest)
        }
        return try? JSONDecoder().decode(OfflineBaseDump.self, from: bytes)
    }

    private func recoverDevelopmentPack(excluding version: String) -> OfflineBaseDump? {
        let slug = DevelopmentContent.slug
        guard let previousVersion = registry.record(for: slug).previousBase, previousVersion != version,
            let previous = readBaseDump(slug: slug, version: previousVersion)
        else { return nil }
        setRecord(slug) {
            $0.activeBase = previous.contentVersion
            $0.activeBaseGeneratedAt = previous.generatedAt
            $0.previousBase = nil
        }
        dumpCache[slug] = previous
        return previous
    }

    func loadActivePack(slug: String, locale: String) -> OfflineTranslationPack? {
        let key = "\(slug)#\(locale)"
        if let cached = packCache[key] { return cached }
        guard let version = registry.record(for: slug).activePacks[locale] else { return nil }
        let url = versionDir(for: slug, kind: "pack", version: version, locale: locale).appendingPathComponent("pack.json")
        guard let data = try? Data(contentsOf: url),
              let pack = try? JSONDecoder().decode(OfflineTranslationPack.self, from: data)
        else { return nil }
        packCache[key] = pack
        return pack
    }

    func translation(for canonicalId: String, slug: String, locale: String) -> String? {
        // Version 1 packs cannot preserve per-entry rights or revocation identity.
        // E3 blocks their manifests; E4 also blocks previously installed bytes.
        nil
    }

    func offlineHadith(canonicalId: String, slug: String, locale: String?) -> ReaderHadith? {
        guard let dump = loadActiveDump(slug: slug),
              let row = dump.hadiths.first(where: { $0.canonicalId == canonicalId })
        else { return nil }
        return readerHadith(from: row, packContent: locale.flatMap { translation(for: canonicalId, slug: slug, locale: $0) })
    }

    func readerHadith(from row: OfflineDumpHadith, packContent: String?, savedHadithId: String? = nil) -> ReaderHadith {
        let introduction =
            row.provider == "sunnah_now" && row.collectionSlug == "muslim"
            && (row.providerHadithId == "0" || (row.volumeId == "1" && row.chapterId == "0"))
            && row.authenticity.kind == "collection_scope"
        return ReaderHadith(
            _id: savedHadithId ?? row.canonicalId,
            provider: row.provider,
            canonicalId: row.canonicalId,
            providerHadithId: row.providerHadithId,
            collectionSlug: row.collectionSlug,
            volumeId: row.volumeId,
            chapterId: row.chapterId,
            arabicText: row.arabicText,
            englishText: packContent ?? row.englishText,
            narrator: row.narrator,
            narratorAr: row.narratorAr,
            referenceDisplay: row.referenceDisplay,
            collectionName: row.collectionName,
            chapterName: row.chapterName,
            authenticity: ReaderAuthenticity(
                kind: introduction ? "unverified" : row.authenticity.kind,
                normalizedGrade: introduction ? nil : row.authenticity.normalizedGrade,
                claimScope: introduction ? "none" : row.authenticity.claimScope,
                sourceLabel: introduction ? "Authenticity not verified" : row.authenticity.sourceLabel,
                sourceName: row.authenticity.sourceName,
                sourceUrl: row.authenticity.sourceUrl,
                verificationMethod: introduction ? "unavailable" : row.authenticity.verificationMethod
            ),
            sourceEditions: row.sourceEditions
        )
    }

    private func orderedRows(_ rows: [OfflineDumpHadith]) -> [OfflineDumpHadith] {
        let usesSourceChapters = rows.allSatisfy {
            $0.provider == "sunnah_now" && $0.chapterId.flatMap(Int.init) != nil
        }
        return rows.sorted { left, right in
            if usesSourceChapters, let lhs = left.chapterId.flatMap(Int.init),
                let rhs = right.chapterId.flatMap(Int.init), lhs != rhs
            {
                return lhs < rhs
            }
            return OfflineModels.compareProviderHadithIds(left.providerHadithId, right.providerHadithId)
        }
    }

    /// Offline page with the same content-sized chunking as the server, over
    /// dotted-id-ordered volume hadiths. R1 positions restore by semantic
    /// anchor, so approximate page numbers never strand the reader.
    func offlinePage(
        slug: String, volumeId: String?, page: Int, locale: String?, targetHadith: String? = nil,
        snapshot: ReaderSnapshot? = nil
    ) -> ReaderPageResult? {
        guard let dump = snapshot?.dump ?? loadActiveDump(slug: slug), dump.collectionSlug == slug else { return nil }
        let matched = dump.hadiths.filter { volumeId == nil || ($0.volumeId ?? "1") == volumeId }
        let rows =
            if volumeId == nil {
                matched.sorted { OfflineModels.compareProviderHadithIds($0.providerHadithId, $1.providerHadithId) }
            } else {
                orderedRows(matched)
            }
        guard !rows.isEmpty else { return nil }
        let chunks = OfflineModels.chunkHadiths(
            rows,
            arabicText: \.arabicText,
            englishText: { $0.englishText },
            narrator: { $0.narrator },
            narratorAr: { $0.narratorAr }
        )
        let index: Int
        if let targetHadith {
            guard let targetIndex = chunks.firstIndex(where: { chunk in
                chunk.contains { $0.providerHadithId == targetHadith }
            }) else { return nil }
            index = targetIndex
        } else {
            index = max(0, min(page, chunks.count - 1))
        }
        let items = chunks[index].map { row in
            readerHadith(
                from: row,
                packContent: locale.flatMap { l in translation(for: row.canonicalId, slug: slug, locale: l) }
            )
        }
        // contentVersion/pageKey stay nil so R1 positions record "legacy":
        // offline chunking is approximate (not the server's cv1 versions),
        // and restoration resolves semantically through the exact
        // canonical anchor. Claiming the dump's od1: version here crashed
        // position saves against the R1 wire contract on device.
        return ReaderPageResult(
            items: items, page: index + 1, pageSize: items.count,
            totalPages: chunks.count, hasMore: index + 1 < chunks.count,
            contentVersion: nil, paginationVersion: 1, pageKey: nil
        )
    }

    /// Outline synthesized from the dump's own volume ids and counts. Titles
    /// fall back to the volume id: Hadithly never invents chapter names, and
    /// Offline Contents uses the display names and references retained with verified rows.
    func offlineOutline(slug: String, snapshot: ReaderSnapshot? = nil) -> CollectionOutlineResult? {
        guard let dump = snapshot?.dump ?? loadActiveDump(slug: slug), dump.collectionSlug == slug else { return nil }
        let groups = Dictionary(grouping: dump.hadiths) { $0.volumeId ?? "1" }
        var seen = Set<String>()
        let order = dump.hadiths.map { $0.volumeId ?? "1" }.filter { seen.insert($0).inserted }
        let volumes = order.compactMap { volume -> OutlineVolume? in
            guard let rows = groups[volume] else { return nil }
            let labels = rows.compactMap { $0.providerHadithId.split(separator: ".").first.flatMap { Int($0) } }
            let ordered = orderedRows(rows)
            let grouped = Dictionary(grouping: ordered, by: \.chapterId)
            var seenChapters = Set<String>()
            let chapters = ordered.compactMap { row -> OutlineChapter? in
                guard let chapter = row.chapterId, seenChapters.insert(chapter).inserted,
                    let members = grouped[chapter],
                    let title = members.compactMap(\.chapterName).first(where: { !$0.isEmpty })
                        ?? members.compactMap(\.bookName).first(where: { !$0.isEmpty })
                else { return nil }
                let arabic = members.compactMap(\.bookName).first(where: { !$0.isEmpty && $0 != title })
                return OutlineChapter(
                    chapterId: chapter, title: title, arabicTitle: arabic,
                    hadithCount: members.count, firstProviderHadithId: row.providerHadithId)
            }
            return OutlineVolume(
                volumeId: volume, title: volume, hadithCount: rows.count, chapters: chapters,
                minProviderHadithId: labels.min().map { String($0) },
                maxProviderHadithId: labels.max().map { String($0) }
            )
        }
        return CollectionOutlineResult(volumes: volumes)
    }

    func isCollectionActive(_ slug: String) -> Bool {
        registry.record(for: slug).activeBase != nil
    }
}
