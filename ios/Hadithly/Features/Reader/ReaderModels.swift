import ConvexMobile
import Foundation
struct ReaderAnchorFrame: Equatable {
    let minY: CGFloat
    let height: CGFloat
}

/// Wire types for the reader, decoded straight from Convex action results.

struct ReaderAuthenticity: Codable, Equatable {
    let kind: String
    let normalizedGrade: String?
    let claimScope: String
    let sourceLabel: String
    let sourceName: String
    let sourceUrl: String
    let verificationMethod: String

    var displayLabel: String {
        switch (claimScope, normalizedGrade) {
        case ("hadith", let grade?):
            return "\(grade.capitalized) hadith · \(sourceName)"
        case ("collection", let grade?):
            return "\(grade.capitalized) collection scope · \(sourceName)"
        default:
            return "Authenticity not verified · \(sourceName)"
        }
    }
}

struct ReaderHadith: Decodable, Identifiable, Equatable {
    let _id: String
    let provider: String
    let canonicalId: String
    let providerHadithId: String
    let collectionSlug: String
    let volumeId: String?
    let chapterId: String?
    let arabicText: String
    let englishText: String?
    let narrator: String?
    /// Provider Arabic narrator line (R6 round 3). Optional so rows cached
    /// before this field existed keep decoding; missing stays hidden.
    let narratorAr: String?
    let referenceDisplay: String
    private(set) var arabicManifestDigest: String?
    private(set) var layeredPrimaryNumber: String? = nil
    let collectionName: String
    let chapterName: String?
    let authenticity: ReaderAuthenticity
    let sourceEditions: [String: [PublisherEdition]]?
    let layeredArabicIndexSHA256: String?
    let layeredArabicEdition: LayeredEdition?
    let layeredSourceRecordID: String?
    let layeredLegacyAnchor: ReadingPositionAnchor?
    let layeredPublisherDetails: LayeredPublisherDetails?
    let layeredGrades: [LayeredPassage.Grade]?

    var id: String { _id }

    private enum CodingKeys: String, CodingKey {
        case _id, provider, canonicalId, providerHadithId, collectionSlug, volumeId, chapterId, arabicText, englishText
        case narrator, narratorAr, referenceDisplay, collectionName, chapterName, authenticity, sourceEditions
        case layeredArabicIndexSHA256, layeredArabicEdition, layeredSourceRecordID, layeredLegacyAnchor
        case layeredPublisherDetails, layeredGrades
    }

    var rangeDisplayNumber: String? {
        let label = provider == "layered" ? layeredPrimaryNumber : providerHadithId
        guard let label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return label
    }

    var readingReference: String {
        guard provider == "layered" else { return referenceDisplay }
        return layeredPrimaryNumber.map { "\(collectionName) · \($0)" } ?? collectionName
    }

    /// Internal id used by actions/ai:translateHadith.
    var internalId: String {
        canonicalId
    }

    /// Memberwise init with a defaulted `narratorAr` (a defaulted `let`
    /// would otherwise drop out of the synthesized memberwise init).
    /// Synthesized `Decodable` conformance is unaffected.
    init(
        _id: String,
        provider: String,
        canonicalId: String,
        providerHadithId: String,
        collectionSlug: String,
        volumeId: String?,
        chapterId: String?,
        arabicText: String,
        englishText: String?,
        narrator: String?,
        narratorAr: String? = nil,
        referenceDisplay: String,
        layeredPrimaryNumber: String? = nil,
        collectionName: String,
        chapterName: String?,
        authenticity: ReaderAuthenticity,
        sourceEditions: [String: [PublisherEdition]]? = nil,
        arabicManifestDigest: String? = nil,
        layeredArabicIndexSHA256: String? = nil,
        layeredArabicEdition: LayeredEdition? = nil,
        layeredSourceRecordID: String? = nil,
        layeredLegacyAnchor: ReadingPositionAnchor? = nil,
        layeredPublisherDetails: LayeredPublisherDetails? = nil,
        layeredGrades: [LayeredPassage.Grade]? = nil
    ) {
        self._id = _id
        self.provider = provider
        self.canonicalId = canonicalId
        self.providerHadithId = providerHadithId
        self.collectionSlug = collectionSlug
        self.volumeId = volumeId
        self.chapterId = chapterId
        self.arabicText = arabicText
        self.englishText = englishText
        self.narrator = narrator
        self.narratorAr = narratorAr
        self.referenceDisplay = referenceDisplay
        self.layeredPrimaryNumber = layeredPrimaryNumber
        self.collectionName = collectionName
        self.chapterName = chapterName
        self.authenticity = authenticity
        self.sourceEditions = sourceEditions
        self.arabicManifestDigest = arabicManifestDigest
        self.layeredArabicIndexSHA256 = layeredArabicIndexSHA256
        self.layeredArabicEdition = layeredArabicEdition
        self.layeredSourceRecordID = layeredSourceRecordID
        self.layeredLegacyAnchor = layeredLegacyAnchor
        self.layeredPublisherDetails = layeredPublisherDetails
        self.layeredGrades = layeredGrades
    }
}

