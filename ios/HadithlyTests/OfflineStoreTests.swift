import XCTest
import ClerkConvex
import ConvexMobile
@testable import Hadithly

/// O2 gate: fault-injection tests proving interruption or corruption never
/// replaces usable data. Every test drives the real OfflineStore against a
/// temporary directory with a fake transport and fake manifests.
@MainActor
final class OfflineStoreTests: XCTestCase {
    func testProtectedSavedOriginAndAccountBindingSurviveManifestCoding() async throws {
        let hash = String(repeating: "a", count: 64)
        let slug = "protected-fixture"
        let version = "od2:\(hash)"
        let origin = "https://content-dev.hadithly.app"
        let control = try XCTUnwrap(URL(string: "https://test.eu-west-1.convex.cloud"))
        let saved =
            "https://test.eu-west-1.convex.site/content/v2/saved?collectionSlug=\(slug)&contentVersion=od2%3A\(hash)"
        let license = Self.license.replacingOccurrences(
            of: "\"permitsRedistribution\":false", with: "\"permitsRedistribution\":true")
        let wire = """
            {"format":"hadithly-offline-manifest","schemaVersion":2,"kind":"base","collectionSlug":"\(slug)",
            "contentVersion":"\(version)","byteSize":500,"sha256":"\(hash)","minAppVersion":"0.1.0",
            "generatedAt":1700000000000,"offlineAccessUntil":1800000000000,"license":\(license),"compatiblePacks":[],
            "downloadUrl":"\(origin)/pack-\(hash).json","restrictedToAccount":true,"protectedAccountSubject":"owner",
            "index":{"byteSize":200,"sha256":"\(hash)","count":1,"downloadUrl":"\(origin)/index-\(hash).json"},
            "editions":[{"locale":"ar","edition":"fixture-ar","version":"v1","snapshotSHA256":"\(hash)","count":1}],
            "locales":[{"locale":"ar","version":"v1","count":1}],
            "savedReferences":{"sha256":"\(hash)","byteSize":42,"downloadUrl":"\(saved)"}}
            """
        let manifest = try JSONDecoder().decode(OfflineManifest.self, from: Data(wire.utf8))
        let restored = try JSONDecoder().decode(OfflineManifest.self, from: JSONEncoder().encode(manifest))
        XCTAssertEqual(restored.protectedAccountSubject, "owner")
        XCTAssertTrue(ProtectedContentOrigin.permitsSaved(saved, deployment: control, slug: slug, version: version))
        XCTAssertFalse(
            ProtectedContentOrigin.permitsSaved(saved + "&extra=1", deployment: control, slug: slug, version: version))
        XCTAssertFalse(
            ProtectedContentOrigin.permitsSaved(
                saved.replacingOccurrences(of: "test.", with: "other."),
                deployment: control, slug: slug, version: version))
        XCTAssertTrue(ProtectedContentOrigin.permitsObject(manifest.downloadUrl ?? "", kind: "pack", digest: hash))
        XCTAssertFalse(
            ProtectedContentOrigin.permitsObject("https://other.invalid/pack-\(hash).json", kind: "pack", digest: hash))
        var subject: String? = "owner"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let differentVersion = "od2:" + String(repeating: "b", count: 64)
        let record = OfflineCollectionRecord(
            activeBase: differentVersion, activeBaseGeneratedAt: nil, activePacks: [:],
            stagedBase: nil, stagedPacks: [:],
            download: OfflineDownloadRecord(
                kind: "base", contentVersion: version, locale: nil, state: .paused, reason: nil,
                updatedAt: 1, protectedAccountSubject: "owner"))
        var registry = OfflineRegistry.empty()
        registry.collections[slug] = record
        let wrongDirectory = root.appendingPathComponent(slug).appendingPathComponent("base")
            .appendingPathComponent(OfflineModels.directoryName(for: differentVersion))
        try FileManager.default.createDirectory(at: wrongDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(registry).write(to: root.appendingPathComponent("registry.json"))
        try JSONEncoder().encode(restored).write(to: wrongDirectory.appendingPathComponent("manifest.json"))
        let item = PublishedContentCollection(
            collectionSlug: slug, collectionName: "Protected", contentVersion: version,
            passageCount: 1, byteSize: 500, offlineAccessUntil: 4_000_000_000_000,
            locales: [], protectedAccountSubject: "owner")
        let provider = PublishedContentProvider(
            catalog: { _ in PublishedContentCatalog(items: [item], next: nil) }, manifest: { _ in nil },
            installedAccess: { _, _ in AsyncThrowingStream { $0.finish() } }, accountSubject: { subject }
        )
        let store = OfflineStore(rootURL: root, publishedContentProvider: provider)
        XCTAssertNil(store.installedCuratedManifest(for: slug))
        await store.refreshContentCatalog()
        XCTAssertTrue(store.allowsPublishedAccount(restored))
        XCTAssertEqual(store.curatedCollections.map(\.slug), [slug])
        subject = nil
        store.publishedAccountChanged()
        XCTAssertFalse(store.allowsPublishedAccount(restored))
        XCTAssertTrue(store.curatedCollections.isEmpty)
        store.retry(slug: slug)
        XCTAssertEqual(store.registry.record(for: slug).download?.state, .paused)
        XCTAssertEqual(
            store.enqueue(slug: slug, kind: "base", locale: nil),
            .blocked(reason: "No offline file is published for this collection yet."))
        subject = "other"
        await store.refreshContentCatalog()
        XCTAssertFalse(store.allowsPublishedAccount(restored))
        XCTAssertTrue(store.curatedCollections.isEmpty)
    }

    func testNewProtectedCatalogRefreshSupersedesPreviousAccountRequest() async throws {
        @MainActor final class TestAccount {
            var subject = "first-owner"
            var calls = 0
        }
        let account = TestAccount()
        let (firstStarted, notifyFirst) = AsyncStream<Void>.makeStream()
        let (allowFirst, finishFirst) = AsyncStream<Void>.makeStream()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = PublishedContentProvider(
            catalog: { _ in
                let (owner, isFirst) = await MainActor.run {
                    account.calls += 1
                    return (account.subject, account.calls == 1)
                }
                if isFirst {
                    notifyFirst.yield(())
                    for await _ in allowFirst { break }
                }
                let item = PublishedContentCollection(
                    collectionSlug: owner, collectionName: owner,
                    contentVersion: "od2:" + String(repeating: "a", count: 64), passageCount: 1,
                    byteSize: 500, offlineAccessUntil: 4_000_000_000_000, locales: [], protectedAccountSubject: owner)
                return PublishedContentCatalog(items: [item], next: nil)
            },
            manifest: { _ in nil }, installedAccess: { _, _ in AsyncThrowingStream { $0.finish() } },
            accountSubject: { account.subject }
        )
        let store = OfflineStore(rootURL: root, publishedContentProvider: provider)
        let previous = Task { await store.refreshContentCatalog() }
        for await _ in firstStarted { break }
        account.subject = "second-owner"
        store.publishedAccountChanged()
        await store.refreshContentCatalog()
        XCTAssertEqual(store.curatedCollections.map(\.slug), [account.subject])
        finishFirst.yield(())
        finishFirst.finish()
        await previous.value
        XCTAssertEqual(store.curatedCollections.map(\.slug), [account.subject])
    }

    func testSharedOverlayReplacementAndWithdrawalSurviveReopen() async throws {
        let slug = "synthetic-overlay"
        let id = "abcdef12-3456-7890-abcd-1234567890ab"
        let arabic = "نص تجريبي"
        let digest = String(repeating: "d", count: 64)
        let base = "od2:\(digest)"
        let deadline = Int(Date.now.timeIntervalSince1970 * 1_000) + 180_000
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent(slug).appendingPathComponent("base")
            .appendingPathComponent(OfflineModels.directoryName(for: base))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var registry = OfflineRegistry.empty()
        registry.collections[slug] = OfflineCollectionRecord(
            activeBase: base, activeBaseGeneratedAt: 1, activePacks: [:],
            stagedBase: nil, stagedPacks: [:], download: nil)
        try JSONEncoder().encode(registry).write(to: root.appendingPathComponent("registry.json"))
        let license = Self.license.replacingOccurrences(
            of: "\"permitsRedistribution\":false", with: "\"permitsRedistribution\":true")
        let manifestJSON = """
            {"format":"hadithly-offline-manifest","schemaVersion":2,"kind":"base","collectionSlug":"\(slug)",
            "contentVersion":"\(base)","byteSize":100,"sha256":"\(digest)","minAppVersion":"0.1.0",
            "generatedAt":1,"offlineAccessUntil":\(deadline),"license":\(license),"compatiblePacks":[],
            "downloadUrl":"https://example.invalid/pack-\(digest).json",
            "index":{"byteSize":30,"sha256":"\(digest)","count":1,
                "downloadUrl":"https://example.invalid/index-\(digest).json"},
            "locales":[{"locale":"ar","version":"v1","count":1}],
            "editions":[{"locale":"ar","edition":"ar","version":"v1","snapshotSHA256":"\(digest)","count":1}],
            "chunks":[{"number":"1","canonicalId":"\(id)","byteSize":30,"sha256":"\(digest)",
                "downloadUrl":"https://example.invalid/chunk-\(digest).json",
                "packRecord":{"offset":1,"byteSize":30,"sha256":"\(digest)"}}]}
            """
        try Data(manifestJSON.utf8).write(to: directory.appendingPathComponent("manifest.json"))

        let original = ReaderHadith(
            _id: id, provider: "local_dump", canonicalId: id, providerHadithId: "1", collectionSlug: slug,
            volumeId: nil, chapterId: nil, arabicText: arabic, englishText: nil, narrator: nil,
            referenceDisplay: "Fixture 1", collectionName: "Fixture", chapterName: nil,
            authenticity: .init(
                kind: "unverified", normalizedGrade: nil, claimScope: "none", sourceLabel: "Fixture",
                sourceName: "Fixture", sourceUrl: "https://example.invalid", verificationMethod: "unavailable"))
        func ready(_ revision: String, kind: String, content: String) -> OfflineTranslationOverlayResponse {
            let originalHash = OfflineDumpValidation.sha256Hex(Data(arabic.utf8))
            let json = """
                {"schemaVersion":1,"collectionSlug":"\(slug)","contentVersion":"\(base)","locale":"ru",
                "offlineAccessUntil":\(deadline - 60_000),"translations":[{"canonicalId":"\(id)",
                "revisionId":"\(revision)","originalRevision":"\(originalHash)","kind":"\(kind)",
                "content":"\(content)"}]}
                """
            return .init(state: .ready, version: OfflineDumpValidation.sha256Hex(Data(json.utf8)), payload: json)
        }
        @MainActor final class OverlayResponses {
            var queue: [OfflineTranslationOverlayResponse] = []
            var knownVersions: [String?] = []

            func next(_ known: String?) throws -> OfflineTranslationOverlayResponse {
                knownVersions.append(known)
                guard !queue.isEmpty else { throw URLError(.notConnectedToInternet) }
                return queue.removeFirst()
            }
        }
        let fixture = OverlayResponses()
        let initial = ready("first", kind: "gemini_ai", content: "Первый текст.")
        let corrected = ready("second", kind: "community", content: "Исправленный текст.")
        let provider = PublishedContentProvider(
            catalog: { _ in PublishedContentCatalog(items: [], next: nil) }, manifest: { _ in nil },
            installedAccess: { _, _ in AsyncThrowingStream { $0.finish() } },
            translationOverlay: { _, _, _, known in try await fixture.next(known) })
        func open() -> OfflineStore { OfflineStore(rootURL: root, publishedContentProvider: provider) }
        func current(_ store: OfflineStore) throws -> CuratedTranslationState.Shared? {
            let manifest = try XCTUnwrap(store.installedCuratedManifest(for: slug))
            return store.installedSharedTranslations(manifest: manifest, locale: "ru", hadiths: [original])[id]?
                .translation
        }

        let store = open()
        fixture.queue = [initial, .init(state: .unchanged, version: nil, payload: nil)]
        let installed = try await store.syncTranslationOverlay(slug: slug, locale: "ru")
        XCTAssertEqual(installed, .ready)
        XCTAssertEqual(try current(open())?.revisionId, "first")
        let unchanged = try await store.syncTranslationOverlay(slug: slug, locale: "ru")
        XCTAssertEqual(unchanged, .unchanged)
        do {
            _ = try await store.syncTranslationOverlay(slug: slug, locale: "ru")
            XCTFail("Expected transport failure")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .notConnectedToInternet)
        }
        XCTAssertEqual(try current(open())?.revisionId, "first")

        fixture.queue = [.init(state: .changed, version: nil, payload: nil)]
        do {
            _ = try await store.syncTranslationOverlay(slug: slug, locale: "ru")
            XCTFail("Expected replacement fetch failure")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .notConnectedToInternet)
        }
        XCTAssertNil(try current(open()))
        fixture.queue = [
            initial, .init(state: .changed, version: nil, payload: nil), corrected,
            .init(state: .absent, version: nil, payload: nil),
        ]
        _ = try await store.syncTranslationOverlay(slug: slug, locale: "ru")
        let replaced = try await store.syncTranslationOverlay(slug: slug, locale: "ru")
        XCTAssertEqual(replaced, .ready)
        XCTAssertEqual(try current(open())?.revisionId, "second")
        XCTAssertEqual(try current(open())?.content, "Исправленный текст.")
        XCTAssertEqual(try current(open())?.kind, "community")
        let withdrawn = try await open().syncTranslationOverlay(slug: slug, locale: "ru")
        XCTAssertEqual(withdrawn, .absent)
        XCTAssertNil(try current(open()))
        XCTAssertEqual(
            fixture.knownVersions,
            [nil, initial.version, initial.version, initial.version, nil, nil, initial.version, nil, corrected.version])
    }

    private static let license = """
        {"sourceKey":"sunnah_now","sourceName":"Sunnah.now","sourceUrl":"https://sunnah.now", \
        "terms":{"kind":"verified","licenseName":"Sunnah.now early-access data grant", \
        "licenseUrl":"https://github.com/sunnah-now/database","permitsDisplay":true, \
        "permitsRedistribution":false,"permitsOfflineDistribution":true,"verifiedAt":1700000000000}}
        """

    private static func hadith(_ id: String, arabic: String) -> String {
        """
        {"canonicalId":"sunnah_now:bukhari:\(id)","provider":"sunnah_now","collectionSlug":"bukhari", \
        "providerHadithId":"\(id)","volumeId":"2","arabicText":"\(arabic)", \
        "referenceDisplay":"Sahih al-Bukhari · Hadith \(id)","collectionName":"Sahih al-Bukhari", \
        "authenticity":{"kind":"collection_scope","normalizedGrade":"sahih","claimScope":"collection", \
        "sourceLabel":"Documented Sahih collection","sourceName":"Sunnah.now", \
        "sourceUrl":"https://sunnah.now","verificationMethod":"manual_collection_mapping"}}
        """
    }

    private static func baseDump(versionHex: String, ids: [String], generatedAt: Int = 1_700_000_000_000) -> Data {
        let rows = ids.map { hadith($0, arabic: "نص \($0) · \(versionHex.prefix(4))") }.joined(separator: ",")
        return Data(
            """
            {"format":"hadithly-base-dump","schemaVersion":1,"collectionSlug":"bukhari", \
            "collectionName":"Sahih al-Bukhari","contentVersion":"od1:\(versionHex)", \
            "generatedAt":\(generatedAt),"license":\(license),"hadiths":[\(rows)]}
            """.utf8
        )
    }

    private static func manifest(
        versionHex: String, bytes: Data, generatedAt: Int = 1_700_000_000_000,
        minAppVersion: String = "0.1.0", slug: String = "bukhari",
        downloadURL: String? = nil
    ) -> OfflineManifest {
        let json = """
            {"format":"hadithly-offline-manifest","schemaVersion":1,"kind":"base","collectionSlug":"\(slug)", \
            "contentVersion":"od1:\(versionHex)","byteSize":\(bytes.count), \
            "sha256":"\(OfflineDumpValidation.sha256Hex(bytes))","minAppVersion":"\(minAppVersion)", \
            "generatedAt":\(generatedAt),"license":\(license),"compatiblePacks":[], \
            "downloadUrl":"\(downloadURL ?? "https://example.invalid/\(slug).json")"}
            """
        return try! JSONDecoder().decode(OfflineManifest.self, from: Data(json.utf8))
    }

    private static func baseDump(
        slug: String, versionHex: String, ids: [String], generatedAt: Int = 1_700_000_000_000
    ) -> Data {
        let rows = ids.map { hadith($0, arabic: "نص \($0) · \(versionHex.prefix(4))") }.joined(separator: ",")
        let name = slug == "bukhari" ? "Sahih al-Bukhari" : slug
        let fixed = rows.replacingOccurrences(of: "Sahih al-Bukhari", with: name)
            .replacingOccurrences(of: "\"bukhari\"", with: "\"\(slug)\"")
            .replacingOccurrences(of: "sunnah_now:bukhari:", with: "sunnah_now:\(slug):")
        return Data(
            """
            {"format":"hadithly-base-dump","schemaVersion":1,"collectionSlug":"\(slug)", \
            "collectionName":"\(name)","contentVersion":"od1:\(versionHex)", \
            "generatedAt":\(generatedAt),"license":\(license),"hadiths":[\(fixed)]}
            """.utf8
        )
    }

    private final class FakeTransport: OfflineDownloadTransport, @unchecked Sendable {
        var handler: (URL) -> Data = { _ in Data() }
        var suspended = false
        func download(
            from url: URL,
            to file: URL,
            byteSize: Int64,
            progress: @Sendable @escaping (Double) -> Void
        ) async throws {
            if suspended {
                try await Task.sleep(for: .milliseconds(5_000))
            }
            progress(1)
            try handler(url).write(to: file, options: .atomic)
        }
    }

    private final class FakeManifests: @unchecked Sendable {
        var bases: [OfflineManifest]
        var packs: [OfflineManifest] = []
        init(bases: [OfflineManifest]) { self.bases = bases }
    }

    private func makeStore(
        transport: FakeTransport = FakeTransport(),
        manifests: FakeManifests,
        anchors: Set<String> = []
    ) -> (OfflineStore, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("offline-test-\(UUID().uuidString)", isDirectory: true)
        let store = OfflineStore(
            rootURL: root,
            transport: transport,
            appVersion: "0.1.0",
            manifestProvider: { _ in OfflineManifestsResponse(bases: manifests.bases, packs: manifests.packs) }
        )
        store.setAnchorProvider(for: "bukhari") { anchors }
        store.noteManifests(bases: manifests.bases, packs: manifests.packs)
        return (store, root)
    }

    func testOfflineBytesExcludesFolderEntriesAndMetadataButKeepsSmallPayloads() async throws {
        let (store, root) = makeStore(manifests: FakeManifests(bases: []))
        defer { try? FileManager.default.removeItem(at: root) }
        let version = root.appendingPathComponent("bukhari/base/v1", isDirectory: true)
        try FileManager.default.createDirectory(at: version, withIntermediateDirectories: true)
        try Data("[]".utf8).write(to: root.appendingPathComponent("published-catalog.json"))
        let layered = root.appendingPathComponent("layered/test-origin", isDirectory: true)
        try FileManager.default.createDirectory(at: layered, withIntermediateDirectories: true)
        try Data("[]".utf8).write(to: layered.appendingPathComponent("catalog"))
        try Data("{}".utf8).write(to: version.appendingPathComponent("published-manifest.json"))
        try Data(count: 7).write(to: version.appendingPathComponent("partial.tmp"))
        XCTAssertEqual(store.offlineBytes(), 0)
        try Data(count: 4).write(to: version.appendingPathComponent("pack"))
        XCTAssertEqual(store.offlineBytes(), 4)
        try Data(count: 2048).write(to: version.appendingPathComponent("translation"))
        XCTAssertEqual(store.offlineBytes(), 2052)
        let usage = await store.storageUsage()
        XCTAssertEqual(usage.downloads, 2052)
        try FileManager.default.removeItem(at: version.appendingPathComponent("pack"))
        let afterDeletion = await store.storageUsage()
        XCTAssertEqual(afterDeletion.downloads, 2048)
    }

    private func waitUntil(
        _ condition: @autoclosure () -> Bool, timeout: TimeInterval = 5
    ) async {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !condition(), Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    func testLoopbackPackDownloadResumesAfterTruncatedResponse() async throws {
        let origin = try XCTUnwrap(URL(string: "http://127.0.0.1:8763"))
        func get(_ path: String) async throws -> Data {
            let request = URLRequest(url: origin.appendingPathComponent(path), timeoutInterval: 2)
            let (data, response) = try await URLSession.shared.data(for: request)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
            return data
        }
        guard let original = try? await get("manifest/old") else { throw XCTSkip("Requires the loopback pack fixture") }
        let old = try JSONDecoder().decode(OfflineManifest.self, from: original)
        let next = try JSONDecoder().decode(OfflineManifest.self, from: await get("manifest/new"))
        let slug = old.collectionSlug
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let manifests = FakeManifests(bases: [old])
        func reopen() -> OfflineStore {
            let store = OfflineStore(
                rootURL: root,
                manifestProvider: { _ in OfflineManifestsResponse(bases: manifests.bases, packs: []) }
            )
            store.noteManifests(bases: manifests.bases)
            return store
        }
        let store = reopen()
        _ = store.enqueue(slug: slug, kind: "base", locale: nil)
        await waitUntil(store.registry.record(for: slug).activeBase == old.contentVersion)
        XCTAssertEqual(store.registry.record(for: slug).activeBase, old.contentVersion)

        manifests.bases = [next]
        store.noteManifests(bases: [next])
        _ = try await get("mode/drop")
        _ = store.enqueue(slug: slug, kind: "base", locale: nil)
        await waitUntil(store.registry.record(for: slug).download?.state == .failed, timeout: 15)
        let record = store.registry.record(for: slug)
        XCTAssertEqual(record.download?.state, .failed)
        XCTAssertEqual(record.activeBase, old.contentVersion)
        XCTAssertEqual(store.loadActiveDump(slug: slug)?.contentVersion, old.contentVersion)
        let directory = root.appendingPathComponent(slug).appendingPathComponent("base")
            .appendingPathComponent(OfflineModels.directoryName(for: next.contentVersion))
        let partial = directory.appendingPathComponent("download.tmp")
        let retained = (try? partial.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        XCTAssertEqual(retained, 14_295_690, "Truncated transfer must keep the received bytes")

        _ = try await get("mode/upper-range")
        let restarted = reopen()
        restarted.retry(slug: slug)
        await waitUntil(restarted.registry.record(for: slug).activeBase == next.contentVersion, timeout: 45)
        XCTAssertEqual(restarted.registry.record(for: slug).activeBase, next.contentVersion)
        XCTAssertEqual(restarted.registry.record(for: slug).previousBase, old.contentVersion)
        let bytes = try Data(contentsOf: directory.appendingPathComponent("dump.json"), options: .mappedIfSafe)
        XCTAssertEqual(OfflineDumpValidation.sha256Hex(bytes), next.sha256)

        let replacement = try JSONDecoder().decode(OfflineManifest.self, from: await get("manifest/next"))
        manifests.bases = [replacement]
        restarted.noteManifests(bases: [replacement])
        let staged = directory.deletingLastPathComponent()
            .appendingPathComponent(OfflineModels.directoryName(for: replacement.contentVersion))
            .appendingPathComponent("download.tmp")
        func partialSize() -> Int {
            (try? FileManager.default.attributesOfItem(atPath: staged.path)[.size] as? Int) ?? 0
        }
        _ = try await get("mode/drop")
        _ = restarted.enqueue(slug: slug, kind: "base", locale: nil)
        await waitUntil(restarted.registry.record(for: slug).download?.state == .failed, timeout: 15)
        XCTAssertEqual(partialSize(), 14_295_690)
        for mode in ["bad-range", "drop", "changed", "drop", "weak", "drop"] {
            _ = try await get("mode/\(mode)")
            restarted.retry(slug: slug)
            await waitUntil(restarted.registry.record(for: slug).download?.state == .failed, timeout: 15)
            XCTAssertEqual(partialSize(), mode == "drop" ? 14_295_690 : 0)
            XCTAssertEqual(restarted.registry.record(for: slug).activeBase, next.contentVersion)
        }
        let handle = try FileHandle(forWritingTo: staged)
        try handle.write(contentsOf: Data([0]))
        try handle.close()
        _ = try await get("mode/normal")
        restarted.retry(slug: slug)
        await waitUntil(restarted.registry.record(for: slug).download?.state == .failed, timeout: 30)
        XCTAssertEqual(partialSize(), 0, "A failed digest must discard the corrupted staging file")
        XCTAssertEqual(restarted.loadActiveDump(slug: slug)?.contentVersion, next.contentVersion)

        _ = try await get("mode/slow")
        restarted.retry(slug: slug)
        await waitUntil(partialSize() >= 128 * 1024)
        restarted.pause(slug: slug)
        XCTAssertEqual(restarted.registry.record(for: slug).download?.state, .paused)
        XCTAssertGreaterThan(partialSize(), 0)
        restarted.cancel(slug: slug)
        XCTAssertNil(restarted.registry.record(for: slug).download)
        await waitUntil(partialSize() == 0)
        XCTAssertEqual(partialSize(), 0)

        _ = try await get("mode/drop")
        _ = restarted.enqueue(slug: slug, kind: "base", locale: nil)
        await waitUntil(restarted.registry.record(for: slug).download?.state == .failed, timeout: 15)
        XCTAssertEqual(partialSize(), 14_295_690)
        _ = try await get("mode/ignore")
        restarted.retry(slug: slug)
        await waitUntil(restarted.registry.record(for: slug).activeBase == replacement.contentVersion, timeout: 45)
        XCTAssertEqual(restarted.loadActiveDump(slug: slug)?.contentVersion, replacement.contentVersion)
        XCTAssertEqual(restarted.registry.record(for: slug).previousBase, next.contentVersion)
    }

    func testManifestRejectsAnOversizedByteCount() throws {
        let versionHex = String(repeating: "a", count: 64)
        let bytes = Self.baseDump(versionHex: versionHex, ids: ["1"])
        let manifest = Self.manifest(versionHex: versionHex, bytes: bytes)
        let encoded = try JSONEncoder().encode(manifest)
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        fields["byteSize"] = 1e100
        let invalid = try JSONDecoder().decode(
            OfflineManifest.self, from: JSONSerialization.data(withJSONObject: fields))
        XCTAssertThrowsError(try invalid.assertValid(for: bytes))
        let (store, _) = makeStore(manifests: FakeManifests(bases: [invalid]))
        XCTAssertEqual(store.storageError(for: invalid), "The download size is invalid.")
        fields["byteSize"] = 1e15
        let tooLarge = try JSONDecoder().decode(
            OfflineManifest.self, from: JSONSerialization.data(withJSONObject: fields))
        XCTAssertTrue(store.storageError(for: tooLarge)?.hasPrefix("Not enough storage:") == true)
        XCTAssertNil(store.storageError(for: tooLarge, retainedBytes: 999_999_999_999_000))
    }

    func testPackRetryAfterProcessStop() async throws {
        let origin = try XCTUnwrap(URL(string: "http://127.0.0.1:8763"))
        func get(_ path: String) async throws -> Data {
            let request = URLRequest(url: origin.appendingPathComponent(path), timeoutInterval: 2)
            return try await URLSession.shared.data(for: request).0
        }
        guard let phaseData = try? await get("restart-phase"),
            let phase = String(data: phaseData, encoding: .utf8), ["start", "resume"].contains(phase)
        else { throw XCTSkip("Requires the two-phase process restart fixture") }
        let manifest = try JSONDecoder().decode(OfflineManifest.self, from: await get("manifest/new"))
        let slug = manifest.collectionSlug
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("had63-process-restart")
        let store = OfflineStore(
            rootURL: root,
            manifestProvider: { _ in OfflineManifestsResponse(bases: [manifest], packs: []) }
        )
        store.noteManifests(bases: [manifest])
        if phase == "start" {
            XCTAssertEqual(store.enqueue(slug: slug, kind: "base", locale: nil), .started)
            let key = OfflineStore.progressKey(slug: slug, kind: "base", locale: nil)
            await waitUntil((store.progress[key] ?? 0) >= 0.02)
            XCTAssertEqual(store.registry.record(for: slug).download?.state, .downloading)
            _ = try await get("restart-marker/ios-\(ProcessInfo.processInfo.processIdentifier)")
            try await Task.sleep(for: .seconds(30))
            XCTFail("Terminate the app after the fixture receives its restart marker")
        } else {
            defer { try? FileManager.default.removeItem(at: root) }
            XCTAssertEqual(store.registry.record(for: slug).download?.state, .paused)
            store.retry(slug: slug)
            await waitUntil(store.registry.record(for: slug).activeBase == manifest.contentVersion, timeout: 30)
            XCTAssertEqual(store.loadActiveDump(slug: slug)?.contentVersion, manifest.contentVersion)
            _ = try await get("restart-marker/ios-resumed-\(ProcessInfo.processInfo.processIdentifier)")
        }
    }

    func testPublishedRetryReloadsAuthorizedManifestAfterReopeningStore() async throws {
        let url = try XCTUnwrap(URL(string: "http://127.0.0.1:8763/manifest/published"))
        let request = URLRequest(url: url, timeoutInterval: 2)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { throw XCTSkip("Requires the loopback published pack fixture") }
        let manifest = try JSONDecoder().decode(OfflineManifest.self, from: data)
        let slug = manifest.collectionSlug
        let collection = PublishedContentCollection(
            collectionSlug: slug, collectionName: manifest.collectionName ?? slug,
            contentVersion: manifest.contentVersion, passageCount: manifest.index?.count ?? 0,
            byteSize: manifest.byteSize, offlineAccessUntil: try XCTUnwrap(manifest.offlineAccessUntil),
            locales: manifest.locales ?? []
        )
        let provider = PublishedContentProvider(
            catalog: { _ in PublishedContentCatalog(items: [collection], next: nil) },
            manifest: { _ in manifest },
            installedAccess: { _, _ in AsyncThrowingStream { $0.finish() } }
        )
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        func reopen() -> OfflineStore {
            OfflineStore(rootURL: root, publishedContentProvider: provider)
        }
        let store = reopen()
        await store.refreshContentCatalog()
        await store.refreshPublishedManifest(slug)
        XCTAssertEqual(store.enqueue(slug: slug, kind: "base", locale: nil), .started)
        store.pause(slug: slug)
        let restarted = reopen()
        XCTAssertNil(restarted.baseManifest(for: slug))
        XCTAssertEqual(restarted.registry.record(for: slug).download?.state, .paused)
        restarted.retry(slug: slug)
        await waitUntil(restarted.registry.record(for: slug).activeBase == manifest.contentVersion, timeout: 20)
        XCTAssertEqual(restarted.registry.record(for: slug).activeBase, manifest.contentVersion)
    }

    // MARK: - Happy path

    func testDownloadVerifiesAndActivates() async {
        let bytes = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1", "2"])
        let manifest = Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: bytes)
        let transport = FakeTransport()
        transport.handler = { _ in bytes }
        let server = FakeManifests(bases: [manifest])
        let (store, _) = makeStore(transport: transport, manifests: server)

        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)
        XCTAssertEqual(
            store.registry.record(for: "bukhari").activeBase,
            "od1:\(String(repeating: "a", count: 64))"
        )
        XCTAssertNotNil(store.loadActiveDump(slug: "bukhari"))
        if case .active(let version, false, _) = store.status(for: "bukhari", translationLocale: nil) {
            XCTAssertEqual(version, "od1:\(String(repeating: "a", count: 64))")
        } else {
            XCTFail("expected active status")
        }
        // Idempotent re-enqueue of the same version is a no-op.
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .alreadyActive)
    }

    // MARK: - Corruption never replaces usable data

    func testInstalledVersionOnePackCannotBypassRevocationIdentity() async throws {
        let baseVersion = String(repeating: "a", count: 64)
        let packVersion = String(repeating: "d", count: 64)
        let bytes = Self.baseDump(versionHex: baseVersion, ids: ["1"])
        let base = Self.manifest(versionHex: baseVersion, bytes: bytes)
        let transport = FakeTransport()
        transport.handler = { _ in bytes }
        let server = FakeManifests(bases: [base])
        let (store, root) = makeStore(transport: transport, manifests: server)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)
        let packBytes = Data("""
            {"format":"hadithly-translation-pack","schemaVersion":1,"collectionSlug":"bukhari","language":"ur",
            "baseContentVersion":"od1:\(baseVersion)","contentVersion":"od1:\(packVersion)","generatedAt":1700000100000,
            "license":\(Self.license),"entries":[{"canonicalId":"sunnah_now:bukhari:1","language":"ur","content":"Unvalidated legacy community text","source":"community","sourceLabel":"Community"}]}
            """.utf8)
        let manifestBytes = Data("""
            {"format":"hadithly-offline-manifest","schemaVersion":1,"kind":"pack","collectionSlug":"bukhari","locale":"ur",
            "contentVersion":"od1:\(packVersion)","baseContentVersion":"od1:\(baseVersion)","byteSize":\(packBytes.count),
            "sha256":"\(OfflineDumpValidation.sha256Hex(packBytes))","minAppVersion":"0.1.0","generatedAt":1700000100000,
            "license":\(Self.license),"compatiblePacks":[],"downloadUrl":"https://example.invalid/pack.json"}
            """.utf8)
        let pack = try JSONDecoder().decode(OfflineManifest.self, from: manifestBytes)
        transport.handler = { _ in packBytes }
        store.noteManifests(bases: [base], packs: [pack])
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "pack", locale: "ur"), .started)
        await waitUntil(store.registry.record(for: "bukhari").activePacks["ur"] != nil)
        XCTAssertNotNil(store.loadActivePack(slug: "bukhari", locale: "ur"))
        XCTAssertNil(store.translation(for: "sunnah_now:bukhari:1", slug: "bukhari", locale: "ur"))
        let reader = try XCTUnwrap(store.offlineHadith(canonicalId: "sunnah_now:bukhari:1", slug: "bukhari", locale: "ur"))
        XCTAssertFalse(reader.arabicText.isEmpty)
        XCTAssertNotEqual(reader.englishText, "Unvalidated legacy community text")
    }

    func testCorruptUpdateKeepsPreviousVersionActive() async {
        let v1 = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1", "2"])
        let m1 = Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: v1)
        let transport = FakeTransport()
        transport.handler = { _ in v1 }
        let server = FakeManifests(bases: [m1])
        let (store, _) = makeStore(
            transport: transport, manifests: server,
            anchors: ["sunnah_now:bukhari:1", "sunnah_now:bukhari:2"]
        )
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)

        // v2 arrives with one flipped byte: same size, wrong hash.
        var v2 = Self.baseDump(versionHex: String(repeating: "b", count: 64), ids: ["1", "2"])
        v2[v2.count - 20] ^= 0xFF
        let m2 = Self.manifest(
            versionHex: String(repeating: "b", count: 64),
            bytes: Self.baseDump(versionHex: String(repeating: "b", count: 64), ids: ["1", "2"]),
            generatedAt: 1_700_000_100_000
        )
        transport.handler = { _ in v2 }
        server.bases = [m2]
        store.noteManifests(bases: [m2])
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").download?.state == .failed)
        if case .failed(let reason) = store.status(for: "bukhari", translationLocale: nil) {
            XCTAssertTrue(reason.contains("checksum"), reason)
        } else {
            XCTFail("expected failed status")
        }
        // Previous version is still active and still reads.
        XCTAssertEqual(
            store.registry.record(for: "bukhari").activeBase,
            "od1:\(String(repeating: "a", count: 64))"
        )
        XCTAssertEqual(store.loadActiveDump(slug: "bukhari")?.hadiths.count, 2)
    }

    func testDownloadAndUpdateAllowSavedAnchorsOutsideInstalledCoverage() async {
        let v1 = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1"])
        let m1 = Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: v1)
        let transport = FakeTransport()
        transport.handler = { _ in v1 }
        let server = FakeManifests(bases: [m1])
        let (store, _) = makeStore(
            transport: transport, manifests: server,
            anchors: ["sunnah_now:bukhari:1", "sunnah_now:bukhari:5"]
        )
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase == m1.contentVersion)
        XCTAssertEqual(store.registry.record(for: "bukhari").activeBase, m1.contentVersion)

        let v2 = Self.baseDump(versionHex: String(repeating: "b", count: 64), ids: ["1", "2"])
        let m2 = Self.manifest(
            versionHex: String(repeating: "b", count: 64), bytes: v2, generatedAt: 1_700_000_100_000
        )
        transport.handler = { _ in v2 }
        server.bases = [m2]
        store.noteManifests(bases: [m2])
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase == m2.contentVersion)
        XCTAssertEqual(store.registry.record(for: "bukhari").activeBase, m2.contentVersion)
        XCTAssertEqual(store.loadActiveDump(slug: "bukhari")?.hadiths.count, 2)

        XCTAssertTrue(store.rollback(slug: "bukhari", to: m1.contentVersion))
        XCTAssertEqual(store.registry.record(for: "bukhari").activeBase, m1.contentVersion)
        XCTAssertEqual(store.loadActiveDump(slug: "bukhari")?.hadiths.map(\.providerHadithId), ["1"])
    }

    func testColdOfflinePageRecoversVerifiedPreviousBase() async throws {
        let v1 = String(repeating: "a", count: 64)
        let v2 = String(repeating: "b", count: 64)
        let newerTime = 1_700_000_100_000
        let first = Self.baseDump(versionHex: v1, ids: ["1"])
        let updated = Self.baseDump(versionHex: v2, ids: ["1"], generatedAt: newerTime)
        let m1 = Self.manifest(versionHex: v1, bytes: first)
        let m2 = Self.manifest(versionHex: v2, bytes: updated, generatedAt: newerTime)
        let transport = FakeTransport()
        transport.handler = { _ in first }
        let server = FakeManifests(bases: [m1])
        let (store, root) = makeStore(transport: transport, manifests: server)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase == m1.contentVersion)
        transport.handler = { _ in updated }
        server.bases = [m2]
        store.noteManifests(bases: [m2])
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase == m2.contentVersion)

        let activeFile = root.appendingPathComponent("bukhari/base/od1-\(v2)/dump.json")
        let tampered = String(decoding: updated, as: UTF8.self).replacingOccurrences(of: " · bbbb", with: " · cccc")
        try Data(tampered.utf8).write(to: activeFile)
        let reopened = OfflineStore(rootURL: root, chunkDirectory: root.appendingPathComponent("empty-cache"))
        let client = ConvexClientWithAuth(deploymentUrl: "http://127.0.0.1:9", authProvider: ClerkConvexAuthProvider())
        let reader = ReaderModel(
            convex: client, collectionSlug: "bukhari", collectionName: "Bukhari",
            language: "en", isSignedIn: { false }, openVolumeId: "2", openHadithNumber: "1",
            targetSource: .continueReading)
        defer { reader.stop() }
        reader.offlineStore = reopened
        reader.outlineFetchForUITest = { throw OfflineFetchTimeout.timedOut }
        reader.pageFetchForUITest = { _, _, _ in throw OfflineFetchTimeout.timedOut }
        reader.start()
        await waitUntil(!reader.currentPageHadiths.isEmpty)
        XCTAssertEqual(reader.currentPageHadiths.first?.canonicalId, "sunnah_now:bukhari:1")
        XCTAssertEqual(reader.currentPageHadiths.first?.arabicText, "نص 1 · aaaa")
        XCTAssertEqual(reopened.registry.record(for: "bukhari").activeBase, m1.contentVersion)
    }

    func testColdOfflinePageRejectsMissingBaseReceipt() async throws {
        try await assertColdOfflinePageRejectsBaseReceipt(nil)
    }

    func testColdOfflinePageRejectsUnreadableBaseReceipt() async throws {
        try await assertColdOfflinePageRejectsBaseReceipt("{")
    }

    private func assertColdOfflinePageRejectsBaseReceipt(_ replacement: String?) async throws {
        let version = String(repeating: "a", count: 64)
        let bytes = Self.baseDump(versionHex: version, ids: ["1"])
        let receipt = Self.manifest(versionHex: version, bytes: bytes)
        let transport = FakeTransport()
        transport.handler = { _ in bytes }
        let (store, root) = makeStore(transport: transport, manifests: FakeManifests(bases: [receipt]))
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase == receipt.contentVersion)
        XCTAssertEqual(store.registry.record(for: "bukhari").activeBase, receipt.contentVersion)
        func coldStore() -> OfflineStore {
            OfflineStore(rootURL: root, chunkDirectory: root.appendingPathComponent("empty-cache"))
        }
        let page = coldStore().offlinePage(slug: "bukhari", volumeId: "2", page: 0, locale: nil, targetHadith: "1")
        XCTAssertEqual(page?.items.first?.canonicalId, "sunnah_now:bukhari:1")
        let installedReceipt = root.appendingPathComponent("bukhari/base/od1-\(version)/manifest.json")
        if let replacement {
            try Data(replacement.utf8).write(to: installedReceipt)
        } else {
            try FileManager.default.removeItem(at: installedReceipt)
        }
        XCTAssertNil(coldStore().offlinePage(slug: "bukhari", volumeId: "2", page: 0, locale: nil, targetHadith: "1"))
    }

    func testReplacementMissingSavedAnchorsIsRefused() async throws {
        try await assertReplacementMissingSavedAnchorsIsRefused()
    }

    func testReplacementMissingSavedAnchorsIsRefusedWhenInstalledBaseIsUnreadable() async throws {
        try await assertReplacementMissingSavedAnchorsIsRefused(installedReplacement: Data("invalid dump".utf8))
    }

    func testReplacementMissingSavedAnchorsIsRefusedWhenInstalledDigestDoesNotMatch() async throws {
        let bytes = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1", "3"])
        try await assertReplacementMissingSavedAnchorsIsRefused(installedReplacement: bytes)
    }

    private func assertReplacementMissingSavedAnchorsIsRefused(installedReplacement: Data? = nil) async throws {
        let v1 = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1", "2"])
        let m1 = Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: v1)
        let transport = FakeTransport()
        transport.handler = { _ in v1 }
        let server = FakeManifests(bases: [m1])
        let (store, root) = makeStore(
            transport: transport, manifests: server,
            anchors: ["sunnah_now:bukhari:1", "sunnah_now:bukhari:2"]
        )
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)

        if let installedReplacement {
            let installed = root.appending(
                path: "bukhari/base/\(OfflineModels.directoryName(for: m1.contentVersion))/dump.json")
            try installedReplacement.write(to: installed)
        }

        // v2 is valid but drops hadith 2, which the user saved.
        let v2 = Self.baseDump(versionHex: String(repeating: "c", count: 64), ids: ["1", "3"])
        let m2 = Self.manifest(
            versionHex: String(repeating: "c", count: 64), bytes: v2, generatedAt: 1_700_000_100_000
        )
        transport.handler = { _ in v2 }
        server.bases = [m2]
        store.noteManifests(bases: [m2])
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(
            store.registry.record(for: "bukhari").download?.state == .failed
                || store.registry.record(for: "bukhari").activeBase == m2.contentVersion
        )
        XCTAssertEqual(store.registry.record(for: "bukhari").download?.state, .failed)
        XCTAssertEqual(
            store.registry.record(for: "bukhari").activeBase,
            "od1:\(String(repeating: "a", count: 64))"
        )
        if installedReplacement == nil {
            XCTAssertEqual(store.loadActiveDump(slug: "bukhari")?.hadiths.count, 2)
        }
    }

    // MARK: - Interruption and process death

    func testCancelKeepsPartialBytesAndResumeCompletes() async {
        let bytes = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1"])
        let manifest = Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: bytes)
        let transport = FakeTransport()
        transport.suspended = true
        transport.handler = { _ in bytes }
        let server = FakeManifests(bases: [manifest])
        let (store, _) = makeStore(transport: transport, manifests: server)

        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").download?.state == .downloading)
        store.pause(slug: "bukhari")
        XCTAssertEqual(store.registry.record(for: "bukhari").download?.state, .paused)
        XCTAssertNil(store.registry.record(for: "bukhari").activeBase)

        transport.suspended = false
        store.retry(slug: "bukhari")
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)
        XCTAssertEqual(store.loadActiveDump(slug: "bukhari")?.hadiths.count, 1)
    }

    func testTwoCollectionsDownloadConcurrently() async {
        // Regression: one shared run task meant starting a second
        // collection cancelled the first, so only one could download.
        let hexA = String(repeating: "a", count: 64)
        let bytesBukhari = Self.baseDump(slug: "bukhari", versionHex: hexA, ids: ["1"])
        let bytesMuslim = Self.baseDump(slug: "muslim", versionHex: hexA, ids: ["1"])
        let mBukhari = Self.manifest(versionHex: hexA, bytes: bytesBukhari, slug: "bukhari")
        let mMuslim = Self.manifest(versionHex: hexA, bytes: bytesMuslim, slug: "muslim")
        let transport = FakeTransport()
        transport.suspended = true
        transport.handler = { url in
            url.absoluteString.contains("muslim") ? bytesMuslim : bytesBukhari
        }
        let server = FakeManifests(bases: [mBukhari, mMuslim])
        let (store, _) = makeStore(transport: transport, manifests: server)
        store.noteManifests(bases: [mBukhari, mMuslim])

        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        XCTAssertEqual(store.enqueue(slug: "muslim", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").download?.state == .downloading)
        await waitUntil(store.registry.record(for: "muslim").download?.state == .downloading)

        transport.suspended = false
        store.retry(slug: "bukhari")
        store.retry(slug: "muslim")
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)
        await waitUntil(store.registry.record(for: "muslim").activeBase != nil)
        XCTAssertEqual(store.loadActiveDump(slug: "bukhari")?.hadiths.count, 1)
        XCTAssertEqual(store.loadActiveDump(slug: "muslim")?.hadiths.count, 1)
    }

    func testReconcileAdoptsInterruptedDownloadAsPaused() async {
        let bytes = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1"])
        let manifest = Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: bytes)
        let transport = FakeTransport()
        transport.handler = { _ in bytes }
        let server = FakeManifests(bases: [manifest])
        let (store, root) = makeStore(transport: transport, manifests: server)
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)

        // Simulate process death mid-queue: fresh store over the same root.
        let store2 = OfflineStore(
            rootURL: root, transport: FakeTransport(), appVersion: "0.1.0",
            manifestProvider: { _ in OfflineManifestsResponse(bases: [manifest], packs: []) }
        )
        XCTAssertEqual(
            store2.registry.record(for: "bukhari").activeBase,
            "od1:\(String(repeating: "a", count: 64))"
        )
        XCTAssertEqual(store2.loadActiveDump(slug: "bukhari")?.hadiths.count, 1)
    }

    // MARK: - Refusals

    func testProviderRollbackIsBlocked() async {
        let v1 = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1"])
        let m1 = Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: v1, generatedAt: 1_700_000_100_000)
        let transport = FakeTransport()
        transport.handler = { _ in v1 }
        let server = FakeManifests(bases: [m1])
        let (store, _) = makeStore(transport: transport, manifests: server)
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)

        let older = Self.baseDump(versionHex: String(repeating: "d", count: 64), ids: ["1"])
        let mOld = Self.manifest(versionHex: String(repeating: "d", count: 64), bytes: older, generatedAt: 1_700_000_000_000)
        server.bases = [mOld]
        store.noteManifests(bases: [mOld])
        let result = store.enqueue(slug: "bukhari", kind: "base", locale: nil)
        if case .blocked(let reason) = result {
            XCTAssertTrue(reason.contains("older"), reason)
        } else {
            XCTFail("expected rollback block, got \(result)")
        }
        let updateResult = await store.update(slug: "bukhari", translationLocale: nil)
        XCTAssertEqual(updateResult, result)
        XCTAssertNil(store.registry.record(for: "bukhari").download)
    }

    func testProtectedRollbackRetryKeepsTheExactSelectionAndRefreshesItsDeniedGrant() async throws {
        let slug = "protected-fixture"
        let owner = "owner"
        let retained = "od2:" + String(repeating: "a", count: 64)
        let installed = "od2:" + String(repeating: "b", count: 64)
        let newer = "od2:" + String(repeating: "c", count: 64)
        let pack = String(repeating: "d", count: 64)
        let index = String(repeating: "e", count: 64)
        let expiresAt = Int(Date.now.timeIntervalSince1970 * 1_000) + 180_000
        let origin = "https://content-dev.hadithly.app"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent(slug, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let cached = directory.appendingPathComponent("published-manifest.json")
        var registry = OfflineRegistry.empty()
        registry.collections[slug] = OfflineCollectionRecord(
            activeBase: installed, activeBaseGeneratedAt: 2, previousBase: retained,
            activePacks: [:], stagedBase: nil, stagedPacks: [:],
            download: OfflineDownloadRecord(
                kind: "base", contentVersion: retained, locale: nil, state: .paused, reason: nil, updatedAt: 1,
                protectedAccountSubject: owner))
        try JSONEncoder().encode(registry).write(to: root.appendingPathComponent("registry.json"))
        let license = Self.license.replacingOccurrences(
            of: "\"permitsRedistribution\":false", with: "\"permitsRedistribution\":true")
        let chunk = """
            {"number":"1","canonicalId":"40fde642-c9f1-46c4-83e3-4d2469bde3a6","byteSize":30,"sha256":"\(pack)",
            "downloadUrl":"\(origin)/chunk-\(pack).json","packRecord":{"offset":1,"byteSize":30,"sha256":"\(pack)"}}
            """
        var tokenRequests = 0
        func reopen(version: String, generatedAt: Int) throws -> OfflineStore {
            let fields = """
                "format":"hadithly-offline-manifest","schemaVersion":2,"kind":"base","collectionSlug":"\(slug)",
                "contentVersion":"\(version)","byteSize":100,"sha256":"\(pack)","minAppVersion":"0.1.0",
                "generatedAt":\(generatedAt),"offlineAccessUntil":\(expiresAt),"license":\(license),"compatiblePacks":[],
                "downloadUrl":"\(origin)/pack-\(pack).json","restrictedToAccount":true,"protectedAccountSubject":"\(owner)",
                "index":{"byteSize":30,"sha256":"\(index)","count":1,"downloadUrl":"\(origin)/index-\(index).json"},
                "editions":[{"locale":"ar","edition":"ar","version":"v1","snapshotSHA256":"\(pack)","count":1}],
                "locales":[{"locale":"ar","version":"v1","count":1}]
                """
            try Data("{\(fields),\"chunks\":[\(chunk)]}".utf8).write(to: cached)
            let response = try JSONDecoder().decode(OfflineManifest.self, from: Data("{\(fields)}".utf8))
            let item = PublishedContentCollection(
                collectionSlug: slug, collectionName: slug, contentVersion: retained, passageCount: 1,
                byteSize: 100, offlineAccessUntil: Double(expiresAt), locales: [], protectedAccountSubject: owner)
            let provider = PublishedContentProvider(
                catalog: { _ in PublishedContentCatalog(items: [item], next: nil) }, manifest: { _ in response },
                installedAccess: { _, version in
                    AsyncThrowingStream { continuation in
                        let access = InstalledContentAccess(
                            indexSHA256: index, packSHA256: pack, offlineAccessUntil: Double(expiresAt))
                        continuation.yield(version == retained ? access : nil)
                        continuation.finish()
                    }
                }, accountSubject: { owner },
                accountToken: { _ in
                    tokenRequests += 1
                    return nil
                })
            return OfflineStore(rootURL: root, publishedContentProvider: provider)
        }
        let moved = try reopen(version: newer, generatedAt: 3)
        moved.retry(slug: slug)
        await waitUntil(moved.registry.record(for: slug).download?.state == .failed)
        XCTAssertEqual(moved.registry.record(for: slug).download?.contentVersion, retained)
        XCTAssertEqual(moved.registry.record(for: slug).activeBase, installed)
        XCTAssertEqual(tokenRequests, 0)

        let denials = root.appendingPathComponent(".content-access", isDirectory: true)
            .appendingPathComponent(slug, isDirectory: true)
        try FileManager.default.createDirectory(at: denials, withIntermediateDirectories: true)
        let denial = denials.appendingPathComponent(OfflineModels.directoryName(for: retained))
        try Data().write(to: denial)
        let renewed = try reopen(version: retained, generatedAt: 1)
        renewed.retry(slug: slug)
        await waitUntil(renewed.registry.record(for: slug).download?.state == .failed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: denial.path))
        XCTAssertEqual(tokenRequests, 1)
        XCTAssertEqual(renewed.registry.record(for: slug).activeBase, installed)

        renewed.cancel(slug: slug)
        let settings = try reopen(version: installed, generatedAt: 2)
        await settings.refreshContentCatalog()
        let update = OfflineCollectionStatus.active(version: installed, updateAvailable: true, stalePack: false)
        XCTAssertEqual(settings.status(for: slug, translationLocale: nil), update)
        let didRefresh = await settings.refreshPublishedManifest(slug)
        XCTAssertTrue(didRefresh)
        XCTAssertEqual(
            settings.status(for: slug, translationLocale: nil),
            .active(version: installed, updateAvailable: false, stalePack: false))
        await settings.refreshContentCatalog()
        XCTAssertEqual(settings.status(for: slug, translationLocale: nil), update)
    }

    func testAppUpdateRequiredBlocksDownload() {
        let bytes = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1"])
        let manifest = Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: bytes, minAppVersion: "99.0.0")
        let server = FakeManifests(bases: [manifest])
        let (store, _) = makeStore(manifests: server)
        // Store was built with appVersion 0.1.0: note the manifest in directly.
        store.noteManifests(bases: [manifest])
        if case .blocked(let reason) = store.enqueue(slug: "bukhari", kind: "base", locale: nil) {
            XCTAssertTrue(reason.contains("Update Hadithly"), reason)
        } else {
            XCTFail("expected app-update block")
        }
        if case .appUpdateRequired(let minimum) = store.status(for: "bukhari", translationLocale: nil) {
            XCTAssertEqual(minimum, "99.0.0")
        } else {
            XCTFail("expected appUpdateRequired status")
        }
    }

    func testDeleteRemovesFilesOnly() async {
        let bytes = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1"])
        let manifest = Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: bytes)
        let transport = FakeTransport()
        transport.handler = { _ in bytes }
        let server = FakeManifests(bases: [manifest])
        let (store, root) = makeStore(transport: transport, manifests: server)
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)

        store.delete(slug: "bukhari")
        XCTAssertNil(store.registry.record(for: "bukhari").activeBase)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("bukhari").path))
        if case .notInstalled = store.status(for: "bukhari", translationLocale: nil) {
        } else {
            XCTFail("expected notInstalled after delete")
        }
    }

    // MARK: - Pure domain

    func testChunkingMirrorsServerPaging() {
        struct Row {
            let arabic: String
        }
        var rows: [Row] = []
        for _ in 1 ... 11 {
            rows.append(Row(arabic: String(repeating: "x", count: 100)))
        }
        func chunk(_ input: [Row]) -> [[Row]] {
            OfflineModels.chunkHadiths(
                input,
                arabicText: { (row: Row) in row.arabic },
                englishText: { (_: Row) -> String? in nil },
                narrator: { (_: Row) -> String? in nil },
                narratorAr: { (_: Row) -> String? in nil }
            )
        }
        let pages = chunk(rows)
        XCTAssertEqual(pages.count, 2)
        XCTAssertEqual(pages[0].count, 10)
        XCTAssertEqual(pages[1].count, 1)

        let long = [Row(arabic: String(repeating: "y", count: 5_100)), Row(arabic: String(repeating: "z", count: 200))]
        XCTAssertEqual(chunk(long).count, 2)
        let diacritics = String(repeating: "بِ", count: 1_400)
        XCTAssertEqual(diacritics.count, 1_400)
        XCTAssertEqual(diacritics.utf16.count, 2_800)
        XCTAssertEqual(chunk([Row(arabic: diacritics), Row(arabic: diacritics)]).map(\.count), [1, 1])
    }

    func testOfflinePagesCarryLegacyWireValues() async {
        // Regression (device crash): offline pages claimed the dump's od1:
        // version and an "offline-…" page key, which the R1 position
        // contract rejects. Offline chunking is approximate, so pages carry
        // nil (→ "legacy") and restoration resolves by semantic anchor.
        let bytes = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1", "2"])
        let manifest = Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: bytes)
        let transport = FakeTransport()
        transport.handler = { _ in bytes }
        let server = FakeManifests(bases: [manifest])
        let (store, _) = makeStore(transport: transport, manifests: server)
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)

        let page = store.offlinePage(slug: "bukhari", volumeId: "2", page: 0, locale: nil)
        XCTAssertNotNil(page)
        XCTAssertNil(page?.contentVersion)
        XCTAssertNil(page?.pageKey)
        XCTAssertEqual(page?.items.count, 2)
    }

    func testOfflineContentsAndPagingUseSourceChapterOrder() async throws {
        let version = String(repeating: "a", count: 64)
        let original = Self.baseDump(versionHex: version, ids: ["135", "242"])
        var dump = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        var hadiths = try XCTUnwrap(dump["hadiths"] as? [[String: Any]])
        hadiths[0]["chapterId"] = "2"
        hadiths[0]["chapterName"] = "Second chapter"
        hadiths[1]["chapterId"] = "1"
        hadiths[1]["bookName"] = "باب أول"
        dump["hadiths"] = hadiths
        let bytes = try JSONSerialization.data(withJSONObject: dump)
        let transport = FakeTransport()
        transport.handler = { _ in bytes }
        let server = FakeManifests(bases: [Self.manifest(versionHex: version, bytes: bytes)])
        let (store, _) = makeStore(transport: transport, manifests: server)
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)

        let volume = try XCTUnwrap(store.offlineOutline(slug: "bukhari")?.volumes.first)
        XCTAssertEqual(volume.chapters?.map(\.firstProviderHadithId), ["242", "135"])
        XCTAssertEqual(volume.chapters?.first?.title, "باب أول")
        let page = store.offlinePage(slug: "bukhari", volumeId: "2", page: 0, locale: nil)
        XCTAssertEqual(page?.items.map(\.providerHadithId), ["242", "135"])
    }

    #if DEBUG
    func testFailedDevelopmentReaderActionsUseOnlyVerifiedPartialEdition() async throws {
        let origin = "https://festive-cobra-664.eu-west-1.convex.cloud"
        let version = String(repeating: "c", count: 64)
        let bytes = Self.baseDump(versionHex: version, ids: (1...11).map(String.init))
        let manifest = Self.manifest(
            versionHex: version, bytes: bytes, downloadURL: origin + "/api/storage/fixture")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = OfflineStore(
            rootURL: root, manifestProvider: { _ in .init(bases: [manifest], packs: []) },
            probeBaseURL: URL(string: origin))
        store.snapshotBytes = { url, size in
            XCTAssertEqual(url.absoluteString, manifest.downloadUrl)
            XCTAssertEqual(size, bytes.count)
            return bytes
        }
        func open(_ number: String?, firstPageFailure: Bool = false) -> ReaderModel {
            let model = ReaderModel(
                convex: ConvexClientWithAuth(
                    deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider()),
                collectionSlug: "bukhari", collectionName: "Bukhari", language: "en", isSignedIn: { false },
                openHadithNumber: number, targetSource: number == nil ? .collection : .saved)
            model.offlineStore = store
            model.outlineFetchForUITest = {
                guard firstPageFailure else { throw OfflineFetchTimeout.timedOut }
                return .init(volumes: [.init(volumeId: "2", title: "Two", hadithCount: 99)])
            }
            model.pageFetchForUITest = { _, _, _ in throw OfflineFetchTimeout.timedOut }
            model.start()
            return model
        }
        let tapped = open(nil)
        defer { tapped.stop() }
        await waitUntil(tapped.phase != .loadingOutline)
        XCTAssertTrue(tapped.isReadingPartialEdition)
        XCTAssertEqual(tapped.currentPageHadiths.first?.providerHadithId, "1")
        XCTAssertFalse(tapped.jumpToReference("55"))
        tapped.requestTurn(.page("2", 1))
        await waitUntil(tapped.pendingTurn == nil)
        XCTAssertEqual(tapped.currentPageHadiths.first?.providerHadithId, "11")
        let resumed = open("11", firstPageFailure: true)
        defer { resumed.stop() }
        await waitUntil(resumed.phase != .loadingOutline)
        XCTAssertEqual(resumed.volumes.first?.hadithCount, 11)
        XCTAssertEqual(resumed.verticalLanding?.landing, .semantic(providerHadithId: "11", normalizedOffset: 0))
        let missing = open("55")
        defer { missing.stop() }
        await waitUntil(missing.phase != .loadingOutline)
        XCTAssertEqual(missing.phase, .failed(.outline))
        XCTAssertTrue(missing.currentPageHadiths.isEmpty)
        store.snapshotBytes = { _, _ in Data(bytes.reversed()) }
        let damaged = open(nil)
        defer { damaged.stop() }
        await waitUntil(damaged.phase != .loadingOutline)
        XCTAssertEqual(damaged.phase, .failed(.outline))
        XCTAssertFalse(damaged.isReadingPartialEdition)
        XCTAssertFalse(store.isCollectionActive("bukhari"))
        XCTAssertNil(store.loadActiveDump(slug: "bukhari"))
    }
    #endif

    func testPendingReaderTurnsKeepVerifiedOfflineNamespace() async throws {
        let bytes = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: (1...11).map(String.init))
        let transport = FakeTransport()
        transport.handler = { _ in bytes }
        let (store, root) = makeStore(transport: transport, manifests: FakeManifests(bases: [Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: bytes)]))
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)
        let first = try XCTUnwrap(store.offlinePage(slug: "bukhari", volumeId: "2", page: 0, locale: nil))
        XCTAssertEqual(first.totalPages, 2)
        let target = try XCTUnwrap(store.offlinePage(slug: "bukhari", volumeId: "2", page: 0, locale: nil, targetHadith: "11"))
        XCTAssertEqual(target.page, 2)
        XCTAssertEqual(target.items.first?.providerHadithId, "11")
        XCTAssertEqual(target.totalPages, 2)
        XCTAssertNil(store.offlinePage(slug: "bukhari", volumeId: "2", page: 0, locale: nil, targetHadith: "99"))
        let reader = ReaderModel(convex: ConvexClientWithAuth(deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider()),
            collectionSlug: "bukhari", collectionName: "Bukhari", language: "en", isSignedIn: { false })
        reader.offlineStore = store
        reader.seedForUITest(volumes: [OutlineVolume(volumeId: "2", title: "Two", hadithCount: 11)], selectedVolumeId: "2")
        reader.seedPagesForUITest([first])
        var calls = 0
        reader.pageFetchForUITest = { _, _, _ in calls += 1; throw OfflineFetchTimeout.timedOut }
        reader.requestTurn(.page("2", 1))
        await waitUntil(reader.pageIndex == 1 && reader.pendingTurn == nil)
        XCTAssertEqual(reader.currentPageHadiths.first?.providerHadithId, "11")
        XCTAssertEqual(calls, 0)
        reader.requestTurn(.page("2", 0))
        await waitUntil(reader.pageIndex == 0 && reader.pendingTurn == nil)
        XCTAssertEqual(reader.currentPageHadiths.first?.providerHadithId, "1")
        XCTAssertTrue(reader.pages.filter { !$0.isPlaceholder }.allSatisfy { $0.pageKey == nil })
        XCTAssertEqual(calls, 0, "Offline ordinals cannot start live lookahead")

        let resumed = ReaderModel(convex: ConvexClientWithAuth(deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider()),
            collectionSlug: "bukhari", collectionName: "Bukhari", language: "en", isSignedIn: { false },
            openVolumeId: "2", openHadithNumber: "5", targetSource: .continueReading)
        resumed.offlineStore = store
        resumed.outlineFetchForUITest = { throw OfflineFetchTimeout.timedOut }
        resumed.pageFetchForUITest = { _, _, _ in throw OfflineFetchTimeout.timedOut }
        resumed.start()
        await waitUntil(!resumed.currentPageHadiths.isEmpty)
        XCTAssertTrue(resumed.currentPageHadiths.contains { $0.providerHadithId == "5" })
        XCTAssertEqual(resumed.verticalLanding?.landing, .semantic(providerHadithId: "5", normalizedOffset: 0))
        XCTAssertTrue(resumed.hasNextPage)
        resumed.requestTurn(.page("2", 1))
        await waitUntil(resumed.pageIndex == 1 && resumed.pendingTurn == nil)
        XCTAssertEqual(resumed.currentPageHadiths.first?.providerHadithId, "11")
        let live = ReaderPageResult(items: first.items, page: 1, pageSize: first.pageSize, totalPages: 2, hasMore: true,
            contentVersion: "cv1:live", paginationVersion: 1, pageKey: "pg1:live")
        reader.seedPagesForUITest([live])
        reader.prefetchForwardIfNeeded()
        await waitUntil(calls > 0)
        await waitUntil(!reader.isLoadingPage)
        XCTAssertEqual(reader.pages.count, 1, "A failed live prefetch cannot append an ordinal offline chunk")
        XCTAssertEqual(reader.pages.first?.pageKey, "pg1:live")
        reader.requestTurn(.page("2", 1))
        await waitUntil(reader.pendingTurn?.status == .failed)
        XCTAssertEqual(reader.pageIndex, 0)
        XCTAssertEqual(reader.pages.first?.pageKey, "pg1:live", "A live ordinal failure must not select an unrelated offline chunk")
        reader.stop()
    }

    func testFetchTimeoutBoundsAHungSocket() async {
        // Fast work passes through untouched.
        let fast = try? await OfflineModels.withFetchTimeout(seconds: 5) { "ok" }
        XCTAssertEqual(fast, "ok")
        // A fetch that never resolves throws in bounded time instead of
        // stranding the reader on a spinner.
        let start = Date.now
        do {
            _ = try await OfflineModels.withFetchTimeout(seconds: 0.2) { () -> String in
                try await Task.sleep(for: .seconds(30))
                return "never"
            }
            XCTFail("expected a timeout")
        } catch {
            XCTAssertLessThan(Date.now.timeIntervalSince(start), 10)
        }
    }

    func testProbeReportsUnreachableQuickly() async {
        // 127.0.0.1:9 (discard) refuses immediately: no route, no server.
        // A hanging backend must instead hit the 3 s probe bound, never wedge.
        await OfflineProbe.shared.reset()
        let start = Date.now
        let reachable = await OfflineProbe.shared.isReachable(URL(string: "https://127.0.0.1:9")!)
        XCTAssertFalse(reachable)
        XCTAssertLessThan(Date.now.timeIntervalSince(start), 10)
        // Cached verdict answers instantly without re-probing.
        let again = await OfflineProbe.shared.isReachable(URL(string: "https://127.0.0.1:9")!)
        XCTAssertFalse(again)
        await OfflineProbe.shared.reset()
    }

    func testDottedIdOrder() {
        XCTAssertTrue(OfflineModels.compareProviderHadithIds("2", "10"))
        XCTAssertTrue(OfflineModels.compareProviderHadithIds("4.5", "10"))
        XCTAssertFalse(OfflineModels.compareProviderHadithIds("10", "4.5"))
    }

    func testCorruptRegistryRebuildsFromDisk() async {
        let bytes = Self.baseDump(versionHex: String(repeating: "a", count: 64), ids: ["1", "2"])
        let manifest = Self.manifest(versionHex: String(repeating: "a", count: 64), bytes: bytes)
        let transport = FakeTransport()
        transport.handler = { _ in bytes }
        let server = FakeManifests(bases: [manifest])
        let (store, root) = makeStore(transport: transport, manifests: server)
        XCTAssertEqual(store.enqueue(slug: "bukhari", kind: "base", locale: nil), .started)
        await waitUntil(store.registry.record(for: "bukhari").activeBase != nil)

        try! "corrupt".write(
            to: root.appendingPathComponent("registry.json"), atomically: true, encoding: .utf8
        )
        let rebuilt = OfflineStore(
            rootURL: root, transport: FakeTransport(), appVersion: "0.1.0",
            manifestProvider: { _ in OfflineManifestsResponse(bases: [manifest], packs: []) }
        )
        XCTAssertEqual(
            rebuilt.registry.record(for: "bukhari").activeBase,
            "od1:\(String(repeating: "a", count: 64))"
        )
    }
}
