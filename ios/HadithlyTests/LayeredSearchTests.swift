import Foundation
import SQLite3
import XCTest

@testable import Hadithly

final class LayeredSearchTests: XCTestCase {
    private func setLegacyIndexVersion(_ file: URL) {
        var database: OpaquePointer?
        let opened = sqlite3_open_v2(file.path, &database, SQLITE_OPEN_READWRITE, nil)
        defer { sqlite3_close(database) }
        XCTAssertEqual(opened, SQLITE_OK)
        guard opened == SQLITE_OK else { return }
        let legacySchema = """
            DROP TABLE aliases;
            CREATE TABLE aliases (label TEXT, ordinal INTEGER, PRIMARY KEY(label, ordinal)) WITHOUT ROWID;
            PRAGMA user_version = 1;
            """
        XCTAssertEqual(sqlite3_exec(database, legacySchema, nil, nil, nil), SQLITE_OK)
    }

    func testTopicCatalogRequiresExactSourceAndPassage() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("testdata/reading-topics-fixture.json"))
        let fixture = try JSONDecoder().decode(ReadingTopics.self, from: data)
        let digest = String(repeating: "1", count: 64)
        let id = "fixture-canonical-topic-entry"
        let topics = try XCTUnwrap(ReadingTopics.catalog(for: digest, candidate: fixture))
        XCTAssertEqual(topics.caption(id: id, language: "en"), "AI topics · Anger")
        XCTAssertEqual(topics.caption(id: id, language: "ru"), "Темы от ИИ · Гнев")
        XCTAssertEqual(topics.matches(" ANGER "), [id])
        XCTAssertEqual(topics.matches("الغَضَب"), [id])
        XCTAssertTrue(topics.matches("Anger management").isEmpty)
        XCTAssertNil(topics.caption(id: "16", language: "en"))
        XCTAssertNil(ReadingTopics.catalog(for: String(repeating: "0", count: 64), candidate: fixture))
        var draft = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        draft["presentationEnabled"] = false
        let held = try JSONDecoder().decode(ReadingTopics.self, from: JSONSerialization.data(withJSONObject: draft))
        XCTAssertNil(ReadingTopics.catalog(for: digest, candidate: held))
        draft.removeValue(forKey: "presentationEnabled")
        let legacy = try JSONDecoder().decode(ReadingTopics.self, from: JSONSerialization.data(withJSONObject: draft))
        XCTAssertNil(ReadingTopics.catalog(for: digest, candidate: legacy))
    }

    func testInstalledTopicsMatchBenchmark() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("testdata/search-topics.json"))
        let topics = try JSONDecoder().decode([String: [String]].self, from: data)
        for (phrase, aliases) in topics {
            for alias in aliases {
                XCTAssertEqual(LayeredSearchIndex.arabicTopic(" " + alias.uppercased() + " "), phrase)
            }
        }
    }

    func testArabicMarksAndCJKSearchTerms() {
        XCTAssertEqual(LayeredSearchIndex.terms("السَّلَامُ عَلَيْكُمْ"), "السلام عليكم")
        XCTAssertEqual(LayeredSearchIndex.terms("慈悲・ＡＢＣ"), "慈 悲 abc")
        XCTAssertEqual(LayeredSearchIndex.terms("「仁」"), "仁")
        XCTAssertEqual(LayeredSearchIndex.terms("\" OR *"), "or")
    }

    func testArabicPrintedDigitsKeepLiteralMatchesAndSearchOnlyTheSameIndex() throws {
        for portable in [false, true] {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
            defer { try? FileManager.default.removeItem(at: file) }
            var db: OpaquePointer?
            XCTAssertEqual(sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil), SQLITE_OK)
            let passages =
                portable
                ? "CREATE TABLE passages (ordinal INTEGER PRIMARY KEY, canonicalId TEXT);"
                : """
                CREATE TABLE passages (ordinal INTEGER PRIMARY KEY, id TEXT, shard INTEGER, row INTEGER,
                    reference TEXT, preview TEXT);
                """
            let aliases =
                portable
                ? "CREATE TABLE aliases (scheme TEXT, label TEXT, ordinal INTEGER);"
                : "CREATE TABLE aliases (printed INTEGER, label TEXT, ordinal INTEGER);"
            let rows =
                portable
                ? "INSERT INTO passages VALUES (1,'literal'), (2,'ascii'), (3,'first'), (4,'second'), (5,'decoy');"
                : """
                INSERT INTO passages VALUES (1,'literal',0,0,'',''), (2,'ascii',0,1,'',''),
                    (3,'first',0,2,'',''), (4,'second',0,3,'',''), (5,'decoy',0,4,'','');
                """
            let first = portable ? "'first-scheme'" : "1"
            let second = portable ? "'second-scheme'" : "1"
            let aliasRows = """
                INSERT INTO aliases VALUES (\(first),'٠٠٥.١a',1), (\(first),'005.1a',2),
                    (\(first),'037',3), (\(second),'037',4), (\(first),'other 005',5), (\(first),'037-4',5);
                """
            let ordinaryRows =
                portable
                ? """
                CREATE VIRTUAL TABLE lexical USING fts4(tokens, characters, tokenize=unicode61);
                INSERT INTO lexical(docid, tokens) VALUES (5, '٠٣٨');
                """
                : "INSERT INTO aliases SELECT 0, label, ordinal FROM aliases WHERE printed = 1;"
            let created = sqlite3_exec(db, passages + aliases + rows + aliasRows + ordinaryRows, nil, nil, nil)
            sqlite3_close(db)
            XCTAssertEqual(created, SQLITE_OK)
            let index = try LayeredSearchIndex(file: file)
            defer { index.close() }
            func ids(_ text: String) throws -> [String] {
                portable
                    ? try index.portableMatches(text, locale: "ar", limit: 2, referencesOnly: true).map { $0.id }
                    : try index.exact(text, limit: 2, referencesOnly: true).map(\.id)
            }
            XCTAssertEqual(try ids("٠٠٥.١a"), ["literal"])
            XCTAssertEqual(try ids("۰۰۵.۱a"), ["ascii"])
            XCTAssertEqual(try ids("005.1a"), ["ascii"])
            XCTAssertEqual(try ids("٠٣٧"), ["first", "second"])
            for miss in ["٥.١a", "۰۰۵.۱A", "other ٠٠٥", "٠٣٧-٤", "first-scheme:٠٣٧"] {
                XCTAssertEqual(try ids(miss), [], miss)
            }
            func ordinary(_ text: String, locale: String = "ar", fold: Bool = true) throws -> [String] {
                portable
                    ? try index.portableMatches(text, locale: locale, limit: 8, foldPrintedDigits: fold).map { $0.id }
                    : try index.exact(text, limit: 8, foldPrintedDigits: fold).map(\.id)
            }
            XCTAssertEqual(try ordinary("٠٠٥.١a"), ["literal"])
            XCTAssertEqual(try ordinary("۰۰۵.۱a"), ["ascii"])
            XCTAssertEqual(try ordinary("٠٣٧"), ["first", "second"])
            for miss in ["۵.۱a", "۰۰۵.۱A", "first-scheme:٠٣٧"] {
                XCTAssertEqual(try ordinary(miss), [], miss)
            }
            XCTAssertEqual(try ordinary("۰۰۵.۱a", fold: false), [])
            if portable {
                XCTAssertEqual(try ordinary("۰۰۵.۱a", locale: "en"), [])
                XCTAssertEqual(try ordinary("٠٣٨"), ["decoy"])
                XCTAssertEqual(
                    try index.portableMatches("first-scheme:037", locale: "ar", limit: 2).map { $0.id }, ["first"])
                XCTAssertEqual(
                    try index.portableMatches("۰۰۵.۱a", locale: "en", limit: 2, referencesOnly: true).map { $0.id }, [])
            }
        }
    }

    func testPinnedSamtColdIndexLeavesReaderAndAccessResponsive() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD73_MULTI_EDITION"] == "1")
        let slug = "samt-ibnabishaybah"
        let client = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:18762")))
        let offline = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:65534")))
        let selected = try await client.selection(collection: slug, locale: "ar")
        let selection = try XCTUnwrap(selected)
        let access = selection.arabic.access
        XCTAssertEqual(selection.arabic.manifest.passageCount, 40_757)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let install = LayeredInstallation(root: root, appVersion: "0.1.0")
        try await install.install(
            selection, locale: "ar", fetch: client.artifact, check: client.check,
            reviews: client.reviewedAliases)
        let reopened = LayeredInstallation(root: root, appVersion: "0.1.0")
        let reader = LayeredReaderSession(
            selection: selection, installation: reopened, client: offline, appVersion: "0.1.0", source: .offlineReceipt)
        let first = try await reader.page(volume: "volume-2", index: 0)
        XCTAssertEqual(first.items.first?.canonicalId, "692e6bad-32ee-5b9a-b632-f30a2359e175")
        let nextVolume = try XCTUnwrap(selection.arabic.manifest.shards.first { $0.volumeId != "volume-2" }?.volumeId)
        @Sendable func building() -> Bool { Self.installedSearchIsBuilding(root, collection: slug) }
        let clock = ContinuousClock()
        let began = clock.now
        let search = Task { try await reader.search("الله", locale: "ar", limit: 25) }
        defer { search.cancel() }
        while !building(), began.duration(to: clock.now) < .seconds(15) {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(building())
        async let pageProbe: (ReaderPageResult, Duration, Bool) = {
            let start = clock.now
            let result = try await reader.page(volume: nextVolume, index: 0)
            return (result, start.duration(to: clock.now), building())
        }()
        async let refreshProbe: (LayeredSelection?, Duration, Bool) = {
            let start = clock.now
            let refreshed = try await reopened.recordAuthorization(
                collection: slug, locale: "ar", arabicDigest: access.manifestSHA256,
                translationDigest: nil, access: .init(arabic: access, translation: nil))
            return (refreshed, start.duration(to: clock.now), building())
        }()
        let (page, pageTime, stillBuildingAfterPage) = try await pageProbe
        let (refreshed, refreshTime, stillBuildingAfterRefresh) = try await refreshProbe
        XCTAssertEqual(page.page, 1)
        XCTAssertEqual(refreshed?.arabic.access.manifestSHA256, access.manifestSHA256)
        let beforeWithdrawal = clock.now
        let revoked = try await reopened.recordAuthorization(
            collection: slug, locale: "ar", arabicDigest: access.manifestSHA256, translationDigest: nil, access: nil)
        let withdrawalTime = beforeWithdrawal.duration(to: clock.now)
        XCTAssertNil(revoked)
        do {
            _ = try await reader.page(volume: nextVolume, index: 0)
            XCTFail("A withdrawn Reader still served a page")
        } catch {}
        let result = await search.result
        print(
            "HAD73_SEARCH ios page=\(pageTime) refresh=\(refreshTime) withdrawal=\(withdrawalTime)"
                + " search=\(began.duration(to: clock.now)) buildingAfterPage=\(stillBuildingAfterPage)"
                + " buildingAfterRefresh=\(stillBuildingAfterRefresh)"
        )
        XCTAssertTrue(stillBuildingAfterPage, "Cold indexing blocked the installed Reader")
        XCTAssertTrue(stillBuildingAfterRefresh, "Cold indexing held the authorization refresh")
        if case .success = result { XCTFail("Withdrawn search returned results") }
        XCTAssertFalse(building())
        let index = root.appendingPathComponent("search-v1/\(slug)/\(access.manifestSHA256).sqlite").path
        XCTAssertFalse(FileManager.default.fileExists(atPath: index))
    }

    func testNawawiTopicTracksInstalledAccess() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD72_TOPICS"] == "1")
        let client = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:18770")))
        let offline = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:65534")))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let selected = try await client.selection(collection: "fawaz-ara-nawawi", locale: "ar")
        let edition = try XCTUnwrap(selected)
        let store = LayeredInstallation(root: root, appVersion: "0.1.0")
        let hosted = LayeredReaderSession(selection: edition, installation: store, client: client, appVersion: "0.1.0")
        let references = try await hosted.search("Anger", locale: "ar", limit: 5, referencesOnly: true)
        XCTAssertTrue(references.isEmpty)
        let remote = try await hosted.search("Anger", locale: "ar", limit: 5)
        XCTAssertEqual(remote.count, 1)
        try await store.install(
            edition, locale: "ar", fetch: client.artifact, check: client.check, reviews: client.reviewedAliases)
        let reopened = LayeredInstallation(root: root, appVersion: "0.1.0")
        let reader = LayeredReaderSession(
            selection: edition, installation: reopened, client: offline, appVersion: "0.1.0", source: .offlineReceipt)
        let local = try await reader.search("Гнев", locale: "ar", limit: 5)
        XCTAssertEqual(local.map(\.canonicalId), remote.map(\.canonicalId))
        let hit = try XCTUnwrap(local.first)
        XCTAssertEqual(hit.arabicSearchDigest, edition.arabic.access.manifestSHA256)
        let opened = await reader.searchLocation(hit, locale: "ar")
        XCTAssertEqual(opened?.canonicalId, hit.canonicalId)
        reopened.markDenied(edition.arabic.access.manifestSHA256)
        let denied = await reader.searchLocation(hit, locale: "ar")
        XCTAssertNil(denied)
    }

    func testMeaningReceiptIsMandatoryAndCannotArriveThroughLexicalDecoder() async throws {
        let digest = String(repeating: "a", count: 64)
        let value = String(repeating: "b", count: 64)
        let expiry = Date.now.addingTimeInterval(60).timeIntervalSince1970 * 1000
        let raw: [String: Any] = [
            "manifestSHA256": digest, "canonicalId": "synthetic-passage", "number": 1, "expiresAt": expiry,
        ]
        XCTAssertThrowsError(
            try JSONDecoder().decode(
                LayeredContentClient.MeaningHit.self,
                from: JSONSerialization.data(withJSONObject: raw)))
        var signed = raw
        signed["meaningReceipt"] = value
        let hit = try JSONDecoder().decode(
            LayeredContentClient.MeaningHit.self,
            from: JSONSerialization.data(withJSONObject: signed))
        let receipt = MeaningSearchReceipt(locale: "en", value: hit.meaningReceipt)
        XCTAssertTrue(receipt.isValid)
        XCTAssertFalse(MeaningSearchReceipt(locale: "", value: value).isValid)
        XCTAssertFalse(MeaningSearchReceipt(locale: "en", value: "invalid").isValid)
        let lexical = try JSONDecoder().decode(
            EnglishSearchResult.self,
            from: JSONSerialization.data(withJSONObject: signed))
        XCTAssertNil(lexical.meaningReceipt)

        let guest = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:18754")))
        let valid = LayeredAccess(manifestSHA256: digest, expiresAt: expiry)
        let protected = LayeredAccess(manifestSHA256: digest, expiresAt: expiry, protectedAccountSubject: "other")
        let denied = try await guest.validateMeaningAccess(access: protected, receipt: receipt)
        let malformed = try await guest.validateMeaningAccess(
            access: valid, receipt: .init(locale: "en", value: "invalid"))
        XCTAssertFalse(denied)
        XCTAssertFalse(malformed)
    }

    func testNawawiMeaningRequiresLiveAccessOnOpen() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD70_MEANING"] == "1")
        let client = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:18770")))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let selected = try await client.selection(collection: "fawaz-ara-nawawi", locale: "ar")
        let edition = try XCTUnwrap(selected)
        let store = LayeredInstallation(root: root, appVersion: "0.1.0")
        let reader = LayeredReaderSession(selection: edition, installation: store, client: client, appVersion: "0.1.0")
        let exact = try await reader.search("16", locale: "ar", limit: 5, referencesOnly: true)
        let query = "what advice about anger did the Prophet keep giving?"
        let candidate = try await reader.meaning(query, locale: "en")
        let hit = try XCTUnwrap(candidate)
        let receipt = try XCTUnwrap(hit.meaningReceipt)
        XCTAssertEqual(receipt.locale, "en")
        XCTAssertTrue(receipt.isValid)
        XCTAssertNil(exact.first?.meaningReceipt)
        let rejected = try await client.validateMeaningAccess(
            access: edition.arabic.access, receipt: .init(locale: "en", value: String(repeating: "0", count: 64)))
        XCTAssertFalse(rejected)
        _ = try await reader.search("absent phrase", locale: "ar", limit: 5)
        let tracked = await reader.visibleSearchDigests("ar")
        XCTAssertEqual(tracked, [edition.arabic.access.manifestSHA256])
        XCTAssertEqual(exact.map(\.canonicalId), [hit.canonicalId])
        let opened = await reader.searchLocation(hit, locale: "ar")
        XCTAssertEqual(opened?.canonicalId, hit.canonicalId)
        let offline = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:65534")))
        let disconnected = LayeredReaderSession(
            selection: edition, installation: store, client: offline, appVersion: "0.1.0")
        let unreachable = await disconnected.searchLocation(hit, locale: "ar")
        XCTAssertNil(unreachable)
        store.markDenied(edition.arabic.access.manifestSHA256)
        let denied = await reader.searchLocation(hit, locale: "ar")
        XCTAssertNil(denied)
    }

    func testPinnedBukhariHostedSearchBeforeInstall() async throws {
        guard let endpoint = ProcessInfo.processInfo.environment["HAD64_HOSTED_SEARCH_URL"] else {
            throw XCTSkip("Requires the isolated pinned Bukhari search registry")
        }
        let client = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: endpoint)))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let unavailableClient = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:65534")))
        let candidate = try await client.selection(collection: "bukhari", locale: "en")
        let edition = try XCTUnwrap(candidate)
        let installation = LayeredInstallation(root: root, appVersion: "0.1.0")
        let reader = LayeredReaderSession(
            selection: edition, installation: installation, client: client, appVersion: "0.1.0")
        let unavailableReader = LayeredReaderSession(
            selection: edition, installation: installation, client: unavailableClient, appVersion: "0.1.0")
        let unavailable = await unavailableReader.combinedSearchCoverage(locale: "en")
        XCTAssertTrue(unavailable.onlineUnavailable)
        XCTAssertFalse(unavailable.hasNoIndexes)
        let coverage = await reader.combinedSearchCoverage(locale: "en")
        XCTAssertFalse(coverage.onlineUnavailable)
        XCTAssertEqual(coverage.downloaded, [])
        XCTAssertEqual(coverage.online, ["ar", "en"])
        let outline = try await reader.outline()
        XCTAssertFalse(outline.volumes.isEmpty)
        let matches = try await reader.search("intentions", locale: "en", limit: 25)
        let hit = try XCTUnwrap(matches.first { $0.canonicalId == "sunnah-now-bukhari-1" })
        XCTAssertEqual(hit.searchDigest, edition.translation?.access.manifestSHA256)
        XCTAssertEqual(hit.referenceDisplay, "1")
        let descriptors = try await client.searchIndexes(arabic: edition.arabic.access, translation: nil, locale: "en")
        let englishIndex = try XCTUnwrap(descriptors.first { $0.locale == "en" })
        let cached = root.appendingPathComponent("search-v1/_hosted/\(englishIndex.index.indexSHA256).sqlite")
        var corrupt = try Data(contentsOf: cached)
        corrupt[0] ^= 1
        try corrupt.write(to: cached)
        let recovered = try await reader.search("intentions", locale: "en", limit: 25)
        XCTAssertTrue(recovered.contains { $0.canonicalId == hit.canonicalId })
        XCTAssertEqual(LayeredContent.digest(try Data(contentsOf: cached)), englishIndex.index.indexSHA256)
        let target = await reader.searchLocation(hit, locale: "en")
        let anchor = try XCTUnwrap(target)
        let page = try await reader.page(volume: anchor.volumeId, index: 0, target: anchor)
        let passage = try XCTUnwrap(page.items.first)
        XCTAssertEqual(passage.canonicalId, hit.canonicalId)
        let translation = try await reader.translation(for: passage, locale: "en")
        XCTAssertTrue(try XCTUnwrap(translation).translation.lowercased().contains("intentions"))
        let retained = try await installation.active(collection: "bukhari", locale: "en")
        XCTAssertNil(retained)
    }

    func testUnifiedHadeethEncComparisonUsesTwoAttributedTextsAtOneArabicAnchor() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HAD91_HEC_COMPARISON"] == "1")
        let client = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:18758")))
        let selected = try await client.selection(collection: "hadeethenc-pilot", locale: "en")
        let base = try XCTUnwrap(selected)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = LayeredReaderSession(
            selection: base, installation: LayeredInstallation(root: root, appVersion: "0.1.0"),
            client: client, appVersion: "0.1.0")
        let id = "7fffad46-0f3b-4b48-a5df-a2dfe734cf9b"
        let found = try await session.location(target: ["canonicalId": id])
        let target = try XCTUnwrap(found)
        let page = try await session.page(volume: target.volumeId, index: 0, target: target)
        let hadith = try XCTUnwrap(page.items.first { $0.canonicalId == id })
        let choices = await session.availableChoices()
        let english = try await session.readPrimary(
            hadith, locale: "en", preference: nil, pinned: nil, allowFallback: false, choices: choices)
        let russianSource = try XCTUnwrap(choices.first { $0.locale == "ru" && $0.isDefault != false })
        let russian = try await session.readPublished(
            hadith, locale: "ru", choice: PublishedLayerChoice(russianSource), role: .comparison)
        XCTAssertFalse(english.1)
        XCTAssertEqual(english.0.digest, "0352e2a028a8697253ca8d493353c8e78052b6ee8dbf311ebd01b8d23a1d93b2")
        XCTAssertEqual(russian.digest, "c411d3a58b200e67c6bb560e8bb93ae79e186d2b3d17b144ef8a5555dbd7201e")
        XCTAssertTrue(english.0.text.sourceLabel.contains("HadeethEnc.com"))
        XCTAssertTrue(russian.text.sourceLabel.contains("HadeethEnc.com"))
        XCTAssertEqual(english.0.sourceReference, "1751")
        XCTAssertEqual(russian.sourceReference, "1751")
        XCTAssertNotNil(russian.text.translation.range(of: "[А-Яа-я]", options: .regularExpression))
        let repeated = try await session.page(volume: target.volumeId, index: 0, target: target)
        XCTAssertEqual(repeated.items.first?.canonicalId, hadith.canonicalId)
    }

    func testTwoSyntheticEnglishEditionsRemainIndependentAcrossRestartAndWithdrawal() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var artifacts: [String: Data] = [:]
        func store(_ data: Data) -> LayeredArtifact {
            let sha = LayeredContent.digest(data)
            artifacts[sha] = data
            return .init(sha256: sha, byteSize: data.count)
        }
        func json(_ object: Any) throws -> Data {
            try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        }
        let headings = try store(
            json([
                ["kind": "volume", "id": "volume", "title": "Volume"], ["kind": "book", "id": "book", "title": "Book"],
            ]))
        let slug = "synthetic-editions"
        let deadline = Date.now.addingTimeInterval(3600).timeIntervalSince1970 * 1000
        let source = "https://example.com/fixture"
        func layer(_ id: String, _ revision: String, _ marker: String, base: AuthorizedLayer? = nil) throws
            -> AuthorizedLayer
        {
            var row: [String: Any] = [
                "canonicalId": "anchor", "sourceRecordId": "record", "text": marker,
                "printedNumbers": [["scheme": "fixture", "label": "1"]],
            ]
            if base == nil {
                row["bookId"] = "book"
                row["grades"] = []
            }
            let data = try json(row)
            let pack = store(Data([91]) + data + Data([93]))
            let index = try store(
                json([
                    [
                        "canonicalId": "anchor", "offset": 1, "byteSize": data.count,
                        "sha256": LayeredContent.digest(data),
                    ]
                ]))
            let manifest = LayeredManifest(
                format: "hadithly-offline-manifest", schemaVersion: 3,
                kind: base == nil ? "base" : "pack", collectionId: slug, collectionName: "Synthetic editions",
                edition: .init(
                    editionId: id, publisher: "Fixture " + id, sourceUrl: source, revision: revision,
                    snapshotSHA256: pack.sha256),
                locale: base == nil ? "ar" : "en", minAppVersion: "0.1.0", passageCount: 1,
                license: .init(
                    sourceKey: id, sourceName: id, sourceUrl: source,
                    terms: .init(
                        kind: "verified", licenseName: "Fixture", licenseUrl: source, permitsDisplay: true,
                        permitsRedistribution: true, permitsOfflineDistribution: true, verifiedAt: 1)),
                shards: [
                    .init(
                        volumeId: "volume", count: 1, index: index, pack: pack, firstPosition: base == nil ? 1 : nil,
                        arabicIndexSHA256: base?.manifest.shards.first?.index.sha256)
                ],
                outline: base == nil ? [.init(volumeId: "volume", count: 2, object: headings)] : nil,
                arabicContentSHA256: base?.access.manifestSHA256, passageOrder: nil)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return try .init(
                manifest: manifest,
                access: .init(manifestSHA256: LayeredContent.digest(encoder.encode(manifest)), expiresAt: deadline))
        }
        let arabic = try layer("arabic", "one", "الأعمال بالنيات")
        let a1 = try layer("first", "one", "ambermarker", base: arabic)
        let a2 = try layer("first", "two", "olivemarker", base: arabic)
        let b = try layer("second", "one", "violetmarker", base: arabic)
        let base = arabic.access.manifestSHA256
        let immutableObjects = artifacts
        let receipts = [a1.access, a2.access, b.access]
        let check: LayeredInstallation.Check = { digest, requested in
            guard digest == base else { return nil }
            return LayeredInstalledAccess(
                arabic: arabic.access, translation: receipts.first { $0.manifestSHA256 == requested })
        }
        func install(_ layer: AuthorizedLayer, _ storage: LayeredInstallation) async throws {
            let selection = LayeredSelection(
                arabic: arabic, arabicContentSHA256: base, translation: layer, artifactPath: "/content/layered/")
            try await storage.install(
                selection, locale: "en",
                fetch: { receipt, _, _ in
                    try XCTUnwrap(immutableObjects[receipt.sha256])
                }, check: check)
        }
        let initial = LayeredInstallation(root: root, appVersion: "0.1.0")
        try await install(a1, initial)
        let record = root.appendingPathComponent(slug + ".json")
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: record)) as? [String: Any])
        var old = try XCTUnwrap(legacy["active"] as? [String: Any])
        let encoded = try XCTUnwrap(old.removeValue(forKey: "translationEditions") as? [String: Any])
        old["translations"] = ["en": try XCTUnwrap(encoded.values.first)]
        old.removeValue(forKey: "translationDefaults")
        old.removeValue(forKey: "previousTranslations")
        legacy["active"] = old
        try json(legacy).write(to: record, options: .atomic)
        let reopened = LayeredInstallation(root: root, appVersion: "0.1.0")
        try await install(b, reopened)
        var retired = old
        retired["translations"] = ["en": try JSONSerialization.jsonObject(with: JSONEncoder().encode(b))]
        legacy["previous"] = retired
        try json(legacy).write(to: record, options: .atomic)
        let migrated = try await reopened.translationSlots(collection: slug)
        let archived = try XCTUnwrap(
            migrated.first(where: { $0.previous?.access.manifestSHA256 == b.access.manifestSHA256 }))
        XCTAssertNil(archived.current)
        let retained = await reopened.retainedCollections()
        let restored = try XCTUnwrap(retained.first { $0.slug == slug })
        XCTAssertEqual(restored.active?.arabic.access.manifestSHA256, arabic.access.manifestSHA256)
        let defaults = restored.slots.filter(\.isDefault).compactMap { $0.current?.access.manifestSHA256 }
        XCTAssertEqual(defaults, [a1.access.manifestSHA256])
        let recovered = try await reopened.rollbackTranslation(
            collection: slug, arabicDigest: base, currentDigest: nil,
            previousDigest: b.access.manifestSHA256, check: check)
        XCTAssertTrue(recovered)
        try await install(a2, reopened)
        let store = LayeredInstallation(root: root, appVersion: "0.1.0")
        func expectSearch(_ layer: AuthorizedLayer, _ marker: String) async throws {
            let hits = try await store.search(
                collection: slug, arabicDigest: base, locale: "en",
                translationDigest: layer.access.manifestSHA256, text: marker, limit: 10)
            XCTAssertEqual(hits.map(\.canonicalId), ["anchor"])
            XCTAssertEqual(hits.first?.searchDigest, layer.access.manifestSHA256)
        }
        try await expectSearch(a1, "ambermarker")
        try await expectSearch(a2, "olivemarker")
        try await expectSearch(b, "violetmarker")
        let indexes = root.appendingPathComponent("search-v1/\(slug)")
        let otherIndex = indexes.appendingPathComponent(a2.access.manifestSHA256 + ".sqlite")
        let selectedIndex = indexes.appendingPathComponent(b.access.manifestSHA256 + ".sqlite")
        try Data(contentsOf: otherIndex).write(to: selectedIndex, options: .atomic)
        let wrongPublisher = try await store.search(
            collection: slug, arabicDigest: base, locale: "en",
            translationDigest: b.access.manifestSHA256, text: "olivemarker", limit: 10)
        XCTAssertTrue(wrongPublisher.isEmpty)
        try await expectSearch(b, "violetmarker")
        let defaultPack = try await store.active(collection: slug, locale: "en")
        XCTAssertEqual(defaultPack?.translation?.access.manifestSHA256, a2.access.manifestSHA256)
        let session = LayeredReaderSession(
            selection: try XCTUnwrap(defaultPack), installation: store,
            client: try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:65534"))),
            appVersion: "0.1.0", source: .offlineReceipt)
        let meanings = try await session.search("намерение", locale: "ar", limit: 10)
        let meaning = try XCTUnwrap(meanings.first)
        XCTAssertEqual(meaning.searchDigest, base)
        let location = await session.searchLocation(meaning, locale: "ar")
        let target = try XCTUnwrap(location)
        let opened = try await session.page(volume: target.volumeId, index: 0, target: target)
        XCTAssertEqual(opened.items.first?.canonicalId, "anchor")
        let references = try await session.search("niyyah", locale: "ar", limit: 10, referencesOnly: true)
        XCTAssertTrue(references.isEmpty)
        let lexical = try await session.search("بالنيات", locale: "ar", limit: 10)
        XCTAssertEqual(lexical.first?.canonicalId, meaning.canonicalId)
        let negative = try await session.search("no intention", locale: "ar", limit: 10)
        XCTAssertTrue(negative.isEmpty)
        let exactHits = try await session.search(
            "violetmarker", locale: "en", translationDigest: b.access.manifestSHA256, limit: 10)
        XCTAssertEqual(exactHits.first?.searchDigest, b.access.manifestSHA256)
        let withoutPreference = try await session.search("violetmarker", locale: "en", limit: 10)
        XCTAssertTrue(withoutPreference.isEmpty)
        let page = try await session.page(volume: "volume", index: 0)
        let hadith = try XCTUnwrap(page.items.first)
        let stale = try layer("arabic", "stale", "الأصل")
        for (volume, index, edition) in [
            (hadith.volumeId, hadith.layeredArabicIndexSHA256, stale.manifest.edition),
            (hadith.volumeId, String(repeating: "0", count: 64), arabic.manifest.edition),
            ("other-volume", hadith.layeredArabicIndexSHA256, arabic.manifest.edition),
        ] {
            let other = ReaderHadith(
                _id: hadith.id, provider: hadith.provider, canonicalId: hadith.canonicalId,
                providerHadithId: hadith.providerHadithId, collectionSlug: slug, volumeId: volume,
                chapterId: hadith.chapterId, arabicText: hadith.arabicText, englishText: nil, narrator: nil,
                referenceDisplay: hadith.referenceDisplay, collectionName: hadith.collectionName,
                chapterName: hadith.chapterName, authenticity: hadith.authenticity,
                layeredArabicIndexSHA256: index, layeredArabicEdition: edition)
            do {
                _ = try await session.readPublished(
                    other, locale: "en", choice: nil, expectedDigest: b.access.manifestSHA256, role: .comparison)
                XCTFail("Unverified Arabic anchor rendered an alternate edition")
            } catch PublishedReadingFailure.unverifiedMapping {}
        }
        let primary = try await session.readPublished(
            hadith, locale: "en", choice: nil, expectedDigest: a2.access.manifestSHA256, role: .main)
        let alternate = try await session.readPublished(
            hadith, locale: "en", choice: nil, expectedDigest: b.access.manifestSHA256, role: .comparison)
        XCTAssertEqual(primary.text.translation, "olivemarker")
        XCTAssertEqual(alternate.text.translation, "violetmarker")
        XCTAssertTrue(primary.text.sourceLabel.contains("Fixture first"))
        XCTAssertTrue(alternate.text.sourceLabel.contains("Fixture second"))
        let preview = try await session.readPublished(
            hadith, locale: "en", choice: nil, expectedDigest: a2.access.manifestSHA256, role: .main,
            preview: true)
        XCTAssertEqual(preview.digest, primary.digest)
        let previewComparison = try await session.readPublished(
            hadith, locale: "en", choice: nil, expectedDigest: b.access.manifestSHA256, role: .comparison,
            preview: true)
        XCTAssertEqual(previewComparison.digest, alternate.digest)
        do {
            _ = try await session.readPublished(
                hadith, locale: "en", choice: nil, expectedDigest: b.access.manifestSHA256, role: .main,
                preview: true)
            XCTFail("Uncommitted neighbor replaced the active primary edition")
        } catch PublishedReadingFailure.unavailable {}
        do {
            _ = try await session.readPrimary(
                hadith, locale: "en", preference: nil, pinned: b.access.manifestSHA256, allowFallback: true,
                choices: [], preview: true)
            XCTFail("Uncommitted neighbor selected a different matched edition")
        } catch PublishedReadingFailure.unavailable {}
        let stillPrimary = try await session.translation(for: hadith, locale: "en")
        XCTAssertEqual(stillPrimary?.translation, primary.text.translation)
        let rolled = try await store.rollbackTranslation(
            collection: slug, arabicDigest: base,
            currentDigest: a2.access.manifestSHA256, previousDigest: a1.access.manifestSHA256, check: check)
        XCTAssertTrue(rolled)
        try await expectSearch(a1, "ambermarker")
        try await expectSearch(b, "violetmarker")
        try await store.removeTranslation(collection: slug, arabicDigest: base, currentDigest: a1.access.manifestSHA256)
        try await expectSearch(b, "violetmarker")
        try await install(a1, store)
        _ = try await store.recordAuthorization(
            collection: slug, locale: "en", arabicDigest: base,
            translationDigest: a1.access.manifestSHA256, access: .init(arabic: arabic.access, translation: nil))
        let cold = LayeredInstallation(root: root, appVersion: "0.1.0")
        let withdrawn = try await cold.active(
            collection: slug, locale: "en", translationDigest: a1.access.manifestSHA256)
        XCTAssertNil(withdrawn?.translation)
        let remaining = try await cold.active(
            collection: slug, locale: "en", translationDigest: b.access.manifestSHA256)
        XCTAssertEqual(remaining?.translation?.access.manifestSHA256, b.access.manifestSHA256)
        _ = try await store.recordAuthorization(
            collection: slug, locale: "ar", arabicDigest: base, translationDigest: nil, access: nil)
        let denied = await session.searchLocation(meaning, locale: "ar")
        XCTAssertNil(denied)
        do {
            _ = try await session.search("niyyah", locale: "ar", limit: 10)
            XCTFail("Revoked Arabic remained searchable")
        } catch LayeredContentError.expired {}
    }

    func testPinnedBukhariSearchAndIndependentWithdrawal() async throws {
        guard ProcessInfo.processInfo.environment["HAD64_REAL_BUKHARI"] == "1" else {
            throw XCTSkip("Run against the owner-local pinned Sunnah.now registry on port 18754")
        }
        let endpoint = ProcessInfo.processInfo.environment["HAD64_REAL_BUKHARI_URL"] ?? "http://127.0.0.1:18754"
        let client = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: endpoint)))
        let offline = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:65534")))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let selected = try await client.selection(collection: "bukhari", locale: "en")
        let selection = try XCTUnwrap(selected)
        let translation = try XCTUnwrap(selection.translation)
        XCTAssertEqual(selection.arabic.manifest.passageCount, 7_277)
        XCTAssertEqual(translation.manifest.passageCount, 7_276)
        let base = selection.arabic.access
        let clock = ContinuousClock()
        let installation = LayeredInstallation(root: root, appVersion: "0.1.0")
        let remote = LayeredReaderSession(
            selection: selection, installation: installation, client: client, appVersion: "0.1.0")
        let cold = clock.now
        let volumes = try await remote.outline().volumes
        let firstVolume = try XCTUnwrap(volumes.first(where: { $0.hadithCount > 100 }))
        _ = try await remote.page(volume: firstVolume.volumeId, index: 0)
        let coldTime = cold.duration(to: clock.now)
        let onlineCoverage = await remote.searchCoverage(locale: "en")
        XCTAssertEqual(onlineCoverage, [])

        let arabic = try await client.selection(collection: "bukhari", locale: "ar")
        try await installation.install(
            XCTUnwrap(arabic), locale: "ar", fetch: client.artifact, check: client.check,
            reviews: client.reviewedAliases)
        let arabicCoverage = await remote.searchCoverage(locale: "en")
        XCTAssertEqual(arabicCoverage, ["ar"])
        try await installation.install(
            selection, locale: "en",
            fetch: { receipt, arabic, layer in
                XCTAssertNotEqual(layer.manifestSHA256, base.manifestSHA256)
                return try await client.artifact(receipt, arabic: arabic, layer: layer)
            },
            check: client.check, reviews: client.reviewedAliases)
        let reopened = LayeredInstallation(root: root, appVersion: "0.1.0")
        let reader = LayeredReaderSession(
            selection: selection, installation: reopened, client: offline, appVersion: "0.1.0", source: .offlineReceipt)
        let coverage = await reader.searchCoverage(locale: "en")
        XCTAssertEqual(coverage, ["ar", "en"])

        let reviewed = [
            "kind": "legacy", "provider": "sunnah_now", "collectionSlug": "bukhari", "providerHadithId": "1",
        ]
        let located = try await reader.location(target: reviewed)
        let linked = try XCTUnwrap(located)
        XCTAssertEqual(linked.canonicalId, "sunnah-now-bukhari-1")
        XCTAssertNotNil(linked.savedHadithId)
        let linkedPage = try await reader.page(volume: linked.volumeId, index: 0, target: linked)
        XCTAssertEqual(linkedPage.items.first?._id, linked.savedHadithId)

        let build = clock.now
        let hits = try await reader.search("6857", locale: "en", limit: 25)
        let buildTime = build.duration(to: clock.now)
        let hit = try XCTUnwrap(hits.first(where: { $0.searchDigest == base.manifestSHA256 }))
        let reopenedLocation = await reader.searchLocation(hit, locale: "en")
        let anchor = try XCTUnwrap(reopenedLocation)
        let exact = try await reader.page(volume: anchor.volumeId, index: 0, target: anchor)
        XCTAssertEqual(exact.items.first?.canonicalId, hit.canonicalId)
        XCTAssertNotEqual(anchor.volumeId, firstVolume.volumeId)
        let missing = try await reader.translation(for: XCTUnwrap(exact.items.first), locale: "en")
        XCTAssertNil(missing)
        let contents = try await reader.contents(volume: anchor.volumeId)
        XCTAssertFalse(contents.isEmpty)

        let english = try await reader.search("intentions", locale: "en", limit: 25)
        let englishHit = try XCTUnwrap(english.first { $0.searchDigest == translation.access.manifestSHA256 })
        let englishLocation = await reader.searchLocation(englishHit, locale: "en")
        let englishAnchor = try XCTUnwrap(englishLocation)
        let englishPage = try await reader.page(volume: englishAnchor.volumeId, index: 0, target: englishAnchor)
        let englishPassage = try XCTUnwrap(englishPage.items.first)
        XCTAssertEqual(englishPassage.canonicalId, englishHit.canonicalId)
        let englishText = try await reader.readPublished(
            englishPassage, locale: "en", choice: nil,
            expectedDigest: englishHit.searchDigest, role: .main)
        XCTAssertEqual(englishText.digest, englishHit.searchDigest)
        XCTAssertTrue(englishText.text.translation.lowercased().contains("intentions"))
        XCTAssertTrue(englishText.text.sourceLabel.contains("sunnah-now-bukhari-en"))
        do {
            _ = try await reader.readPublished(
                XCTUnwrap(exact.items.first), locale: "en", choice: nil,
                expectedDigest: englishHit.searchDigest, role: .comparison)
            XCTFail("The real 6857 omission must not substitute another text.")
        } catch let gap as VerifiedPublishedOmission { XCTAssertEqual(gap.digest, englishHit.searchDigest) }
        let queryTimes = try await measureQueries(reader, clock: clock)
        var pageTimes: [Duration] = []
        for index in 1...100 {
            let start = clock.now
            _ = try await reader.page(volume: firstVolume.volumeId, index: index)
            pageTimes.append(start.duration(to: clock.now))
        }
        let files = try FileManager.default.contentsOfDirectory(
            at: root.appendingPathComponent("search-v1/bukhari"), includingPropertiesForKeys: [.fileSizeKey])
        let bytes = try files.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        let translationIndex = root.appendingPathComponent(
            "search-v1/bukhari/\(translation.access.manifestSHA256).sqlite")
        let arabicIndex = translationIndex.deletingLastPathComponent()
            .appendingPathComponent(base.manifestSHA256 + ".sqlite")
        setLegacyIndexVersion(arabicIndex)
        let printed = try await reader.search("6857", locale: "ar", limit: 2, referencesOnly: true)
        XCTAssertEqual(printed.map(\.canonicalId), [hit.canonicalId])
        let migrated = try LayeredSearchIndex(file: arabicIndex)
        XCTAssertTrue(try migrated.matches(manifestDigest: base.manifestSHA256))
        migrated.close()
        try Data("Corrupt derived search database".utf8).write(to: translationIndex)
        let recovered = try await reader.search("intentions", locale: "en", limit: 25)
        XCTAssertEqual(
            recovered.first { $0.searchDigest == translation.access.manifestSHA256 }?.canonicalId,
            englishHit.canonicalId)

        try await verifyDenialBeforeCanceledCheck(selection, installation: reopened, client: client)

        let fileManager = FileManager.default
        try fileManager.removeItem(at: translationIndex)
        let unusedIndex = root.appendingPathComponent("search-v1/unused/unused.sqlite")
        try fileManager.createDirectory(
            at: unusedIndex.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: unusedIndex)
        let filler = try FileHandle(forWritingTo: unusedIndex)
        try filler.truncate(atOffset: 94 * 1024 * 1024)
        try filler.close()
        try fileManager.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: arabicIndex.path)
        try fileManager.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 2)], ofItemAtPath: unusedIndex.path)
        let rebuilding = Task { try await reader.search("intentions", locale: "en", limit: 25) }
        defer { rebuilding.cancel() }
        let buildDeadline = clock.now.advanced(by: .seconds(10))
        while !Self.installedSearchIsBuilding(root, collection: "bukhari"), clock.now < buildDeadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(Self.installedSearchIsBuilding(root, collection: "bukhari"))
        XCTAssertTrue(fileManager.fileExists(atPath: arabicIndex.path))
        XCTAssertFalse(fileManager.fileExists(atPath: unusedIndex.path))
        let installedReceipt = root.appendingPathComponent("bukhari.json")
        let originalReceipt = try Data(contentsOf: installedReceipt)
        try fileManager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        defer { try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path) }
        do {
            _ = try await reopened.recordAuthorization(
                collection: "bukhari", locale: "en", arabicDigest: base.manifestSHA256,
                translationDigest: translation.access.manifestSHA256, access: .init(arabic: base, translation: nil))
            XCTFail("Expected the receipt replacement to fail")
        } catch {
            XCTAssertEqual(try Data(contentsOf: installedReceipt), originalReceipt)
        }
        let deniedLocation = await reader.searchLocation(englishHit, locale: "en")
        XCTAssertNil(deniedLocation)
        let deniedCoverage = await reader.searchCoverage(locale: "en")
        XCTAssertEqual(deniedCoverage, ["ar"])
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        let retainedHits = try await rebuilding.value
        XCTAssertTrue(retainedHits.allSatisfy { $0.searchDigest == base.manifestSHA256 })
        XCTAssertFalse(fileManager.fileExists(atPath: translationIndex.path))
        XCTAssertFalse(Self.installedSearchIsBuilding(root, collection: "bukhari"))

        _ = try await reopened.recordAuthorization(
            collection: "bukhari", locale: "en", arabicDigest: base.manifestSHA256,
            translationDigest: translation.access.manifestSHA256, access: .init(arabic: base, translation: nil))
        let withdrawnLocation = await reader.searchLocation(englishHit, locale: "en")
        XCTAssertNil(withdrawnLocation)
        let afterWithdrawal = await reader.searchCoverage(locale: "en")
        XCTAssertEqual(afterWithdrawal, ["ar"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: translationIndex.path))
        let retained = try await reader.search("6857", locale: "en", limit: 25)
        XCTAssertEqual(retained.first?.canonicalId, hit.canonicalId)

        let turns = pageTimes.sorted()
        print(
            "HAD64_REAL ios buildAndFirstQuery=\(buildTime) bytes=\(bytes) queryP50=\(queryTimes[9]) "
                + "queryP95=\(queryTimes[18]) coldReader=\(coldTime) offline100P50=\(turns[49]) "
                + "offline100P95=\(turns[94])")
    }

    private static func installedSearchIsBuilding(_ root: URL, collection: String) -> Bool {
        let searchRoot = root.appendingPathComponent("search-v1", isDirectory: true)
        let fs = FileManager.default
        let names = (try? fs.contentsOfDirectory(atPath: searchRoot.path)) ?? []
        return fs.fileExists(atPath: searchRoot.appendingPathComponent("\(collection)/building").path)
            || names.contains { $0.hasPrefix("installed-") && $0.hasSuffix(".partial") }
    }

    @MainActor
    private func verifyDenialBeforeCanceledCheck(
        _ selection: LayeredSelection, installation: LayeredInstallation, client: LayeredContentClient
    ) async throws {
        let installed = try XCTUnwrap(selection.translation)
        let rendered = LayeredAccess(
            manifestSHA256: String(repeating: "f", count: 64), expiresAt: installed.access.expiresAt)
        let renderedSelection = LayeredSelection(
            arabic: selection.arabic, arabicContentSHA256: selection.arabicContentSHA256,
            translation: AuthorizedLayer(manifest: installed.manifest, access: rendered),
            artifactPath: selection.artifactPath)
        let reader = LayeredReaderSession(
            selection: renderedSelection, installation: installation, client: client, appVersion: "0.1.0")
        var denials: [LayeredReaderSession.Denial] = []
        let check: LayeredInstallation.Check = { base, digest in
            XCTAssertEqual(base, selection.arabic.access.manifestSHA256)
            if digest == rendered.manifestSHA256 {
                return .init(arabic: selection.arabic.access, translation: nil)
            }
            XCTAssertEqual(digest, installed.access.manifestSHA256)
            XCTAssertTrue(installation.isDenied(rendered.manifestSHA256))
            throw CancellationError()
        }
        do {
            try await reader.refreshAccess(locale: "en", check: check) { denials.append($0) }
            XCTFail("Expected the secondary check to be canceled")
        } catch is CancellationError {
            XCTAssertEqual(denials, [.translation])
        }
        let coverage = await reader.searchCoverage(locale: "en")
        XCTAssertEqual(coverage, ["ar", "en"])
    }

    private func measureQueries(_ reader: LayeredReaderSession, clock: ContinuousClock) async throws -> [Duration] {
        var durations: [Duration] = []
        for index in 0..<20 {
            let start = clock.now
            let hits = try await reader.search(index.isMultiple(of: 2) ? "intentions" : "6857", locale: "en", limit: 25)
            durations.append(start.duration(to: clock.now))
            XCTAssertFalse(hits.isEmpty)
        }
        return durations.sorted()
    }
}