struct ReaderPageResult: Decodable {
    let items: [ReaderHadith]
    let page: Int
    let pageSize: Int
    let totalPages: Int
    let hasMore: Bool
    let contentVersion: String?
    let paginationVersion: Double?
    let pageKey: String?

    /// Skipped-by-jump pages start as page == 0 sentinels and load on demand.
    var isPlaceholder: Bool { page == 0 }
}

struct OutlineChapter: Decodable, Identifiable, Equatable {
    let chapterId: String?
    let title: String
    let arabicTitle: String?
    let hadithCount: Int
    let firstProviderHadithId: String
    let isBookHeading: Bool
    let isLayeredHeading: Bool

    var id: String { chapterId ?? "\(title)|\(firstProviderHadithId)" }

    init(
        chapterId: String? = nil,
        title: String,
        arabicTitle: String? = nil,
        hadithCount: Int,
        firstProviderHadithId: String,
        isBookHeading: Bool = false,
        isLayeredHeading: Bool = false
    ) {
        self.chapterId = chapterId
        self.title = title
        self.arabicTitle = arabicTitle
        self.hadithCount = hadithCount
        self.firstProviderHadithId = firstProviderHadithId
        self.isBookHeading = isBookHeading
        self.isLayeredHeading = isLayeredHeading
    }

    private enum CodingKeys: String, CodingKey {
        case chapterId, title, arabicTitle, hadithCount, firstProviderHadithId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        chapterId = try container.decodeIfPresent(String.self, forKey: .chapterId)
        title = try container.decode(String.self, forKey: .title)
        arabicTitle = try container.decodeIfPresent(String.self, forKey: .arabicTitle)
        hadithCount = try Self.decodeCount(container, key: .hadithCount)
        firstProviderHadithId = try container.decode(String.self, forKey: .firstProviderHadithId)
        isBookHeading = false
        isLayeredHeading = false
    }

    /// Convex numbers arrive as Double; pre-R5 fixtures may carry Int.
    private static func decodeCount(
        _ container: KeyedDecodingContainer<CodingKeys>,
        key: CodingKeys
    ) throws -> Int {
        if let int = try? container.decode(Int.self, forKey: key) { return int }
        let double = try container.decode(Double.self, forKey: key)
        return Int(double)
    }
}

struct OutlineVolume: Decodable, Identifiable, Equatable {
    let volumeId: String
    let title: String
    let firstChapterTitle: String?
    let firstChapterArabicTitle: String?
    let minProviderHadithId: String?
    let maxProviderHadithId: String?
    let hadithCount: Int
    /// Source-provided chapters (R5). Nil for outlines cached before R5;
    /// those volumes keep rendering exactly as before.
    let chapters: [OutlineChapter]?

    var id: String { volumeId }
    var displayTitle: String { title.isEmpty ? volumeId : title }

