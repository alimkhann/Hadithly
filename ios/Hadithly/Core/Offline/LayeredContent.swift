import CryptoKit
import Foundation

enum LayeredContentError: Error, Equatable {
    case invalidManifest
    case invalidArtifact
    case incompatibleApp
    case expired
    case defaultCoverageUnavailable
}

struct LayeredArtifact: Codable, Hashable, Sendable {
    let sha256: String
    let byteSize: Int

    func isValid(limit: Int) -> Bool {
        LayeredContent.isDigest(sha256) && (1...limit).contains(byteSize)
    }

    func verify(_ data: Data) throws {
        guard data.count == byteSize, LayeredContent.digest(data) == sha256 else {
            throw LayeredContentError.invalidArtifact
        }
    }
}

struct LayeredEdition: Codable, Equatable, Sendable {
    let editionId: String
    let publisher: String
    let sourceUrl: String
    let revision: String
    let snapshotSHA256: String
}

struct LayeredLicense: Codable, Equatable, Sendable {
    struct Terms: Codable, Equatable, Sendable {
        let kind: String
        let licenseName: String?
        let licenseUrl: String?
        let permitsDisplay: Bool?
        let permitsRedistribution: Bool?
        let permitsOfflineDistribution: Bool?
        let verifiedAt: Double?

        var allowsOffline: Bool {
            kind == "verified" && permitsDisplay == true
                && permitsRedistribution == true && permitsOfflineDistribution == true
                && licenseName.map { LayeredContent.label($0, limit: 512) } == true
                && licenseUrl.map(LayeredContent.isSourceURL) == true
                && (verifiedAt ?? 0) > 0
        }
    }

    let sourceKey: String
    let sourceName: String
    let sourceUrl: String
    let terms: Terms

    var allowsOffline: Bool {
        LayeredContent.label(sourceKey, limit: 160) && LayeredContent.label(sourceName, limit: 512)
            && LayeredContent.isSourceURL(sourceUrl) && terms.allowsOffline
    }
}

struct LayeredManifest: Codable, Sendable {
    struct PassageShard: Codable, Equatable, Sendable {
        let volumeId: String
        let count: Int
        let index: LayeredArtifact
        let pack: LayeredArtifact
        let firstPosition: Int?
        let arabicIndexSHA256: String?
    }

    struct OutlineShard: Codable, Sendable {
        let volumeId: String
        let count: Int
        let object: LayeredArtifact
    }

    let format: String
    let schemaVersion: Int
    let kind: String
    let collectionId: String
    let collectionName: String
    let edition: LayeredEdition
    let locale: String
    let minAppVersion: String
    let passageCount: Int
    let license: LayeredLicense
    let shards: [PassageShard]
    let outline: [OutlineShard]?
    let arabicContentSHA256: String?
    let passageOrder: String?
    var translatedOutline: [TranslatedOutlineShard]? = nil

    struct TranslatedOutlineShard: Codable, Sendable {
        let volumeId: String
        let arabicOutlineSHA256: String
        let count: Int
        let object: LayeredArtifact

        func matches(_ base: OutlineShard) -> Bool {
            volumeId == base.volumeId && arabicOutlineSHA256 == base.object.sha256
        }
    }

    func validate(collection: String, appVersion: String) throws {
        guard format == "hadithly-offline-manifest", schemaVersion == 3,
            collectionId == collection, LayeredContent.isID(collectionId),
            LayeredContent.label(collectionName, limit: 512), LayeredContent.isID(edition.editionId),
            LayeredContent.label(edition.publisher, limit: 512), LayeredContent.isSourceURL(edition.sourceUrl),
            LayeredContent.label(edition.revision, limit: 160), LayeredContent.isDigest(edition.snapshotSHA256),
            minAppVersion.wholeMatch(of: #/[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}/#) != nil,
            license.allowsOffline, (1...256).contains(shards.count),
            (1...(256 * 512)).contains(passageCount)
        else { throw LayeredContentError.invalidManifest }
        guard OfflineModels.appVersion(appVersion, satisfiesMinimum: minAppVersion) else {
            throw LayeredContentError.incompatibleApp
        }
        guard try JSONEncoder().encode(self).count <= 128 * 1024 else {
            throw LayeredContentError.invalidManifest
        }

        let isBase = kind == "base"
        if isBase {
            guard locale == "ar", arabicContentSHA256 == nil, translatedOutline == nil, let outline,
                passageOrder == nil || passageOrder == "source",
                (1...256).contains(outline.count),
                outline.allSatisfy({
                    LayeredContent.isID($0.volumeId) && (1...512).contains($0.count)
                        && $0.object.isValid(limit: 256 * 1024)
                })
            else { throw LayeredContentError.invalidManifest }
        } else {
            guard kind == "pack", !locale.isEmpty, locale.split(separator: "-").first != "ar",
                outline == nil, passageOrder == nil,
                arabicContentSHA256.map(LayeredContent.isDigest) == true
            else { throw LayeredContentError.invalidManifest }
        }

        var indexes = Set<String>()
        var count = 0
        for shard in shards {
            guard LayeredContent.isID(shard.volumeId), (1...512).contains(shard.count),
                shard.index.isValid(limit: 128 * 1024), shard.pack.isValid(limit: 2 * 1024 * 1024),
                indexes.insert(shard.index.sha256).inserted
            else { throw LayeredContentError.invalidManifest }
            if isBase {
                guard shard.firstPosition == count + 1, shard.arabicIndexSHA256 == nil else {
                    throw LayeredContentError.invalidManifest
                }
            } else {
                guard shard.firstPosition == nil, shard.arabicIndexSHA256.map(LayeredContent.isDigest) == true else {
                    throw LayeredContentError.invalidManifest
                }
            }
            count += shard.count
        }
        guard count == passageCount else { throw LayeredContentError.invalidManifest }
    }
}

struct LayeredAccess: Codable, Sendable {
    let manifestSHA256: String
    let expiresAt: Double
    let protectedAccountSubject: String?

    init(manifestSHA256: String, expiresAt: Double, protectedAccountSubject: String? = nil) {
        self.manifestSHA256 = manifestSHA256
        self.expiresAt = expiresAt
        self.protectedAccountSubject = protectedAccountSubject
    }

    func allowsReading(at now: Date) -> Bool {
        LayeredContent.isDigest(manifestSHA256) && expiresAt.isFinite && expiresAt > now.timeIntervalSince1970 * 1000
    }
}

struct AuthorizedLayer: Codable, Sendable {
    let manifest: LayeredManifest
    let access: LayeredAccess
}

struct LayeredSelection: Codable, Sendable {
    let arabic: AuthorizedLayer
    let arabicContentSHA256: String
    let translation: AuthorizedLayer?
    let artifactPath: String

