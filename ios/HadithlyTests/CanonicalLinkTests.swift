import XCTest
@testable import Hadithly

/// F3 gate: canonical Universal Link parsing on the iOS boundary. Mirrors
/// `backend/convex/lib/canonicalLinks.ts` and the Android parser so all
/// three surfaces accept and reject the same links.
final class CanonicalLinkTests: XCTestCase {
    func testRejectsAmbiguousAndUnsupportedProviders() throws {
        for query in ["provider", "provider=", "provider=unknown", "provider=sunnah_now&provider=sunnah_com"] {
            let url = try XCTUnwrap(URL(string: "https://hadithly.app/hadith/bukhari/713?\(query)"))
            XCTAssertNil(CanonicalHadithLink.parse(url))
        }
    }

    func testQualifiedPathsAndExistingQueriesAgree() throws {
        let path = try XCTUnwrap(URL(string: "https://hadithly.app/hadith/sunnah_com/muslim/0"))
        let query = try XCTUnwrap(URL(string: "https://hadithly.app/hadith/muslim/0?provider=sunnah_com"))
        let parsed = try XCTUnwrap(CanonicalHadithLink.parse(path))
        XCTAssertEqual(parsed.dailyTarget?.canonicalId, "sunnah_com:muslim:0")
        XCTAssertEqual(parsed, CanonicalHadithLink.parse(query))
        XCTAssertNil(
            CanonicalHadithLink.parse(try XCTUnwrap(URL(string: path.absoluteString + "?provider=sunnah_now"))))
        XCTAssertNil(
            CanonicalHadithLink.parse(try XCTUnwrap(URL(string: "https://hadithly.app/hadith/unknown/muslim/0"))))
    }

    func testParsesCanonicalLink() {
        let link = CanonicalHadithLink.parse(URL(string: "https://hadithly.app/hadith/bukhari/57")!)
        XCTAssertEqual(link?.collectionSlug, "bukhari")
        XCTAssertEqual(link?.providerHadithId, "57")
    }

    func testParsesDottedSubreferenceAndQueryParameters() {
        let link = CanonicalHadithLink.parse(
            URL(string: "https://hadithly.app/hadith/muslim/4.5?locale=ur&pos=v3")!
        )
        XCTAssertEqual(link?.collectionSlug, "muslim")
        XCTAssertEqual(link?.providerHadithId, "4.5")
    }

    func testToleratesTrailingSlashOnly() {
        XCTAssertNotNil(
            CanonicalHadithLink.parse(URL(string: "https://hadithly.app/hadith/nasai/1000/")!)
        )
    }

    func testCollectionNameFallsBackToSlug() {
        let known = CanonicalHadithLink.parse(
            URL(string: "https://hadithly.app/hadith/bukhari/57")!
        )
        XCTAssertEqual(known?.collectionName, "Sahih al-Bukhari")
        let unknown = CanonicalHadithLink.parse(
            URL(string: "https://hadithly.app/hadith/muwatta/7")!
        )
        XCTAssertEqual(unknown?.collectionName, "muwatta")
    }

    func testRejectsForeignHostAndScheme() {
        XCTAssertNil(CanonicalHadithLink.parse(URL(string: "http://hadithly.app/hadith/bukhari/57")!))
        XCTAssertNil(CanonicalHadithLink.parse(URL(string: "https://evil.example/hadith/bukhari/57")!))
        XCTAssertNil(
            CanonicalHadithLink.parse(
                URL(string: "https://hadithly.app.evil.example/hadith/bukhari/57")!
            )
        )
    }

    func testRejectsMalformedShapes() {
        for path in [
            "https://hadithly.app/hadith/bukhari",
            "https://hadithly.app/hadith/bukhari/57/extra",
            "https://hadithly.app/hadith//57",
            "https://hadithly.app/hadith//bukhari/57",
            "https://hadithly.app/hadith/bukhari/57//",
            "https://hadithly.app/hadith/bukhari/",
            "https://hadithly.app/hadith/Bukhari/57",
            "https://hadithly.app/hadith/bukhari/57abc",
            "https://hadithly.app/hadith/bukhari/57.",
            "https://hadithly.app/hadith/bukhari/.5",
            "https://hadithly.app/hadith/bukhari/0",
            "https://hadithly.app/hadith/bukhari/%35%37",
            "https://hadithly.app/hadith/bukhari%2F57",
            "https://hadithly.app/reader/bukhari/57",
            "https://hadithly.app/privacy/",
        ] {
            XCTAssertNil(
                CanonicalHadithLink.parse(URL(string: path)!),
                "should reject \(path)"
            )
        }
    }

