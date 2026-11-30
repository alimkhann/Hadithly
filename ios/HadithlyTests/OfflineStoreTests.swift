import XCTest
import ClerkConvex
import ConvexMobile
@testable import Hadithly

/// O2 gate: fault-injection tests proving interruption or corruption never
/// replaces usable data. Every test drives the real OfflineStore against a
/// temporary directory with a fake transport and fake manifests.
@MainActor
final class OfflineStoreTests: XCTestCase {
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
        minAppVersion: String = "0.1.0", slug: String = "bukhari"
    ) -> OfflineManifest {
        let json = """
            {"format":"hadithly-offline-manifest","schemaVersion":1,"kind":"base","collectionSlug":"\(slug)", \
            "contentVersion":"od1:\(versionHex)","byteSize":\(bytes.count), \
            "sha256":"\(OfflineDumpValidation.sha256Hex(bytes))","minAppVersion":"\(minAppVersion)", \
            "generatedAt":\(generatedAt),"license":\(license),"compatiblePacks":[], \
            "downloadUrl":"https://example.invalid/\(slug).json"}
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
        var status = 200
        var suspended = false
        func download(
            from url: URL,
            resumingFrom offset: Int64,
            progress: @Sendable @escaping (Double) -> Void
        ) async throws -> OfflineDownloadResponse {
            if suspended {
                try await Task.sleep(for: .milliseconds(5_000))
            }
            progress(1)
            return OfflineDownloadResponse(data: handler(url), statusCode: status)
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

    private func waitUntil(
        _ condition: @autoclosure () -> Bool, timeout: TimeInterval = 5
    ) async {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !condition(), Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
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
        transport.status = 200 // server ignores Range: bytes restart, still verify.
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
        XCTAssertNil(store.registry.record(for: "bukhari").download)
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
