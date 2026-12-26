import Combine
import ConvexMobile
import Foundation
import Observation

/// Watches one compact progress stream. Counts come from backend summaries;
/// the Library never downloads chapter outlines just to show a count.
@MainActor
@Observable
final class LibraryModel {
    struct ProgressSummary: Decodable, Equatable {
        let collectionSlug: String
        let state: String
        let totalHadiths: Double?
        let readOrdinal: Double?
    }
    private(set) var isLoading = true
    private(set) var progressScope: UUID?
    private(set) var progressSummaries: [String: ProgressSummary] = [:]

    private var cancellables: Set<AnyCancellable> = []

#if DEBUG
    func seedPreview(loading: Bool, progressExamples: Bool = false) {
        isLoading = loading
        if !loading {
            progressSummaries = Dictionary(uniqueKeysWithValues: ReaderModels.collections.map {
                ($0.slug, ProgressSummary(collectionSlug: $0.slug, state: "unopened", totalHadiths: nil, readOrdinal: nil))
            })
            if progressExamples {
                progressSummaries["bukhari"] = ProgressSummary(collectionSlug: "bukhari", state: "in_progress", totalHadiths: 10, readOrdinal: 3)
                progressSummaries["sunan-nasai"] = ProgressSummary(collectionSlug: "sunan-nasai", state: "completed", totalHadiths: 10, readOrdinal: 10)
                progressSummaries["abu-dawood"] = ProgressSummary(collectionSlug: "abu-dawood", state: "stale", totalHadiths: nil, readOrdinal: nil)
                progressSummaries.removeValue(forKey: "tirmidhi")
            }
        }
    }
    #endif

    func stop() {
        cancellables.removeAll()
        progressScope = nil
        progressSummaries = [:]
        isLoading = false
    }

    func start(convex: ConvexClientWithAuth<String>, scope: UUID) {
        guard progressScope != scope else { return }
        cancellables.removeAll()
        progressScope = scope
        progressSummaries = [:]
        isLoading = true
        // A reconnecting subscription may never complete. Keep listening for
        // real summaries, but don't show indeterminate bars indefinitely.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(12))
            if self?.progressScope == scope { self?.isLoading = false }
        }
        convex.subscribe(
            to: "library:listCollectionProgressSummaries",
            with: [:],
            yielding: [ProgressSummary].self
        )
        .receive(on: DispatchQueue.main)
        .sink(
            receiveCompletion: { [weak self] _ in
                if self?.progressScope == scope { self?.isLoading = false }
            },
            receiveValue: { [weak self] summaries in
                guard self?.progressScope == scope else { return }
                self?.isLoading = false
                self?.progressSummaries = Dictionary(uniqueKeysWithValues: summaries.map { ($0.collectionSlug, $0) })
            }
        )
        .store(in: &cancellables)
    }
}

enum LibraryPositionEvidence: Equatable {
    case absent, exact, stale
}

extension LibraryModel.ProgressSummary {
    /// Real collection summaries keep their numbers. A local position establishes
    /// that reading began, never its ordinal or total.
    static func resolved(slug: String, summary: Self?, position: LibraryPositionEvidence, ready: Bool) -> Self? {
        let authoritative = summary.flatMap { $0.collectionSlug == slug ? $0 : nil }
        if let authoritative, ["in_progress", "completed", "stale"].contains(authoritative.state) {
            return authoritative
        }
        switch position {
        case .exact: return .init(collectionSlug: slug, state: "in_progress", totalHadiths: nil, readOrdinal: nil)
        case .stale: return .init(collectionSlug: slug, state: "stale", totalHadiths: nil, readOrdinal: nil)
        case .absent:
            if authoritative?.state == "unopened" { return authoritative }
            return ready
                ? .init(collectionSlug: slug, state: "unopened", totalHadiths: nil, readOrdinal: nil) : authoritative
        }
    }
}

struct LibraryEditionGroup: Identifiable {
    struct Edition: Identifiable, Equatable, Sendable {
        let slug: String
        let name: String
        var id: String { slug }

