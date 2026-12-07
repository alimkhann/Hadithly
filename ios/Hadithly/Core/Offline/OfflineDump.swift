import CryptoKit
import Foundation

/// O1 offline dump decoders. Mirrors `backend/convex/lib/offlineDumps.ts`.
/// Decode + fixture validation only; O2 owns download, activation, and UI.
enum OfflineDumpValidation {
    static let schemaVersion = 1.0
    static let baseFormat = "hadithly-base-dump"
    static let packFormat = "hadithly-translation-pack"
    static let manifestFormat = "hadithly-offline-manifest"

    static func validCollectionSlug(_ slug: String) -> Bool {
        slug.wholeMatch(of: /^[a-z][a-z0-9-]{1,31}$/) != nil
    }

    /// Mirrors the backend dump pattern, deliberately wider than the F3 link
    /// pattern: Sunnah.now serves real content (e.g. Muslim's Muqaddimah)
    /// under id "0", and R1 positions already accept the same shape.
    static func validProviderHadithId(_ id: String) -> Bool {
        id.wholeMatch(of: /^[0-9]{1,12}(\.[0-9]{1,12})*$/) != nil
    }

    static func validSHA256(_ hex: String) -> Bool {
        hex.wholeMatch(of: /^[0-9a-f]{64}$/) != nil
    }

    static func validContentVersion(_ version: String) -> Bool {
        version.wholeMatch(of: /^od1:[0-9a-f]{64}$/) != nil
    }

    static func sha256Hex(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}

enum OfflineDumpError: Error, Equatable {
    case missingLicense(String)
    case unlicensedSource(String)
    case unsupportedSchema(Double)
    case checksumMismatch(String)
    case incompatiblePack(String)
    case badReference(String)
}

struct OfflineLicenseTerms: Codable, Equatable, Sendable {
    let kind: String
    let licenseName: String?
    let licenseUrl: String?
    let permitsDisplay: Bool?
    let permitsRedistribution: Bool?
    let permitsOfflineDistribution: Bool?
    let verifiedAt: Double?
}

struct OfflineLicenseRecord: Codable, Equatable, Sendable {
    let sourceKey: String
    let sourceName: String
    let sourceUrl: String
    let terms: OfflineLicenseTerms

    var permitsOfflineUse: Bool {
        terms.kind == "verified"
            && terms.permitsDisplay == true
            && terms.permitsOfflineDistribution == true
    }
}

struct OfflineAuthenticity: Codable, Equatable, Sendable {
    let kind: String
    let normalizedGrade: String?
    let claimScope: String
    let sourceLabel: String
    let sourceName: String
    let sourceUrl: String
    let verificationMethod: String
}

struct OfflineDumpHadith: Codable, Equatable, Sendable {
    private static let validGrades = ["sahih", "hasan", "daif", "mawdu", "mixed", "unknown"]

    let canonicalId: String
    let provider: String
    let collectionSlug: String
    let providerHadithId: String
    let volumeId: String?
    let chapterId: String?
    let arabicText: String
    let englishText: String?
    let narrator: String?
    let narratorAr: String?
    let referenceDisplay: String
    let collectionName: String
    let bookName: String?
    let chapterName: String?
    let authenticity: OfflineAuthenticity
    let sourceEditions: [String: [PublisherEdition]]?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        canonicalId = try container.decode(String.self, forKey: .canonicalId)
        provider = try container.decode(String.self, forKey: .provider)
        collectionSlug = try container.decode(String.self, forKey: .collectionSlug)
        providerHadithId = try container.decode(String.self, forKey: .providerHadithId)
        volumeId = try container.decodeIfPresent(String.self, forKey: .volumeId)
        chapterId = try container.decodeIfPresent(String.self, forKey: .chapterId)
        arabicText = try container.decode(String.self, forKey: .arabicText)
        englishText = try container.decodeIfPresent(String.self, forKey: .englishText)
        narrator = try container.decodeIfPresent(String.self, forKey: .narrator)
        narratorAr = try container.decodeIfPresent(String.self, forKey: .narratorAr)
        referenceDisplay = try container.decode(String.self, forKey: .referenceDisplay)
        collectionName = try container.decode(String.self, forKey: .collectionName)
        bookName = try container.decodeIfPresent(String.self, forKey: .bookName)
        chapterName = try container.decodeIfPresent(String.self, forKey: .chapterName)
        authenticity = try container.decode(OfflineAuthenticity.self, forKey: .authenticity)
        sourceEditions = try container.decodeIfPresent([String: [PublisherEdition]].self, forKey: .sourceEditions)
        let legacyIdentity = canonicalId == "\(provider):\(collectionSlug):\(providerHadithId)"
        let curatedIdentity = provider == "local_dump" && UUID(uuidString: canonicalId) != nil
        guard ["sunnah_now", "sunnah_com", "local_dump"].contains(provider),
            OfflineDumpValidation.validCollectionSlug(collectionSlug),
            OfflineDumpValidation.validProviderHadithId(providerHadithId),
            sourceEditions == nil ? legacyIdentity : curatedIdentity,
            !arabicText.isEmpty
        else {
            throw OfflineDumpError.badReference("drifted identity for \(providerHadithId)")
        }
        let grade = authenticity.kind == "unverified" ? "unknown" : (authenticity.normalizedGrade ?? "")
        guard Self.validGrades.contains(grade) else {
            throw OfflineDumpError.badReference("unknown grade for \(providerHadithId)")
        }
    }
}

