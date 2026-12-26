import ClerkConvex
import ConvexMobile
import RealityKit
import SwiftUI
import XCTest

@testable import Hadithly

final class ReaderModelsTests: XCTestCase {
    @MainActor
    func testShelfRotorUninstallsHiddenSceneAndRejectsRetiredLoad() {
        let rotor = ShelfRotor()
        let old = UUID()
        let current = UUID()
        let shelf = Entity()
        for _ in 0..<17 { shelf.addChild(Entity()) }

        rotor.beginLoad(old, direction: 1, aspectRatio: 1)
        XCTAssertTrue(rotor.install(shelf, load: old, focus: 3))
        XCTAssertNotNil(rotor.turn(at: 0))
        XCTAssertLessThan(shelf.children.filter(\.isEnabled).count, shelf.children.count)
        rotor.uninstall()
        XCTAssertNil(rotor.turn(at: 0))
        XCTAssertFalse(rotor.install(shelf, load: old, focus: 3))

        rotor.beginLoad(current, direction: -1, aspectRatio: 0.75)
        rotor.uninstall(load: old)
        XCTAssertTrue(rotor.isCurrent(load: current))
        XCTAssertTrue(rotor.install(shelf, load: current, focus: 3))
        XCTAssertEqual(rotor.turn(at: 0), 3)
        rotor.uninstall(load: current)
    }

    @MainActor
    func testShelfOpeningGeometryProjectsVisibleModelInsteadOfShelfStage() throws {
        let viewport = CGSize(width: 390, height: 420)
        let points = [
            SIMD3<Float>(-0.34, -0.5, 0), SIMD3<Float>(-0.34, 0.5, 0),
            SIMD3<Float>(0.34, -0.5, 0), SIMD3<Float>(0.34, 0.5, 0),
        ]
        let centered = try XCTUnwrap(ShelfRotor.projectedCoverSize(worldPoints: points, viewport: viewport))
        let nearer = try XCTUnwrap(
            ShelfRotor.projectedCoverSize(
                worldPoints: points.map { $0 + SIMD3<Float>(0, 0, 0.48) }, viewport: viewport))
        let widerViewport = try XCTUnwrap(
            ShelfRotor.projectedCoverSize(
                worldPoints: points, viewport: .init(width: 820, height: viewport.height)))
        XCTAssertGreaterThan(centered.width, 150)
        XCTAssertLessThan(centered.width, viewport.width)
        XCTAssertGreaterThan(nearer.width, centered.width)
        XCTAssertEqual(widerViewport.width, centered.width, accuracy: 0.001)
        XCTAssertEqual(widerViewport.height, centered.height, accuracy: 0.001)
        XCTAssertNil(
            ShelfRotor.projectedCoverSize(
                worldPoints: points.map { $0 + SIMD3<Float>(0, 0, 10) }, viewport: viewport))

        let fallback = try XCTUnwrap(
            ShelfRotor().openingCoverGeometry(
                source: .libraryCollection("bukhari"), focus: 0, viewport: viewport))
        XCTAssertEqual(fallback.size, ShelfRotor.placeholderCoverSize(in: viewport))
        XCTAssertFalse(fallback.boardOnly)
    }

    @MainActor
    func testLibraryProgressFallbackDoesNotInventCountsOrUnknownHistory() {
        typealias Summary = LibraryModel.ProgressSummary
        let slug = "samt-bukhari"
        XCTAssertNil(Summary.resolved(slug: slug, summary: nil, position: .absent, ready: false))
        XCTAssertEqual(Summary.resolved(slug: slug, summary: nil, position: .absent, ready: true)?.state, "unopened")
        let local = Summary.resolved(slug: slug, summary: nil, position: .exact, ready: true)
        XCTAssertEqual(local?.state, "in_progress")
        XCTAssertNil(local?.readOrdinal)
        XCTAssertNil(local?.totalHadiths)
        XCTAssertEqual(Summary.resolved(slug: slug, summary: nil, position: .stale, ready: true)?.state, "stale")
        let unavailable = Summary(collectionSlug: slug, state: "unavailable", totalHadiths: nil, readOrdinal: nil)
        XCTAssertEqual(
            Summary.resolved(slug: slug, summary: unavailable, position: .exact, ready: true)?.state, "in_progress")
        XCTAssertEqual(
            Summary.resolved(slug: slug, summary: unavailable, position: .absent, ready: true)?.state, "unopened")
        XCTAssertEqual(Summary.resolved(slug: slug, summary: unavailable, position: .absent, ready: false), unavailable)
        let authoritative = Summary(collectionSlug: slug, state: "completed", totalHadiths: 40, readOrdinal: 40)
        XCTAssertEqual(
            Summary.resolved(slug: slug, summary: authoritative, position: .absent, ready: false), authoritative)
        XCTAssertEqual(
            Summary.resolved(slug: "fawaz-ara-bukhari", summary: authoritative, position: .absent, ready: true)?.state,
            "unopened")
    }

    func testLibraryCaptionFeatherRespectsTitleDirectionAndWidth() {
        XCTAssertEqual(LibraryTitleFade.direction(for: "Sahih Muslim", fallback: .rightToLeft), .leftToRight)
        XCTAssertEqual(LibraryTitleFade.direction(for: "صحيح مسلم", fallback: .leftToRight), .rightToLeft)
        XCTAssertEqual(LibraryTitleFade.direction(for: " ٩٤ صحيح البخاري", fallback: .leftToRight), .rightToLeft)
        XCTAssertEqual(LibraryTitleFade.direction(for: "123", fallback: .rightToLeft), .rightToLeft)
        XCTAssertEqual(LibraryTitleFade.opaqueFraction(width: 176), 0.875, accuracy: 0.001)
        XCTAssertEqual(LibraryTitleFade.opaqueFraction(width: 40), 0.75, accuracy: 0.001)
        XCTAssertEqual(LibraryTitleFade.opaqueFraction(width: 0), 1)
    }

    func testNawawiSavedEntryRetainsTheReviewedIdentifier() {
        let ref = HadithRef(
            hadithId: "reviewed-nawawi40-saved", collectionSlug: "sunnah-com-nawawi40", collectionName: "Nawawi 40",
            volumeId: nil, hadithNumber: "1500010", arabicText: "", englishText: nil, referenceDisplay: "Nawawi 10",
            provider: "sunnah_com")
        let target = ReaderOpenTarget.saved(ref, origin: nil)
        XCTAssertEqual(target.hadithNumber, "1500010")
        XCTAssertEqual(target.savedHadithId, ref.hadithId)
        XCTAssertEqual(target.savedReferenceProvider, "sunnah_com")
    }

    func testCollectionAndContinueRejectForeignEditionOrProviderProgress() throws {
        let now = Date(timeIntervalSince1970: 1)
        let exact = try XCTUnwrap(
            ReadingPosition.legacy(
                collectionSlug: "bukhari", providerHadithId: "57", volumeId: "2", updatedAt: 1_000))
        let foreign = try XCTUnwrap(
            ReadingPosition.legacy(
                collectionSlug: "muslim", providerHadithId: "57", volumeId: "2", updatedAt: 1_000))
        func entry(_ refCollection: String, _ position: ReadingPosition, _ provider: String) -> ProgressEntry {
            ProgressEntry(
                collectionSlug: "bukhari",
                hadith: HadithRef(
                    hadithId: "local", collectionSlug: refCollection, collectionName: "Source",
                    volumeId: "2", hadithNumber: "57", arabicText: "", englishText: nil,
                    referenceDisplay: "57", provider: provider),
                position: position, updatedAt: now)
        }
        let valid = entry("bukhari", exact, "sunnah_now")
        let origin = ReaderEntrySource.libraryCollection("bukhari")
        XCTAssertEqual(
            ReaderOpenTarget.collection(
                slug: "bukhari", name: "Bukhari", progress: valid, origin: origin
            ).position, exact)
        XCTAssertEqual(ContinueWidgetRoute.target(from: [valid])?.position, exact)
        for invalid in [
            entry("muslim", exact, "sunnah_now"),
            entry("bukhari", foreign, "sunnah_now"),
            entry("bukhari", exact, "sunnah_com"),
        ] {
            let target = ReaderOpenTarget.collection(
                slug: "bukhari", name: "Bukhari", progress: invalid, origin: origin)
            XCTAssertEqual(target.slug, "bukhari")
            XCTAssertEqual(target.source, .collection)
            XCTAssertNil(target.position)
            XCTAssertNil(target.hadithNumber)
            XCTAssertNil(ContinueWidgetRoute.target(from: [invalid]))
        }
    }