    func canRefreshLocalTitleVariant(locale: String, hasExplicitTranslation: Bool) -> Bool {
        guard !hasExplicitTranslation, locale == "en", let pack = translation,
            pack.manifest.translatedOutline == nil, arabic.manifest.collectionId == "bukhari",
            pack.manifest.collectionId == "bukhari", pack.manifest.locale == "en",
            pack.manifest.edition.editionId == "sunnah-now-bukhari-en",
            arabic.manifest.edition.editionId == "sunnah-now-bukhari-ar",
            arabic.manifest.edition.publisher == "Sunnah.now",
            arabic.manifest.edition.revision == "v0.1.1",
            pack.manifest.edition.publisher == arabic.manifest.edition.publisher,
            pack.manifest.edition.revision == arabic.manifest.edition.revision,
            pack.manifest.edition.sourceUrl == arabic.manifest.edition.sourceUrl,
            pack.manifest.edition.snapshotSHA256 == arabic.manifest.edition.snapshotSHA256,
            pack.manifest.arabicContentSHA256 == arabicContentSHA256,
            let subject = arabic.access.protectedAccountSubject, pack.access.protectedAccountSubject == subject
        else { return false }
        return true
    }

    func adoptingLocalTitleVariant(_ candidate: AuthorizedLayer) -> LayeredSelection? {
        guard canRefreshLocalTitleVariant(locale: "en", hasExplicitTranslation: false),
            let classic = translation, candidate.manifest.translatedOutline?.isEmpty == false,
            candidate.access.protectedAccountSubject == classic.access.protectedAccountSubject,
            candidate.access.manifestSHA256 != classic.access.manifestSHA256,
            candidate.manifest.edition == classic.manifest.edition,
            candidate.manifest.collectionId == classic.manifest.collectionId,
            candidate.manifest.locale == classic.manifest.locale,
            candidate.manifest.kind == classic.manifest.kind,
            candidate.manifest.arabicContentSHA256 == arabicContentSHA256,
            candidate.manifest.license == classic.manifest.license,
            candidate.manifest.passageCount == classic.manifest.passageCount,
            candidate.manifest.shards == classic.manifest.shards
        else { return nil }
        return LayeredSelection(
            arabic: arabic, arabicContentSHA256: arabicContentSHA256, translation: candidate,
            artifactPath: artifactPath)
    }

    func validate(collection: String, locale: String?, appVersion: String, now: Date) throws {
        guard arabic.manifest.kind == "base", LayeredContent.isDigest(arabicContentSHA256),
            artifactPath == "/content/layered/"
        else { throw LayeredContentError.invalidManifest }
        try arabic.manifest.validate(collection: collection, appVersion: appVersion)
        guard arabic.access.allowsReading(at: now) else { throw LayeredContentError.expired }
        guard let translation else { return }
        try translation.manifest.validate(collection: collection, appVersion: appVersion)
        guard translation.manifest.kind == "pack", translation.manifest.locale == locale,
            translation.manifest.arabicContentSHA256 == arabicContentSHA256
        else { throw LayeredContentError.invalidManifest }
        guard translation.access.allowsReading(at: now) else { throw LayeredContentError.expired }

        if let titles = translation.manifest.translatedOutline {
            let base = arabic.manifest.edition
            let edition = translation.manifest.edition
            guard locale == "en", collection == "bukhari",
                let subject = arabic.access.protectedAccountSubject,
                translation.access.protectedAccountSubject == subject,
                base.editionId == "sunnah-now-bukhari-ar", base.publisher == "Sunnah.now",
                base.revision == "v0.1.1", edition.editionId == "sunnah-now-bukhari-en",
                base.sourceUrl == edition.sourceUrl, base.snapshotSHA256 == edition.snapshotSHA256,
                base.revision == edition.revision, base.publisher == edition.publisher,
                let outline = arabic.manifest.outline, (1...256).contains(titles.count)
            else { throw LayeredContentError.invalidManifest }
            var previous = -1
            var objects = Set(translation.manifest.shards.flatMap { [$0.pack.sha256, $0.index.sha256] })
            for title in titles {
                guard let index = outline.firstIndex(where: title.matches), index > previous,
                    (1...outline[index].count).contains(title.count), title.object.isValid(limit: 256 * 1024),
                    objects.insert(title.object.sha256).inserted
                else { throw LayeredContentError.invalidManifest }
                previous = index
            }
        }
        let arabicIndexes = Dictionary(uniqueKeysWithValues: arabic.manifest.shards.map { ($0.index.sha256, $0) })
        var translatedCounts: [String: Int] = [:]
        for shard in translation.manifest.shards {
            guard let index = shard.arabicIndexSHA256, let base = arabicIndexes[index],
                base.volumeId == shard.volumeId
            else { throw LayeredContentError.invalidManifest }
            translatedCounts[index, default: 0] += shard.count
            guard translatedCounts[index, default: 0] <= base.count else {
                throw LayeredContentError.invalidManifest
            }
        }
    }
}

struct LayeredIndexEntry: Decodable {
    let canonicalId: String
    let offset: Int
    let byteSize: Int
    let sha256: String
}

struct LayeredHeading: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case volume, book, chapter }
    let kind: Kind
    let id: String
    let title: String
    let bookId: String?
}

struct LayeredPublisherDetails: Decodable, Equatable, Sendable {
    struct Category: Decodable, Equatable, Sendable {
        let id: Int
        let title: String
        let parentId: Int?
        let order: Int?
    }

    let title: String
    let explanation: String
    let gradeLabel: String
    let attribution: String
    let hints: String?
    let wordMeanings: String?
    let reference: String?
    let sourceUrl: String?
    let sourceOrder: Int?
    let arabicRevision: Int?
    let normalizedTitle: String?
    let normalizedText: String?
    let normalizedExplanation: String?
    let sourceCurrentFlag: Int?
    let categories: [Category]

    var sourceLines: [String] {
        let metadata = [gradeLabel, attribution, reference, explanation].compactMap { $0 }
        return (metadata + publisherLines(hints) + publisherLines(wordMeanings)).filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func publisherLines(_ raw: String?) -> [String] {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        guard let rows = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [Any] else { return [raw] }
        let lines = rows.compactMap { row -> String? in
            if let text = row as? String { return text }
            guard let row = row as? [String: String], let word = row["word"], let meaning = row["meaning"] else {
                return nil
            }
            return "\(word) — \(meaning)"
        }
        return lines.count == rows.count ? lines : [raw]
    }
}

struct LayeredPassage: Decodable, Sendable {
    struct PrintedNumber: Decodable, Sendable {
        let scheme: String
        let label: String
    }

    struct Grade: Decodable, Equatable, Sendable {
        let grade: String
        let label: String
        let authority: String
        let sourceUrl: String
    }