        var source: String {
            switch LibraryEditionGroup.sourceBySlug[slug] {
            case "samt": "Samt"
            case "mhashim": "mhashim6"
            case "fawaz", "fawazAlternate": "Fawaz"
            case "standard": "Sunnah.now"
            case "sunnah_com": "Sunnah.com"
            default: name
            }
        }

        var displayName: String {
            let label = source == name ? name : "\(source) · \(name)"
            return isUnvocalizedFawaz ? "\(label) · Without diacritics" : label
        }

        var isUnvocalizedFawaz: Bool { LibraryEditionGroup.sourceBySlug[slug] == "fawazAlternate" }
    }

    let id: String
    private(set) var editions: [Edition]
    var primary: Edition { editions[0] }
    var readingEdition: Edition { editions.first { $0.slug == Self.defaults[id] } ?? primary }
    func readingEdition(
        language: String, preferred: String?, recent: String?, supportsStandard: Bool = true,
        offlineBase: String? = nil, downloaded: (String) -> Bool
    ) -> Edition {
        if let pinned = editions.first(where: { $0.slug == preferred }) { return pinned }
        if let resumed = editions.first(where: { $0.slug == recent }) { return resumed }
        if language != "ar", let local = editions.first(where: { downloaded($0.slug) }) { return local }
        if let offline = editions.first(where: { $0.slug == offlineBase }) { return offline }
        if language == "en", supportsStandard,
            let standard = editions.first(where: { Self.sourceBySlug[$0.slug] == "standard" })
        {
            return standard
        }
        let fallback = readingEdition
        if !supportsStandard, Self.sourceBySlug[fallback.slug] == "standard",
            let layered = editions.first(where: { Self.sourceBySlug[$0.slug] != "standard" })
        {
            return layered
        }
        return fallback
    }

    static func referencePreference(_ work: String, subject: String?) -> String {
        "reader.work." + PublishedReadingProfile.key(reference: work, subject: subject)
    }

    var title: String { Self.titles[id] ?? Self.collectionDisplayTitle(for: primary.slug, original: primary.name) }
    var routeSlugs: [String] { editions.map(\.slug) }
    func mayHaveUnloadedEditions(catalogIncomplete: Bool) -> Bool {
        catalogIncomplete
            && Self.works.first { $0.workId == id }?.editions.contains {
                !routeSlugs.contains($0.slug)
            } == true
    }

    private struct Work: Decodable {
        struct Member: Decodable {
            let slug: String
            let source: String
        }
        let workId: String
        let title: String
        let editions: [Member]
        let preferredSlug: String?
    }