    func testResumeRoutesByAnchorRatherThanPrintedReferenceLabel() throws {
        let position = try XCTUnwrap(
            ReadingPosition.legacy(
                collectionSlug: "bukhari", providerHadithId: "57", volumeId: "2", updatedAt: 1_000))
        let ref = HadithRef(
            hadithId: "source-ref", collectionSlug: "bukhari", collectionName: "Bukhari",
            volumeId: "1", hadithNumber: "812", arabicText: "", englishText: nil,
            referenceDisplay: "Bukhari 812", provider: "sunnah_now")
        let entry = ProgressEntry(
            collectionSlug: "bukhari", hadith: ref, position: position, updatedAt: Date(timeIntervalSince1970: 1))
        let target = try XCTUnwrap(ContinueWidgetRoute.target(from: [entry]))
        XCTAssertEqual(target.hadithNumber, "57")
        XCTAssertEqual(target.volumeId, "2")
        XCTAssertEqual(target.position, position)
    }

    func testAuthoritativeCatalogNeverInventsUnavailableStandardRoutesAndUsesCanonicalArtwork() throws {
        let admitted = [
            ("fawaz-ara-abudawud", "Abu Dawud"), ("fawaz-ara-muslim", "Muslim"),
            ("bukhari", "Bukhari"), ("fawaz-ara-bukhari", "Bukhari RU"),
        ]
        let rows = LibraryEditionGroup.readerRows(admitted: admitted, authoritativeCatalog: true)
        XCTAssertEqual(rows.map(\.slug), ["bukhari", "fawaz-ara-bukhari", "fawaz-ara-muslim", "fawaz-ara-abudawud"])
        let groups = LibraryEditionGroup.visible(rows)
        XCTAssertEqual(groups.map(\.id), ["bukhari", "muslim", "abu-dawood"])
        let muslim = try XCTUnwrap(groups.first { $0.id == "muslim" })
        XCTAssertEqual(muslim.readingEdition.slug, "fawaz-ara-muslim")
        XCTAssertEqual(ShelfBook.match(muslim)?.position, 2)
        XCTAssertNil(LibraryEditionGroup.selection(of: "muslim", in: groups))
        XCTAssertNil(LibraryEditionGroup.selection(of: "mishkat-al-masabih", in: groups))
        XCTAssertTrue(LibraryEditionGroup.readerRows(admitted: [], authoritativeCatalog: true).isEmpty)
        XCTAssertEqual(LibraryEditionGroup.readerRows(admitted: [], authoritativeCatalog: false).count, 7)
    }

    @MainActor
    func testCatalogArtworkUsesExactWorkAliasesAndSharesAuthoredFrontWithShelf() throws {
        XCTAssertEqual(CatalogBookArtwork.legacyPosition(for: "fawaz-ara-muslim"), 2)
        XCTAssertEqual(CatalogBookArtwork.legacyPosition(for: "samt-bukhari"), 1)
        XCTAssertFalse(CatalogBookArtwork.hasCover(for: "unknown-unmapped-book"))
        let authored = try XCTUnwrap(CatalogBookArtwork.entry(for: "samt-muwatta-malik"))
        XCTAssertEqual(authored.key, "muwatta-malik")
        XCTAssertEqual(CatalogBookArtwork.entry(for: "fawaz-ara-malik")?.key, authored.key)
        XCTAssertNotNil(CatalogBookArtwork.assetURL(for: authored))
        XCTAssertNotNil(CatalogBookArtwork.assetURL(for: authored, texture: true))
        let group = try XCTUnwrap(LibraryEditionGroup.visible([("samt-muwatta-malik", "Muwatta")]).first)
        XCTAssertEqual(ShelfBook.match(group)?.artworkKey, authored.key)
        let legacyBoard = CollectionCover.catalog(slug: "bukhari", boardOnly: true)
        let newBoard = CollectionCover.catalog(slug: "samt-muwatta-malik", boardOnly: true)
        XCTAssertEqual(legacyBoard.aspectRatio, newBoard.aspectRatio)
        XCTAssertEqual(legacyBoard.aspectRatio, 720.0 / 1024.0, accuracy: 0.0001)
        XCTAssertEqual(CollectionCover.catalog(slug: "bukhari").aspectRatio, 0.66, accuracy: 0.0001)
    }

    @MainActor
    func testLibraryCaptionShowsOnlyVerifiedLanguageNotReadingPreference() {
        XCTAssertEqual(
            OfflineStore.ReaderCoverage(translated: nil, total: 5758, downloaded: false)
                .displayLocale(requested: "ru"), "ar")
        XCTAssertEqual(
            OfflineStore.ReaderCoverage(translated: 0, total: 42, downloaded: false)
                .displayLocale(requested: "kk"), "ar")
        XCTAssertEqual(
            OfflineStore.ReaderCoverage(translated: 43, total: 42, downloaded: false)
                .displayLocale(requested: "kk"), "ar")
        XCTAssertEqual(
            OfflineStore.ReaderCoverage(translated: 7477, total: 7565, downloaded: true)
                .displayLocale(requested: "ru"), "ru")
        XCTAssertEqual(
            OfflineStore.ReaderCoverage(translated: 41, total: 42, downloaded: false)
                .displayLocale(requested: "kk"), "kk")
        XCTAssertEqual(
            OfflineStore.ReaderCoverage(translated: 42, total: 42, downloaded: true)
                .displayLocale(requested: "ar"), "ar")
    }

    @MainActor
    func testFreshLibraryCoverageUsesCanonicalCountThenFractionAndKeepsUnknownSeparate() throws {
        let first = LibraryEditionGroup.Edition(slug: "first", name: "First")
        let later = LibraryEditionGroup.Edition(slug: "later", name: "Later")
        let unverified = LibraryEditionGroup.Edition(slug: "unverified", name: "Unverified")
        let firstCoverage = try XCTUnwrap(TranslationCoverage(translated: 600, total: 3_000))
        let laterCoverage = try XCTUnwrap(TranslationCoverage(translated: 500, total: 750))
        let coverage = [first.slug: firstCoverage, later.slug: laterCoverage]
        for editions in [[first, unverified, later], [later, unverified, first]] {
            XCTAssertEqual(LibraryFreshOpen.bestCoveredEdition(in: editions) { coverage[$0] }, first)
        }
        let tied = [
            first.slug: firstCoverage, later.slug: try XCTUnwrap(TranslationCoverage(translated: 600, total: 750)),
        ]
        XCTAssertEqual(LibraryFreshOpen.bestCoveredEdition(in: [first, later]) { tied[$0] }, later)
        XCTAssertNil(LibraryFreshOpen.bestCoveredEdition(in: [unverified]) { coverage[$0] })
        XCTAssertNil(TranslationCoverage(translated: 9, total: 8))
        XCTAssertEqual(LibraryFreshOpen.bestCoveredEdition(in: [first, later]) { _ in firstCoverage }, first)
    }

    func testFreshLibraryDiscoversLaterEditionsEvenWhenTwoAreVisible() throws {
        let rows = ["bukhari", "samt-bukhari", "fawaz-ara-bukhari", "fawaz-ara-bukhari1", "sunnah-com-bukhari"]
            .map { (slug: $0, name: $0) }
        let firstPage = try XCTUnwrap(LibraryEditionGroup.visible(Array(rows.prefix(2))).first)
        let groupWithRemainingPage = try XCTUnwrap(LibraryEditionGroup.visible(rows).first)
        XCTAssertTrue(firstPage.mayHaveUnloadedEditions(catalogIncomplete: true))
        XCTAssertFalse(groupWithRemainingPage.mayHaveUnloadedEditions(catalogIncomplete: false))
        XCTAssertEqual(firstPage.id, groupWithRemainingPage.id)
        XCTAssertEqual(groupWithRemainingPage.editions.count, 5)
        XCTAssertTrue(groupWithRemainingPage.routeSlugs.contains("sunnah-com-bukhari"))
        XCTAssertFalse(groupWithRemainingPage.routeSlugs.contains("mhashim6-bukhari"))
    }

