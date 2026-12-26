import Foundation

struct PublishedLayerChoice: Codable, Equatable, Sendable {
    let locale: String
    let editionId: String
    let revision: String
    let digest: String?

    init(_ coverage: LayeredLocalePage.Coverage) {
        locale = coverage.locale
        editionId = coverage.editionId
        revision = coverage.revision
        digest = coverage.manifestSHA256
    }

    func accepts(_ layer: AuthorizedLayer) -> Bool {
        layer.manifest.locale == locale && layer.manifest.edition.editionId == editionId
            && layer.manifest.edition.revision == revision && digest.map { $0 == layer.access.manifestSHA256 } != false
    }
}

struct VerifiedPublishedOmission: Error {
    let digest: String
}

/// Only an authorized, verified gap can request another edition. Errors are not substitutes.
enum PublishedReadingPolicy {
    static func read<Value>(
        locale: String, allowFallback: Bool,
        inventory: () async -> [LayeredLocalePage.Coverage],
        fetch: (LayeredLocalePage.Coverage?) async throws -> Value
    ) async throws -> (Value, Bool) {
        do { return try await (fetch(nil), false) } catch let gap as VerifiedPublishedOmission {
            guard allowFallback else { throw gap }
            let candidates = await inventory().filter {
                $0.locale == locale && $0.manifestSHA256 != nil && $0.manifestSHA256 != gap.digest
            }.sorted { $0.id < $1.id }
            var seen = Set<String>()
            for row in candidates.filter({ seen.insert($0.id).inserted }).prefix(2) {
                try Task.checkCancellation()
                do { return try await (fetch(row), true) } catch is VerifiedPublishedOmission { continue }
            }
            throw gap
        }
    }
}

struct PublishedReadingProfile: Codable, Equatable {
    var language: String?
    var preferred: [String: PublishedLayerChoice] = [:]
    var allowFallback = false
    var comparison: PublishedLayerChoice?
    private var sourceReferenceEdition: String?

    static func restored(key: String, referenceEdition: String) -> Self {
        var profile =
            UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
        if profile.sourceReferenceEdition != referenceEdition {
            profile.preferred.removeAll()
            profile.comparison = nil
            profile.allowFallback = false
        }
        profile.language = nil
        profile.sourceReferenceEdition = referenceEdition
        return profile
    }

    // An explicit publisher selection made in the Reader pins its reference
    // even if an older build did not create the Library's separate preference.
    static func explicitReference(key: String, locale: String) -> String? {
        guard let data = UserDefaults.standard.data(forKey: key),
            let profile = try? JSONDecoder().decode(Self.self, from: data),
            profile.preferred[locale] != nil
        else { return nil }
        return profile.sourceReferenceEdition
    }

    func acceptsGuestPosition(_ position: GuestLayeredReadingPosition) -> Bool {
        guard comparison == nil, !allowFallback else { return false }
        guard let edition = position.translation, let choice = preferred[position.language] else { return true }
        return choice.locale == position.language && choice.editionId == edition.editionID
            && choice.revision == edition.revision && (choice.digest == nil || choice.digest == edition.manifestDigest)
    }

    func allowsResolution(for locale: String) -> Bool {
        preferred[locale] == nil || allowFallback
    }

    static func key(reference: String, subject: String?) -> String {
        "reader.unified.v1." + LayeredContent.digest(Data("\(subject ?? "-guest-")\u{0}\(reference)".utf8))
    }
}

enum PublishedReadingFailure: Error, Equatable {
    case missingText, notDownloaded, offline, accessUnavailable, requestFailed, unverifiedMapping, unavailable
    case wifiOnly

    var label: String {
        switch self {
        case .missingText: "This edition does not translate this passage."
        case .notDownloaded: "This translation is not downloaded on this device."
        case .offline: "Offline. This text could not be opened."
        case .wifiOnly: "Wi-Fi only"
        case .accessUnavailable: "Access to this edition has expired or was withdrawn."
        case .requestFailed: "The translation could not be loaded."
        case .unverifiedMapping: "No verified translation for this passage and edition."
        case .unavailable: "No accessible edition for this selection."
        }
    }

    init(_ error: Error) {
        switch error {
        case let failure as PublishedReadingFailure: self = failure
        case is VerifiedPublishedOmission: self = .missingText
        case OfflineDownloadError.wifiOnly: self = .wifiOnly
        case LayeredContentError.expired, LayeredInstallation.Failure.denied, OfflineDownloadError.httpStatus(403):
            self = .accessUnavailable
        case _ where isLayeredNetworkUnavailable(error): self = .offline
        default: self = .requestFailed
        }
    }
}

struct PublishedReadingBlock {
    let text: ReaderTranslation
    let locale: String
    let digest: String
    let expiresAt: Double
    let sourceReference: String
    var chapterTitle: String? = nil

    func publisherExplanation(
        for rendered: ReaderTranslation, locale selectedLocale: String, now: Double
    ) -> String? {
        guard locale == selectedLocale, locale != "ar", !digest.isEmpty, expiresAt > now,
            text.source == "official", rendered.source == "official",
            text.translationId.utf8.elementsEqual(rendered.translationId.utf8),
            text.translation.utf8.elementsEqual(rendered.translation.utf8),
            let details = text.layeredPublisherDetails,
            let rawCredit = text.layeredDisplayCredit
        else { return nil }
        let body = details.explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        let credit = rawCredit.trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty || credit.isEmpty ? nil : body
    }
}

enum PublishedReadingOutcome {
    case available(PublishedReadingBlock)
    case unavailable(PublishedReadingFailure)
}

enum PublishedReadingRole { case main, comparison, matched, fallback }
