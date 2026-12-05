import Foundation

enum OfflineDownloadState: String, Codable, Equatable, Sendable {
    case queued
    case downloading
    case paused
    case verifying
    case failed
}

struct OfflineDownloadRecord: Codable, Equatable, Sendable {
    var kind: String
    var contentVersion: String
    var locale: String?
    var state: OfflineDownloadState
    var reason: String?
    var updatedAt: Double
    var protectedAccountSubject: String? = nil
}

struct OfflineCollectionRecord: Codable, Equatable, Sendable {
    var activeBase: String?
    var activeBaseGeneratedAt: Double?
    var previousBase: String? = nil
    var activePacks: [String: String]
    var stagedBase: String?
    var stagedPacks: [String: String]
    var download: OfflineDownloadRecord?
}

struct OfflineRegistry: Codable, Equatable, Sendable {
    static let currentVersion = 1.0

    var version: Double
    var wifiOnly: Bool
    var lastManifestCheck: Double?
    var collections: [String: OfflineCollectionRecord]

    static func empty() -> OfflineRegistry {
        OfflineRegistry(version: currentVersion, wifiOnly: true, lastManifestCheck: nil, collections: [:])
    }

    func record(for slug: String) -> OfflineCollectionRecord {
        collections[slug] ?? OfflineCollectionRecord(
            activeBase: nil, activeBaseGeneratedAt: nil,
            activePacks: [:], stagedBase: nil, stagedPacks: [:], download: nil
        )
    }
}

enum OfflineCollectionStatus: Equatable, Sendable {
    case notInstalled
    case queued(progress: Double)
    case downloading(progress: Double)
    case paused(progress: Double)
    case verifying
    case failed(reason: String)
    case active(version: String, updateAvailable: Bool, stalePack: Bool)
    case appUpdateRequired(minVersion: String)
}

enum OfflineModels {
    static func directoryName(for contentVersion: String) -> String {
        contentVersion.replacingOccurrences(of: ":", with: "-")
    }

    static func compareProviderHadithIds(_ left: String, _ right: String) -> Bool {
        let lParts = left.split(separator: ".").compactMap { Int($0) }
        let rParts = right.split(separator: ".").compactMap { Int($0) }
        for index in 0 ..< max(lParts.count, rParts.count) {
            let l = index < lParts.count ? lParts[index] : 0
            let r = index < rParts.count ? rParts[index] : 0
            if l != r { return l < r }
        }
        return false
    }

    static func chunkHadiths<T>(
        _ items: [T],
        arabicText: (T) -> String,
        englishText: (T) -> String?,
        narrator: (T) -> String?,
        narratorAr: (T) -> String?
    ) -> [[T]] {
        let maxItems = 10
        let maxChars = 5200
        var pages: [[T]] = []
        var current: [T] = []
        var currentChars = 0
        for item in items {
            let itemChars = arabicText(item).count + (englishText(item)?.count ?? 0)
                + (narrator(item)?.count ?? 0) + (narratorAr(item)?.count ?? 0)
            if !current.isEmpty, current.count >= maxItems || currentChars + itemChars > maxChars {
                pages.append(current)
                current = []
                currentChars = 0
            }
            current.append(item)
            currentChars += itemChars
        }
        if !current.isEmpty { pages.append(current) }
        return pages
    }

    static func compareAppVersions(_ left: String, _ right: String) -> ComparisonResult {
        let lParts = left.split(separator: ".").map { Int($0) ?? 0 }
        let rParts = right.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0 ..< max(lParts.count, rParts.count) {
            let l = index < lParts.count ? lParts[index] : 0
            let r = index < rParts.count ? rParts[index] : 0
            if l < r { return .orderedAscending }
            if l > r { return .orderedDescending }
        }
        return .orderedSame
    }

    static func appVersion(_ current: String, satisfiesMinimum minimum: String) -> Bool {
        compareAppVersions(current, minimum) != .orderedAscending
    }

    static func format(bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return "\(bytes / 1024) KB" }
        return String(format: "%.1f MB", Double(bytes) / 1024 / 1024)
    }

    static func withFetchTimeout<T: Sendable>(
        seconds: Double,
        work: @Sendable @escaping () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw OfflineFetchTimeout.timedOut
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else {
                throw OfflineFetchTimeout.timedOut
            }
            return first
        }
    }
}

enum OfflineFetchTimeout: Error {
    case timedOut
}

struct OfflineTranslationOverlayResponse: Decodable, Sendable {
    enum State: String, Decodable, Sendable { case unavailable, absent, unchanged, changed, ready }
    let state: State
    let version: String?
    let payload: String?
}

struct InstalledTranslationOverlay: Decodable, Sendable {
    struct Translation: Decodable, Sendable {
        let canonicalId: String
        let revisionId: String
        let originalRevision: String
        let kind: String
        let content: String
    }

    static let maxBytes = 512 * 1024
    let schemaVersion: Int
    let collectionSlug: String
    let contentVersion: String
    let locale: String
    let offlineAccessUntil: Double
    let translations: [Translation]

    static func verified(_ bytes: Data, version: String, manifest: OfflineManifest, locale: String) throws -> Self {
        let availableIDs = Set(manifest.chunks.map(\.canonicalId))
        guard bytes.count <= maxBytes, OfflineDumpValidation.sha256Hex(bytes) == version,
            let deadline = manifest.offlineAccessUntil
        else { throw OfflineDownloadError.noData }
        let overlay = try JSONDecoder().decode(Self.self, from: bytes)
        guard overlay.schemaVersion == 1, overlay.collectionSlug == manifest.collectionSlug,
            overlay.contentVersion == manifest.contentVersion, overlay.locale == locale,
            overlay.offlineAccessUntil > Date().timeIntervalSince1970 * 1000, overlay.offlineAccessUntil <= deadline,
            (1...48).contains(overlay.translations.count),
            Set(overlay.translations.map(\.canonicalId)).count == overlay.translations.count,
            overlay.translations.allSatisfy({
                availableIDs.contains($0.canonicalId) && !$0.revisionId.isEmpty
                    && ($0.kind == "gemini_ai" || $0.kind == "community") && !$0.content.isEmpty
            })
        else { throw OfflineDownloadError.noData }
        return overlay
    }
}