    private static let works: [Work] = {
        guard let url = Bundle.main.url(forResource: "unified-reading-work-catalog", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return [] }
        return (try? JSONDecoder().decode([Work].self, from: data)) ?? []
    }()
    private static let sourceBySlug = Dictionary(
        uniqueKeysWithValues: works.flatMap { w in w.editions.map { ($0.slug, $0.source) } })
    private static let workBySlug = Dictionary(
        uniqueKeysWithValues: works.flatMap { w in w.editions.map { ($0.slug, w.workId) } })
    private static let titles = Dictionary(uniqueKeysWithValues: works.map { ($0.workId, $0.title) })
    private static let defaults = Dictionary(
        uniqueKeysWithValues: works.compactMap { w in w.preferredSlug.map { (w.workId, $0) } })
    // BEGIN collection display titles (generated; scripts/content/collection_titles.py)
    static func collectionDisplayTitle(for slug: String, original: String) -> String {
        switch slug {
        case "bukhari", "samt-bukhari", "mhashim6-bukhari", "fawaz-ara-bukhari", "fawaz-ara-bukhari1",
            "sunnah-com-bukhari":
            return "Sahih al-Bukhari"
        case "muslim", "sahih-muslim", "samt-muslim", "mhashim6-muslim", "fawaz-ara-muslim", "fawaz-ara-muslim1",
            "sunnah-com-muslim":
            return "Sahih Muslim"
        case "nasai", "sunan-nasai", "samt-nasai", "samt-sunan-nasai", "mhashim6-nasai", "fawaz-ara-nasai",
            "fawaz-ara-nasai1", "sunnah-com-nasai":
            return "Sunan an-Nasa'i"
        case "abudawud", "abu-dawood", "samt-abudawud", "samt-abu-dawood", "mhashim6-abu-dawud", "fawaz-ara-abudawud",
            "fawaz-ara-abudawud1", "sunnah-com-abudawud":
            return "Sunan Abu Dawud"
        case "tirmidhi", "samt-tirmidhi", "mhashim6-tirmidhi", "fawaz-ara-tirmidhi", "fawaz-ara-tirmidhi1",
            "sunnah-com-tirmidhi":
            return "Jami` at-Tirmidhi"
        case "ibnmajah", "ibn-majah", "samt-ibnmajah", "samt-ibn-majah", "mhashim6-ibn-majah", "fawaz-ara-ibnmajah",
            "fawaz-ara-ibnmajah1", "sunnah-com-ibnmajah":
            return "Sunan Ibn Majah"
        case "malik", "muwatta-malik", "samt-malik", "samt-muwatta-malik", "mhashim6-muwatta", "fawaz-ara-malik",
            "fawaz-ara-malik1", "sunnah-com-malik":
            return "Muwatta Malik"
        case "darimi", "samt-darimi", "mhashim6-darimi": return "Sunan al-Darimi"
        case "ahmad", "musnad-ahmad", "samt-ahmad", "mhashim6-musnad-ahmad", "sunnah-com-ahmad": return "Musnad Ahmad"
        case "fawaz-ara-dehlawi", "fawaz-ara-dehlawi1", "sunnah-com-shahwaliullah40":
            return "Forty Hadith of Shah Waliullah Dehlawi"
        case "nawawi40", "fawaz-ara-nawawi", "fawaz-ara-nawawi1", "sunnah-com-nawawi40":
            return "Forty Hadith of an-Nawawi"
        case "qudsi40", "fawaz-ara-qudsi", "fawaz-ara-qudsi1", "sunnah-com-qudsi40": return "Forty Hadith Qudsi"
        case "mishkat", "mishkat-al-masabih", "sunnah-com-mishkat": return "Mishkat al-Masabih"
        case "abdurrazzaq", "samt-abdurrazzaq": return "Musannaf Abd al-Razzaq"
        case "samt-abuyala": return "Musnad Abu Ya'la"
        case "adab", "samt-adabmufrad", "sunnah-com-adab": return "Al-Adab al-Mufrad"
        case "bayhaqi", "samt-bayhaqi": return "Al-Sunan al-Kubra (al-Bayhaqi)"
        case "samt-bazzar": return "Musnad al-Bazzar"
        case "daraqutni", "samt-daraqutni": return "Sunan al-Daraqutni"
        case "hakim", "samt-hakim": return "Al-Mustadrak (al-Hakim)"
        case "samt-humaydi": return "Musnad al-Humaydi"
        case "ibnabishayba", "samt-ibnabishaybah": return "Musannaf Ibn Abi Shaybah"
        case "ibnhibban", "samt-ibnhibban": return "Sahih Ibn Hibban"
        case "samt-ibnjarud": return "Al-Muntaqa (Ibn al-Jarud)"
        case "ibnkhuzayma", "samt-ibnkhuzaymah": return "Sahih Ibn Khuzaymah"
        case "nasaikubra", "samt-nasaikubra": return "Al-Sunan al-Kubra (an-Nasa'i)"
        case "samt-tabaraniawsat": return "Al-Mu'jam al-Awsat (at-Tabarani)"
        case "samt-tabaranikabir": return "Al-Mu'jam al-Kabir (at-Tabarani)"
        case "samt-tabaranisaghir": return "Al-Mu'jam al-Saghir (at-Tabarani)"
        case "samt-tahawi": return "Sharh Ma'ani al-Athar (at-Tahawi)"
        case "samt-tayalisi": return "Musnad al-Tayalisi"
        case "shamail", "sunnah-com-shamail": return "Ash-Shama'il al-Muhammadiyah"
        case "riyadussalihin", "riyadh-jaguar16-v1", "sunnah-com-riyadussalihin": return "Riyad as-Salihin"
        case "bulugh", "sunnah-com-bulugh": return "Bulugh al-Maram"
        case "forty", "sunnah-com-forty": return "Collections of Forty"
        case "hisn", "sunnah-com-hisn": return "Hisn al-Muslim"
        case "virtues", "sunnah-com-virtues": return "Special Virtues of the Qur'an's Chapters and Verses"
        case "hadeethenc", "hadeethenc-pilot": return "Encyclopedia of Prophetic Hadiths"
        case "rowad-nawawi-appendix": return "Forty Hadith Appendix (Ibn Rajab)"
        case "sunnah-com-thulathiyyat": return "Three-Narrator Ahadith"
        default: return original
        }
    }
    // END collection display titles