    static let primaryNumberSchemes: Set<String> = [
        "fawaz", "sunnah-now", "sunnah-com", "hadeethenc", "mhashim6", "openiti-edition-number",
        "rowad-kk-forty", "nauan-riyadh-2015", "mukhtasar-print", "tajrid-print",
    ]

    var primaryPrintedNumber: String? {
        var primary: PrintedNumber?
        for number in printedNumbers where Self.primaryNumberSchemes.contains(number.scheme) {
            if let primary, primary.scheme != number.scheme || !primary.label.utf8.elementsEqual(number.label.utf8) {
                return nil
            }
            primary = number
        }
        return primary?.label
    }

    let canonicalId: String
    let sourceRecordId: String
    let text: String
    let printedNumbers: [PrintedNumber]
    let bookId: String?
    let chapterId: String?
    let grades: [Grade]?
    let publisherDetails: LayeredPublisherDetails?

    func readerGrades(publisher: String) -> [Grade] {
        guard let grades else { return [] }
        guard grades.isEmpty, let details = publisherDetails,
            LayeredContent.label(details.gradeLabel, limit: 256_000),
            LayeredContent.label(publisher, limit: 512),
            let url = details.sourceUrl, LayeredContent.isSourceURL(url)
        else { return grades }
        return [Grade(grade: "unknown", label: details.gradeLabel, authority: publisher, sourceUrl: url)]
    }
}

enum LayeredContent {
    static func isDigest(_ string: String) -> Bool {
        string.utf8.count == 64 && string.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    static func isID(_ string: String) -> Bool {
        string.wholeMatch(of: #/[a-z0-9][a-z0-9-]{0,79}/#) != nil
    }

    static func isSourceURL(_ string: String) -> Bool {
        guard string.utf16.count <= 2048, let url = URLComponents(string: string) else { return false }
        return url.scheme == "https" && url.host?.isEmpty == false && url.user == nil && url.password == nil
    }

    static func label(_ string: String, limit: Int) -> Bool {
        string.utf16.count <= limit && !string.contains("\0")
            && !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func index(_ bytes: Data, shard: LayeredManifest.PassageShard) throws -> [LayeredIndexEntry] {
        try shard.index.verify(bytes)
        let rows = try JSONDecoder().decode([LayeredIndexEntry].self, from: bytes)
        guard rows.count == shard.count else { throw LayeredContentError.invalidArtifact }
        var ids = Set<String>()
        var expectedOffset = 1
        for row in rows {
            guard isID(row.canonicalId), ids.insert(row.canonicalId).inserted,
                isDigest(row.sha256), (1...256_000).contains(row.byteSize),
                row.offset == expectedOffset, row.byteSize < shard.pack.byteSize - expectedOffset
            else { throw LayeredContentError.invalidArtifact }
            expectedOffset += row.byteSize + 1
        }
        guard expectedOffset == shard.pack.byteSize else { throw LayeredContentError.invalidArtifact }
        return rows
    }

    static func passage(
        _ pack: Data, entry: LayeredIndexEntry, endOfPack: Bool, isArabic: Bool
    ) throws -> LayeredPassage {
        guard entry.offset > 0, entry.offset < pack.count, entry.byteSize > 0,
            entry.byteSize < pack.count - entry.offset,
            pack.first == 91, pack.last == 93
        else { throw LayeredContentError.invalidArtifact }
        let start = pack.startIndex + entry.offset
        let end = start + entry.byteSize
        guard pack[start - 1] == (entry.offset == 1 ? 91 : 44), pack[end] == (endOfPack ? 93 : 44) else {
            throw LayeredContentError.invalidArtifact
        }
        let bytes = pack.subdata(in: start..<end)
        guard digest(bytes) == entry.sha256 else { throw LayeredContentError.invalidArtifact }
        let row = try JSONDecoder().decode(LayeredPassage.self, from: bytes)
        guard row.canonicalId == entry.canonicalId, label(row.sourceRecordId, limit: 256),
            label(row.text, limit: 256_000), !row.text.contains("\u{FFFD}"),
            row.printedNumbers.count <= 16,
            row.printedNumbers.allSatisfy({ label($0.scheme, limit: 80) && label($0.label, limit: 128) }),
            isArabic
                ? row.bookId.map(isID) == true && row.grades != nil
                : row.bookId == nil && row.chapterId == nil && row.grades == nil,
            row.chapterId.map(isID) != false
        else { throw LayeredContentError.invalidArtifact }
        return row
    }

    static func chapterTitles(
        _ bytes: Data, shard: LayeredManifest.TranslatedOutlineShard, headings: [LayeredHeading]
    ) throws -> [String: String] {
        struct ChapterTitle: Decodable {
            let headingId: String
            let title: String
        }
        try shard.object.verify(bytes)
        let titles = try JSONDecoder().decode([ChapterTitle].self, from: bytes)
        guard titles.count == shard.count else { throw LayeredContentError.invalidArtifact }
        var remaining = headings[...]
        var result: [String: String] = [:]
        for row in titles {
            guard label(row.title, limit: 512),
                let index = remaining.firstIndex(where: { $0.kind == .chapter && $0.id == row.headingId })
            else { throw LayeredContentError.invalidArtifact }
            remaining = remaining[(index + 1)...]
            result[row.headingId] = row.title
        }
        return result
    }

    static func headings(_ bytes: Data, shard: LayeredManifest.OutlineShard) throws -> [LayeredHeading] {
        try shard.object.verify(bytes)
        let rows = try JSONDecoder().decode([LayeredHeading].self, from: bytes)
        guard rows.count == shard.count,
            rows.allSatisfy({
                isID($0.id) && label($0.title, limit: 512)
                    && ($0.kind == .chapter ? $0.bookId.map(isID) == true : $0.bookId == nil)
            })
        else { throw LayeredContentError.invalidArtifact }
        return rows
    }
}

struct LayeredCatalogPage: Codable, Sendable {
    struct Item: Codable, Sendable {
        let collectionId: String
        let collectionName: String
        let editionId: String
        let manifestSHA256: String
        let passageCount: Int
        let offlineAccessUntil: Double
        let protectedAccountSubject: String?
    }

    let items: [Item]
    let next: String?
}

struct LayeredLocalePage: Decodable, Sendable {
    struct Coverage: Codable, Sendable, Hashable, Identifiable {
        var id: String { manifestSHA256 ?? "\(locale):\(editionId):\(revision)" }
        var manifestSHA256: String? = nil
        var isDefault: Bool? = nil
        let locale: String
        let editionId: String
        let publisher: String
        let revision: String
        let passageCount: Int
    }

    struct PublisherCoverage: Decodable, Sendable {
        let locale: String
        let manifests: [String]
        let validUntil: Double
        let publishedCount: Int?
    }

    let items: [Coverage]
    let next: String?
    var coverage: [PublisherCoverage]? = nil
}

struct LayeredReadingCoverage: Decodable, Sendable {
    let collectionId: String
    let locale: String
    let arabicAccess: LayeredAccess
    let translationAccess: LayeredAccess
    let total: Int
    let translated: Int
    let arabicMinAppVersion: String
    let translationMinAppVersion: String
}

struct LayeredHostedSearch: Decodable, Sendable {
    struct Index: Decodable, Sendable {
        let searchSchemaVersion: Int
        let manifestSHA256: String
        let indexSHA256: String
        let byteSize: Int
        let chunks: [LayeredArtifact]

        func validate() throws {
            let block = 2 * 1024 * 1024
            guard searchSchemaVersion == 1, LayeredContent.isDigest(manifestSHA256),
                LayeredContent.isDigest(indexSHA256), (4096...(32 * 1024 * 1024)).contains(byteSize),
                chunks.count == (byteSize + block - 1) / block,
                chunks.enumerated().allSatisfy({ offset, chunk in
                    chunk.isValid(limit: block) && chunk.byteSize == min(block, byteSize - offset * block)
                })
            else { throw LayeredContentError.invalidArtifact }
        }
    }

    let index: Index
    let access: LayeredAccess
    let locale: String
    let publisher: String
}

struct LayeredPassageLocation: Codable, Equatable, Sendable {
    let canonicalId: String
    let shard: Int
    let row: Int
    let indexSHA256: String
    let volumeId: String
    let savedHadithId: String?
    var legacyAnchor: ReadingPositionAnchor? = nil
}

struct LayeredHeadingSummary: Codable, Sendable {
    struct Position: Codable, Sendable {
        let canonicalId: String
        let shard: Int
        let row: Int
    }

    let headingId: String
    var count: Int
    let first: Position
}

struct LayeredReviewPage: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        let location: LayeredPassageLocation
        let canonical: Bool
    }

    let items: [Item]
    let next: String?
}

func isLayeredNetworkUnavailable(_ error: Error) -> Bool {
    guard let error = error as? URLError else { return false }
    switch error.code {
    case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost,
        .dnsLookupFailed, .timedOut, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
        return true
    default:
        return false
    }
}

struct LayeredContentClient: Sendable {
    struct Account: Sendable {
        let sessionID: String
        let subject: String
        let isCurrent: @Sendable () async -> Bool
        let token: @Sendable () async throws -> String?
    }

