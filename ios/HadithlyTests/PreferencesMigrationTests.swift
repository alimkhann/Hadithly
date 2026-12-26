import XCTest
@testable import Hadithly

final class PreferencesMigrationTests: XCTestCase {
    @MainActor
    func testScenicVariantsPersistWithoutChangingReaderTypeOrSyncPayload() throws {
        let defaults = makeDefaults()
        let store = PreferencesStore(userDefaults: defaults)
        store.setArabicFont(.scheherazadeNew)
        store.setTranslationFont(.literata)
        XCTAssertEqual(Set(ReaderPreset.allCases.map(\.sceneAsset)).count, ReaderPreset.allCases.count)
        for preset in ReaderPreset.allCases {
            for dark in [true, false] {
                store.setAppScene(preset, dark: dark)
                let restored = PreferencesStore(userDefaults: defaults).preferences
                XCTAssertEqual(restored.appScenery(systemDark: !dark), preset)
                XCTAssertEqual(restored.readerScenery(systemDark: !dark), preset)
                let expectedDark = dark || preset != .paper
                XCTAssertEqual(
                    ReaderPalette.resolvedApp(restored, systemDark: !dark), .resolved(preset, dark: expectedDark))
                XCTAssertEqual(
                    ReaderPalette.resolved(restored, systemDark: !dark), .resolved(preset, dark: expectedDark))
                XCTAssertEqual(restored.arabicFont, .scheherazadeNew)
                XCTAssertEqual(restored.translationFont, .literata)
                let encoded = try JSONEncoder().encode(restored)
                XCTAssertNil(try JSONDecoder().decode(ReaderPreferences.self, from: encoded).appScene)
            }
        }
    }

    @MainActor
    func testIndependentReaderSceneCanRejoinAppEvenWhenProjectedThemesMatch() {
        let defaults = makeDefaults()
        let store = PreferencesStore(userDefaults: defaults)
        store.setAppScene(.original, dark: true)
        store.setReaderScene(.serene, dark: true)
        store.setAppScene(.classic, dark: true)
        let reloaded = PreferencesStore(userDefaults: defaults)
        XCTAssertEqual(reloaded.preferences.readerScenery(systemDark: false), .serene)
        XCTAssertEqual(reloaded.preferences.appScenery(systemDark: false), .classic)
        reloaded.useAppSceneForReader()
        XCTAssertFalse(reloaded.preferences.usesSeparateReaderTheme)
        XCTAssertNil(reloaded.preferences.localAppearance)
        XCTAssertEqual(PreferencesStore(userDefaults: defaults).preferences.readerScenery(systemDark: false), .classic)
    }

    @MainActor
    func testLegacySceneMappingAndLocalChangesDoNotRewriteSyncedAppearance() {
        let store = PreferencesStore(userDefaults: makeDefaults())
        store.setTheme(.paper)
        XCTAssertEqual(store.preferences.appScenery(systemDark: true), .paper)
        store.setTheme(.light)
        XCTAssertEqual(store.preferences.appScenery(systemDark: true), .serene)
        store.setTheme(.dark)
        XCTAssertEqual(store.preferences.appScenery(systemDark: false), .original)
        let previous = store.preferences.updatedAt
        var writes = 0
        store.onPreferencesChanged = { _ in writes += 1 }
        store.setAppScene(.quiet, dark: true)
        XCTAssertEqual(store.preferences.updatedAt, previous)
        XCTAssertEqual(writes, 0)
        var synced = ReaderPreferences()
        synced.updatedAt = previous + 1
        synced.appTheme = .light
        store.adoptServer(synced)
        XCTAssertEqual(store.preferences.appScene, .quiet)
        XCTAssertEqual(store.preferences.appTheme, .light)
        XCTAssertTrue(ReaderPalette.resolvedApp(store.preferences, systemDark: true).isDark)
        XCTAssertTrue(ReaderPalette.resolved(store.preferences, systemDark: false).isDark)
    }