    @MainActor
    func testRouterQueuesAndConsumesExactlyOnce() {
        let router = LinkRouter()
        XCTAssertEqual(router.handle(URL(string: "https://hadithly.app/hadith/bukhari/57")!), true)
        XCTAssertEqual(router.consumePending()?.providerHadithId, "57")
        XCTAssertNil(router.consumePending())
    }

    @MainActor
    func testRouterIgnoresMalformedLinks() {
        let router = LinkRouter()
        XCTAssertEqual(router.handle(URL(string: "https://hadithly.app/privacy/")!), false)
        XCTAssertNil(router.consumePending())
    }

    @MainActor
    func testRouterKeepsOnlyTheLatestLink() {
        let router = LinkRouter()
        router.handle(URL(string: "https://hadithly.app/hadith/bukhari/57")!)
        router.handle(URL(string: "https://hadithly.app/hadith/muslim/12")!)
        let consumed = router.consumePending()
        XCTAssertEqual(consumed?.collectionSlug, "muslim")
        XCTAssertEqual(consumed?.providerHadithId, "12")
    }
}

/// N1 gate: translated exact-target pushes route through the same canonical
/// boundary as Universal Links. Extra N1 keys (volumeId, locale, ai) ride
/// along harmlessly; malformed or stale targets never displace the reader.
final class NotificationTargetTests: XCTestCase {
    @MainActor
    func testNotificationRoutesToExactTarget() {
        let router = LinkRouter()
        let handled = router.handleNotification([
            "collectionSlug": "bukhari",
            "providerHadithId": "57",
            "volumeId": "2",
            "locale": "kk",
            "ai": "1",
            "hadithId": "sunnah_now:bukhari:57",
        ])
        XCTAssertTrue(handled)
        let link = router.consumePending()
        XCTAssertEqual(link?.collectionSlug, "bukhari")
        XCTAssertEqual(link?.providerHadithId, "57")
        XCTAssertNil(router.consumePending())
    }

    @MainActor
    func testDailyPushAndWidgetCarryTheSameExactTargetWithoutALanguageOverride() throws {
        let router = LinkRouter()
        let exact = DailyReaderTarget.legacy(collectionSlug: "bukhari", providerHadithId: "57")
        XCTAssertTrue(
            router.handleNotification([
                "collectionSlug": "bukhari", "providerHadithId": "57", "provider": "sunnah_now",
                "canonicalId": exact.canonicalId, "locale": "kk",
            ]))
        let push = ReaderOpenTarget.link(try XCTUnwrap(router.consumePending()))
        XCTAssertEqual(push.source, .notification)
        XCTAssertEqual(push.dailyTarget, exact)
        XCTAssertNil(push.position)
        XCTAssertTrue(router.handle(try XCTUnwrap(exact.widgetURL)))
        let widget = ReaderOpenTarget.link(try XCTUnwrap(router.consumePending()))
        XCTAssertEqual(widget.source, .widget)
        XCTAssertEqual(widget.dailyTarget, exact)
        XCTAssertNil(widget.position)
        XCTAssertFalse(
            router.handleNotification([
                "collectionSlug": "bukhari", "providerHadithId": "57", "provider": "sunnah_now",
                "canonicalId": "sunnah_now:muslim:57",
            ]))
        XCTAssertNil(router.consumePending())
    }

    func testExactDailySelectionRejectsSameNumberFromAnotherEditionOrCollection() {
        let exact = DailyReaderTarget.legacy(collectionSlug: "bukhari", providerHadithId: "57")
        func row(provider: String, collection: String, number: String, canonical: String) -> ReaderHadith {
            ReaderHadith(
                _id: "fixture", provider: provider, canonicalId: canonical, providerHadithId: number,
                collectionSlug: collection, volumeId: "2", chapterId: nil, arabicText: "نص", englishText: nil,
                narrator: nil, referenceDisplay: "57", collectionName: collection, chapterName: nil,
                authenticity: .init(
                    kind: "source", normalizedGrade: "sahih", claimScope: "hadith",
                    sourceLabel: "fixture", sourceName: "Fixture", sourceUrl: "https://example.invalid",
                    verificationMethod: "test"))
        }
        let correct = row(provider: "sunnah_now", collection: "bukhari", number: "57", canonical: exact.canonicalId)
        let grouped = [
            row(provider: "layered", collection: "bukhari", number: "57", canonical: exact.canonicalId),
            row(provider: "sunnah_now", collection: "muslim", number: "57", canonical: "sunnah_now:muslim:57"),
            row(provider: "sunnah_now", collection: "bukhari", number: "58", canonical: "sunnah_now:bukhari:58"),
            correct,
        ]
        XCTAssertEqual(grouped.filter(exact.matches), [correct])
    }