    private let apiOrigin: URL
    private let siteOrigin: URL
    private let account: Account?
    private let downloadWiFiOnly: Bool

    private static func localQaKey(for origin: URL) -> String? {
        #if DEBUG
        guard origin.scheme == "http", let host = origin.host, isPrivateIPv4(host),
            origin.absoluteString == Bundle.main.object(forInfoDictionaryKey: "ConvexURL") as? String,
            let key = Bundle.main.object(forInfoDictionaryKey: "LocalQaKey") as? String,
            key.utf8.count == 64, key.allSatisfy({ $0.isHexDigit && !$0.isUppercase })
        else { return nil }
        return key
        #else
        return nil
        #endif
    }

    /// Reuses the same exact configured-origin and owner QA capability
    /// check as local protected content delivery, without a backend request.
    static func hasConfiguredOwnerLocalCapability(for origin: URL?) -> Bool {
        guard let origin else { return false }
        return localQaKey(for: origin) != nil && accountOrigins(for: origin) != nil
    }

    init?(localAPI: URL?) {
        downloadWiFiOnly = false
        if let localAPI, Self.localQaKey(for: localAPI) != nil, let origins = Self.accountOrigins(for: localAPI) {
            apiOrigin = origins.api
            siteOrigin = origins.site
            account = nil
            return
        }
        guard let localAPI, var origin = URLComponents(url: localAPI, resolvingAgainstBaseURL: false),
            origin.scheme == "http", let host = origin.host, ["127.0.0.1", "localhost"].contains(host),
            let port = origin.port, (1024..<65535).contains(port),
            origin.user == nil, origin.password == nil, origin.query == nil, origin.fragment == nil,
            origin.path.isEmpty || origin.path == "/"
        else { return nil }
        origin.path = ""
        guard let api = origin.url else { return nil }
        origin.port = port + 1
        guard let site = origin.url else { return nil }
        apiOrigin = api
        siteOrigin = site
        account = nil
    }

    init?(accountAPI: URL?, account: Account) {
        guard !account.subject.isEmpty, let origins = Self.accountOrigins(for: accountAPI) else { return nil }
        apiOrigin = origins.api
        siteOrigin = origins.site
        self.account = account
        downloadWiFiOnly = false
    }

    private init(_ client: Self, downloadWiFiOnly: Bool) {
        apiOrigin = client.apiOrigin
        siteOrigin = client.siteOrigin
        account = client.account
        self.downloadWiFiOnly = downloadWiFiOnly
    }

    func forOfflineDownload(wifiOnly: Bool) -> Self {
        Self(self, downloadWiFiOnly: wifiOnly)
    }

    func networkRequest(_ request: URLRequest) -> URLRequest {
        guard downloadWiFiOnly else { return request }
        var restricted = request
        restricted.allowsCellularAccess = false
        return restricted
    }

    static func accountOrigins(for endpoint: URL?) -> (api: URL, site: URL)? {
        guard let endpoint, var origin = URLComponents(url: endpoint, resolvingAgainstBaseURL: false),
            let host = origin.host, origin.user == nil, origin.password == nil,
            origin.query == nil, origin.fragment == nil, origin.path.isEmpty || origin.path == "/"
        else { return nil }
        origin.path = ""
        guard let api = origin.url else { return nil }
        if origin.scheme == "https" {
            guard origin.port == nil,
                host.range(of: #"^[a-z0-9-]+(?:\.[a-z0-9-]+)?\.convex\.cloud$"#, options: .regularExpression) != nil
            else { return nil }
            origin.host = String(host.dropLast(".cloud".count)) + ".site"
        } else {
            #if DEBUG
            // Only the build-configured private LAN endpoint may carry a development session.
            guard origin.scheme == "http", origin.percentEncodedHost == host, isPrivateIPv4(host),
                let port = origin.port, (1024..<65535).contains(port)
            else { return nil }
            origin.port = port + 1
            #else
            return nil
            #endif
        }
        guard let site = origin.url else { return nil }
        return (api, site)
    }

    #if DEBUG
    private static func isPrivateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let octets = parts.compactMap { UInt8($0) }
        guard parts.count == 4, octets.count == 4, octets.map(String.init).joined(separator: ".") == host
        else { return false }
        return octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
    }
    #endif

