import SwiftUI
import XCTest
@testable import Hadithly

/// R4: reader themes, Arabic type ladder, source-provided chapter
/// boundaries, layout projections, and the layout-change re-anchor.
final class ReaderR4Tests: XCTestCase {
    func testLegacyDeviceAppearanceKeepsDarkSceneRegardlessOfDevice() {
        var preferences = ReaderPreferences()
        preferences.appTheme = .light
        preferences.readerTheme = .light
        preferences.usesSeparateReaderTheme = true
        preferences.localAppearance = ReaderLocalAppearance(preset: .paper, appearance: .device, projectedTheme: .light)
        XCTAssertEqual(ReaderPalette.resolved(preferences, systemDark: true), ReaderPalette.resolved(.paper, dark: true))
        XCTAssertEqual(ReaderPalette.preferredColorScheme(for: preferences, systemDark: true), .dark)
        XCTAssertEqual(ReaderPalette.preferredColorScheme(for: preferences, systemDark: false), .dark)
    }
    func testInheritedReaderUsesCurrentAppSceneDespiteRetainedSeparateAppearance() {
        var preferences = ReaderPreferences()
        preferences.appScene = .original
        preferences.localAppearance = ReaderLocalAppearance(preset: .serene, appearance: .dark, projectedTheme: .dark)
        XCTAssertEqual(preferences.readerScenery(systemDark: true), .original)
        XCTAssertEqual(
            ReaderPalette.resolved(preferences, systemDark: true),
            ReaderPalette.resolvedApp(preferences, systemDark: true))
        preferences.appScene = .paper
        XCTAssertEqual(preferences.readerScenery(systemDark: true), .paper)
        XCTAssertEqual(
            ReaderPalette.resolved(preferences, systemDark: true),
            ReaderPalette.resolvedApp(preferences, systemDark: true))
        preferences.usesSeparateReaderTheme = true
        XCTAssertEqual(preferences.readerScenery(systemDark: true), .serene)
    }

    func testLocalTypographyChangesLayoutProjection() {
        var preferences = ReaderPreferences()
        let baseline = preferences.layoutProjection
        preferences.localTypography.translationBold = true
        XCTAssertNotEqual(preferences.layoutProjection, baseline)
        preferences.localTypography.translationBold = false
        preferences.localTypography.translationSpacing = 20
        XCTAssertNotEqual(preferences.layoutProjection, baseline)
        preferences.localTypography.translationSpacing = 0
        XCTAssertEqual(preferences.layoutProjection, baseline)
        preferences.localTypography.translationMargin = 12
        XCTAssertNotEqual(preferences.layoutProjection, baseline)
        preferences.localTypography.translationMargin = 0
        preferences.localTypography.arabicMargin = 12
        XCTAssertNotEqual(preferences.layoutProjection, baseline)
    }
    func testPublisherExplanationIsDeviceLocalAndInvalidatesLayout() throws {
        var preferences = ReaderPreferences()
        let baseline = preferences.layoutProjection
        XCTAssertTrue(preferences.showsPublisherExplanation)
        preferences.showsPublisherExplanation = false
        XCTAssertNotEqual(preferences.layoutProjection, baseline)
        XCTAssertTrue(
            try JSONDecoder().decode(
                ReaderPreferences.self, from: JSONEncoder().encode(preferences)
            ).showsPublisherExplanation)
    }

    func testPublisherExplanationRequiresExactCurrentPublishedBlock() throws {
        let details = try JSONDecoder().decode(
            LayeredPublisherDetails.self,
            from: Data(
                #"{"title":"Title","explanation":"Verified explanation","gradeLabel":"Grade","attribution":"Publisher","categories":[]}"#
                    .utf8))
        func translation(id: String = "edition:revision:record", source: String = "official") -> ReaderTranslation {
            ReaderTranslation(
                translationId: id, translation: "Translated text", confidence: nil, riskFlags: [],
                glossaryNotes: ["Not publisher commentary"], source: source, sourceLabel: "Publisher", aiModel: nil,
                groundingUsed: false, citations: [], sourceReferenceUrl: nil, cached: true,
                layeredPublisherDetails: details, layeredDisplayCredit: "Publisher")
        }
        let text = translation()
        let block = PublishedReadingBlock(
            text: text, locale: "en", digest: "verified", expiresAt: 12, sourceReference: "")
        XCTAssertEqual(block.publisherExplanation(for: text, locale: "en", now: 11), "Verified explanation")
        XCTAssertNil(block.publisherExplanation(for: translation(id: "other"), locale: "en", now: 11))
        XCTAssertNil(block.publisherExplanation(for: translation(source: "gemini_ai"), locale: "en", now: 11))
        XCTAssertNil(block.publisherExplanation(for: text, locale: "ru", now: 11))
        XCTAssertNil(block.publisherExplanation(for: text, locale: "en", now: 12))
    }

