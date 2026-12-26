import AVFoundation
import ClerkConvex
import ConvexMobile
import SwiftUI
import XCTest
@testable import Hadithly

/// Slice A (R6): the quiet-page view-model contract — grade-dot mapping,
/// compact source labels, bracketed header text, narrator visibility,
/// saved-state markers, chapter subtitles, volume corner/range rules, the
/// per-block action set, and position-reanchor survival across the density
/// restyle. All pure logic; no network, no layout.
final class ReaderR6ATests: XCTestCase {
    @MainActor
    func testSpeechChannelsForEveryReaderLanguage() {
        let client = ConvexClientWithAuth(
            deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider())
        let row = hadith()
        for language in SupportedLanguages.all {
            let locale = language.code
            let model = ReaderModel(
                convex: client, collectionSlug: "bukhari", collectionName: "Test",
                language: locale, isSignedIn: { false })
            defer { model.stop() }
            let text = "  Exact " + locale + "\n"
            let translation = ReaderTranslation(
                translationId: locale, translation: text, confidence: nil, riskFlags: [],
                glossaryNotes: [], source: "official", sourceLabel: "Test", aiModel: nil, groundingUsed: false,
                citations: [], sourceReferenceUrl: nil, cached: true)
            model.seedQ1TranslationForUITest(id: row.internalId, state: .loaded(translation), allowance: nil)
            var prefs = ReaderPreferences()
            prefs.arabicVisible = true
            prefs.translationVisible = false
            XCTAssertEqual(model.speechTracks(for: row, preferences: prefs).map(\.locale), ["ar"])
            prefs.translationVisible = true
            let both = model.speechTracks(for: row, preferences: prefs)
            XCTAssertEqual(both.map(\.locale), locale == "ar" ? ["ar"] : ["ar", locale])
            if locale != "ar" {
                prefs.arabicVisible = false
                let only = model.speechTracks(for: row, preferences: prefs)
                XCTAssertEqual(only.map(\.text), [text])
                XCTAssertEqual(only.map(\.edition), [locale])
            }
        }
    }

    @MainActor
    func testSpeechIncludesVisibleArabicFallbackForExactLayeredPassage() {
        let client = ConvexClientWithAuth(
            deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider())
        let model = ReaderModel(
            convex: client, collectionSlug: "bukhari", collectionName: "Test",
            language: "en", isSignedIn: { false })
        defer { model.stop() }
        let row = hadith(provider: "layered", arabicEditionDigest: String(repeating: "a", count: 64))
        var prefs = ReaderPreferences()
        prefs.arabicVisible = false
        prefs.translationVisible = true

        XCTAssertTrue(model.speechTracks(for: row, preferences: prefs).isEmpty)
        model.seedMainOutcomeForUITest(id: row.internalId, outcome: .unavailable(.offline))
        XCTAssertTrue(model.speechTracks(for: row, preferences: prefs).isEmpty)
        model.seedMainOutcomeForUITest(id: row.internalId, outcome: .unavailable(.missingText))
        XCTAssertEqual(
            model.speechTracks(for: row, preferences: prefs),
            [
                SpeechTrack(
                    passage: row.internalId, locale: "ar", edition: String(repeating: "a", count: 64),
                    label: row.collectionName, text: row.arabicText)
            ])
        prefs.translationVisible = false
        XCTAssertTrue(model.speechTracks(for: row, preferences: prefs).isEmpty)
    }

    func testPlayableSpeechKeepsOnlyVisibleChannelsWithAnExactCompatibleVoice() {
        let arabic = SpeechTrack(
            passage: "row", locale: "ar", edition: "ar-edition",
            label: "Publisher", text: "النص")
        let spanish = SpeechTrack(
            passage: "row", locale: "es-419", edition: "es-edition",
            label: "Publisher", text: "Texto")
        let visible = [arabic, spanish]
        XCTAssertTrue(visible.playable(with: []).isEmpty)
        XCTAssertTrue([spanish].playable(with: ["es-ES", "es", "ar-001"]).isEmpty)
        XCTAssertEqual(visible.playable(with: ["ar-001", "es-ES"]), [arabic])
        XCTAssertEqual(visible.playable(with: ["es-MX"]), [spanish])
        XCTAssertEqual(visible.playable(with: ["ar-001", "es-419"]), visible)
    }

    @MainActor
    func testQueuedSpeechCallbacksKeepTheirUtteranceAliveUntilHandled() {
        let speaker = ReaderSpeaker()
        let synthesizer = AVSpeechSynthesizer()
        weak var rangeUtterance: AVSpeechUtterance?
        weak var finishedUtterance: AVSpeechUtterance?
        weak var cancelledUtterance: AVSpeechUtterance?
        autoreleasepool {
            let range = AVSpeechUtterance(string: "Arabic passage")
            let finished = AVSpeechUtterance(string: "Selected translation")
            let cancelled = AVSpeechUtterance(string: "Replaced passage")
            rangeUtterance = range
            finishedUtterance = finished
            cancelledUtterance = cancelled
            speaker.speechSynthesizer(
                synthesizer, willSpeakRangeOfSpeechString: NSRange(location: 0, length: 6), utterance: range)
            speaker.speechSynthesizer(synthesizer, didFinish: finished)
            speaker.speechSynthesizer(synthesizer, didCancel: cancelled)
        }
        XCTAssertNotNil(rangeUtterance, "A deferred range must retain the utterance it describes")
        XCTAssertNotNil(finishedUtterance, "A deferred completion must retain the utterance that finished")
        XCTAssertNotNil(cancelledUtterance, "A deferred cancellation must retain the utterance that was cancelled")
    }