struct OfflineBaseDump: Codable, Equatable, Sendable {
    let format: String
    let schemaVersion: Double
    let collectionSlug: String
    let collectionName: String
    let contentVersion: String
    let generatedAt: Double
    let license: OfflineLicenseRecord
    let hadiths: [OfflineDumpHadith]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = try container.decode(String.self, forKey: .format)
        schemaVersion = try container.decode(Double.self, forKey: .schemaVersion)
        collectionSlug = try container.decode(String.self, forKey: .collectionSlug)
        collectionName = try container.decode(String.self, forKey: .collectionName)
        contentVersion = try container.decode(String.self, forKey: .contentVersion)
        generatedAt = try container.decode(Double.self, forKey: .generatedAt)
        license = try container.decode(OfflineLicenseRecord.self, forKey: .license)
        hadiths = try container.decode([OfflineDumpHadith].self, forKey: .hadiths)
        let supported: Bool
        if schemaVersion == 2 {
            supported =
                format == "hadithly-content"
                && contentVersion.wholeMatch(of: /^od2:[0-9a-f]{64}$/) != nil
                && license.permitsOfflineUse && license.terms.permitsRedistribution == true
                && !hadiths.isEmpty && Set(hadiths.map(\.canonicalId)).count == hadiths.count
                && hadiths.allSatisfy { row in
                    guard let editions = row.sourceEditions, editions["ar"]?.count == 1 else { return false }
                    return row.volumeId == "1" && row.englishText == nil
                        && editions.allSatisfy { locale, variants in
                            !variants.isEmpty
                                && variants.allSatisfy { $0.isValid(locale: locale, rightsId: license.sourceKey) }
                        }
                }
        } else {
            supported =
                format == OfflineDumpValidation.baseFormat && schemaVersion == OfflineDumpValidation.schemaVersion
                && OfflineDumpValidation.validContentVersion(contentVersion)
                && hadiths.allSatisfy { $0.sourceEditions == nil }
        }
        guard supported,
            OfflineDumpValidation.validCollectionSlug(collectionSlug),
            hadiths.allSatisfy({ $0.collectionSlug == collectionSlug })
        else {
            throw OfflineDumpError.badReference("base dump envelope for \(collectionSlug)")
        }
    }
}

struct OfflinePackEntry: Codable, Equatable, Sendable {
    let canonicalId: String
    let language: String
    let content: String
    let source: String
    let sourceLabel: String
}

