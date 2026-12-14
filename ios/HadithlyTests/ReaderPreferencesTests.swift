import XCTest
import UIKit
@testable import Hadithly

final class ReaderPreferencesTests: XCTestCase {
    @MainActor
    func testAutomaticTranslationFollowsVerifiedSubjectAndNeverSyncs() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "reader.automaticTranslation.v1")
        let store = PreferencesStore(userDefaults: defaults)
        let a = AutomaticTranslationAudience.account(.init(id: "first", subject: "A"))
        let b = AutomaticTranslationAudience.account(.init(id: "second", subject: "B"))
        var audience: AutomaticTranslationAudience?
        store.translationAudience = { audience }
        store.onPreferencesChanged = { _ in XCTFail("Device choice must not schedule preference sync") }
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
        audience = .guest
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
        XCTAssertTrue(try XCTUnwrap(store.translationDisclosure()).enabled)
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
        store.setAutomaticTranslation(true, for: .guest)
        audience = a
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
        store.setAutomaticTranslation(true, for: a)
        audience = nil
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
        store.setAutomaticTranslation(false, for: a)
        audience = b
        store.setAutomaticTranslation(true, for: a)
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
        store.setAutomaticTranslation(false, for: b)
        audience = .account(.init(id: "third", subject: "A"))
        store.setAutomaticTranslation(false, for: a)
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
        let relaunched = PreferencesStore(userDefaults: defaults)
        relaunched.translationAudience = { audience }
        XCTAssertEqual(relaunched.readerSnapshot.automaticTranslationChoice, true)
        var server = ReaderPreferences()
        server.updatedAt = store.preferences.updatedAt + 1
        server.automaticTranslationChoice = false
        relaunched.adoptServer(server)
        XCTAssertEqual(relaunched.readerSnapshot.automaticTranslationChoice, true)
        XCTAssertNil(relaunched.preferences.automaticTranslationChoice)
        let payload = try JSONEncoder().encode(relaunched.readerSnapshot)
        XCTAssertNil(try JSONDecoder().decode(ReaderPreferences.self, from: payload).automaticTranslationChoice)
        relaunched.clearAutomaticTranslation(subject: "A")
        XCTAssertNil(relaunched.readerSnapshot.automaticTranslationChoice)
        audience = b
        XCTAssertEqual(relaunched.readerSnapshot.automaticTranslationChoice, false)
        audience = .guest
        XCTAssertEqual(relaunched.readerSnapshot.automaticTranslationChoice, true)
    }

    @MainActor
    func testOnboardingBindsOnlyTheDisclosedChoiceToTheConfirmedSession() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(userDefaults: defaults)
        let account = AutomaticTranslationAudience.account(.init(id: "first", subject: "A"))
        var audience = AutomaticTranslationAudience.guest
        store.translationAudience = { audience }
        var draft = try XCTUnwrap(store.translationDisclosure())
        XCTAssertTrue(draft.enabled)
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
        store.acceptTranslationDisclosure(draft, for: account)
        audience = account
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
        draft.enabled = false
        store.acceptTranslationDisclosure(draft, for: account)
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, false)
        draft.enabled = true
        store.acceptTranslationDisclosure(draft, for: account)
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, false)
        let other = AutomaticTranslationAudience.account(.init(id: "second", subject: "B"))
        audience = other
        store.acceptTranslationDisclosure(draft, for: other)
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
        let newChoice = try XCTUnwrap(store.translationDisclosure())
        XCTAssertTrue(newChoice.enabled)
        store.acceptTranslationDisclosure(newChoice, for: other)
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
        audience = .guest
        store.acceptTranslationDisclosure(draft, for: .guest)
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
    }

    func testTranslationFontsAreRegisteredAndUnknownIdentifiersFallBack() throws {
        XCTAssertNotNil(UIFont(name: "Literata-Regular", size: 16))
        XCTAssertNotNil(UIFont(name: "NotoSans-Regular", size: 16))
        XCTAssertEqual(TranslationFont(decoding: "future-font"), .system)
        for font in [TranslationFont.systemSerif, .monospace] {
            var preferences = ReaderPreferences()
            preferences.translationFont = font
            let encoded = try JSONEncoder().encode(preferences)
            XCTAssertEqual(try JSONDecoder().decode(ReaderPreferences.self, from: encoded).translationFont, font)
            XCTAssertTrue(font.isDeviceOnly)
        }
    }

    func testMonospaceUsesAJoiningFaceForArabicScript() {
        XCTAssertEqual(TranslationFont.monospace.shapingFont(for: "اصل متن پڑھیں"), .system)
        XCTAssertEqual(TranslationFont.monospace.shapingFont(for: "Read the original text"), .monospace)
        XCTAssertEqual(TranslationFont.systemSerif.shapingFont(for: "اقرأ النص"), .systemSerif)
    }

    func testDefaultsMatchTheContract() {
        let preferences = ReaderPreferences()
        XCTAssertEqual(preferences.uiLocale, "en")
        XCTAssertEqual(preferences.translationLocale, "en")
        XCTAssertEqual(preferences.readingDirection, .auto)
        XCTAssertEqual(preferences.theme, .system)
        XCTAssertEqual(preferences.arabicFont, .system)
        XCTAssertEqual(preferences.arabicFontSize, 26)
        XCTAssertTrue(preferences.arabicVisible)
        XCTAssertTrue(preferences.translationVisible)
        XCTAssertEqual(preferences.schemaVersion, 2)
    }

    func testValidatedRejectsTheAllHiddenVisibilityState() throws {
        var preferences = ReaderPreferences()
        preferences.arabicVisible = false
        preferences.translationVisible = false
        XCTAssertThrowsError(try ReaderPreferencesValidator.validated(preferences)) { error in
            XCTAssertEqual(
                error as? ReaderPreferencesValidationError,
                .allHiddenVisibility
            )
        }
        // Either single layer alone remains valid.
        preferences.arabicVisible = true
        XCTAssertNoThrow(try ReaderPreferencesValidator.validated(preferences))
        preferences.arabicVisible = false
        preferences.translationVisible = true
        XCTAssertNoThrow(try ReaderPreferencesValidator.validated(preferences))
    }

    func testValidatedClampsTheArabicFontSize() throws {
        var low = ReaderPreferences()
        low.arabicFontSize = 5
        XCTAssertEqual(try ReaderPreferencesValidator.validated(low).arabicFontSize, 18)
        var high = ReaderPreferences()
        high.arabicFontSize = 90
        XCTAssertEqual(try ReaderPreferencesValidator.validated(high).arabicFontSize, 40)
    }

    func testValidatedCanonicalizesLocalesAndRejectsMalformedOnes() throws {
        var preferences = ReaderPreferences()
        preferences.uiLocale = "UR_PK"
        preferences.translationLocale = "es-419"
        let validated = try ReaderPreferencesValidator.validated(preferences)
        XCTAssertEqual(validated.uiLocale, "ur-PK")
        XCTAssertEqual(validated.translationLocale, "es-419")

        preferences.translationLocale = "???"
        XCTAssertThrowsError(try ReaderPreferencesValidator.validated(preferences)) { error in
            XCTAssertEqual(
                error as? ReaderPreferencesValidationError,
                .invalidLocale("???")
            )
        }
    }

    func testCodableRoundTripPreservesEveryField() throws {
        var preferences = ReaderPreferences()
        preferences.uiLocale = "ur-PK"
        preferences.translationLocale = "ar"
        preferences.readingDirection = .rtl
        preferences.appTheme = .paper
        preferences.readerTheme = .paper
        preferences.arabicFont = .amiri
        preferences.arabicFontSize = 32
        preferences.arabicVisible = false
        preferences.translationVisible = true
        preferences.updatedAt = 1_234

        let data = try JSONEncoder().encode(preferences)
        let decoded = try JSONDecoder().decode(ReaderPreferences.self, from: data)
        XCTAssertEqual(decoded, preferences)
    }

    func testDecodingUnknownFontIdAndMissingFieldsFallsBackSafely() throws {
        // A newer build wrote a font id this build does not know.
        let json = """
        {
          "schemaVersion": 1,
          "uiLocale": "en",
          "translationLocale": "en",
          "readingDirection": "auto",
          "theme": "dark",
          "arabicFont": "some-future-naskh",
          "arabicFontSize": 30,
          "arabicVisible": true,
          "translationVisible": true,
          "updatedAt": 99
        }
        """
        let decoded = try JSONDecoder().decode(ReaderPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.arabicFont, .system)
        XCTAssertEqual(decoded.theme, .dark)
        XCTAssertEqual(decoded.updatedAt, 99)

        // A partial payload (older writer) decodes to full defaults.
        let partial = try JSONDecoder().decode(
            ReaderPreferences.self,
            from: Data(#"{"schemaVersion": 1}"#.utf8)
        )
        XCTAssertEqual(partial, ReaderPreferences())
    }

    func testDirectionMetadataMatrix() {
        var preferences = ReaderPreferences()

        // Arabic-only reading auto-resolves RTL.
        preferences.arabicVisible = true
        preferences.translationVisible = false
        XCTAssertEqual(
            ReaderPreferencesValidator.directionMetadata(for: preferences),
            DirectionMetadata(pageDirection: .rtl, arabicBlocksRTL: true)
        )

        // Translation-only follows the translation script.
        preferences.arabicVisible = false
        preferences.translationVisible = true
        preferences.translationLocale = "ur"
        XCTAssertEqual(
            ReaderPreferencesValidator.directionMetadata(for: preferences).pageDirection,
            .rtl
        )
        preferences.translationLocale = "en"
        XCTAssertEqual(
            ReaderPreferencesValidator.directionMetadata(for: preferences).pageDirection,
            .ltr
        )

        // Mixed pages follow the translation language; Arabic blocks stay RTL.
        preferences.arabicVisible = true
        preferences.translationLocale = "en"
        XCTAssertEqual(
            ReaderPreferencesValidator.directionMetadata(for: preferences).pageDirection,
            .ltr
        )
        XCTAssertEqual(
            ReaderPreferencesValidator.directionMetadata(for: preferences).arabicBlocksRTL,
            true
        )
        preferences.translationLocale = "ar"
        XCTAssertEqual(
            ReaderPreferencesValidator.directionMetadata(for: preferences).pageDirection,
            .rtl
        )

        // Explicit direction overrides auto.
        preferences.translationLocale = "ar"
        preferences.readingDirection = .ltr
        XCTAssertEqual(
            ReaderPreferencesValidator.directionMetadata(for: preferences).pageDirection,
            .ltr
        )
        preferences.readingDirection = .rtl
        XCTAssertEqual(
            ReaderPreferencesValidator.directionMetadata(for: preferences).pageDirection,
            .rtl
        )
    }
}