    func testSpeechProgressBelongsToItsSegment() {
        XCTAssertEqual(readerSpeechSegmentFill(0, current: 0, progress: 0.4), 0.4)
        XCTAssertEqual(readerSpeechSegmentFill(1, current: 0, progress: 0.4), 0)
        XCTAssertEqual(readerSpeechSegmentFill(0, current: 1, progress: 0.25), 1)
        XCTAssertEqual(readerSpeechSegmentFill(1, current: 1, progress: 0.25), 0.25)
    }

    func testSpeechVoiceOrderPrefersOrdinaryThenQualityThenIdentifier() {
        let candidates: [(isNovelty: Bool, quality: Int, id: String)] = [
            (true, AVSpeechSynthesisVoiceQuality.premium.rawValue, "a-novelty"),
            (false, AVSpeechSynthesisVoiceQuality.default.rawValue, "a-default"),
            (false, AVSpeechSynthesisVoiceQuality.premium.rawValue, "b-premium"),
            (false, AVSpeechSynthesisVoiceQuality.enhanced.rawValue, "a-enhanced"),
            (false, AVSpeechSynthesisVoiceQuality.premium.rawValue, "a-premium"),
            (true, AVSpeechSynthesisVoiceQuality.default.rawValue, "b-novelty"),
        ]
        XCTAssertEqual(
            candidates.sorted(by: SpeechTrack.voicePrecedes).map(\.id),
            ["a-premium", "b-premium", "a-enhanced", "a-default", "a-novelty", "b-novelty"])
    }

    func testLatinAmericanSpanishUsesOnlyExactOrMexicanVoices() {
        let spanish = SpeechTrack(
            passage: "passage", locale: "es-419", edition: "edition",
            label: "publisher", text: "  La paz.\n")
        let tags = ["ES-mx", "es-ES", "es-AR", "es", "pt-BR"]
        XCTAssertEqual(spanish.matchingVoices(tags, language: { $0 }), ["ES-mx"])
        XCTAssertEqual(spanish.matchingVoices(tags + ["es-419"], language: { $0 }), ["es-419", "ES-mx"])
        let candidates: [(locale: String, isNovelty: Bool, id: String)] = [
            ("es-ES", false, "excluded"),
            ("es-MX", false, "mexican-ordinary"),
            ("es-419", true, "exact-novelty"),
            ("es-419", false, "exact-ordinary"),
            ("es-MX", true, "mexican-novelty"),
        ]
        let ordered = spanish.matchingVoices(candidates, language: \.locale) { lhs, rhs in
            SpeechTrack.voicePrecedes((lhs.isNovelty, 1, lhs.id), (rhs.isNovelty, 1, rhs.id))
        }
        XCTAssertEqual(ordered.map(\.id), ["exact-ordinary", "exact-novelty", "mexican-ordinary", "mexican-novelty"])
        XCTAssertEqual(spanish.locale, "es-419")
        XCTAssertEqual(spanish.edition, "edition")
        XCTAssertEqual(spanish.utterance(rate: 1).speechString, "  La paz.\n")
        let portuguese = SpeechTrack(
            passage: "passage", locale: "pt-BR", edition: "edition",
            label: "publisher", text: "Paz.")
        XCTAssertEqual(portuguese.matchingVoices(tags + ["pt", "pt-PT"], language: { $0 }), ["pt-BR"])
    }

    func testSpeechKeepsExactArabicBytesIncludingTheHonorific() {
        let source = "  رَسُولُ اللَّهِ ﷺ\n"
        let track = SpeechTrack(passage: "second", locale: "ar", edition: "source", label: "Arabic", text: source)
        XCTAssertEqual(Array(track.text.utf8), Array(source.utf8))
        XCTAssertEqual(Array(track.utterance(rate: 1).speechString.utf8), Array(source.utf8))
        XCTAssertTrue(track.matches("ar-001"))
        XCTAssertFalse(track.matches("en-US"))
        let regional = SpeechTrack(passage: "first", locale: "en-GB", edition: "other", label: "English", text: source)
        XCTAssertFalse(regional.matches("en-US"))
        XCTAssertEqual(regional.utterance(rate: 1).speechString, source)
        XCTAssertNotEqual(track, regional)
    }

    // MARK: - Fixtures

