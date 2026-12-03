import Foundation

enum DevelopmentContent {
    static let slug = "hadeethenc-pilot"
    static let name = "HadeethEnc · Curated pilot"
    static let referenceOrigin = "http://127.0.0.1:8746"
    static let rightsId = "hadeethenc-free-pilot-2026-11-29"

    static func outline(_ count: Int, name: String) -> CollectionOutlineResult {
        CollectionOutlineResult(volumes: [
            OutlineVolume(volumeId: "1", title: name, firstChapterTitle: nil, hadithCount: count, chapters: [])
        ])
    }

    static func page(_ hadith: ReaderHadith, at index: Int, manifest: OfflineManifest) -> ReaderPageResult {
        let hash = manifest.contentVersion.dropFirst(4)
        return ReaderPageResult(
            items: [hadith], page: index + 1, pageSize: 1, totalPages: manifest.chunks.count,
            hasMore: index + 1 < manifest.chunks.count, contentVersion: "cv1:\(hash)",
            paginationVersion: 1, pageKey: "pg1:\(manifest.chunks[index].sha256)"
        )
    }

    static func isLocalBackend(_ url: URL?) -> Bool {
        url?.scheme == "http" && (url?.host == "127.0.0.1" || url?.host == "localhost")
    }

    static func objectOrigin(_ value: String?, kind: String, hash: String) -> String? {
        guard let value, let url = URLComponents(string: value),
            url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
            url.percentEncodedPath == "/\(kind)-\(hash).json",
            let host = url.host, let scheme = url.scheme,
            scheme == "https" || (scheme == "http" && host == "127.0.0.1" && url.port == 8745)
        else { return nil }
        return "\(scheme)://\(host)" + (url.port.map { ":\($0)" } ?? "")
    }
}

struct DevelopmentContentIndex: Codable, Equatable, Sendable {
    struct Entry: Decodable {
        let number: String
        let canonicalId: String
        let byteSize: Int
        let sha256: String
        let savedHadithId: String?
        let packRecord: DevelopmentPackRecord?
    }

    let sha256: String
    let byteSize: Int
    let count: Int
    let downloadUrl: String
}

struct DevelopmentSavedReferences: Codable, Equatable, Sendable {
    struct Payload: Decodable {
        let indexSHA256: String
        let ids: [String]
    }

    let sha256: String
    let byteSize: Int
    let downloadUrl: String

    private var isLegacyLoopback: Bool {
        downloadUrl == "\(DevelopmentContent.referenceOrigin)/references-\(sha256).json"
    }

    private var storageURL: URLComponents? {
        guard let url = URLComponents(string: downloadUrl),
            url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
            url.host != nil,
            url.scheme == "https" || DevelopmentContent.isLocalBackend(url.url),
            url.percentEncodedPath.wholeMatch(of: /^\/api\/storage\/[A-Za-z0-9_-]{20,}$/) != nil
        else { return nil }
        return url
    }

    var isValid: Bool {
        hasValidReceipt && (isLegacyLoopback || storageURL != nil)
    }

    var hasValidReceipt: Bool { (1...300_000).contains(byteSize) && OfflineDumpValidation.validSHA256(sha256) }

    func isAllowed(on controlPlane: URL?) -> Bool {
        if isLegacyLoopback { return DevelopmentContent.isLocalBackend(controlPlane) }
        guard let controlPlane, let url = storageURL else { return false }
        return url.scheme == controlPlane.scheme && url.host == controlPlane.host && url.port == controlPlane.port
    }

    func ids(from bytes: Data, for index: DevelopmentContentIndex) throws -> [String] {
        guard bytes.count == byteSize, OfflineDumpValidation.sha256Hex(bytes) == sha256 else {
            throw OfflineDumpError.checksumMismatch("Saved references")
        }
        let payload = try JSONDecoder().decode(Payload.self, from: bytes)
        guard payload.indexSHA256 == index.sha256, payload.ids.count == index.count,
            Set(payload.ids).count == index.count,
            payload.ids.allSatisfy({ $0.wholeMatch(of: /^[a-z0-9]{20,64}$/) != nil })
        else { throw OfflineDumpError.badReference("Saved references") }
        return payload.ids
    }
}

struct DevelopmentContentLocale: Codable, Equatable, Sendable {
    let locale: String
    let version: String
    let count: Int
}

struct PublishedContentCollection: Codable, Equatable, Sendable {
    let collectionSlug: String
    let collectionName: String
    let contentVersion: String
    let passageCount: Int
    let byteSize: Double
    let offlineAccessUntil: Double
    let locales: [DevelopmentContentLocale]
    var protectedAccountSubject: String? = nil

    var isAvailable: Bool {
        OfflineDumpValidation.validCollectionSlug(collectionSlug)
            && Date.now.timeIntervalSince1970 * 1_000 < offlineAccessUntil
    }
}

struct PublishedContentCatalog: Decodable, Sendable {
    let items: [PublishedContentCollection]
    let next: String?
}

