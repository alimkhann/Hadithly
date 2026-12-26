import ClerkConvex
import ConvexMobile
import Foundation
import XCTest

@testable import Hadithly

final class LayeredContentTests: XCTestCase {
    func testClassicEnglishCanAdoptOnlyTheSameAuthorizedTitleVariantWithoutExplicitPin() throws {
        func hash(_ char: String) -> String { String(repeating: char, count: 64) }
        let source = "https://example.invalid/snapshot"
        let content = hash("1")
        let outline = LayeredManifest.OutlineShard(
            volumeId: "volume-1", count: 1, object: .init(sha256: hash("2"), byteSize: 1))
        let license = LayeredLicense(
            sourceKey: "test", sourceName: "Test", sourceUrl: source,
            terms: .init(
                kind: "verified", licenseName: "Test", licenseUrl: source, permitsDisplay: true,
                permitsRedistribution: true, permitsOfflineDistribution: true, verifiedAt: 1))
        func manifest(locale: String, heading: Bool = false, altered: Bool = false) -> LayeredManifest {
            let arabic = locale == "ar"
            return LayeredManifest(
                format: "hadithly-offline-manifest", schemaVersion: 3, kind: arabic ? "base" : "pack",
                collectionId: "bukhari", collectionName: "Bukhari",
                edition: .init(
                    editionId: "sunnah-now-bukhari-\(locale)", publisher: "Sunnah.now", sourceUrl: source,
                    revision: "v0.1.1", snapshotSHA256: hash("3")),
                locale: locale, minAppVersion: heading ? "0.1.1" : "0.1.0", passageCount: 1,
                license: license,
                shards: [
                    .init(
                        volumeId: "volume-1", count: 1,
                        index: .init(sha256: hash(arabic ? "4" : "5"), byteSize: 1),
                        pack: .init(sha256: hash(altered ? "8" : arabic ? "6" : "7"), byteSize: 1),
                        firstPosition: nil, arabicIndexSHA256: arabic ? nil : hash("4"))
                ],
                outline: arabic ? [outline] : nil, arabicContentSHA256: arabic ? nil : content, passageOrder: nil,
                translatedOutline: heading
                    ? [
                        .init(
                            volumeId: outline.volumeId, arabicOutlineSHA256: outline.object.sha256,
                            count: 1, object: .init(sha256: hash("9"), byteSize: 1))
                    ]
                    : nil)
        }
        func layer(_ locale: String, _ digest: String, subject: String?, heading: Bool = false, altered: Bool = false)
            -> AuthorizedLayer
        {
            AuthorizedLayer(
                manifest: manifest(locale: locale, heading: heading, altered: altered),
                access: .init(
                    manifestSHA256: hash(digest), expiresAt: 2_000, protectedAccountSubject: subject))
        }
        let base = layer("ar", "a", subject: "owner")
        let classic = layer("en", "b", subject: "owner")
        let variant = layer("en", "c", subject: "owner", heading: true)
        let selected = LayeredSelection(
            arabic: base, arabicContentSHA256: content, translation: classic, artifactPath: "/content/layered/")
        XCTAssertTrue(selected.canRefreshLocalTitleVariant(locale: "en", hasExplicitTranslation: false))
        XCTAssertFalse(selected.canRefreshLocalTitleVariant(locale: "en", hasExplicitTranslation: true))
        XCTAssertFalse(selected.canRefreshLocalTitleVariant(locale: "ru", hasExplicitTranslation: false))
        let refreshed = try XCTUnwrap(selected.adoptingLocalTitleVariant(variant))
        XCTAssertEqual(refreshed.arabic.access.manifestSHA256, base.access.manifestSHA256)
        XCTAssertEqual(refreshed.translation?.access.manifestSHA256, variant.access.manifestSHA256)
        XCTAssertEqual(selected.translation?.access.manifestSHA256, classic.access.manifestSHA256)
        XCTAssertFalse(refreshed.canRefreshLocalTitleVariant(locale: "en", hasExplicitTranslation: false))
        XCTAssertNil(selected.adoptingLocalTitleVariant(classic))
        XCTAssertNil(selected.adoptingLocalTitleVariant(layer("en", "c", subject: "other", heading: true)))
        XCTAssertNil(
            selected.adoptingLocalTitleVariant(layer("en", "c", subject: "owner", heading: true, altered: true)))
        let guest = LayeredSelection(
            arabic: layer("ar", "a", subject: nil), arabicContentSHA256: content,
            translation: layer("en", "b", subject: nil), artifactPath: selected.artifactPath)
        XCTAssertFalse(guest.canRefreshLocalTitleVariant(locale: "en", hasExplicitTranslation: false))
        XCTAssertNil(guest.adoptingLocalTitleVariant(variant))
    }

    func testTranslatedTitlesRequireOrderedSourceChapters() throws {
        let base: [LayeredHeading] = [
            .init(kind: .book, id: "book", title: "Book", bookId: nil),
            .init(kind: .chapter, id: "first", title: "أ", bookId: "book"),
            .init(kind: .chapter, id: "last", title: "ب", bookId: "book"),
        ]
        func titles(_ ids: String...) throws -> [String: String] {
            let bytes = try JSONEncoder().encode(ids.map { ["headingId": $0, "title": " Exact "] })
            let shard = LayeredManifest.TranslatedOutlineShard(
                volumeId: "v", arabicOutlineSHA256: String(repeating: "a", count: 64), count: ids.count,
                object: .init(sha256: LayeredContent.digest(bytes), byteSize: bytes.count))
            return try LayeredContent.chapterTitles(bytes, shard: shard, headings: base)
        }
        XCTAssertEqual(try titles("last"), ["last": " Exact "])
        XCTAssertThrowsError(try titles("first", "first"))
        XCTAssertThrowsError(try titles("last", "first"))
        XCTAssertThrowsError(try titles("book"))
        XCTAssertThrowsError(try titles("foreign"))
    }