    @MainActor
    func testColdPublishedProfileKeepsAccountAndReferenceBoundChoices() throws {
        let first = LibrarySyncSession(id: "one", subject: UUID().uuidString)
        let second = LibrarySyncSession(id: "two", subject: UUID().uuidString)
        let key = PublishedReadingProfile.key(reference: "bukhari", subject: first.subject)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let client = ConvexClientWithAuth(deploymentUrl: "http://127.0.0.1:9", authProvider: ClerkConvexAuthProvider())
        var globalPreferences = ReaderPreferences()
        var globalLanguageWrites: [String] = []
        func reader(_ slug: String) -> ReaderModel {
            let model = ReaderModel(
                convex: client, collectionSlug: slug, collectionName: "Fixture",
                language: globalPreferences.translationLocale, isSignedIn: { true },
                currentPreferences: { globalPreferences },
                setReadingLanguage: { code in
                    globalLanguageWrites.append(code)
                    globalPreferences.translationLocale = code
                })
            model.updateReadingBinding(first)
            return model
        }
        func choice(_ id: String) -> PublishedLayerChoice {
            PublishedLayerChoice(
                .init(
                    manifestSHA256: String(repeating: id, count: 64), locale: "ru", editionId: id,
                    publisher: "Fixture", revision: "1", passageCount: 1))
        }
        let original = reader("samt-bukhari")
        original.selectPublishedLanguage("ru")
        globalPreferences.arabicVisible = false
        globalPreferences.translationVisible = true
        XCTAssertFalse(original.readingChannels.arabic)
        XCTAssertTrue(original.readingChannels.translation)
        original.preferPublished(choice("a"))
        original.comparePublished(choice("b"))
        original.allowPublishedFallback(true)
        let saved = original.publishedProfile
        XCTAssertEqual(globalPreferences.translationLocale, "ru")
        XCTAssertNil(saved.language)
        let cold = reader("samt-bukhari")
        XCTAssertEqual(cold.publishedProfile, saved)
        XCTAssertEqual(cold.language, "ru")
        original.updateReadingBinding(second)
        XCTAssertEqual(original.language, "ru")
        XCTAssertNil(original.publishedProfile.language)
        XCTAssertTrue(original.publishedProfile.preferred.isEmpty)
        XCTAssertNil(original.publishedProfile.comparison)
        original.updateReadingBinding(first)
        XCTAssertEqual(original.publishedProfile, saved)
        let siblingReader = reader("fawaz-ara-bukhari")
        XCTAssertEqual(siblingReader.language, "ru")
        let sibling = siblingReader.publishedProfile
        XCTAssertNil(sibling.language)
        XCTAssertFalse(siblingReader.readingChannels.arabic)
        XCTAssertTrue(siblingReader.readingChannels.translation)
        siblingReader.setLanguage("ar")
        XCTAssertTrue(siblingReader.readingChannels.arabic)
        XCTAssertFalse(siblingReader.readingChannels.translation)
        siblingReader.setLanguage("ru")
        XCTAssertFalse(siblingReader.readingChannels.arabic)
        XCTAssertTrue(siblingReader.readingChannels.translation)
        XCTAssertTrue(sibling.preferred.isEmpty)
        XCTAssertNil(sibling.comparison)
        XCTAssertFalse(sibling.allowFallback)
        XCTAssertEqual(reader("samt-bukhari").publishedProfile, saved)
        let data = try XCTUnwrap(UserDefaults.standard.data(forKey: key))
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy["language"] = "en"
        legacy["arabicVisible"] = true
        legacy["translationVisible"] = false
        let knownSourceData = try JSONSerialization.data(withJSONObject: legacy)
        UserDefaults.standard.set(knownSourceData, forKey: key)
        let knownSource = reader("samt-bukhari")
        XCTAssertEqual(knownSource.language, "ru")
        XCTAssertEqual(knownSource.publishedProfile, saved)
        XCTAssertFalse(knownSource.readingChannels.arabic)
        XCTAssertTrue(knownSource.readingChannels.translation)
        XCTAssertEqual(UserDefaults.standard.data(forKey: key), knownSourceData)
        legacy.removeValue(forKey: "sourceReferenceEdition")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        UserDefaults.standard.set(legacyData, forKey: key)
        for reference in ["samt-bukhari", "fawaz-ara-bukhari"] {
            let reopened = reader(reference)
            XCTAssertEqual(reopened.language, "ru")
            let profile = reopened.publishedProfile
            XCTAssertNil(profile.language)
            XCTAssertFalse(reopened.readingChannels.arabic)
            XCTAssertTrue(reopened.readingChannels.translation)
            XCTAssertTrue(profile.preferred.isEmpty)
            XCTAssertNil(profile.comparison)
            XCTAssertFalse(profile.allowFallback)
        }
        XCTAssertEqual(UserDefaults.standard.data(forKey: key), legacyData)
        XCTAssertEqual(globalPreferences.translationLocale, "ru")
        XCTAssertEqual(globalLanguageWrites, ["ru"])

        UserDefaults.standard.set(data, forKey: key)
        let anotherEdition = reader("fawaz-ara-bukhari")
        anotherEdition.selectPublishedLanguage("ur")
        XCTAssertEqual(anotherEdition.language, "ur")
        XCTAssertEqual(globalPreferences.translationLocale, "ur")
        XCTAssertEqual(globalLanguageWrites, ["ru", "ur"])
        XCTAssertEqual(UserDefaults.standard.data(forKey: key), data)
        let reopenedExact = reader("samt-bukhari")
        XCTAssertEqual(reopenedExact.language, "ur")
        XCTAssertEqual(reopenedExact.publishedProfile, saved)
    }

    func testOnlyAnExactSearchHitOverridesHiddenTranslation() {
        let arabic = ReaderPassageWindow.Channels(arabic: true, translation: false)
        XCTAssertFalse(arabic.readsPrimary(language: "en", exactSearchHit: false))
        XCTAssertTrue(arabic.readsPrimary(language: "en", exactSearchHit: true))
        let bilingual = ReaderPassageWindow.Channels(arabic: true, translation: true)
        XCTAssertTrue(bilingual.readsPrimary(language: "en", exactSearchHit: false))
        XCTAssertFalse(bilingual.readsPrimary(language: "ar", exactSearchHit: false))
    }

    func testDeniedPublicationNeverCountsAsAnOmissionOrBlocksHiddenChannels() {
        let denied = PublishedReadingOutcome.unavailable(.accessUnavailable)
        let gap = PublishedReadingOutcome.unavailable(.missingText)
        let arabic = ReaderPassageWindow.Channels(arabic: true, translation: false)
        let bilingual = ReaderPassageWindow.Channels(arabic: true, translation: true)
        let translation = ReaderPassageWindow.Channels(arabic: false, translation: true)
        XCTAssertTrue(arabic.canContinue(language: "en", main: denied, comparison: denied))
        XCTAssertFalse(bilingual.canContinue(language: "en", main: denied, comparison: nil))
        XCTAssertFalse(bilingual.canContinue(language: "en", main: gap, comparison: denied))
        XCTAssertTrue(bilingual.canContinue(language: "en", main: gap, comparison: nil))
        XCTAssertFalse(translation.canContinue(language: "en", main: gap, comparison: nil))
        XCTAssertTrue(
            translation.canContinue(
                language: "ru", main: .unavailable(.unavailable), comparison: nil, arabicFallbackAvailable: true))
        XCTAssertFalse(
            translation.canContinue(
                language: "ru", main: .unavailable(.unavailable), comparison: nil))
        XCTAssertFalse(
            translation.canContinue(
                language: "ru", main: denied, comparison: nil, arabicFallbackAvailable: true))
    }