struct PublishedContentProvider: Sendable {
    let catalog: @Sendable (String?) async throws -> PublishedContentCatalog
    let manifest: @Sendable (String) async throws -> OfflineManifest?
    let installedAccess: @Sendable (String, String) -> AsyncThrowingStream<InstalledContentAccess?, Error>
    var translationOverlay:
        (@Sendable (String, String, String, String?) async throws -> OfflineTranslationOverlayResponse)? = nil
    var accountSubject: (@MainActor @Sendable () -> String?)? = nil
    var accountToken: (@MainActor @Sendable (String) async throws -> String?)? = nil
}

enum ProtectedContentOrigin {
    private static let worker = "https://content-dev.hadithly.app"

    static func permitsObject(_ url: String, kind: String, digest: String) -> Bool {
        DevelopmentContent.objectOrigin(url, kind: kind, hash: digest) == worker
    }

    static func permitsSaved(_ value: String, deployment: URL?, slug: String, version: String) -> Bool {
        guard let deployment, deployment.scheme == "https", deployment.port == nil,
            let cloudHost = deployment.host, cloudHost.hasSuffix(".convex.cloud"),
            let url = URLComponents(string: value), url.scheme == "https", url.port == nil,
            url.user == nil, url.password == nil, url.fragment == nil,
            url.host == cloudHost.dropLast(".cloud".count) + ".site",
            url.percentEncodedPath == "/content/v2/saved", let query = url.queryItems, query.count == 2
        else { return false }
        return query.contains(.init(name: "collectionSlug", value: slug))
            && query.contains(.init(name: "contentVersion", value: version))
    }
}

struct ContentReleaseEdition: Codable, Equatable, Sendable {
    let locale: String
    let edition: String
    let version: String
    let snapshotSHA256: String
    let count: Int

    func permits(_ translation: PublisherEdition, rightsId: String) -> Bool {
        translation.source.edition == edition && translation.source.version == version
            && translation.source.snapshotSHA256 == snapshotSHA256
            && translation.isValid(locale: locale, rightsId: rightsId)
    }
}

struct InstalledContentAccess: Codable, Equatable, Sendable {
    let indexSHA256: String
    let packSHA256: String
    let offlineAccessUntil: Double

    func matches(_ manifest: OfflineManifest) -> Bool {
        indexSHA256 == manifest.index?.sha256 && packSHA256 == manifest.sha256
            && offlineAccessUntil == manifest.offlineAccessUntil
    }
}

struct DevelopmentPackRecord: Codable, Equatable, Sendable {
    let offset: Int
    let byteSize: Int
    let sha256: String

    func isValid(packSize: Double) -> Bool {
        offset >= 0 && (1...256_000).contains(byteSize)
            && Double(offset) + Double(byteSize) <= packSize
            && OfflineDumpValidation.validSHA256(sha256)
    }
}

struct DevelopmentContentChunk: Codable, Equatable, Sendable {
    let number: String
    let canonicalId: String
    let byteSize: Int
    let sha256: String
    let downloadUrl: String
    let savedHadithId: String?
    let packRecord: DevelopmentPackRecord?
}

struct PublisherEdition: Codable, Equatable, Sendable {
    struct Source: Codable, Equatable, Sendable {
        let publisher: String
        let edition: String
        let version: String
        let collection: String
        let number: String
        let url: String
        let snapshotUrl: String
        let snapshotSHA256: String

        var label: String { "\(publisher) \(version)" }
    }

    struct Rights: Codable, Equatable, Sendable {
        let id: String
        let display: Bool
        let offline: Bool
        let freeAccess: Bool
        let terms: String
        let policy: String
    }

    struct Grade: Codable, Equatable, Sendable {
        let scope: String
        let label: String
        let attributedTo: String
    }

    let text: String?
    let source: Source
    let rights: Rights
    let grades: [Grade]

    func isValid(locale: String, rightsId: String) -> Bool {
        locale.wholeMatch(of: /^[a-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$/) != nil
            && [source.publisher, source.edition, source.collection, source.number, source.version].allSatisfy {
                !$0.isEmpty
            }
            && [source.url, source.snapshotUrl, rights.terms, rights.policy].allSatisfy {
                guard let url = URL(string: $0) else { return false }
                return url.scheme == "https" && url.host != nil
            }
            && OfflineDumpValidation.validSHA256(source.snapshotSHA256)
            && rights.id == rightsId && rights.display && rights.offline && rights.freeAccess
            && !grades.isEmpty
            && grades.allSatisfy {
                !$0.scope.isEmpty && !$0.label.isEmpty && !$0.attributedTo.isEmpty
            }
            && (locale == "ar" ? text == nil : text?.isEmpty == false)
    }

    func translation(canonicalId: String) -> ReaderTranslation? {
        guard let text else { return nil }
        return ReaderTranslation(
            translationId: "\(source.edition):\(source.version):\(canonicalId)", translation: text,
            confidence: nil, riskFlags: [], glossaryNotes: [], source: "official", sourceLabel: source.label,
            aiModel: nil, groundingUsed: false, citations: [],
            sourceReferenceUrl: source.url, cached: true
        )
    }
}