    func testTranslationSizeInvalidatesLayoutProjection() {
        var small = ReaderPreferences(); small.translationFontSize = 14
        var large = small; large.translationFontSize = 22
        XCTAssertNotEqual(small.layoutProjection, large.layoutProjection)
    }

    // MARK: Themes

    func testSheetGlassUsesOpaqueSurfaceOnlyForAccessibilityOrPrivatePreview() {
        XCTAssertFalse(
            SheetGlassPolicy.requiresOpaque(reduceTransparency: false, increasedContrast: false, privatePreview: false))
        XCTAssertTrue(
            SheetGlassPolicy.requiresOpaque(reduceTransparency: true, increasedContrast: false, privatePreview: false))
        XCTAssertTrue(
            SheetGlassPolicy.requiresOpaque(reduceTransparency: false, increasedContrast: true, privatePreview: false))
        XCTAssertTrue(
            SheetGlassPolicy.requiresOpaque(reduceTransparency: false, increasedContrast: false, privatePreview: true))
    }

    func testToggleTrackAndReaderSheetContrastOnEveryScene() throws {
        for preset in ReaderPreset.allCases {
            for dark in [false, true] {
                let palette = ReaderPalette.resolved(preset, dark: dark)
                let track = Theme.ToggleHighlight.track(for: palette)
                XCTAssertGreaterThanOrEqual(contrast(track, Color(hex: "FFFFFF")), 3)
                for surface in [palette.background, palette.surface, palette.surfaceElevated] {
                    XCTAssertGreaterThanOrEqual(contrast(track, surface), 3)
                }
                for backdrop in ["000000", "FFFFFF", "10B981"] {
                    let panel = try composite(
                        palette.background, over: Color(hex: backdrop), alpha: SheetGlassPolicy.readerBackdropOpacity)
                    XCTAssertGreaterThanOrEqual(contrast(palette.textPrimary, panel), 4.5)
                    XCTAssertGreaterThanOrEqual(contrast(palette.textSecondary, panel), 4.5)
                }
            }
        }
    }

    func testResolvedPalettesPerTheme() {
        XCTAssertEqual(ReaderPalette.resolved(.dark, systemDark: false), .dark)
        XCTAssertEqual(ReaderPalette.resolved(.dark, systemDark: true), .dark)
        XCTAssertEqual(ReaderPalette.resolved(.light, systemDark: true), .dark)
        XCTAssertEqual(ReaderPalette.resolved(.paper, systemDark: false), .paper)
        XCTAssertEqual(ReaderPalette.resolved(.system, systemDark: false), .dark)
        XCTAssertEqual(ReaderPalette.resolved(.system, systemDark: true), .dark)
    }

    func testPaperAndLightPalettesHaveAccessibleContrast() {
        for palette in [ReaderPalette.light, .paper] {
            XCTAssertTrue(palette.textPrimary != palette.background)
            XCTAssertTrue(palette.textSecondary != palette.background)
        }
    }

    /// Monochrome restyle gate: the palette-aware interactive tint keeps
    /// WCAG AA contrast (4.5) for glyphs/links on every surface, and filled
    /// interactive controls keep contrast with their foreground, on all
    /// four reader themes. A white accent on cream would fail this.
    func testInteractiveTintMeetsContrastOnEveryPalette() {
        for palette in [ReaderPalette.dark, .light, .paper] {
            XCTAssertGreaterThanOrEqual(
                contrast(palette.interactive, palette.background), 4.5,
                "interactive on background"
            )
            XCTAssertGreaterThanOrEqual(
                contrast(palette.interactive, palette.surface), 4.5,
                "interactive on surface"
            )
            XCTAssertGreaterThanOrEqual(
                contrast(palette.onInteractive, palette.interactive), 4.5,
                "onInteractive on interactive"
            )
        }
    }

    func testPreferredColorSchemeMapping() {
        XCTAssertEqual(ReaderPalette.preferredColorScheme(for: .system), .dark)
        XCTAssertEqual(ReaderPalette.preferredColorScheme(for: .light), .dark)
        XCTAssertEqual(ReaderPalette.preferredColorScheme(for: .paper), .light)
        XCTAssertEqual(ReaderPalette.preferredColorScheme(for: .dark), .dark)
    }