struct OfflineTranslationPack: Codable, Equatable, Sendable {
    let format: String
    let schemaVersion: Double
    let collectionSlug: String
    let language: String
    let baseContentVersion: String
    let contentVersion: String
    let generatedAt: Double
    let license: OfflineLicenseRecord
    let entries: [OfflinePackEntry]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = try container.decode(String.self, forKey: .format)
        schemaVersion = try container.decode(Double.self, forKey: .schemaVersion)
        collectionSlug = try container.decode(String.self, forKey: .collectionSlug)
        language = try container.decode(String.self, forKey: .language)
        baseContentVersion = try container.decode(String.self, forKey: .baseContentVersion)
        contentVersion = try container.decode(String.self, forKey: .contentVersion)
        generatedAt = try container.decode(Double.self, forKey: .generatedAt)
        license = try container.decode(OfflineLicenseRecord.self, forKey: .license)
        entries = try container.decode([OfflinePackEntry].self, forKey: .entries)
        let ids = entries.map(\.canonicalId)
        guard format == OfflineDumpValidation.packFormat,
              schemaVersion == OfflineDumpValidation.schemaVersion,
              OfflineDumpValidation.validCollectionSlug(collectionSlug),
              OfflineDumpValidation.validContentVersion(baseContentVersion),
              OfflineDumpValidation.validContentVersion(contentVersion),
              !language.isEmpty,
              !entries.isEmpty,
              Set(ids).count == ids.count,
              entries.allSatisfy({
                $0.canonicalId.hasPrefix("sunnah_now:\(collectionSlug):") && !$0.content.isEmpty
              })
        else {
            throw OfflineDumpError.badReference("translation pack envelope for \(collectionSlug)")
        }
    }
}

struct OfflineManifest: Codable, Equatable, Sendable {
    let format: String
    let schemaVersion: Double
    let kind: String
    let collectionSlug: String
    let locale: String?
    let contentVersion: String
    let baseContentVersion: String?
    let byteSize: Double
    let sha256: String
    let minAppVersion: String
    let generatedAt: Double
    let license: OfflineLicenseRecord
    let compatiblePacks: [String]
    let downloadUrl: String?
    let collectionName: String?
    let index: DevelopmentContentIndex?
    let locales: [DevelopmentContentLocale]?
    let savedReferences: DevelopmentSavedReferences?
    let offlineAccessUntil: Double?
    let editions: [ContentReleaseEdition]?
    var restrictedToAccount: Bool? = nil
    var protectedAccountSubject: String? = nil
    private(set) var chunks: [DevelopmentContentChunk]

    var developmentDisplayName: String { collectionName ?? DevelopmentContent.name }

    func matchesDevelopmentAuthorization(_ response: OfflineManifest) -> Bool {
        var authorization = self
        authorization.chunks = []
        return authorization == response
    }

    mutating func attachDevelopmentIndex(_ bytes: Data, referenceBytes: Data?) throws {
        guard let index, bytes.count == index.byteSize,
            OfflineDumpValidation.sha256Hex(bytes) == index.sha256,
            let origin = DevelopmentContent.objectOrigin(downloadUrl, kind: "pack", hash: sha256)
        else { throw OfflineDumpError.checksumMismatch("collection index") }
        let entries = try JSONDecoder().decode([DevelopmentContentIndex.Entry].self, from: bytes)
        let ids: [String]?
        if let savedReferences, let referenceBytes {
            ids = try savedReferences.ids(from: referenceBytes, for: index)
        } else {
            guard savedReferences == nil else { throw OfflineDumpError.badReference("Saved references") }
            ids = nil
        }
        guard entries.count == index.count,
            ids == nil && origin.hasPrefix("http://") || entries.allSatisfy({ $0.savedHadithId == nil })
        else { throw OfflineDumpError.badReference("collection index") }
        let resolved = entries.enumerated().map { offset, entry in
            DevelopmentContentChunk(
                number: entry.number, canonicalId: entry.canonicalId,
                byteSize: entry.byteSize, sha256: entry.sha256,
                downloadUrl: "\(origin)/chunk-\(entry.sha256).json", savedHadithId: ids?[offset] ?? entry.savedHadithId,
                packRecord: entry.packRecord)
        }
        guard validDevelopmentChunks(resolved, count: index.count, origin: origin) else {
            throw OfflineDumpError.badReference("collection index")
        }
        chunks = resolved
    }

