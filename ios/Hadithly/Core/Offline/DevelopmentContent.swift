import Foundation

enum DevelopmentContent {
    static let slug = "hadeethenc-pilot"
    static let name = "HadeethEnc · Curated pilot"
    static let rightsId = "hadeethenc-free-pilot-2026-11-29"

    static func outline(_ count: Int) -> CollectionOutlineResult {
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

    static func objectURL(_ value: String?, kind: String, hash: String) -> Bool {
        guard let value, let url = URL(string: value) else { return false }
        return value == "http://127.0.0.1:8745/\(kind)-\(hash).json" && url.host == "127.0.0.1"
    }
}

struct DevelopmentContentChunk: Codable, Equatable, Sendable {
    let number: String
    let canonicalId: String
    let byteSize: Int
    let sha256: String
    let downloadUrl: String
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

    func isValid(locale: String, number: String) -> Bool {
        source.publisher == "HadeethEnc.com" && source.edition == "hadeethenc-\(locale)"
            && source.collection == "encyclopedia" && source.number == number
            && source.version.wholeMatch(of: /^v[0-9]+\.[0-9]+\.[0-9]+$/) != nil
            && source.url == "https://hadeethenc.com/\(locale)/browse/hadith/\(number)"
            && source.snapshotUrl == "https://hadeethenc.com/downloads/sqlite/\(locale).sqlite.zip"
            && OfflineDumpValidation.validSHA256(source.snapshotSHA256)
            && rights.id == DevelopmentContent.rightsId && rights.display && rights.offline && rights.freeAccess
            && rights.terms == "https://hadeethenc.com/en/home" && rights.policy.hasPrefix("https://github.com/IslamHouse-API/")
            && !grades.isEmpty && grades.allSatisfy {
                $0.scope == "editorial-entry" && !$0.label.isEmpty && $0.attributedTo == source.publisher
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