    func permits(subject: String?) -> Bool {
        if subject == account?.subject { return true }
        #if DEBUG
        // Account caches stay isolated even when a local signed-in registry also serves public text.
        return subject == nil && account != nil && apiOrigin.scheme == "http"
        #else
        return false
        #endif
    }

    func permits(_ access: LayeredAccess) -> Bool { permits(subject: access.protectedAccountSubject) }

    func requireCurrentAccount() async throws {
        if let account, !(await account.isCurrent()) { throw LayeredInstallation.Failure.denied }
    }

    private func authorize(_ request: URLRequest) async throws -> URLRequest {
        let request = networkRequest(request)
        guard let account else { return request }
        try await requireCurrentAccount()
        guard let token = try await account.token(), token.utf8.count <= 8192,
            token.range(
                of: #"^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$"#,
                options: .regularExpression) != nil
        else { throw LayeredInstallation.Failure.denied }
        try await requireCurrentAccount()
        var authorized = request
        authorized.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        return authorized
    }

    func catalog(after: String?, timeout: TimeInterval? = nil) async throws -> LayeredCatalogPage {
        var arguments = argumentsForVersion
        if let after { arguments["after"] = after }
        let page: LayeredCatalogPage = try await query(
            "listLayeredCatalog", arguments: arguments, limit: 32 * 1024, timeout: timeout)
        guard page.items.allSatisfy({ permits(subject: $0.protectedAccountSubject) }) else {
            throw LayeredInstallation.Failure.denied
        }
        return page
    }

    private var supportsTitles: Bool {
        guard account != nil, let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        else { return false }
        return OfflineModels.appVersion(version, satisfiesMinimum: "0.1.1")
    }

    var canRefreshLocalTitleVariant: Bool { supportsTitles && apiOrigin.scheme == "http" }

    func selection(
        collection: String, locale: String?, expectedArabicDigest: String? = nil, timeout: TimeInterval? = nil
    ) async throws -> LayeredSelection? {
        var arguments = argumentsForVersion
        arguments["collectionId"] = collection
        if let locale { arguments["locale"] = locale }
        if supportsTitles && locale == "en" { arguments["translatedOutlineVersion"] = 1 }
        if let expectedArabicDigest { arguments["expectedArabicContentSHA256"] = expectedArabicDigest }
        let selection: LayeredSelection? = try await query(
            "getLayeredManifest", arguments: arguments, limit: 272 * 1024, timeout: timeout)
        if let selection {
            guard permits(selection.arabic.access), selection.translation.map({ permits($0.access) }) != false else {
                throw LayeredInstallation.Failure.denied
            }
        }
        return selection
    }

    func defaultTranslationCoverage(candidates: [String: String], locale: String) async throws
        -> [LayeredReadingCoverage]
    {
        guard candidates.count <= 8 else { throw LayeredContentError.invalidManifest }
        var args = argumentsForVersion
        args["locale"] = locale
        args["candidates"] = candidates.sorted { $0.key < $1.key }.map {
            ["collectionId": $0.key, "arabicManifestSHA256": $0.value]
        }
        if supportsTitles && locale == "en" { args["translatedOutlineVersion"] = 1 }
        do {
            return try await query(
                "getLayeredDefaultTranslationCoverage", arguments: args, limit: 16 * 1024,
                capturesFailure: true, timeout: 2)
        } catch OfflineDownloadError.convexFunctionFailure(let bytes)
            where Self.missingDefaultCoverageQuery(bytes)
        {
            throw LayeredContentError.defaultCoverageUnavailable
        }
    }

    func readingTranslation(
        arabic: AuthorizedLayer, contentDigest: String, locale: String, expectedDigest: String?, appVersion: String
    ) async throws -> AuthorizedLayer {
        struct Response: Decodable {
            let status: String
            let translation: AuthorizedLayer?
            let artifactPath: String?
        }
        var args = argumentsForVersion
        args["arabicManifestSHA256"] = arabic.access.manifestSHA256
        args["locale"] = locale
        if supportsTitles && locale == "en" { args["translatedOutlineVersion"] = 1 }
        if let expectedDigest { args["expectedTranslationManifestSHA256"] = expectedDigest }
        let response: Response = try await query("getLayeredReadingTranslation", arguments: args, limit: 140 * 1024)
        if response.status == "accessUnavailable" { throw PublishedReadingFailure.accessUnavailable }
        if response.status == "unavailable" { throw PublishedReadingFailure.unavailable }
        guard response.status == "ready", let layer = response.translation,
            response.artifactPath == "/content/layered/",
            permits(layer.access), expectedDigest.map({ $0 == layer.access.manifestSHA256 }) != false
        else { throw LayeredContentError.invalidArtifact }
        let selected = LayeredSelection(
            arabic: arabic, arabicContentSHA256: contentDigest, translation: layer, artifactPath: "/content/layered/")
        try selected.validate(
            collection: arabic.manifest.collectionId, locale: locale, appVersion: appVersion, now: .now)
        try await requireCurrentAccount()
        return layer
    }

    func check(arabicDigest: String, translationDigest: String?) async throws -> LayeredInstalledAccess? {
        var arguments = argumentsForVersion
        arguments["arabicManifestSHA256"] = arabicDigest
        if let translationDigest { arguments["translationManifestSHA256"] = translationDigest }
        let access: LayeredInstalledAccess?
        do {
            access = try await query("getLayeredInstalledAccess", arguments: arguments, limit: 4096)
        } catch OfflineDownloadError.httpStatus(403) {
            try await requireCurrentAccount()
            return nil
        }
        guard let access, permits(access.arabic), access.translation.map(permits) != false else {
            return nil
        }
        return access
    }

    // Construction already validates the configured origin and its paired .site endpoint.
    // Meaning is never enabled by the client; even a current receipt still needs the server grant.
    func permitsMeaningRequest(_ access: LayeredAccess, at now: Date = .now) -> Bool {
        permits(access) && access.allowsReading(at: now)
            && (apiOrigin.scheme == "http" || (apiOrigin.scheme == "https" && account != nil))
    }

    func meaningLocales(access: LayeredAccess) async throws -> [String] {
        guard permitsMeaningRequest(access) else { return [] }
        var arguments = argumentsForVersion
        arguments["arabicManifestSHA256"] = access.manifestSHA256
        let locales: [String] = try await query("getMeaningLocales", arguments: arguments, limit: 256, timeout: 2)
        return permitsMeaningRequest(access) ? locales : []
    }

    struct MeaningHit: Decodable {
        let manifestSHA256: String
        let canonicalId: String
        let number: Int
        let expiresAt: Double
        let meaningReceipt: String
    }