    var navigationTitle: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, ReaderVolumeTitle.volumeNumber(in: name) == nil, name != volumeId { return name }
        if let first = firstChapterTitle ?? chapters?.first?.title, !first.isEmpty { return first }
        if !name.isEmpty, name != volumeId { return name }
        let raw = volumeId.hasPrefix("volume-") ? String(volumeId.dropFirst("volume-".count)) : volumeId
        if let number = Int(raw), number > 0 { return "Volume \(number)" }
        return "Volume"
    }

    init(
        volumeId: String,
        title: String,
        firstChapterTitle: String? = nil,
        hadithCount: Int,
        chapters: [OutlineChapter]? = nil,
        minProviderHadithId: String? = nil,
        maxProviderHadithId: String? = nil,
        firstChapterArabicTitle: String? = nil
    ) {
        self.volumeId = volumeId
        self.title = title
        self.firstChapterTitle = firstChapterTitle
        self.firstChapterArabicTitle = firstChapterArabicTitle
        self.hadithCount = hadithCount
        self.chapters = chapters
        self.minProviderHadithId = minProviderHadithId
        self.maxProviderHadithId = maxProviderHadithId
    }

    private enum CodingKeys: String, CodingKey {
        case volumeId, title, firstChapterTitle, firstChapterArabicTitle, hadithCount, chapters, minProviderHadithId,
            maxProviderHadithId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        volumeId = try container.decode(String.self, forKey: .volumeId)
        title = try container.decode(String.self, forKey: .title)
        firstChapterTitle = try container.decodeIfPresent(String.self, forKey: .firstChapterTitle)
        firstChapterArabicTitle = try container.decodeIfPresent(String.self, forKey: .firstChapterArabicTitle)
        if let int = try? container.decode(Int.self, forKey: .hadithCount) {
            hadithCount = int
        } else {
            hadithCount = Int(try container.decode(Double.self, forKey: .hadithCount))
        }
        chapters = try container.decodeIfPresent([OutlineChapter].self, forKey: .chapters)
        minProviderHadithId = try container.decodeIfPresent(String.self, forKey: .minProviderHadithId)
        maxProviderHadithId = try container.decodeIfPresent(String.self, forKey: .maxProviderHadithId)
    }
}

struct CollectionOutlineResult: Decodable {
    let volumes: [OutlineVolume]
    let canonicalVolumeId: String?

    init(volumes: [OutlineVolume], canonicalVolumeId: String? = nil) {
        self.volumes = volumes
        self.canonicalVolumeId = canonicalVolumeId
    }
}

struct ReaderCitation: Decodable, Hashable {
    let url: String
    let title: String?
    let domain: String?
}

struct ReaderTranslation: Decodable {
    /// Convex `translations` row id, used by the report action.
    let translationId: String
    let translation: String
    let confidence: Double?
    let riskFlags: [String]
    let glossaryNotes: [String]
    let source: String
    let sourceLabel: String
    let aiModel: String?
    let groundingUsed: Bool
    let citations: [ReaderCitation]
    let sourceReferenceUrl: String?
    let cached: Bool
    var layeredPublisherDetails: LayeredPublisherDetails? = nil
    var layeredSourceReference: String? = nil
    var layeredPrimaryNumber: String? = nil
    var layeredDisplayCredit: String? = nil
    var layeredLicenseLabel: String? = nil
    var layeredPublisher: String? = nil

    private enum CodingKeys: String, CodingKey {
        case translationId, translation, confidence, riskFlags, glossaryNotes, source, sourceLabel, aiModel
        case groundingUsed, citations, sourceReferenceUrl, cached, layeredPublisherDetails, layeredSourceReference
        case layeredDisplayCredit, layeredLicenseLabel
    }

