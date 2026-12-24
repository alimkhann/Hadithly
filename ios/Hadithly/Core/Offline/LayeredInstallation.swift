import CryptoKit
import Foundation
import os

struct LayeredInstalledAccess: Decodable, Sendable {
    let arabic: LayeredAccess
    let translation: LayeredAccess?
}

struct InstalledPublisherTopics: Sendable {
    struct Scope: Equatable, Identifiable, Sendable {
        let collection: String
        let arabicDigest: String
        let locale: String
        let topicDigest: String
        let accountEpoch: UUID
        var id: String { arabicDigest + topicDigest + accountEpoch.uuidString }
        var requiredTranslationDigest: String? { locale == "ar" ? nil : topicDigest }

        func layer(in selection: LayeredSelection) -> AuthorizedLayer? {
            let base = selection.arabic
            let layer = locale == "ar" ? base : selection.translation
            guard base.manifest.collectionId == collection, base.access.manifestSHA256 == arabicDigest,
                base.manifest.edition.publisher == "HadeethEnc.com",
                let layer, layer.manifest.locale == locale, layer.manifest.edition.publisher == "HadeethEnc.com",
                layer.access.manifestSHA256 == topicDigest
            else { return nil }
            return layer
        }
    }

    struct Passage: Identifiable, Sendable {
        let id: String
        let number: String
    }

    struct Topic: Identifiable, Sendable {
        let category: LayeredPublisherDetails.Category
        var passages: [Passage]
        var id: Int { category.id }
    }

    struct Landing: Equatable, Sendable {
        let scope: Scope
        let location: LayeredPassageLocation

        func matches(_ current: LayeredPassageLocation) -> Bool {
            current.canonicalId == location.canonicalId && current.volumeId == location.volumeId
                && current.shard == location.shard && current.row == location.row
                && current.indexSHA256 == location.indexSHA256
        }
    }

    let scope: Scope
    let expiresAt: Double
    let topics: [Topic]
}