    /// UI only; retain the publisher's full original reference for copy, source and sync.
    static func collectionDisplayReference(for slug: String, original: String, reference: String) -> String {
        let title = collectionDisplayTitle(for: slug, original: original)
        if reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return title }
        guard title != original, !original.isEmpty else { return reference }
        if reference == original { return title }
        guard reference.hasPrefix(original) else { return reference }
        let suffix = String(reference.dropFirst(original.count))
        if suffix.hasPrefix(" · ") || suffix.hasPrefix(" – ") || suffix.hasPrefix(": ")
            || suffix.hasPrefix(" ") && suffix.dropFirst().first?.isNumber == true
        {
            return title + suffix
        }
        return reference
    }

    static func workID(for slug: String) -> String {
        workBySlug[slug] ?? (titles[slug] == nil ? slug : "unmapped:" + slug)
    }

    static func readerRows(
        admitted: [(slug: String, name: String)], authoritativeCatalog: Bool
    ) -> [(slug: String, name: String)] {
        if !authoritativeCatalog { return ReaderModels.collections + admitted }
        let order = Dictionary(
            uniqueKeysWithValues: ReaderModels.collections.enumerated().map {
                ($0.element.slug, $0.offset)
            })
        return admitted.enumerated().sorted {
            let left = order[workID(for: $0.element.slug)] ?? Int.max
            let right = order[workID(for: $1.element.slug)] ?? Int.max
            return left == right ? $0.offset < $1.offset : left < right
        }.map(\.element)
    }

    static func visible(_ rows: [(slug: String, name: String)], groupEditions: Bool = true) -> [Self] {
        var groups: [Self] = []
        var indexByWork: [String: Int] = [:]
        var seen: Set<String> = []
        for (slug, name) in rows where seen.insert(slug).inserted {
            let work = groupEditions ? workID(for: slug) : slug
            let edition = Edition(slug: slug, name: name)
            if let index = indexByWork[work] {
                groups[index].editions.append(edition)
            } else {
                indexByWork[work] = groups.count
                groups.append(Self(id: work, editions: [edition]))
            }
        }
        for index in groups.indices {
            if let preferred = groups[index].editions.firstIndex(where: { $0.slug == groups[index].id }), preferred != 0
            {
                let edition = groups[index].editions.remove(at: preferred)
                groups[index].editions.insert(edition, at: 0)
            }
        }
        return groups
    }

    static func selection(of slug: String, in groups: [Self]) -> (edition: Edition, coverSlug: String)? {
        for group in groups {
            if let edition = group.editions.first(where: { $0.slug == slug }) {
                return (edition, group.primary.slug)
            }
        }
        return nil
    }

    static func layeredCursor(_ cursor: String?, after index: Int, groupCount: Int) -> String? {
        index == groupCount - 1 && index >= 0 ? cursor : nil
    }
}