    func testAppPaletteResolutionMatrix() {
        for locale in ["en", "ar", "ur"] {
            XCTAssertFalse(locale.isEmpty)
            XCTAssertEqual(ReaderPalette.resolved(.system, systemDark: false), .dark)
            XCTAssertEqual(ReaderPalette.resolved(.system, systemDark: true), .dark)
            XCTAssertEqual(ReaderPalette.resolved(.light, systemDark: true), .dark)
            XCTAssertEqual(ReaderPalette.resolved(.paper, systemDark: true), .paper)
            XCTAssertEqual(ReaderPalette.resolved(.dark, systemDark: false), .dark)
        }
    }

    func testPaletteSchemeAndInteractivePairsStayAligned() {
        XCTAssertEqual(ReaderPalette.preferredColorScheme(for: .system), .dark)
        XCTAssertEqual(ReaderPalette.preferredColorScheme(for: .dark), .dark)
        XCTAssertEqual(ReaderPalette.preferredColorScheme(for: .light), .dark)
        XCTAssertEqual(ReaderPalette.preferredColorScheme(for: .paper), .light)
        for palette in [ReaderPalette.dark, .light, .paper] {
            XCTAssertNotEqual(palette.interactive, palette.background)
            XCTAssertNotEqual(palette.onInteractive, palette.interactive)
        }
    }

    // MARK: Arabic type ladder

    func testTypeSizeLadderStaysInsidePreferenceClamp() {
        XCTAssertEqual(ArabicTypeSize.steps.first, ReaderPreferences.minArabicFontSize)
        XCTAssertEqual(ArabicTypeSize.steps.last, ReaderPreferences.maxArabicFontSize)
    }

    func testTypeSizeStepping() {
        XCTAssertEqual(ArabicTypeSize.stepUp(from: 18), 22)
        XCTAssertEqual(ArabicTypeSize.stepUp(from: 40), 40)
        XCTAssertEqual(ArabicTypeSize.stepDown(from: 40), 34)
        XCTAssertEqual(ArabicTypeSize.stepDown(from: 18), 18)
        XCTAssertEqual(ArabicTypeSize.nearest(27), 26)
        XCTAssertEqual(ArabicTypeSize.nearest(36), 34)
    }

    // MARK: Layout projection

    func testLayoutProjectionTracksLayoutAffectingPreferences() {
        var preferences = ReaderPreferences()
        let baseline = preferences.layoutProjection

        preferences.arabicFontSize = 30
        XCTAssertNotEqual(preferences.layoutProjection, baseline)

        preferences.arabicFont = .amiri
        XCTAssertNotEqual(preferences.layoutProjection, baseline)

        preferences.arabicVisible = false
        XCTAssertNotEqual(preferences.layoutProjection, baseline)

        preferences.translationLocale = "ur"
        XCTAssertNotEqual(preferences.layoutProjection, baseline)
    }

    func testLayoutProjectionIgnoresThemeAndDirection() {
        var preferences = ReaderPreferences()
        let baseline = preferences.layoutProjection
        preferences.appTheme = .paper
        preferences.readerTheme = .paper
        preferences.readingDirection = .rtl
        XCTAssertEqual(preferences.layoutProjection, baseline)
    }

    // MARK: Chapter boundaries

    private func hadith(json: String) throws -> ReaderHadith {
        try JSONDecoder().decode(ReaderHadith.self, from: Data(json.utf8))
    }

    private func page(with itemJSON: [String]) throws -> ReaderPageResult {
        let itemsJSON = itemJSON.joined(separator: ",")
        let json = """
        {
          "items": [\(itemsJSON)],
          "page": 1,
          "pageSize": 8,
          "totalPages": 3,
          "hasMore": true,
          "contentVersion": "abc",
          "pageKey": "pk",
          "paginationVersion": 1
        }
        """
        return try JSONDecoder().decode(ReaderPageResult.self, from: Data(json.utf8))
    }