    private func hadith(
        providerHadithId: String = "57",
        collectionSlug: String = "bukhari",
        collectionName: String = "Sahih al-Bukhari",
        chapterId: String? = nil,
        normalizedGrade: String? = "sahih",
        claimScope: String = "collection",
        sourceName: String = "Sunnah.now",
        sourceUrl: String = "https://sunnah.now/bukhari/about",
        narrator: String? = nil,
        provider: String = "sunnah_now",
        arabicEditionDigest: String? = nil,
        layeredPrimaryNumber: String? = nil
    ) -> ReaderHadith {
        ReaderHadith(
            _id: "fixture-\(providerHadithId)",
            provider: provider,
            canonicalId: "\(provider):\(collectionSlug):\(providerHadithId)",
            providerHadithId: providerHadithId,
            collectionSlug: collectionSlug,
            volumeId: "2",
            chapterId: chapterId,
            arabicText: "نَصّ",
            englishText: "Text.",
            narrator: narrator,
            referenceDisplay: "\(collectionName) · Hadith \(providerHadithId)",
            layeredPrimaryNumber: layeredPrimaryNumber,
            collectionName: collectionName,
            chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "test",
                normalizedGrade: normalizedGrade,
                claimScope: claimScope,
                sourceLabel: "Test",
                sourceName: sourceName,
                sourceUrl: sourceUrl,
                verificationMethod: "test"
            ),
            layeredArabicIndexSHA256: arabicEditionDigest
        )
    }

    private func page(
        ids: [String],
        page: Int = 1,
        totalPages: Int = 1,
        hasMore: Bool = false,
        placeholder: Bool = false
    ) -> ReaderPageResult {
        if placeholder {
            return ReaderPageResult(
                items: [], page: 0, pageSize: 0, totalPages: 0, hasMore: false,
                contentVersion: nil, paginationVersion: nil, pageKey: nil
            )
        }
        return ReaderPageResult(
            items: ids.map { hadith(providerHadithId: $0) },
            page: page, pageSize: 10, totalPages: totalPages, hasMore: hasMore,
            contentVersion: "cv1", paginationVersion: 1, pageKey: "pg\(page)"
        )
    }

    // MARK: - Grade mapping

    func testGradeMappingCoversKnownGrades() {
        XCTAssertEqual(ReaderGradeKind(normalizedGrade: "sahih"), .sahih)
        XCTAssertEqual(ReaderGradeKind(normalizedGrade: "hasan"), .hasan)
        XCTAssertEqual(ReaderGradeKind(normalizedGrade: "daif"), .daif)
    }

    func testGradeMappingIsCaseInsensitiveAndTrims() {
        XCTAssertEqual(ReaderGradeKind(normalizedGrade: " Sahih "), .sahih)
        XCTAssertEqual(ReaderGradeKind(normalizedGrade: "HASAN"), .hasan)
        XCTAssertEqual(ReaderGradeKind(normalizedGrade: "Dhaif"), .daif)
    }

    func testGradeMappingUnknownIsUnverified() {
        for grade: String? in [nil, "", "unknown", "weak", "sahih_li_ghairihi"] {
            XCTAssertEqual(
                ReaderGradeKind(normalizedGrade: grade), .unverified,
                "grade \(grade ?? "nil") must not invent a dot color"
            )
        }
    }

    func testExactPublisherGradeConsensus() {
        func grade(
            _ key: String = "unknown", _ label: String, _ authority: String = "Publisher assessor",
            _ url: String = "https://example.org/hadith/1"
        ) -> LayeredPassage.Grade {
            .init(grade: key, label: label, authority: authority, sourceUrl: url)
        }
        let exact = grade("unknown", "Sahih")
        XCTAssertEqual(ReaderGradeKind.consensus([exact]), .sahih)
        XCTAssertEqual(ReaderGradeKind.consensus([exact, grade("unknown", "صحيح", "Other assessor")]), .sahih)
        XCTAssertEqual(ReaderGradeKind.consensus([grade("hasan", "Hasan")]), .hasan)
        XCTAssertEqual(ReaderGradeKind.consensus([grade("unknown", "Da’if")]), .daif)
        XCTAssertEqual(ReaderGradeKind.consensus([]), .unverified)
        XCTAssertEqual(ReaderGradeKind.consensus([exact, grade("unknown", "Hasan")]), .unverified)
        XCTAssertEqual(ReaderGradeKind.consensus([exact, grade("unknown", "Sahih li ghairihi")]), .unverified)
        XCTAssertEqual(ReaderGradeKind.consensus([grade("sahih", "Hasan")]), .unverified)
        XCTAssertEqual(ReaderGradeKind.consensus([grade("unknown", "Sahih", "", "https://example.org/1")]), .unverified)
        XCTAssertEqual(
            ReaderGradeKind.consensus([grade("unknown", "Sahih", "Reviewer", "file:///tmp/passage")]), .unverified)
    }

    func testPublisherMarksUseDistinctSourceNames() {
        XCTAssertEqual(ReaderProvenance.publisherMark("Fawaz Hadith API"), "F")
        XCTAssertEqual(ReaderProvenance.publisherMark("Sunnah.now"), "SN")
        XCTAssertEqual(ReaderProvenance.publisherMark("Sunnah.com"), "SC")
        XCTAssertEqual(ReaderProvenance.publisherMark("samt-qa"), "ST")
        XCTAssertEqual(ReaderProvenance.publisherMark("HadeethEnc.com"), "HE")
        XCTAssertEqual(ReaderProvenance.publisherMark("Rowad Translation Center"), "RT")
        XCTAssertEqual(ReaderProvenance.publisherMark("Sample Publisher"), "SP")
    }

    func testGradeDotsAreDistinctAndThemeAware() {
        let kinds: [ReaderGradeKind] = [.sahih, .hasan, .daif, .unverified]
        let darkHex = kinds.map { ReaderGradeDot.hex(for: $0, dark: true) }
        let lightHex = kinds.map { ReaderGradeDot.hex(for: $0, dark: false) }
        XCTAssertEqual(Set(darkHex).count, 4, "every grade needs its own dark dot")
        XCTAssertEqual(Set(lightHex).count, 4, "every grade needs its own light dot")
        // Theme-aware: dark and light variants differ so the dot stays
        // visible on both dark and light/paper reader themes.
        for kind in kinds {
            XCTAssertNotEqual(
                ReaderGradeDot.hex(for: kind, dark: true),
                ReaderGradeDot.hex(for: kind, dark: false),
                "\(kind) dot must adapt to the theme"
            )
        }
    }

    func testGradeDotsFollowTheResolvedSurfaceForEveryPreset() {
        let grades: [ReaderGradeKind] = [.sahih, .hasan, .daif, .unverified]
        for preset in ReaderPreset.allCases {
            for appearance in ReaderAppearance.allCases {
                for systemDark in [false, true] {
                    var preferences = ReaderPreferences()
                    preferences.appTheme = systemDark ? .light : .dark
                    preferences.localAppearance = ReaderLocalAppearance(
                        preset: preset, appearance: appearance, projectedTheme: preset.legacyTheme
                    )
                    let palette = ReaderPalette.resolved(preferences, systemDark: systemDark)
                    XCTAssertTrue(palette.isDark)
                    for grade in grades {
                        let expected = Color(hex: ReaderGradeDot.hex(for: grade, dark: true))
                        XCTAssertEqual(ReaderGradeDot.color(for: grade, palette: palette), expected)
                    }
                }
            }
        }
    }

    func testReaderAndTodayStatusInksContrastWithEveryPresetSurface() {
        func luminance(_ color: Color) -> Float {
            let channels = color.resolve(in: EnvironmentValues())
            return 0.2126 * channels.linearRed + 0.7152 * channels.linearGreen + 0.0722 * channels.linearBlue
        }

        let grades: [ReaderGradeKind] = [.sahih, .hasan, .daif, .unverified]
        for preset in ReaderPreset.allCases {
            for dark in [false, true] {
                let palette = ReaderPalette.resolved(preset, dark: dark)
                let markers =
                    grades.map { ReaderGradeDot.color(for: $0, palette: palette) }
                    + [palette.bookmark, palette.favorite]
                let inks = markers.map { ($0, Float(3)) } + [(palette.destructive, Float(4.5))]
                for surface in [palette.background, palette.surface, palette.surfaceElevated] {
                    let background = luminance(surface)
                    for (ink, minimum) in inks {
                        let foreground = luminance(ink)
                        let contrast = (max(foreground, background) + 0.05) / (min(foreground, background) + 0.05)
                        XCTAssertGreaterThanOrEqual(contrast, minimum, "\(preset) dark=\(dark)")
                    }
                }
            }
        }
    }

    // MARK: - Source label and marker

    func testShortNamesForAllSevenCollections() {
        let cases: [(slug: String, name: String, short: String)] = [
            ("bukhari", "Sahih al-Bukhari", "Bukhari"),
            ("muslim", "Sahih Muslim", "Muslim"),
            ("sunan-nasai", "Sunan an-Nasa'i", "Nasa'i"),
            ("abu-dawood", "Abu Dawood", "Abu Dawud"),
            ("tirmidhi", "Jami` at-Tirmidhi", "Tirmidhi"),
            ("ibn-majah", "Ibn Majah", "Ibn Majah"),
            ("mishkat-al-masabih", "Mishkat al-Masabih", "Mishkat"),
        ]
        for (slug, name, short) in cases {
            XCTAssertEqual(
                ReaderSourceLabel.shortName(collectionSlug: slug, collectionName: name),
                short, slug
            )
        }
    }

    func testShortNameFallsBackToCollectionName() {
        XCTAssertEqual(
            ReaderSourceLabel.shortName(collectionSlug: "forty-nawawi", collectionName: "Forty Nawawi"),
            "Forty Nawawi"
        )
    }

    func testSourceLabelTextIsCompact() {
        XCTAssertEqual(ReaderSourceLabel.text(for: hadith()), "Bukhari – 57")
        XCTAssertEqual(
            ReaderSourceLabel.text(for: hadith(providerHadithId: "4.5", collectionSlug: "muslim", collectionName: "Sahih Muslim")),
            "Muslim – 4.5"
        )
    }

    func testHeaderTextIsCompactLabelWithoutBrackets() {
        XCTAssertEqual(ReaderSourceLabel.headerText(for: hadith()), "Bukhari · 57")
        XCTAssertEqual(
            ReaderSourceLabel.headerText(for: hadith(providerHadithId: "4.5", collectionSlug: "muslim", collectionName: "Sahih Muslim")),
            "Muslim · 4.5"
        )
        XCTAssertFalse(ReaderSourceLabel.headerText(for: hadith()).contains("Chapter"))
        XCTAssertFalse(ReaderSourceLabel.headerText(for: hadith()).contains("Hadith"))
    }

    func testLayeredHeaderUsesOnlyVerifiedNumbersAndPreservesTheFullCitation() throws {
        let legacy = """
            {
              "_id":"row","canonicalId":"canonical","provider":"layered","providerHadithId":"internal",
              "collectionSlug":"bukhari","collectionName":"Bukhari","arabicText":"نص",
              "layeredPrimaryNumber":"999","referenceDisplay":"Bukhari · 8 / 8 / 1",
              "authenticity":{"kind":"","claimScope":"","sourceLabel":"","sourceName":"",
                "sourceUrl":"","verificationMethod":""}
            }
            """
        let decoded = try JSONDecoder().decode(ReaderHadith.self, from: Data(legacy.utf8))
        XCTAssertEqual(ReaderSourceLabel.headerText(for: decoded), "Bukhari")
        XCTAssertEqual(ReaderSourceLabel.text(for: decoded), "Bukhari · 8 / 8 / 1")
        let mapped = ReaderHadith(
            _id: decoded.id, provider: decoded.provider, canonicalId: decoded.canonicalId,
            providerHadithId: decoded.providerHadithId, collectionSlug: decoded.collectionSlug,
            volumeId: nil, chapterId: nil, arabicText: decoded.arabicText, englishText: nil, narrator: nil,
            referenceDisplay: decoded.referenceDisplay, layeredPrimaryNumber: "8",
            collectionName: decoded.collectionName, chapterName: nil, authenticity: decoded.authenticity)
        XCTAssertEqual(ReaderSourceLabel.headerText(for: mapped), "Bukhari · 8")
        XCTAssertEqual(ReaderSourceLabel.text(for: mapped), decoded.referenceDisplay)
    }

    // MARK: - Narrator visibility (round 2: every mode)

    func testNarratorShowsInAllThreeVisibilityModes() {
        // Mixed mode: both layers visible.
        XCTAssertTrue(ReaderNarratorLine.shouldShow(
            narrator: "Narrated by Umar", arabicVisible: true, translationVisible: true
        ))
        // Arabic-only mode: the narrator stays, above the Arabic block.
        XCTAssertTrue(ReaderNarratorLine.shouldShow(
            narrator: "Narrated by Umar", arabicVisible: true, translationVisible: false
        ))
        // Translation-only mode: the narrator keeps its leading-edge line.
        XCTAssertTrue(ReaderNarratorLine.shouldShow(
            narrator: "Narrated by Umar", arabicVisible: false, translationVisible: true
        ))
    }

    func testNarratorHiddenWithoutTextOrWithoutLayers() {
        XCTAssertFalse(ReaderNarratorLine.shouldShow(
            narrator: nil, arabicVisible: true, translationVisible: true
        ))
        XCTAssertFalse(ReaderNarratorLine.shouldShow(
            narrator: "  ", arabicVisible: true, translationVisible: true
        ))
        // Both layers hidden is rejected by the F2 contract before render;
        // the rule still hides the narrator there.
        XCTAssertFalse(ReaderNarratorLine.shouldShow(
            narrator: "Narrated by Umar", arabicVisible: false, translationVisible: false
        ))
    }

    // MARK: - Saved-state mini markers

    func testSavedMarkersBookmarkThenFavorite() {
        XCTAssertEqual(
            ReaderSavedMarkers.visible(bookmarked: true, favorited: true),
            [.bookmark, .favorite]
        )
        XCTAssertEqual(
            ReaderSavedMarkers.visible(bookmarked: true, favorited: false),
            [.bookmark]
        )
        XCTAssertEqual(
            ReaderSavedMarkers.visible(bookmarked: false, favorited: true),
            [.favorite]
        )
        XCTAssertEqual(
            ReaderSavedMarkers.visible(bookmarked: false, favorited: false),
            []
        )
    }

    // MARK: - Action set

    func testAllSevenActionsWithLoadedTranslation() {
        XCTAssertEqual(ReaderHadithActions.available(hasLoadedTranslation: true).count, 7)
        XCTAssertTrue(ReaderHadithActions.available(hasLoadedTranslation: true).contains(.share))
        XCTAssertTrue(ReaderHadithActions.available(hasLoadedTranslation: true).contains(.report))
    }

    func testReportGatedWithoutLoadedTranslation() {
        let actions = ReaderHadithActions.available(hasLoadedTranslation: false)
        XCTAssertEqual(actions.count, 6)
        XCTAssertFalse(actions.contains(.report))
        // The sighted long-press menu and the VoiceOver set stay identical.
        XCTAssertTrue(actions.contains(.share))
        XCTAssertTrue(actions.contains(.suggest))
    }

    // MARK: - Chapter subtitles

    func testArabicSubtitleOnlyWhenDifferent() {
        XCTAssertEqual(
            ReaderChapterLine.arabicSubtitle(
                title: "Belief",
                arabicTitle: "كتاب الإيمان",
                arabicVisible: true
            ),
            "كتاب الإيمان"
        )
        for arabic: String? in [nil, "", "  ", "Belief"] {
            XCTAssertNil(
                ReaderChapterLine.arabicSubtitle(
                    title: "Belief",
                    arabicTitle: arabic,
                    arabicVisible: true
                ),
                "arabic \(arabic ?? "nil") must not render a second line"
            )
        }
        XCTAssertNil(
            ReaderChapterLine.arabicSubtitle(
                title: "Belief",
                arabicTitle: "كتاب الإيمان",
                arabicVisible: false
            )
        )
    }

    func testArabicTitleLookupNeverSynthesizes() {
        let volumes = [
            OutlineVolume(
                volumeId: "2",
                title: "Volume 2",
                hadithCount: 3,
                chapters: [
                    OutlineChapter(
                        chapterId: "42",
                        title: "Belief",
                        arabicTitle: "كتاب الإيمان",
                        hadithCount: 2,
                        firstProviderHadithId: "58"
                    ),
                ]
            ),
        ]
        XCTAssertEqual(
            ReaderChapterLine.arabicTitle(forChapterId: "42", in: volumes, volumeId: "2"),
            "كتاب الإيمان"
        )
        XCTAssertNil(ReaderChapterLine.arabicTitle(forChapterId: "43", in: volumes, volumeId: "2"))
        XCTAssertNil(ReaderChapterLine.arabicTitle(forChapterId: nil, in: volumes, volumeId: "2"))
        XCTAssertNil(ReaderChapterLine.arabicTitle(forChapterId: "42", in: volumes, volumeId: "9"))
        XCTAssertNil(ReaderChapterLine.arabicTitle(forChapterId: "42", in: [], volumeId: "2"))
    }

    // MARK: - Volume corner and range

    func testFullyCachedRequiresCompletePages() {
        XCTAssertTrue(ReaderVolumeRange.isFullyCached(pages: [page(ids: ["57"])]))
        XCTAssertTrue(
            ReaderVolumeRange.isFullyCached(
                pages: [page(ids: ["57"], totalPages: 2, hasMore: true), page(ids: ["58"], page: 2, totalPages: 2)]
            ))
        XCTAssertFalse(ReaderVolumeRange.isFullyCached(pages: []))
        XCTAssertFalse(ReaderVolumeRange.isFullyCached(
            pages: [page(ids: ["57"], hasMore: true)]
        ), "more pages outstanding means the range is not the volume range")
        XCTAssertFalse(ReaderVolumeRange.isFullyCached(
            pages: [page(ids: [], placeholder: true), page(ids: ["57"], page: 2)]
        ), "a skipped placeholder page means the volume is not fully cached")
        XCTAssertFalse(ReaderVolumeRange.isFullyCached(pages: [page(ids: ["58"], page: 2, totalPages: 2)]))
        let changed = ReaderPageResult(
            items: [hadith(providerHadithId: "58")], page: 2, pageSize: 1,
            totalPages: 2, hasMore: false, contentVersion: "cv2", paginationVersion: 1, pageKey: "pg2")
        XCTAssertFalse(
            ReaderVolumeRange.isFullyCached(pages: [page(ids: ["57"], totalPages: 2, hasMore: true), changed]))
    }

    func testCornerTextAppendsRangeOnlyWhenCached() {
        XCTAssertEqual(
            ReaderVolumeRange.cornerText(
                volumeTitle: "Volume 2",
                pages: [
                    page(ids: ["57", "58"], totalPages: 2, hasMore: true), page(ids: ["59"], page: 2, totalPages: 2),
                ]
            ),
            "Volume 2: 57–59"
        )
        XCTAssertEqual(
            ReaderVolumeRange.cornerText(volumeTitle: "Volume 2", pages: [page(ids: ["57"])]),
            "Volume 2: 57"
        )
        XCTAssertEqual(
            ReaderVolumeRange.cornerText(
                volumeTitle: "Volume 2",
                pages: [page(ids: ["57"], hasMore: true)]
            ),
            "Volume 2",
            "title only while pages are still loading"
        )
        XCTAssertEqual(
            ReaderVolumeRange.cornerText(volumeTitle: "Volume 2", pages: []),
            "Volume 2"
        )
    }

    func testLayeredRangeUsesPrintedLabelAndNeverCanonicalSlug() {
        let first = hadith(providerHadithId: "sunnah-now-bukhari-1", provider: "layered", layeredPrimaryNumber: "1")
        let last = hadith(providerHadithId: "sunnah-now-bukhari-7", provider: "layered", layeredPrimaryNumber: "7")
        let page = ReaderPageResult(
            items: [first, last], page: 1, pageSize: 2, totalPages: 1,
            hasMore: false, contentVersion: "cv1:layered:fixture", paginationVersion: 3, pageKey: "pg1:fixture")
        XCTAssertEqual(ReaderVolumeRange.cornerText(volumeTitle: "Volume 1", pages: [page]), "Volume 1: 1–7")
        let unnumbered = hadith(providerHadithId: "canonical-address", provider: "layered")
        XCTAssertNil(unnumbered.rangeDisplayNumber)
    }

    func testCrossVolumeTitleNeverFallsBackToRawID() {
        let volume = OutlineVolume(volumeId: "volume-7", title: "", hadithCount: 2)
        XCTAssertEqual(volume.navigationTitle, "Volume 7")
        let named = OutlineVolume(
            volumeId: "volume-7", title: "Volume 7", firstChapterTitle: "Belief",
            hadithCount: 2, firstChapterArabicTitle: "الإيمان")
        XCTAssertEqual(named.navigationTitle, "Belief")
        XCTAssertEqual(
            ReaderVolumeHeaderTitle.actualTitle(volume: named, arabicVisible: true, translationVisible: false),
            "الإيمان")
    }

    func testVolumeHeaderOnlyOnFirstPage() {
        XCTAssertTrue(ReaderVolumeHeader.showsHeader(pageIndex: 0))
        XCTAssertFalse(ReaderVolumeHeader.showsHeader(pageIndex: 1))
        XCTAssertTrue(ReaderVolumeHeader.showsCornerLabel(pageIndex: 1))
        XCTAssertFalse(ReaderVolumeHeader.showsCornerLabel(pageIndex: 0))
    }

    // MARK: - Bottom pills (round 2)

    private var pillVolumes: [OutlineVolume] {
        [
            OutlineVolume(volumeId: "1", title: "Volume 1", hadithCount: 1),
            OutlineVolume(volumeId: "2", title: "Volume 2", hadithCount: 3),
            OutlineVolume(volumeId: "3", title: "Volume 3", hadithCount: 1),
        ]
    }

    func testPillsMidVolumeShowNeighborPageNumbers() {
        let state = ReaderPagePills.state(
            pageIndex: 4,
            hasPreviousPage: true,
            hasNextPage: true,
            atLoadedPage: true,
            volumes: pillVolumes,
            selectedVolumeId: "2"
        )
        XCTAssertEqual(state.previous?.label, "Page 4")
        XCTAssertEqual(state.previous?.target, .page(3))
        XCTAssertEqual(state.previous?.turn, .previous)
        XCTAssertFalse(state.previous?.crossesVolume == true)
        XCTAssertEqual(state.next?.label, "Page 6")
        XCTAssertEqual(state.next?.target, .page(5))
        XCTAssertEqual(state.next?.turn, .next)
        XCTAssertFalse(state.next?.crossesVolume == true)
    }

    func testPillsAtVolumeEdgesNameTheNeighborVolume() {
        // First page of Volume 2: the previous pill names Volume 1 in
        // full and targets its last page; the next pill stays a neighbor.
        let first = ReaderPagePills.state(
            pageIndex: 0,
            hasPreviousPage: false,
            hasNextPage: true,
            atLoadedPage: true,
            volumes: pillVolumes,
            selectedVolumeId: "2"
        )
        XCTAssertEqual(first.previous?.label, "Volume 1")
        XCTAssertEqual(first.previous?.target, .volumeLast(volumeId: "1"))
        XCTAssertEqual(first.previous?.turn, .previous)
        XCTAssertTrue(first.previous?.crossesVolume == true)
        XCTAssertEqual(first.next?.label, "Page 2")

        // Last page of Volume 2: the next pill names Volume 3 in full and
        // targets its first page; the previous pill stays a neighbor.
        let last = ReaderPagePills.state(
            pageIndex: 1,
            hasPreviousPage: true,
            hasNextPage: false,
            atLoadedPage: true,
            volumes: pillVolumes,
            selectedVolumeId: "2"
        )
        XCTAssertEqual(last.previous?.label, "Page 1")
        XCTAssertEqual(last.next?.label, "Volume 3")
        XCTAssertEqual(last.next?.target, .volumeFirst(volumeId: "3"))
        XCTAssertEqual(last.next?.turn, .next)
        XCTAssertTrue(last.next?.crossesVolume == true)
    }

    func testPillsMissingAtAbsoluteEnds() {
        let start = ReaderPagePills.state(
            pageIndex: 0,
            hasPreviousPage: false,
            hasNextPage: false,
            atLoadedPage: true,
            volumes: pillVolumes,
            selectedVolumeId: "1"
        )
        XCTAssertNil(start.previous, "first page of the first volume has no previous pill")
        XCTAssertEqual(start.next?.label, "Volume 2")

        let end = ReaderPagePills.state(
            pageIndex: 0,
            hasPreviousPage: false,
            hasNextPage: false,
            atLoadedPage: true,
            volumes: pillVolumes,
            selectedVolumeId: "3"
        )
        XCTAssertEqual(end.previous?.label, "Volume 2")
        XCTAssertNil(end.next, "last page of the last volume has no next pill")
    }

    func testPillsFollowOutlineOrderWithFullTitles() {
        // Volume order is the outline order, and titles are never reduced
        // to bare numbers.
        let reordered = [pillVolumes[2], pillVolumes[0], pillVolumes[1]]
        let state = ReaderPagePills.state(
            pageIndex: 0,
            hasPreviousPage: false,
            hasNextPage: false,
            atLoadedPage: true,
            volumes: reordered,
            selectedVolumeId: "1"
        )
        XCTAssertEqual(state.previous?.label, "Volume 3")
        XCTAssertEqual(state.previous?.target, .volumeLast(volumeId: "3"))
        XCTAssertEqual(state.next?.label, "Volume 2")
        XCTAssertEqual(state.next?.target, .volumeFirst(volumeId: "2"))
        for label in [state.previous?.label, state.next?.label].compactMap({ $0 }) {
            XCTAssertFalse(label.allSatisfy { $0.isNumber }, "never a bare number: \(label)")
        }
    }

    func testPillsHideCrossVolumeTargetsUntilLoaded() {
        // A placeholder page still fetching must not offer a volume jump.
        let state = ReaderPagePills.state(
            pageIndex: 0,
            hasPreviousPage: false,
            hasNextPage: false,
            atLoadedPage: false,
            volumes: pillVolumes,
            selectedVolumeId: "2"
        )
        XCTAssertNil(state.previous)
        XCTAssertNil(state.next)
    }

    func testPillChevronsMirrorInRTL() {
        XCTAssertEqual(ReaderPagePills.chevronImage(for: .previous, pageDirection: .ltr), "chevron.left")
        XCTAssertEqual(ReaderPagePills.chevronImage(for: .next, pageDirection: .ltr), "chevron.right")
        XCTAssertEqual(ReaderPagePills.chevronImage(for: .previous, pageDirection: .rtl), "chevron.right")
        XCTAssertEqual(ReaderPagePills.chevronImage(for: .next, pageDirection: .rtl), "chevron.left")
    }

    // MARK: - String Catalog plurals

    func testVolumeCountPluralEntryExists() throws {
        let catalogURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Hadithly/Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let catalog = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])
        let entry = try XCTUnwrap(strings["%lld hadiths"] as? [String: Any])
        let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any])
        let english = try XCTUnwrap(localizations["en"] as? [String: Any])
        let variations = try XCTUnwrap(english["variations"] as? [String: Any])
        let plural = try XCTUnwrap(variations["plural"] as? [String: Any])
        XCTAssertNotNil(plural["one"], "English needs the one category (1 hadith)")
        XCTAssertNotNil(plural["other"], "English needs the other category (10 hadiths)")
    }

    // MARK: - Position survival across the density restyle

    /// Slice A changes spacing, alignment, and chrome but keeps the R1/R2
    /// position path byte-identical: the reanchored projection preserves
    /// the semantic anchor and offsets against the current layout
    /// signature, so restoration lands exactly where reading stopped.
    func testReanchorPreservesAnchorAcrossRestyle() {
        let anchor = hadith(providerHadithId: "57")
        let layout = ReadingLayout(
            locale: "en",
            arabicVisible: true,
            translationVisible: true,
            arabicFontId: "amiri",
            arabicFontSize: 26,
            widthClass: .compact,
            paginationVersion: 1
        )
        let pageResult = page(ids: ["57", "58"])
        let position = ReaderModel.reanchoredPosition(
            anchor: anchor,
            page: pageResult,
            volumeId: "2",
            rawPageOffset: 120,
            normalizedOffset: 0.25,
            layout: layout
        )
        XCTAssertEqual(position.anchor.providerHadithId, "57")
        XCTAssertEqual(position.anchor.collectionSlug, "bukhari")
        XCTAssertEqual(position.layoutSignature, layout.signature)
        XCTAssertEqual(position.normalizedOffset, 0.25, accuracy: 1e-9)
        XCTAssertEqual(position.rawPageOffset, 120, accuracy: 1e-9)
        XCTAssertEqual(position.volumeId, "2")
    }

    func testScrollRestorationMathUnchanged() {
        // Tall item: the normalized offset maps into the scrollable range
        // as offset / (itemHeight - viewportHeight), unclamped.
        XCTAssertEqual(
            ReaderScrollRestoration.anchorY(normalizedOffset: 0, itemHeight: 2000, viewportHeight: 700),
            0, accuracy: 1e-9
        )
        XCTAssertEqual(
            ReaderScrollRestoration.anchorY(normalizedOffset: 1, itemHeight: 2000, viewportHeight: 700),
            2000 / 1300, accuracy: 1e-9
        )
        // Short items and empty viewports anchor at the top, as before.
        XCTAssertEqual(
            ReaderScrollRestoration.anchorY(normalizedOffset: 0.5, itemHeight: 400, viewportHeight: 700),
            0, accuracy: 1e-9
        )
    }
}