    @MainActor
    func testLayeredWiFiOnlyBlocksCellularBeforeEnqueue() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let endpoint = try XCTUnwrap(URL(string: "http://127.0.0.1:65534"))
        let store = OfflineStore(
            rootURL: root, chunkDirectory: root.appendingPathComponent("chunks"),
            layeredLocalAPI: endpoint, layeredDownloadOnCellular: { true }
        )
        XCTAssertEqual(store.downloadLayered("synthetic-work", locale: "ar"), .blocked(reason: "Wi-Fi only"))
        XCTAssertEqual(store.layeredStatus("synthetic-work"), .notInstalled)
        store.setWifiOnly(false)
        XCTAssertEqual(store.downloadLayered("synthetic-work", locale: "ar"), .started)
        store.pauseLayered("synthetic-work")
    }

    @MainActor
    func testLayeredInterruptedRowKeepsRetryAndClearsOnAccountChange() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let endpoint = try XCTUnwrap(URL(string: "http://192.168.250.250:18760"))
        let first = expectation(description: "First attempt reached token boundary")
        let second = expectation(description: "Retry reached token boundary")
        let releaseFirst = InstallTokenLatch()
        let releaseSecond = InstallTokenLatch()
        var current = "test-a"
        let calls = InstallAttemptCounter()
        let store = OfflineStore(
            rootURL: root, chunkDirectory: root.appendingPathComponent("chunks"),
            layeredHostedAPI: endpoint
        ) {
            .init(
                sessionID: current, subject: current, isCurrent: { true },
                token: {
                    // Fail before any HTTP content request.
                    if await calls.next() == 1 {
                        first.fulfill()
                        await releaseFirst.wait()
                    } else {
                        second.fulfill()
                        await releaseSecond.wait()
                    }
                    throw URLError(.notConnectedToInternet)
                })
        }
        defer {
            Task {
                await releaseFirst.release()
                await releaseSecond.release()
            }
        }
        XCTAssertTrue(store.layeredAccountChanged())
        XCTAssertEqual(store.downloadLayered("synthetic-work", locale: "ru"), .started)
        await fulfillment(of: [first], timeout: 3)
        await releaseFirst.release()
        for _ in 0..<100 {
            if case .failed = store.layeredStatus("synthetic-work") { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard case .failed = store.layeredStatus("synthetic-work") else {
            return XCTFail("Failed request must remain visible on its row")
        }
        XCTAssertEqual(store.retryLayered("synthetic-work"), .started)
        await fulfillment(of: [second], timeout: 3)
        store.pauseLayered("synthetic-work")
        await releaseSecond.release()
        for _ in 0..<100 {
            if case .paused = store.layeredStatus("synthetic-work") { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard case .paused = store.layeredStatus("synthetic-work") else {
            return XCTFail("Paused request must remain visible on its row")
        }
        current = "test-b"
        XCTAssertTrue(store.layeredAccountChanged())
        current = "test-a"
        XCTAssertTrue(store.layeredAccountChanged())
        XCTAssertEqual(store.layeredStatus("synthetic-work"), .notInstalled)
        XCTAssertEqual(store.retryLayered("synthetic-work"), .blocked(reason: "Download failed."))
    }

    func testReaderDownloadWiFiFailureKeepsTheLocalizedMessageKey() {
        let failure = PublishedReadingFailure(OfflineDownloadError.wifiOnly)
        XCTAssertEqual(failure, .wifiOnly)
        XCTAssertEqual(failure.label, "Wi-Fi only")
        XCTAssertEqual(PublishedReadingFailure(OfflineDownloadError.noData), .requestFailed)
    }

    func testLayeredDownloadNetworkPolicyLeavesOnlineReadsUnchanged() throws {
        let endpoint = try XCTUnwrap(URL(string: "http://127.0.0.1:65534"))
        let client = try XCTUnwrap(LayeredContentClient(localAPI: endpoint))
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let restricted = client.forOfflineDownload(wifiOnly: true).networkRequest(request)
        XCTAssertFalse(restricted.allowsCellularAccess)
        XCTAssertEqual(restricted.httpMethod, request.httpMethod)
        XCTAssertEqual(restricted.value(forHTTPHeaderField: "Accept-Encoding"), "identity")
        XCTAssertTrue(client.networkRequest(request).allowsCellularAccess)
        XCTAssertTrue(client.forOfflineDownload(wifiOnly: false).networkRequest(request).allowsCellularAccess)
    }

    @MainActor
    func testRebindingDoesNotShowThePreviousAccountsPendingInstall() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let endpoint = try XCTUnwrap(URL(string: "http://192.168.250.250:18760"))
        var current = "test-a"
        func account(_ id: String) -> LayeredContentClient.Account {
            .init(sessionID: id, subject: id, isCurrent: { true }, token: { throw CancellationError() })
        }
        let store = OfflineStore(
            rootURL: root, chunkDirectory: root.appendingPathComponent("chunks"),
            layeredHostedAPI: endpoint
        ) { account(current) }
        XCTAssertTrue(store.layeredAccountChanged())
        XCTAssertEqual(store.downloadLayered("synthetic-work", locale: "ar"), .started)
        current = "test-b"
        XCTAssertTrue(store.layeredAccountChanged())
        XCTAssertEqual(store.layeredStatus("synthetic-work"), .notInstalled)
        XCTAssertEqual(store.downloadLayered("synthetic-work", locale: "ar"), .started)
        store.pauseLayered("synthetic-work")
    }

    @MainActor
    func testRetiredInstallCannotClearANewerRunForTheSameAccount() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let endpoint = try XCTUnwrap(URL(string: "http://192.168.250.250:18760"))
        let oldToken = expectation(description: "Original A reached the token boundary")
        let freshToken = expectation(description: "Fresh A reached the token boundary")
        let old = InstallTokenLatch()
        let fresh = InstallTokenLatch()
        defer {
            Task {
                await old.release()
                await fresh.release()
            }
        }
        var account = LayeredContentClient.Account(
            sessionID: "a-first", subject: "test-a", isCurrent: { true },
            token: {
                oldToken.fulfill()
                await old.wait()
                throw CancellationError()
            }
        )
        let store = OfflineStore(
            rootURL: root, chunkDirectory: root.appendingPathComponent("chunks"), layeredHostedAPI: endpoint
        ) { account }

        XCTAssertEqual(store.downloadLayered("synthetic-work", locale: "ar"), .started)
        await fulfillment(of: [oldToken], timeout: 3)
        account = .init(sessionID: "b", subject: "test-b", isCurrent: { true }, token: { throw CancellationError() })
        XCTAssertTrue(store.layeredAccountChanged())
        account = .init(
            sessionID: "a-fresh", subject: "test-a", isCurrent: { true },
            token: {
                freshToken.fulfill()
                await fresh.wait()
                throw CancellationError()
            }
        )
        XCTAssertTrue(store.layeredAccountChanged())
        await store.removeLayered("synthetic-work")
        XCTAssertEqual(store.lastError, "Another collection is downloading.")
        XCTAssertEqual(store.downloadLayered("synthetic-work", locale: "ar"), .started)
        await old.release()
        await fulfillment(of: [freshToken], timeout: 3)
        XCTAssertEqual(store.layeredStatus("synthetic-work"), .verifying)
        await fresh.release()
    }

    func testAccountOriginsKeepHostedHTTPSAndOnlyAllowPrivateDebugLAN() {
        let hosted = URL(string: "https://example.eu-west-1.convex.cloud/")
        XCTAssertEqual(
            LayeredContentClient.accountOrigins(for: hosted)?.site.absoluteString,
            "https://example.eu-west-1.convex.site")

        let lan = URL(string: "http://192.168.100.200:3298/")
        #if DEBUG
        let paired = LayeredContentClient.accountOrigins(for: lan)
        XCTAssertEqual(paired?.api.absoluteString, "http://192.168.100.200:3298")
        XCTAssertEqual(paired?.site.absoluteString, "http://192.168.100.200:3299")
        #else
        XCTAssertNil(LayeredContentClient.accountOrigins(for: lan))
        #endif

        for denied in [
            "http://127.0.0.1:3210", "http://localhost:3210",
            "http://8.8.8.8:3210", "http://172.32.0.1:3210", "http://010.0.0.1:3210",
            "http://192.168.1.2", "http://192.168.1.2:65535", "http://192.168.1.2:3210/query",
            "http://192.168.1.2:3210?redirect=1", "http://user@192.168.1.2:3210",
            "https://192.168.1.2:3210", "https://example.convex.cloud:443",
            "https://example.convex.cloud.evil.test",
        ] {
            XCTAssertNil(LayeredContentClient.accountOrigins(for: URL(string: denied)), denied)
        }
        XCTAssertNotNil(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:3210")))
        XCTAssertNil(LayeredContentClient(localAPI: lan))
    }

    func testPrivateLocalAccountAcceptsOnlyPublicOrItsOwnScope() throws {
        let account = LayeredContentClient.Account(
            sessionID: "sim", subject: "one", isCurrent: { true }, token: { nil })
        let hosted = try XCTUnwrap(
            LayeredContentClient(accountAPI: URL(string: "https://example.convex.cloud"), account: account))
        XCTAssertFalse(hosted.permits(subject: nil))
        XCTAssertTrue(hosted.permits(subject: "one"))
        XCTAssertFalse(hosted.permits(subject: "another"))
        let guest = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:18754")))
        XCTAssertTrue(guest.permits(subject: nil))
        XCTAssertFalse(guest.permits(subject: "one"))
        #if DEBUG
        let local = try XCTUnwrap(
            LayeredContentClient(accountAPI: URL(string: "http://192.168.1.4:3298"), account: account))
        XCTAssertTrue(local.permits(subject: nil))
        XCTAssertTrue(local.permits(subject: "one"))
        XCTAssertFalse(local.permits(subject: "another"))
        #endif
    }

    func testPrivateDirectArtifactOriginRequiresExactEnvironmentAndExplicitOptIn() throws {
        let dev = "https://festive-cobra-664.eu-west-1.convex.site"
        let prod = "https://giddy-ox-648.eu-west-1.convex.site"
        let devSite = try XCTUnwrap(URL(string: dev))
        let prodSite = try XCTUnwrap(URL(string: prod))
        func resolve(_ site: URL, _ development: String?, _ production: String?, _ devOn: Bool, _ prodOn: Bool) -> URL?
        {
            LayeredContentClient.directArtifactOrigin(
                site: site, development: development, production: production,
                developmentEnabled: devOn, productionEnabled: prodOn)
        }
        XCTAssertEqual(resolve(devSite, dev, nil, true, false)?.absoluteString, "https://content-dev.hadithly.app")
        XCTAssertEqual(resolve(prodSite, nil, prod, false, true)?.absoluteString, "https://content.hadithly.app")
        XCTAssertNil(resolve(devSite, dev, nil, false, false))
        XCTAssertNil(resolve(prodSite, nil, prod, false, false))
        XCTAssertNil(resolve(devSite, nil, prod, false, true))
        XCTAssertNil(resolve(prodSite, dev, nil, true, false))
        XCTAssertNil(resolve(devSite, prod, dev, true, true))
        XCTAssertNil(resolve(prodSite, prod, dev, true, true))
        for config in [nil, "", prod + ".evil.invalid", prod + "/", prod + ":443"] as [String?] {
            XCTAssertNil(resolve(prodSite, nil, config, false, true))
        }
        let local = try XCTUnwrap(URL(string: "http://127.0.0.1:3211"))
        XCTAssertNil(resolve(local, dev, prod, true, true))
    }

    func testDefaultCoverageFallbackOnlyForExplicitMissingFunction() throws {
        func failure(_ message: String, status: String = "error") throws -> Data {
            try JSONSerialization.data(withJSONObject: ["status": status, "errorMessage": message])
        }
        let missing = "Could not find public function for 'layeredContent:getLayeredDefaultTranslationCoverage'."
        XCTAssertTrue(LayeredContentClient.missingDefaultCoverageQuery(try failure(missing)))
        XCTAssertFalse(LayeredContentClient.missingDefaultCoverageQuery(try failure(missing, status: "success")))
        XCTAssertFalse(LayeredContentClient.missingDefaultCoverageQuery(try failure("Authorization denied.")))
        XCTAssertFalse(
            LayeredContentClient.missingDefaultCoverageQuery(
                try failure(
                    "Could not find public function for 'layeredContent:getLayeredManifest'.")))
        XCTAssertFalse(LayeredContentClient.missingDefaultCoverageQuery(Data("not JSON".utf8)))
    }

    func testPrivateDirectArtifactFallbackOnlyForUnavailableRoute() {
        for status in [404, 503] {
            XCTAssertTrue(LayeredContentClient.canFallbackFromDirectArtifact(OfflineDownloadError.httpStatus(status)))
        }
        for status in [301, 307, 401, 403, 416, 429, 500] {
            XCTAssertFalse(LayeredContentClient.canFallbackFromDirectArtifact(OfflineDownloadError.httpStatus(status)))
        }
        XCTAssertTrue(LayeredContentClient.canFallbackFromDirectArtifact(URLError(.timedOut)))
        XCTAssertFalse(LayeredContentClient.canFallbackFromDirectArtifact(URLError(.cancelled)))
        XCTAssertFalse(LayeredContentClient.canFallbackFromDirectArtifact(URLError(.serverCertificateUntrusted)))
        XCTAssertFalse(LayeredContentClient.canFallbackFromDirectArtifact(LayeredContentError.invalidArtifact))
    }

    func testMeaningTransportAcceptsValidatedOriginsOnlyWithExactLiveReceipt() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let digest = String(repeating: "a", count: 64)
        let expires = now.addingTimeInterval(60).timeIntervalSince1970 * 1000
        let own = LayeredAccess(manifestSHA256: digest, expiresAt: expires, protectedAccountSubject: "one")
        let foreign = LayeredAccess(manifestSHA256: digest, expiresAt: expires, protectedAccountSubject: "two")
        let publicReceipt = LayeredAccess(manifestSHA256: digest, expiresAt: expires)
        let expired = LayeredAccess(
            manifestSHA256: digest, expiresAt: now.timeIntervalSince1970 * 1000,
            protectedAccountSubject: "one")
        let malformed = LayeredAccess(
            manifestSHA256: "not-a-digest", expiresAt: expires, protectedAccountSubject: "one")
        let account = LayeredContentClient.Account(
            sessionID: "test", subject: "one",
            isCurrent: { true },
            token: {
                XCTFail("Policy checks must not request tokens")
                return nil
            })
        let hosted = try XCTUnwrap(
            LayeredContentClient(accountAPI: URL(string: "https://example.convex.cloud"), account: account))
        XCTAssertTrue(hosted.permitsMeaningRequest(own, at: now))
        for denied in [foreign, publicReceipt, expired, malformed] {
            XCTAssertFalse(hosted.permitsMeaningRequest(denied, at: now))
        }

        let guest = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:18754")))
        XCTAssertTrue(guest.permitsMeaningRequest(publicReceipt, at: now))
        XCTAssertFalse(guest.permitsMeaningRequest(own, at: now))
        #if DEBUG
        let lan = try XCTUnwrap(
            LayeredContentClient(accountAPI: URL(string: "http://192.168.1.4:3298"), account: account))
        XCTAssertTrue(lan.permitsMeaningRequest(own, at: now))
        XCTAssertTrue(lan.permitsMeaningRequest(publicReceipt, at: now))
        XCTAssertFalse(lan.permitsMeaningRequest(foreign, at: now))
        #endif
        XCTAssertNil(
            LayeredContentClient(accountAPI: URL(string: "https://example.convex.cloud.invalid"), account: account))
        XCTAssertNil(LayeredContentClient(localAPI: URL(string: "https://example.convex.cloud")))

        let deniedLocales = try await hosted.meaningLocales(access: foreign)
        let deniedHit = try await guest.meaning(query: "synthetic query", locale: "en", access: own)
        XCTAssertTrue(deniedLocales.isEmpty)
        XCTAssertNil(deniedHit)

        let staleAccount = LayeredContentClient.Account(
            sessionID: "stale", subject: "one",
            isCurrent: { false },
            token: {
                XCTFail("A stale session must never acquire a token")
                return nil
            })
        let stale = try XCTUnwrap(
            LayeredContentClient(accountAPI: URL(string: "https://example.convex.cloud"), account: staleAccount))
        let live = LayeredAccess(
            manifestSHA256: digest, expiresAt: Date.now.addingTimeInterval(60).timeIntervalSince1970 * 1000,
            protectedAccountSubject: "one")
        do {
            _ = try await stale.meaningLocales(access: live)
            XCTFail("A stale session must not send a request")
        } catch LayeredInstallation.Failure.denied {} catch { XCTFail("Unexpected failure: \(error)") }
    }

    func testPinnedBukhariReaderOpenAndDeferredContents() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HAD73_REAL_BUKHARI"] == "1",
            "Requires the owner-local pinned Sunnah.now registry")
        let client = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:18754")))
        let selected = try await client.selection(collection: "bukhari", locale: "ar")
        let selection = try XCTUnwrap(selected)
        XCTAssertEqual(selection.arabic.manifest.passageCount, 7_277)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let installation = LayeredInstallation(root: root, appVersion: "0.1.0")

        for trial in 1...5 {
            let reader = LayeredReaderSession(
                selection: selection, installation: installation, client: client, appVersion: "0.1.0")
            let start = ProcessInfo.processInfo.systemUptime
            let volumes = try await reader.outline().volumes
            let first = try await reader.page(volume: "volume-1", index: 0)
            let cold = elapsed(since: start)
            XCTAssertEqual(first.items.first?.canonicalId, "sunnah-now-bukhari-1")
            XCTAssertEqual(volumes.count, 97)
            XCTAssertEqual(volumes.filter { !$0.title.isEmpty }.map(\.volumeId), ["volume-1"])

            let warmStart = ProcessInfo.processInfo.systemUptime
            _ = try await reader.outline()
            _ = try await reader.page(volume: "volume-1", index: 0)
            let warm = elapsed(since: warmStart)

            let contentsStart = ProcessInfo.processInfo.systemUptime
            let chapters = try await reader.contents(volume: "volume-2")
            let heading = try XCTUnwrap(chapters.first { $0.firstProviderHadithId == "sunnah-now-bukhari-8" })
            let resolved = try await reader.location(target: ["canonicalId": heading.firstProviderHadithId])
            let target = try XCTUnwrap(resolved)
            let jumped = try await reader.page(volume: "volume-2", index: 0, target: target)
            XCTAssertEqual(jumped.items.first?.canonicalId, "sunnah-now-bukhari-8")
            let jump = elapsed(since: contentsStart)
            print("HAD73_OUTLINE ios trial=\(trial) coldMs=\(cold) warmMs=\(warm) contentsJumpMs=\(jump)")
        }

        // Only the opening volume's artifacts are available to this session.
        let objects = root.appendingPathComponent("objects", isDirectory: true)
        try FileManager.default.createDirectory(at: objects, withIntermediateDirectories: true)
        let base = selection.arabic
        let outline = try XCTUnwrap(base.manifest.outline?.first)
        let shard = try XCTUnwrap(base.manifest.shards.first)
        for receipt in [outline.object, shard.index, shard.pack] {
            let data = try await client.artifact(receipt, arabic: base.access, layer: base.access)
            try data.write(to: objects.appendingPathComponent(receipt.sha256))
        }
        let unavailable = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:65534")))
        let offline = LayeredReaderSession(
            selection: selection, installation: installation, client: unavailable, appVersion: "0.1.0",
            source: .offlineReceipt)
        let volumes = try await offline.outline().volumes
        XCTAssertEqual(volumes.count, 97)
        let page = try await offline.page(volume: "volume-1", index: 0)
        XCTAssertEqual(page.items.first?.canonicalId, "sunnah-now-bukhari-1")
    }

    func testMeasureRepresentativeArabicReaderEditions() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD73_MULTI_EDITION"] == "1")
        let client = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:18762")))
        let unavailable = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:65534")))
        let editions = [
            (
                "fawaz-ara-nawawi", 42, "fawaz-f2011baad31204d71bdd30dab48cbb6fb2819634f8721e9d40bb6aa1452ada1d",
                63_223
            ),
            ("bukhari", 7_277, "sunnah-now-bukhari-1", 11_708_393),
            ("hadeethenc-pilot", 3_581, "7fffad46-0f3b-4b48-a5df-a2dfe734cf9b", 21_940_112),
            ("samt-ibnabishaybah", 40_757, "692e6bad-32ee-5b9a-b632-f30a2359e175", 27_516_053),
        ]
        func ms(_ started: TimeInterval) -> Double { (ProcessInfo.processInfo.systemUptime - started) * 1_000 }
        for (slug, count, exact, storageBudget) in editions {
            let selected = try await client.selection(collection: slug, locale: "ar")
            let selection = try XCTUnwrap(selected)
            let manifest = selection.arabic.manifest
            XCTAssertEqual(manifest.passageCount, count)
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(
                UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let install = LayeredInstallation(root: root, appVersion: "0.1.0")
            let firstVolume = try XCTUnwrap(manifest.shards.first?.volumeId)
            var coldTimes: [Double] = []
            var warmTimes: [Double] = []
            for _ in 0..<5 {
                let reader = LayeredReaderSession(
                    selection: selection, installation: install, client: client, appVersion: "0.1.0")
                let start = ProcessInfo.processInfo.systemUptime
                let outline = try await reader.outline().volumes
                let first = try await reader.page(volume: firstVolume, index: 0)
                coldTimes.append(ms(start))
                XCTAssertEqual(outline.filter { !$0.title.isEmpty }.map(\.volumeId), [firstVolume])
                XCTAssertEqual(first.items.first?.canonicalId, exact)
                let begin = ProcessInfo.processInfo.systemUptime
                let warm = try await reader.page(volume: firstVolume, index: 0)
                warmTimes.append(ms(begin))
                XCTAssertEqual(warm.items.first?.canonicalId, exact)
            }
            let installStart = ProcessInfo.processInfo.systemUptime
            try await install.install(
                selection, locale: "ar", fetch: client.artifact, check: client.check, reviews: client.reviewedAliases)
            let installMs = ms(installStart)
            func directoryBytes(_ name: String) throws -> Int {
                let contents = try FileManager.default.contentsOfDirectory(
                    at: root.appendingPathComponent(name), includingPropertiesForKeys: [.fileSizeKey])
                return try contents.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
            }
            let installBytes = try directoryBytes("objects")
            XCTAssertTrue((1...storageBudget).contains(installBytes), "\(slug) stored \(installBytes) B")
            let local = LayeredReaderSession(
                selection: selection, installation: LayeredInstallation(root: root, appVersion: "0.1.0"),
                client: unavailable, appVersion: "0.1.0", source: .offlineReceipt)
            let offlineStart = ProcessInfo.processInfo.systemUptime
            let outline = try await local.outline().volumes
            let first = try await local.page(volume: firstVolume, index: 0)
            let offlineOpen = ms(offlineStart)
            XCTAssertEqual(first.items.first?.canonicalId, exact)
            let volume = try XCTUnwrap(outline.max { $0.hadithCount < $1.hadithCount })
            var turns: [Double] = []
            for index in 0..<min(100, volume.hadithCount) {
                let start = ProcessInfo.processInfo.systemUptime
                let page = try await local.page(volume: volume.volumeId, index: index)
                turns.append(ms(start))
                XCTAssertEqual(page.page, index + 1)
            }
            turns.sort()
            let searchStart = ProcessInfo.processInfo.systemUptime
            let hits = try await local.search("الله", locale: "ar", limit: 25)
            let indexMs = ms(searchStart)
            XCTAssertFalse(hits.isEmpty)
            let searchBytes = try directoryBytes("search-v1/\(slug)")
            XCTAssertTrue((1...(32 * 1024 * 1024)).contains(searchBytes), "\(slug) indexed \(searchBytes) B")
            var warmQueries: [Double] = []
            for _ in 0..<20 {
                let start = ProcessInfo.processInfo.systemUptime
                let same = try await local.search("الله", locale: "ar", limit: 25)
                warmQueries.append(ms(start))
                XCTAssertFalse(same.isEmpty)
            }
            warmQueries.sort()
            let offlineP95 = turns[(turns.count * 95 + 99) / 100 - 1]
            print(
                "HAD73_CORPORA edition=\(slug) count=\(count) first=\(exact) cold=\(coldTimes) warm=\(warmTimes)"
                    + " installMs=\(installMs) installBytes=\(installBytes) offlineOpenMs=\(offlineOpen)"
                    + " turns=\(turns.count) offlineP50=\(turns[turns.count / 2]) offlineP95=\(offlineP95)"
                    + " indexMs=\(indexMs) indexBytes=\(searchBytes) searchWarmP95=\(warmQueries[18])")
        }
    }

    @MainActor
    private func pinnedBukhariEndpoint(locale: String) async throws -> URL {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HAD73_REAL_BUKHARI"] == "1",
            "Requires the owner-local pinned Sunnah.now registry")
        if ProcessInfo.processInfo.environment["HAD73_OWNER_LOCAL_BUKHARI"] == "1" {
            let configured = (Bundle.main.object(forInfoDictionaryKey: "ConvexURL") as? String)
                .flatMap { URL(string: $0) }
            let endpoint = try XCTUnwrap(
                configured.flatMap { LayeredContentClient.hasConfiguredOwnerLocalCapability(for: $0) ? $0 : nil },
                "Use the existing owner-configured Local QA Debug build; no alternate origin is allowed")
            let client = try XCTUnwrap(LayeredContentClient(localAPI: endpoint))
            let selected = try await client.selection(collection: "bukhari", locale: locale)
            let selection = try XCTUnwrap(selected, "Owner-local Bukhari release is not available")
            let base = selection.arabic.manifest
            let translation = selection.translation?.manifest
            let snapshot = "bc965e339462c5a56946c9276f89a5bfbafe704cfa5fbdaf419ccf819f4cdd96"
            guard base.edition.editionId == "sunnah-now-bukhari-ar", base.edition.publisher == "Sunnah.now",
                base.edition.revision == "v0.1.1",
                base.edition.snapshotSHA256 == snapshot, base.passageCount == 7277,
                selection.arabicContentSHA256 == "c0409ad130a59551e017a3983199b93083504ea07cdb5f91628c904245e9a42d",
                locale == "ar"
                    || (translation?.edition.editionId == "sunnah-now-bukhari-en"
                        && translation?.edition.revision == "v0.1.1"
                        && translation?.edition.snapshotSHA256 == snapshot && translation?.passageCount == 7276)
            else { throw PublishedReadingFailure.unverifiedMapping }
            return endpoint
        }
        let port = ProcessInfo.processInfo.environment["HAD73_MULTI_EDITION"] == "1" ? 18762 : 18754
        return try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)"))
    }

    @MainActor
    func testPinnedBukhariWarmsOnlyTheAdjacentEdge() async throws {
        let endpoint = try await pinnedBukhariEndpoint(locale: "ar")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = OfflineStore(
            rootURL: root, chunkDirectory: root.appendingPathComponent("chunks"), layeredLocalAPI: endpoint)
        await store.refreshContentCatalog()
        let client = ConvexClientWithAuth(
            deploymentUrl: endpoint.absoluteString, authProvider: ClerkConvexAuthProvider())
        let reader = ReaderModel(
            convex: client, collectionSlug: "bukhari", collectionName: "Bukhari", language: "ar", isSignedIn: { false })
        reader.offlineStore = store
        reader.start()
        defer { reader.stop() }

        func waitUntil(_ condition: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while !condition(), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertTrue(condition())
        }

        try await waitUntil { reader.currentPageHadiths.first?.canonicalId == "sunnah-now-bukhari-1" }

        func makeDisplayGroup(count: Int) async throws {
            try await waitUntil { reader.translationLayoutSettled }
            if let landing = reader.verticalLanding { reader.acknowledgeVerticalLanding(landing) }
            while reader.currentPageHadiths.count < count {
                let context = try XCTUnwrap(reader.renderedCurrentPage())
                let layout = ReaderPassageWindow.Layout(
                    originRowHeight: 300, contentHeight: Double(reader.currentPageHadiths.count * 300),
                    viewportHeight: 720, width: 320, revision: "real-bukhari-test"
                )
                try await waitUntil {
                    reader.continuationDemand(in: context, layout: layout, channels: reader.readingChannels) != nil
                }
                let demand = try XCTUnwrap(
                    reader.continuationDemand(in: context, layout: layout, channels: reader.readingChannels))
                let previous = reader.currentPageHadiths.count
                await reader.extendReading(
                    demand, in: context, layout: layout,
                    currentLayout: { layout },
                    measure: { probe, _, _, _ in probe.measured(width: 320, height: 300) })
                XCTAssertEqual(reader.currentPageHadiths.count, previous + 1)
                if reader.currentPageHadiths.count != previous + 1 { return }
            }
        }

        func turn(_ direction: ReaderPageTurn, to reference: Int) async throws {
            let expected = "sunnah-now-bukhari-\(reference)"
            try await waitUntil { reader.renderedNeighbor(direction)?.payload.items.first?.canonicalId == expected }
            let prepared = try XCTUnwrap(reader.renderedNeighbor(direction))
            XCTAssertTrue(reader.commitRenderedPage(prepared))
            XCTAssertEqual(reader.currentPageHadiths.first?.canonicalId, expected)
        }

        try await makeDisplayGroup(count: 3)
        XCTAssertEqual(reader.currentPageHadiths.map(\.canonicalId), (1...3).map { "sunnah-now-bukhari-\($0)" })
        try await turn(.next, to: 4)
        try await makeDisplayGroup(count: 2)
        XCTAssertEqual(reader.currentPageHadiths.map(\.canonicalId), (4...5).map { "sunnah-now-bukhari-\($0)" })
        try await turn(.previous, to: 1)
        try await waitUntil { reader.currentPageHadiths.count == 3 }
        XCTAssertEqual(reader.currentPageHadiths.map(\.canonicalId), (1...3).map { "sunnah-now-bukhari-\($0)" })
        try await turn(.next, to: 4)
        try await waitUntil { reader.currentPageHadiths.count == 2 }
        XCTAssertEqual(reader.currentPageHadiths.map(\.canonicalId), (4...5).map { "sunnah-now-bukhari-\($0)" })
        for reference in 6...7 {
            let expected = "sunnah-now-bukhari-\(reference)"
            try await waitUntil { reader.renderedNeighbor(.next)?.payload.items.first?.canonicalId == expected }
            let warmed = try XCTUnwrap(reader.renderedNeighbor(.next))
            XCTAssertTrue(reader.commitRenderedPage(warmed))
            XCTAssertEqual(reader.currentPageHadiths.first?.canonicalId, expected)
        }
        try await waitUntil {
            reader.renderedNeighbor(.next)?.payload.items.first?.canonicalId == "sunnah-now-bukhari-8"
        }
        let next = try XCTUnwrap(reader.renderedNeighbor(.next))
        XCTAssertTrue(reader.commitRenderedPage(next))
        XCTAssertEqual(reader.currentPageHadiths.first?.canonicalId, "sunnah-now-bukhari-8")
        let previous = try XCTUnwrap(reader.renderedNeighbor(.previous))
        XCTAssertTrue(reader.commitRenderedPage(previous))
        XCTAssertEqual(reader.currentPageHadiths.first?.canonicalId, "sunnah-now-bukhari-7")
    }

    @MainActor
    func testPinnedBukhariPreloadsBothExactPublishedNeighborReceipts() async throws {
        let endpoint = try await pinnedBukhariEndpoint(locale: "en")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let key = PublishedReadingProfile.key(reference: LibraryEditionGroup.workID(for: "bukhari"), subject: nil)
        let defaults = UserDefaults.standard
        let previousProfile = defaults.data(forKey: key)
        defaults.removeObject(forKey: key)
        defer { defaults.set(previousProfile, forKey: key) }
        let store = OfflineStore(
            rootURL: root, chunkDirectory: root.appendingPathComponent("chunks"), layeredLocalAPI: endpoint)
        await store.refreshContentCatalog()
        let reader = ReaderModel(
            convex: ConvexClientWithAuth(
                deploymentUrl: endpoint.absoluteString, authProvider: ClerkConvexAuthProvider()),
            collectionSlug: "bukhari", collectionName: "Bukhari", language: "en", isSignedIn: { false },
            openVolumeId: "volume-2")
        reader.offlineStore = store
        reader.start()
        defer { reader.stop() }

        func waitUntil(_ condition: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while !condition(), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertTrue(condition())
        }
        func preview(_ direction: ReaderPageTurn) -> (ReaderModel.RenderedPageContext, ReaderTranslation)? {
            guard let context = reader.renderedNeighbor(direction), let row = context.payload.items.first,
                let publication = reader.preparedReadingPublication(for: row, in: context),
                case .loaded(let text)? = publication.translation
            else { return nil }
            return (context, text)
        }
        func assertCommitted(_ context: ReaderModel.RenderedPageContext, text: ReaderTranslation) throws {
            XCTAssertTrue(reader.commitRenderedPage(context))
            let row = try XCTUnwrap(reader.currentPageHadiths.first)
            XCTAssertEqual(row.canonicalId, context.payload.items.first?.canonicalId)
            guard case .loaded(let shown)? = reader.translations[row.internalId] else {
                return XCTFail("The committed first frame did not reuse its verified publisher receipt")
            }
            XCTAssertEqual(shown.translationId, text.translationId)
            XCTAssertEqual(shown.translation, text.translation)
            XCTAssertNil(reader.pendingTurn)
        }

        // Not every fixture registers legacy numeric aliases. Enter the actual
        // source volume and step through its canonical ids instead of assuming one.
        try await waitUntil { reader.currentPageHadiths.first?.canonicalId == "sunnah-now-bukhari-8" }
        for reference in 9...14 {
            let expected = "sunnah-now-bukhari-\(reference)"
            try await waitUntil { reader.renderedNeighbor(.next)?.payload.items.first?.canonicalId == expected }
            let neighbor = try XCTUnwrap(reader.renderedNeighbor(.next))
            XCTAssertTrue(reader.commitRenderedPage(neighbor))
            XCTAssertEqual(reader.currentPageHadiths.first?.canonicalId, expected)
        }
        try await waitUntil {
            reader.currentPageHadiths.first?.canonicalId == "sunnah-now-bukhari-14"
                && reader.translationLayoutSettled
        }
        try await waitUntil { preview(.previous) != nil && preview(.next) != nil }
        let previous = try XCTUnwrap(preview(.previous))
        let next = try XCTUnwrap(preview(.next))
        XCTAssertEqual(previous.0.payload.items.first?.canonicalId, "sunnah-now-bukhari-13")
        XCTAssertEqual(next.0.payload.items.first?.canonicalId, "sunnah-now-bukhari-15")
        try assertCommitted(next.0, text: next.1)
        try await waitUntil { preview(.previous) != nil }
        let back = try XCTUnwrap(preview(.previous))
        XCTAssertEqual(back.0.payload.items.first?.canonicalId, "sunnah-now-bukhari-14")
        try assertCommitted(back.0, text: back.1)
    }

    func testOfflineReceiptFallbackRequiresAConnectivityFailure() {
        XCTAssertTrue(isLayeredNetworkUnavailable(URLError(.notConnectedToInternet)))
        XCTAssertTrue(isLayeredNetworkUnavailable(URLError(.cannotConnectToHost)))
        XCTAssertFalse(isLayeredNetworkUnavailable(OfflineDownloadError.httpStatus(403)))
        XCTAssertFalse(isLayeredNetworkUnavailable(URLError(.secureConnectionFailed)))
        XCTAssertFalse(isLayeredNetworkUnavailable(CancellationError()))
    }

    func testLayeredRootIsExcludedFromBackupBeforeWritingCatalog() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? manager.removeItem(at: root) }
        try LayeredInstallation.prepareRoot(root, fileManager: manager)
        XCTAssertEqual(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testReaderKeepsLongPublisherAssessmentsWithoutNormalizingThem() throws {
        let label = String(repeating: "نص ", count: 60)
        let source = "https://example.invalid/assessment"
        let row = """
            {"canonicalId":"sample","sourceRecordId":"1","text":"نص","bookId":"book",
             "grades":[],"printedNumbers":[],"publisherDetails":{"title":"","explanation":"",
             "gradeLabel":"\(label)","sourceUrl":"\(source)","attribution":"credit","categories":[]}}
            """
        func decode(_ json: String) throws -> LayeredPassage {
            try JSONDecoder().decode(LayeredPassage.self, from: Data(json.utf8))
        }
        let passage = try decode(row)
        let expected = LayeredPassage.Grade(grade: "unknown", label: label, authority: "Publisher", sourceUrl: source)
        XCTAssertEqual(passage.readerGrades(publisher: "Publisher"), [expected])
        XCTAssertEqual(passage.grades, [])
        XCTAssertTrue(passage.readerGrades(publisher: " ").isEmpty)
        for invalid in [
            row.replacingOccurrences(of: source, with: "http://example.invalid"),
            row.replacingOccurrences(of: label, with: " "),
            row.replacingOccurrences(of: #""grades":[],"#, with: ""),
        ] {
            XCTAssertTrue(try decode(invalid).readerGrades(publisher: "Publisher").isEmpty)
        }
    }

    func testVerifiedRangeSeparatesRepeatedAndUnnumberedPassages() throws {
        let repeated = """
            {"canonicalId":"passage-a","sourceRecordId":"edition-a","text":"ص", "bookId":"book-1",
            "grades":[],"printedNumbers":[{"scheme":"print","label":"7"}]}
            """
        let duplicate = repeated.replacingOccurrences(of: "passage-a", with: "passage-b")
            .replacingOccurrences(of: "edition-a", with: "edition-b")
        let unnumbered = """
            {"canonicalId":"passage-c","sourceRecordId":"edition-c","text":"نص", "bookId":"book-1",
            "grades":[],"printedNumbers":[],
            "publisherDetails":{"title":"العنوان","explanation":"شرح","gradeLabel":"صحيح",
            "attribution":"الناشر","sourceOrder":3,"hints":"[\\"\\\\u5b66\\\\u3073\\"]","wordMeanings":"[{\\"word\\":\\"لفظ\\",\\"meaning\\":\\"معنى\\"}]",
            "categories":[{"id":4,"title":"باب","parentId":2}]}}
            """
        let pack = Data("[\(repeated),\(duplicate),\(unnumbered)]".utf8)
        let index = try indexData([repeated, duplicate, unnumbered])
        let shard = LayeredManifest.PassageShard(
            volumeId: "vol-2", count: 3, index: receipt(index), pack: receipt(pack),
            firstPosition: 1, arabicIndexSHA256: nil
        )

        let entries = try LayeredContent.index(index, shard: shard)
        let passages = try entries.enumerated().map {
            try LayeredContent.passage(pack, entry: $0.element, endOfPack: $0.offset == 2, isArabic: true)
        }
        XCTAssertEqual(passages.map(\.canonicalId), ["passage-a", "passage-b", "passage-c"])
        XCTAssertEqual(passages.flatMap(\.printedNumbers).map(\.label), ["7", "7"])
        XCTAssertTrue(passages.allSatisfy { $0.grades?.isEmpty == true })
        XCTAssertNil(passages[0].publisherDetails)
        XCTAssertEqual(passages[2].publisherDetails?.sourceLines, ["صحيح", "الناشر", "شرح", "学び", "لفظ — معنى"])
        XCTAssertEqual(passages[2].publisherDetails?.categories.first?.parentId, 2)
        XCTAssertThrowsError(try LayeredContent.index(index.dropLast(), shard: shard))

        var corrupt = pack
        corrupt[entries[1].offset + 5] ^= 1
        XCTAssertThrowsError(try LayeredContent.passage(corrupt, entry: entries[1], endOfPack: false, isArabic: true))
    }

    func testSourceOrderArabicManifestRetainsPublisherOrderDeclaration() throws {
        let digest = String(repeating: "a", count: 64)
        let artifact = #"{"sha256":"\#(digest)","byteSize":1}"#
        let payload = #"""
            {"format":"hadithly-offline-manifest","schemaVersion":3,"kind":"base",
              "collectionId":"source-order","collectionName":"Synthetic source order","locale":"ar",
              "edition":{"editionId":"sample","publisher":"Synthetic publisher","revision":"1",
                "sourceUrl":"https://example.invalid/edition","snapshotSHA256":"\#(digest)"},
              "minAppVersion":"0.1.0","passageCount":3,"passageOrder":"source",
              "license":{"sourceKey":"synthetic","sourceName":"Synthetic publisher",
                "sourceUrl":"https://example.invalid/terms","terms":{"kind":"verified",
                  "licenseName":"Synthetic fixture","licenseUrl":"https://example.invalid/terms",
                  "permitsDisplay":true,"permitsRedistribution":true,
                  "permitsOfflineDistribution":true,"verifiedAt":1}},
              "outline":[{"volumeId":"volume-1","count":3,"object":\#(artifact)}],
              "shards":[{"volumeId":"volume-1","count":3,"firstPosition":1,
                "index":\#(artifact),"pack":\#(artifact)}]}
            """#

        let manifest = try JSONDecoder().decode(LayeredManifest.self, from: Data(payload.utf8))
        try manifest.validate(collection: "source-order", appVersion: "0.1.0")
        let encoded = try JSONEncoder().encode(manifest)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(fields["passageOrder"] as? String, "source")
    }

    func testOfflineGrantDeadlineIsExclusive() {
        let access = LayeredAccess(manifestSHA256: String(repeating: "a", count: 64), expiresAt: 2000)
        XCTAssertTrue(access.allowsReading(at: Date(timeIntervalSince1970: 1)))
        XCTAssertFalse(access.allowsReading(at: Date(timeIntervalSince1970: 2)))
    }

    private func indexData(_ rows: [String]) throws -> Data {
        var offset = 1
        let entries: [[String: Any]] = rows.enumerated().map { index, row in
            let bytes = Data(row.utf8)
            let entry: [String: Any] = [
                "canonicalId": ["passage-a", "passage-b", "passage-c"][index],
                "offset": offset, "byteSize": bytes.count, "sha256": LayeredContent.digest(bytes),
            ]
            offset += bytes.count + 1
            return entry
        }
        return try JSONSerialization.data(withJSONObject: entries)
    }

    private func receipt(_ bytes: Data) -> LayeredArtifact {
        LayeredArtifact(sha256: LayeredContent.digest(bytes), byteSize: bytes.count)
    }
}

extension LayeredContentTests {
    @MainActor
    func testFindsLayeredCatalogWhenTheLegacyManifestIsUnavailable() async throws {
        let url = try fixtureURL()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = OfflineStore(
            rootURL: root, manifestProvider: { _ in throw URLError(.badServerResponse) }, layeredLocalAPI: url)

        await store.refresh(translationLocale: "en")

        XCTAssertTrue(store.isLayeredCollection("synthetic-corpus"))
    }

    @MainActor
    func testColdCanonicalLinkAndDailyRequireExactProtectedInstalledAliases() async throws {
        let url = try fixtureURL()
        let fixture = try XCTUnwrap(LayeredContentClient(localAPI: url))
        let slug = "synthetic-corpus"
        let source = try await fixture.selection(collection: slug, locale: "ar")
        let original = try XCTUnwrap(source)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let endpoint = try XCTUnwrap(URL(string: "https://had-cold-link.convex.cloud"))
        let subject = "owner-fixture"
        let accountRoot = root.appendingPathComponent("layered")
            .appendingPathComponent(LayeredContent.digest(Data((endpoint.absoluteString + "|" + subject).utf8)))
        let protectedAccess = LayeredAccess(
            manifestSHA256: original.arabic.access.manifestSHA256,
            expiresAt: original.arabic.access.expiresAt, protectedAccountSubject: subject
        )
        let installed = LayeredSelection(
            arabic: AuthorizedLayer(manifest: original.arabic.manifest, access: protectedAccess),
            arabicContentSHA256: original.arabicContentSHA256, translation: nil, artifactPath: original.artifactPath
        )
        let installer = LayeredInstallation(root: accountRoot, appVersion: "0.1.0")
        try await installer.install(
            installed, locale: "ar",
            fetch: { receipt, _, _ in
                try await fixture.artifact(receipt, arabic: original.arabic.access, layer: original.arabic.access)
            },
            check: { _, _ in LayeredInstalledAccess(arabic: protectedAccess, translation: nil) },
            reviews: fixture.reviewedAliases
        )
        let store = OfflineStore(rootURL: root, layeredHostedAPI: endpoint) {
            .init(
                sessionID: "owner-session", subject: subject, isCurrent: { true },
                token: {
                    throw URLError(.notConnectedToInternet)
                })
        }
        store.layeredAccountChanged()
        XCTAssertFalse(store.isLayeredCollection(slug))
        XCTAssertFalse(store.permitsLocalLayeredDiscovery)
        let expected = try await fixture.locate(
            arabicDigest: installed.arabic.access.manifestSHA256,
            target: [
                "kind": "legacy", "provider": "sunnah_now", "collectionSlug": slug, "providerHadithId": "7",
            ])
        let exact = try XCTUnwrap(expected)
        let routerLink = try XCTUnwrap(
            CanonicalHadithLink.parse(
                XCTUnwrap(URL(string: "https://hadithly.app/hadith/\(slug)/7"))
            ))
        let target = ReaderOpenTarget.link(routerLink)
        let disconnected = "http://127.0.0.1:65534"
        let reader = ReaderModel(
            convex: ConvexClientWithAuth(deploymentUrl: disconnected, authProvider: ClerkConvexAuthProvider()),
            collectionSlug: target.slug, collectionName: target.name, language: "ar", isSignedIn: { true },
            openHadithNumber: target.hadithNumber, targetSource: target.source
        )
        reader.offlineStore = store
        reader.offlineProbeBaseURL = URL(string: disconnected)
        reader.start()
        defer { reader.stop() }
        let deadline = ContinuousClock.now + .seconds(5)
        while reader.phase == .loadingOutline, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertEqual(reader.phase, .reading)
        XCTAssertEqual(reader.currentPageHadiths.first?.canonicalId, exact.canonicalId)
        XCTAssertEqual(reader.currentPageHadiths.first?.layeredLegacyAnchor, exact.legacyAnchor)

        let shared = try XCTUnwrap(ReaderShare.canonicalURL(for: XCTUnwrap(reader.currentPageHadiths.first)))
        XCTAssertEqual(shared.absoluteString, "https://hadithly.app/hadith/sunnah_now/\(slug)/7")

        func openDaily(_ provider: String, sharedURL: URL? = nil) async throws -> ReaderModel {
            let target = DailyReaderTarget(
                canonicalId: "\(provider):\(slug):7",
                reference: .init(provider: provider, collectionSlug: slug, providerHadithId: "7"))
            let link = try sharedURL.map { try XCTUnwrap(CanonicalHadithLink.parse($0)) }
            let daily = ReaderModel(
                convex: ConvexClientWithAuth(deploymentUrl: disconnected, authProvider: ClerkConvexAuthProvider()),
                collectionSlug: slug, collectionName: slug, language: "ar", isSignedIn: { true },
                openHadithNumber: "7", targetSource: link?.readerSource ?? .today)
            daily.dailyTarget = link == nil ? target : link?.dailyTarget
            daily.offlineStore = store
            daily.offlineProbeBaseURL = URL(string: disconnected)
            daily.start()
            let deadline = ContinuousClock.now + .seconds(5)
            while daily.phase == .loadingOutline, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            return daily
        }

        let fromShare = try await openDaily("sunnah_now", sharedURL: shared)
        defer { fromShare.stop() }
        XCTAssertEqual(fromShare.currentPageHadiths.first?.canonicalId, exact.canonicalId)
        let wrongURL = try XCTUnwrap(URL(string: "https://hadithly.app/hadith/sunnah_com/\(slug)/7"))
        let missing = try await openDaily("sunnah_com", sharedURL: wrongURL)
        defer { missing.stop() }
        XCTAssertEqual(missing.phase, .failed(.page))
        XCTAssertTrue(missing.currentPageHadiths.isEmpty)

        let daily = try await openDaily("sunnah_now")
        defer { daily.stop() }
        XCTAssertEqual(daily.phase, .reading)
        XCTAssertEqual(daily.currentPageHadiths.first?.canonicalId, exact.canonicalId)
        XCTAssertEqual(daily.currentPageHadiths.first?.layeredArabicIndexSHA256, exact.indexSHA256)
        XCTAssertEqual(daily.currentPageHadiths.first?.layeredLegacyAnchor, exact.legacyAnchor)
        let sameNumberWrongProvider = try await openDaily("other_provider")
        defer { sameNumberWrongProvider.stop() }
        XCTAssertEqual(sameNumberWrongProvider.phase, .failed(.page))
        XCTAssertTrue(sameNumberWrongProvider.currentPageHadiths.isEmpty)

        let other = OfflineStore(rootURL: root, layeredHostedAPI: endpoint) {
            .init(
                sessionID: "other-session", subject: "other-fixture", isCurrent: { true },
                token: {
                    XCTFail("Installed-only lookup must not fetch another account's catalog")
                    return nil
                })
        }
        let forbidden = try await other.openLayeredReader(slug, locale: "ar", installedOnly: true)
        XCTAssertNil(forbidden)
    }

    func testReopensARealSamtCanonicalPositionWithoutNetwork() async throws {
        guard ProcessInfo.processInfo.environment["HAD66_REAL_SAMT"] == "1" else {
            throw XCTSkip("Requires the pinned local Samt Muwatta edition")
        }
        let client = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:18756")))
        let disconnected = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:65534")))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let selected = try await client.selection(collection: "samt-muwatta-malik", locale: "ar")
        let selection = try XCTUnwrap(selected)
        XCTAssertEqual(selection.arabic.manifest.passageCount, 1_903)
        let installation = LayeredInstallation(root: root, appVersion: "0.1.0")
        try await installation.install(
            selection, locale: "ar", fetch: client.artifact, check: client.check, reviews: client.reviewedAliases)
        let initial = LayeredReaderSession(
            selection: selection, installation: installation, client: client, appVersion: "0.1.0")
        let read = try await initial.page(volume: "volume-2", index: 1)
        let passage = try XCTUnwrap(read.items.first)
        XCTAssertNil(passage.layeredLegacyAnchor)

        let reopened = LayeredReaderSession(
            selection: selection, installation: LayeredInstallation(root: root, appVersion: "0.1.0"),
            client: disconnected, appVersion: "0.1.0", source: .offlineReceipt)
        let found = try await reopened.location(
            target: ["canonicalId": passage.canonicalId], volumeHint: passage.volumeId)
        let target = try XCTUnwrap(found)
        XCTAssertEqual(target.volumeId, "volume-2")
        let page = try await reopened.page(volume: target.volumeId, index: 0, target: target)
        XCTAssertEqual(page.items.first?.canonicalId, passage.canonicalId)
        let unknown = try await reopened.location(
            target: ["canonicalId": "unknown-canonical-id"], volumeHint: target.volumeId)
        XCTAssertNil(unknown)
    }

    func testReaderUsesOnlyAnUnambiguousEditionNumber() {
        func number(_ values: (String, String)...) -> String? {
            let numbers = values.map { LayeredPassage.PrintedNumber(scheme: $0.0, label: $0.1) }
            return LayeredPassage(
                canonicalId: "sample", sourceRecordId: "source", text: "نص", printedNumbers: numbers,
                bookId: nil, chapterId: nil, grades: nil, publisherDetails: nil
            ).primaryPrintedNumber
        }
        XCTAssertEqual(number(("fawaz", "1"), ("fawaz-arabic", "1"), ("fawaz-book-1", "1")), "1")
        XCTAssertEqual(number(("fawaz-book-2", "1"), ("fawaz", "8"), ("fawaz-arabic", "8")), "8")
        XCTAssertEqual(number(("fawaz", "8"), ("fawaz", "8")), "8")
        XCTAssertNil(number(("fawaz", "8"), ("sunnah-now", "8")))
        XCTAssertEqual(number(("sunnah-now", "0")), "0")
        XCTAssertEqual(number(("sunnah-com", "12a"), ("sunnah-com-book", "1")), "12a")
        XCTAssertEqual(number(("sunnah-com", "003"), ("sunnah-com", "003")), "003")
        XCTAssertNil(number(("sunnah-com", "12a"), ("sunnah-now", "12a")))
        XCTAssertNil(number(("sunnah-com", "12a"), ("sunnah-com", "12b")))
        XCTAssertNil(number(("sunnah-com-book", "1")))
        XCTAssertEqual(number(("hadeethenc", "1751")), "1751")
        XCTAssertEqual(number(("turath-index", "2"), ("mukhtasar-print", "005.1")), "005.1")
        XCTAssertNil(number(("tajrid-print", "1"), ("tajrid-print", "2")))
        XCTAssertNil(number(("fawaz-book-2", "1")))
        XCTAssertNil(number())
    }

    func testReadsInstallsAndReopensTheIsolatedSyntheticCorpus() async throws {
        let url = try fixtureURL()
        let client = try XCTUnwrap(LayeredContentClient(localAPI: url))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let first = try await client.catalog(after: nil)
        XCTAssertTrue(first.items.isEmpty)
        let second = try await client.catalog(after: XCTUnwrap(first.next))
        XCTAssertEqual(second.items.map(\.collectionId), ["synthetic-corpus"])
        let slug = try XCTUnwrap(second.items.first?.collectionId)
        let installation = LayeredInstallation(root: root, appVersion: "0.1.0")
        let began = ProcessInfo.processInfo.systemUptime
        let selected = try await client.selection(collection: slug, locale: "en")
        let english = try XCTUnwrap(selected)
        let session = LayeredReaderSession(
            selection: english, installation: installation, client: client, appVersion: "0.1.0")
        let outline = try await session.outline()
        XCTAssertEqual(outline.volumes.map(\.volumeId), ["volume-1", "volume-2"])
        let start = try await session.page(volume: "volume-1", index: 0)
        let coldMilliseconds = elapsed(since: began)
        let firstHadith = try XCTUnwrap(start.items.first)
        XCTAssertEqual(firstHadith.authenticity.normalizedGrade, "hasan")
        let secondHadith = try await session.page(volume: "volume-1", index: 1).items.first
        XCTAssertNil(secondHadith?.authenticity.normalizedGrade)
        XCTAssertEqual(firstHadith.referenceDisplay, secondHadith?.referenceDisplay)
        let unnumbered = try await session.page(volume: "volume-1", index: 2).items.first
        XCTAssertEqual(unnumbered?.referenceDisplay, "Synthetic corpus")
        let absent = try await session.translation(for: firstHadith, locale: "en")
        XCTAssertNil(absent)
        let translated = try await session.page(volume: "volume-1", index: 4).items
        let translation = try await session.translation(for: XCTUnwrap(translated.first), locale: "en")
        XCTAssertTrue(try XCTUnwrap(translation?.translation).hasPrefix("Synthetic en"))

        let address = [
            "kind": "legacy", "provider": "sunnah_now", "collectionSlug": slug, "providerHadithId": "7",
        ]
        let legacy = try await client.locate(arabicDigest: english.arabic.access.manifestSHA256, target: address)
        let target = try XCTUnwrap(legacy)
        XCTAssertEqual(target.volumeId, "volume-2")
        XCTAssertNotNil(target.savedHadithId)
        let linked = try await session.page(volume: "volume-2", index: 0, target: target)
        XCTAssertEqual(linked.items.first?.canonicalId, target.canonicalId)
        let onlineContents = try await session.contents(volume: "volume-2")
        XCTAssertEqual(onlineContents.map(\.hadithCount), [3_638, 0, 3_638])
        XCTAssertEqual(onlineContents.last?.firstProviderHadithId, target.canonicalId)
        XCTAssertNil(firstHadith.layeredLegacyAnchor)

        let incompatible = try await client.selection(
            collection: slug, locale: "en", expectedArabicDigest: String(repeating: "0", count: 64))
        XCTAssertNil(incompatible)
        let lowSpace = LayeredInstallation(
            root: root.appendingPathComponent("low-space"),
            appVersion: "0.1.0", availableBytes: { _ in 1 })
        do {
            try await lowSpace.install(
                english, locale: "en",
                fetch: { _, _, _ in
                    XCTFail("Low-space install requested an artifact")
                    throw LayeredContentError.invalidArtifact
                }, check: client.check)
            XCTFail("Low-space install activated")
        } catch LayeredInstallation.Failure.insufficientSpace {}
        let lowSpaceActive = try await lowSpace.active(collection: slug, locale: "en")
        XCTAssertNil(lowSpaceActive)

        let englishMeasure = DownloadMeasure()
        let englishTime = try await install(
            english, locale: "en", using: client, in: installation, measure: englishMeasure)
        let firstMeasurement = await englishMeasure.result
        XCTAssertEqual(firstMeasurement.requests, 66)
        let progress = await englishMeasure.progress
        let fractions = progress.compactMap { status -> Double? in
            if case .downloading(let fraction) = status { return fraction }
            return nil
        }
        XCTAssertEqual(fractions.count, firstMeasurement.requests + 1)
        XCTAssertEqual(fractions.first, 0)
        XCTAssertEqual(fractions.last, 1)
        XCTAssertTrue(zip(fractions, fractions.dropFirst()).allSatisfy { $0.0 < $0.1 })
        XCTAssertEqual(progress.last, .verifying)

        let selectedRussian = try await client.selection(
            collection: slug, locale: "ru", expectedArabicDigest: english.arabicContentSHA256)
        let russian = try XCTUnwrap(selectedRussian)
        do {
            try await installation.install(
                russian, locale: "ru",
                fetch: { _, _, _ in
                    throw CancellationError()
                }, check: client.check)
            XCTFail("Interrupted release activated")
        } catch is CancellationError {
            let previous = try await installation.active(collection: slug, locale: "en")
            XCTAssertEqual(previous?.translation?.access.manifestSHA256, english.translation?.access.manifestSHA256)
            let notInstalled = try await installation.active(collection: slug, locale: "ru")
            XCTAssertNil(notInstalled?.translation)
        }

        do {
            try await installation.install(russian, locale: "ru", fetch: { _, _, _ in Data([0]) }, check: client.check)
            XCTFail("Corrupt artifact activated")
        } catch LayeredContentError.invalidArtifact {
            let retained = try await installation.active(collection: slug, locale: "en")
            XCTAssertEqual(retained?.translation?.access.manifestSHA256, english.translation?.access.manifestSHA256)
        }
        let firstRussianShard = try XCTUnwrap(russian.translation?.manifest.shards.first)
        let retainedPack = root.appendingPathComponent("objects/\(firstRussianShard.pack.sha256)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: retainedPack.path))
        do {
            try await installation.install(
                russian, locale: "ru",
                fetch: { receipt, base, layer in
                    if receipt == firstRussianShard.index {
                        let deadline = ContinuousClock.now + .seconds(5)
                        while !FileManager.default.fileExists(atPath: retainedPack.path),
                            ContinuousClock.now < deadline
                        {
                            try await Task.sleep(for: .milliseconds(10))
                        }
                        XCTAssertTrue(FileManager.default.fileExists(atPath: retainedPack.path))
                        throw CancellationError()
                    }
                    XCTAssertEqual(receipt, firstRussianShard.pack)
                    return try await client.artifact(receipt, arabic: base, layer: layer)
                }, check: client.check)
            XCTFail("Interrupted index activated a new release")
        } catch is CancellationError {
            try firstRussianShard.pack.verify(Data(contentsOf: retainedPack))
            let englishStillActive = try await installation.active(collection: slug, locale: "en")
            XCTAssertEqual(
                englishStillActive?.translation?.access.manifestSHA256, english.translation?.access.manifestSHA256)
            let russianStillMissing = try await installation.active(collection: slug, locale: "ru")
            XCTAssertNil(russianStillMissing?.translation)
        }
        let russianMeasure = DownloadMeasure()
        let russianTime = try await install(
            russian, locale: "ru", using: client, in: installation, measure: russianMeasure)
        let secondMeasurement = await russianMeasure.result
        XCTAssertEqual(secondMeasurement.requests, 31)
        XCTAssertFalse(secondMeasurement.layers.contains(english.arabic.access.manifestSHA256))

        let reopened = LayeredInstallation(root: root, appVersion: "0.1.0")
        let disconnected = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:65534")))
        let retained = try await reopened.active(collection: slug, locale: "ru")
        let local = LayeredReaderSession(
            selection: try XCTUnwrap(retained), installation: reopened, client: disconnected, appVersion: "0.1.0",
            source: .offlineReceipt
        )
        let offlineBegan = ProcessInfo.processInfo.systemUptime
        _ = try await local.outline()
        let offline = try await local.page(volume: "volume-1", index: 0)
        let offlineMilliseconds = elapsed(since: offlineBegan)
        XCTAssertEqual(offline.items.first?.canonicalId, firstHadith.canonicalId)
        var turns: [Int] = []
        for page in 1...10 {
            let swipe = ProcessInfo.processInfo.systemUptime
            _ = try await local.page(volume: "volume-1", index: page)
            turns.append(elapsed(since: swipe))
        }
        turns.sort()
        let contents = try await local.contents(volume: "volume-2")
        XCTAssertEqual(contents.map(\.title), ["Source book", "Empty chapter", "Chapter with records"])
        XCTAssertEqual(contents.map(\.hadithCount), onlineContents.map(\.hadithCount))
        XCTAssertEqual(contents[1].hadithCount, 0)
        XCTAssertEqual(contents.last?.firstProviderHadithId, target.canonicalId)
        let offlineOrdinary = try await local.page(volume: "volume-2", index: 0).items.first
        XCTAssertEqual(offlineOrdinary?._id, target.savedHadithId)
        XCTAssertEqual(offlineOrdinary?.layeredLegacyAnchor, target.legacyAnchor)
        let located = try await local.location(target: address)
        let offlineExact = try await local.page(volume: "volume-2", index: 0, target: XCTUnwrap(located))
        XCTAssertEqual(offlineExact.items.first?.canonicalId, target.canonicalId)
        let canonical = try await session.location(target: ["canonicalId": target.canonicalId])
        XCTAssertEqual(canonical?.savedHadithId, target.savedHadithId)
        let ordinary = try await session.page(volume: "volume-2", index: 0).items.first
        XCTAssertEqual(ordinary?.layeredLegacyAnchor, target.legacyAnchor)
        let russianPassage = try await local.page(volume: "volume-1", index: 16)
        let russianTranslation = try await local.translation(for: XCTUnwrap(russianPassage.items.first), locale: "ru")
        XCTAssertTrue(try XCTUnwrap(russianTranslation?.translation).hasPrefix("Synthetic ru"))
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey])
        let retainedBytes =
            (files?.allObjects.compactMap {
                ($0 as? URL).flatMap {
                    try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize
                }
            } ?? []).reduce(0, +)
        print(
            "HAD66_NATIVE ios coldMs=\(coldMilliseconds) offlineMs=\(offlineMilliseconds) "
                + "turnP50Ms=\(turns[4]) turnP95Ms=\(turns[9]) englishBytes=\(firstMeasurement.bytes) englishRequests=66 "
                + "englishInstallMs=\(englishTime) russianBytes=\(secondMeasurement.bytes) russianRequests=32 "
                + "russianInstallMs=\(russianTime) retainedBytes=\(retainedBytes)")
        let originalPack = try XCTUnwrap(english.translation)
        let correctedAccess = LayeredAccess(
            manifestSHA256: String(repeating: "1", count: 64), expiresAt: originalPack.access.expiresAt)
        let correctedArabic = LayeredAccess(
            manifestSHA256: String(repeating: "2", count: 64), expiresAt: english.arabic.access.expiresAt)
        let corrected = LayeredSelection(
            arabic: AuthorizedLayer(manifest: english.arabic.manifest, access: correctedArabic),
            arabicContentSHA256: english.arabicContentSHA256,
            translation: AuthorizedLayer(manifest: originalPack.manifest, access: correctedAccess),
            artifactPath: english.artifactPath)
        try await reopened.install(
            corrected, locale: "en",
            fetch: { _, _, _ in
                XCTFail("The test correction reuses its unchanged artifacts")
                throw LayeredContentError.invalidArtifact
            },
            check: { _, _ in
                LayeredInstalledAccess(arabic: correctedArabic, translation: correctedAccess)
            })
        _ = try await reopened.recordAuthorization(
            collection: slug, locale: "ru", arabicDigest: english.arabic.access.manifestSHA256,
            translationDigest: russian.translation?.access.manifestSHA256,
            access: LayeredInstalledAccess(arabic: english.arabic.access, translation: nil))
        let filtered = try await reopened.active(collection: slug, locale: "ru")
        XCTAssertNotNil(filtered)
        XCTAssertNil(filtered?.translation)
        let rolledBack = try await reopened.rollback(collection: slug, locale: "en", check: client.check)
        XCTAssertTrue(rolledBack)
        let afterRollback = try await reopened.active(collection: slug, locale: "ru")
        XCTAssertNotNil(afterRollback)
        XCTAssertNil(afterRollback?.translation)
        let denied = try await reopened.reauthorize(collection: slug, locale: "ru") { _, _ in nil }
        XCTAssertNil(denied)
        let deniedArabic = try await reopened.active(collection: slug, locale: "en")
        XCTAssertNil(deniedArabic)
    }

    private func elapsed(since start: Double) -> Int {
        Int((ProcessInfo.processInfo.systemUptime - start) * 1_000)
    }

    private func fixtureURL() throws -> URL {
        let value =
            ProcessInfo.processInfo.environment["HAD66_NATIVE_TEST_URL"]
            ?? Bundle.main.object(forInfoDictionaryKey: "ConvexURL") as? String
        try XCTSkipUnless(value == "http://127.0.0.1:18740", "Requires the isolated schema 3 fixture")
        return try XCTUnwrap(value.flatMap(URL.init(string:)))
    }

    private actor DownloadMeasure {
        private(set) var result = (requests: 0, bytes: 0, layers: Set<String>())
        private(set) var progress: [OfflineCollectionStatus] = []

        func recordProgress(_ status: OfflineCollectionStatus) { progress.append(status) }

        func record(_ bytes: Int, digest: String) {
            result.requests += 1
            result.bytes += bytes
            result.layers.insert(digest)
        }
    }

    private func install(
        _ selection: LayeredSelection, locale: String, using client: LayeredContentClient,
        in installation: LayeredInstallation, measure: DownloadMeasure
    ) async throws -> Int {
        let start = ProcessInfo.processInfo.systemUptime
        try await installation.install(
            selection, locale: locale,
            fetch: { receipt, arabic, layer in
                let bytes = try await client.artifact(receipt, arabic: arabic, layer: layer)
                await measure.record(bytes.count, digest: layer.manifestSHA256)
                return bytes
            }, check: client.check, reviews: client.reviewedAliases,
            report: { status in await measure.recordProgress(status) })
        return elapsed(since: start)
    }
}

private actor InstallAttemptCounter {
    private var count = 0
    func next() -> Int {
        count += 1
        return count
    }
}

private actor InstallTokenLatch {
    private var released = false
    private var waiter: CheckedContinuation<Void, Never>?

    func wait() async {
        guard !released else { return }
        await withCheckedContinuation { waiter = $0 }
    }

    func release() {
        released = true
        waiter?.resume()
        waiter = nil
    }
}

final class GuestLayeredReadingPositionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_900_000_000)

    func testGuardsExactInstalledEditionAndPassage() throws {
        let base = layer("ar", digest: "a")
        let russian = layer("ru", digest: "b")
        let receipt = position(base, russian)
        XCTAssertTrue(receipt.matches(selection(base, russian), now: now))
        XCTAssertFalse(receipt.matches(selection(base, nil), now: now))
        XCTAssertFalse(receipt.matches(selection(base, layer("ru", digest: "c")), now: now))
        XCTAssertFalse(receipt.matches(selection(layer("ar", digest: "e"), russian), now: now))
        XCTAssertFalse(receipt.matches(selection(base, layer("ru", digest: "b", owner: "test-account")), now: now))
        XCTAssertFalse(receipt.matches(selection(base, russian), now: now.addingTimeInterval(120)))
        XCTAssertFalse(receipt.matches(selection(base, russian, content: String(repeating: "4", count: 64)), now: now))
        let valid = LayeredPassageLocation(
            canonicalId: receipt.canonicalID, shard: 0, row: 0, indexSHA256: receipt.indexDigest,
            volumeId: receipt.volumeID, savedHadithId: nil)
        let moved = LayeredPassageLocation(
            canonicalId: receipt.canonicalID, shard: 0, row: 0, indexSHA256: String(repeating: "1", count: 64),
            volumeId: receipt.volumeID, savedHadithId: nil)
        XCTAssertTrue(receipt.matches(valid))
        XCTAssertFalse(receipt.matches(moved))
        XCTAssertEqual(
            try JSONDecoder().decode(
                GuestLayeredReadingPosition.self, from: JSONEncoder().encode(receipt)), receipt)
    }

    func testPublisherTopicScopeBindsBothInstalledManifestsAndLocale() {
        let arabic = layer("ar", digest: "a", publisher: "HadeethEnc.com")
        let english = layer("en", digest: "b", publisher: "HadeethEnc.com")
        let replacement = layer("en", digest: "c", publisher: "HadeethEnc.com")
        let foreign = layer("en", digest: "b")
        let epoch = UUID()
        let scope = InstalledPublisherTopics.Scope(
            collection: "test-work", arabicDigest: arabic.access.manifestSHA256, locale: "en",
            topicDigest: english.access.manifestSHA256, accountEpoch: epoch)
        XCTAssertEqual(scope.layer(in: selection(arabic, english))?.access.manifestSHA256, scope.topicDigest)
        XCTAssertNil(scope.layer(in: selection(arabic, nil)))
        XCTAssertNil(scope.layer(in: selection(arabic, replacement)))
        XCTAssertNil(scope.layer(in: selection(arabic, foreign)))
        XCTAssertNil(scope.layer(in: selection(replacement, english)))
        XCTAssertNil(scope.layer(in: selection(arabic, layer("ru", digest: "b", publisher: "HadeethEnc.com"))))
        let arScope = InstalledPublisherTopics.Scope(
            collection: scope.collection, arabicDigest: scope.arabicDigest, locale: "ar",
            topicDigest: scope.arabicDigest, accountEpoch: epoch)
        XCTAssertNil(arScope.requiredTranslationDigest)
        XCTAssertEqual(arScope.layer(in: selection(arabic, nil))?.access.manifestSHA256, scope.arabicDigest)
        XCTAssertNotEqual(scope, arScope)
        XCTAssertNotEqual(
            scope,
            InstalledPublisherTopics.Scope(
                collection: scope.collection, arabicDigest: scope.arabicDigest, locale: scope.locale,
                topicDigest: scope.topicDigest, accountEpoch: UUID()))
    }

    func testLibraryPublisherTopicCannotSupersedePendingOrConsumedReaderRoute() {
        let issued = UUID()
        func permits(
            current: UUID = issued, library: Bool = true, active: Bool = true,
            settings: Bool = false, signIn: Bool = false, reader: Bool = false, pending: Bool = false
        ) -> Bool {
            LibraryPublisherTopicRouteGate.permits(
                issued: issued, current: current, library: library, active: active,
                settings: settings, signIn: signIn, readerOpen: reader, routePending: pending)
        }
        XCTAssertTrue(permits())
        XCTAssertFalse(permits(pending: true))
        XCTAssertFalse(permits(reader: true))
        XCTAssertFalse(permits(current: UUID()), "Already-consumed route invalidates a late sheet result")
        XCTAssertFalse(permits(library: false))
        XCTAssertFalse(permits(active: false))
        XCTAssertFalse(permits(settings: true))
        XCTAssertFalse(permits(signIn: true))
    }

    func testInstalledTopicReaderAbstainsWithoutLocalPassageBytes() async throws {
        let arabic = layer("ar", digest: "a", publisher: "HadeethEnc.com")
        let endpoint = try XCTUnwrap(URL(string: "http://127.0.0.1:65533"))
        let client = try XCTUnwrap(LayeredContentClient(localAPI: endpoint))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let session = LayeredReaderSession(
            selection: selection(arabic, nil), installation: LayeredInstallation(root: root, appVersion: "0.1.0"),
            client: client, appVersion: "0.1.0", source: .offlineReceipt, requiresInstalledArtifacts: true)
        let unknown = try await session.location(target: ["canonicalId": "not-installed"])
        XCTAssertNil(unknown)
        do {
            _ = try await session.page(volume: "volume-1", index: 0)
            XCTFail("Missing local bytes opened a page")
        } catch OfflineDownloadError.noData {
            // Not a network failure, even though the loopback origin is unreachable.
        }
    }

    func testGuestWidgetAndCollectionRoutesCarryTheExactReceipt() throws {
        let receipt = position(layer("ar", digest: "a"), layer("ru", digest: "b"))
        let widget = try XCTUnwrap(ContinueWidgetRoute.target(from: [], guest: receipt))
        XCTAssertEqual(widget.guestPosition, receipt)
        let libraryOrigin = ReaderEntrySource.libraryCollection(receipt.collection)
        let library = ReaderOpenTarget.collection(
            slug: receipt.collection, name: receipt.collectionName, progress: nil, origin: libraryOrigin,
            guestPosition: receipt)
        XCTAssertEqual(library.guestPosition, receipt)
        XCTAssertEqual(library.entrySource, libraryOrigin)
        XCTAssertEqual(library.volumeId, receipt.volumeID)

        let shelfOrigin = ReaderEntrySource.todayCollection(receipt.collection)
        let shelf = ReaderOpenTarget.collection(
            slug: receipt.collection, name: receipt.collectionName, progress: nil, origin: shelfOrigin,
            guestPosition: receipt)
        XCTAssertEqual(shelf.guestPosition, receipt)
        XCTAssertEqual(shelf.entrySource, shelfOrigin)

        let differentEdition = ReaderOpenTarget.collection(
            slug: "another-edition", name: "Another edition", progress: nil, origin: libraryOrigin,
            guestPosition: receipt)
        XCTAssertEqual(differentEdition.slug, "another-edition")
        XCTAssertNil(differentEdition.guestPosition)
    }

    func testNewerExactLibraryProgressBeatsAnOlderGuestReceipt() throws {
        let receipt = position(layer("ar", digest: "a"), layer("ru", digest: "b"))
        let liveDate = now.addingTimeInterval(10)
        let newer = try XCTUnwrap(
            ReadingPosition.legacy(
                collectionSlug: receipt.collection, providerHadithId: "57", volumeId: "2",
                updatedAt: liveDate.millisecondsSinceEpoch))
        let progress = ProgressEntry(
            collectionSlug: receipt.collection,
            hadith: HadithRef(
                hadithId: "new", collectionSlug: receipt.collection, collectionName: receipt.collectionName,
                volumeId: "2", hadithNumber: "57", arabicText: "", englishText: nil, referenceDisplay: "57"),
            position: newer, updatedAt: liveDate)
        let widget = ContinueWidgetRoute.target(from: [progress], guest: receipt)
        XCTAssertEqual(widget?.position, newer)
        XCTAssertNil(widget?.guestPosition)
        let library = ReaderOpenTarget.collection(
            slug: receipt.collection, name: receipt.collectionName, progress: progress,
            origin: .libraryCollection(receipt.collection), guestPosition: receipt)
        XCTAssertEqual(library.position, newer)
        XCTAssertNil(library.guestPosition)
    }

    @MainActor
    func testGuestReceiptSurvivesRestartButDoesNotCrossLocalDeployments() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try XCTUnwrap(URL(string: "http://127.0.0.1:31410"))
        let second = try XCTUnwrap(URL(string: "http://127.0.0.1:31420"))
        let receipt = position(layer("ar", digest: "a"), layer("ru", digest: "b"))
        let store = OfflineStore(rootURL: root, layeredLocalAPI: first)
        XCTAssertNil(store.guestLayeredPosition)
        store.storeGuestLayeredPosition(receipt)
        XCTAssertEqual(OfflineStore(rootURL: root, layeredLocalAPI: first).guestLayeredPosition, receipt)
        XCTAssertNil(OfflineStore(rootURL: root, layeredLocalAPI: second).guestLayeredPosition)
        XCTAssertNil(OfflineStore(rootURL: root).guestLayeredPosition)
    }

    @MainActor
    func testGuestReceiptHistoryMigratesSingleAndRetainsNewestDistinctCollections() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let api = try XCTUnwrap(URL(string: "http://127.0.0.1:31410"))
        let ar = layer("ar", digest: "a")
        let ru = layer("ru", digest: "b")
        let first = position(ar, ru, collection: "work-a", timestamp: 100)
        let second = position(ar, ru, collection: "work-b", timestamp: 200)
        let reopened = position(ar, ru, collection: "work-a", timestamp: 300)
        let store = OfflineStore(rootURL: root, layeredLocalAPI: api)
        store.storeGuestLayeredPosition(first)
        XCTAssertEqual(GuestLayeredPositionHistory.decode(try JSONEncoder().encode(first)), [first])
        store.storeGuestLayeredPosition(second)
        store.storeGuestLayeredPosition(reopened)
        store.storeGuestLayeredPosition(first)
        XCTAssertEqual(store.guestLayeredPositions, [reopened, second])
        XCTAssertEqual(store.guestLayeredPosition, reopened)
        let restored = OfflineStore(rootURL: root, layeredLocalAPI: api)
        XCTAssertEqual(restored.guestLayeredPositions, [reopened, second])
        XCTAssertEqual(restored.guestLayeredPosition, reopened)
        XCTAssertTrue(restored.readableGuestLayeredPositions.isEmpty)
    }

    @MainActor
    func testHomeHistoryPreservesAnExactOlderGuestReceiptAsItsOwnTarget() throws {
        let ar = layer("ar", digest: "a")
        let ru = layer("ru", digest: "b")
        let first = position(ar, ru, collection: "bukhari", timestamp: 100)
        let second = position(ar, ru, collection: "muslim", timestamp: 200)
        let records = HomeReadingHistory.recent(entries: [], guest: [first, second])
        XCTAssertEqual(records.map(\.slug), ["muslim", "bukhari"])
        XCTAssertEqual(records.map { $0.target.guestPosition }, [second, first])
        XCTAssertTrue(records.allSatisfy { $0.target.position == nil })
    }

    func testGuestReceiptHistoryBoundsStoredReceiptsAndRejectsOversizedInput() throws {
        let ar = layer("ar", digest: "a")
        let ru = layer("ru", digest: "b")
        var history: [GuestLayeredReadingPosition] = []
        for index in 1...11 {
            let receipt = position(ar, ru, collection: "work-\(index)", timestamp: Double(index))
            history = try XCTUnwrap(GuestLayeredPositionHistory.inserting(receipt, into: history))
        }
        XCTAssertEqual(history.count, GuestLayeredPositionHistory.limit)
        XCTAssertEqual(history.map(\.collection), (4...11).reversed().map { "work-\($0)" })
        let encoded = try XCTUnwrap(GuestLayeredPositionHistory.encode(history))
        XCTAssertEqual(GuestLayeredPositionHistory.decode(encoded), history)
        XCTAssertTrue(
            GuestLayeredPositionHistory.decode(Data(repeating: 0, count: GuestLayeredPositionHistory.maximumBytes + 1))
                .isEmpty)
    }

    private func position(
        _ base: AuthorizedLayer, _ russian: AuthorizedLayer,
        collection: String = "test-work", timestamp: Double? = nil
    ) -> GuestLayeredReadingPosition {
        .init(
            collection: collection, collectionName: "Test work", reference: "Test work · 1",
            canonicalID: "test-passage", volumeID: "volume-1", indexDigest: String(repeating: "2", count: 64),
            arabicContentDigest: String(repeating: "3", count: 64), arabic: .init(base), translation: .init(russian),
            language: "ru", showsArabic: true, rawOffset: 48, normalizedOffset: 0.25,
            layoutSignature: "ls1:test", updatedAt: timestamp ?? now.timeIntervalSince1970 * 1_000)
    }

    private func selection(
        _ base: AuthorizedLayer, _ pack: AuthorizedLayer?, content: String = String(repeating: "3", count: 64)
    ) -> LayeredSelection {
        .init(arabic: base, arabicContentSHA256: content, translation: pack, artifactPath: "/content/layered/")
    }

    private func layer(
        _ locale: String, digest: String, owner: String? = nil, publisher: String = "Test edition"
    ) -> AuthorizedLayer {
        let hash = String(repeating: digest, count: 64)
        let source = "https://example.invalid"
        let manifest = LayeredManifest(
            format: "hadithly-offline-manifest", schemaVersion: 3, kind: locale == "ar" ? "base" : "pack",
            collectionId: "test-work", collectionName: "Test work",
            edition: .init(
                editionId: "test-" + locale, publisher: publisher, sourceUrl: source,
                revision: "first", snapshotSHA256: hash),
            locale: locale, minAppVersion: "0.1.0", passageCount: 1,
            license: .init(
                sourceKey: "test", sourceName: "Test", sourceUrl: source,
                terms: .init(
                    kind: "verified", licenseName: "Test", licenseUrl: source, permitsDisplay: true,
                    permitsRedistribution: true, permitsOfflineDistribution: true, verifiedAt: 1)),
            shards: [
                .init(
                    volumeId: "volume-1", count: 1,
                    index: .init(sha256: String(repeating: "2", count: 64), byteSize: 1),
                    pack: .init(sha256: String(repeating: "5", count: 64), byteSize: 1),
                    firstPosition: nil, arabicIndexSHA256: nil)
            ],
            outline: nil, arabicContentSHA256: nil, passageOrder: nil)
        return .init(
            manifest: manifest,
            access: .init(
                manifestSHA256: hash, expiresAt: (now.timeIntervalSince1970 + 60) * 1_000,
                protectedAccountSubject: owner))
    }
}