    func meaning(query: String, locale: String, access: LayeredAccess) async throws -> MeaningHit? {
        guard permitsMeaningRequest(access) else { return nil }
        var request = URLRequest(
            url: siteOrigin.appendingPathComponent("content/meaning"), cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 6)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.localQaKey(for: apiOrigin), forHTTPHeaderField: "X-Hadithly-Local-QA")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "query": query, "locale": locale, "manifestSHA256": access.manifestSHA256,
        ])
        let bytes = try await URLSessionOfflineTransport.fetchBounded(
            authorize(request), limit: 1024, exactLength: false)
        try await requireCurrentAccount()
        guard permitsMeaningRequest(access),
            let hit = try JSONDecoder().decode(MeaningHit?.self, from: bytes),
            LayeredContent.isDigest(hit.meaningReceipt)
        else { return nil }
        return hit
    }

    func validateMeaningAccess(access: LayeredAccess, receipt: MeaningSearchReceipt) async throws -> Bool {
        guard permitsMeaningRequest(access), receipt.isValid else { return false }
        var arguments = argumentsForVersion
        arguments["arabicManifestSHA256"] = access.manifestSHA256
        arguments["locale"] = receipt.locale
        arguments["meaningReceipt"] = receipt.value
        let approved: Bool = try await query("validateMeaningAccess", arguments: arguments, limit: 256, timeout: 2)
        return approved && permitsMeaningRequest(access)
    }

    func searchIndexes(arabic: LayeredAccess, translation: String?, locale: String) async throws
        -> [LayeredHostedSearch]
    {
        var arguments = argumentsForVersion
        arguments["arabicManifestSHA256"] = arabic.manifestSHA256
        if let translation { arguments["translationManifestSHA256"] = translation }
        arguments["locale"] = locale
        let rows: [LayeredHostedSearch] = try await query("getLayeredSearchIndexes", arguments: arguments, limit: 8192)
        guard rows.count <= 2, Set(rows.map(\.locale)).count == rows.count else {
            throw LayeredContentError.invalidArtifact
        }
        for row in rows {
            try row.index.validate()
            guard permits(row.access), row.access.allowsReading(at: .now),
                row.access.manifestSHA256 == row.index.manifestSHA256,
                row.locale == "ar" ? row.access.manifestSHA256 == arabic.manifestSHA256 : row.locale == locale,
                row.locale == "ar" || translation == nil || translation == row.access.manifestSHA256
            else { throw LayeredContentError.invalidArtifact }
        }
        return rows
    }

    func localeCoverage(
        arabicDigest: String, after: String?, includeAlternatives: Bool = false,
        includeCoverage: Bool = false
    ) async throws -> LayeredLocalePage {
        var arguments = argumentsForVersion
        arguments["arabicManifestSHA256"] = arabicDigest
        if let after { arguments["after"] = after }
        if supportsTitles { arguments["translatedOutlineVersion"] = 1 }
        if includeAlternatives {
            arguments["includeAlternatives"] = true
            if includeCoverage {
                arguments["includeCoverage"] = true
                do {
                    return try await query(
                        "listLayeredLocales", arguments: arguments, limit: 96 * 1024, capturesFailure: true)
                } catch OfflineDownloadError.convexFunctionFailure(let bytes)
                    where Self.unsupportedArgument(bytes, "includeCoverage")
                    || Self.unsupportedArgument(bytes, "includeAlternatives")
                {
                    arguments.removeValue(forKey: "includeCoverage")
                }
            }
            do {
                return try await query(
                    "listLayeredLocales", arguments: arguments, limit: 96 * 1024, capturesFailure: true)
            } catch OfflineDownloadError.convexFunctionFailure(let bytes)
                where Self.unsupportedArgument(bytes, "includeAlternatives")
            {
                arguments.removeValue(forKey: "includeAlternatives")
            }
        }
        return try await query("listLayeredLocales", arguments: arguments, limit: 32 * 1024)
    }

    func locate(arabicDigest: String, target: [String: String]) async throws -> LayeredPassageLocation? {
        var arguments = argumentsForVersion
        arguments["arabicManifestSHA256"] = arabicDigest
        arguments["target"] = target
        return try await query("locateLayeredPassage", arguments: arguments, limit: 4096)
    }

    func legacyAnchors(arabicDigest: String, ids: [String]) async throws -> [LayeredPassageLocation] {
        var arguments = argumentsForVersion
        arguments["arabicManifestSHA256"] = arabicDigest
        arguments["canonicalIds"] = ids
        return try await query("getLayeredLegacyAnchors", arguments: arguments, limit: 32 * 1024)
    }

    func reviewedAliases(arabicDigest: String, after: String?) async throws -> LayeredReviewPage? {
        var arguments = argumentsForVersion
        arguments["arabicManifestSHA256"] = arabicDigest
        if let after { arguments["after"] = after }
        return try await query("listLayeredReviewedAliases", arguments: arguments, limit: 64 * 1024)
    }

    func contents(arabicDigest: String, outlineShard: Int) async throws -> [LayeredHeadingSummary]? {
        var arguments = argumentsForVersion
        arguments["arabicManifestSHA256"] = arabicDigest
        arguments["outlineShard"] = outlineShard
        return try await query("getLayeredContents", arguments: arguments, limit: 128 * 1024)
    }

    static func directArtifactOrigin(
        site: URL, development: String?, production: String?,
        developmentEnabled: Bool, productionEnabled: Bool
    ) -> URL? {
        let developmentSite = "https://festive-cobra-664.eu-west-1.convex.site"
        let productionSite = "https://giddy-ox-648.eu-west-1.convex.site"
        if developmentEnabled, development == developmentSite, site.absoluteString == developmentSite {
            return URL(string: "https://content-dev.hadithly.app")
        }
        if productionEnabled, production == productionSite, site.absoluteString == productionSite {
            return URL(string: "https://content.hadithly.app")
        }
        return nil
    }

    static func canFallbackFromDirectArtifact(_ error: Error) -> Bool {
        if case OfflineDownloadError.httpStatus(let status) = error { return status == 404 || status == 503 }
        return isLayeredNetworkUnavailable(error)
    }

    func artifact(_ receipt: LayeredArtifact, arabic: LayeredAccess, layer: LayeredAccess) async throws -> Data {
        guard permits(arabic), permits(layer) else { throw LayeredInstallation.Failure.denied }
        let parts = [arabic.manifestSHA256, layer.manifestSHA256, receipt.sha256]
        guard parts.allSatisfy(LayeredContent.isDigest), receipt.isValid(limit: 2 * 1024 * 1024) else {
            throw LayeredContentError.invalidArtifact
        }
        let clerkKey = Bundle.main.object(forInfoDictionaryKey: "ClerkPublishableKey") as? String
        #if DEBUG
        let developmentEnabled = clerkKey?.hasPrefix("pk_test_") == true
        let productionEnabled = false
        #else
        let isTestFlight =
            Bundle.main.object(forInfoDictionaryKey: "HadithlyReleaseChannel") as? String == "testflight-beta"
        let developmentEnabled =
            isTestFlight
            && Bundle.main.object(forInfoDictionaryKey: "ProtectedCorpusEnabled") as? String == "YES"
            && clerkKey?.hasPrefix("pk_test_") == true
        let productionKey =
            "pk_live_"
            + Data("clerk.hadithly.app$".utf8)
            .base64EncodedString().replacingOccurrences(of: "=", with: "")
        let productionEnabled =
            !isTestFlight
            && Bundle.main.object(forInfoDictionaryKey: "LayeredEdgeProductionEnabled") as? String == "YES"
            && clerkKey == productionKey
        #endif
        if account != nil,
            let direct = Self.directArtifactOrigin(
                site: siteOrigin,
                development: Bundle.main.object(forInfoDictionaryKey: "LayeredEdgeConvexSiteOrigin") as? String,
                production: Bundle.main.object(forInfoDictionaryKey: "LayeredEdgeProductionSiteOrigin") as? String,
                developmentEnabled: developmentEnabled, productionEnabled: productionEnabled
            )
        {
            let url = parts.reduce(direct.appendingPathComponent("content/layered")) { $0.appendingPathComponent($1) }
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
            do {
                let bytes = try await URLSessionOfflineTransport.fetchBounded(
                    authorize(request), limit: receipt.byteSize, exactLength: true)
                try await requireCurrentAccount()
                try receipt.verify(bytes)
                return bytes
            } catch  where Self.canFallbackFromDirectArtifact(error) {
                // A fresh grant check on the old route is still required, including revoked requests.
            }
            try Task.checkCancellation()
            try await requireCurrentAccount()
        }
        let url = parts.reduce(siteOrigin.appendingPathComponent("content/layered")) { result, part in
            result.appendingPathComponent(part)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.setValue(Self.localQaKey(for: apiOrigin), forHTTPHeaderField: "X-Hadithly-Local-QA")
        let bytes = try await URLSessionOfflineTransport.fetchBounded(
            authorize(request), limit: receipt.byteSize, exactLength: true)
        try await requireCurrentAccount()
        try receipt.verify(bytes)
        return bytes
    }

    private var argumentsForVersion: [String: Any] {
        var arguments: [String: Any] = ["schemaVersion": 3]
        if let key = Self.localQaKey(for: apiOrigin) { arguments["localQaKey"] = key }
        return arguments
    }

    private struct Reply<Value: Decodable>: Decodable {
        let status: String
        let value: Value
    }

    static func missingDefaultCoverageQuery(_ data: Data) -> Bool {
        struct Failure: Decodable {
            let status: String
            let errorMessage: String
        }
        guard let failure = try? JSONDecoder().decode(Failure.self, from: data), failure.status == "error" else {
            return false
        }
        return failure.errorMessage.contains(
            "Could not find public function for 'layeredContent:getLayeredDefaultTranslationCoverage'.")
    }

    private static func unsupportedArgument(_ data: Data, _ field: String) -> Bool {
        struct Failure: Decodable {
            let status: String
            let errorMessage: String
        }
        guard let failure = try? JSONDecoder().decode(Failure.self, from: data), failure.status == "error" else {
            return false
        }
        return failure.errorMessage.contains(
            "ArgumentValidationError: Object contains extra field `\(field)` that is not in the validator.")
    }

    private func query<Value: Decodable>(
        _ name: String, arguments: [String: Any], limit: Int, capturesFailure: Bool = false,
        timeout: TimeInterval? = nil
    ) async throws -> Value {
        var request = URLRequest(
            url: apiOrigin.appendingPathComponent("api/query"), cachePolicy: .reloadIgnoringLocalCacheData)
        if let timeout { request.timeoutInterval = timeout }
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "path": "layeredContent:" + name, "format": "convex_encoded_json", "args": arguments,
        ])
        let bytes = try await URLSessionOfflineTransport.fetchBounded(
            authorize(request), limit: limit, exactLength: false, capturesConvexFailure: capturesFailure)
        try await requireCurrentAccount()
        let reply = try JSONDecoder().decode(Reply<Value>.self, from: bytes)
        guard reply.status == "success" else { throw OfflineDownloadError.noData }
        return reply.value
    }
}