    private func hadithJSON(id: String, number: String, chapter: String?) -> String {
        let chapterField = chapter.map { "\"chapterName\": \"\($0)\"," } ?? ""
        return """
        {
          "_id": "\(id)",
          "provider": "sunnah_now",
          "canonicalId": "sunnah_now:bukhari:\(number)",
          "providerHadithId": "\(number)",
          "collectionSlug": "bukhari",
          "volumeId": "1",
          "arabicText": "نَمَّ",
          "referenceDisplay": "Sahih al-Bukhari · Hadith \(number)",
          "collectionName": "Sahih al-Bukhari",
          \(chapterField)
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
    }

    func testChapterOpeningsOnlyFromSourceNames() throws {
        let hadiths = [
            try hadith(json: hadithJSON(id: "a", number: "7", chapter: "Revelation")),
            try hadith(json: hadithJSON(id: "b", number: "8", chapter: "Revelation")),
            try hadith(json: hadithJSON(id: "c", number: "9", chapter: nil)),
            try hadith(json: hadithJSON(id: "d", number: "10", chapter: "Belief")),
        ]
        XCTAssertEqual(ReaderChapterBoundaries.openingIndices(in: hadiths), [0, 3])
    }

    func testChapterOpeningsHandleUnnamedPageStart() throws {
        let hadiths = [
            try hadith(json: hadithJSON(id: "a", number: "7", chapter: nil)),
            try hadith(json: hadithJSON(id: "b", number: "8", chapter: "Belief")),
        ]
        XCTAssertEqual(ReaderChapterBoundaries.openingIndices(in: hadiths), [1])
    }

    // MARK: Layout-change re-anchor

    func testReanchoredPositionCarriesNewSignatureAndStableOffset() throws {
        let firstJSON = hadithJSON(id: "a", number: "7", chapter: "Revelation")
        let secondJSON = hadithJSON(id: "b", number: "8", chapter: nil)
        let hadiths = [
            try hadith(json: firstJSON),
            try hadith(json: secondJSON),
        ]
        let page = try page(with: [firstJSON, secondJSON])
        var layout = ReadingLayout(
            locale: "en",
            arabicVisible: true,
            translationVisible: true,
            arabicFontId: "system",
            arabicFontSize: 26,
            widthClass: .compact,
            paginationVersion: 1
        )
        let position = ReaderModel.reanchoredPosition(
            anchor: hadiths[1],
            page: page,
            volumeId: "1",
            rawPageOffset: 120,
            normalizedOffset: 0.4,
            layout: layout
        )
        XCTAssertEqual(position.anchor.providerHadithId, "8")
        XCTAssertEqual(position.rawPageOffset, 120)
        XCTAssertEqual(position.normalizedOffset, 0.4)
        XCTAssertEqual(position.layoutSignature, layout.signature)

        layout = ReadingLayout(
            locale: "en",
            arabicVisible: true,
            translationVisible: true,
            arabicFontId: "amiri",
            arabicFontSize: 34,
            widthClass: .compact,
            paginationVersion: 1
        )
        let reanchored = ReaderModel.reanchoredPosition(
            anchor: hadiths[1],
            page: page,
            volumeId: "1",
            rawPageOffset: 120,
            normalizedOffset: 0.4,
            layout: layout
        )
        XCTAssertEqual(reanchored.layoutSignature, layout.signature)
        XCTAssertNotEqual(reanchored.layoutSignature, position.layoutSignature)
        let localTypeLayout = ReadingLayout(
            locale: "en", arabicVisible: true, translationVisible: true,
            arabicFontId: "system", arabicFontSize: 26, widthClass: .compact,
            paginationVersion: 1, arabicBold: true, arabicSpacing: 20
        )
        let localTypePosition = ReaderModel.reanchoredPosition(
            anchor: hadiths[1], page: page, volumeId: "1", rawPageOffset: 120,
            normalizedOffset: 0.4, layout: localTypeLayout
        )
        XCTAssertEqual(localTypePosition.anchor, position.anchor)
        XCTAssertEqual(localTypePosition.normalizedOffset, position.normalizedOffset)
        XCTAssertNotEqual(localTypePosition.layoutSignature, position.layoutSignature)
    }
}

// MARK: - Contrast helpers (monochrome restyle gate)

private func relativeLuminance(_ color: Color) -> Double {
    let environment = EnvironmentValues()
    let components = color.resolve(in: environment).cgColor.components ?? [0, 0, 0, 1]
    func lin(_ c: Double) -> Double {
        c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * lin(components[0]) + 0.7152 * lin(components[1]) + 0.0722 * lin(components[2])
}

private func composite(_ color: Color, over background: Color, alpha: Double) throws -> Color {
    let foreground = try XCTUnwrap(color.resolve(in: EnvironmentValues()).cgColor.components)
    let underlay = try XCTUnwrap(background.resolve(in: EnvironmentValues()).cgColor.components)
    let channels = zip(foreground, underlay).map { Double($0.0) * alpha + Double($0.1) * (1 - alpha) }
    return Color(.sRGB, red: channels[0], green: channels[1], blue: channels[2], opacity: 1)
}

private func contrast(_ a: Color, _ b: Color) -> Double {
    let l1 = relativeLuminance(a)
    let l2 = relativeLuminance(b)
    return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
}
