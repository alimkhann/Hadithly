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

    func start(convex: ConvexClientWithAuth<String>) {
        guard cancellables.isEmpty else { return }
        convex.subscribe(
            to: "library:listCollectionProgressSummaries",
            with: [:],
            yielding: [ProgressSummary].self
        )
        .receive(on: DispatchQueue.main)
        .sink(receiveCompletion: { [weak self] _ in self?.isLoading = false }, receiveValue: { [weak self] summaries in
            self?.isLoading = false
            self?.progressSummaries = Dictionary(uniqueKeysWithValues: summaries.map { ($0.collectionSlug, $0) })
        })
        .store(in: &cancellables)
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

    var title: String { Self.titles[id] ?? primary.name }
    var routeSlugs: [String] { editions.map(\.slug) }
    var mayHaveUnloadedEditions: Bool {
        Self.works.first { $0.workId == id }?.editions.contains { !routeSlugs.contains($0.slug) } == true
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
    static func workID(for slug: String) -> String {
        workBySlug[slug] ?? (titles[slug] == nil ? slug : "unmapped:" + slug)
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
        if reference == nil, let guest = GuestReaderEntry.position(in: environment),
            let edition = originalGroup.editions.first(where: { $0.slug == guest.collection }),
            !library.progress.contains(where: {
                $0.position != nil && originalGroup.routeSlugs.contains($0.collectionSlug)
                    && $0.updatedAt.millisecondsSinceEpoch >= guest.updatedAt
            })
        {
            return edition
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
        if originalGroup.mayHaveUnloadedEditions {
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
