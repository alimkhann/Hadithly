import Foundation

struct LayeredInstalledAccess: Decodable, Sendable {
    let arabic: LayeredAccess
    let translation: LayeredAccess?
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

    private let root: URL
    private let objects: URL
    private let appVersion: String
    private let availableBytes: @Sendable (URL) -> Int64?
    private let now: @Sendable () -> Date
    private var changing = false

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
        let arabic: AuthorizedLayer
        let arabicContentSHA256: String
        var translations: [String: AuthorizedLayer]

        func selection(locale: String?, now: Date) -> LayeredSelection? {
            guard arabic.access.allowsReading(at: now) else { return nil }
            let translation = locale.flatMap { translations[$0] }.flatMap { layer in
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

    func active(collection: String, locale: String?) throws -> LayeredSelection? {
        guard let selection = try read(collection)?.active?.selection(locale: locale, now: now()) else { return nil }
        try selection.validate(collection: collection, locale: locale, appVersion: appVersion, now: now())
        return selection
    }

    /// Uncommitted artifacts can be reused after an interruption. Only committed receipts allow offline reading.
    func install(_ selection: LayeredSelection, locale: String?, fetch: Fetch, check: Check) async throws {
        let collection = selection.arabic.manifest.collectionId
        try selection.validate(collection: collection, locale: locale, appVersion: appVersion, now: now())
        guard !changing else { throw Failure.busy }
        changing = true
        defer { changing = false }
        try prepareDirectories()

        let current = try read(collection)
        let base = selection.arabic
        let missingArabic = try missingBytes([base.manifest])
        let outline = base.manifest.outline ?? []
        let digest = selection.arabicContentSHA256
        let needsArabic =
            missingArabic > 0 || current?.active?.arabicContentSHA256 != digest
            || outline.indices.contains { contents(digest: digest, index: $0) == nil }
        let need = missingArabic + (try missingBytes(selection.translation.map { [$0.manifest] } ?? []))
        if let available = availableBytes(root), available < need + 8 * 1024 * 1024 {
            throw Failure.insufficientSpace
        }

        if needsArabic {
            var headings: [[LayeredHeading]] = []
            var summaries: [String: [String: LayeredHeadingSummary]] = [:]
            for shard in outline {
                let bytes = try await ensureObject(shard.object, base: base.access, layer: base.access, fetch: fetch)
                headings.append(try LayeredContent.headings(bytes, shard: shard))
            }
            for (index, shard) in base.manifest.shards.enumerated() {
                let rows = try await verifyShard(
                    shard, base: base.access, layer: base.access, isArabic: true, fetch: fetch)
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
            for shard in translation.manifest.shards {
                _ = try await verifyShard(
                    shard, base: base.access, layer: translation.access, isArabic: false, fetch: fetch)
            }
        }

        try Task.checkCancellation()
        let access = try await check(base.access.manifestSHA256, selection.translation?.access.manifestSHA256)
        try Task.checkCancellation()
        let latest = try read(collection)
        guard let access, let edition = confirmed(selection, access: access, current: latest?.active) else {
            throw Failure.denied
        }
        let oldPack = locale.flatMap { latest?.active?.translations[$0]?.access.manifestSHA256 }
        let replacedPack = oldPack != nil && selection.translation?.access.manifestSHA256 != oldPack
        let replacedArabic = latest?.active?.arabic.access.manifestSHA256 != edition.arabic.access.manifestSHA256
        let previous = replacedArabic || replacedPack ? latest?.active ?? latest?.previous : latest?.previous
        try write(Releases(active: edition, previous: previous), collection: collection)
        try? pruneObjects(removing: [])
    }

    /// Keep valid Arabic if the service explicitly denies only the selected translation.
    /// Network errors leave the saved receipt available until its own deadline.
    func reauthorize(
        collection: String, locale: String?, expectedArabic: String? = nil, check: Check
    ) async throws -> LayeredSelection? {
        guard let pinned = try read(collection)?.active,
            expectedArabic.map({ $0 == pinned.arabic.access.manifestSHA256 }) != false
        else { return nil }

        let base = pinned.arabic
        let translation = locale.flatMap { pinned.translations[$0] }
        let access = try await check(base.access.manifestSHA256, translation?.access.manifestSHA256)
        try Task.checkCancellation()
        guard let current = try read(collection) else { return nil }
        let checkedAt = now()

        func renewed(_ edition: Edition?) -> Edition? {
            guard let edition, edition.arabic.access.manifestSHA256 == base.access.manifestSHA256
            else { return edition }
            guard let access, access.arabic.manifestSHA256 == base.access.manifestSHA256,
                access.arabic.allowsReading(at: checkedAt)
            else { return nil }
            var translations = edition.translations
            if let locale, let translation,
                translations[locale]?.access.manifestSHA256 == translation.access.manifestSHA256
            {
                translations[locale] = access.translation.flatMap { refreshed in
                    guard refreshed.manifestSHA256 == translation.access.manifestSHA256,
                        refreshed.allowsReading(at: checkedAt)
                    else { return nil }
                    return AuthorizedLayer(manifest: translation.manifest, access: refreshed)
                }
            }
            return Edition(
                arabic: AuthorizedLayer(manifest: edition.arabic.manifest, access: access.arabic),
                arabicContentSHA256: edition.arabicContentSHA256, translations: translations
            )
        }

        let active = renewed(current.active)
        let previous = renewed(current.previous)
        if active == nil && previous == nil {
            try FileManager.default.removeItem(at: recordURL(collection))
        } else {
            try write(Releases(active: active, previous: previous), collection: collection)
        }
        guard active?.arabic.access.manifestSHA256 == base.access.manifestSHA256 else { return nil }
        return active?.selection(locale: locale, now: checkedAt)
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
        guard try missingBytes(manifests) == 0,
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

    func retainedCollections() -> [(slug: String, name: String)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file in
            let slug = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "json", LayeredContent.isID(slug), let releases = try? read(slug),
                let available = [releases.active, releases.previous].compactMap({ $0 }).first(where: {
                    $0.arabic.access.allowsReading(at: now())
                })
            else { return nil }
            return (slug, available.arabic.manifest.collectionName)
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
        let removed = digests(releases.active).union(digests(releases.previous))
        try? pruneObjects(removing: removed)
    }

    private func digests(_ edition: Edition?) -> Set<String> {
        guard let edition else { return [] }
        let manifests = [edition.arabic.manifest] + edition.translations.values.map(\.manifest)
        let summaries = (edition.arabic.manifest.outline ?? []).indices.map {
            contentsName(digest: edition.arabicContentSHA256, index: $0)
        }
        return Set(
            summaries
                + manifests.flatMap { manifest in
                    manifest.shards.flatMap { [$0.index.sha256, $0.pack.sha256] }
                        + (manifest.outline?.map(\.object.sha256) ?? [])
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
    }

    func activeLocales(collection: String, arabicDigest: String) throws -> [String] {
        guard let edition = try read(collection)?.active, edition.arabic.access.manifestSHA256 == arabicDigest,
            edition.arabic.access.allowsReading(at: now())
        else { return [] }
        return edition.translations.values.filter { $0.access.allowsReading(at: now()) }.map(\.manifest.locale)
    }

    func savedAlias(_ anchor: ReadingPositionAnchor, arabic: LayeredAccess) -> LayeredPassageLocation? {
        guard let path = aliasURL(anchor, arabic: arabic),
            let saved = readAlias(at: path, arabic: arabic), saved.legacyAnchor == anchor
        else { return nil }
        return saved
    }

    func savedCanonicalAlias(_ id: String, arabic: LayeredAccess) -> LayeredPassageLocation? {
        guard let path = canonicalAliasURL(id, arabic: arabic),
            let saved = readAlias(at: path, arabic: arabic), saved.canonicalId == id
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
            access.arabic.allowsReading(at: now())
        else { return nil }
        var translations =
            current?.arabicContentSHA256 == selection.arabicContentSHA256
            ? current?.translations ?? [:] : [:]
        if let requested = selection.translation {
            guard let confirmed = access.translation, confirmed.manifestSHA256 == requested.access.manifestSHA256,
                confirmed.allowsReading(at: now())
            else { return nil }
            translations[requested.manifest.locale] = AuthorizedLayer(manifest: requested.manifest, access: confirmed)
        }
        return Edition(
            arabic: AuthorizedLayer(manifest: selection.arabic.manifest, access: access.arabic),
            arabicContentSHA256: selection.arabicContentSHA256, translations: translations
        )
    }

    private func verifyShard(
        _ shard: LayeredManifest.PassageShard, base: LayeredAccess, layer: LayeredAccess, isArabic: Bool, fetch: Fetch
    ) async throws -> [LayeredPassage] {
        let index = try await ensureObject(shard.index, base: base, layer: layer, fetch: fetch)
        let entries = try LayeredContent.index(index, shard: shard)
        let pack = try await ensureObject(shard.pack, base: base, layer: layer, fetch: fetch)
        return try entries.enumerated().map { position, entry in
            try LayeredContent.passage(
                pack, entry: entry, endOfPack: position == entries.count - 1, isArabic: isArabic)
        }
    }

    private func missingBytes(_ manifests: [LayeredManifest]) throws -> Int64 {
        var receipts = Set<LayeredArtifact>()
        for manifest in manifests {
            for shard in manifest.shards {
                receipts.insert(shard.index)
                receipts.insert(shard.pack)
            }
            receipts.formUnion(manifest.outline?.map(\.object) ?? [])
        }
        var total: Int64 = 0
        for receipt in receipts where try stored(receipt) == nil {
            total += Int64(receipt.byteSize)
        }
        return total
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

    private func stored(_ receipt: LayeredArtifact) throws -> Data? {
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
        try FileManager.default.createDirectory(at: objects, withIntermediateDirectories: true)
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
        return try JSONDecoder().decode(Releases.self, from: bytes)
    }

    private func write(_ releases: Releases, collection: String) throws {
        let bytes = try JSONEncoder().encode(releases)
        guard bytes.count <= 4 * 1024 * 1024 else { throw LayeredContentError.invalidManifest }
        try bytes.write(to: recordURL(collection), options: [.atomic, .completeFileProtection])
    }
}