    func testMeasuredWindowRetainsExactPassageIdentityAndStopsAtEditionBoundaries() throws {
        func passage(
            _ number: Int, volume: String = "v", version: String = "a", id: String? = nil, chapter: String? = nil
        ) -> ReaderPageResult {
            let canonical = id ?? "canonical-\(number)"
            let row = ReaderHadith(
                _id: canonical, provider: "layered", canonicalId: canonical, providerHadithId: canonical,
                collectionSlug: "work", volumeId: volume, chapterId: nil, arabicText: "نص",
                englishText: nil, narrator: nil, referenceDisplay: "Ref. \(number)", collectionName: "Book",
                chapterName: chapter,
                authenticity: ReaderAuthenticity(
                    kind: "unverified", normalizedGrade: nil, claimScope: "none", sourceLabel: "Print",
                    sourceName: "Publisher", sourceUrl: "https://example.org", verificationMethod: "unavailable"),
                layeredArabicIndexSHA256: "index-\(number)",
                layeredArabicEdition: .init(
                    editionId: "print", publisher: "Publisher", sourceUrl: "https://example.org", revision: "1",
                    snapshotSHA256: "snapshot"),
                layeredLegacyAnchor: .init(
                    provider: "publisher", collectionSlug: "legacy", providerHadithId: "x-\(number)"))
            return ReaderPageResult(
                items: [row], page: number, pageSize: 1, totalPages: 30, hasMore: number < 30,
                contentVersion: version, paginationVersion: 3, pageKey: "key-\(number)")
        }

        var window = try XCTUnwrap(ReaderPassageWindow(passage(17)))
        func measured(_ origin: Double, _ total: Double, viewport: Double = 800, revision: String = "body")
            -> ReaderPassageWindow.Layout
        {
            .init(
                originRowHeight: origin, contentHeight: total, viewportHeight: viewport, width: 320,
                revision: revision)
        }
        for invalid in [0.0, -1, .nan, .infinity] {
            XCTAssertNil(window.nextIndex(in: measured(invalid, 1_600)))
        }
        XCTAssertNil(window.nextIndex(in: measured(400, 399)))
        XCTAssertEqual(window.nextIndex(in: measured(1_500, 1_600)), 17)
        XCTAssertNil(window.nextIndex(in: measured(4_800, 4_800)))
        XCTAssertEqual(window.nextIndex(in: measured(400, 820)), 17)
        XCTAssertEqual(window.nextIndex(in: measured(340, 340)), 17)
        XCTAssertFalse(window.accepts(passage(18, version: "b")))
        XCTAssertFalse(window.accepts(passage(18, volume: "other")))
        XCTAssertFalse(window.accepts(passage(19)))
        XCTAssertFalse(window.accepts(passage(18, id: "canonical-17")))
        func request(index: Int = 17, account: Int = 1, generation: Int = 1, origin: String = "17", access: Int = 0)
            -> ReaderPassageWindow.Demand
        {
            .init(
                access: access, generation: generation, account: account, revision: 1, epoch: 1,
                index: index, origin: origin, channels: .init(arabic: true, translation: true))
        }
        let nearLimit = measured(340, 4_700)
        let chapterStart = passage(17, chapter: "First")
        let nextChapter = passage(18, chapter: "Second")
        let sameChapter = passage(18, chapter: "First")
        var boundaryWindow = try XCTUnwrap(ReaderPassageWindow(chapterStart))
        XCTAssertTrue(ReaderChapterBoundaries.openingIndices(in: chapterStart.items + nextChapter.items).contains(1))
        XCTAssertFalse(ReaderChapterBoundaries.openingIndices(in: chapterStart.items + sameChapter.items).contains(1))
        let chapterProbe = try XCTUnwrap(boundaryWindow.probe(nextChapter, for: request(), layout: nearLimit))
        let plainRowHeight = 60 + Double(Theme.Spacing.xl)
        let openingRowHeight = plainRowHeight + 44 + Double(Theme.Spacing.md)
        XCTAssertFalse(
            boundaryWindow.append(
                chapterProbe, measured: chapterProbe.measured(width: 320, height: openingRowHeight),
                current: request(), layout: nearLimit))
        let sameProbe = try XCTUnwrap(boundaryWindow.probe(sameChapter, for: request(), layout: nearLimit))
        XCTAssertTrue(
            boundaryWindow.append(
                sameProbe, measured: sameProbe.measured(width: 320, height: plainRowHeight),
                current: request(), layout: nearLimit))

        let layout = measured(340, 340)
        let initial = try XCTUnwrap(window.probe(passage(18), for: request(), layout: layout))
        let initialSize = initial.measured(width: 320, height: 290)
        for stale in [request(account: 3), request(generation: 2), request(origin: "42")] {
            XCTAssertFalse(window.append(initial, measured: initialSize, current: stale, layout: layout))
        }
        var review = ReaderPassageWindow.AccessReview()
        let before = try XCTUnwrap(review.receipt)
        XCTAssertEqual(initial.demand, request(access: before))
        let first = review.begin()
        let replacement = review.begin()
        review.finish(first)
        XCTAssertNil(review.receipt)
        XCTAssertFalse(window.append(initial, measured: initialSize, current: nil, layout: layout))
        review.finish(replacement)
        let after = request(access: try XCTUnwrap(review.receipt))
        XCTAssertFalse(window.append(initial, measured: initialSize, current: after, layout: layout))
        XCTAssertEqual(window.rows.map(\.internalId), ["canonical-17"])
        XCTAssertEqual(window.activeIndex(leading: window.rows.first), 16)
        XCTAssertNil(window.compactPageID(leading: window.rows.first))
        let probe = try XCTUnwrap(window.probe(passage(18), for: after, layout: layout))
        let size = probe.measured(width: 320, height: 290)
        XCTAssertFalse(window.append(probe, measured: nil, current: after, layout: layout))
        XCTAssertFalse(window.append(probe, measured: initialSize, current: after, layout: layout))
        XCTAssertFalse(window.append(probe, measured: size, current: after, layout: nil))
        let changed = measured(340, 340, revision: "large")
        XCTAssertFalse(window.append(probe, measured: size, current: after, layout: changed))
        XCTAssertFalse(window.append(probe, measured: size, current: after, layout: measured(330, 340)))
        for height in [0.0, -1, .nan, .infinity, 4_461] {
            let longOrInvalid = probe.measured(width: 320, height: height)
            XCTAssertFalse(window.append(probe, measured: longOrInvalid, current: after, layout: layout))
        }
        let wrongWidth = probe.measured(width: 321, height: 290)
        XCTAssertFalse(window.append(probe, measured: wrongWidth, current: after, layout: layout))
        XCTAssertFalse(window.needsReflow(for: changed.revision))
        XCTAssertTrue(window.append(probe, measured: size, current: after, layout: layout))
        XCTAssertFalse(window.needsReflow(for: layout.revision))
        XCTAssertTrue(window.needsReflow(for: changed.revision))
        XCTAssertNil(window.nextIndex(in: changed))
        let rebased = try XCTUnwrap(ReaderPassageWindow(passage(18)))
        XCTAssertFalse(rebased.needsReflow(for: changed.revision))
        XCTAssertEqual(rebased.nextIndex(in: changed), 18)
        XCTAssertFalse(window.append(probe, measured: size, current: after, layout: layout))
        let progress = ReaderScrollProgress()
        progress.fraction = 0.35
        let firstID = try XCTUnwrap(window.compactPageID(leading: window.rows.first))
        let nextID = try XCTUnwrap(window.compactPageID(leading: window.rows.last))
        progress.measurePage(id: firstID, frame: .init(minY: 160, height: 130), viewportHeight: 750)
        XCTAssertEqual(progress.pageFraction(for: firstID), 1)
        XCTAssertEqual(progress.pageFraction(for: nextID), 0.35)
        progress.measurePage(id: nextID, frame: .init(minY: 0, height: 1750), viewportHeight: 750)
        XCTAssertEqual(progress.pageFraction(for: nextID), 0)
        progress.measurePage(id: nextID, frame: .init(minY: -500, height: 1750), viewportHeight: 750)
        XCTAssertEqual(progress.pageFraction(for: nextID), 0.5)
        XCTAssertEqual(progress.pageFraction(for: nil), 0.35)
        XCTAssertEqual(progress.fraction, 0.35)
        XCTAssertEqual(window.nextIndex(in: measured(340, 630, viewport: 800)), 18)
        XCTAssertEqual(window.nextIndex(in: measured(340, 630, viewport: 520)), 18)
        XCTAssertEqual(window.nextIndex(in: measured(340, 3_119, viewport: 520)), 18)
        XCTAssertNil(window.nextIndex(in: measured(340, 3_120, viewport: 520)))
        XCTAssertNil(window.nextIndex(in: measured(340, 630, viewport: .infinity)))
        XCTAssertNil(window.nextIndex(in: measured(340, .nan, viewport: 800)))
        XCTAssertEqual(window.rows.map(\.internalId), ["canonical-17", "canonical-18"])
        let active = try XCTUnwrap(window.page(for: window.rows[1]))
        XCTAssertEqual(active.pageKey, "key-18")
        XCTAssertEqual(active.items.first?.layeredLegacyAnchor?.providerHadithId, "x-18")
        XCTAssertEqual(window.activeIndex(leading: nil), 16)
        let settled = window.activeIndex(leading: window.rows[1])
        XCTAssertEqual(settled, 17)
        let turns = ReaderPagePills.state(
            pageIndex: window.firstIndex, lastPageIndex: window.lastIndex,
            hasPreviousPage: true, hasNextPage: true, atLoadedPage: true,
            volumes: [], selectedVolumeId: "v")
        XCTAssertEqual(turns.previous?.target, .page(15))
        XCTAssertEqual(turns.next?.target, .page(18))
        XCTAssertEqual(window.activeIndex(leading: try XCTUnwrap(passage(28).items.first)), 16)
        XCTAssertNil(window.page(for: try XCTUnwrap(passage(19).items.first)))
        XCTAssertNil(ReaderPassageWindow(passage(30))?.nextIndex(in: measured(300, 300)))
        var history = ReaderPassageWindow.TurnHistory()
        let scope = ReaderPassageWindow.TurnHistory.Scope(
            account: 1, revision: 1, layout: "body", profile: .init())
        let other = ReaderPassageWindow.TurnHistory.Scope(
            account: 2, revision: 1, layout: "body", profile: .init())
        let next = try XCTUnwrap(ReaderPassageWindow(passage(19)))
        XCTAssertNil(history.previous(from: next, in: scope))
        history.commit(from: window, to: passage(19), in: scope)
        XCTAssertEqual(history.previous(from: next, in: scope)?.index, 16)
        XCTAssertEqual(window.activeIndex(leading: window.rows.last), 17)
        XCTAssertNil(history.previous(from: next, in: other))
        let changedEdition = try XCTUnwrap(ReaderPassageWindow(passage(19, version: "b")))
        XCTAssertNil(history.previous(from: changedEdition, in: scope))
        history.commit(from: next, to: passage(17), in: scope)
        XCTAssertNil(history.previous(from: next, in: scope))
        history.commit(from: window, to: passage(19), in: scope)
        history.commit(from: next, to: passage(29), in: scope)
        XCTAssertNil(history.previous(from: next, in: scope))
        let cold = try XCTUnwrap(ReaderPassageWindow(passage(18)))
        history.commit(from: next, to: passage(18), in: scope)
        XCTAssertEqual(history.continuationIndex(from: cold, in: scope, layout: layout), 18)
        XCTAssertEqual(history.following(from: cold, in: scope)?.index, 18)
        XCTAssertNil(history.following(from: cold, in: other))
        let older = try XCTUnwrap(ReaderPassageWindow(passage(17)))
        history.commit(from: cold, to: passage(17), in: scope)
        XCTAssertEqual(history.continuationIndex(from: older, in: scope, layout: layout), 17)
        history.commit(from: older, to: passage(18), in: scope)
        XCTAssertEqual(history.continuationIndex(from: cold, in: scope, layout: layout), 18)
        history.commit(from: cold, to: passage(19), in: scope)
        XCTAssertEqual(history.continuationIndex(from: next, in: scope, layout: layout), 19)
        var retainedHistory = ReaderPassageWindow.TurnHistory()
        retainedHistory.commit(
            from: window, to: passage(19), in: scope,
            keeping: .init(window: window, accessReceipt: 42, main: [:], comparison: [:], fallback: []))
        let cached = retainedHistory.returning(to: passage(17), in: scope, accessReceipt: 42)
        XCTAssertEqual(cached?.window.rows.map(\.internalId), ["canonical-17", "canonical-18"])
        XCTAssertNil(retainedHistory.returning(to: passage(17), in: scope, accessReceipt: 43))
        XCTAssertNil(retainedHistory.returning(to: passage(17), in: other, accessReceipt: 42))
        XCTAssertNil(retainedHistory.returning(to: passage(18), in: scope, accessReceipt: 42))
        retainedHistory.commit(from: next, to: passage(17), in: scope)
        XCTAssertNil(retainedHistory.continuationIndex(from: window, in: scope, layout: layout))
        for index in 19...30 {
            let demand = request(index: index - 1)
            guard let candidate = window.probe(passage(index), for: demand, layout: layout) else { break }
            let measurement = candidate.measured(width: 320, height: 300)
            XCTAssertTrue(window.append(candidate, measured: measurement, current: demand, layout: layout))
        }
        XCTAssertEqual(window.rows.count, 14)
        XCTAssertNil(window.nextIndex(in: measured(150, 1_200, viewport: 800)))
        var longer = try XCTUnwrap(ReaderPassageWindow(passage(17)))
        let longLayout = measured(900, 1_000)
        let longProbe = try XCTUnwrap(longer.probe(passage(18), for: request(), layout: longLayout))
        XCTAssertTrue(
            longer.append(
                longProbe, measured: longProbe.measured(width: 320, height: 1_500),
                current: request(), layout: longLayout))
        XCTAssertEqual(longer.rows.map(\.internalId), ["canonical-17", "canonical-18"])
    }

