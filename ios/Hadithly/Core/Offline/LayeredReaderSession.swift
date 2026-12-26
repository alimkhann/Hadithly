import Foundation

/// One Reader session pins an Arabic revision. Only a deliberate reopen chooses a newer base.
actor LayeredReaderSession {
    enum Source { case remote, reauthorizedInstall, offlineReceipt }
    enum Denial { case searchTranslation, translation, arabic }

    private struct CachedShard {
        let digest: String
        let index: [LayeredIndexEntry]
        let bytes: Data
    }
    private enum ReviewWindow {
        case verified([String: LayeredPassageLocation])
        case offline
    }
    private struct VolumeHeadings {
        let rows: [LayeredHeading]
        let complete: Bool
    }

    nonisolated let usesNumericSections: Bool
    nonisolated let recentCaptureDate: Date?
    nonisolated var isRecentWindow: Bool { recentCaptureDate != nil }
    private let selection: LayeredSelection
    private nonisolated let installation: LayeredInstallation
    private let client: LayeredContentClient
    private let appVersion: String
    private let source: Source
    private let requiresInstalledArtifacts: Bool
    private let recentWindow: RecentLayeredWindow?
    private let recordsRecentWindow: Bool
    private var recentObjects: [(digest: String, bytes: Data)] = []
    private var recentBytes = 0
    private var indexesByVolume: [String: [Int]]
    private var headings: [String: VolumeHeadings] = [:]
    private var firstHeadingLoads: [String: Task<[LayeredHeading], Error>] = [:]
    private var activeTitleLoads = 0
    private var titleWaiters: [CheckedContinuation<Void, Never>] = []
    private var chapterLists: [String: [OutlineChapter]] = [:]
    private var headingLandings: [String: LayeredPassageLocation] = [:]
    private var arabicShards: [CachedShard] = []
    private var translatedShard: CachedShard?
    private var translationIndexes: [String: [LayeredIndexEntry]] = [:]
    private var reviewedWindows: [String: ReviewWindow] = [:]
    private var translationLocale: String?
    private var translationLayer: AuthorizedLayer?
    private var checkedTranslation = false
    private var arabicRevoked = false
    private var meaningDeadline: Double = 0

    func visibleSearchDigests(_ locale: String) -> Set<String> {
        var shown = hostedSearchDigests[locale] ?? []
        if meaningDeadline > Date.now.timeIntervalSince1970 * 1000 { shown.insert(referenceDigest) }
        return shown
    }

    private var hostedSearchDigests: [String: Set<String>] = [:]

    init(
        selection: LayeredSelection, installation: LayeredInstallation, client: LayeredContentClient,
        appVersion: String, source: Source = .remote, requiresInstalledArtifacts: Bool = false,
        recordsRecentWindow: Bool = false, recentWindow: RecentLayeredWindow? = nil
    ) {
        self.selection = selection
        let manifest = selection.arabic.manifest
        let edition = manifest.edition
        // HAD-41: these pinned archives use unnamed numeric divisions, not verified print volumes.
        let sectionCollections: Set<String> = [
            "abu-dawood", "bukhari", "ibn-majah", "mishkat-al-masabih", "muslim", "sunan-nasai", "tirmidhi",
        ]
        usesNumericSections =
            edition.publisher == "Sunnah.now" && edition.revision == "v0.1.1"
            && edition.editionId == "sunnah-now-\(manifest.collectionId)-ar"
            && sectionCollections.contains(manifest.collectionId)
        self.installation = installation
        self.client = client
        self.appVersion = appVersion
        self.source = source
        self.requiresInstalledArtifacts = requiresInstalledArtifacts
        self.recentWindow = recentWindow
        self.recentCaptureDate = recentWindow?.capturedAt
        self.recordsRecentWindow = recordsRecentWindow
        indexesByVolume = Dictionary(grouping: selection.arabic.manifest.shards.indices) {
            selection.arabic.manifest.shards[$0].volumeId
        }
        translationLocale = selection.translation?.manifest.locale
        translationLayer = selection.translation
        checkedTranslation = selection.translation != nil
    }

    var deadline: Double {
        let topicExpiry = requiresInstalledArtifacts ? selection.translation?.access.expiresAt : nil
        return min(selection.arabic.access.expiresAt, recentWindow?.deadline ?? topicExpiry ?? .greatestFiniteMagnitude)
    }

    private var automaticLayers: [String: AuthorizedLayer] = [:]
    private var mainReadingLayer: AuthorizedLayer?
    private var comparisonReadingLayer: AuthorizedLayer?

    var referenceDigest: String { selection.arabic.access.manifestSHA256 }
    var referenceName: String { selection.arabic.manifest.edition.publisher }
    var basePassageCount: Int { selection.arabic.manifest.passageCount }

    private func verifiedVolume(for hadith: ReaderHadith) throws -> String {
        let arabic = selection.arabic.manifest
        guard hadith.provider == "layered", hadith.collectionSlug == arabic.collectionId,
            hadith.layeredArabicEdition == arabic.edition, let volume = hadith.volumeId,
            let indexDigest = hadith.layeredArabicIndexSHA256,
            indexesByVolume[volume]?.contains(where: { arabic.shards[$0].index.sha256 == indexDigest }) == true,
            !hadith.canonicalId.isEmpty, !hadith.arabicText.isEmpty
        else { throw PublishedReadingFailure.unverifiedMapping }
        return volume
    }

    func privateTranslationSource(
        for hadith: ReaderHadith, locale: String, explanation: Bool = false
    ) async throws -> LayeredTranslationSource {
        try await requireArabicAccess()
        _ = try verifiedVolume(for: hadith)
        let arabic = selection.arabic.manifest
        let original = explanation ? hadith.layeredPublisherDetails?.explanation : hadith.arabicText
        guard let original, !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LayeredPrivateTranslationFailure.unavailable
        }
        return .init(
            target: .init(
                collectionId: arabic.collectionId, editionId: arabic.edition.editionId,
                arabicManifestSHA256: referenceDigest, canonicalId: hadith.canonicalId, locale: locale,
                explanation: explanation),
            originalRevision: OfflineDumpValidation.sha256Hex(Data(original.utf8)),
            accessExpiresAt: deadline)
    }

    func availableChoices() async -> [LayeredLocalePage.Coverage] {
        guard (try? await requireArabicAccess()) != nil else { return [] }
        let base = selection.arabic
        if requiresInstalledArtifacts {
            return await installedChoices(collection: base.manifest.collectionId)
        }
        var choices: [LayeredLocalePage.Coverage] = []
        var cursor: String?
        do {
            for _ in 0..<16 {
                let page = try await client.localeCoverage(
                    arabicDigest: referenceDigest, after: cursor, includeAlternatives: true)
                choices += page.items
                guard let next = page.next, next != cursor else { break }
                cursor = next
            }
        } catch  where isLayeredNetworkUnavailable(error) {
            choices = await installedChoices(collection: base.manifest.collectionId)
        } catch { return [] }
        guard (try? await requireArabicAccess()) != nil else { return [] }
        var ids = Set<String>()
        return choices.filter { $0.locale != "ar" && ids.insert($0.id).inserted }
            .sorted { ($0.locale, $0.editionId, $0.revision, $0.id) < ($1.locale, $1.editionId, $1.revision, $1.id) }
    }

    private func installedChoices(collection: String) async -> [LayeredLocalePage.Coverage] {
        let layers =
            (try? await installation.installedTranslations(collection: collection, arabicDigest: referenceDigest))
            ?? []
        var choices: [LayeredLocalePage.Coverage] = []
        for layer in layers where client.permits(layer.access) {
            let ordinary = try? await installation.active(collection: collection, locale: layer.manifest.locale)
            choices.append(
                Self.coverage(
                    layer, isDefault: ordinary?.translation?.access.manifestSHA256 == layer.access.manifestSHA256))
        }
        return choices
    }

    private static func coverage(_ layer: AuthorizedLayer, isDefault: Bool = true) -> LayeredLocalePage.Coverage {
        let m = layer.manifest
        return .init(
            manifestSHA256: layer.access.manifestSHA256, isDefault: isDefault, locale: m.locale,
            editionId: m.edition.editionId,
            publisher: m.edition.publisher, revision: m.edition.revision, passageCount: m.passageCount)
    }

    func availableLocales() async -> [String] {
        Array(Set(await availableChoices().map(\.locale)).union(["ar"])).sorted()
    }

    private func readingLayer(
        locale: String, choice: PublishedLayerChoice?, expectedDigest: String?, role: PublishedReadingRole,
        preview: Bool = false
    ) async throws -> AuthorizedLayer {
        try await requireArabicAccess()
        let expected = expectedDigest ?? choice?.digest
        func matches(_ layer: AuthorizedLayer?) -> Bool {
            guard let layer, layer.manifest.locale == locale else { return false }
            return (choice?.accepts(layer) ?? true) && (expected.map { $0 == layer.access.manifestSHA256 } ?? true)
        }
        if preview {
            // Prefetch may use the already-selected publication, but cannot
            // choose another edition on behalf of an uncommitted passage.
            let selected: AuthorizedLayer?
            switch role {
            case .main:
                selected = mainReadingLayer
                if choice == nil, expected == nil,
                    automaticLayers[locale]?.access.manifestSHA256 != selected?.access.manifestSHA256
                {
                    throw PublishedReadingFailure.unavailable
                }
            case .comparison: selected = comparisonReadingLayer
            case .matched, .fallback: throw PublishedReadingFailure.unavailable
            }
            guard let layer = selected, matches(layer), client.permits(layer.access),
                layer.access.allowsReading(at: Date()), !installation.isDenied(layer.access.manifestSHA256)
            else { throw PublishedReadingFailure.unavailable }
            return layer
        }
        let cached: AuthorizedLayer?
        if role == .main && choice == nil && expected == nil {
            cached = automaticLayers[locale]
        } else {
            cached = role == .main ? mainReadingLayer : comparisonReadingLayer
        }
        for candidate in [cached, selection.translation] where matches(candidate) {
            guard let layer = candidate else { continue }
            guard client.permits(layer.access), layer.access.allowsReading(at: Date()),
                !installation.isDenied(layer.access.manifestSHA256)
            else { throw PublishedReadingFailure.accessUnavailable }
            return layer
        }
        func installedLayer() async throws -> AuthorizedLayer {
            guard
                let installed = try await installation.active(
                    collection: selection.arabic.manifest.collectionId, locale: locale, translationDigest: expected),
                installed.arabic.access.manifestSHA256 == referenceDigest, let retained = installed.translation,
                matches(retained), client.permits(retained.access)
            else { throw PublishedReadingFailure.notDownloaded }
            return retained
        }
        let layer: AuthorizedLayer
        if source == .offlineReceipt {
            layer = try await installedLayer()
        } else {
            do {
                layer = try await client.readingTranslation(
                    arabic: selection.arabic, contentDigest: selection.arabicContentSHA256,
                    locale: locale, expectedDigest: expected, appVersion: appVersion)
            } catch  where isLayeredNetworkUnavailable(error) {
                layer = try await installedLayer()
            }
        }
        try Task.checkCancellation()
        try await requireArabicAccess()
        guard matches(layer) else { throw PublishedReadingFailure.unverifiedMapping }
        guard layer.access.allowsReading(at: Date()), !installation.isDenied(layer.access.manifestSHA256)
        else { throw PublishedReadingFailure.accessUnavailable }
        return layer
    }

    func downloadSelection(locale: String, choice: PublishedLayerChoice?) async throws -> LayeredSelection {
        try await requireArabicAccess()
        let pack: AuthorizedLayer? =
            locale == "ar"
            ? nil : try await readingLayer(locale: locale, choice: choice, expectedDigest: choice?.digest, role: .main)
        return LayeredSelection(
            arabic: selection.arabic, arabicContentSHA256: selection.arabicContentSHA256,
            translation: pack, artifactPath: selection.artifactPath)
    }

    func readPublished(
        _ hadith: ReaderHadith, locale: String, choice: PublishedLayerChoice?, expectedDigest: String? = nil,
        role: PublishedReadingRole, preview: Bool = false
    ) async throws -> PublishedReadingBlock {
        let volume = try verifiedVolume(for: hadith)
        let layer = try await readingLayer(
            locale: locale, choice: choice, expectedDigest: expectedDigest, role: role, preview: preview)
        try Task.checkCancellation()
        if !preview, role == .main {
            if choice == nil && expectedDigest == nil { automaticLayers[locale] = layer }
            mainReadingLayer = layer
            translationLayer = layer
            translationLocale = locale
            checkedTranslation = true
        } else if !preview, role == .comparison {
            comparisonReadingLayer = layer
        }
        guard let text = try await renderedTranslation(hadith: hadith, volume: volume, layer: layer)
        else {
            try await requireArabicAccess()
            guard layer.access.allowsReading(at: Date()), !installation.isDenied(layer.access.manifestSHA256)
            else { throw PublishedReadingFailure.accessUnavailable }
            throw VerifiedPublishedOmission(digest: layer.access.manifestSHA256)
        }
        var title: String?
        if let id = hadith.chapterId, layer.manifest.translatedOutline != nil {
            if preview {
                guard titleLayer?.access.manifestSHA256 == layer.access.manifestSHA256
                else { throw PublishedReadingFailure.unavailable }
            } else {
                titleLayer = layer
            }
            title = await chapterTitles(volume: volume, digest: layer.access.manifestSHA256)[id]
            try Task.checkCancellation()
            try await requireArabicAccess()
            guard client.permits(layer.access), layer.access.allowsReading(at: .now),
                !installation.isDenied(layer.access.manifestSHA256),
                !preview || titleLayer?.access.manifestSHA256 == layer.access.manifestSHA256
            else { throw PublishedReadingFailure.accessUnavailable }
        }
        return PublishedReadingBlock(
            text: text, locale: locale, digest: layer.access.manifestSHA256,
            expiresAt: min(deadline, layer.access.expiresAt), sourceReference: text.layeredSourceReference ?? "",
            chapterTitle: title)
    }

    func readPrimary(
        _ hadith: ReaderHadith, locale: String, preference: PublishedLayerChoice?, pinned: String?,
        allowFallback: Bool, choices: [LayeredLocalePage.Coverage], preview: Bool = false
    ) async throws -> (PublishedReadingBlock, Bool) {
        try await PublishedReadingPolicy.read(
            locale: locale, allowFallback: !preview && pinned == nil && allowFallback,
            inventory: {
                choices.isEmpty ? await self.availableChoices() : choices
            },
            fetch: { candidate in
                try await self.readPublished(
                    hadith, locale: locale,
                    choice: candidate.map(PublishedLayerChoice.init) ?? (pinned == nil ? preference : nil),
                    expectedDigest: candidate?.manifestSHA256 ?? pinned,
                    role: candidate == nil ? (pinned == nil ? .main : .matched) : .fallback, preview: preview)
            })
    }

    nonisolated func permitsPreparedReading(
        arabicDigest: String, expiresAt: Double, translationDigests: [String]
    ) -> Bool {
        expiresAt > Date.now.timeIntervalSince1970 * 1000 && !installation.isDenied(arabicDigest)
            && translationDigests.allSatisfy { !installation.isDenied($0) }
    }

    func permitsRetainedReading(_ rows: [ReaderHadith], blocks: [PublishedReadingBlock]) async -> Bool {
        do {
            try await requireArabicAccess()
            for row in rows { _ = try verifiedVolume(for: row) }
            let now = Date.now.timeIntervalSince1970 * 1000
            return blocks.allSatisfy { $0.expiresAt > now && !installation.isDenied($0.digest) }
        } catch { return false }
    }

    func checkDisplayed(_ block: PublishedReadingBlock) async throws {
        try await requireArabicAccess()
        guard block.expiresAt > Date.now.timeIntervalSince1970 * 1000, !installation.isDenied(block.digest)
        else { throw PublishedReadingFailure.accessUnavailable }
        let result = try await client.check(arabicDigest: referenceDigest, translationDigest: block.digest)
        try Task.checkCancellation()
        try await requireArabicAccess()
        func recordDenial() async throws {
            _ = try await installation.recordAuthorization(
                collection: selection.arabic.manifest.collectionId,
                locale: block.locale, arabicDigest: referenceDigest, translationDigest: block.digest, access: result)
        }
        guard result?.arabic.manifestSHA256 == referenceDigest, result?.arabic.allowsReading(at: Date()) == true else {
            installation.markDenied(referenceDigest)
            revokeArabic()
            try await recordDenial()
            throw LayeredContentError.expired
        }
        guard result?.translation?.manifestSHA256 == block.digest,
            result?.translation?.allowsReading(at: Date()) == true
        else {
            installation.markDenied(block.digest)
            try await recordDenial()
            throw PublishedReadingFailure.accessUnavailable
        }
    }

    func translationDeadline(for locale: String) -> Double? {
        translationLocale == locale ? translationLayer?.access.expiresAt : nil
    }

    func refreshAccess(
        locale: String, check: LayeredInstallation.Check? = nil, onDenial: @MainActor @Sendable (Denial) -> Void
    ) async throws {
        guard (try? await requireArabicAccess()) != nil else {
            await onDenial(.arabic)
            return
        }
        let collection = selection.arabic.manifest.collectionId
        let base = selection.arabic.access.manifestSHA256
        let installedSelection = try? await installation.active(collection: collection, locale: locale)
        let installedPack =
            installedSelection?.arabic.access.manifestSHA256 == base
            ? installedSelection?.translation?.access.manifestSHA256 : nil
        let renderedPack = translationLocale == locale ? translationLayer?.access.manifestSHA256 : nil
        let pack = renderedPack ?? installedPack
        let check = check ?? client.check
        guard try await recheckAccess(locale: locale, pack: pack, check: check, onDenial: onDenial) else { return }
        if let installedPack, installedPack != pack {
            guard try await recheckAccess(locale: locale, pack: installedPack, check: check, onDenial: onDenial)
            else { return }
        }
        let shown = visibleSearchDigests(locale)
        if !shown.isEmpty {
            let available: [LayeredHostedSearch]
            do {
                var exact: [LayeredHostedSearch] = []
                for digest in shown {
                    exact += try await hostedSearchIndexes(
                        locale: locale, translationDigest: digest == referenceDigest ? nil : digest)
                }
                available = exact
            } catch
                where isLayeredNetworkUnavailable(error)
            { return } catch {
                try Task.checkCancellation()
                try await requireArabicAccess()
                meaningDeadline = 0
                hostedSearchDigests[locale] = nil
                await onDenial(.searchTranslation)
                return
            }
            if !shown.isSubset(of: Set(available.map(\.access.manifestSHA256))) {
                meaningDeadline = 0
                hostedSearchDigests[locale] = nil
                await onDenial(.searchTranslation)
            }
        }
    }

    private func recheckAccess(
        locale: String, pack: String?, check: LayeredInstallation.Check,
        onDenial: @MainActor @Sendable (Denial) -> Void
    ) async throws -> Bool {
        let collection = selection.arabic.manifest.collectionId
        let base = selection.arabic.access.manifestSHA256
        let result = try await check(base, pack)
        try Task.checkCancellation()
        let arabicAllowed =
            result?.arabic.manifestSHA256 == base && result?.arabic.allowsReading(at: Date()) == true
        if !arabicAllowed {
            installation.markDenied(base)
            revokeArabic()
            await onDenial(.arabic)
        } else if let pack,
            result?.translation?.manifestSHA256 != pack || result?.translation?.allowsReading(at: Date()) != true
        {
            installation.markDenied(pack)
            if translationLocale == locale && translationLayer?.access.manifestSHA256 == pack {
                translationLayer = nil
                translatedShard = nil
                translationIndexes.removeAll()
                await onDenial(.translation)
            } else {
                await onDenial(.searchTranslation)
            }
        }
        _ = try? await installation.recordAuthorization(
            collection: collection, locale: locale, arabicDigest: base, translationDigest: pack, access: result)
        return arabicAllowed
    }

    private func revokeArabic() {
        arabicRevoked = true
        for task in firstHeadingLoads.values { task.cancel() }
        arabicShards.removeAll()
        translatedShard = nil
        reviewedWindows.removeAll()
    }

    func outline(openingAt preferredVolume: String? = nil) async throws -> CollectionOutlineResult {
        try await requireArabicAccess()
        var seen = Set<String>()
        let ids = (selection.arabic.manifest.outline ?? []).map(\.volumeId).filter { seen.insert($0).inserted }
        let shards = selection.arabic.manifest.shards
        guard Set(indexesByVolume.keys).isSubset(of: seen) else { throw LayeredContentError.invalidArtifact }
        let opening =
            preferredVolume.flatMap { seen.contains($0) ? $0 : nil }
            ?? ids.first { indexesByVolume[$0] != nil }
        let title: String
        if let opening {
            title = try await volumeHeadings(opening, expand: false).first?.title ?? ""
        } else {
            title = ""
        }
        try await requireArabicAccess()
        return CollectionOutlineResult(
            volumes: ids.map { volume in
                OutlineVolume(
                    volumeId: volume, title: volume == opening ? title : "",
                    hadithCount: indexesByVolume[volume, default: []].reduce(0) { $0 + shards[$1].count })
            })
    }

    func volumeTitle(_ volume: String, cachedOnly: Bool) async throws -> String? {
        try await requireArabicAccess()
        if let title = headings[volume]?.rows.first?.title { return title }
        if cachedOnly { return nil }
        if activeTitleLoads < 4 {
            activeTitleLoads += 1
        } else {
            await withCheckedContinuation { titleWaiters.append($0) }
        }
        defer {
            if titleWaiters.isEmpty {
                activeTitleLoads -= 1
            } else {
                titleWaiters.removeFirst().resume()
            }
        }
        try Task.checkCancellation()
        if let title = headings[volume]?.rows.first?.title { return title }
        guard let shard = selection.arabic.manifest.outline?.first(where: { $0.volumeId == volume }),
            let first = try await firstVolumeHeadings(shard).first,
            first.kind == .volume, first.id == volume
        else { throw LayeredContentError.invalidArtifact }
        try await requireArabicAccess()
        return first.title
    }

    private func firstVolumeHeadings(_ shard: LayeredManifest.OutlineShard) async throws -> [LayeredHeading] {
        let volume = shard.volumeId
        if let task = firstHeadingLoads[volume] { return try await task.value }
        try Task.checkCancellation()
        let task = Task {
            let data = try await object(shard.object, selection.arabic.access)
            return try LayeredContent.headings(data, shard: shard)
        }
        firstHeadingLoads[volume] = task
        defer { firstHeadingLoads[volume] = nil }
        return try await task.value
    }

    private func volumeHeadings(_ volume: String, expand: Bool) async throws -> [LayeredHeading] {
        if let cached = headings[volume], cached.complete || !expand { return cached.rows }
        let shards = (selection.arabic.manifest.outline ?? []).filter { $0.volumeId == volume }
        let requested = expand ? shards.count : 1
        guard !shards.isEmpty else { throw LayeredContentError.invalidArtifact }
        var rows: [LayeredHeading] = []
        var ids = Set<String>()
        var book: String?
        for (index, shard) in shards.prefix(requested).enumerated() {
            let decoded: [LayeredHeading]
            if index == 0 {
                if let first = headings[volume]?.rows {
                    decoded = first
                } else if let task = firstHeadingLoads[volume] {
                    decoded = try await task.value
                } else {
                    let data = try await object(shard.object, selection.arabic.access)
                    decoded = try LayeredContent.headings(data, shard: shard)
                }
            } else {
                let data = try await object(shard.object, selection.arabic.access)
                decoded = try LayeredContent.headings(data, shard: shard)
            }
            for heading in decoded {
                guard ids.insert(heading.id).inserted, (heading.kind == .volume) == rows.isEmpty
                else { throw LayeredContentError.invalidArtifact }
                switch heading.kind {
                case .volume:
                    guard heading.id == volume else { throw LayeredContentError.invalidArtifact }
                case .book:
                    book = heading.id
                case .chapter:
                    guard heading.bookId == book else { throw LayeredContentError.invalidArtifact }
                }
                rows.append(heading)
            }
        }
        try await requireArabicAccess()
        try Task.checkCancellation()
        if let cached = headings[volume], cached.complete { return cached.rows }
        if headings[volume] == nil, headings.count >= 4, let oldest = headings.keys.first {
            headings.removeValue(forKey: oldest)
        }
        headings[volume] = VolumeHeadings(rows: rows, complete: requested == shards.count)
        return rows
    }

    private var titleLayer: AuthorizedLayer?
    private var titlesByObject: [String: [String: String]] = [:]

    func chapterTitles(volume: String, digest: String) async -> [String: String] {
        guard let layer = titleLayer, layer.access.manifestSHA256 == digest,
            let titles = layer.manifest.translatedOutline, client.permits(layer.access),
            layer.access.allowsReading(at: .now), !installation.isDenied(digest)
        else { return [:] }
        do {
            try await requireArabicAccess()
            var result: [String: String] = [:]
            for title in titles where title.volumeId == volume {
                guard let anchor = selection.arabic.manifest.outline?.first(where: title.matches) else { return [:] }
                let key = digest + title.object.sha256
                if let cached = titlesByObject[key] {
                    result.merge(cached) { first, _ in first }
                    continue
                }
                let original = try await object(anchor.object, selection.arabic.access)
                let bytes = try await object(title.object, layer.access)
                let headings = try LayeredContent.headings(original, shard: anchor)
                let rows = try LayeredContent.chapterTitles(bytes, shard: title, headings: headings)
                if titlesByObject.count >= 4 { titlesByObject.removeAll() }
                titlesByObject[key] = rows
                result.merge(rows) { first, _ in first }
            }
            try await requireArabicAccess()
            guard titleLayer?.access.manifestSHA256 == digest, client.permits(layer.access),
                layer.access.allowsReading(at: .now), !installation.isDenied(digest), !Task.isCancelled
            else { return [:] }
            return result
        } catch {
            return [:]
        }
    }

    func contents(volume: String) async throws -> [OutlineChapter] {
        try await requireArabicAccess()
        if let cached = chapterLists[volume] { return cached }
        let headings = try await volumeHeadings(volume, expand: true)
        let headingIDs = Set(headings.filter { $0.kind != .volume }.map(\.id))
        var counts: [String: Int] = [:]
        var first: [String: LayeredPassageLocation] = [:]
        let shards = selection.arabic.manifest.shards
        let volumeCount = indexesByVolume[volume, default: []].reduce(0) { $0 + shards[$1].count }
        for (index, outline) in (selection.arabic.manifest.outline ?? []).enumerated() where outline.volumeId == volume
        {
            let summaries: [LayeredHeadingSummary]?
            if let installed = await installation.contents(digest: selection.arabicContentSHA256, index: index) {
                summaries = installed
            } else if requiresInstalledArtifacts {
                throw OfflineDownloadError.noData
            } else {
                summaries = try await client.contents(
                    arabicDigest: selection.arabic.access.manifestSHA256, outlineShard: index)
            }
            guard let summaries, summaries.count <= outline.count else { throw LayeredContentError.invalidArtifact }
            for summary in summaries {
                let position = summary.first
                guard headingIDs.contains(summary.headingId), counts[summary.headingId] == nil,
                    summary.count > 0, summary.count <= volumeCount,
                    shards.indices.contains(position.shard), LayeredContent.isID(position.canonicalId)
                else { throw LayeredContentError.invalidArtifact }
                let shard = shards[position.shard]
                guard shard.volumeId == volume, (0..<shard.count).contains(position.row)
                else { throw LayeredContentError.invalidArtifact }
                counts[summary.headingId] = summary.count
                first[summary.headingId] = LayeredPassageLocation(
                    canonicalId: position.canonicalId, shard: position.shard, row: position.row,
                    indexSHA256: shard.index.sha256, volumeId: volume, savedHadithId: nil)
            }
        }
        try await requireArabicAccess()
        let chapters: [OutlineChapter] = headings.compactMap { heading in
            guard heading.kind != .volume else { return nil }
            if usesNumericSections, heading.kind == .book, volume.hasPrefix("volume-"),
                heading.id == "book-\(volume.dropFirst("volume-".count))"
            {
                return nil  // The importer repeats the collection name as a structural wrapper.
            }
            let canonicalId = first[heading.id]?.canonicalId
            if let canonicalId, let location = first[heading.id] { headingLandings[canonicalId] = location }
            return OutlineChapter(
                chapterId: heading.id, title: heading.title, hadithCount: counts[heading.id, default: 0],
                firstProviderHadithId: canonicalId ?? "", isBookHeading: heading.kind == .book, isLayeredHeading: true
            )
        }
        chapterLists[volume] = chapters
        return chapters
    }

    struct SearchCoverage: Equatable, Sendable {
        let downloaded: [String]
        let online: [String]
        let onlineUnavailable: Bool
        var meaningLocales: [String] = []

        var hasNoIndexes: Bool { !onlineUnavailable && downloaded.isEmpty && online.isEmpty }
    }

    func combinedSearchCoverage(locale: String, translationDigest: String? = nil) async -> SearchCoverage {
        let downloaded = await searchCoverage(locale: locale, translationDigest: translationDigest)
        var locales: [String] = []
        if supportsMeaning, !requiresInstalledArtifacts,
            recentWindow == nil
        {
            do {
                try await requireArabicAccess()
                let response = try await client.meaningLocales(access: selection.arabic.access)
                try await requireArabicAccess()
                locales = response
            } catch {
                locales = []
            }
        }
        if downloaded.contains(locale), downloaded.contains("ar") {
            return .init(downloaded: downloaded, online: [], onlineUnavailable: false, meaningLocales: locales)
        }
        let descriptors = try? await hostedSearchIndexes(locale: locale, translationDigest: translationDigest)
        return SearchCoverage(
            downloaded: downloaded,
            online: (descriptors ?? []).map(\.locale).filter { !downloaded.contains($0) },
            onlineUnavailable: descriptors == nil, meaningLocales: locales)
    }

    func searchCoverage(locale: String, translationDigest: String? = nil) async -> [String] {
        guard client.permits(selection.arabic.access), (try? await requireArabicAccess()) != nil,
            let installed = try? await installation.searchSelection(
                collection: selection.arabic.manifest.collectionId,
                arabicDigest: selection.arabic.access.manifestSHA256, locale: locale,
                translationDigest: translationDigest),
            (try? await requireArabicAccess()) != nil
        else { return [] }
        return [installed.arabic, installed.translation].compactMap { layer in
            guard let layer, !installation.isDenied(layer.access.manifestSHA256) else { return nil }
            return layer.manifest.locale
        }
    }

    private func hostedSearchIndexes(locale: String, translationDigest: String? = nil) async throws
        -> [LayeredHostedSearch]
    {
        try await requireArabicAccess()
        if requiresInstalledArtifacts { return [] }
        let rows = try await client.searchIndexes(
            arabic: selection.arabic.access, translation: translationDigest, locale: locale)
        try await requireArabicAccess()
        return rows.filter { !installation.isDenied($0.access.manifestSHA256) }
    }

    func search(
        _ text: String, locale: String, translationDigest: String? = nil, limit: Int, referencesOnly: Bool = false
    ) async throws
        -> [EnglishSearchResult]
    {
        try await requireArabicAccess()
        guard text.utf8.count <= LayeredSearchIndex.maxQueryBytes else { return [] }
        let base = selection.arabic
        let collection = base.manifest.collectionId
        let installedLocales = await searchCoverage(locale: locale, translationDigest: translationDigest)
        let local =
            installedLocales.isEmpty
            ? []
            : try await installation.search(
                collection: collection, arabicDigest: base.access.manifestSHA256,
                locale: locale,
                translationDigest: translationDigest,
                text: text, limit: limit, referencesOnly: referencesOnly)
        var hits: [EnglishSearchResult] = []
        if !installedLocales.contains(locale) || !installedLocales.contains("ar") {
            let editions: [LayeredHostedSearch]
            do { editions = try await hostedSearchIndexes(locale: locale, translationDigest: translationDigest) } catch
            {
                if installedLocales.isEmpty { throw error }
                try await requireArabicAccess()
                return local.filter { $0.searchDigest.map(installation.isDenied) == false }
            }
            for edition in editions.reversed() where !installedLocales.contains(edition.locale) {
                let entries: [(id: String, reference: String)]
                do {
                    entries = try await installation.hostedSearch(
                        edition, arabic: base.access, text: text, limit: limit, referencesOnly: referencesOnly,
                        foldPrintedDigits: locale == "ar"
                    ) { [client] receipt, arabic, layer in
                        try await client.artifact(receipt, arabic: arabic, layer: layer)
                    }
                } catch  where !installedLocales.isEmpty && isLayeredNetworkUnavailable(error) {
                    break
                }
                let deadline = min(
                    edition.access.expiresAt, Date.now.addingTimeInterval(30).timeIntervalSince1970 * 1000)
                hits += entries.map { entry in
                    EnglishSearchResult(
                        hadithId: entry.id, canonicalId: entry.id, collectionSlug: collection,
                        providerHadithId: entry.id,
                        referenceDisplay: entry.reference.isEmpty ? base.manifest.collectionName : entry.reference,
                        snippet: "", searchSource: edition.publisher,
                        arabicSearchDigest: referenceDigest, searchDigest: edition.access.manifestSHA256,
                        searchDeadline: deadline)
                }
            }
            if !referencesOnly {
                hostedSearchDigests[locale] = Set(hits.compactMap(\.searchDigest))
            }
        }
        try await requireArabicAccess()
        var seen = Set<String>()
        return Array(
            (hits + local).filter { row in
                row.searchDigest.map(installation.isDenied) == false && seen.insert(row.canonicalId).inserted
            }.prefix(limit))
    }

    private var supportsMeaning: Bool {
        ["ara-nawawi", "shamela-1699"].contains(selection.arabic.manifest.edition.editionId)
    }

    func meaning(_ query: String, locale: String) async throws -> EnglishSearchResult? {
        guard supportsMeaning, !requiresInstalledArtifacts,
            recentWindow == nil, query.utf8.count <= 512, !query.contains(where: { $0.isNumber || $0 == ":" }),
            query.contains(where: { $0.isLetter })
        else { return nil }
        try await requireArabicAccess()
        guard let hit = try await client.meaning(query: query, locale: locale, access: selection.arabic.access),
            hit.manifestSHA256 == referenceDigest, (1...basePassageCount).contains(hit.number),
            let target = try await location(target: ["canonicalId": hit.canonicalId]),
            target.canonicalId == hit.canonicalId,
            let first = selection.arabic.manifest.shards[target.shard].firstPosition,
            first + target.row == hit.number
        else { return nil }
        try Task.checkCancellation()
        let page = try await page(volume: target.volumeId, index: 0, target: target)
        let sources = try await hostedSearchIndexes(locale: "ar")
        guard let row = page.items.first, row.canonicalId == hit.canonicalId,
            row.layeredPrimaryNumber.map({ $0 == String(hit.number) }) ?? true,
            sources.contains(where: { $0.access.manifestSHA256 == referenceDigest }),
            hit.expiresAt > Date.now.timeIntervalSince1970 * 1000
        else { return nil }
        try Task.checkCancellation()
        meaningDeadline = min(deadline, hit.expiresAt)
        return EnglishSearchResult(
            hadithId: row.canonicalId, canonicalId: row.canonicalId, collectionSlug: row.collectionSlug,
            providerHadithId: row.providerHadithId,
            referenceDisplay: row.layeredPrimaryNumber == nil
                ? "\(row.collectionName) · \(row.canonicalId)" : row.readingReference,
            snippet: String(row.arabicText.replacingOccurrences(of: "<br>", with: " ").prefix(240)),
            searchSource: referenceName, arabicSearchDigest: referenceDigest, searchDigest: referenceDigest,
            searchDeadline: meaningDeadline, meaningReceipt: .init(locale: locale, value: hit.meaningReceipt))
    }

    func searchLocation(_ hit: EnglishSearchResult, locale: String) async -> LayeredPassageLocation? {
        guard (try? await requireArabicAccess()) != nil,
            let digest = hit.searchDigest, let deadline = hit.searchDeadline,
            deadline > Date.now.timeIntervalSince1970 * 1000, !installation.isDenied(digest)
        else { return nil }
        if let receipt = hit.meaningReceipt {
            guard supportsMeaning, !requiresInstalledArtifacts, recentWindow == nil,
                receipt.isValid, hit.layeredLocation == nil,
                digest == referenceDigest, hit.arabicSearchDigest == referenceDigest,
                hit.collectionSlug == selection.arabic.manifest.collectionId,
                let sources = try? await hostedSearchIndexes(locale: "ar"),
                sources.contains(where: { $0.access.manifestSHA256 == digest }),
                let target = try? await location(target: ["canonicalId": hit.canonicalId]),
                target.canonicalId == hit.canonicalId,
                (try? await client.validateMeaningAccess(access: selection.arabic.access, receipt: receipt)) == true,
                (try? await requireArabicAccess()) != nil,
                !Task.isCancelled, deadline > Date.now.timeIntervalSince1970 * 1000,
                !installation.isDenied(digest)
            else { return nil }
            return target
        }
        if let target = hit.layeredLocation {
            guard
                let installed = try? await installation.searchSelection(
                    collection: selection.arabic.manifest.collectionId,
                    arabicDigest: selection.arabic.access.manifestSHA256, locale: locale, translationDigest: digest),
                (try? await requireArabicAccess()) != nil, !installation.isDenied(digest),
                digest == installed.arabic.access.manifestSHA256
                    || digest == installed.translation?.access.manifestSHA256
            else { return nil }
            return target
        }
        guard
            let sources = try? await hostedSearchIndexes(
                locale: locale, translationDigest: digest == referenceDigest ? nil : digest),
            sources.contains(where: { $0.access.manifestSHA256 == digest })
        else { return nil }
        guard let target = try? await location(target: ["canonicalId": hit.canonicalId]),
            target.canonicalId == hit.canonicalId, !installation.isDenied(digest)
        else { return nil }
        return target
    }

    func installedGuestPosition(
        for passage: ReaderHadith, language: String, showsArabic: Bool, visibleTranslationDigest: String?,
        rawOffset: Double, normalizedOffset: Double, layoutSignature: String, viewport: GuestLayeredViewport?,
        at updatedAt: Double
    ) async throws -> GuestLayeredReadingPosition? {
        try await requireArabicAccess()
        let canonicalID = passage.canonicalId
        guard passage.provider == "layered", passage.layeredLegacyAnchor == nil,
            let volumeID = passage.volumeId,
            let indexDigest = passage.layeredArabicIndexSHA256,
            let installed = try await installation.active(
                collection: passage.collectionSlug, locale: visibleTranslationDigest == nil ? nil : language,
                translationDigest: visibleTranslationDigest),
            installed.arabic.access.manifestSHA256 == selection.arabic.access.manifestSHA256,
            installed.translation?.access.manifestSHA256 == visibleTranslationDigest
        else { return nil }
        let position = GuestLayeredReadingPosition(
            collection: passage.collectionSlug, collectionName: passage.collectionName,
            reference: passage.referenceDisplay,
            canonicalID: canonicalID, volumeID: volumeID, indexDigest: indexDigest,
            arabicContentDigest: installed.arabicContentSHA256, arabic: .init(installed.arabic),
            translation: installed.translation.map(GuestLayeredReadingPosition.Edition.init),
            language: language, showsArabic: showsArabic, rawOffset: rawOffset, normalizedOffset: normalizedOffset,
            layoutSignature: layoutSignature, updatedAt: updatedAt, viewport: viewport
        )
        guard position.matches(installed, now: Date()),
            let location = try await installation.installedCanonicalLocation(
                canonicalID, arabic: installed.arabic, volumeHint: volumeID),
            position.matches(location)
        else { return nil }
        return position
    }

    func guestPositionLocation(_ position: GuestLayeredReadingPosition) async throws -> LayeredPassageLocation? {
        try await requireArabicAccess()
        guard position.matches(selection, now: Date()),
            let location = try await installation.installedCanonicalLocation(
                position.canonicalID, arabic: selection.arabic, volumeHint: position.volumeID),
            position.matches(location)
        else { return nil }
        return location
    }

    func installedReviewedLocation(_ anchor: ReadingPositionAnchor) async throws -> LayeredPassageLocation? {
        try await requireArabicAccess()
        guard source != .remote, recentWindow == nil,
            let target = await installation.savedAlias(anchor, arabic: selection.arabic.access)
        else { return nil }
        let shards = selection.arabic.manifest.shards
        guard shards.indices.contains(target.shard) else { throw LayeredContentError.invalidArtifact }
        let shard = shards[target.shard]
        guard target.indexSHA256 == shard.index.sha256, target.volumeId == shard.volumeId,
            (0..<shard.count).contains(target.row), LayeredContent.isID(target.canonicalId)
        else { throw LayeredContentError.invalidArtifact }
        try await requireArabicAccess()
        return target
    }

    func savedLocation(hadithId: String, number: String, provider: String? = nil) async throws
        -> LayeredPassageLocation?
    {
        try await requireArabicAccess()
        let arabic = selection.arabic
        let collection = arabic.manifest.collectionId
        var matches: [ReadingPositionAnchor] = []
        let providers = ["sunnah_now", "sunnah_com", "local_dump"]
        guard provider.map(providers.contains) ?? true else { return nil }
        for provider in provider.map({ [$0] }) ?? providers {
            let anchor = ReadingPositionAnchor(provider: provider, collectionSlug: collection, providerHadithId: number)
            if let alias = await installation.savedAlias(anchor, arabic: arabic.access),
                alias.savedHadithId == hadithId
            {
                matches.append(anchor)
            }
        }
        guard matches.count <= 1, !matches.isEmpty || source != .offlineReceipt else { return nil }
        let resolved = try await location(target: [
            "kind": "legacy", "provider": provider ?? matches.first?.provider ?? "sunnah_now",
            "collectionSlug": collection,
            "providerHadithId": number,
        ])
        guard let resolved, resolved.savedHadithId == hadithId,
            provider.map({ resolved.legacyAnchor?.provider == $0 }) ?? true
        else { return nil }
        return resolved
    }

    func location(target: [String: String], volumeHint: String? = nil) async throws -> LayeredPassageLocation? {
        try await requireArabicAccess()
        if let recentWindow {
            let anchor = recentWindow.location.legacyAnchor
            guard target["kind"] == "legacy", target["provider"] == anchor?.provider,
                target["collectionSlug"] == anchor?.collectionSlug,
                target["providerHadithId"] == anchor?.providerHadithId
            else { return nil }
            return recentWindow.location
        }
        let local = target["canonicalId"].flatMap { headingLandings[$0] }
        let legacy: ReadingPositionAnchor?
        if target["kind"] == "legacy", let provider = target["provider"], let slug = target["collectionSlug"],
            let number = target["providerHadithId"]
        {
            legacy = ReadingPositionAnchor(provider: provider, collectionSlug: slug, providerHadithId: number)
        } else {
            legacy = nil
        }
        func cached() async -> LayeredPassageLocation? {
            if let legacy {
                return await installation.savedAlias(legacy, arabic: selection.arabic.access)
            }
            if let id = target["canonicalId"] {
                return await installation.savedCanonicalAlias(id, arabic: selection.arabic.access) ?? local
            }
            return local
        }
        func installedLocation() async throws -> LayeredPassageLocation? {
            if let location = await cached() { return location }
            guard legacy == nil, let id = target["canonicalId"] else { return nil }
            return try await installation.installedCanonicalLocation(
                id, arabic: selection.arabic, volumeHint: volumeHint)
        }
        var location = source == .offlineReceipt ? try await installedLocation() : nil
        if location == nil, !requiresInstalledArtifacts {
            do {
                location = try await client.locate(arabicDigest: selection.arabic.access.manifestSHA256, target: target)
            } catch  where isLayeredNetworkUnavailable(error) {
                if source != .offlineReceipt { location = try await installedLocation() }
            }
        }
        guard var location else { return nil }
        try await requireArabicAccess()
        let shards = selection.arabic.manifest.shards
        guard shards.indices.contains(location.shard) else { throw LayeredContentError.invalidArtifact }
        let shard = shards[location.shard]
        guard shard.index.sha256 == location.indexSHA256, shard.volumeId == location.volumeId,
            (0..<shard.count).contains(location.row), LayeredContent.isID(location.canonicalId)
        else { throw LayeredContentError.invalidArtifact }
        if location.savedHadithId != nil {
            location.legacyAnchor = location.legacyAnchor ?? legacy
            if let legacy, location.legacyAnchor != legacy { throw LayeredContentError.invalidArtifact }
            await installation.saveAlias(location, arabic: selection.arabic.access, canonical: legacy == nil)
        }
        return location
    }

    func page(volume: String, index: Int, target: LayeredPassageLocation? = nil) async throws -> ReaderPageResult {
        try await requireArabicAccess()
        let shards = selection.arabic.manifest.shards
        let shardIndexes = indexesByVolume[volume, default: []]
        let count = shardIndexes.reduce(0) { $0 + shards[$1].count }
        var start = 0
        for shardIndex in shardIndexes {
            let shard = shards[shardIndex]
            let requested = target.map { $0.shard == shardIndex } ?? (index >= start && index < start + shard.count)
            if requested {
                let row = target?.row ?? index - start
                if let recentWindow {
                    let location = recentWindow.location
                    guard location.shard == shardIndex, location.row == row, location.volumeId == volume
                    else { throw OfflineDownloadError.noData }
                }
                let loaded = try await loadShard(shard, layer: selection.arabic.access, arabic: true)
                guard loaded.index.indices.contains(row) else { throw LayeredContentError.invalidArtifact }
                let entry = loaded.index[row]
                guard target.map({ $0.canonicalId == entry.canonicalId }) != false else {
                    throw LayeredContentError.invalidArtifact
                }
                let passage = try LayeredContent.passage(
                    loaded.bytes, entry: entry,
                    endOfPack: row == loaded.index.count - 1, isArabic: true)
                let headingID = passage.chapterId ?? passage.bookId
                let firstHeadings = try await volumeHeadings(volume, expand: false)
                let sections =
                    recentWindow != nil || firstHeadings.contains { $0.id == headingID }
                    ? firstHeadings : try await volumeHeadings(volume, expand: true)
                let chapter = sections.first { $0.id == headingID }?.title
                let identity: LayeredPassageLocation?
                if let target, target.savedHadithId != nil {
                    identity = target
                } else {
                    identity = try await reviewedIdentity(in: loaded, shard: shardIndex, row: row, volume: volume)
                }
                let pageNumber = start + row + 1
                try await requireArabicAccess()
                return ReaderPageResult(
                    items: [
                        hadith(
                            passage, volume: volume, chapter: chapter, indexDigest: shard.index.sha256, target: identity
                        )
                    ],
                    page: pageNumber,
                    pageSize: 1, totalPages: count, hasMore: recentWindow == nil && pageNumber < count,
                    contentVersion: "cv1:layered:" + selection.arabicContentSHA256, paginationVersion: 3,
                    pageKey: "pg1:layered:" + entry.sha256
                )
            }
            start += shard.count
        }
        throw OfflineDownloadError.noData
    }

    private func reviewedIdentity(in loaded: CachedShard, shard: Int, row: Int, volume: String) async throws
        -> LayeredPassageLocation?
    {
        let count = 32
        let start = row / count * count
        let key = "\(loaded.digest):\(start)"
        let access = selection.arabic.access
        let identity: ReviewWindow
        if source == .offlineReceipt {
            identity = .offline
        } else if let known = reviewedWindows[key] {
            identity = known
        } else {
            do {
                let end = min(start + count, loaded.index.count)
                let ids = loaded.index[start..<end].map(\.canonicalId)
                let locations = try await client.legacyAnchors(arabicDigest: access.manifestSHA256, ids: ids)
                var verified: [String: LayeredPassageLocation] = [:]
                for location in locations {
                    guard (start..<end).contains(location.row), location.shard == shard,
                        location.volumeId == volume, location.indexSHA256 == loaded.digest,
                        loaded.index[location.row].canonicalId == location.canonicalId,
                        location.legacyAnchor != nil, location.savedHadithId != nil
                    else { throw LayeredContentError.invalidArtifact }
                    verified[location.canonicalId] = location
                    await installation.saveAlias(location, arabic: access, canonical: true)
                }
                identity = .verified(verified)
            } catch {
                try Task.checkCancellation()
                identity = .offline
            }
            if reviewedWindows.count >= 8 { reviewedWindows.removeAll(keepingCapacity: true) }
            reviewedWindows[key] = identity
        }
        let canonicalId = loaded.index[row].canonicalId
        switch identity {
        case .verified(let locations):
            return locations[canonicalId]
        case .offline:
            let saved = await installation.savedCanonicalAlias(canonicalId, arabic: access)
            return saved.flatMap {
                $0.shard == shard && $0.row == row && $0.indexSHA256 == loaded.digest && $0.volumeId == volume
                    ? $0 : nil
            }
        }
    }

    func translation(for hadith: ReaderHadith, locale: String) async throws -> ReaderTranslation? {
        guard locale != "ar", let volume = hadith.volumeId else { return nil }
        try await requireArabicAccess()
        if requiresInstalledArtifacts {
            let layer = try await readingLayer(
                locale: locale, choice: nil,
                expectedDigest: selection.translation?.manifest.locale == locale
                    ? selection.translation?.access.manifestSHA256 : nil,
                role: .main)
            return try await renderedTranslation(hadith: hadith, volume: volume, layer: layer)
        }
        let layer: AuthorizedLayer?
        if checkedTranslation, translationLocale == locale {
            layer = translationLayer
        } else {
            let base = selection.arabic.manifest
            let installed = try await installation.active(collection: base.collectionId, locale: locale)
            do {
                if installed?.arabicContentSHA256 == selection.arabicContentSHA256,
                    installed?.translation != nil
                {
                    let refreshed = try await installation.reauthorize(
                        collection: base.collectionId, locale: locale,
                        expectedArabic: selection.arabic.access.manifestSHA256, check: client.check
                    )
                    layer = refreshed?.translation
                } else {
                    let remote = try await client.selection(
                        collection: base.collectionId, locale: locale,
                        expectedArabicDigest: selection.arabicContentSHA256)
                    try remote?.validate(
                        collection: base.collectionId, locale: locale, appVersion: appVersion, now: Date())
                    layer = remote?.translation
                }
                checkedTranslation = true
            } catch  where isLayeredNetworkUnavailable(error) {
                let retained = try await installation.active(collection: base.collectionId, locale: locale)
                layer =
                    retained?.arabic.access.manifestSHA256 == selection.arabic.access.manifestSHA256
                    ? retained?.translation : nil
                checkedTranslation = true
            }
            translationLocale = locale
            translationLayer = layer
            translationIndexes.removeAll()
            translatedShard = nil
        }
        guard let layer, layer.access.allowsReading(at: Date()), !installation.isDenied(layer.access.manifestSHA256)
        else { return nil }
        return try await renderedTranslation(hadith: hadith, volume: volume, layer: layer)
    }

    private func renderedTranslation(hadith: ReaderHadith, volume: String, layer: AuthorizedLayer) async throws
        -> ReaderTranslation?
    {
        guard let arabicIndex = hadith.layeredArabicIndexSHA256 else { return nil }
        for shard in layer.manifest.shards where shard.volumeId == volume && shard.arabicIndexSHA256 == arabicIndex {
            let index: [LayeredIndexEntry]
            if let cached = translationIndexes[shard.index.sha256] {
                index = cached
            } else {
                index = try LayeredContent.index(await object(shard.index, layer.access), shard: shard)
                if translationIndexes.count == 4 { translationIndexes.removeAll(keepingCapacity: true) }
                translationIndexes[shard.index.sha256] = index
            }
            guard index.contains(where: { $0.canonicalId == hadith.canonicalId }) else { continue }
            let content = try await loadShard(shard, layer: layer.access, arabic: false, index: index)
            guard let row = content.index.firstIndex(where: { $0.canonicalId == hadith.canonicalId }) else { continue }
            let passage = try LayeredContent.passage(
                content.bytes, entry: content.index[row],
                endOfPack: row == content.index.count - 1, isArabic: false)
            try await requireArabicAccess()
            guard layer.access.allowsReading(at: Date()), !installation.isDenied(layer.access.manifestSHA256)
            else { throw PublishedReadingFailure.accessUnavailable }
            let edition = layer.manifest.edition
            let attribution = passage.publisherDetails?.attribution.trimmingCharacters(in: .whitespacesAndNewlines)
            let credit = "\(edition.publisher) \(edition.editionId) · \(edition.revision)"
            return ReaderTranslation(
                translationId: "\(edition.editionId):\(edition.revision):\(passage.sourceRecordId)",
                translation: passage.text,
                confidence: nil, riskFlags: [], glossaryNotes: [], source: "official",
                sourceLabel: (attribution?.isEmpty == false ? attribution.map { $0 + " · " + credit } : nil) ?? credit,
                aiModel: nil,
                groundingUsed: false, citations: [],
                sourceReferenceUrl: passage.publisherDetails?.sourceUrl ?? edition.sourceUrl, cached: true,
                layeredPublisherDetails: passage.publisherDetails,
                layeredSourceReference: passage.printedNumbers.map(\.label).joined(separator: " / "),
                layeredPrimaryNumber: passage.primaryPrintedNumber,
                layeredDisplayCredit: [attribution, edition.publisher].compactMap { $0 }.filter { !$0.isEmpty }.joined(
                    separator: " · "),
                layeredLicenseLabel: layer.manifest.license.terms.licenseName,
                layeredPublisher: edition.publisher
            )
        }
        return nil
    }

    private func loadShard(
        _ shard: LayeredManifest.PassageShard, layer: LayeredAccess, arabic: Bool, index: [LayeredIndexEntry]? = nil
    ) async throws -> CachedShard {
        if arabic, let hit = arabicShards.firstIndex(where: { $0.digest == shard.index.sha256 }) {
            let cached = arabicShards.remove(at: hit)
            arabicShards.append(cached)
            return cached
        }
        if !arabic, let translatedShard, translatedShard.digest == shard.index.sha256 { return translatedShard }
        let result: CachedShard
        if arabic && index == nil && source == .remote {
            async let pack = object(shard.pack, layer)
            let indexed = try LayeredContent.index(await object(shard.index, layer), shard: shard)
            result = try await CachedShard(digest: shard.index.sha256, index: indexed, bytes: pack)
        } else {
            let indexed: [LayeredIndexEntry]
            if let index {
                indexed = index
            } else {
                indexed = try LayeredContent.index(await object(shard.index, layer), shard: shard)
            }
            let bytes = try await object(shard.pack, layer)
            result = CachedShard(digest: shard.index.sha256, index: indexed, bytes: bytes)
        }
        try await requireArabicAccess()
        try Task.checkCancellation()
        guard layer.allowsReading(at: Date()), !installation.isDenied(layer.manifestSHA256)
        else { throw LayeredContentError.expired }
        if arabic {
            if !arabicShards.contains(where: { $0.digest == result.digest }) {
                if arabicShards.count == 2 { arabicShards.removeFirst() }
                arabicShards.append(result)
            }
        } else {
            translatedShard = result
        }
        return result
    }

    private func requireArabicAccess() async throws {
        try await client.requireCurrentAccount()
        let now = Date()
        if requiresInstalledArtifacts, let translation = selection.translation {
            guard client.permits(translation.access), translation.access.allowsReading(at: now),
                !installation.isDenied(translation.access.manifestSHA256)
            else { throw LayeredContentError.expired }
        }
        guard !arabicRevoked, !installation.isDenied(selection.arabic.access.manifestSHA256),
            recentWindow.map({ $0.deadline > now.timeIntervalSince1970 * 1000 }) != false,
            selection.arabic.access.allowsReading(at: now)
        else {
            throw LayeredContentError.expired
        }
    }

    private func object(_ receipt: LayeredArtifact, _ layer: LayeredAccess) async throws -> Data {
        try await requireArabicAccess()
        guard client.permits(layer), layer.allowsReading(at: Date()) else { throw LayeredContentError.expired }
        if let recentWindow {
            guard !installation.isDenied(layer.manifestSHA256), let bytes = recentWindow.objects[receipt.sha256]
            else { throw OfflineDownloadError.noData }
            try receipt.verify(bytes)
            return bytes
        }
        if let data = try? await installation.object(receipt) { return data }
        if requiresInstalledArtifacts { throw OfflineDownloadError.noData }
        let data = try await client.artifact(receipt, arabic: selection.arabic.access, layer: layer)
        if recordsRecentWindow, selection.arabic.access.protectedAccountSubject == nil,
            layer.protectedAccountSubject == nil, !recentObjects.contains(where: { $0.digest == receipt.sha256 })
        {
            while let first = recentObjects.first, recentBytes + data.count > RecentLayeredWindow.maximumBytes {
                recentBytes -= first.bytes.count
                recentObjects.removeFirst()
            }
            if data.count <= RecentLayeredWindow.maximumBytes {
                recentObjects.append((receipt.sha256, data))
                recentBytes += data.count
            }
        }
        return data
    }

    func captureRecentWindow(
        anchor: ReadingPositionAnchor, canonicalID: String, volume: String, locale: String?,
        translationDigest: String?, capturedAt: Date
    ) async throws -> RecentLayeredWindow? {
        guard recordsRecentWindow, source == .remote, recentWindow == nil,
            anchor.collectionSlug == selection.arabic.manifest.collectionId,
            selection.arabic.access.protectedAccountSubject == nil
        else { return nil }
        let address = [
            "kind": "legacy", "provider": anchor.provider, "collectionSlug": anchor.collectionSlug,
            "providerHadithId": anchor.providerHadithId,
        ]
        let target =
            if let cached = await installation.savedAlias(anchor, arabic: selection.arabic.access) {
                Optional(cached)
            } else {
                try await location(target: address, volumeHint: volume)
            }
        guard let target, target.legacyAnchor == anchor, target.savedHadithId != nil,
            target.canonicalId == canonicalID, target.volumeId == volume
        else { return nil }
        let pack = locale == nil ? nil : mainReadingLayer
        guard pack?.access.manifestSHA256 == translationDigest, pack?.manifest.locale == locale else { return nil }
        let narrowed = LayeredSelection(
            arabic: selection.arabic, arabicContentSHA256: selection.arabicContentSHA256,
            translation: pack, artifactPath: selection.artifactPath)
        let available = Dictionary(uniqueKeysWithValues: recentObjects.map { ($0.digest, $0.bytes) })
        guard let receipts = RecentLayeredWindow.receipts(selection: narrowed, location: target, available: available)
        else { return nil }
        var retained: [String: Data] = [:]
        for receipt in receipts {
            guard let object = recentObjects.first(where: { $0.digest == receipt.sha256 }) else { return nil }
            retained[receipt.sha256] = object.bytes
        }
        let window = RecentLayeredWindow(
            selection: narrowed, location: target, capturedAt: capturedAt, objects: retained)
        try window.validate(for: anchor, locale: locale, appVersion: appVersion, now: Date())
        return window
    }

    private func hadith(
        _ passage: LayeredPassage, volume: String, chapter: String?, indexDigest: String,
        target: LayeredPassageLocation?
    ) -> ReaderHadith {
        let base = selection.arabic.manifest
        let edition = base.edition
        let grades = passage.grades ?? []
        let grade = grades.count == 1 ? grades.first : nil
        let authenticity = ReaderAuthenticity(
            kind: grade == nil ? "unverified" : "source_grade", normalizedGrade: grade?.grade,
            claimScope: grade == nil ? "none" : "hadith", sourceLabel: grade?.label ?? edition.editionId,
            sourceName: grade?.authority ?? edition.publisher,
            sourceUrl: grade?.sourceUrl ?? passage.publisherDetails?.sourceUrl ?? edition.sourceUrl,
            verificationMethod: grade == nil ? "unavailable" : "publisher"
        )
        let labels = passage.printedNumbers.map(\.label).joined(separator: " / ")
        return ReaderHadith(
            _id: target?.savedHadithId ?? "\(base.collectionId):\(passage.canonicalId)", provider: "layered",
            canonicalId: passage.canonicalId, providerHadithId: passage.canonicalId, collectionSlug: base.collectionId,
            volumeId: volume, chapterId: passage.chapterId, arabicText: passage.text, englishText: nil, narrator: nil,
            referenceDisplay: labels.isEmpty ? base.collectionName : "\(base.collectionName) · \(labels)",
            layeredPrimaryNumber: passage.primaryPrintedNumber,
            collectionName: base.collectionName, chapterName: chapter, authenticity: authenticity,
            arabicManifestDigest: referenceDigest,
            layeredArabicIndexSHA256: indexDigest, layeredArabicEdition: edition,
            layeredSourceRecordID: passage.sourceRecordId,
            layeredLegacyAnchor: target?.legacyAnchor, layeredPublisherDetails: passage.publisherDetails,
            layeredGrades: passage.readerGrades(publisher: edition.publisher)
        )
    }
}