    @MainActor
    func testLocalReaderAppearancePreservesLegacyAndRespectsRemoteTheme() {
        let defaults = makeDefaults()
        let store = PreferencesStore(userDefaults: defaults)
        store.setReaderTheme(.paper)
        store.setSeparateReaderTheme(true)
        store.setArabicFont(.notoNaskhArabic)
        let timestamp = store.preferences.updatedAt
        var writes = 0
        store.onPreferencesChanged = { _ in writes += 1 }

        store.setReaderAppearance(.dark)
        XCTAssertEqual(store.preferences.localAppearance?.preset, .paper)
        XCTAssertEqual(store.preferences.arabicFont, .notoNaskhArabic)
        XCTAssertEqual(store.preferences.updatedAt, timestamp)
        XCTAssertEqual(writes, 0)
        XCTAssertEqual(PreferencesStore(userDefaults: defaults).preferences.localAppearance?.appearance, .dark)

        store.selectReaderPreset(.paper)
        XCTAssertEqual(store.preferences.arabicFont, .amiri)
        XCTAssertEqual(store.preferences.translationFont, .literata)
        XCTAssertEqual(writes, 1)

        store.selectReaderPreset(.classic)
        XCTAssertEqual(store.preferences.arabicFont, .scheherazadeNew)
        XCTAssertEqual(store.preferences.translationFont, .literata)
        XCTAssertEqual(writes, 2)
        store.setArabicFont(.amiri)
        XCTAssertEqual(store.preferences.localAppearance?.preset, .classic)
        store.setTranslationFont(.notoSans)
        let customized = store.preferences
        let writesBeforeReselection = writes
        store.selectReaderPreset(.classic)
        XCTAssertEqual(store.preferences, customized)
        XCTAssertEqual(writes, writesBeforeReselection)
        defaults.set(Data("{\"preset\":\"classic\",\"appearance\":\"dark\",\"projectedTheme\":\"system\"}".utf8), forKey: PreferencesStore.localAppearanceKey)
        let olderStyle = PreferencesStore(userDefaults: defaults)
        let beforeOldReselection = olderStyle.preferences
        olderStyle.selectReaderPreset(.classic)
        XCTAssertEqual(olderStyle.preferences, beforeOldReselection)
        store.setSeparateReaderTheme(false)
        store.selectReaderPreset(.classic)
        XCTAssertTrue(store.preferences.usesSeparateReaderTheme)
        XCTAssertEqual(store.preferences.arabicFont, .amiri)
        XCTAssertEqual(store.preferences.translationFont, .notoSans)
        store.selectReaderPreset(.paper)
        XCTAssertEqual(store.preferences.arabicFont, .amiri)
        XCTAssertEqual(store.preferences.translationFont, .literata)

        var incoming = store.preferences
        incoming.readerTheme = .system
        incoming.updatedAt += 60_000
        store.adoptServer(incoming)
        XCTAssertNil(store.preferences.localAppearance)
        XCTAssertNil(PreferencesStore(userDefaults: defaults).preferences.localAppearance)
    }

    private let suiteName = "test.preferences.migration"

    private func makeDefaults() -> UserDefaults {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        return UserDefaults(suiteName: suiteName)!
    }

    @MainActor
    func testTypeCustomizationWritesOneLayerAtATime() {
        let defaults = makeDefaults()
        let store = PreferencesStore(userDefaults: defaults)
        var changes = [ReaderPreferences]()
        store.onPreferencesChanged = { changes.append($0) }

        store.setArabicType(font: .amiri, size: 30)
        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(changes[0].arabicFont, .amiri)
        XCTAssertEqual(changes[0].arabicFontSize, 30)
        XCTAssertEqual(changes[0].translationFont, .system)
        XCTAssertEqual(changes[0].translationFontSize, 16)

        store.setTranslationType(font: .literata, size: 18)
        XCTAssertEqual(changes.count, 2)
        let reloaded = PreferencesStore(userDefaults: defaults).preferences
        XCTAssertEqual(reloaded.translationFont, .literata)
        XCTAssertEqual(reloaded.translationFontSize, 18)
        XCTAssertEqual(reloaded.arabicFont, .amiri)
        XCTAssertEqual(reloaded.arabicFontSize, 30)
    }

