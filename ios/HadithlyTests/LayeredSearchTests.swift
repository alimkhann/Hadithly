import Foundation
import XCTest

@testable import Hadithly

final class LayeredSearchTests: XCTestCase {
    func testArabicMarksAndCJKSearchTerms() {
        XCTAssertEqual(LayeredSearchIndex.terms("السَّلَامُ عَلَيْكُمْ"), "السلام عليكم")
        XCTAssertEqual(LayeredSearchIndex.terms("慈悲・ＡＢＣ"), "慈 悲 abc")
        XCTAssertEqual(LayeredSearchIndex.terms("「仁」"), "仁")
        XCTAssertEqual(LayeredSearchIndex.terms("\" OR *"), "or")
    }

    func testPinnedBukhariSearchAndIndependentWithdrawal() async throws {
        guard ProcessInfo.processInfo.environment["HAD64_REAL_BUKHARI"] == "1" else {
            throw XCTSkip("Run against the owner-local pinned Sunnah.now registry on port 18754")
        }
        let client = try XCTUnwrap(LayeredContentClient(localAPI: URL(string: "http://127.0.0.1:18754")))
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
            selection: selection, installation: reopened, client: offline, appVersion: "0.1.0", installed: true)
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

        _ = try await reopened.recordAuthorization(
            collection: "bukhari", locale: "en", arabicDigest: base.manifestSHA256,
            translationDigest: translation.access.manifestSHA256, access: .init(arabic: base, translation: nil))
        let withdrawnLocation = await reader.searchLocation(englishHit, locale: "en")
        XCTAssertNil(withdrawnLocation)
        let afterWithdrawal = await reader.searchCoverage(locale: "en")
        XCTAssertEqual(afterWithdrawal, ["ar"])
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent("search-v1/bukhari/\(translation.access.manifestSHA256).sqlite")
                    .path))
        let retained = try await reader.search("6857", locale: "en", limit: 25)
        XCTAssertEqual(retained.first?.canonicalId, hit.canonicalId)

        let turns = pageTimes.sorted()
        print(
            "HAD64_REAL ios buildAndFirstQuery=\(buildTime) bytes=\(bytes) queryP50=\(queryTimes[9]) "
                + "queryP95=\(queryTimes[18]) coldReader=\(coldTime) offline100P50=\(turns[49]) "
                + "offline100P95=\(turns[94])")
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