/// One exact, on-device guest position for a layered edition without a reviewed legacy alias.
/// Never encode this as a sync ReadingPosition or send it through the Saved API.
struct GuestLayeredReadingPosition: Codable, Equatable, Sendable {
    struct Edition: Codable, Equatable, Sendable {
        let editionID: String
        let revision: String
        let manifestDigest: String

        init(_ layer: AuthorizedLayer) {
            editionID = layer.manifest.edition.editionId
            revision = layer.manifest.edition.revision
            manifestDigest = layer.access.manifestSHA256
        }

        func matches(_ layer: AuthorizedLayer, now: Date) -> Bool {
            self == Self(layer) && layer.access.protectedAccountSubject == nil && layer.access.allowsReading(at: now)
        }
    }

    let collection: String
    let collectionName: String
    let reference: String
    let canonicalID: String
    let volumeID: String
    let indexDigest: String
    let arabicContentDigest: String
    let arabic: Edition
    let translation: Edition?
    let language: String
    let showsArabic: Bool
    let rawOffset: Double
    let normalizedOffset: Double
    let layoutSignature: String
    let updatedAt: Double
    var viewport: GuestLayeredViewport? = nil

    var isValid: Bool {
        [collection, canonicalID, volumeID, arabic.editionID].allSatisfy(LayeredContent.isID)
            && [indexDigest, arabicContentDigest, arabic.manifestDigest].allSatisfy(LayeredContent.isDigest)
            && translation.map { LayeredContent.isID($0.editionID) && LayeredContent.isDigest($0.manifestDigest) }
                != false
            && !collectionName.isEmpty && collectionName.utf8.count <= 256
            && !reference.isEmpty && reference.utf8.count <= 256
            && !arabic.revision.isEmpty && arabic.revision.utf8.count <= 160
            && translation.map { !$0.revision.isEmpty && $0.revision.utf8.count <= 160 } != false
            && !language.isEmpty && language.utf8.count <= 64
            && (translation != nil || showsArabic)
            && rawOffset.isFinite && rawOffset >= 0 && (0...1).contains(normalizedOffset)
            && ReadingPosition.validLayoutSignature(layoutSignature)
            && viewport?.isValid != false
            && updatedAt.isFinite && updatedAt > 0
    }

