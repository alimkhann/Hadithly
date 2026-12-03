import Foundation

/// One Reader session pins an Arabic revision. Only a deliberate reopen chooses a newer base.
actor LayeredReaderSession {
    enum AccessState { case authorized, translationUnavailable, arabicUnavailable }

    private struct CachedShard {
        let digest: String
        let index: [LayeredIndexEntry]
        let bytes: Data
    }

    private let selection: LayeredSelection
    private let installation: LayeredInstallation
    private let client: LayeredContentClient
    private let appVersion: String
    private var indexesByVolume: [String: [Int]]
    private var headings: [String: [LayeredHeading]] = [:]
    private var chapterLists: [String: [OutlineChapter]] = [:]
    private var headingLandings: [String: LayeredPassageLocation] = [:]
    private var orderedVolumes: [String] = []
    private var arabicShards: [CachedShard] = []
    private var translatedShard: CachedShard?
    private var translationIndexes: [String: [LayeredIndexEntry]] = [:]
    private var translationLocale: String?
    private var translationLayer: AuthorizedLayer?
    private var checkedTranslation = false
    private var arabicRevoked = false

    init(
        selection: LayeredSelection, installation: LayeredInstallation, client: LayeredContentClient, appVersion: String
    ) {
        self.selection = selection
        self.installation = installation
        self.client = client
        self.appVersion = appVersion
        indexesByVolume = Dictionary(grouping: selection.arabic.manifest.shards.indices) {
            selection.arabic.manifest.shards[$0].volumeId
        }
        translationLocale = selection.translation?.manifest.locale
        translationLayer = selection.translation
        checkedTranslation = selection.translation != nil
    }

    var deadline: Double { selection.arabic.access.expiresAt }

    func availableLocales() async -> [String] {
        let digest = selection.arabic.access.manifestSHA256
        let collection = selection.arabic.manifest.collectionId
        var locales: Set<String> = ["ar"]
        var cursor: String?
        do {
            for _ in 0..<8 {
                let page = try await client.localeCoverage(arabicDigest: digest, after: cursor)
                locales.formUnion(page.items.map(\.locale))
                guard let next = page.next, next != cursor else { break }
                cursor = next
            }
        } catch {
            let local = try? await installation.activeLocales(collection: collection, arabicDigest: digest)
            locales.formUnion(local ?? [])
        }
        return locales.sorted()
    }

    func translationDeadline(for locale: String) -> Double? {
        translationLocale == locale ? translationLayer?.access.expiresAt : nil
    }

    func refreshAccess(locale: String) async throws -> AccessState {
        if arabicRevoked || !selection.arabic.access.allowsReading(at: Date()) { return .arabicUnavailable }
        let base = selection.arabic.access.manifestSHA256
        let pack = translationLocale == locale ? translationLayer?.access.manifestSHA256 : nil
        let result = try await client.check(arabicDigest: base, translationDigest: pack)
        guard !Task.isCancelled else { throw CancellationError() }

        let state: AccessState
        if result?.arabic.manifestSHA256 != base || result?.arabic.allowsReading(at: Date()) != true {
            arabicRevoked = true
            arabicShards.removeAll()
            translatedShard = nil
            state = .arabicUnavailable
        } else if let pack,
            result?.translation?.manifestSHA256 != pack || result?.translation?.allowsReading(at: Date()) != true
        {
            if translationLayer?.access.manifestSHA256 == pack {
                translationLayer = nil
                translatedShard = nil
                translationIndexes.removeAll()
            }
            state = .translationUnavailable
        } else {
            state = .authorized
        }
        let client = self.client
        _ = try? await installation.reauthorize(
            collection: selection.arabic.manifest.collectionId, locale: locale, expectedArabic: base
        ) { baseDigest, packDigest in
            if base == baseDigest, pack == packDigest { return result }
            return try await client.check(arabicDigest: baseDigest, translationDigest: packDigest)
        }
        return state
    }

    func outline() async throws -> CollectionOutlineResult {
        try requireArabicAccess()
        if orderedVolumes.isEmpty {
            var order: [String] = []
            var collected: [String: [LayeredHeading]] = [:]
            var definitions: [String: LayeredHeading] = [:]
            var currentVolume: String?
            var currentBook: String?
            var ids = Set<String>()
            for shard in selection.arabic.manifest.outline ?? [] {
                let data = try await object(shard.object, selection.arabic.access)
                for heading in try LayeredContent.headings(data, shard: shard) {
                    switch heading.kind {
                    case .volume:
                        guard heading.id == shard.volumeId, collected[heading.id] == nil else {
                            throw LayeredContentError.invalidArtifact
                        }
                        order.append(heading.id)
                        currentVolume = heading.id
                        currentBook = nil
                        ids.removeAll()
                    case .book:
                        currentBook = heading.id
                    case .chapter:
                        guard heading.bookId == currentBook else { throw LayeredContentError.invalidArtifact }
                    }
                    guard currentVolume == shard.volumeId, ids.insert(heading.id).inserted,
                        definitions[heading.id].map({ $0 == heading }) != false
                    else { throw LayeredContentError.invalidArtifact }
                    definitions[heading.id] = heading
                    collected[shard.volumeId, default: []].append(heading)
                }
            }
            guard Set(indexesByVolume.keys).isSubset(of: Set(order)) else { throw LayeredContentError.invalidArtifact }
            orderedVolumes = order
            headings = collected
        }
        return CollectionOutlineResult(
            volumes: orderedVolumes.map { volume in
                let sections = headings[volume, default: []]
                let count = indexesByVolume[volume, default: []].reduce(0) {
                    $0 + selection.arabic.manifest.shards[$1].count
                }
                return OutlineVolume(volumeId: volume, title: sections.first?.title ?? volume, hadithCount: count)
            })
    }

    func contents(volume: String) async throws -> [OutlineChapter] {
        try requireArabicAccess()
        if let cached = chapterLists[volume] { return cached }
        guard let headings = headings[volume] else { throw LayeredContentError.invalidArtifact }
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
        try requireArabicAccess()
        let chapters: [OutlineChapter] = headings.compactMap { heading in
            guard heading.kind != .volume else { return nil }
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

    func location(target: [String: String]) async throws -> LayeredPassageLocation? {
        try requireArabicAccess()
        let local = target["canonicalId"].flatMap { headingLandings[$0] }
        let legacy: ReadingPositionAnchor?
        if target["kind"] == "legacy", let provider = target["provider"], let slug = target["collectionSlug"],
            let number = target["providerHadithId"]
        {
            legacy = ReadingPositionAnchor(provider: provider, collectionSlug: slug, providerHadithId: number)
        } else {
            legacy = nil
        }
        var location: LayeredPassageLocation?
        do {
            location = try await client.locate(arabicDigest: selection.arabic.access.manifestSHA256, target: target)
        } catch is URLError {
            if let legacy {
                location = await installation.savedAlias(legacy, arabic: selection.arabic.access)
            } else {
                location = local
            }
        }
        guard var location else { return nil }
        try requireArabicAccess()
        let shards = selection.arabic.manifest.shards
        guard shards.indices.contains(location.shard) else { throw LayeredContentError.invalidArtifact }
        let shard = shards[location.shard]
        guard shard.index.sha256 == location.indexSHA256, shard.volumeId == location.volumeId,
            (0..<shard.count).contains(location.row), LayeredContent.isID(location.canonicalId)
        else { throw LayeredContentError.invalidArtifact }
        if location.savedHadithId != nil {
            location.legacyAnchor = location.legacyAnchor ?? legacy
            if let legacy, location.legacyAnchor != legacy { throw LayeredContentError.invalidArtifact }
            await installation.saveAlias(location, arabic: selection.arabic.access)
        }
        return location
    }

    func page(volume: String, index: Int, target: LayeredPassageLocation? = nil) async throws -> ReaderPageResult {
        try requireArabicAccess()
        let shards = selection.arabic.manifest.shards
        let shardIndexes = indexesByVolume[volume, default: []]
        let count = shardIndexes.reduce(0) { $0 + shards[$1].count }
        var start = 0
        for shardIndex in shardIndexes {
            let shard = shards[shardIndex]
            let requested = target.map { $0.shard == shardIndex } ?? (index >= start && index < start + shard.count)
            if requested {
                let row = target?.row ?? index - start
                let loaded = try await loadShard(shard, layer: selection.arabic.access, arabic: true)
                guard loaded.index.indices.contains(row) else { throw LayeredContentError.invalidArtifact }
                let entry = loaded.index[row]
                guard target.map({ $0.canonicalId == entry.canonicalId }) != false else {
                    throw LayeredContentError.invalidArtifact
                }
                let passage = try LayeredContent.passage(
                    loaded.bytes, entry: entry,
                    endOfPack: row == loaded.index.count - 1, isArabic: true)
                let pageNumber = start + row + 1
                try requireArabicAccess()
                return ReaderPageResult(
                    items: [hadith(passage, volume: volume, indexDigest: shard.index.sha256, target: target)],
                    page: pageNumber,
                    pageSize: 1, totalPages: count, hasMore: pageNumber < count,
                    contentVersion: "cv1:layered:" + selection.arabicContentSHA256, paginationVersion: 3,
                    pageKey: "pg1:layered:" + entry.sha256
                )
            }
            start += shard.count
        }
        throw OfflineDownloadError.noData
    }

    func translation(for hadith: ReaderHadith, locale: String) async throws -> ReaderTranslation? {
        guard locale != "ar", let volume = hadith.volumeId else { return nil }
        try requireArabicAccess()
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
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                layer = installed?.arabicContentSHA256 == selection.arabicContentSHA256 ? installed?.translation : nil
                checkedTranslation = true
            }
            translationLocale = locale
            translationLayer = layer
            translationIndexes.removeAll()
            translatedShard = nil
        }
        guard let layer, layer.access.allowsReading(at: Date()) else { return nil }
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
            try requireArabicAccess()
            guard layer.access.allowsReading(at: Date()),
                translationLayer?.access.manifestSHA256 == layer.access.manifestSHA256
            else { return nil }
            let edition = layer.manifest.edition
            return ReaderTranslation(
                translationId: "\(edition.editionId):\(edition.revision):\(passage.sourceRecordId)",
                translation: passage.text,
                confidence: nil, riskFlags: [], glossaryNotes: [], source: "official",
                sourceLabel: "\(edition.publisher) \(edition.editionId) · \(edition.revision)", aiModel: nil,
                groundingUsed: false, citations: [], sourceReferenceUrl: edition.sourceUrl, cached: true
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
        let indexed: [LayeredIndexEntry]
        if let index {
            indexed = index
        } else {
            indexed = try LayeredContent.index(await object(shard.index, layer), shard: shard)
        }
        let bytes = try await object(shard.pack, layer)
        let result = CachedShard(digest: shard.index.sha256, index: indexed, bytes: bytes)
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

    private func requireArabicAccess() throws {
        guard !arabicRevoked, selection.arabic.access.allowsReading(at: Date()) else {
            throw LayeredContentError.expired
        }
    }

    private func object(_ receipt: LayeredArtifact, _ layer: LayeredAccess) async throws -> Data {
        try requireArabicAccess()
        guard layer.allowsReading(at: Date()) else { throw LayeredContentError.expired }
        if let data = try? await installation.object(receipt) { return data }
        return try await client.artifact(receipt, arabic: selection.arabic.access, layer: layer)
    }

    private func hadith(
        _ passage: LayeredPassage, volume: String, indexDigest: String, target: LayeredPassageLocation?
    ) -> ReaderHadith {
        let base = selection.arabic.manifest
        let edition = base.edition
        let grade = passage.grades?.first
        let authenticity = ReaderAuthenticity(
            kind: grade == nil ? "unverified" : "source_grade", normalizedGrade: grade?.grade,
            claimScope: grade == nil ? "none" : "hadith", sourceLabel: grade?.label ?? edition.editionId,
            sourceName: grade?.authority ?? edition.publisher, sourceUrl: grade?.sourceUrl ?? edition.sourceUrl,
            verificationMethod: grade == nil ? "unavailable" : "publisher"
        )
        let section = headings[volume]?.first { $0.id == passage.chapterId ?? passage.bookId }
        let labels = passage.printedNumbers.map(\.label).joined(separator: " / ")
        return ReaderHadith(
            _id: target?.savedHadithId ?? "\(base.collectionId):\(passage.canonicalId)", provider: "layered",
            canonicalId: passage.canonicalId, providerHadithId: passage.canonicalId, collectionSlug: base.collectionId,
            volumeId: volume, chapterId: passage.chapterId, arabicText: passage.text, englishText: nil, narrator: nil,
            referenceDisplay: labels.isEmpty ? base.collectionName : "\(base.collectionName) · \(labels)",
            collectionName: base.collectionName, chapterName: section?.title, authenticity: authenticity,
            layeredArabicIndexSHA256: indexDigest, layeredArabicEdition: edition,
            layeredLegacyAnchor: target?.legacyAnchor
        )
    }
}