    @MainActor
    func testNotificationRejectsMalformedTargets() {
        let router = LinkRouter()
        // Malformed: non-numeric hadith id.
        XCTAssertFalse(router.handleNotification([
            "collectionSlug": "bukhari",
            "providerHadithId": "57abc",
        ]))
        // Malformed: slug breaks the canonical shape.
        XCTAssertFalse(router.handleNotification([
            "collectionSlug": "Bukhari",
            "providerHadithId": "57",
        ]))
        // Missing identity entirely.
        XCTAssertFalse(router.handleNotification(["locale": "kk"]))
        XCTAssertNil(router.consumePending())
    }

    @MainActor
    func testNotificationWithUnknownSlugStillQueuesForExactReaderResolution() {
        // Syntax routing is not a lookup. The Reader verifies whether the exact row exists.
        let router = LinkRouter()
        XCTAssertTrue(router.handleNotification([
            "collectionSlug": "nope",
            "providerHadithId": "57",
        ]))
        XCTAssertEqual(router.consumePending()?.collectionSlug, "nope")
    }

    @MainActor
    func testNotificationWithoutOptionalsStillRoutes() {
        let router = LinkRouter()
        XCTAssertTrue(router.handleNotification([
            "collectionSlug": "muslim",
            "providerHadithId": "12",
        ]))
        XCTAssertEqual(router.consumePending()?.providerHadithId, "12")
    }
}

/// F3: a canonical link carries no volume, so the reader locates the volume
/// holding the hadith from the source-provided outline counts.
final class CanonicalLinkVolumeTests: XCTestCase {
    private let outline = [
        OutlineVolume(volumeId: "1", title: "Volume 1", firstChapterTitle: nil, hadithCount: 7),
        OutlineVolume(volumeId: "2", title: "Volume 2", firstChapterTitle: nil, hadithCount: 51),
        OutlineVolume(volumeId: "3", title: "Volume 3", firstChapterTitle: nil, hadithCount: 44),
    ]

    func testResolvesVolumeBoundaries() {
        XCTAssertEqual(
            CanonicalHadithLink.parse(collectionSlug: "muslim", providerHadithId: "0")?.providerHadithId, "0")
        XCTAssertEqual(ReaderModel.volumeId(forHadithNumber: "1", in: outline), "1")
        XCTAssertEqual(ReaderModel.volumeId(forHadithNumber: "7", in: outline), "1")
        XCTAssertEqual(ReaderModel.volumeId(forHadithNumber: "8", in: outline), "2")
        XCTAssertEqual(ReaderModel.volumeId(forHadithNumber: "57", in: outline), "2")
        XCTAssertEqual(ReaderModel.volumeId(forHadithNumber: "58", in: outline), "2")
        XCTAssertEqual(ReaderModel.volumeId(forHadithNumber: "59", in: outline), "3")
        XCTAssertEqual(ReaderModel.volumeId(forHadithNumber: "102", in: outline), "3")
    }

    func testDottedSubreferenceUsesIntegerPart() {
        XCTAssertEqual(ReaderModel.volumeId(forHadithNumber: "4.5", in: outline), "1")
    }

    func testStaleNumbersFallBackToStart() {
        XCTAssertNil(ReaderModel.volumeId(forHadithNumber: "103", in: outline))
        XCTAssertNil(ReaderModel.volumeId(forHadithNumber: "9999", in: outline))
        let sparse = [
            OutlineVolume(
                volumeId: "2", title: "Example", hadithCount: 3, minProviderHadithId: "15", maxProviderHadithId: "17"),
            OutlineVolume(
                volumeId: "3", title: "Example", hadithCount: 2, minProviderHadithId: "3955",
                maxProviderHadithId: "19955"),
        ]
        XCTAssertEqual(ReaderModel.volumeId(forHadithNumber: "19955", in: sparse), "3")
        XCTAssertNil(ReaderModel.volumeId(forHadithNumber: "18", in: sparse))
        XCTAssertNil(ReaderModel.volumeId(forHadithNumber: "zero", in: outline))
        XCTAssertNil(ReaderModel.volumeId(forHadithNumber: "", in: outline))
        // A nil result keeps the reader on the first volume at page 1.
    }
}
