import ConvexMobile
import Foundation
import SwiftUI
import XCTest

@testable import Hadithly

/// R6 fixes round 3: axis-locked drag paging, the Arabic-only narrator
/// line, localized volume/chapter titles, bookmark placement, search
/// mapping, prefetch bounds, progress fractions, and relative-time rows.
/// All pure logic; no network, no layout.
final class ReaderR6Round3Tests: XCTestCase {
    func testSlideKeepsTheUnderlyingPageStationaryInBothDirections() {
        for direction in [HorizontalDirection.ltr, .rtl] {
            let slots = ReaderDragStrip.slots(hasPrevious: true, hasNext: true, pageDirection: direction)
            let forward: CGFloat = direction == .ltr ? -80 : 80
            let backward = -forward
            let nextSide: CGFloat = slots.left == .next ? -1 : 1
            XCTAssertEqual(
                nextSide * 400 + forward
                    + ReaderSlideGeometry.adjustment(for: .next, offset: forward, width: 400, slots: slots), 0)
            XCTAssertEqual(
                backward + ReaderSlideGeometry.adjustment(for: nil, offset: backward, width: 400, slots: slots), 0)
            XCTAssertTrue(ReaderSlideGeometry.isMovingSheet(nil, offset: forward, slots: slots))
            XCTAssertTrue(ReaderSlideGeometry.isMovingSheet(.previous, offset: backward, slots: slots))
        }
    }
    func testEnglishHighlightsUseLiteralCaseInsensitiveRangesAndReaderPalette() {
        let snippet = "Show mercy. SHOW MERCY, show mercy. A+B and a+b."
        for palette in [ReaderPalette.light, .paper, .dark] {
            let styled = ReaderSearchSheet.highlightedSnippet(snippet, query: " show mercy ", palette: palette)
            XCTAssertEqual(String(styled.characters), snippet)
            let matches = styled.runs.filter { $0.backgroundColor == palette.interactiveSoft }
            XCTAssertEqual(
                matches.map { String(styled[$0.range].characters) }, ["Show mercy", "SHOW MERCY", "show mercy"])
            XCTAssertTrue(matches.allSatisfy { $0.foregroundColor == palette.textPrimary })
            XCTAssertGreaterThanOrEqual(
                contrast(palette.textPrimary, over: palette.interactiveSoft, on: palette.background), 4.5)
            let literal = ReaderSearchSheet.highlightedSnippet(snippet, query: "a+b", palette: palette)
            XCTAssertEqual(
                literal.runs.filter { $0.backgroundColor != nil }.map { String(literal[$0.range].characters) },
                ["A+B", "a+b"])
            let absent = ReaderSearchSheet.highlightedSnippet(snippet, query: "unknown", palette: palette)
            XCTAssertTrue(absent.runs.allSatisfy { $0.backgroundColor == nil })
        }
    }