    private func validDevelopmentChunks(_ entries: [DevelopmentContentChunk], count: Int, origin: String) -> Bool {
        let packRecords = entries.compactMap(\.packRecord)
        let validPackIndex =
            index == nil
            ? packRecords.isEmpty
            : packRecords.count == count && validPackRecords(packRecords)
        return validPackIndex
            && entries.count == count && Set(entries.map(\.number)).count == count
            && Set(entries.map(\.canonicalId)).count == count
            && entries.allSatisfy {
                OfflineDumpValidation.validProviderHadithId($0.number)
                    && OfflineDumpValidation.validSHA256($0.sha256) && (1...256_000).contains($0.byteSize)
                    && UUID(uuidString: $0.canonicalId) != nil
                    && DevelopmentContent.objectOrigin($0.downloadUrl, kind: "chunk", hash: $0.sha256) == origin
            }
    }

    private func validPackRecords(_ records: [DevelopmentPackRecord]) -> Bool {
        var next = records.first?.offset
        for record in records {
            guard record.offset == next, record.isValid(packSize: byteSize) else { return false }
            next = record.offset + record.byteSize + 1
        }
        return true
    }

    func isWithinOfflineAccessWindow(at date: Date = .now) -> Bool {
        offlineAccessUntil.map { date.timeIntervalSince1970 * 1_000 < $0 } ?? true
    }

    func permitsReleaseEditions(in row: OfflineDumpHadith) -> Bool {
        guard let editions else { return true }
        guard let available = row.sourceEditions, available["ar"]?.count == 1,
            row.volumeId == "1", row.englishText == nil
        else { return false }
        return available.allSatisfy { locale, variants in
            guard let allowed = editions.first(where: { $0.locale == locale }) else { return false }
            return variants.count == 1 && variants.allSatisfy { allowed.permits($0, rightsId: license.sourceKey) }
        }
    }