/// Resolves an ordinary collection tap, never a Continue, Saved, Search or explicit edition route.
@MainActor
enum LibraryFreshOpen {
    static func resolve(
        group currentGroup: @MainActor () -> LibraryEditionGroup?,
        environment: AppEnvironment,
        library: UserLibraryModel
    ) async -> LibraryEditionGroup.Edition? {
        guard !Task.isCancelled, let originalGroup = currentGroup() else { return nil }
        let session = currentLibrarySession()
        let store = environment.offline
        let referenceKey = LibraryEditionGroup.referencePreference(originalGroup.id, subject: session?.subject)
        let readingKey = PublishedReadingProfile.key(reference: originalGroup.id, subject: session?.subject)
        func readingLanguage() -> String {
            let preferences = environment.preferences.preferences
            return preferences.translationVisible ? preferences.translationLocale : "ar"
        }
        let language = readingLanguage()
        let reference = UserDefaults.standard.string(forKey: referenceKey)
        func preference(for edition: LibraryEditionGroup.Edition) -> PublishedLayerChoice? {
            PublishedReadingProfile.restored(key: readingKey, referenceEdition: edition.slug).preferred[language]
        }
        func fallback(in group: LibraryEditionGroup) -> LibraryEditionGroup.Edition {
            let recent = library.progress.filter {
                $0.hadith != nil && $0.position != nil && group.routeSlugs.contains($0.collectionSlug)
            }.max { $0.updatedAt < $1.updatedAt }
            return group.readingEdition(
                language: language, preferred: reference, recent: recent?.collectionSlug,
                supportsStandard: store.isLayeredCollection(group.id) || language != "ar",
                offlineBase: store.layeredCatalogOffline
                    ? group.routeSlugs.first { store.readableInstall($0) != nil } : nil
            ) { slug in
                store.hasLayeredTranslation(slug, locale: language)
            }
        }
        if reference == nil,
            let guest = GuestReaderEntry.positions(in: environment).first(where: {
                originalGroup.routeSlugs.contains($0.collection)
            }),
            let edition = originalGroup.editions.first(where: { $0.slug == guest.collection }),
            !library.progress.contains(where: {
                $0.position != nil && originalGroup.routeSlugs.contains($0.collectionSlug)
                    && $0.updatedAt.millisecondsSinceEpoch >= guest.updatedAt
            })
        {
            return edition
        }
        if store.usesAuthoritativeReaderCatalog, let reference,
            !originalGroup.routeSlugs.contains(reference)
        {
            await store.prepareLocalReadingCatalog()
            guard !Task.isCancelled, currentLibrarySession() == session, readingLanguage() == language,
                UserDefaults.standard.string(forKey: referenceKey) == reference,
                let live = currentGroup(), live.id == originalGroup.id
            else { return nil }
            return live.editions.first { $0.slug == reference }
        }
        let initial = fallback(in: originalGroup)
        let layer = preference(for: initial)
        guard language != "ar", reference == nil, layer == nil else { return initial }

        func remainsCurrent() -> Bool {
            !Task.isCancelled && currentLibrarySession() == session && readingLanguage() == language
                && UserDefaults.standard.string(forKey: referenceKey) == reference
                && preference(for: initial) == layer
        }
        if store.installedFreshOpenCoverage(initial.slug, locale: language)?.coverage.isComplete == true {
            return initial
        }
        if originalGroup.mayHaveUnloadedEditions(catalogIncomplete: store.layeredCatalogIncomplete) {
            await store.prepareLocalReadingCatalog()
        }
        guard remainsCurrent(), let group = currentGroup(), group.id == originalGroup.id else { return nil }
        let preferredStart = fallback(in: group)
        if preference(for: preferredStart) != nil { return preferredStart }

        let candidates = [preferredStart] + group.editions.filter { $0 != preferredStart }
        if !store.permitsLocalLayeredDiscovery {
            for candidate in candidates {
                guard remainsCurrent() else { return nil }
                let reading = await store.freshOpenCoverage(candidate.slug, locale: language)
                guard remainsCurrent(), let live = currentGroup(), live.id == group.id else { return nil }
                if let reading, live.editions.contains(candidate),
                    store.isCurrentFreshOpenCoverage(reading, slug: candidate.slug, locale: language)
                {
                    return candidate
                }
            }
            return currentGroup().flatMap { $0.id == group.id ? fallback(in: $0) : nil }
        }
        let evidence = await withTaskGroup(of: (String, OfflineStore.FreshOpenCoverage?).self) { tasks in
            for candidate in candidates.prefix(5) {
                tasks.addTask { @MainActor in
                    let coverage = await store.freshOpenCoverage(candidate.slug, locale: language)
                    return (candidate.slug, coverage)
                }
            }
            var known: [String: OfflineStore.FreshOpenCoverage] = [:]
            for await (slug, coverage) in tasks { known[slug] = coverage }
            return known
        }
        guard remainsCurrent(), let live = currentGroup(), live.id == group.id else { return nil }
        if preference(for: preferredStart) != nil, live.editions.contains(preferredStart) { return preferredStart }
        return bestCoveredEdition(in: candidates.filter { live.editions.contains($0) }) { slug in
            guard let reading = evidence[slug], store.isCurrentFreshOpenCoverage(reading, slug: slug, locale: language)
            else { return nil }
            return reading.coverage
        } ?? fallback(in: live)
    }