    func testPinnedEditionRequiresFallbackPermissionOnlyForItsLanguage() {
        var profile = PublishedReadingProfile()
        profile.preferred["ru"] = PublishedLayerChoice(
            .init(
                manifestSHA256: "pinned", locale: "ru", editionId: "edition",
                publisher: "Test publisher", revision: "1", passageCount: 1))
        XCTAssertFalse(profile.allowsResolution(for: "ru"))
        XCTAssertTrue(profile.allowsResolution(for: "en"))
        profile.allowFallback = true
        XCTAssertTrue(profile.allowsResolution(for: "ru"))
    }

    func testUnifiedReadingFallbackPreservesLanguageAndBoundsReads() async throws {
        struct Vector: Decodable {
            let name: String, locale: String, primary: String, outcome: String
            let allowFallback: Bool
            let candidates: [[String]]
            let reads: [String]
        }
        let url = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: "unified-reading-selection", withExtension: "json"))
        for test in try JSONDecoder().decode([Vector].self, from: Data(contentsOf: url)) {
            var reads: [String] = []
            let choices = test.candidates.map { row in
                LayeredLocalePage.Coverage(
                    manifestSHA256: row[1], locale: row[0], editionId: row[1],
                    publisher: "Test publisher", revision: "1", passageCount: 1)
            }
            let outcome: String
            do {
                (outcome, _) = try await PublishedReadingPolicy.read(
                    locale: test.locale,
                    allowFallback: test.allowFallback, inventory: { choices },
                    fetch: { candidate in
                        let digest = candidate?.id ?? test.primary
                        reads.append(digest)
                        let row = try XCTUnwrap(test.candidates.first { $0[1] == digest })
                        if row[2] == "missingText" { throw VerifiedPublishedOmission(digest: digest) }
                        if row[2] != "ready" { throw NSError(domain: row[2], code: 1) }
                        return "ready"
                    })
            } catch is VerifiedPublishedOmission { outcome = "missingText" } catch {
                outcome = (error as NSError).domain
            }
            XCTAssertEqual(outcome, test.outcome, test.name)
            XCTAssertEqual(reads, test.reads, test.name)
        }
    }

    func testSavedOrderGroupsOnlyKnownAliasesWithinTheSelectedFolderAndFacet() {
        func saved(_ slug: String, _ time: Double, folder: String = "a", favorite: Bool = true) -> SavedItemEntry {
            let date = Date(timeIntervalSince1970: time)
            let id = "\(slug):\(time)"
            let ref = HadithRef(
                hadithId: id, collectionSlug: slug, collectionName: "كتاب طويل جداً", volumeId: nil,
                hadithNumber: "8", arabicText: "", englishText: nil, referenceDisplay: "8 / 8 / 1")
            return SavedItemEntry(
                hadithId: id, createdAt: date, updatedAt: date, bookmarkCreatedAt: nil,
                favoriteCreatedAt: favorite ? date : nil, noteContent: nil, folderId: folder, hadith: ref)
        }
        let items = [
            saved("samt-bukhari", 2), saved("unmapped-b", 4), saved("bukhari", 5),
            saved("unmapped-a", 3), saved("muslim", 7, folder: "b"), saved("muslim", 8, favorite: false),
        ]
        let locale = Locale(identifier: "ar")
        let recent = SavedContentFilter.favorites.entries(in: items, folderId: "a")
        let original = SavedOrder.recent.rows(recent, locale: locale)
        XCTAssertEqual(original.map(\.item), [items[2], items[1], items[3], items[0]])
        XCTAssertTrue(original.compactMap(\.heading).isEmpty)
        let rows = SavedOrder.collection.rows(recent, locale: locale)
        XCTAssertEqual(rows.compactMap(\.heading).count, 3)
        let known = rows.filter { $0.heading != "كتاب طويل جداً" }
        XCTAssertEqual(known.map(\.item), [items[2], items[0]])
        XCTAssertEqual(known.compactMap(\.heading), ["Sahih al-Bukhari"])
        XCTAssertEqual(rows.filter { $0.heading == "كتاب طويل جداً" }.map(\.item), [items[3], items[1]])
        XCTAssertTrue(SavedOrder.collection.rows([], locale: locale).isEmpty)
    }

    func testEnglishDisplayTitlesPreserveExactSourceIdentity() throws {
        let original = "اسم المجموعة"
        let entries = [
            ("samt-nasai", "Sunan an-Nasa'i"),
            ("samt-nasaikubra", "Al-Sunan al-Kubra (an-Nasa'i)"),
            ("samt-bayhaqi", "Al-Sunan al-Kubra (al-Bayhaqi)"),
            ("samt-tahawi", "Sharh Ma'ani al-Athar (at-Tahawi)"),
            ("fawaz-ara-bukhari1", "Sahih al-Bukhari"),
            ("mishkat-al-masabih", "Mishkat al-Masabih"),
            ("hadeethenc-pilot", "Encyclopedia of Prophetic Hadiths"),
            ("samt-nasaikubra-future", original),
        ]
        for (slug, title) in entries {
            let card = try XCTUnwrap(LibraryEditionGroup.visible([(slug, original)]).first)
            XCTAssertEqual(card.title, title)
            XCTAssertEqual(card.editions.first?.slug, slug)
            XCTAssertEqual(card.editions.first?.name, original)
        }
        let distinct = LibraryEditionGroup.visible(entries.prefix(3).map { ($0.0, original) })
        XCTAssertEqual(distinct.count, 3)
        XCTAssertEqual(Set(distinct.map(\.title)).count, 3)
    }

    func testEnglishDisplayReferenceOnlyChangesExactCollectionPrefix() {
        let original = "صحيح البخاري"
        func display(_ slug: String, _ reference: String) -> String {
            LibraryEditionGroup.collectionDisplayReference(for: slug, original: original, reference: reference)
        }
        XCTAssertEqual(display("fawaz-ara-bukhari", original + " · 73"), "Sahih al-Bukhari · 73")
        XCTAssertEqual(display("fawaz-ara-bukhari", original), "Sahih al-Bukhari")
        XCTAssertEqual(display("fawaz-ara-bukhari", ""), "Sahih al-Bukhari")
        XCTAssertEqual(display("fawaz-ara-bukhari", original + " note"), original + " note")
        XCTAssertEqual(display("fawaz-ara-bukhari", "Edition citation: 73"), "Edition citation: 73")
        XCTAssertEqual(display("unknown", original + " · 73"), original + " · 73")
    }

    func testLibraryGroupsVerifiedWorksWithoutChangingEditionRoutes() throws {
        let groups = LibraryEditionGroup.visible([
            ("bukhari", "Sahih al-Bukhari"),
            ("hadeethenc", "HadeethEnc curated collection"),
            ("samt-bukhari", "Samt Bukhari, Sultaniyya edition"),
            ("hadeethenc", "Duplicate curated row"),
            ("fawaz-ara-bukhari1", "Sahih al-Bukhari"),
            ("mhashim6-bukhari", "Sahih al-Bukhari"),
            ("fawaz-ara-bukhari", "Sahih al-Bukhari"),
            ("unknown-bukhari", "Sahih al-Bukhari"),
        ])
        XCTAssertEqual(groups.map(\.id), ["bukhari", "hadeethenc", "unknown-bukhari"])
        let selected = try XCTUnwrap(LibraryEditionGroup.selection(of: "samt-bukhari", in: groups))
        XCTAssertEqual(selected.edition.slug, "samt-bukhari")
        XCTAssertEqual(selected.edition.name, "Samt Bukhari, Sultaniyya edition")
        XCTAssertEqual(selected.coverSlug, "bukhari")
        let plain = try XCTUnwrap(LibraryEditionGroup.selection(of: "fawaz-ara-bukhari1", in: groups))
        let original = try XCTUnwrap(LibraryEditionGroup.selection(of: "fawaz-ara-bukhari", in: groups))
        XCTAssertTrue(plain.edition.isUnvocalizedFawaz)
        XCTAssertFalse(original.edition.isUnvocalizedFawaz)
        XCTAssertNotEqual(plain.edition.slug, original.edition.slug)
    }

    func testOfficialSunnahComEditionSharesOnlyTheWorkAndKeepsItsExactRoute() throws {
        let slugs = [
            "bukhari", "sunnah-com-bukhari", "fawaz-ara-bukhari", "sunnah-com-nasai",
            "samt-nasaikubra", "sunnah-com-forty", "sunnah-com-nawawi40", "fawaz-ara-nawawi",
            "sunnah-com-qudsi40", "fawaz-ara-qudsi", "sunnah-com-riyadussalihin", "sunnah-com-unknown",
        ]
        let groups = LibraryEditionGroup.visible(slugs.map { ($0, $0) })
        let bukhari = try XCTUnwrap(groups.first { $0.id == "bukhari" })
        XCTAssertEqual(Set(bukhari.routeSlugs), Set(["bukhari", "sunnah-com-bukhari", "fawaz-ara-bukhari"]))
        XCTAssertEqual(bukhari.editions.first { $0.slug == "sunnah-com-bukhari" }?.source, "Sunnah.com")
        XCTAssertEqual(bukhari.editions.first { $0.slug == "bukhari" }?.source, "Sunnah.now")
        XCTAssertEqual(bukhari.readingEdition.slug, "fawaz-ara-bukhari")
        XCTAssertEqual(
            bukhari.readingEdition(language: "ru", preferred: "sunnah-com-bukhari", recent: nil) { _ in false }.slug,
            "sunnah-com-bukhari")
        XCTAssertEqual(
            LibraryEditionGroup.selection(of: "sunnah-com-nasai", in: groups)?.edition.slug, "sunnah-com-nasai")
        XCTAssertEqual(LibraryEditionGroup.workID(for: "sunnah-com-nasai"), "sunan-nasai")
        XCTAssertEqual(LibraryEditionGroup.workID(for: "samt-nasaikubra"), "samt-nasaikubra")
        XCTAssertEqual(groups.first { $0.id == "fawaz-ara-nawawi" }?.routeSlugs.count, 2)
        XCTAssertEqual(groups.first { $0.id == "sunnah-com-forty" }?.routeSlugs, ["sunnah-com-forty"])
        XCTAssertEqual(groups.first { $0.id == "sunnah-com-qudsi40" }?.routeSlugs, ["sunnah-com-qudsi40"])
        XCTAssertEqual(groups.first { $0.id == "sunnah-com-riyadussalihin" }?.title, "Riyad as-Salihin")
        XCTAssertEqual(groups.first { $0.id == "sunnah-com-unknown" }?.primary.source, "sunnah-com-unknown")
        XCTAssertTrue(LibraryEditionGroup.readerRows(admitted: [], authoritativeCatalog: true).isEmpty)
    }

    func testLibraryDefaultUsesOnlyVisibleOriginalFawazWithoutChangingOtherRoutes() throws {
        let legacy = ("bukhari", "Sahih al-Bukhari")
        let samt = ("samt-bukhari", "Samt Bukhari")
        let unvocalized = ("fawaz-ara-bukhari1", "Fawaz Bukhari without diacritics")
        let original = ("fawaz-ara-bukhari", "Fawaz Bukhari")
        let unreviewed = ("fawaz-ara-bukhari-future", "Unreviewed alias")
        let rows = [legacy, samt, unvocalized, original, unreviewed]
        let visible = LibraryEditionGroup.visible(rows)
        let bukhari = try XCTUnwrap(visible.first)
        XCTAssertEqual(bukhari.id, legacy.0)
        XCTAssertEqual(bukhari.primary.slug, legacy.0)
        XCTAssertEqual(bukhari.readingEdition.slug, original.0)
        func opening(
            _ language: String, pin: String? = nil, recent: String? = nil, installed: String? = nil
        ) -> String {
            bukhari.readingEdition(language: language, preferred: pin, recent: recent) { $0 == installed }.slug
        }
        XCTAssertEqual(opening("en"), legacy.0)
        let offline = bukhari.readingEdition(
            language: "en", preferred: nil, recent: nil, offlineBase: samt.0
        ) { _ in false }
        XCTAssertEqual(offline.slug, samt.0)
        let overridden = bukhari.readingEdition(
            language: "en", preferred: nil, recent: nil, supportsStandard: false
        ) { _ in false }
        XCTAssertEqual(overridden.slug, original.0)
        let partial = try XCTUnwrap(LibraryEditionGroup.visible([legacy, samt]).first)
        let fallback = partial.readingEdition(
            language: "en", preferred: nil, recent: nil, supportsStandard: false
        ) { _ in false }
        XCTAssertEqual(fallback.slug, samt.0)
        XCTAssertEqual(opening("ru"), original.0)
        XCTAssertEqual(opening("ar"), original.0)
        XCTAssertEqual(opening("en", recent: original.0), original.0)
        XCTAssertEqual(opening("ru", recent: legacy.0), legacy.0)
        XCTAssertEqual(opening("en", pin: samt.0, recent: legacy.0), samt.0)
        XCTAssertEqual(opening("en", pin: unreviewed.0), legacy.0)
        XCTAssertEqual(opening("ru", installed: samt.0), samt.0)
        XCTAssertEqual(LibraryEditionGroup.selection(of: legacy.0, in: visible)?.edition.slug, legacy.0)
        XCTAssertEqual(LibraryEditionGroup.selection(of: samt.0, in: visible)?.edition.slug, samt.0)
        XCTAssertEqual(visible.count, 2)

        let afterWithdrawal = LibraryEditionGroup.visible([legacy, samt, unvocalized, unreviewed])
        XCTAssertEqual(afterWithdrawal.first?.id, bukhari.id)
        XCTAssertEqual(afterWithdrawal.first?.readingEdition.slug, legacy.0)
        XCTAssertNil(LibraryEditionGroup.selection(of: original.0, in: afterWithdrawal))
        XCTAssertEqual(LibraryEditionGroup.visible([unvocalized]).first?.readingEdition.slug, unvocalized.0)
    }

    func testManualEditionChoiceSavesOnlyTheExactCurrentOwnerAndAdmittedEdition() throws {
        let defaultsName = "edition-choice-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let group = try XCTUnwrap(
            LibraryEditionGroup.visible([
                ("bukhari", "Sahih al-Bukhari"),
                ("samt-bukhari", "Samt Bukhari"),
            ]).first)
        let scope = UUID()
        let owner = LibrarySyncSession(id: "session-a", subject: "owner")
        let sameAccountNewSession = LibrarySyncSession(id: "session-b", subject: owner.subject)
        let choice = LibraryEditionChoice(workID: group.id, owner: scope, session: owner)
        let key = LibraryEditionGroup.referencePreference(group.id, subject: owner.subject)
        XCTAssertNil(defaults.string(forKey: key))
        XCTAssertFalse(
            choice.save(
                "samt-bukhari", in: group, currentOwner: UUID(), currentSession: owner, defaults: defaults))
        XCTAssertFalse(
            choice.save(
                "samt-bukhari", in: group, currentOwner: scope, currentSession: sameAccountNewSession,
                defaults: defaults))
        XCTAssertFalse(
            choice.save(
                "fawaz-ara-bukhari", in: group, currentOwner: scope, currentSession: owner, defaults: defaults))
        XCTAssertNil(defaults.string(forKey: key))
        XCTAssertTrue(
            choice.save(
                "samt-bukhari", in: group, currentOwner: scope, currentSession: owner, defaults: defaults))
        let pinned = defaults.string(forKey: key)
        XCTAssertEqual(pinned, "samt-bukhari")
        XCTAssertEqual(
            group.readingEdition(language: "en", preferred: pinned, recent: "bukhari") { _ in true }.slug,
            "samt-bukhari")
        XCTAssertNil(defaults.string(forKey: LibraryEditionGroup.referencePreference(group.id, subject: nil)))
    }

    func testLibrarySelectionDoesNotResurfaceAnEditionRemovedFromTheVisibleCatalog() {
        let phase = LibraryEditionGroup.visible([("fawaz-ara-malik", "Muwatta")])
        XCTAssertEqual(phase.first?.primary.slug, "fawaz-ara-malik")
        XCTAssertNil(LibraryEditionGroup.selection(of: "samt-muwatta-malik", in: phase))

        let next = LibraryEditionGroup.visible([("samt-muwatta-malik", "Muwatta Malik, Yahya recension")])
        XCTAssertEqual(next.first?.id, phase.first?.id)
        XCTAssertEqual(next.first?.primary.slug, "samt-muwatta-malik")
        XCTAssertNil(LibraryEditionGroup.selection(of: "fawaz-ara-malik", in: next))
    }

    func testMuslimCatalogPagesRemainOneExactWorkWithoutInventingUnadmittedEditions() {
        let first = [("fawaz-ara-muslim", "Sahih Muslim"), ("fawaz-ara-muslim1", "Sahih Muslim")]
        XCTAssertTrue(
            LibraryEditionGroup.visible(first).first?.mayHaveUnloadedEditions(catalogIncomplete: true) == true)
        let admitted =
            first + [
                ("muslim", "Sahih Muslim"), ("samt-muslim", "Sahih Muslim"),
                ("sunnah-com-muslim", "Sahih Muslim"),
            ]
        let groups = LibraryEditionGroup.visible(admitted)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.id, "muslim")
        XCTAssertEqual(Set(groups.first?.routeSlugs ?? []), Set(admitted.map { $0.0 }))
        XCTAssertNil(LibraryEditionGroup.selection(of: "mhashim6-muslim", in: groups))
        XCTAssertFalse(groups.first?.mayHaveUnloadedEditions(catalogIncomplete: false) ?? true)
    }

    func testLibraryPreservesBothCatalogPaginationInputsWhenRowsCollapse() {
        let groups = LibraryEditionGroup.visible([
            ("muslim", "Sahih Muslim"), ("samt-muslim", "Sahih Muslim, Turkish edition"),
            ("fawaz-ara-muslim", "Sahih Muslim"),
        ])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.routeSlugs, ["muslim", "samt-muslim", "fawaz-ara-muslim"])
        XCTAssertEqual(LibraryEditionGroup.layeredCursor("next", after: 0, groupCount: groups.count), "next")
        XCTAssertNil(LibraryEditionGroup.layeredCursor("next", after: 0, groupCount: 2))
        XCTAssertNil(LibraryEditionGroup.layeredCursor("next", after: -1, groupCount: 0))
    }

    func testReaderHadithInternalIdShape() throws {
        let json = """
        {
          "_id": "abc123",
          "provider": "sunnah_now",
          "canonicalId": "sunnah_now:bukhari:7",
          "providerHadithId": "7",
          "collectionSlug": "bukhari",
          "volumeId": "1",
          "arabicText": "نَمَّ",
          "englishText": "Deeds are by intentions.",
          "narrator": "Umar ibn al-Khattab",
          "referenceDisplay": "Sahih al-Bukhari · Hadith 7",
          "collectionName": "Sahih al-Bukhari",
          "chapterName": "Revelation",
          "authenticity": {
            "kind": "collection_scope",
            "normalizedGrade": "sahih",
            "claimScope": "collection",
            "sourceLabel": "Documented Sahih collection",
            "sourceName": "Sunnah.now",
            "sourceUrl": "https://sunnah.now/bukhari/about",
            "verificationMethod": "manual_collection_mapping"
          }
        }
        """
        let hadith = try JSONDecoder().decode(ReaderHadith.self, from: Data(json.utf8))
        XCTAssertEqual(hadith.internalId, "sunnah_now:bukhari:7")
        XCTAssertEqual(hadith.volumeId, "1")
        XCTAssertEqual(hadith.authenticity.displayLabel, "Sahih collection scope · Sunnah.now")
    }

    func testReaderPageDecodes() throws {
        let json = """
        {
          "items": [{
            "_id": "abc123",
            "provider": "sunnah_now",
            "canonicalId": "sunnah_now:bukhari:7",
            "providerHadithId": "7",
            "collectionSlug": "bukhari",
            "arabicText": "نَمَّ",
            "referenceDisplay": "Sahih al-Bukhari · Hadith 7",
            "collectionName": "Sahih al-Bukhari",
            "authenticity": {
              "kind": "collection_scope",
              "normalizedGrade": "sahih",
              "claimScope": "collection",
              "sourceLabel": "Documented Sahih collection",
              "sourceName": "Sunnah.now",
              "sourceUrl": "https://sunnah.now/bukhari/about",
              "verificationMethod": "manual_collection_mapping"
            }
          }],
          "page": 2,
          "pageSize": 8,
          "totalPages": 9,
          "hasMore": true
        }
        """
        let page = try JSONDecoder().decode(ReaderPageResult.self, from: Data(json.utf8))
        XCTAssertEqual(page.items.count, 1)
        XCTAssertEqual(page.page, 2)
        XCTAssertEqual(page.totalPages, 9)
        XCTAssertTrue(page.hasMore)
    }

    func testOutlineDecodes() throws {
        let json = """
        {
          "volumes": [
            { "volumeId": "1", "title": "Volume 1", "firstChapterTitle": "Revelation", "hadithCount": 100 }
          ]
        }
        """
        let outline = try JSONDecoder().decode(CollectionOutlineResult.self, from: Data(json.utf8))
        XCTAssertEqual(outline.volumes.count, 1)
        XCTAssertEqual(outline.volumes[0].volumeId, "1")
    }

    func testDailyHadithDecodesCanonicalIdentityAndCollectionScope() throws {
        let json = """
        {
          "_id": "daily1",
          "provider": "sunnah_now",
          "canonicalId": "sunnah_now:bukhari:25",
          "providerHadithId": "25",
          "collectionSlug": "bukhari",
          "collectionName": "Sahih al-Bukhari",
          "volumeId": "1",
          "arabicText": "نص",
          "englishText": "Text",
          "referenceDisplay": "Sahih al-Bukhari · Hadith 25",
          "authenticity": {
            "kind": "collection_scope",
            "normalizedGrade": "sahih",
            "claimScope": "collection",
            "sourceLabel": "Documented Sahih collection",
            "sourceName": "Sunnah.now",
            "sourceUrl": "https://sunnah.now/bukhari/about",
            "verificationMethod": "manual_collection_mapping"
          }
        }
        """

        let originalJSON = try JSONSerialization.jsonObject(with: Data(json.utf8))
        var response = try XCTUnwrap(originalJSON as? [String: Any])
        response["readingReference"] = "Sahih al-Bukhari · 25"
        let payload = try JSONSerialization.data(withJSONObject: response)
        let daily = try JSONDecoder().decode(DailyHadith.self, from: payload)
        XCTAssertEqual(daily.canonicalId, "sunnah_now:bukhari:25")
        XCTAssertEqual(daily.readingReference, "Sahih al-Bukhari · 25")
        XCTAssertEqual(daily.ref.referenceDisplay, "Sahih al-Bukhari · Hadith 25")
        XCTAssertEqual(daily.authenticity.claimScope, "collection")
        XCTAssertEqual(daily.authenticity.displayLabel, "Sahih collection scope · Sunnah.now")
    }

    func testTranslationDecodes() throws {
        let json = """
        {
          "translationId": "tx1",
          "translation": "Die Taten richten sich nach den Absichten.",
          "confidence": 0.9,
          "riskFlags": [],
          "glossaryNotes": ["niyya = Absicht"],
          "source": "gemini_ai",
          "sourceLabel": "AI",
          "aiModel": "gemini-2.5-flash-lite",
          "groundingUsed": true,
          "citations": [{ "url": "https://sunnah.now/bukhari:1", "title": "Sunnah.now", "domain": "sunnah.now" }],
          "sourceReferenceUrl": "https://sunnah.now/bukhari:1",
          "cached": false
        }
        """
        let translation = try JSONDecoder().decode(ReaderTranslation.self, from: Data(json.utf8))
        XCTAssertEqual(translation.translationId, "tx1")
        XCTAssertEqual(translation.citations.count, 1)
        XCTAssertEqual(translation.citations[0].domain, "sunnah.now")
        XCTAssertEqual(translation.sourceLabel, "AI")
    }

    func testSubmissionVerdictDecodesAndCollectsReviewNotes() throws {
        let json = """
        {
          "submissionId": "submission1",
          "status": "needs_admin",
          "aiReview": {
            "model": "gemini-2.5-flash-lite",
            "score": 0.72,
            "riskFlags": ["ambiguous pronoun"],
            "missingMeaning": ["chain attribution"],
            "addedMeaning": [],
            "glossaryIssues": ["use an established rendering"],
            "recommendation": "admin_review"
          }
        }
        """
        let result = try JSONDecoder().decode(
            TranslationSubmissionResult.self,
            from: Data(json.utf8)
        )
        XCTAssertEqual(result.status, "needs_admin")
        XCTAssertEqual(result.aiReview.recommendation, "admin_review")
        XCTAssertEqual(
            result.aiReview.reviewNotes,
            [
                "ambiguous pronoun",
                "Missing meaning: chain attribution",
                "Terminology: use an established rendering",
            ]
        )
    }

    func testTranslationFailureClassification() {
        XCTAssertEqual(
            TranslationFailure(message: "AI_GENERATION_QUOTA_EXCEEDED"),
            .quotaExceeded
        )
        XCTAssertEqual(
            TranslationFailure(message: "Unauthenticated: this function requires a signed-in user"),
            .requiresSignIn
        )
        XCTAssertEqual(
            TranslationFailure(message: "Gemini returned an empty translation"),
            .failed("Gemini returned an empty translation")
        )
    }

    func testServerErrorMessageExtraction() {
        let error = ClientError.ServerError(msg: "AI_GENERATION_QUOTA_EXCEEDED")
        XCTAssertEqual(ReaderModels.errorMessage(of: error), "AI_GENERATION_QUOTA_EXCEEDED")
    }

    func testCollectionListMatchesBackendOrder() {
        XCTAssertEqual(
            ReaderModels.collections.map(\.slug),
            ["bukhari", "muslim", "sunan-nasai", "abu-dawood", "tirmidhi", "ibn-majah", "mishkat-al-masabih"]
        )
    }
}