    func matches(_ installed: LayeredSelection, now: Date) -> Bool {
        guard isValid, installed.arabic.manifest.collectionId == collection,
            installed.arabicContentSHA256 == arabicContentDigest, arabic.matches(installed.arabic, now: now),
            installed.arabic.manifest.shards.contains(where: {
                $0.volumeId == volumeID && $0.index.sha256 == indexDigest
            })
        else { return false }
        guard let translation else { return true }
        guard let pack = installed.translation else { return false }
        return pack.manifest.locale == language && translation.matches(pack, now: now)
    }

    func matches(_ location: LayeredPassageLocation) -> Bool {
        location.canonicalId == canonicalID && location.volumeId == volumeID && location.indexSHA256 == indexDigest
    }
}

struct GuestLayeredViewport: Codable, Equatable, Sendable {
    let fingerprint: String
    let offsetY: Double

    var isValid: Bool {
        LayeredContent.isDigest(fingerprint) && offsetY.isFinite && abs(offsetY) <= 1_000_000
    }
}

/// A bounded snapshot of one already-read local guest window. This is not an installed collection.
struct RecentLayeredWindow: Codable, Sendable {
    static let maximumBytes = 4 * 1024 * 1024
    static let fileLimit = 6 * 1024 * 1024
    static let lifespan: TimeInterval = 24 * 60 * 60

    let selection: LayeredSelection
    let location: LayeredPassageLocation
    let capturedAt: Date
    let objects: [String: Data]

    var deadline: Double {
        min(
            capturedAt.addingTimeInterval(Self.lifespan).timeIntervalSince1970 * 1000,
            selection.arabic.access.expiresAt, selection.translation?.access.expiresAt ?? .greatestFiniteMagnitude)
    }

    static func receipts(
        selection: LayeredSelection, location: LayeredPassageLocation, available: [String: Data]
    ) -> [LayeredArtifact]? {
        let manifest = selection.arabic.manifest
        guard manifest.shards.indices.contains(location.shard) else { return nil }
        let shard = manifest.shards[location.shard]
        guard shard.volumeId == location.volumeId, shard.index.sha256 == location.indexSHA256,
            let outline = manifest.outline?.first(where: { $0.volumeId == location.volumeId })
        else { return nil }
        var result = [outline.object, shard.index, shard.pack]
        if let pack = selection.translation {
            let translations = pack.manifest.shards.filter {
                $0.arabicIndexSHA256 == shard.index.sha256 && $0.volumeId == location.volumeId
            }
            var found = false
            for translated in translations.prefix(4) {
                guard let bytes = available[translated.index.sha256],
                    let entries = try? LayeredContent.index(bytes, shard: translated)
                else { return nil }
                result.append(translated.index)
                if entries.contains(where: { $0.canonicalId == location.canonicalId }) {
                    result.append(translated.pack)
                    found = true
                    break
                }
            }
            guard found else { return nil }
        }
        guard Set(result.map(\.sha256)).count == result.count,
            result.allSatisfy({ $0.isValid(limit: 2 * 1024 * 1024) }),
            result.reduce(0, { $0 + $1.byteSize }) <= maximumBytes
        else { return nil }
        return result
    }

    func validate(
        for anchor: ReadingPositionAnchor, pageKey: String? = nil, locale: String?, appVersion: String, now: Date
    ) throws {
        guard location.legacyAnchor == anchor, anchor.collectionSlug == selection.arabic.manifest.collectionId,
            selection.translation?.manifest.locale == locale,
            now.timeIntervalSince1970.isFinite, capturedAt.timeIntervalSince1970.isFinite, capturedAt <= now,
            deadline > now.timeIntervalSince1970 * 1000,
            selection.arabic.access.protectedAccountSubject == nil,
            selection.translation?.access.protectedAccountSubject == nil
        else { throw LayeredContentError.expired }
        // Validate untrusted on-disk shard bounds before interpreting their index offsets.
        try selection.validate(collection: anchor.collectionSlug, locale: locale, appVersion: appVersion, now: now)
        guard let receipts = Self.receipts(selection: selection, location: location, available: objects),
            objects.count == receipts.count
        else { throw LayeredContentError.invalidArtifact }
        for receipt in receipts {
            guard let data = objects[receipt.sha256] else { throw LayeredContentError.invalidArtifact }
            try receipt.verify(data)
        }
        let shard = selection.arabic.manifest.shards[location.shard]
        guard let bytes = objects[shard.index.sha256] else { throw LayeredContentError.invalidArtifact }
        let index = try LayeredContent.index(bytes, shard: shard)
        guard index.indices.contains(location.row), index[location.row].canonicalId == location.canonicalId,
            pageKey.map({ $0 == "pg1:layered:" + index[location.row].sha256 }) != false
        else { throw LayeredContentError.invalidArtifact }
    }
}

enum GuestLayeredPositionHistory {
    static let limit = 8
    static let maximumReceiptBytes = 2048
    static let maximumBytes = limit * (maximumReceiptBytes + 1) + 2

    private static func eligible(_ position: GuestLayeredReadingPosition) -> Bool {
        guard position.isValid, let bytes = try? JSONEncoder().encode(position) else { return false }
        return bytes.count <= maximumReceiptBytes
    }

    private static func normalized(_ positions: [GuestLayeredReadingPosition]) -> [GuestLayeredReadingPosition] {
        var seen = Set<String>()
        return Array(
            positions.filter(eligible).sorted {
                if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
                return $0.collection < $1.collection
            }.filter { seen.insert($0.collection).inserted }.prefix(limit))
    }

    static func decode(_ bytes: Data) -> [GuestLayeredReadingPosition] {
        guard bytes.count <= maximumBytes else { return [] }
        if bytes.count <= maximumReceiptBytes,
            let single = try? JSONDecoder().decode(GuestLayeredReadingPosition.self, from: bytes)
        {
            return normalized([single])
        }
        guard let positions = try? JSONDecoder().decode([GuestLayeredReadingPosition].self, from: bytes),
            positions.count <= limit
        else { return [] }
        return normalized(positions)
    }

    static func encode(_ positions: [GuestLayeredReadingPosition]) -> Data? {
        guard !positions.isEmpty, normalized(positions) == positions else { return nil }
        let bytes =
            positions.count == 1
            ? try? JSONEncoder().encode(positions[0])
            : try? JSONEncoder().encode(positions)
        return bytes.flatMap { $0.count <= maximumBytes ? $0 : nil }
    }

    static func inserting(_ position: GuestLayeredReadingPosition, into history: [GuestLayeredReadingPosition])
        -> [GuestLayeredReadingPosition]?
    {
        guard eligible(position),
            history.first(where: { $0.collection == position.collection }).map({ position.updatedAt > $0.updatedAt })
                != false
        else { return nil }
        let next = normalized(history + [position])
        return next == history ? nil : next
    }
}