    private func validContentGrant() -> Bool {
        guard let until = offlineAccessUntil else {
            return editions == nil && collectionSlug == DevelopmentContent.slug
                && license.sourceKey == DevelopmentContent.rightsId
        }
        guard until.isFinite, until.rounded() == until, generatedAt > 0, until > generatedAt,
            let index, (1...4096).contains(index.count),
            let editions, let locales, (1...80).contains(editions.count),
            Set(editions.map(\.locale)).count == editions.count,
            editions.first(where: { $0.locale == "ar" })?.count == index.count
        else { return false }
        return locales
            == editions.map { DevelopmentContentLocale(locale: $0.locale, version: $0.version, count: $0.count) }
            && editions.allSatisfy {
                $0.locale.wholeMatch(of: /^[a-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$/) != nil
                    && !$0.edition.isEmpty && !$0.version.isEmpty && (1...index.count).contains($0.count)
                    && OfflineDumpValidation.validSHA256($0.snapshotSHA256)
            }
    }

    private func validDevelopmentManifest() -> Bool {
        guard kind == "base", validContentGrant(),
            contentVersion.wholeMatch(of: /^od2:[0-9a-f]{64}$/) != nil,
            license.permitsOfflineUse, byteSize.rounded() == byteSize,
            license.terms.permitsRedistribution == true,
            let origin = DevelopmentContent.objectOrigin(downloadUrl, kind: "pack", hash: sha256)
        else { return false }
        guard let index else {
            return savedReferences == nil && byteSize <= 1_000_000 && (1...128).contains(chunks.count)
                && validDevelopmentChunks(chunks, count: chunks.count, origin: origin)
        }
        let validReferences = restrictedToAccount == true ? savedReferences?.hasValidReceipt : savedReferences?.isValid
        return validReferences != false && byteSize <= 96_000_000 && (1...4096).contains(index.count)
            && (1...2_097_152).contains(index.byteSize) && OfflineDumpValidation.validSHA256(index.sha256)
            && DevelopmentContent.objectOrigin(index.downloadUrl, kind: "index", hash: index.sha256) == origin
            && (chunks.isEmpty || validDevelopmentChunks(chunks, count: index.count, origin: origin))
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = try container.decode(String.self, forKey: .format)
        schemaVersion = try container.decode(Double.self, forKey: .schemaVersion)
        kind = try container.decode(String.self, forKey: .kind)
        collectionSlug = try container.decode(String.self, forKey: .collectionSlug)
        locale = try container.decodeIfPresent(String.self, forKey: .locale)
        contentVersion = try container.decode(String.self, forKey: .contentVersion)
        baseContentVersion = try container.decodeIfPresent(String.self, forKey: .baseContentVersion)
        byteSize = try container.decode(Double.self, forKey: .byteSize)
        sha256 = try container.decode(String.self, forKey: .sha256)
        minAppVersion = try container.decode(String.self, forKey: .minAppVersion)
        generatedAt = try container.decode(Double.self, forKey: .generatedAt)
        license = try container.decode(OfflineLicenseRecord.self, forKey: .license)
        compatiblePacks = try container.decode([String].self, forKey: .compatiblePacks)
        downloadUrl = try container.decodeIfPresent(String.self, forKey: .downloadUrl)
        collectionName = try container.decodeIfPresent(String.self, forKey: .collectionName)
        index = try container.decodeIfPresent(DevelopmentContentIndex.self, forKey: .index)
        locales = try container.decodeIfPresent([DevelopmentContentLocale].self, forKey: .locales)
        savedReferences = try container.decodeIfPresent(DevelopmentSavedReferences.self, forKey: .savedReferences)
        offlineAccessUntil = try container.decodeIfPresent(Double.self, forKey: .offlineAccessUntil)
        editions = try container.decodeIfPresent([ContentReleaseEdition].self, forKey: .editions)
        restrictedToAccount = try container.decodeIfPresent(Bool.self, forKey: .restrictedToAccount)
        protectedAccountSubject = try container.decodeIfPresent(String.self, forKey: .protectedAccountSubject)
        chunks = try container.decodeIfPresent([DevelopmentContentChunk].self, forKey: .chunks) ?? []
        let supported: Bool
        if schemaVersion == 2 {
            supported = validDevelopmentManifest()
        } else {
            supported =
                schemaVersion == OfflineDumpValidation.schemaVersion
                && OfflineDumpValidation.validContentVersion(contentVersion) && chunks.isEmpty && savedReferences == nil
                && offlineAccessUntil == nil && editions == nil
        }
        guard supported, format == OfflineDumpValidation.manifestFormat,
            (restrictedToAccount == true) == (protectedAccountSubject?.isEmpty == false),
            restrictedToAccount != true || (offlineAccessUntil != nil && index != nil),
            kind == "base" || kind == "pack",
            OfflineDumpValidation.validCollectionSlug(collectionSlug),
            OfflineDumpValidation.validSHA256(sha256),
            byteSize > 0
        else {
            throw OfflineDumpError.badReference("manifest envelope for \(collectionSlug)")
        }
        if kind == "pack" {
            guard let base = baseContentVersion,
                  OfflineDumpValidation.validContentVersion(base)
            else {
                throw OfflineDumpError.incompatiblePack("pack manifest without a base content version")
            }
        }
    }

    /// Activation gate: schema, license, checksum, then pack compatibility.
    /// Throws so callers cannot ignore the reason. O2 calls this pre-activation.
    func assertValid(for bytes: Data, expectedBaseContentVersion: String? = nil) throws {
        guard schemaVersion == OfflineDumpValidation.schemaVersion || schemaVersion == 2 else {
            throw OfflineDumpError.unsupportedSchema(schemaVersion)
        }
        guard license.sourceKey.count > 0 else {
            throw OfflineDumpError.missingLicense(collectionSlug)
        }
        guard license.permitsOfflineUse else {
            if license.terms.kind != "verified" {
                throw OfflineDumpError.missingLicense(license.sourceKey)
            }
            throw OfflineDumpError.unlicensedSource(license.sourceKey)
        }
        guard Double(bytes.count) == byteSize else {
            throw OfflineDumpError.checksumMismatch("byte size for \(collectionSlug)")
        }
        guard OfflineDumpValidation.sha256Hex(bytes) == sha256 else {
            throw OfflineDumpError.checksumMismatch("SHA-256 for \(collectionSlug)")
        }
        if kind == "pack", let expected = expectedBaseContentVersion {
            guard baseContentVersion == expected else {
                throw OfflineDumpError.incompatiblePack(
                    "pack targets \(baseContentVersion ?? "none"), base is \(expected)"
                )
            }
        }
    }
}