extension ReaderModelsTests {
    func testCollectionCoveragePublisherPrecedesAIAndUnknownIsNotMissing() throws {
        let exact = try XCTUnwrap(
            CollectionCoverageSplit(
                total: 100, published: 60,
                publishedExact: true, aiExclusive: 17))
        XCTAssertEqual(exact.missing, 23)
        XCTAssertEqual(exact.unmeasured, 0)
        XCTAssertNil(CollectionCoverageSplit(total: 100, published: 60, publishedExact: true, aiExclusive: 41))
        let unknown = try XCTUnwrap(CollectionCoverageSplit(total: 100, published: 60, publishedExact: true))
        XCTAssertNil(unknown.missing)
        XCTAssertEqual(unknown.unmeasured, 40)
        let full = try XCTUnwrap(CollectionCoverageSplit(total: 100, published: 100, publishedExact: false))
        XCTAssertEqual(full.aiExclusive, 0)
        XCTAssertEqual(full.missing, 0)
        let packs: [LayeredLocalePage.Coverage] = [
            .init(
                manifestSHA256: "a", locale: "en", editionId: "edition-a", publisher: "A",
                revision: "1", passageCount: 60),
            .init(
                manifestSHA256: "b", locale: "en", editionId: "edition-b", publisher: "B",
                revision: "1", passageCount: 50),
        ]
        let snapshot = CollectionCoverageSnapshot(
            arabicDigest: "base", total: 100, packs: packs, installedOnly: false, expiresAt: 1)
        XCTAssertEqual(snapshot.row(locale: "en")?.published, 60)
        XCTAssertEqual(snapshot.row(locale: "en")?.publishedExact, false)
        XCTAssertEqual(snapshot.row(locale: "en")?.unmeasured, 40)
        var combined = CollectionCoverageSnapshot(
            arabicDigest: "base", total: 100, packs: packs, installedOnly: false,
            expiresAt: 1,
            publisherCoverage: [
                .init(locale: "en", manifests: ["a", "b"], validUntil: 2, publishedCount: 85)
            ])
        XCTAssertEqual(combined.row(locale: "en")?.published, 85)
        XCTAssertEqual(combined.row(locale: "en")?.publishedExact, true)
        XCTAssertEqual(combined.row(locale: "en")?.unmeasured, 15)
        XCTAssertNil(combined.row(locale: "en")?.aiExclusive)
        XCTAssertNil(combined.row(locale: "en")?.missing)
        combined.publisherCoverage = [.init(locale: "en", manifests: ["a"], validUntil: 2, publishedCount: 60)]
        XCTAssertEqual(combined.row(locale: "en")?.publishedExact, false)
        combined.publisherCoverage = [.init(locale: "en", manifests: ["a", "b"], validUntil: 0, publishedCount: 85)]
        XCTAssertEqual(combined.row(locale: "en")?.published, 60)
    }
}