    @MainActor
    func testLocalTypographySurvivesServerAdoptionAndOlderPayload() throws {
        let defaults = makeDefaults()
        let store = PreferencesStore(userDefaults: defaults)
        var emissions = 0
        store.onPreferencesChanged = { _ in emissions += 1 }
        let originalTimestamp = store.preferences.updatedAt
        let defaultSize = ReaderPreferences.defaultArabicFontSize
        store.setArabicType(
            font: .system, size: defaultSize, bold: true, spacing: 35, margin: 13, justified: true,
            wordSpacing: 24)
        store.setTranslationType(font: .system, size: 16, bold: true, spacing: -30, margin: 25, tracking: 8, wordSpacing: 24, justified: true)
        XCTAssertEqual(emissions, 0)
        XCTAssertEqual(store.preferences.updatedAt, originalTimestamp)
        XCTAssertEqual(store.preferences.localTypography.arabicSpacing, 40)
        XCTAssertEqual(store.preferences.localTypography.arabicMargin, 12)
        XCTAssertTrue(store.preferences.localTypography.arabicJustified)
        XCTAssertEqual(store.preferences.localTypography.arabicWordSpacing, 24)
        XCTAssertEqual(store.preferences.localTypography.translationSpacing, -20)
        XCTAssertEqual(store.preferences.localTypography.translationWordSpacing, 24)
        XCTAssertTrue(store.preferences.localTypography.translationJustified)
        store.setArabicType(font: .system, size: defaultSize, justified: false)
        XCTAssertTrue(store.preferences.localTypography.translationJustified)
        store.setArabicType(font: .system, size: defaultSize, justified: true)
        XCTAssertEqual(store.preferences.localTypography.translationTracking, 8)
        XCTAssertEqual(store.preferences.localTypography.translationMargin, 24)

        var server = ReaderPreferences()
        server.translationLocale = "ru"
        server.updatedAt = Date().timeIntervalSince1970 * 1000 + 60_000
        store.adoptServer(server)
        XCTAssertEqual(store.preferences.translationLocale, "ru")
        XCTAssertTrue(store.preferences.localTypography.arabicBold)
        XCTAssertTrue(store.preferences.localTypography.translationBold)
        XCTAssertEqual(store.preferences.localTypography.arabicSpacing, 40)
        XCTAssertEqual(store.preferences.localTypography.arabicMargin, 12)
        XCTAssertEqual(store.preferences.localTypography.translationSpacing, -20)
        XCTAssertEqual(store.preferences.localTypography.translationWordSpacing, 24)
        XCTAssertEqual(store.preferences.localTypography.translationTracking, 8)
        XCTAssertEqual(store.preferences.localTypography.translationMargin, 24)
        XCTAssertEqual(emissions, 0)

        let wire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(store.preferences)) as? [String: Any])
        XCTAssertNil(wire["localTypography"])
        defaults.set(String(data: try JSONEncoder().encode(server), encoding: .utf8), forKey: PreferencesStore.storeKey)
        defaults.set(Data("{\"arabicBold\":true,\"arabicSpacing\":40,\"translationBold\":true,\"translationSpacing\":-20}".utf8), forKey: PreferencesStore.localTypographyKey)
        let reopened = PreferencesStore(userDefaults: defaults)
        XCTAssertEqual(reopened.preferences.localTypography, store.preferences.localTypography)
    }

    @MainActor
    func testOlderLocalTypographyKeepsExistingValues() {
        let defaults = makeDefaults()
        defaults.set(Data("{\"arabicBold\":true,\"arabicSpacing\":20,\"translationBold\":true,\"translationSpacing\":-10}".utf8), forKey: PreferencesStore.localTypographyKey)
        let typography = PreferencesStore(userDefaults: defaults).preferences.localTypography
        XCTAssertTrue(typography.arabicBold)
        XCTAssertEqual(typography.arabicSpacing, 20)
        XCTAssertTrue(typography.translationBold)
        XCTAssertEqual(typography.translationSpacing, -10)
        XCTAssertEqual(typography.translationMargin, 0)
        XCTAssertEqual(typography.arabicMargin, 0)
    }

    func testWithoutLegacyStateSeedsEnglishDefaults() {
        let result = PreferencesStore.migrate(storedJSON: nil, legacyLanguage: nil)
        XCTAssertFalse(result.seededFromLegacy)
        XCTAssertEqual(result.preferences.uiLocale, "en")
        XCTAssertEqual(result.preferences.translationLocale, "en")
    }

    func testLegacyTranslationSettingMigratesToBothLocalesOnce() {
        let result = PreferencesStore.migrate(storedJSON: nil, legacyLanguage: "ur")
        XCTAssertTrue(result.seededFromLegacy)
        XCTAssertEqual(result.preferences.uiLocale, "ur")
        XCTAssertEqual(result.preferences.translationLocale, "ur")
    }

    func testLegacyArabicFontSizeMigratesAndClamps() {
        let result = PreferencesStore.migrate(
            storedJSON: nil,
            legacyLanguage: "en",
            legacyArabicFontSize: 33
        )
        XCTAssertEqual(result.preferences.arabicFontSize, 33)
        let clamped = PreferencesStore.migrate(
            storedJSON: nil,
            legacyLanguage: "en",
            legacyArabicFontSize: 90
        )
        XCTAssertEqual(clamped.preferences.arabicFontSize, 40)
    }

    func testStoredV1PayloadWinsAndLegacyValueDoesNotResetExplicitChoice() throws {
        var explicit = ReaderPreferences()
        explicit.uiLocale = "en"
        explicit.translationLocale = "ar"
        explicit.appTheme = .paper
        explicit.readerTheme = .paper
        explicit.updatedAt = 500
        let stored = String(data: try JSONEncoder().encode(explicit), encoding: .utf8)

        let result = PreferencesStore.migrate(
            storedJSON: stored,
            legacyLanguage: "ur"
        )
        XCTAssertFalse(result.seededFromLegacy)
        XCTAssertEqual(result.preferences.translationLocale, "ar")
        XCTAssertEqual(result.preferences.theme, .paper)
        XCTAssertEqual(result.preferences.updatedAt, 500)
    }

    func testCorruptStoredPayloadFallsBackToLegacySeed() {
        let result = PreferencesStore.migrate(
            storedJSON: "{not json",
            legacyLanguage: "ar"
        )
        XCTAssertTrue(result.seededFromLegacy)
        XCTAssertEqual(result.preferences.uiLocale, "ar")
        XCTAssertEqual(result.preferences.translationLocale, "ar")
    }

    @MainActor
    func testStorePersistsChangesAndWritesLegacyKeyForBackend() {
        let defaults = makeDefaults()
        defaults.set("ur", forKey: PreferencesStore.legacyLanguageKey)
        let store = PreferencesStore(userDefaults: defaults)

        XCTAssertEqual(store.preferences.uiLocale, "ur")
        XCTAssertEqual(store.preferences.translationLocale, "ur")

        store.setTranslationLocale("ar")
        XCTAssertEqual(store.preferences.translationLocale, "ar")
        XCTAssertEqual(store.preferences.uiLocale, "ur")
        XCTAssertEqual(
            defaults.string(forKey: PreferencesStore.legacyLanguageKey),
            "ar"
        )
        let stored = defaults.string(forKey: PreferencesStore.storeKey) ?? ""
        XCTAssertTrue(stored.contains("\"ar\""))

        // Reloading the store must not reset the explicit choice.
        let reloaded = PreferencesStore(userDefaults: defaults)
        XCTAssertEqual(reloaded.preferences.translationLocale, "ar")
    }

    @MainActor
    func testStoreRejectsAllHiddenVisibilityAndEmitsChanges() {
        let defaults = makeDefaults()
        var emitted: ReaderPreferences?
        let store = PreferencesStore(userDefaults: defaults)
        store.onPreferencesChanged = { emitted = $0 }

        XCTAssertTrue(store.setVisibility(arabic: false, translation: true))
        XCTAssertFalse(store.preferences.arabicVisible)
        XCTAssertNotNil(emitted)

        // The last visible layer cannot be hidden.
        XCTAssertFalse(store.setVisibility(arabic: false, translation: false))
        XCTAssertFalse(store.preferences.arabicVisible)
        XCTAssertTrue(store.preferences.translationVisible)
        XCTAssertTrue(store.setVisibility(arabic: true, translation: true))
    }

    @MainActor
    func testReadingChoicesAreIndependentOfInterfaceLanguageAfterRelaunch() {
        let defaults = makeDefaults()
        let store = PreferencesStore(userDefaults: defaults)
        store.setUILocale("en")
        store.setTranslationLocale("ru")
        for mode in [ReadingTextMode.arabic, .translation, .both] {
            store.setReadingTextMode(mode)
            let restored = PreferencesStore(userDefaults: defaults).preferences
            XCTAssertEqual(restored.uiLocale, "en")
            XCTAssertEqual(restored.translationLocale, "ru")
            XCTAssertEqual(restored.readingTextMode, mode)
            XCTAssertEqual(restored.arabicVisible, mode != .translation)
            XCTAssertEqual(restored.translationVisible, mode != .arabic)
            XCTAssertNil(restored.automaticTranslationChoice)
        }
        store.setUILocale("ar")
        let relaunched = PreferencesStore(userDefaults: defaults).preferences
        XCTAssertEqual(relaunched.uiLocale, "ar")
        XCTAssertEqual(relaunched.translationLocale, "ru")
        XCTAssertEqual(relaunched.readingTextMode, .both)
        XCTAssertEqual(defaults.string(forKey: PreferencesStore.legacyLanguageKey), "ru")
    }

    @MainActor
    func testAdoptServerAppliesNewerServerStateWithoutEmitting() {
        let defaults = makeDefaults()
        var emitCount = 0
        let store = PreferencesStore(userDefaults: defaults)
        store.onPreferencesChanged = { _ in emitCount += 1 }

        var server = ReaderPreferences()
        server.translationLocale = "ar"
        server.appTheme = .paper
        server.readerTheme = .paper
        server.updatedAt = Date().timeIntervalSince1970 * 1000 + 60_000

        store.adoptServer(server)
        XCTAssertEqual(store.preferences.translationLocale, "ar")
        XCTAssertEqual(store.preferences.theme, .paper)
        XCTAssertEqual(emitCount, 0)

        // An older server row never overrides a newer local choice.
        var older = ReaderPreferences()
        older.updatedAt = 1
        store.setTranslationLocale("ur")
        store.adoptServer(older)
        XCTAssertEqual(store.preferences.translationLocale, "ur")
    }

    @MainActor
    func testOldServerAdoptionPreservesLocalTranslationFont() {
        let defaults = makeDefaults()
        let store = PreferencesStore(userDefaults: defaults)
        store.setTranslationFont(.literata)
        var server = ReaderPreferences()
        server.translationLocale = "ru"
        server.updatedAt = Date().timeIntervalSince1970 * 1000 + 60_000
        store.adoptServer(server, preserveTranslationFont: true)
        XCTAssertEqual(store.preferences.translationFont, .literata)
        XCTAssertEqual(store.preferences.translationLocale, "ru")
        let reloaded = PreferencesStore(userDefaults: defaults)
        XCTAssertEqual(reloaded.preferences.translationFont, .literata)
        server.translationFont = .notoSans
        server.updatedAt += 1
        store.adoptServer(server)
        XCTAssertEqual(store.preferences.translationFont, .notoSans)
    }
}