/// Stores immutable objects separately from atomic, per-collection authorization records.
actor LayeredInstallation {
    enum Failure: Error, Equatable {
        case busy
        case insufficientSpace
        case denied
    }

    typealias Fetch = @Sendable (LayeredArtifact, LayeredAccess, LayeredAccess) async throws -> Data
    typealias Check = @Sendable (String, String?) async throws -> LayeredInstalledAccess?
    typealias FetchReviews = @Sendable (String, String?) async throws -> LayeredReviewPage?

    private let root: URL
    private let objects: URL
    private let appVersion: String
    private let availableBytes: @Sendable (URL) -> Int64?
    private let now: @Sendable () -> Date
    private var changing = false
    private struct StaleSearchIndex: Error { let layer: AuthorizedLayer }

    private var installedSearchBusy = false
    private var installedSearchWaiters: [CheckedContinuation<Void, Never>] = []
    private var hostedDownloads: [String: Task<Void, Error>] = [:]
    private let deniedDigests = OSAllocatedUnfairLock(initialState: Set<String>())
    private let recentWindowLock = OSAllocatedUnfairLock(initialState: ())
    private nonisolated var recentWindowURL: URL { root.appendingPathComponent("recent-window-v1.json") }

    nonisolated func isDenied(_ digest: String) -> Bool {
        deniedDigests.withLock { $0.contains(digest) }
    }

    nonisolated func markDenied(_ digest: String) {
        _ = deniedDigests.withLock { $0.insert(digest) }
        discardRecentWindow { window in
            window.selection.arabic.access.manifestSHA256 == digest
                || window.selection.translation?.access.manifestSHA256 == digest
        }
    }

    nonisolated func writeRecentWindow(_ window: RecentLayeredWindow) -> Bool {
        recentWindowLock.withLock { _ in
            guard !isDenied(window.selection.arabic.access.manifestSHA256),
                window.selection.translation.map({ !isDenied($0.access.manifestSHA256) }) != false,
                let bytes = try? JSONEncoder().encode(window), bytes.count <= RecentLayeredWindow.fileLimit
            else { return false }
            do {
                try Self.prepareRoot(root, fileManager: .default)
                try bytes.write(to: recentWindowURL, options: [.atomic, .completeFileProtection])
                return true
            } catch { return false }
        }
    }

    nonisolated func discardRecentWindow(where matches: @Sendable (RecentLayeredWindow) -> Bool) {
        recentWindowLock.withLock { _ in
            guard let size = try? recentWindowURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                (1...RecentLayeredWindow.fileLimit).contains(size),
                let reader = try? FileHandle(forReadingFrom: recentWindowURL)
            else { return }
            defer { try? reader.close() }
            guard let data = try? reader.read(upToCount: size + 1), data.count == size,
                let current = try? JSONDecoder().decode(RecentLayeredWindow.self, from: data), matches(current)
            else { return }
            try? FileManager.default.removeItem(at: recentWindowURL)
        }
    }

    init(
        root: URL,
        appVersion: String,
        availableBytes: @Sendable @escaping (URL) -> Int64? = { url in
            let attributes = try? FileManager.default.attributesOfFileSystem(forPath: url.path)
            return (attributes?[.systemFreeSize] as? NSNumber)?.int64Value
        },
        now: @Sendable @escaping () -> Date = { Date() }
    ) {
        self.root = root
        objects = root.appendingPathComponent("objects", isDirectory: true)
        self.appVersion = appVersion
        self.availableBytes = availableBytes
        self.now = now
    }

    private struct Edition: Codable {
        var arabic: AuthorizedLayer
        let arabicContentSHA256: String
        var translationEditions: [String: AuthorizedLayer] = [:]
        var translationDefaults: [String: String] = [:]
        var previousTranslations: [String: AuthorizedLayer] = [:]

        static func key(_ layer: AuthorizedLayer) -> String {
            "\(layer.manifest.locale):\(layer.manifest.edition.editionId)"
        }
        fileprivate var isLegacy = false
        enum CodingKeys: String, CodingKey {
            case arabic, arabicContentSHA256, translationEditions, translationDefaults, previousTranslations
        }
        private enum Legacy: CodingKey { case translations }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            arabic = try values.decode(AuthorizedLayer.self, forKey: .arabic)
            arabicContentSHA256 = try values.decode(String.self, forKey: .arabicContentSHA256)
            if values.contains(.translationEditions) {
                translationEditions = try values.decode([String: AuthorizedLayer].self, forKey: .translationEditions)
                translationDefaults = try values.decode([String: String].self, forKey: .translationDefaults)
                previousTranslations = try values.decode([String: AuthorizedLayer].self, forKey: .previousTranslations)
            } else {
                isLegacy = true
                let legacy = try decoder.container(keyedBy: Legacy.self)
                for (locale, layer) in try legacy.decode([String: AuthorizedLayer].self, forKey: .translations) {
                    let id = Self.key(layer)
                    guard locale == layer.manifest.locale, translationEditions[id] == nil else {
                        throw LayeredContentError.invalidManifest
                    }
                    translationEditions[id] = layer
                    translationDefaults[locale] = id
                }
            }
        }

        init(arabic: AuthorizedLayer, arabicContentSHA256: String) {
            self.arabic = arabic
            self.arabicContentSHA256 = arabicContentSHA256
        }

        func layer(locale: String?, digest: String? = nil) -> AuthorizedLayer? {
            guard let locale else { return nil }
            if let digest {
                for layers in [translationEditions, previousTranslations] {
                    if let layer = layers.values.first(where: {
                        $0.manifest.locale == locale && $0.access.manifestSHA256 == digest
                    }) {
                        return layer
                    }
                }
                return nil
            }
            return translationDefaults[locale].flatMap { translationEditions[$0] }
        }

        func selection(locale: String?, digest: String? = nil, now: Date) -> LayeredSelection? {
            guard arabic.access.allowsReading(at: now) else { return nil }
            let translation = layer(locale: locale, digest: digest).flatMap { layer in
                layer.access.allowsReading(at: now) ? layer : nil
            }
            return LayeredSelection(
                arabic: arabic, arabicContentSHA256: arabicContentSHA256, translation: translation,
                artifactPath: "/content/layered/"
            )
        }
    }

    private struct Releases: Codable {
        let active: Edition?
        let previous: Edition?
    }

    func active(collection: String, locale: String?, translationDigest: String? = nil) throws -> LayeredSelection? {
        guard let selection = readableSelection(try read(collection)?.active, locale: locale, digest: translationDigest)
        else { return nil }
        try selection.validate(collection: collection, locale: locale, appVersion: appVersion, now: now())
        return selection
    }

    func searchSelection(collection: String, arabicDigest: String, locale: String, translationDigest: String? = nil)
        throws -> LayeredSelection?
    {
        let edition = try read(collection)?.active
        pruneSearch(collection: collection, active: edition)
        guard let selected = readableSelection(edition, locale: locale, digest: translationDigest),
            selected.arabic.access.manifestSHA256 == arabicDigest
        else { return nil }
        try selected.validate(collection: collection, locale: locale, appVersion: appVersion, now: now())
        return selected
    }

    func installedTopicSelection(_ scope: InstalledPublisherTopics.Scope) throws -> LayeredSelection? {
        guard
            let exact = try active(
                collection: scope.collection, locale: scope.locale, translationDigest: scope.requiredTranslationDigest),
            scope.layer(in: exact) != nil
        else { return nil }
        return exact
    }

    func installedPublisherTopics(_ scope: InstalledPublisherTopics.Scope) throws -> InstalledPublisherTopics? {
        guard let selection = try installedTopicSelection(scope), let layer = scope.layer(in: selection)
        else { return nil }
        let isArabic = scope.locale == "ar"
        // This on-demand view is deliberately bounded to the current curated publisher layer.
        guard layer.manifest.passageCount <= 10_000 else { return nil }
        var membershipCount = 0
        var remainingBytes = 26 * 1_024 * 1_024
        func charge(_ bytes: Int) throws {
            guard bytes <= remainingBytes else { throw LayeredContentError.invalidArtifact }
            remainingBytes -= bytes
        }
        var topics = [Int: InstalledPublisherTopics.Topic]()
        for shard in layer.manifest.shards {
            try Task.checkCancellation()
            try charge(shard.pack.byteSize + shard.index.byteSize)
            let pack = try object(shard.pack)
            let entries = try LayeredContent.index(object(shard.index), shard: shard)
            if !isArabic {
                guard
                    let baseShard = selection.arabic.manifest.shards.first(where: {
                        $0.index.sha256 == shard.arabicIndexSHA256 && $0.volumeId == shard.volumeId
                    })
                else { throw LayeredContentError.invalidArtifact }
                try charge(baseShard.index.byteSize)
                let identities = Set(
                    try LayeredContent.index(object(baseShard.index), shard: baseShard).map(\.canonicalId))
                guard entries.allSatisfy({ identities.contains($0.canonicalId) })
                else { throw LayeredContentError.invalidArtifact }
            }
            for (offset, entry) in entries.enumerated() {
                if offset.isMultiple(of: 32) { try Task.checkCancellation() }
                let passage = try LayeredContent.passage(
                    pack, entry: entry, endOfPack: offset == entries.count - 1, isArabic: isArabic)
                guard let details = passage.publisherDetails, !details.categories.isEmpty else { continue }
                let number = passage.sourceRecordId
                guard number.utf8.allSatisfy({ (48...57).contains($0) }),
                    details.sourceUrl == "https://hadeethenc.com/\(scope.locale)/browse/hadith/\(number)"
                else { throw LayeredContentError.invalidArtifact }
                let target = InstalledPublisherTopics.Passage(id: passage.canonicalId, number: number)
                for category in details.categories {
                    if let topic = topics[category.id], topic.category != category {
                        throw LayeredContentError.invalidArtifact
                    }
                    if topics[category.id]?.passages.last?.id == target.id { continue }
                    membershipCount += 1
                    guard membershipCount <= 50_000 else { throw LayeredContentError.invalidArtifact }
                    topics[category.id, default: .init(category: category, passages: [])].passages.append(target)
                    guard topics.count <= 2_048 else { throw LayeredContentError.invalidArtifact }
                }
            }
        }
        try Task.checkCancellation()
        guard let current = try installedTopicSelection(scope), let latestLayer = scope.layer(in: current) else {
            return nil
        }
        return InstalledPublisherTopics(
            scope: scope, expiresAt: min(current.arabic.access.expiresAt, latestLayer.access.expiresAt),
            topics: topics.values.sorted { $0.id < $1.id })
    }

    private func readableSelection(_ edition: Edition?, locale: String?, digest: String? = nil) -> LayeredSelection? {
        guard let selected = edition?.selection(locale: locale, digest: digest, now: now()),
            !isDenied(selected.arabic.access.manifestSHA256)
        else { return nil }
        if let translation = selected.translation, isDenied(translation.access.manifestSHA256) {
            return LayeredSelection(
                arabic: selected.arabic, arabicContentSHA256: selected.arabicContentSHA256, translation: nil,
                artifactPath: selected.artifactPath)
        }
        return selected
    }

    func search(
        collection: String, arabicDigest: String, locale: String, translationDigest: String? = nil, text: String,
        limit: Int, referencesOnly: Bool = false
    ) async throws -> [EnglishSearchResult] {
        guard text.utf8.count <= LayeredSearchIndex.maxQueryBytes else { return [] }
        await acquireInstalledSearch()
        defer { releaseInstalledSearch() }
        try Task.checkCancellation()

        var retriedCorruption = false
        for _ in 0..<3 {
            guard
                let selection = try searchSelection(
                    collection: collection, arabicDigest: arabicDigest, locale: locale,
                    translationDigest: translationDigest
                )
            else {
                throw Failure.denied
            }
            let layers = [selection.arabic, selection.translation].compactMap { $0 }
            let fs = FileManager.default
            var needed = layers.filter { !fs.fileExists(atPath: searchFile($0).path) }
            if needed.isEmpty {
                do {
                    return try search(
                        selection: selection, collection: collection, text: text, limit: limit,
                        referencesOnly: referencesOnly,
                        foldPrintedDigits: locale == "ar" && selection.translation == nil)
                } catch let error as StaleSearchIndex {
                    try fs.removeItem(at: searchFile(error.layer))
                    needed = [error.layer]
                } catch let error as LayeredSearchIndex.Failure where error.corrupt && !retriedCorruption {
                    retriedCorruption = true
                    for layer in layers {
                        let file = searchFile(layer)
                        if fs.fileExists(atPath: file.path) { try fs.removeItem(at: file) }
                    }
                    needed = layers
                }
            } else {
                for layer in layers {
                    let file = searchFile(layer)
                    if fs.fileExists(atPath: file.path) {
                        try? fs.setAttributes([.modificationDate: now()], ofItemAtPath: file.path)
                    }
                }
            }
            for layer in needed {
                try await buildSearchIndex(layer, collection: collection, arabicDigest: arabicDigest, locale: locale)
            }
        }
        throw LayeredContentError.invalidArtifact
    }

    private func acquireInstalledSearch() async {
        if installedSearchBusy {
            await withCheckedContinuation { installedSearchWaiters.append($0) }
        } else {
            installedSearchBusy = true
        }
    }

    private func releaseInstalledSearch() {
        if installedSearchWaiters.isEmpty {
            installedSearchBusy = false
        } else {
            installedSearchWaiters.removeFirst().resume()
        }
    }

    private func search(
        selection: LayeredSelection, collection: String, text: String, limit: Int, referencesOnly: Bool,
        foldPrintedDigits: Bool
    ) throws -> [EnglishSearchResult] {
        let base = selection.arabic
        let arabic = try openSearchIndex(for: base)
        defer { arabic.close() }
        var results: [EnglishSearchResult] = []
        var seen = Set<String>()
        func append(_ hits: [LayeredSearchIndex.Hit], from layer: AuthorizedLayer) throws {
            for hit in hits where results.count < limit && !seen.contains(hit.id) {
                let target = layer.manifest.kind == "base" ? hit : try arabic.location(for: hit.id)
                guard let target, base.manifest.shards.indices.contains(target.shard) else { continue }
                let shard = base.manifest.shards[target.shard]
                guard (0..<shard.count).contains(target.row) else { continue }
                let location = LayeredPassageLocation(
                    canonicalId: target.id, shard: target.shard, row: target.row, indexSHA256: shard.index.sha256,
                    volumeId: shard.volumeId, savedHadithId: nil)
                results.append(
                    EnglishSearchResult(
                        hadithId: hit.id, canonicalId: hit.id, collectionSlug: collection, providerHadithId: hit.id,
                        referenceDisplay: hit.reference.isEmpty ? base.manifest.collectionName : hit.reference,
                        snippet: hit.snippet, layeredLocation: location, searchSource: layer.manifest.edition.publisher,
                        arabicSearchDigest: base.access.manifestSHA256,
                        searchDigest: layer.access.manifestSHA256,
                        searchDeadline: min(base.access.expiresAt, layer.access.expiresAt)))
                seen.insert(hit.id)
            }
        }
        let translated = try selection.translation.map(openSearchIndex)
        defer { translated?.close() }
        if let translated, let translation = selection.translation {
            try append(translated.exact(text, limit: limit), from: translation)
        }
        if results.count < limit {
            try append(
                arabic.exact(text, limit: limit, referencesOnly: referencesOnly, foldPrintedDigits: foldPrintedDigits),
                from: base)
        }
        if !referencesOnly && results.isEmpty {
            if let translated, let translation = selection.translation {
                try append(translated.lexical(text, limit: limit), from: translation)
            }
            if results.count < limit { try append(arabic.lexical(text, limit: limit), from: base) }
            if results.isEmpty, let phrase = LayeredSearchIndex.arabicTopic(text) {
                try append(arabic.lexical(phrase, limit: limit), from: base)
            }
        }
        if !referencesOnly, results.count < limit,
            let catalog = ReadingTopics.catalog(for: base.access.manifestSHA256)
        {
            let ids = catalog.matches(text).filter { !seen.contains($0) }
            try append(ids.compactMap { try arabic.location(for: $0) }, from: base)
        }
        try Task.checkCancellation()
        let checkedAt = now()
        guard base.access.allowsReading(at: checkedAt) else { throw Failure.denied }
        return results.filter {
            ($0.searchDeadline ?? 0) > checkedAt.timeIntervalSince1970 * 1000 && $0.searchDigest.map(isDenied) == false
        }
    }

    func hostedSearch(
        _ edition: LayeredHostedSearch, arabic: LayeredAccess, text: String, limit: Int,
        referencesOnly: Bool = false, foldPrintedDigits: Bool = false, fetch: @escaping Fetch
    ) async throws -> [(id: String, reference: String)] {
        let descriptor = edition.index
        try descriptor.validate()
        let directory = searchRoot.appendingPathComponent("_hosted", isDirectory: true)
        try prepareDirectories()
        let fs = FileManager.default
        try fs.createDirectory(at: directory, withIntermediateDirectories: true)
        let index = directory.appendingPathComponent(descriptor.indexSHA256 + ".sqlite")
        for attempt in 0..<2 {
            if try !verifiedHostedIndex(index, descriptor: descriptor) {
                try await downloadHostedIndex(edition, arabic: arabic, destination: index, fetch: fetch)
            }
            try Task.checkCancellation()
            guard !isDenied(edition.access.manifestSHA256), edition.access.allowsReading(at: now()) else {
                throw Failure.denied
            }
            try? fs.setAttributes([.modificationDate: now()], ofItemAtPath: index.path)
            trimSearchCache()
            do {
                let database = try LayeredSearchIndex(file: index)
                defer { database.close() }
                return try database.portableMatches(
                    text, locale: edition.locale, limit: limit, referencesOnly: referencesOnly,
                    foldPrintedDigits: foldPrintedDigits, manifestDigest: edition.access.manifestSHA256)
            } catch let error as LayeredSearchIndex.Failure where error.corrupt && attempt == 0 {
                try fs.removeItem(at: index)
            }
        }
        throw LayeredContentError.invalidArtifact
    }

    private func downloadHostedIndex(
        _ edition: LayeredHostedSearch, arabic: LayeredAccess, destination: URL, fetch: @escaping Fetch
    ) async throws {
        let key = edition.index.indexSHA256
        if let pending = hostedDownloads[key] { return try await pending.value }
        let task = Task { try await writeHostedIndex(edition, arabic: arabic, destination: destination, fetch: fetch) }
        hostedDownloads[key] = task
        defer { hostedDownloads[key] = nil }
        try await task.value
    }

    private func writeHostedIndex(
        _ edition: LayeredHostedSearch, arabic: LayeredAccess, destination: URL, fetch: Fetch
    ) async throws {
        let fs = FileManager.default
        let staging = destination.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".partial")
        guard
            fs.createFile(
                atPath: staging.path, contents: nil, attributes: [.protectionKey: FileProtectionType.complete])
        else { throw LayeredContentError.invalidArtifact }
        defer { try? fs.removeItem(at: staging) }
        let writer = try FileHandle(forWritingTo: staging)
        defer { try? writer.close() }
        var digest = SHA256()
        for chunk in edition.index.chunks {
            guard !isDenied(edition.access.manifestSHA256), edition.access.allowsReading(at: now()) else {
                throw Failure.denied
            }
            let data = try await fetch(chunk, arabic, edition.access)
            try chunk.verify(data)
            try writer.write(contentsOf: data)
            digest.update(data: data)
        }
        try writer.close()
        guard Self.digestString(digest.finalize()) == edition.index.indexSHA256 else {
            throw LayeredContentError.invalidArtifact
        }
        if fs.fileExists(atPath: destination.path) { try fs.removeItem(at: destination) }
        try fs.moveItem(at: staging, to: destination)
    }

    private func verifiedHostedIndex(_ file: URL, descriptor: LayeredHostedSearch.Index) throws -> Bool {
        guard (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == descriptor.byteSize else { return false }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        var count = 0
        while let bytes = try handle.read(upToCount: 128 * 1024), !bytes.isEmpty {
            count += bytes.count
            if count > descriptor.byteSize { return false }
            hash.update(data: bytes)
        }
        return count == descriptor.byteSize && Self.digestString(hash.finalize()) == descriptor.indexSHA256
    }

    private static func digestString(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    private var searchRoot: URL { root.appendingPathComponent("search-v1", isDirectory: true) }

    private func searchDirectory(_ collection: String) -> URL {
        searchRoot.appendingPathComponent(collection, isDirectory: true)
    }

    private func searchFile(_ layer: AuthorizedLayer) -> URL {
        searchDirectory(layer.manifest.collectionId).appendingPathComponent(layer.access.manifestSHA256 + ".sqlite")
    }

    private func buildSearchIndex(
        _ layer: AuthorizedLayer, collection: String, arabicDigest: String, locale: String
    ) async throws {
        let file = searchFile(layer)
        let fs = FileManager.default
        if fs.fileExists(atPath: file.path) {
            try? fs.setAttributes([.modificationDate: now()], ofItemAtPath: file.path)
            return
        }
        try fs.createDirectory(at: searchRoot, withIntermediateDirectories: true)
        trimSearchCache()
        let temporary = searchRoot.appendingPathComponent("installed-\(UUID().uuidString).partial")
        defer { try? fs.removeItem(at: temporary) }
        let digest = layer.access.manifestSHA256
        let build = Task.detached(priority: .utility) {
            let database = try LayeredSearchIndex(file: temporary, create: true)
            defer { database.close() }
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete], ofItemAtPath: temporary.path)
            try database.build(layer.manifest, manifestDigest: digest) { receipt in
                guard !self.isDenied(arabicDigest), !self.isDenied(digest) else { throw Failure.denied }
                guard let value = try self.stored(receipt) else { throw LayeredContentError.invalidArtifact }
                return value
            }
        }
        do {
            try await withTaskCancellationHandler {
                try await build.value
            } onCancel: {
                build.cancel()
            }
        } catch Failure.denied where digest != arabicDigest && !isDenied(arabicDigest) {
            return
        }
        try Task.checkCancellation()
        guard
            let current = try searchSelection(
                collection: collection, arabicDigest: arabicDigest, locale: locale,
                translationDigest: digest == arabicDigest ? nil : digest)
        else { throw Failure.denied }
        guard digest == arabicDigest || digest == current.translation?.access.manifestSHA256 else { return }
        if !fs.fileExists(atPath: file.path) {
            try fs.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fs.moveItem(at: temporary, to: file)
            trimSearchCache()
        }
    }

    private func openSearchIndex(for layer: AuthorizedLayer) throws -> LayeredSearchIndex {
        let file = searchFile(layer)
        let fs = FileManager.default
        try? fs.setAttributes([.modificationDate: now()], ofItemAtPath: file.path)
        let index = try LayeredSearchIndex(file: file)
        do {
            guard try index.matches(manifestDigest: layer.access.manifestSHA256) else {
                throw StaleSearchIndex(layer: layer)
            }
            return index
        } catch {
            index.close()
            throw error
        }
    }

    private func pruneSearch(collection: String, active: Edition?) {
        let directory = searchDirectory(collection)
        let fs = FileManager.default
        var keep = Set<String>()
        if let active, active.arabic.access.allowsReading(at: now()),
            !isDenied(active.arabic.access.manifestSHA256)
        {
            keep.insert(active.arabic.access.manifestSHA256 + ".sqlite")
            for layers in [active.translationEditions, active.previousTranslations] {
                for layer in layers.values
                where layer.access.allowsReading(at: now()) && !isDenied(layer.access.manifestSHA256) {
                    keep.insert(layer.access.manifestSHA256 + ".sqlite")
                }
            }
        }
        for file in (try? fs.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        where !keep.contains(file.lastPathComponent) {
            try? fs.removeItem(at: file)
        }
    }

    private func trimSearchCache() {
        let fs = FileManager.default
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let files =
            fs.enumerator(at: searchRoot, includingPropertiesForKeys: keys)?.compactMap { item in
                (item as? URL).flatMap { url -> (URL, Int, Date)? in
                    guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
                    let modified = values.contentModificationDate ?? .distantPast
                    if url.pathExtension == "partial", modified < now().addingTimeInterval(-15 * 60) {
                        try? fs.removeItem(at: url)
                    }
                    guard url.pathExtension == "sqlite" else { return nil }
                    return (url, values.fileSize ?? 0, modified)
                }
            } ?? []
        var size = files.reduce(0) { $0 + $1.1 }
        for (url, bytes, _) in files.sorted(by: { $0.2 < $1.2 }) where size > 96 * 1024 * 1024 {
            if (try? fs.removeItem(at: url)) != nil { size -= bytes }
        }
    }

    /// Uncommitted artifacts can be reused after an interruption. Only committed receipts allow offline reading.
    func install(
        _ selection: LayeredSelection, locale: String?, fetch: Fetch, check: Check, reviews: FetchReviews? = nil,
        report: @Sendable (OfflineCollectionStatus) async -> Void = { _ in }
    ) async throws {
        let collection = selection.arabic.manifest.collectionId
        try selection.validate(collection: collection, locale: locale, appVersion: appVersion, now: now())
        guard !changing else { throw Failure.busy }
        changing = true
        defer { changing = false }
        try prepareDirectories()

        let current = try read(collection)
        let base = selection.arabic
        let missingArabic = try missingObjects(base.manifest)
        let outline = base.manifest.outline ?? []
        let digest = selection.arabicContentSHA256
        let needsArabic =
            !missingArabic.isEmpty || current?.active?.arabicContentSHA256 != digest
            || outline.indices.contains { contents(digest: digest, index: $0) == nil }
        var pending = missingArabic
        if let translation = selection.translation { pending.formUnion(try missingObjects(translation.manifest)) }
        let need = pending.reduce(Int64(0)) { $0 + Int64($1.byteSize) }
        if let available = availableBytes(root), available < need + 8 * 1024 * 1024 {
            throw Failure.insufficientSpace
        }

        var received: Int64 = 0
        func verifyProgress(_ receipt: LayeredArtifact) async {
            if pending.remove(receipt) != nil {
                received += Int64(receipt.byteSize)
                await report(.downloading(progress: Double(received) / Double(need)))
            }
        }
        if need > 0 { await report(.downloading(progress: 0)) }

        if needsArabic {
            var headings: [[LayeredHeading]] = []
            var summaries: [String: [String: LayeredHeadingSummary]] = [:]
            for shard in outline {
                let bytes = try await ensureObject(shard.object, base: base.access, layer: base.access, fetch: fetch)
                headings.append(try LayeredContent.headings(bytes, shard: shard))
                await verifyProgress(shard.object)
            }
            for (index, shard) in base.manifest.shards.enumerated() {
                let rows = try await verifyShard(
                    shard, base: base.access, layer: base.access, isArabic: true, fetch: fetch, verified: verifyProgress
                )
                for (row, passage) in rows.enumerated() {
                    let position = LayeredHeadingSummary.Position(
                        canonicalId: passage.canonicalId, shard: index, row: row)
                    for id in [passage.bookId, passage.chapterId].compactMap({ $0 }) {
                        let summary = LayeredHeadingSummary(headingId: id, count: 0, first: position)
                        summaries[shard.volumeId, default: [:]][id, default: summary].count += 1
                    }
                }
            }
            for (index, shard) in outline.enumerated() {
                let counts = summaries[shard.volumeId, default: [:]]
                let records = headings[index].compactMap { counts[$0.id] }
                let bytes = try JSONEncoder().encode(records)
                try bytes.write(
                    to: objects.appendingPathComponent(contentsName(digest: digest, index: index)),
                    options: [.atomic, .completeFileProtection])
            }
        }
        if let translation = selection.translation {
            for title in translation.manifest.translatedOutline ?? [] {
                guard let anchor = outline.first(where: title.matches) else {
                    throw LayeredContentError.invalidManifest
                }
                let headings = try LayeredContent.headings(object(anchor.object), shard: anchor)
                let bytes = try await ensureObject(
                    title.object, base: base.access, layer: translation.access, fetch: fetch)
                _ = try LayeredContent.chapterTitles(bytes, shard: title, headings: headings)
                await verifyProgress(title.object)
            }
            for shard in translation.manifest.shards {
                _ = try await verifyShard(
                    shard, base: base.access, layer: translation.access, isArabic: false, fetch: fetch,
                    verified: verifyProgress)
            }
        }
        await report(.verifying)
        if let reviews { try await cacheReviewedAliases(for: base, fetch: reviews) }

        try Task.checkCancellation()
        let access = try await check(base.access.manifestSHA256, selection.translation?.access.manifestSHA256)
        try Task.checkCancellation()
        let latest = try read(collection)
        guard let access, let edition = confirmed(selection, access: access, current: latest?.active) else {
            throw Failure.denied
        }
        let replacedArabic = latest?.active?.arabic.access.manifestSHA256 != edition.arabic.access.manifestSHA256
        let previous = replacedArabic ? latest?.active ?? latest?.previous : latest?.previous
        try write(Releases(active: edition, previous: previous), collection: collection)
        try? pruneObjects(removing: [])
    }

    /// Keep valid Arabic if the service explicitly denies only the selected translation.
    /// Network errors leave the saved receipt available until its own deadline.
    func reauthorize(
        collection: String, locale: String?, expectedArabic: String? = nil, translationDigest: String? = nil,
        check: Check
    ) async throws -> LayeredSelection? {
        guard let pinned = try read(collection)?.active,
            expectedArabic.map({ $0 == pinned.arabic.access.manifestSHA256 }) != false
        else { return nil }

        let base = pinned.arabic
        let translation = pinned.layer(locale: locale, digest: translationDigest)
        guard translationDigest == nil || translation != nil else { return nil }
        let access = try await check(base.access.manifestSHA256, translation?.access.manifestSHA256)
        try Task.checkCancellation()
        return try recordAuthorization(
            collection: collection, locale: locale, arabicDigest: base.access.manifestSHA256,
            translationDigest: translation?.access.manifestSHA256, access: access)
    }

    func recordAuthorization(
        collection: String, locale: String?, arabicDigest: String, translationDigest: String?,
        access: LayeredInstalledAccess?
    ) throws -> LayeredSelection? {
        let checkedAt = now()
        let refreshedArabic: LayeredAccess? = (access?.arabic).flatMap { value in
            value.manifestSHA256 == arabicDigest && value.allowsReading(at: checkedAt)
                && !isDenied(arabicDigest) ? value : nil
        }
        if refreshedArabic == nil { markDenied(arabicDigest) }
        let refreshedTranslation: LayeredAccess?
        if refreshedArabic != nil, let digest = translationDigest {
            refreshedTranslation = (access?.translation).flatMap { value in
                value.manifestSHA256 == digest && value.allowsReading(at: checkedAt)
                    && !isDenied(digest) ? value : nil
            }
            if refreshedTranslation == nil { markDenied(digest) }
        } else {
            refreshedTranslation = nil
        }
        guard let current = try read(collection) else { return nil }

        func renewed(_ edition: Edition?) -> Edition? {
            guard let edition else { return nil }
            let sameArabic = edition.arabic.access.manifestSHA256 == arabicDigest
            if sameArabic && refreshedArabic == nil { return nil }
            var renewed = edition
            if let refreshedArabic, sameArabic {
                renewed.arabic = AuthorizedLayer(manifest: edition.arabic.manifest, access: refreshedArabic)
            }
            if refreshedArabic != nil, let translationDigest {
                func refresh(_ layers: inout [String: AuthorizedLayer]) {
                    guard let entry = layers.first(where: { $0.value.access.manifestSHA256 == translationDigest })
                    else { return }
                    layers[entry.key] = refreshedTranslation.map {
                        AuthorizedLayer(manifest: entry.value.manifest, access: $0)
                    }
                }
                refresh(&renewed.translationEditions)
                refresh(&renewed.previousTranslations)
            }
            return renewed
        }

        let active = renewed(current.active)
        let previous = renewed(current.previous)
        if refreshedArabic == nil || translationDigest != nil && refreshedTranslation == nil {
            pruneSearch(collection: collection, active: active)
        }
        if active == nil && previous == nil {
            try FileManager.default.removeItem(at: recordURL(collection))
        } else {
            try write(Releases(active: active, previous: previous), collection: collection)
        }
        guard active?.arabic.access.manifestSHA256 == arabicDigest else { return nil }
        return active?.selection(locale: locale, digest: translationDigest, now: checkedAt)
    }

    struct TranslationSlot: Identifiable, Sendable {
        let installation: LayeredInstallation
        let arabicDigest: String
        let isDefault: Bool
        let isCompatible: Bool
        let current: AuthorizedLayer?
        let previous: AuthorizedLayer?
        let layer: AuthorizedLayer
        var id: String { layer.access.manifestSHA256 }
    }

    private func readableSlot(_ layer: AuthorizedLayer?) -> AuthorizedLayer? {
        layer.flatMap { !isDenied($0.access.manifestSHA256) && $0.access.allowsReading(at: now()) ? $0 : nil }
    }

    func translationSlots(collection: String) throws -> [TranslationSlot] {
        guard let active = try read(collection)?.active, readableSlot(active.arabic) != nil else { return [] }
        return translationSlots(for: active)
    }

    private func translationSlots(for active: Edition) -> [TranslationSlot] {
        Set(active.translationEditions.keys).union(active.previousTranslations.keys).sorted().compactMap { key in
            let current = readableSlot(active.translationEditions[key])
            let previous = readableSlot(active.previousTranslations[key])
            guard let layer = current ?? previous else { return nil }
            let selection = LayeredSelection(
                arabic: active.arabic, arabicContentSHA256: active.arabicContentSHA256,
                translation: layer, artifactPath: "/content/layered/")
            let compatible: Void? = try? selection.validate(
                collection: active.arabic.manifest.collectionId, locale: layer.manifest.locale,
                appVersion: appVersion, now: now())
            return TranslationSlot(
                installation: self, arabicDigest: active.arabic.access.manifestSHA256,
                isDefault: active.translationDefaults[layer.manifest.locale] == key,
                isCompatible: compatible != nil, current: current, previous: previous, layer: layer)
        }
    }

    func rollbackTranslation(
        collection: String, arabicDigest: String, currentDigest: String?, previousDigest: String,
        check: Check
    ) async throws -> Bool {
        guard !changing else { throw Failure.busy }
        guard let active = try read(collection)?.active,
            active.arabic.access.manifestSHA256 == arabicDigest,
            let entry = active.previousTranslations.first(where: { $0.value.access.manifestSHA256 == previousDigest }),
            readableSlot(active.translationEditions[entry.key])?.access.manifestSHA256 == currentDigest
        else { return false }
        changing = true
        defer { changing = false }
        let prior = entry.value
        let selection = LayeredSelection(
            arabic: active.arabic, arabicContentSHA256: active.arabicContentSHA256,
            translation: prior, artifactPath: "/content/layered/")
        try selection.validate(
            collection: collection, locale: prior.manifest.locale, appVersion: appVersion, now: now())
        guard try missingObjects(prior.manifest).isEmpty,
            let access = try await check(arabicDigest, previousDigest)
        else { return false }
        try Task.checkCancellation()
        guard let latest = try read(collection), let edition = latest.active,
            edition.arabic.access.manifestSHA256 == arabicDigest,
            readableSlot(edition.translationEditions[entry.key])?.access.manifestSHA256 == currentDigest,
            edition.previousTranslations[entry.key]?.access.manifestSHA256 == previousDigest,
            var restored = confirmed(selection, access: access, current: edition)
        else { return false }
        if currentDigest == nil { restored.previousTranslations.removeValue(forKey: entry.key) }
        try write(Releases(active: restored, previous: latest.previous), collection: collection)
        return true
    }

    func removeTranslation(
        collection: String, arabicDigest: String, currentDigest: String?, previousDigest: String? = nil
    ) throws {
        guard !changing else { throw Failure.busy }
        guard let releases = try read(collection), var active = releases.active,
            active.arabic.access.manifestSHA256 == arabicDigest
        else { return }
        let entry =
            currentDigest.flatMap { digest in
                active.translationEditions.first { $0.value.access.manifestSHA256 == digest }
            }
            ?? (currentDigest == nil
                ? previousDigest.flatMap { digest in
                    active.previousTranslations.first {
                        $0.value.access.manifestSHA256 == digest
                            && readableSlot(active.translationEditions[$0.key]) == nil
                    }
                } : nil)
        guard let entry else { return }
        active.translationEditions.removeValue(forKey: entry.key)
        active.previousTranslations.removeValue(forKey: entry.key)
        if active.translationDefaults[entry.value.manifest.locale] == entry.key {
            active.translationDefaults.removeValue(forKey: entry.value.manifest.locale)
        }
        try write(Releases(active: active, previous: releases.previous), collection: collection)
        try? pruneObjects(removing: digests(releases.active))
    }

    func rollback(collection: String, locale: String?, check: Check) async throws -> Bool {
        guard !changing else { throw Failure.busy }
        guard let saved = try read(collection), let previous = saved.previous,
            let selection = previous.selection(locale: locale, now: now())
        else { return false }
        changing = true
        defer { changing = false }
        try selection.validate(collection: collection, locale: locale, appVersion: appVersion, now: now())
        let manifests = [selection.arabic.manifest] + (selection.translation.map { [$0.manifest] } ?? [])
        guard try manifests.allSatisfy({ try missingObjects($0).isEmpty }),
            let access = try await check(
                selection.arabic.access.manifestSHA256, selection.translation?.access.manifestSHA256)
        else { return false }
        try Task.checkCancellation()
        let latest = try read(collection)
        guard let prior = latest?.previous?.selection(locale: locale, now: now()),
            prior.arabic.access.manifestSHA256 == selection.arabic.access.manifestSHA256,
            prior.translation?.access.manifestSHA256 == selection.translation?.access.manifestSHA256,
            let restored = confirmed(prior, access: access, current: latest?.previous)
        else { return false }
        try write(Releases(active: restored, previous: latest?.active), collection: collection)
        return true
    }

    struct RetainedCollection: Sendable {
        let slug: String
        let name: String
        let active: LayeredSelection?
        let slots: [TranslationSlot]
    }

    func retainedCollections() -> [RetainedCollection] {
        let files = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file in
            let slug = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "json", LayeredContent.isID(slug), let releases = try? read(slug),
                let available = [releases.active, releases.previous].compactMap({ $0 }).first(where: {
                    $0.arabic.access.allowsReading(at: now())
                })
            else { return nil }
            let selection = readableSelection(releases.active, locale: nil).flatMap { base -> LayeredSelection? in
                do {
                    try base.validate(collection: slug, locale: nil, appVersion: appVersion, now: now())
                    return base
                } catch {
                    return nil
                }
            }
            return RetainedCollection(
                slug: slug, name: available.arabic.manifest.collectionName, active: selection,
                slots: selection == nil ? [] : releases.active.map { translationSlots(for: $0) } ?? [])
        }.sorted { $0.slug < $1.slug }
    }

    func hasPrevious(collection: String) -> Bool {
        let releases = try? read(collection)
        return releases?.previous?.arabic.access.allowsReading(at: now()) == true
    }

    func remove(collection: String) throws {
        guard !changing else { throw Failure.busy }
        guard let releases = try read(collection) else { return }
        try FileManager.default.removeItem(at: recordURL(collection))
        pruneSearch(collection: collection, active: nil)
        let removed = digests(releases.active).union(digests(releases.previous))
        try? pruneObjects(removing: removed)
    }

    private func digests(_ edition: Edition?) -> Set<String> {
        guard let edition else { return [] }
        let manifests =
            [edition.arabic.manifest] + edition.translationEditions.values.map(\.manifest)
            + edition.previousTranslations.values.map(\.manifest)
        let summaries = (edition.arabic.manifest.outline ?? []).indices.map {
            contentsName(digest: edition.arabicContentSHA256, index: $0)
        }
        return Set(
            [edition.arabic.access.manifestSHA256] + summaries
                + manifests.flatMap { manifest in
                    manifest.shards.flatMap { [$0.index.sha256, $0.pack.sha256] }
                        + (manifest.outline?.map(\.object.sha256) ?? [])
                        + (manifest.translatedOutline?.map(\.object.sha256) ?? [])
                })
    }

    private func pruneObjects(removing: Set<String>) throws {
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        var retained = Set<String>()
        for file in files where file.pathExtension == "json" {
            let collection = file.deletingPathExtension().lastPathComponent
            guard LayeredContent.isID(collection), let releases = try read(collection) else { continue }
            retained.formUnion(digests(releases.active))
            retained.formUnion(digests(releases.previous))
        }
        let cutoff = now().addingTimeInterval(-24 * 60 * 60)
        let stored = try FileManager.default.contentsOfDirectory(
            at: objects, includingPropertiesForKeys: [.contentModificationDateKey]
        )
        for object in stored
        where (LayeredContent.isDigest(object.lastPathComponent) || object.lastPathComponent.hasPrefix("contents-"))
            && !retained.contains(object.lastPathComponent)
        {
            let modified = try object.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            let discarded = removing.contains(object.lastPathComponent)
            if discarded || modified.map({ $0 < cutoff }) == true {
                try FileManager.default.removeItem(at: object)
            }
        }
        for folder in ["reviews", "aliases", "canonical-aliases"] {
            let parent = root.appendingPathComponent(folder, isDirectory: true)
            let editions =
                (try? FileManager.default.contentsOfDirectory(
                    at: parent, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for edition in editions where !retained.contains(edition.lastPathComponent) {
                let modified = try edition.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate
                if removing.contains(edition.lastPathComponent) || modified.map({ $0 < cutoff }) == true {
                    try FileManager.default.removeItem(at: edition)
                }
            }
        }
    }

    func installedCanonicalLocation(
        _ id: String, arabic: AuthorizedLayer, volumeHint: String?
    ) throws -> LayeredPassageLocation? {
        guard LayeredContent.isID(id),
            let active = try active(collection: arabic.manifest.collectionId, locale: nil)?.arabic,
            active.access.manifestSHA256 == arabic.access.manifestSHA256
        else { return nil }
        let shards = active.manifest.shards
        let preferred = shards.indices.filter { shards[$0].volumeId == volumeHint }
        let remaining = shards.indices.filter { shards[$0].volumeId != volumeHint }
        for number in preferred + remaining {
            try Task.checkCancellation()
            let shard = shards[number]
            let entries = try LayeredContent.index(object(shard.index), shard: shard)
            if let row = entries.firstIndex(where: { $0.canonicalId == id }) {
                guard active.access.allowsReading(at: now()) else { return nil }
                return LayeredPassageLocation(
                    canonicalId: id, shard: number, row: row, indexSHA256: shard.index.sha256,
                    volumeId: shard.volumeId, savedHadithId: nil)
            }
        }
        return nil
    }

    func installedTranslations(collection: String, arabicDigest: String) throws -> [AuthorizedLayer] {
        guard let edition = try read(collection)?.active, edition.arabic.access.manifestSHA256 == arabicDigest,
            edition.arabic.access.allowsReading(at: now()), !isDenied(arabicDigest)
        else { return [] }
        return edition.translationEditions.values.filter {
            $0.access.allowsReading(at: now()) && !isDenied($0.access.manifestSHA256)
        }
    }

    func activeLocales(collection: String, arabicDigest: String) throws -> [String] {
        try Set(installedTranslations(collection: collection, arabicDigest: arabicDigest).map(\.manifest.locale))
            .sorted()
    }

    func savedAlias(_ anchor: ReadingPositionAnchor, arabic: LayeredAccess) -> LayeredPassageLocation? {
        guard let path = aliasURL(anchor, arabic: arabic),
            let saved = readReview(path.lastPathComponent, arabic: arabic) ?? readAlias(at: path, arabic: arabic),
            saved.legacyAnchor == anchor
        else { return nil }
        return saved
    }

    func savedCanonicalAlias(_ id: String, arabic: LayeredAccess) -> LayeredPassageLocation? {
        guard let path = canonicalAliasURL(id, arabic: arabic),
            let saved = readReview(canonicalReviewKey(id), arabic: arabic) ?? readAlias(at: path, arabic: arabic),
            saved.canonicalId == id
        else { return nil }
        return saved
    }

    private func readAlias(at path: URL, arabic: LayeredAccess) -> LayeredPassageLocation? {
        guard arabic.allowsReading(at: now()), let file = try? FileHandle(forReadingFrom: path)
        else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: 4097), data.count <= 4096,
            let saved = try? JSONDecoder().decode(LayeredPassageLocation.self, from: data),
            saved.legacyAnchor != nil, saved.savedHadithId != nil
        else { return nil }
        return saved
    }

    func saveAlias(_ location: LayeredPassageLocation, arabic: LayeredAccess, canonical: Bool = false) {
        guard let anchor = location.legacyAnchor, location.savedHadithId != nil,
            arabic.allowsReading(at: now()), let path = aliasURL(anchor, arabic: arabic),
            let data = try? JSONEncoder().encode(location)
        else { return }
        do {
            try prepareDirectories()
            let folder = path.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let aliases = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            if aliases.count < 256 || FileManager.default.fileExists(atPath: path.path) {
                try data.write(to: path, options: [.atomic, .completeFileProtection])
            }
            if canonical, let path = canonicalAliasURL(location.canonicalId, arabic: arabic) {
                let folder = path.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let aliases = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                if aliases.count < 256 || FileManager.default.fileExists(atPath: path.path) {
                    try data.write(to: path, options: [.atomic, .completeFileProtection])
                }
            }
        } catch {
            // The verified alias still applies to the active Reader.
        }
    }

    private func aliasURL(_ anchor: ReadingPositionAnchor, arabic: LayeredAccess) -> URL? {
        guard LayeredContent.isDigest(arabic.manifestSHA256),
            let bytes = try? JSONEncoder().encode([anchor.provider, anchor.collectionSlug, anchor.providerHadithId])
        else { return nil }
        return root.appendingPathComponent("aliases", isDirectory: true)
            .appendingPathComponent(arabic.manifestSHA256, isDirectory: true)
            .appendingPathComponent(LayeredContent.digest(bytes))
    }

    private func canonicalAliasURL(_ id: String, arabic: LayeredAccess) -> URL? {
        guard LayeredContent.isDigest(arabic.manifestSHA256), LayeredContent.isID(id) else { return nil }
        return root.appendingPathComponent("canonical-aliases", isDirectory: true)
            .appendingPathComponent(arabic.manifestSHA256, isDirectory: true)
            .appendingPathComponent(id)
    }

    private func canonicalReviewKey(_ id: String) -> String {
        LayeredContent.digest(Data("canonical:\(id)".utf8))
    }

    private func reviewRoot(_ digest: String) -> URL {
        root.appendingPathComponent("reviews", isDirectory: true).appendingPathComponent(digest, isDirectory: true)
    }

    private func readReview(_ key: String, arabic: LayeredAccess) -> LayeredPassageLocation? {
        guard arabic.allowsReading(at: now()) else { return nil }
        let file = reviewRoot(arabic.manifestSHA256).appendingPathComponent(String(key.prefix(3)))
        return (try? readReviewBucket(file))?[key]
    }

    private func readReviewBucket(_ file: URL) throws -> [String: LayeredPassageLocation] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let limit = 128 * 1024
        guard let bytes = try handle.read(upToCount: limit + 1), bytes.count <= limit
        else { throw LayeredContentError.invalidArtifact }
        return try JSONDecoder().decode([String: LayeredPassageLocation].self, from: bytes)
    }

    private func cacheReviewedAliases(for base: AuthorizedLayer, fetch: FetchReviews) async throws {
        let digest = base.access.manifestSHA256
        let destination = reviewRoot(digest)
        guard !FileManager.default.fileExists(atPath: destination.path) else { return }
        let staged = destination.deletingLastPathComponent()
            .appendingPathComponent("pending-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staged, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staged) }
        var cursor: String?
        repeat {
            try Task.checkCancellation()
            guard base.access.allowsReading(at: now()), let page = try await fetch(digest, cursor),
                page.items.count <= 32, page.next == nil || page.next != cursor
            else { throw Failure.denied }
            var buckets: [String: [String: LayeredPassageLocation]] = [:]
            for item in page.items {
                let location = item.location
                guard let anchor = location.legacyAnchor, location.savedHadithId != nil,
                    let legacy = aliasURL(anchor, arabic: base.access)?.lastPathComponent,
                    LayeredContent.isID(location.canonicalId), base.manifest.shards.indices.contains(location.shard)
                else { throw LayeredContentError.invalidArtifact }
                let shard = base.manifest.shards[location.shard]
                guard shard.volumeId == location.volumeId, shard.index.sha256 == location.indexSHA256,
                    (0..<shard.count).contains(location.row)
                else { throw LayeredContentError.invalidArtifact }
                let keys = item.canonical ? [legacy, canonicalReviewKey(location.canonicalId)] : [legacy]
                for key in keys {
                    buckets[String(key.prefix(3)), default: [:]][key] = location
                }
            }
            for (prefix, additions) in buckets {
                let path = staged.appendingPathComponent(prefix)
                let values = try readReviewBucket(path).merging(additions) { _, new in new }
                let bytes = try JSONEncoder().encode(values)
                guard bytes.count <= 128 * 1024 else { throw LayeredContentError.invalidArtifact }
                try bytes.write(to: path, options: [.atomic, .completeFileProtection])
            }
            cursor = page.next
        } while cursor != nil
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: staged, to: destination)
    }

    func object(_ receipt: LayeredArtifact) throws -> Data {
        guard let result = try stored(receipt) else { throw LayeredContentError.invalidArtifact }
        return result
    }

    func contents(digest: String, index: Int) -> [LayeredHeadingSummary]? {
        let path = objects.appendingPathComponent(contentsName(digest: digest, index: index))
        guard LayeredContent.isDigest(digest), (0..<256).contains(index),
            let file = try? FileHandle(forReadingFrom: path)
        else { return nil }
        defer { try? file.close() }
        let limit = 128 * 1024
        guard let bytes = try? file.read(upToCount: limit + 1), bytes.count <= limit else { return nil }
        return try? JSONDecoder().decode([LayeredHeadingSummary].self, from: bytes)
    }

    private func contentsName(digest: String, index: Int) -> String {
        "contents-\(digest)-\(index)"
    }

    private func confirmed(
        _ selection: LayeredSelection, access: LayeredInstalledAccess, current: Edition?
    ) -> Edition? {
        guard access.arabic.manifestSHA256 == selection.arabic.access.manifestSHA256,
            !isDenied(access.arabic.manifestSHA256),
            access.arabic.allowsReading(at: now())
        else { return nil }
        let arabic = AuthorizedLayer(manifest: selection.arabic.manifest, access: access.arabic)
        var result = Edition(arabic: arabic, arabicContentSHA256: selection.arabicContentSHA256)
        if let current, current.arabicContentSHA256 == selection.arabicContentSHA256 {
            result = current
            result.arabic = arabic
        }
        if let requested = selection.translation {
            guard let confirmed = access.translation, confirmed.manifestSHA256 == requested.access.manifestSHA256,
                !isDenied(confirmed.manifestSHA256), confirmed.allowsReading(at: now())
            else { return nil }
            let id = Edition.key(requested)
            if let old = result.translationEditions[id], old.access.manifestSHA256 != confirmed.manifestSHA256 {
                result.previousTranslations[id] = old
            }
            result.translationEditions[id] = AuthorizedLayer(manifest: requested.manifest, access: confirmed)
            if result.translationDefaults[requested.manifest.locale] == nil {
                result.translationDefaults[requested.manifest.locale] = id
            }
        }
        return result
    }

    private func verifyShard(
        _ shard: LayeredManifest.PassageShard, base: LayeredAccess, layer: LayeredAccess, isArabic: Bool, fetch: Fetch,
        verified: (LayeredArtifact) async -> Void
    ) async throws -> [LayeredPassage] {
        async let packRead = ensureObject(shard.pack, base: base, layer: layer, fetch: fetch)
        let index = try await ensureObject(shard.index, base: base, layer: layer, fetch: fetch)
        let entries = try LayeredContent.index(index, shard: shard)
        await verified(shard.index)
        let pack = try await packRead
        let rows = try entries.enumerated().map { position, entry in
            try LayeredContent.passage(
                pack, entry: entry, endOfPack: position == entries.count - 1, isArabic: isArabic)
        }
        await verified(shard.pack)
        return rows
    }

    private func missingObjects(_ manifest: LayeredManifest) throws -> Set<LayeredArtifact> {
        var receipts = Set(manifest.outline?.map(\.object) ?? [])
        receipts.formUnion(manifest.translatedOutline?.map(\.object) ?? [])
        for shard in manifest.shards {
            receipts.insert(shard.index)
            receipts.insert(shard.pack)
        }
        return try receipts.filter { try stored($0) == nil }
    }

    private func ensureObject(
        _ receipt: LayeredArtifact, base: LayeredAccess, layer: LayeredAccess, fetch: Fetch
    ) async throws -> Data {
        try Task.checkCancellation()
        guard base.allowsReading(at: now()), layer.allowsReading(at: now()) else { throw LayeredContentError.expired }
        if let data = try stored(receipt) { return data }
        let data = try await fetch(receipt, base, layer)
        try Task.checkCancellation()
        try receipt.verify(data)
        try data.write(to: objects.appendingPathComponent(receipt.sha256), options: [.atomic, .completeFileProtection])
        return data
    }

    private nonisolated func stored(_ receipt: LayeredArtifact) throws -> Data? {
        guard receipt.isValid(limit: 2 * 1024 * 1024) else { throw LayeredContentError.invalidArtifact }
        let path = objects.appendingPathComponent(receipt.sha256)
        let size = try? path.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard size == receipt.byteSize else { return nil }
        let file = try FileHandle(forReadingFrom: path)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: receipt.byteSize + 1), (try? receipt.verify(data)) != nil else {
            return nil
        }
        return data
    }

    private func prepareDirectories() throws {
        try Self.prepareRoot(root, fileManager: .default)
        try FileManager.default.createDirectory(at: objects, withIntermediateDirectories: true)
    }

    static func prepareRoot(_ root: URL, fileManager: FileManager) throws {
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        var directory = root
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true
        try directory.setResourceValues(resources)
    }

    private func recordURL(_ collection: String) -> URL {
        root.appendingPathComponent(collection + ".json")
    }

    private func read(_ collection: String) throws -> Releases? {
        guard LayeredContent.isID(collection) else { throw LayeredContentError.invalidManifest }
        let url = recordURL(collection)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let limit = 4 * 1024 * 1024
        guard let bytes = try file.read(upToCount: limit + 1), bytes.count <= limit else {
            throw LayeredContentError.invalidManifest
        }
        let releases = try JSONDecoder().decode(Releases.self, from: bytes)
        if var active = releases.active, let previous = releases.previous,
            active.arabic.access.manifestSHA256 == previous.arabic.access.manifestSHA256,
            active.isLegacy
        {
            for (id, prior) in previous.translationEditions {
                if active.translationEditions[id]?.access.manifestSHA256 != prior.access.manifestSHA256 {
                    active.previousTranslations[id] = prior
                }
            }
            return Releases(active: active, previous: nil)
        }
        return releases
    }

    private func write(_ releases: Releases, collection: String) throws {
        let bytes = try JSONEncoder().encode(releases)
        guard bytes.count <= 4 * 1024 * 1024 else { throw LayeredContentError.invalidManifest }
        try bytes.write(to: recordURL(collection), options: [.atomic, .completeFileProtection])
        pruneSearch(collection: collection, active: releases.active)
    }
}