    private func contrast(_ foreground: Color, over highlight: Color, on background: Color) -> Double {
        func rgba(_ color: Color) -> (channels: [Double], alpha: Double) {
            var red: CGFloat = 0
            var green: CGFloat = 0
            var blue: CGFloat = 0
            var alpha: CGFloat = 0
            XCTAssertTrue(UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha))
            return ([Double(red), Double(green), Double(blue)], Double(alpha))
        }
        func luminance(_ channels: [Double]) -> Double {
            zip(channels, [0.2126, 0.7152, 0.0722]).reduce(0) { sum, pair in
                let (value, weight) = pair
                let linear = value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
                return sum + weight * linear
            }
        }
        let fill = rgba(highlight)
        let blended = zip(fill.channels, rgba(background).channels).map { $0 * fill.alpha + $1 * (1 - fill.alpha) }
        let text = luminance(rgba(foreground).channels)
        let back = luminance(blended)
        return (max(text, back) + 0.05) / (min(text, back) + 0.05)
    }

    // MARK: - Fixtures

    private func hadith(
        providerHadithId: String = "57",
        narrator: String? = "Narrated by Umar",
        narratorAr: String? = nil
    ) -> ReaderHadith {
        ReaderHadith(
            _id: "fixture-\(providerHadithId)",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:\(providerHadithId)",
            providerHadithId: providerHadithId,
            collectionSlug: "bukhari",
            volumeId: "2",
            chapterId: nil,
            arabicText: "نَصّ",
            englishText: "Text.",
            narrator: narrator,
            narratorAr: narratorAr,
            referenceDisplay: "Sahih al-Bukhari · Hadith \(providerHadithId)",
            collectionName: "Sahih al-Bukhari",
            chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "collection_scope",
                normalizedGrade: "sahih",
                claimScope: "collection",
                sourceLabel: "Documented Sahih collection",
                sourceName: "Sunnah.now",
                sourceUrl: "https://sunnah.now",
                verificationMethod: "manual_collection_mapping"
            )
        )
    }

    // MARK: - 1. Axis-lock thresholds

    func testLockStaysUndecidedBelowTravelThreshold() {
        XCTAssertEqual(ReaderAxisLockPolicy.lock(for: .init(x: 5, y: 2)), .undecided)
        XCTAssertEqual(ReaderAxisLockPolicy.lock(for: .init(x: 2, y: 11)), .undecided)
        XCTAssertEqual(ReaderAxisLockPolicy.lock(for: .zero), .undecided)
    }

    func testLockDeclaresDominantAxis() {
        // Mostly-vertical swipes lock vertical and never drag horizontally.
        XCTAssertEqual(ReaderAxisLockPolicy.lock(for: .init(x: 6, y: 40)), .vertical)
        XCTAssertEqual(ReaderAxisLockPolicy.lock(for: .init(x: -8, y: 60)), .vertical)
        // Mostly-horizontal swipes lock horizontal.
        XCTAssertEqual(ReaderAxisLockPolicy.lock(for: .init(x: 40, y: 6)), .horizontal)
        XCTAssertEqual(ReaderAxisLockPolicy.lock(for: .init(x: -60, y: -8)), .horizontal)
    }

    func testLockIsStickyMidGesture() {
        // Once vertical, later horizontal dominance cannot flip the lock.
        XCTAssertEqual(
            ReaderAxisLockPolicy.update(current: .vertical, translation: .init(x: 200, y: 4)),
            .vertical
        )
        XCTAssertEqual(
            ReaderAxisLockPolicy.update(current: .horizontal, translation: .init(x: 4, y: 200)),
            .horizontal
        )
        // Undecided keeps arbitrating.
        XCTAssertEqual(
            ReaderAxisLockPolicy.update(current: .undecided, translation: .init(x: 40, y: 5)),
            .horizontal
        )
    }

    func testReleaseCommitsOnlyWhenHorizontallyLocked() {
        // Settled horizontal drag past the distance threshold turns.
        XCTAssertEqual(
            ReaderDragRelease.turn(
                translation: .init(x: -70, y: 8),
                velocity: .zero,
                lock: .horizontal,
                pageDirection: .ltr
            ),
            .next
        )
        // Short high-velocity horizontal flick turns.
        XCTAssertEqual(
            ReaderDragRelease.turn(
                translation: .init(x: -18, y: 2),
                velocity: .init(x: -900, y: 30),
                lock: .horizontal,
                pageDirection: .ltr
            ),
            .next
        )
        // Short slow drag cancels back.
        XCTAssertNil(
            ReaderDragRelease.turn(
                translation: .init(x: -30, y: 4),
                velocity: .init(x: -100, y: 10),
                lock: .horizontal,
                pageDirection: .ltr
            ))
        // A vertical lock never turns, however far the finger travels.
        XCTAssertNil(
            ReaderDragRelease.turn(
                translation: .init(x: 8, y: -300),
                velocity: .init(x: 20, y: -1_000),
                lock: .vertical,
                pageDirection: .ltr
            ))
        // No lock, no turn.
        XCTAssertNil(
            ReaderDragRelease.turn(
                translation: .init(x: -200, y: 0),
                velocity: .zero,
                lock: .undecided,
                pageDirection: .ltr
            ))
    }

    func testReleaseRespectsReadingDirection() {
        // RTL: a left drag moves backward.
        XCTAssertEqual(
            ReaderDragRelease.turn(
                translation: .init(x: -70, y: 5),
                velocity: .zero,
                lock: .horizontal,
                pageDirection: .rtl
            ),
            .previous
        )
        XCTAssertEqual(
            ReaderDragRelease.turn(
                translation: .init(x: 70, y: 5),
                velocity: .zero,
                lock: .horizontal,
                pageDirection: .rtl
            ),
            .next
        )
    }

    func testStripSlotsMirrorInRTL() {
        XCTAssertEqual(
            ReaderDragStrip.slots(hasPrevious: true, hasNext: true, pageDirection: .ltr).left,
            .previous
        )
        XCTAssertEqual(
            ReaderDragStrip.slots(hasPrevious: true, hasNext: true, pageDirection: .ltr).right,
            .next
        )
        // RTL swaps sides so a left drag still moves backward.
        XCTAssertEqual(
            ReaderDragStrip.slots(hasPrevious: true, hasNext: true, pageDirection: .rtl).left,
            .next
        )
        XCTAssertEqual(
            ReaderDragStrip.slots(hasPrevious: true, hasNext: true, pageDirection: .rtl).right,
            .previous
        )
        let missing = ReaderDragStrip.slots(hasPrevious: false, hasNext: false, pageDirection: .ltr)
        XCTAssertNil(missing.left)
        XCTAssertNil(missing.right)
    }

    // MARK: - 2. Arabic-only narrator line

    func testNarratorArShowsInArabicOnlyMode() {
        XCTAssertEqual(
            ReaderNarratorLine.text(
                narrator: "Narrated by Umar",
                narratorAr: "عن عمر",
                arabicVisible: true,
                translationVisible: false
            ),
            "عن عمر"
        )
    }

    func testNarratorHidesInArabicOnlyModeWhenArAbsent() {
        // Missing stays hidden — never falls back to the English narrator.
        for narratorAr: String? in [nil, "", "  "] {
            XCTAssertNil(
                ReaderNarratorLine.text(
                    narrator: "Narrated by Umar",
                    narratorAr: narratorAr,
                    arabicVisible: true,
                    translationVisible: false
                ),
                "narratorAr \(narratorAr ?? "nil") must hide the line"
            )
        }
    }

    func testMixedAndTranslationOnlyKeepEnglishNarrator() {
        XCTAssertEqual(
            ReaderNarratorLine.text(
                narrator: "Narrated by Umar",
                narratorAr: "عن عمر",
                arabicVisible: true,
                translationVisible: true
            ),
            "Narrated by Umar"
        )
        XCTAssertEqual(
            ReaderNarratorLine.text(
                narrator: "Narrated by Umar",
                narratorAr: "عن عمر",
                arabicVisible: false,
                translationVisible: true
            ),
            "Narrated by Umar"
        )
        XCTAssertNil(
            ReaderNarratorLine.text(
                narrator: nil, narratorAr: "عن عمر",
                arabicVisible: true, translationVisible: true
            ))
        XCTAssertNil(
            ReaderNarratorLine.text(
                narrator: "Narrated by Umar", narratorAr: "عن عمر",
                arabicVisible: false, translationVisible: false
            ))
    }

    func testNarratorArDecodesTolerantly() throws {
        // Rows cached before narratorAr existed carry no key: decoding
        // succeeds and the field stays nil (hidden).
        let legacy = """
            {
                "_id": "h1", "provider": "sunnah_now",
                "canonicalId": "sunnah_now:bukhari:57",
                "providerHadithId": "57", "collectionSlug": "bukhari",
                "volumeId": "2", "chapterId": null,
                "arabicText": "نَصّ", "englishText": "Text.",
                "narrator": "Narrated by Umar",
                "referenceDisplay": "Sahih al-Bukhari · Hadith 57",
                "collectionName": "Sahih al-Bukhari", "chapterName": null,
                "authenticity": {
                    "kind": "collection_scope", "normalizedGrade": "sahih",
                    "claimScope": "collection", "sourceLabel": "D",
                    "sourceName": "Sunnah.now", "sourceUrl": "https://sunnah.now",
                    "verificationMethod": "manual_collection_mapping"
                }
            }
            """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(ReaderHadith.self, from: legacy)
        XCTAssertNil(decoded.narratorAr)
        XCTAssertEqual(decoded.narrator, "Narrated by Umar")

        let current = """
            {
                "_id": "h1", "provider": "sunnah_now",
                "canonicalId": "sunnah_now:bukhari:57",
                "providerHadithId": "57", "collectionSlug": "bukhari",
                "volumeId": "2", "chapterId": null,
                "arabicText": "نَصّ", "englishText": "Text.",
                "narrator": "Narrated by Umar", "narratorAr": "عن عمر",
                "referenceDisplay": "Sahih al-Bukhari · Hadith 57",
                "collectionName": "Sahih al-Bukhari", "chapterName": null,
                "authenticity": {
                    "kind": "collection_scope", "normalizedGrade": "sahih",
                    "claimScope": "collection", "sourceLabel": "D",
                    "sourceName": "Sunnah.now", "sourceUrl": "https://sunnah.now",
                    "verificationMethod": "manual_collection_mapping"
                }
            }
            """.data(using: .utf8)!
        XCTAssertEqual(try JSONDecoder().decode(ReaderHadith.self, from: current).narratorAr, "عن عمر")
    }

    // MARK: - 2b. Volume/chapter display titles

    func testCornerLocalizesGenericVolumeNamesAndPreservesNamedVolumes() {
        let russian: (Int) -> String = { "Том \($0)" }
        XCTAssertEqual(ReaderVolumeTitle.cornerTitle("Volume 2", localizedFormat: russian), "Том 2")
        XCTAssertEqual(
            ReaderVolumeTitle.cornerTitle("The Book of Faith", localizedFormat: russian), "The Book of Faith")
    }

    func testCornerUsesTranslationLanguageWithEnglishAppLanguage() {
        var preferences = ReaderPreferences()
        preferences.translationLocale = "ru"
        let english = Locale(identifier: "en")
        XCTAssertEqual(localizedVolumeCornerTitle("Volume 2", preferences: preferences, locale: english), "Том 2")
        preferences.translationLocale = "en"
        XCTAssertEqual(localizedVolumeCornerTitle("Volume 2", preferences: preferences, locale: english), "Volume 2")
        XCTAssertEqual(
            localizedVolumeCornerTitle("The Book of Faith", preferences: preferences, locale: english),
            "The Book of Faith")
    }

    func testHeadingLanguageFollowsReadingModeRatherThanAppLocale() {
        var preferences = ReaderPreferences()
        preferences.arabicVisible = true
        preferences.translationVisible = false
        preferences.translationLocale = "ru"
        let englishApp = Locale(identifier: "en")
        let arabic = AppLocalization.format("Volume %lld", locale: Locale(identifier: "ar"), 2)
        XCTAssertEqual(localizedVolumeTitle("Volume 2", preferences: preferences, locale: englishApp), arabic)
        XCTAssertEqual(localizedVolumeCornerTitle("Volume 2", preferences: preferences, locale: englishApp), arabic)
        preferences.translationVisible = true
        XCTAssertEqual(localizedVolumeTitle("Volume 2", preferences: preferences, locale: englishApp), "Том 2")
        XCTAssertEqual(localizedVolumeCornerTitle("Volume 2", preferences: preferences, locale: englishApp), "Том 2")
        XCTAssertEqual(
            localizedVolumeTitle("The Book of Faith", preferences: preferences, locale: englishApp),
            "The Book of Faith")
    }

    func testNamedVolumeRetainsItsOwnTitleInsteadOfFirstChapter() {
        let named = OutlineVolume(
            volumeId: "2", title: "The Book of Prayer", firstChapterTitle: "Call to prayer", hadithCount: 5)
        XCTAssertEqual(ReaderVolumeHeaderTitle.actualTitle(volume: named), "The Book of Prayer")
        let generic = OutlineVolume(
            volumeId: "2", title: "Volume 2", firstChapterTitle: "Belief", hadithCount: 3,
            chapters: [
                OutlineChapter(
                    chapterId: "42", title: "Belief", arabicTitle: "كتاب الإيمان",
                    hadithCount: 3, firstProviderHadithId: "8")
            ])
        XCTAssertEqual(
            ReaderVolumeHeaderTitle.actualTitle(volume: generic, arabicVisible: true, translationVisible: false),
            "كتاب الإيمان")
    }

    func testVolumeNumberParsesOnlyVolumeN() {
        XCTAssertEqual(ReaderVolumeTitle.volumeNumber(in: "Volume 2"), 2)
        XCTAssertEqual(ReaderVolumeTitle.volumeNumber(in: "volume 97"), 97)
        XCTAssertNil(ReaderVolumeTitle.volumeNumber(in: "Volume"))
        XCTAssertNil(ReaderVolumeTitle.volumeNumber(in: "Volume 0"))
        XCTAssertNil(ReaderVolumeTitle.volumeNumber(in: "Book 2"))
        XCTAssertNil(ReaderVolumeTitle.volumeNumber(in: "Volume 2 Extra"))
    }

    func testVolumeTitleLocalizesGenericTitleInEveryMode() {
        let format: (Int) -> String = { "VOLUME-\($0)" }
        // Arabic-only renders the localized name.
        XCTAssertEqual(
            ReaderVolumeTitle.displayTitle(
                title: "Volume 2", arabicVisible: true, translationVisible: false,
                localizedFormat: format
            ),
            "VOLUME-2"
        )
        // Mixed and translation-only use the selected reading-language formatter too.
        XCTAssertEqual(
            ReaderVolumeTitle.displayTitle(
                title: "Volume 2", arabicVisible: true, translationVisible: true,
                localizedFormat: format
            ),
            "VOLUME-2"
        )
        XCTAssertEqual(
            ReaderVolumeTitle.displayTitle(
                title: "Volume 2", arabicVisible: false, translationVisible: true,
                localizedFormat: format
            ),
            "VOLUME-2"
        )
        // Unparseable titles are never rewritten.
        XCTAssertEqual(
            ReaderVolumeTitle.displayTitle(
                title: "Muqaddima", arabicVisible: true, translationVisible: false,
                localizedFormat: format
            ),
            "Muqaddima"
        )
    }

    func testChapterDisplayUsesArabicTitleInArabicOnlyMode() {
        XCTAssertEqual(
            ReaderChapterLine.displayTitle(
                title: "Belief", arabicTitle: "كتاب الإيمان",
                arabicVisible: true, translationVisible: false
            ),
            "كتاب الإيمان"
        )
        XCTAssertEqual(
            ReaderChapterLine.displayTitle(
                title: "Belief", arabicTitle: nil,
                arabicVisible: true, translationVisible: false
            ),
            "Belief"
        )
        // Mixed and translation-only keep the English title.
        XCTAssertEqual(
            ReaderChapterLine.displayTitle(
                title: "Belief", arabicTitle: "كتاب الإيمان",
                arabicVisible: true, translationVisible: true
            ),
            "Belief"
        )
        XCTAssertEqual(
            ReaderChapterLine.displayTitle(
                title: "Belief", arabicTitle: "كتاب الإيمان",
                arabicVisible: false, translationVisible: true
            ),
            "Belief"
        )
    }

    // MARK: - 3. Source truth is backend-owned

    func testSourceLabelsRenderAsReturned() {
        // The client never substitutes its own source name: whatever the
        // backend returns renders verbatim, including Sunnah.now.
        let hadith = hadith()
        XCTAssertTrue(ReaderSourceLabel.text(for: hadith).contains("Bukhari"))
        XCTAssertEqual(hadith.authenticity.sourceName, "Sunnah.now")
        XCTAssertEqual(
            hadith.authenticity.displayLabel,
            "Sahih collection scope · Sunnah.now"
        )
    }

    // MARK: - 6. Progress fractions

    func testVolumeFractionFollowsOutlineOrder() throws {
        let volumes = [
            OutlineVolume(volumeId: "1", title: "Volume 1", hadithCount: 1),
            OutlineVolume(volumeId: "2", title: "Volume 2", hadithCount: 3),
            OutlineVolume(volumeId: "3", title: "Volume 3", hadithCount: 1),
        ]
        XCTAssertEqual(
            try XCTUnwrap(ReaderProgressBars.volumeFraction(selectedVolumeId: "1", volumes: volumes)),
            1.0 / 3.0, accuracy: 1e-9
        )
        XCTAssertEqual(
            try XCTUnwrap(ReaderProgressBars.volumeFraction(selectedVolumeId: "3", volumes: volumes)),
            1.0, accuracy: 1e-9
        )
        XCTAssertNil(ReaderProgressBars.volumeFraction(selectedVolumeId: "9", volumes: volumes))
        XCTAssertNil(ReaderProgressBars.volumeFraction(selectedVolumeId: "1", volumes: []))
    }

    func testPageFractionIsPageWithinVolume() throws {
        XCTAssertEqual(
            try XCTUnwrap(ReaderProgressBars.pageFraction(pageIndex: 0, totalPages: 4)), 0.25, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(ReaderProgressBars.pageFraction(pageIndex: 3, totalPages: 4)), 1.0, accuracy: 1e-9)
        XCTAssertNil(ReaderProgressBars.pageFraction(pageIndex: 0, totalPages: nil))
        XCTAssertNil(ReaderProgressBars.pageFraction(pageIndex: 0, totalPages: 0))
    }

    func testScrollFractionFillsWithPageScroll() {
        // A page that fits its viewport reads full.
        XCTAssertEqual(ReaderProgressBars.scrollFraction(contentHeight: 400, viewportHeight: 700, scrolled: 0), 1)
        // Tall pages fill from 0 at the top to 1 at the bottom.
        XCTAssertEqual(
            ReaderProgressBars.scrollFraction(contentHeight: 2000, viewportHeight: 700, scrolled: 0), 0
        )
        XCTAssertEqual(
            ReaderProgressBars.scrollFraction(contentHeight: 2000, viewportHeight: 700, scrolled: 650), 0.5,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            ReaderProgressBars.scrollFraction(contentHeight: 2000, viewportHeight: 700, scrolled: 5000), 1
        )
    }

    // MARK: - 7. Prefetch bounds

    func testAdjacentVolumesAreNearestFirstAndBounded() {
        let volumes = (1...5).map {
            OutlineVolume(volumeId: "\($0)", title: "Volume \($0)", hadithCount: 1)
        }
        XCTAssertEqual(
            ReaderPrefetchTargets.adjacentVolumeIds(volumes: volumes, selectedVolumeId: "3"),
            ["2", "4"]
        )
        XCTAssertEqual(
            ReaderPrefetchTargets.adjacentVolumeIds(volumes: volumes, selectedVolumeId: "1"),
            ["2", "3"]
        )
        XCTAssertEqual(
            ReaderPrefetchTargets.adjacentVolumeIds(volumes: volumes, selectedVolumeId: "5"),
            ["4", "3"]
        )
        XCTAssertEqual(
            ReaderPrefetchTargets.adjacentVolumeIds(volumes: [volumes[0]], selectedVolumeId: "1"),
            []
        )
        XCTAssertEqual(
            ReaderPrefetchTargets.adjacentVolumeIds(volumes: volumes, selectedVolumeId: nil),
            []
        )
        XCTAssertEqual(
            ReaderPrefetchTargets.adjacentVolumeIds(volumes: volumes, selectedVolumeId: "3", maxCount: 1),
            ["2"]
        )
        XCTAssertLessThanOrEqual(
            ReaderPrefetchTargets.adjacentVolumeIds(volumes: volumes, selectedVolumeId: "3").count,
            ReaderPrefetchTargets.maxAdjacentVolumes
        )
    }

    func testEntryTargetNeedsProgressWithHadith() {
        XCTAssertNil(ReaderPrefetchTargets.entryTarget(progress: nil))
        let ref = HadithRef(
            hadithId: "h", collectionSlug: "bukhari", collectionName: "Sahih al-Bukhari",
            volumeId: "2", hadithNumber: "57", arabicText: "",
            englishText: nil, referenceDisplay: "Sahih al-Bukhari · Hadith 57"
        )
        let entry = ProgressEntry(collectionSlug: "bukhari", hadith: ref, updatedAt: .now)
        XCTAssertEqual(
            ReaderPrefetchTargets.entryTarget(progress: entry),
            ReaderPrefetchEntry(collectionSlug: "bukhari", volumeId: "2", hadithNumber: "57")
        )
        let volumeless = ProgressEntry(
            collectionSlug: "muslim",
            hadith: HadithRef(
                hadithId: "h", collectionSlug: "muslim", collectionName: "Sahih Muslim",
                volumeId: nil, hadithNumber: nil, arabicText: "",
                englishText: nil, referenceDisplay: ""
            ),
            updatedAt: .now
        )
        XCTAssertEqual(
            ReaderPrefetchTargets.entryTarget(progress: volumeless),
            ReaderPrefetchEntry(collectionSlug: "muslim", volumeId: nil, hadithNumber: nil)
        )
    }

    @MainActor func testQuietOutlinePrefetchFallsBackOnlyWhenItsCompactActionIsAbsent() async throws {
        let compact = "actions/hadithData:warmCollectionOutline"
        let legacy = "actions/hadithData:getCollectionOutline"
        let missing = ClientError.ServerError(msg: "Could not find public function for '\(compact)'.")
        var calls: [String] = []
        try await ReaderPrefetch.requestOutlineWarmth("bukhari") { route, slug in
            calls.append("\(route)|\(slug)")
        }
        XCTAssertEqual(calls, ["\(compact)|bukhari"])

        calls.removeAll()
        try await ReaderPrefetch.requestOutlineWarmth("bukhari") { route, slug in
            calls.append("\(route)|\(slug)")
            if route == compact { throw missing }
        }
        XCTAssertEqual(calls, ["\(compact)|bukhari", "\(legacy)|bukhari"])

        let failures: [Error] = [
            ClientError.ServerError(msg: "Could not find public function for 'another:route'."),
            ClientError.ServerError(msg: "Provider unavailable"),
            URLError(.notConnectedToInternet), CancellationError(),
        ]
        for failure in failures {
            calls.removeAll()
            do {
                try await ReaderPrefetch.requestOutlineWarmth("muslim") { route, slug in
                    calls.append("\(route)|\(slug)")
                    throw failure
                }
                XCTFail("Unexpected successful warm request")
            } catch {
                XCTAssertEqual(ReaderModels.errorMessage(of: error), ReaderModels.errorMessage(of: failure))
            }
            XCTAssertEqual(calls, ["\(compact)|muslim"])
        }
    }

    // MARK: - 8. Bookmark placement and state

    func testPlacementResolvesToPageStartOrPositioned() {
        let first = hadith(providerHadithId: "57")
        let positioned = hadith(providerHadithId: "58")
        XCTAssertEqual(
            ReaderBookmarkTarget.resolve(placement: .pageStart, pageFirst: first, positioned: positioned)?
                .providerHadithId,
            "57"
        )
        XCTAssertEqual(
            ReaderBookmarkTarget.resolve(placement: .currentHadith, pageFirst: first, positioned: positioned)?
                .providerHadithId,
            "58"
        )
        // Empty pages fall back instead of dropping the bookmark.
        XCTAssertEqual(
            ReaderBookmarkTarget.resolve(placement: .pageStart, pageFirst: nil, positioned: positioned)?
                .providerHadithId,
            "58"
        )
        XCTAssertNil(ReaderBookmarkTarget.resolve(placement: .pageStart, pageFirst: nil, positioned: nil))
    }

    func testNoteMarkerRendersAfterFavorite() {
        XCTAssertEqual(
            ReaderSavedMarkers.visible(bookmarked: true, favorited: true, hasNote: true),
            [.bookmark, .favorite, .note]
        )
        XCTAssertEqual(ReaderSavedMarkers.visible(bookmarked: false, favorited: false, hasNote: true), [.note])
        // Existing two-flag call sites keep their contract.
        XCTAssertEqual(ReaderSavedMarkers.visible(bookmarked: true, favorited: false), [.bookmark])
    }

    // MARK: - 8b. Search result mapping

    func testSearchRowsMapAndDropUnnavigable() throws {
        let payload = """
            [
                {
                    "hadithId": "h57", "canonicalId": "sunnah_now:bukhari:57",
                    "collectionSlug": "bukhari", "providerHadithId": "57",
                    "referenceDisplay": "Sahih al-Bukhari · Hadith 57",
                    "snippet": "Deeds are judged by intentions."
                },
                {
                    "hadithId": "h58", "canonicalId": "sunnah_now:bukhari:58",
                    "collectionSlug": "bukhari", "providerHadithId": "",
                    "referenceDisplay": "Sahih al-Bukhari · Hadith 58",
                    "snippet": "Belief."
                },
                {
                    "hadithId": "h59", "collectionSlug": "bukhari",
                    "providerHadithId": "59"
                }
            ]
            """.data(using: .utf8)!
        // Defensive decode: the third row misses most keys but still maps.
        let rows = try JSONDecoder().decode([EnglishSearchResult].self, from: payload)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0].snippet, "Deeds are judged by intentions.")
        XCTAssertEqual(rows[2].referenceDisplay, "")
        // The R2 path needs a provider hadith id: row 2 drops out.
        let navigable = EnglishSearchMapping.navigable(rows)
        XCTAssertEqual(navigable.map(\.providerHadithId), ["57", "59"])
    }

    // MARK: - 10. Relative-time rows

    func testRelativeTimeLocalePluralAndBucketBoundaries() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let samples: [(TimeInterval, DateComponents)] = [
            (-60, DateComponents(second: 0)), (0, DateComponents(second: 0)), (59, DateComponents(second: 0)),
            (60, DateComponents(minute: -1)), (119, DateComponents(minute: -1)), (120, DateComponents(minute: -2)),
            (3_599, DateComponents(minute: -59)), (3_600, DateComponents(hour: -1)),
            (86_399, DateComponents(hour: -23)),
            (86_400, DateComponents(day: -1)), (6 * 86_400, DateComponents(day: -6)),
            (7 * 86_400, DateComponents(weekOfMonth: -1)), (29 * 86_400, DateComponents(weekOfMonth: -4)),
            (30 * 86_400, DateComponents(month: -1)), (60 * 86_400, DateComponents(month: -2)),
            (364 * 86_400, DateComponents(month: -12)), (365 * 86_400, DateComponents(year: -1)),
            (400 * 86_400, DateComponents(year: -1)),
        ]
        for language in [
            "en", "ar", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es-419", "pt-BR", "sw", "hi", "bn",
        ] {
            let locale = Locale(identifier: language)
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = locale
            for unitsStyle: RelativeDateTimeFormatter.UnitsStyle in [.full, .abbreviated] {
                formatter.unitsStyle = unitsStyle
                for (elapsed, components) in samples {
                    formatter.dateTimeStyle = components.second == 0 ? .named : .numeric
                    let expected = formatter.localizedString(from: components)
                    XCTAssertFalse(expected.isEmpty)
                    XCTAssertEqual(
                        SavedRelativeTime.string(
                            since: now.addingTimeInterval(-elapsed), now: now,
                            locale: locale, unitsStyle: unitsStyle), expected, "\(language): \(elapsed)")
                }
            }
        }
    }

    func testNotificationAgeUsesIndependentArrivalInstants() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let locale = Locale(identifier: "en")
        let goal = now.addingTimeInterval(-61)
        let daily = goal.addingTimeInterval(3.6)
        XCTAssertNotEqual(
            SavedRelativeTime.string(since: goal, now: now, locale: locale, unitsStyle: .abbreviated),
            SavedRelativeTime.string(since: daily, now: now, locale: locale, unitsStyle: .abbreviated)
        )
        XCTAssertEqual(
            SavedRelativeTime.string(since: daily, now: now, locale: locale, unitsStyle: .abbreviated), "now")
    }

    func testRelativeTimeBuckets() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(
            SavedRelativeTime.string(since: now.addingTimeInterval(-10), now: now, locale: Locale(identifier: "en")),
            "now")
        XCTAssertEqual(
            SavedRelativeTime.string(since: now.addingTimeInterval(-90), now: now, locale: Locale(identifier: "en")),
            "1 minute ago")
        XCTAssertEqual(
            SavedRelativeTime.string(since: now.addingTimeInterval(-300), now: now, locale: Locale(identifier: "en")),
            "5 minutes ago")
        XCTAssertEqual(
            SavedRelativeTime.string(since: now.addingTimeInterval(-3_600), now: now, locale: Locale(identifier: "en")),
            "1 hour ago"
        )
        XCTAssertEqual(
            SavedRelativeTime.string(
                since: now.addingTimeInterval(-2 * 86_400), now: now, locale: Locale(identifier: "en")), "2 days ago"
        )
        XCTAssertEqual(
            SavedRelativeTime.string(
                since: now.addingTimeInterval(-60 * 86_400), now: now, locale: Locale(identifier: "en")), "2 months ago"
        )
        XCTAssertEqual(
            SavedRelativeTime.string(
                since: now.addingTimeInterval(-400 * 86_400), now: now, locale: Locale(identifier: "en")), "1 year ago"
        )
    }

    // MARK: - R6 fix round: settle offsets, header titles, haptics

    func testCommitDragOffsetRevealsNeighborAndRejectsEdges() {
        let ltr = ReaderDragStrip.slots(hasPrevious: true, hasNext: true, pageDirection: .ltr)
        XCTAssertEqual(
            ReaderDragStrip.commitDragOffset(viewportWidth: 393, turn: .next, slots: ltr), -393
        )
        XCTAssertEqual(
            ReaderDragStrip.commitDragOffset(viewportWidth: 393, turn: .previous, slots: ltr), 393
        )
        // RTL mirrors sides but the settle target follows the slot, not the direction.
        let rtl = ReaderDragStrip.slots(hasPrevious: true, hasNext: true, pageDirection: .rtl)
        XCTAssertEqual(
            ReaderDragStrip.commitDragOffset(viewportWidth: 393, turn: .next, slots: rtl), 393
        )
        XCTAssertEqual(
            ReaderDragStrip.commitDragOffset(viewportWidth: 393, turn: .previous, slots: rtl), -393
        )
        // A turn with no slot (clamped edge) must cancel, never commit.
        let start = ReaderDragStrip.slots(hasPrevious: false, hasNext: true, pageDirection: .ltr)
        XCTAssertNil(ReaderDragStrip.commitDragOffset(viewportWidth: 393, turn: .previous, slots: start))
        XCTAssertEqual(
            ReaderDragStrip.commitDragOffset(viewportWidth: 393, turn: .next, slots: start), -393
        )
    }

    func testVolumeHeaderTitlePrefersActualName() {
        let named = OutlineVolume(
            volumeId: "1", title: "Volume 1",
            firstChapterTitle: "How the Divine Revelation started",
            hadithCount: 7
        )
        XCTAssertEqual(ReaderVolumeHeaderTitle.actualTitle(volume: named), "How the Divine Revelation started")
        // No first-chapter title: the first source-provided chapter title.
        let chaptered = OutlineVolume(
            volumeId: "2", title: "Volume 2", hadithCount: 3,
            chapters: [
                OutlineChapter(
                    chapterId: "42", title: "Belief", arabicTitle: "كتاب الإيمان",
                    hadithCount: 2, firstProviderHadithId: "58"
                )
            ]
        )
        XCTAssertEqual(ReaderVolumeHeaderTitle.actualTitle(volume: chaptered), "Belief")
        // Arabic-only mode prefers the chapter's Arabic title.
        XCTAssertEqual(
            ReaderVolumeHeaderTitle.actualTitle(volume: chaptered, arabicVisible: true, translationVisible: false),
            "كتاب الإيمان"
        )
        // Nothing source-provided: the outline title survives untouched.
        let bare = OutlineVolume(volumeId: "3", title: "Volume 3", hadithCount: 1)
        XCTAssertEqual(ReaderVolumeHeaderTitle.actualTitle(volume: bare), "Volume 3")
    }

    func testNumericSectionHeaderUsesOnlyTheSourceOutlineTitle() {
        let labels = ["Section", "Volume", "Book", "Раздел", "قسم"]
        func heading(_ title: String) -> String? {
            ReaderVolumeHeaderTitle.sectionTitle(
                volume: OutlineVolume(
                    volumeId: "2", title: title, firstChapterTitle: "Chapter only", hadithCount: 7
                ),
                placeholderLabels: labels
            )
        }
        XCTAssertEqual(heading("  كتاب الإيمان  "), "كتاب الإيمان")
        XCTAssertEqual(heading("Names in section 2"), "Names in section 2")
        for placeholder in ["", "2", "٢", "Volume 2", "Section ٢", "Раздел 2", "قسم ٢"] {
            XCTAssertNil(heading(placeholder), placeholder)
        }
    }

    func testVolumePositionFollowsOutlineOrder() {
        let volumes = (1...4).map {
            OutlineVolume(volumeId: "\($0)", title: "Volume \($0)", hadithCount: 1)
        }
        XCTAssertEqual(ReaderProgressBars.volumePosition(selectedVolumeId: "1", volumes: volumes), 1)
        XCTAssertEqual(ReaderProgressBars.volumePosition(selectedVolumeId: "4", volumes: volumes), 4)
        XCTAssertNil(ReaderProgressBars.volumePosition(selectedVolumeId: "9", volumes: volumes))
        XCTAssertNil(ReaderProgressBars.volumePosition(selectedVolumeId: nil, volumes: volumes))
        XCTAssertNil(ReaderProgressBars.volumePosition(selectedVolumeId: "1", volumes: []))
    }

    func testPillFillsMirrorAndroid() {
        // Page pill: intra-page scroll only, clamped.
        XCTAssertEqual(ReaderProgressBars.pagePillFillFraction(0), 0, accuracy: 1e-9)
        XCTAssertEqual(ReaderProgressBars.pagePillFillFraction(0.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(ReaderProgressBars.pagePillFillFraction(1), 1, accuracy: 1e-9)
        XCTAssertEqual(ReaderProgressBars.pagePillFillFraction(-0.5), 0, accuracy: 1e-9)
        XCTAssertEqual(ReaderProgressBars.pagePillFillFraction(2), 1, accuracy: 1e-9)
        // Volume pill: page index plus intra-page scroll over the total.
        XCTAssertEqual(
            try XCTUnwrap(
                ReaderProgressBars.volumePillFillFraction(
                    pageIndex: 0, totalPages: 10, intraPageFraction: 0.5
                )), 0.05, accuracy: 1e-9
        )
        XCTAssertEqual(
            try XCTUnwrap(
                ReaderProgressBars.volumePillFillFraction(
                    pageIndex: 4, totalPages: 10, intraPageFraction: 1
                )), 0.5, accuracy: 1e-9
        )
        XCTAssertNil(
            ReaderProgressBars.volumePillFillFraction(
                pageIndex: 0, totalPages: nil, intraPageFraction: 0
            ))
        XCTAssertNil(
            ReaderProgressBars.volumePillFillFraction(
                pageIndex: 0, totalPages: 0, intraPageFraction: 0
            ))
    }

    func testHapticStylesAreRestrained() {
        XCTAssertEqual(ReaderHaptics.style(for: .menuToggle), .light)
        XCTAssertEqual(ReaderHaptics.style(for: .menuItemTap), .light)
        XCTAssertEqual(ReaderHaptics.style(for: .contextMenuOpen), .light)
        XCTAssertEqual(ReaderHaptics.style(for: .bookmarkRemove), .light)
        XCTAssertEqual(ReaderHaptics.style(for: .favoriteRemove), .light)
        // Medium only when something is added.
        XCTAssertEqual(ReaderHaptics.style(for: .bookmarkAdd), .medium)
        XCTAssertEqual(ReaderHaptics.style(for: .favoriteAdd), .medium)
        // Round 5: the page-settle tick is gone — no touch/drag/scroll
        // haptic in the focused view or during swipes. Hiding both text
        // layers is the only notification haptic.
        XCTAssertEqual(ReaderHaptics.style(for: .layersRejected), .error)
    }

    func testHapticDispatcherReachesInjectedPlayer() {
        final class Recorder: ReaderHapticPlayer {
            var events: [ReaderHapticEvent] = []
            func play(_ event: ReaderHapticEvent) { events.append(event) }
        }
        let recorder = Recorder()
        let previous = ReaderHapticDispatcher.shared
        ReaderHapticDispatcher.shared = recorder
        defer { ReaderHapticDispatcher.shared = previous }
        ReaderHapticDispatcher.trigger(.menuToggle)
        ReaderHapticDispatcher.trigger(.bookmarkAdd)
        ReaderHapticDispatcher.trigger(.layersRejected)
        XCTAssertEqual(recorder.events, [.menuToggle, .bookmarkAdd, .layersRejected])
    }

    func testManualPageTurnsAlwaysResetToTheirHeader() {
        let request = ReaderVerticalLandingRequest(
            id: 1,
            page: .init(volumeId: "2", pageIndex: 1),
            landing: .header
        )
        XCTAssertEqual(request.page, .init(volumeId: "2", pageIndex: 1))
        XCTAssertEqual(request.landing, .header)
    }

    // MARK: - Round 7: confirmed tap vs drag

    func testConfirmedTapWithinMovementAndDuration() {
        XCTAssertTrue(ReaderConfirmedTap.isConfirmedTap(movement: 0, duration: 0.1))
        XCTAssertTrue(ReaderConfirmedTap.isConfirmedTap(movement: 9.9, duration: 0.39))
    }

    func testDragSwipeOrHoldNeverConfirms() {
        // At or beyond 10pt of travel the touch is a drag, swipe, or scroll.
        XCTAssertFalse(ReaderConfirmedTap.isConfirmedTap(movement: 10, duration: 0.1))
        XCTAssertFalse(ReaderConfirmedTap.isConfirmedTap(movement: 60, duration: 0.1))
        // At or beyond 0.4s the touch is a press-and-hold.
        XCTAssertFalse(ReaderConfirmedTap.isConfirmedTap(movement: 0, duration: 0.4))
        XCTAssertFalse(ReaderConfirmedTap.isConfirmedTap(movement: 0, duration: 0.8))
        XCTAssertFalse(ReaderConfirmedTap.isConfirmedTap(movement: 4, duration: 0.6))
    }
}