    var layeredCreditLine: String {
        [layeredDisplayCredit ?? sourceLabel, layeredSourceReference].compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

struct CuratedTranslationLookup: Decodable {
    let canonicalId: String
    let outcome: CuratedTranslationState
}

struct CuratedTranslationState: Decodable {
    enum State: String, Decodable {
        case publisher, shared, missing, unavailable, offline, checking
    }

    struct Shared: Decodable, Equatable {
        let revisionId: String
        let originalRevision: String
        let locale: String
        let kind: String
        let content: String
        let validUntil: Double
    }

    let state: State
    var translation: Shared?
    var generationAvailable: Bool?
}

struct CuratedGenerationTarget: Decodable, Equatable {
    let collectionSlug: String
    let contentVersion: String
    let canonicalId: String
    let locale: String

    var arguments: [String: ConvexEncodable?] {
        [
            "collectionSlug": collectionSlug, "contentVersion": contentVersion, "canonicalId": canonicalId,
            "locale": locale,
        ]
    }
}

struct CuratedCorrectionTarget {
    let passage: CuratedGenerationTarget
    let originalRevision: String
    let revisionId: String

    var arguments: [String: ConvexEncodable?] {
        var arguments = passage.arguments
        arguments["originalRevision"] = originalRevision
        arguments["revisionId"] = revisionId
        return arguments
    }
}

struct CuratedGenerationAdmission: Decodable {
    let kind: String
    let jobId: String?
}

struct CuratedGenerationUpdate: Decodable {
    enum Phase: String, Decodable {
        case queued, generating, complete, failed, cancelled, superseded
        case verifyingSource = "verifying_source"
    }

    struct Result: Decodable {
        struct Comparison: Decodable {
            let sourceUrl: URL
        }

        let content: String
        let expiresAt: Double
        let comparison: Comparison?
    }

    let target: CuratedGenerationTarget
    let originalRevision: String
    let phase: Phase
    let result: Result?
    let retryAt: Double?
}

struct PublicationAvailability: Decodable {
    let translationId: String
    let available: Bool
    let validUntil: Double?
}

enum ReaderPublicationPolicy {
    static func keepingAvailable(_ translations: [String: ReaderModel.TranslationState], statuses: [PublicationAvailability], now: Double) -> [String: ReaderModel.TranslationState] {
        translations.filter { _, state in
            guard case .loaded(let translation) = state,
                  let status = statuses.first(where: { $0.translationId == translation.translationId }) else { return true }
            return status.available && (status.validUntil.map { $0 > now } ?? true)
        }
    }
}

struct StoredReaderTranslation: Decodable {
    let _id: String
    let content: String
    let source: String
    let sourceLabel: String
    let aiModel: String?
    let confidence: Double?
    let riskFlags: [String]?
    let groundingUsed: Bool
    let citations: [ReaderCitation]?
    let sourceReferenceUrl: String?

    var readerTranslation: ReaderTranslation {
        ReaderTranslation(translationId: _id, translation: content, confidence: confidence,
                          riskFlags: riskFlags ?? [], glossaryNotes: [], source: source, sourceLabel: sourceLabel,
                          aiModel: aiModel, groundingUsed: groundingUsed, citations: citations ?? [],
                          sourceReferenceUrl: sourceReferenceUrl, cached: true)
    }
}

struct TranslationAIReview: Decodable, Equatable, Sendable {
    let model: String
    let score: Double
    let riskFlags: [String]
    let missingMeaning: [String]?
    let addedMeaning: [String]?
    let glossaryIssues: [String]?
    let recommendation: String

    var reviewNotes: [String] {
        riskFlags
            + (missingMeaning ?? []).map { "Missing meaning: \($0)" }
            + (addedMeaning ?? []).map { "Added meaning: \($0)" }
            + (glossaryIssues ?? []).map { "Terminology: \($0)" }
    }
}

struct TranslationSubmissionResult: Decodable, Equatable, Sendable {
    let submissionId: String
    let aiReview: TranslationAIReview
    let status: String
}

struct TranslationReportResult: Decodable, Equatable, Sendable {
    let ok: Bool
}

/// Maps Convex action failures to reader-facing states. The backend reports
/// the quota wall with the literal message "AI_GENERATION_QUOTA_EXCEEDED"
/// (convex/quotas.ts) and guests fail requireIdentity with "Unauthenticated".
enum TranslationFailure: Equatable {
    case quotaExceeded
    case requiresSignIn
    case failed(String)

    var retryAt: Double? {
        guard case .failed(let message) = self,
              let regex = try? NSRegularExpression(pattern: #"retryAt["\\\s]*[:=]\s*([0-9]+)"#),
              let match = regex.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)),
              let range = Range(match.range(at: 1), in: message) else { return nil }
        return Double(message[range])
    }

    init(error: Error) {
        self.init(message: ReaderModels.errorMessage(of: error))
    }

    init(message: String) {
        if message.contains("AI_GENERATION_QUOTA_EXCEEDED") {
            self = .quotaExceeded
        } else if message.lowercased().contains("unauthenticated") {
            self = .requiresSignIn
        } else {
            self = .failed(message)
        }
    }
}

enum CopyAttribution {
    static func line(collection: String, id: String?, source: String, isAI: Bool, locale: Locale) -> String {
        let number = id.map { " · \(AppLocalization.string("Hadith", locale: locale)) \($0)" } ?? ""
        return "— \(collection)\(number) · \(source)"
            + (isAI ? " · " + AppLocalization.string("AI translation", locale: locale) : "")
    }
}

func savedFolderFilterTitle(_ name: String?, locale: Locale) -> String {
    name ?? AppLocalization.string("All folders", locale: locale)
}

extension ReadingPosition {
    func matchesEntryPage(_ page: ReaderPageResult) -> Bool {
        let layered = contentVersion.hasPrefix("cv1:layered:")
        if layered && (page.contentVersion != contentVersion || page.pageKey != pageKey) { return false }
        return page.items.filter { row in
            (!layered || row.provider == "layered") && row.collectionSlug == anchor.collectionSlug
                && row.shareAnchor == anchor
        }.count == 1
    }
}

extension ReaderHadith {
    func matchesSavedEntry(id: String, collection: String, number: String, provider: String?) -> Bool {
        guard let anchor = shareAnchor, anchor.collectionSlug == collection, anchor.providerHadithId == number else {
            return false
        }
        guard provider.map({ anchor.provider == $0 }) ?? true else { return false }
        if _id == id { return true }
        return self.provider != "layered" && provider != nil && _id == canonicalId
    }