    static func bestCoveredEdition(
        in editions: [LibraryEditionGroup.Edition], coverage: (String) -> TranslationCoverage?
    ) -> LibraryEditionGroup.Edition? {
        var best: (edition: LibraryEditionGroup.Edition, coverage: TranslationCoverage)?
        for edition in editions {
            guard let candidate = coverage(edition.slug) else { continue }
            if best.map({ candidate.exceeds($0.coverage) }) != false { best = (edition, candidate) }
        }
        return best?.edition
    }
}

struct TranslationCoverage: Equatable, Sendable {
    let translated: Int
    let total: Int

    init?(translated: Int, total: Int) {
        guard (1...131_072).contains(total), (1...total).contains(translated) else { return nil }
        self.translated = translated
        self.total = total
    }

    var isComplete: Bool { translated == total }

    func exceeds(_ other: Self) -> Bool {
        translated * other.total > other.translated * total
    }
}

struct CollectionCoverageSplit: Equatable, Sendable {
    let total: Int
    let published: Int
    let publishedExact: Bool
    let aiExclusive: Int?

    init?(total: Int, published: Int, publishedExact: Bool, aiExclusive: Int? = nil) {
        guard (1...131_072).contains(total), (0...total).contains(published),
            aiExclusive.map({ publishedExact && (0...(total - published)).contains($0) }) != false
        else { return nil }
        self.total = total
        self.published = published
        self.publishedExact = publishedExact || published == total
        self.aiExclusive = published == total ? 0 : aiExclusive
    }

    var missing: Int? { aiExclusive.map { total - published - $0 } }
    var unmeasured: Int { missing == nil ? total - published : 0 }
}

struct CollectionCoverageSnapshot: Sendable {
    let arabicDigest: String
    let total: Int
    let packs: [LayeredLocalePage.Coverage]
    let installedOnly: Bool
    let expiresAt: Double
    var publisherCoverage: [LayeredLocalePage.PublisherCoverage] = []

    var availableLocales: Set<String> { Set(packs.map(\.locale)).subtracting(["ar"]) }

    func row(locale: String) -> CollectionCoverageSplit? {
        guard (1...131_072).contains(total) else { return nil }
        let compatible = packs.filter {
            $0.locale == locale && (1...total).contains($0.passageCount)
        }
        let count = compatible.map(\.passageCount).max() ?? 0
        let identities = Set(compatible.map(\.id))
        if !installedOnly,
            let aggregate = publisherCoverage.first(where: {
                $0.locale == locale && $0.validUntil >= expiresAt
                    && Set($0.manifests) == identities && $0.manifests.count == identities.count
            }),
            let published = aggregate.publishedCount,
            (count...min(total, compatible.reduce(0) { $0 + $1.passageCount })).contains(published)
        {
            return CollectionCoverageSplit(total: total, published: published, publishedExact: true)
        }
        return CollectionCoverageSplit(
            total: total, published: count,
            publishedExact: !installedOnly && identities.count <= 1 && compatible.allSatisfy { $0.isDefault != nil })
    }
}