    var shareAnchor: ReadingPositionAnchor? {
        if provider == "layered" { return layeredLegacyAnchor }
        guard canonicalId == "\(provider):\(collectionSlug):\(providerHadithId)" else { return nil }
        return .init(provider: provider, collectionSlug: collectionSlug, providerHadithId: providerHadithId)
    }
}

struct ReaderCopyTranslation: Equatable {
    let text: String
    let source: String
    let isAI: Bool
}

enum ReaderShare {
    static func canonicalURL(collectionSlug: String, providerHadithId: String, provider: String) -> URL? {
        guard SyncPositionRowReaderTargetReferenceProvider(rawValue: provider) != nil,
            CanonicalHadithLink.parse(collectionSlug: collectionSlug, providerHadithId: providerHadithId) != nil
        else { return nil }
        return URL(string: "https://hadithly.app/hadith/\(provider)/\(collectionSlug)/\(providerHadithId)")
    }

    static func canonicalURL(for ref: HadithRef) -> URL? {
        guard let provider = ref.provider, let number = ref.hadithNumber else { return nil }
        return canonicalURL(collectionSlug: ref.collectionSlug, providerHadithId: number, provider: provider)
    }

    static func canonicalURL(for hadith: ReaderHadith) -> URL? {
        guard let anchor = hadith.shareAnchor else { return nil }
        return canonicalURL(
            collectionSlug: anchor.collectionSlug, providerHadithId: anchor.providerHadithId, provider: anchor.provider)
    }

    /// Validates a jump-to-reference / hadith-number field against the same
    /// provider-hadith-id pattern the canonical links enforce.
    static func isValidReferenceNumber(_ number: String, collectionSlug: String = "bukhari") -> Bool {
        CanonicalHadithLink.parse(collectionSlug: collectionSlug, providerHadithId: number) != nil
    }

    static func visibleTranslation(
        for hadith: ReaderHadith, language: String, visible: Bool, loaded: ReaderTranslation?,
        curated: CuratedTranslationState?, draft: CuratedGenerationUpdate.Result?,
        opened: LayeredGenerationUpdate.Result?, now: Double, locale: Locale
    ) -> ReaderCopyTranslation? {
        guard visible, language != "ar" else { return nil }
        func shared(_ content: String, _ kind: String) -> ReaderCopyTranslation {
            .init(
                text: content,
                source: kind == "community" ? AppLocalization.string("Community", locale: locale) : "Hadithly AI",
                isAI: kind == "gemini_ai")
        }
        func stored(_ translation: ReaderTranslation) -> ReaderCopyTranslation {
            .init(
                text: translation.translation,
                source: hadith.provider == "layered" ? translation.layeredCreditLine : translation.sourceLabel,
                isAI: translation.source == "gemini_ai")
        }
        if hadith.provider == "layered" {
            if let loaded { return stored(loaded) }
            if let opened { return shared(opened.content, opened.shared?.kind ?? "gemini_ai") }
        } else if let editions = hadith.sourceEditions {
            if let edition = editions[language]?.first, let text = edition.text {
                return .init(text: text, source: edition.source.label, isAI: false)
            }
            if let result = curated?.translation, result.locale == language, result.validUntil > now {
                return shared(result.content, result.kind)
            }
            if curated?.generationAvailable == true, let draft, draft.expiresAt > now {
                return shared(draft.content, "gemini_ai")
            }
        } else if loaded?.source != "official", language == "en", let english = hadith.englishText, !english.isEmpty {
            return .init(text: english, source: hadith.authenticity.sourceName, isAI: false)
        } else if let loaded {
            return stored(loaded)
        }
        return nil
    }

    /// Formats copied text: the visible Arabic when shown, the visible
    /// translation when shown, then a source line. The URL is never part of
    /// copied text; the AI suffix appears only when the copied translation
    /// itself is AI-generated.
    static func copyText(
        for hadith: ReaderHadith,
        arabicVisible: Bool,
        translationVisible: Bool,
        translationText: String?,
        translationIsAI: Bool,
        locale: Locale,
        translationEdition: String? = nil
    ) -> String {
        var parts: [String] = []
        let arabicIncluded = arabicVisible && !hadith.arabicText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if arabicIncluded {
            parts.append(hadith.arabicText)
        }
        if translationVisible,
           let translation = translationText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !translation.isEmpty {
            parts.append(translation)
        }
        let translationIncluded = translationVisible
            && !(translationText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let arabicSource = hadith.layeredArabicEdition?.publisher ?? hadith.authenticity.sourceName
        let source =
            if let translationEdition, translationIncluded {
                arabicIncluded && arabicSource != translationEdition
                    ? "\(arabicSource) · \(translationEdition)" : translationEdition
            } else {
                arabicSource
            }
        let sourceLine = CopyAttribution.line(
            collection: hadith.collectionName, id: hadith.rangeDisplayNumber,
            source: source, isAI: translationIncluded && translationIsAI, locale: locale
        )
        if parts.isEmpty { return sourceLine }
        return parts.joined(separator: "\n\n") + "\n\n" + sourceLine
    }
}

enum ReaderModels {
    /// The seven collections, in reading order. Mirrors
    /// DEFAULT_COLLECTION_ORDER in backend/convex/lib/sunnahNow.ts.
    static let collections: [(slug: String, name: String)] = [
        ("bukhari", "Sahih al-Bukhari"),
        ("muslim", "Sahih Muslim"),
        ("sunan-nasai", "Sunan an-Nasa'i"),
        ("abu-dawood", "Abu Dawood"),
        ("tirmidhi", "Jami` at-Tirmidhi"),
        ("ibn-majah", "Ibn Majah"),
        ("mishkat-al-masabih", "Mishkat al-Masabih"),
    ]

    static func errorMessage(of error: Error) -> String {
        if case let ClientError.ServerError(msg) = error {
            return msg
        }
        if case let ClientError.ConvexError(data) = error {
            return data
        }
        return error.localizedDescription
    }

    /// Reverse lookup used by guest-side saved items, which only store the
    /// collection's display name.
    static func collectionSlug(forName name: String?) -> String {
        guard let name else { return "bukhari" }
        if name == DevelopmentContent.name || name == "HadeethEnc · Curated encyclopedia" {
            return DevelopmentContent.slug
        }
        return collections.first {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }?.slug ?? "bukhari"
    }
}
