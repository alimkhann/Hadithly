import UIKit
import XCTest

@testable import Hadithly

final class ReaderPreferencesTests: XCTestCase {
    func testIconStudioDragCloseRequiresDownwardGestureFromTop() {
        XCTAssertTrue(
            IconStudioDragClose.shouldPop(beganAtTop: true, changing: false, delta: CGSize(width: 10, height: 130)))
        XCTAssertFalse(
            IconStudioDragClose.shouldPop(beganAtTop: false, changing: false, delta: CGSize(width: 10, height: 130)))
        XCTAssertFalse(
            IconStudioDragClose.shouldPop(beganAtTop: true, changing: true, delta: CGSize(width: 10, height: 130)))
        XCTAssertFalse(
            IconStudioDragClose.shouldPop(beganAtTop: true, changing: false, delta: CGSize(width: 130, height: 15)))
        XCTAssertFalse(
            IconStudioDragClose.shouldPop(beganAtTop: true, changing: false, delta: CGSize(width: 10, height: -130)))
    }

    func testIconStudioDragStartReservesNativeEdgeAndRejectsOffStageOrHorizontalMotion() {
        let bounds = CGRect(x: 0, y: 0, width: 390, height: 600)
        let center = CGPoint(x: 195, y: 130)
        XCTAssertTrue(
            IconStudioDragClose.acceptsStart(center, bounds: bounds, rtl: false, atTop: true, changing: false))
        XCTAssertFalse(
            IconStudioDragClose.acceptsStart(
                CGPoint(x: 10, y: 130), bounds: bounds, rtl: false, atTop: true, changing: false))
        XCTAssertFalse(
            IconStudioDragClose.acceptsStart(
                CGPoint(x: 380, y: 130), bounds: bounds, rtl: true, atTop: true, changing: false))
        XCTAssertFalse(
            IconStudioDragClose.acceptsStart(
                CGPoint(x: 195, y: 610), bounds: bounds, rtl: false, atTop: true, changing: false))
        XCTAssertFalse(
            IconStudioDragClose.acceptsStart(center, bounds: bounds, rtl: false, atTop: false, changing: false))
        XCTAssertFalse(
            IconStudioDragClose.acceptsStart(center, bounds: bounds, rtl: false, atTop: true, changing: true))
        XCTAssertTrue(IconStudioDragClose.acceptsDirection(CGSize(width: 15, height: 60)))
        XCTAssertFalse(IconStudioDragClose.acceptsDirection(CGSize(width: 60, height: 15)))
        XCTAssertFalse(IconStudioDragClose.acceptsDirection(CGSize(width: 0, height: -60)))
    }

    func testPassiveSceneSwipeReservesNativeBackEdgeAndRejectsVerticalScroll() throws {
        let scenes = ReaderPreset.allCases
        let middle = try XCTUnwrap(scenes.dropFirst().first)
        XCTAssertEqual(
            ScenicPreviewSwipe.next(
                middle, width: 390, startX: 195,
                delta: CGSize(width: -90, height: 8), rtl: false), scenes[2])
        XCTAssertEqual(
            ScenicPreviewSwipe.next(
                middle, width: 390, startX: 195,
                delta: CGSize(width: 90, height: 8), rtl: true), scenes[2])
        XCTAssertNil(
            ScenicPreviewSwipe.next(
                middle, width: 390, startX: 8,
                delta: CGSize(width: 90, height: 8), rtl: false))
        XCTAssertNil(
            ScenicPreviewSwipe.next(
                middle, width: 390, startX: 382,
                delta: CGSize(width: -90, height: 8), rtl: true))
        XCTAssertNil(
            ScenicPreviewSwipe.next(
                middle, width: 390, startX: 195,
                delta: CGSize(width: 50, height: 70), rtl: false))
        XCTAssertNil(
            ScenicPreviewSwipe.next(
                scenes[0], width: 390, startX: 195,
                delta: CGSize(width: 90, height: 8), rtl: false))
    }

    func testIconStudioOfferWaitsForCompletedPopAndIsConsumedOnce() throws {
        var navigation = IconStudioNavigationState()
        let owner = ReadingActivityScope.localAccount(.init(id: "session-a", subject: "account"))
        navigation.start(scope: owner, verifiedPlanExpiry: 1234)
        let route = try XCTUnwrap(navigation.route)
        XCTAssertEqual(route.verifiedPlanExpiry, 1234)
        navigation.queueOffer(for: route.id, scope: owner, canOffer: true)
        navigation.queueOffer(for: route.id, scope: owner, canOffer: true)
        XCTAssertFalse(navigation.finishPop(visible: false, scope: owner, canOffer: true))
        navigation.markPopped(route.id)
        XCTAssertFalse(navigation.finishPop(visible: true, scope: owner, canOffer: true))
        XCTAssertTrue(navigation.finishPop(visible: false, scope: owner, canOffer: true))
        XCTAssertFalse(navigation.finishPop(visible: false, scope: owner, canOffer: true))
    }

    func testIconStudioOfferCannotSurviveAnotherRouteOrAccountSession() throws {
        var navigation = IconStudioNavigationState()
        let owner = ReadingActivityScope.localAccount(.init(id: "session-a", subject: "account"))
        let next = ReadingActivityScope.localAccount(.init(id: "session-b", subject: "account"))
        navigation.start(scope: owner, verifiedPlanExpiry: 1234)
        let old = try XCTUnwrap(navigation.route)
        navigation.queueOffer(for: old.id, scope: owner, canOffer: true)
        navigation.start(scope: owner, verifiedPlanExpiry: 5678)
        let replacement = try XCTUnwrap(navigation.route)
        navigation.markPopped(old.id)
        XCTAssertFalse(navigation.finishPop(visible: false, scope: owner, canOffer: true))
        navigation.queueOffer(for: replacement.id, scope: owner, canOffer: true)
        navigation.markPopped(replacement.id)
        XCTAssertFalse(navigation.finishPop(visible: false, scope: next, canOffer: true))
        XCTAssertNil(navigation.route)
    }

    func testReaderAppearanceSampleRequiresExactFirstHadithAndLocaleProvenance() throws {
        let source =
            #"{"canonicalId":"fawaz-fc6ca3ef2fb5a723054895cc3fad084a6ab4cffff26cf392963648c6c4ae088b","collectionSlug":"fawaz-ara-bukhari","hadithNumber":1,"arabic":"synthetic fixture","source":{"publisher":"Fawaz Hadith API","edition":"pin","url":"https://example.invalid/source","licenseScope":"owner-local"},"translations":{"en":{"text":"synthetic source","kind":"source","publisher":"Exact publisher","url":"https://example.invalid/translation"},"kk":{"text":"synthetic AI","kind":"ai"},"ru":{"text":"unattributed","kind":"source"}}}"#
        let sample = try XCTUnwrap(ReaderAppearanceSample.decode(Data(source.utf8)))
        XCTAssertEqual(sample.translation(locale: "en")?.credit, "Exact publisher")
        XCTAssertEqual(sample.translation(locale: "kk")?.credit, "Hadithly AI")
        XCTAssertNil(sample.translation(locale: "ru"))
        XCTAssertNil(sample.translation(locale: "en-US"))
        let literal = ReaderAppearanceSample.Translation(
            text: "one\\ntwo", kind: .source,
            publisher: "Fawaz Hadith API", url: "https://example.invalid/source")
        XCTAssertEqual(literal.displayText(locale: "ru"), "one\ntwo")
        XCTAssertEqual(literal.displayText(locale: "en"), literal.text)
        XCTAssertEqual(literal.text, "one\\ntwo")
        XCTAssertNil(
            ReaderAppearanceSample.decode(
                Data(source.replacingOccurrences(of: "\"hadithNumber\":1", with: "\"hadithNumber\":2").utf8)))
    }

    func testOwnerWidgetSampleRequiresPrivateBuildCapabilityNotAClerkAccount() {
        XCTAssertTrue(
            WidgetGalleryResumeExample.permitsOwnerSample(functionalPreview: true, ownerLocalCapability: true))
        XCTAssertFalse(
            WidgetGalleryResumeExample.permitsOwnerSample(functionalPreview: false, ownerLocalCapability: true))
        XCTAssertFalse(
            WidgetGalleryResumeExample.permitsOwnerSample(functionalPreview: true, ownerLocalCapability: false))
        XCTAssertFalse(LayeredContentClient.hasConfiguredOwnerLocalCapability(for: nil))
        XCTAssertFalse(
            LayeredContentClient.hasConfiguredOwnerLocalCapability(for: URL(string: "https://example.invalid")))
        XCTAssertFalse(
            LayeredContentClient.hasConfiguredOwnerLocalCapability(for: URL(string: "http://127.0.0.1:3210")))
    }

    func testWidgetOwnerSampleUsesExactSourceOrVisibleArabicAndNeverRelease() throws {
        let source =
            #"{"canonicalId":"fawaz-fc6ca3ef2fb5a723054895cc3fad084a6ab4cffff26cf392963648c6c4ae088b","collectionSlug":"fawaz-ara-bukhari","hadithNumber":1,"arabic":"synthetic Arabic","source":{"publisher":"Fawaz Hadith API","edition":"pin","url":"https://example.invalid/source","licenseScope":"Fawaz Hadith API: classical Arabic source · owner-local acceptance only"},"translations":{"en":{"text":"synthetic source","kind":"source","publisher":"Exact publisher","url":"https://example.invalid/translation"},"kk":{"text":"synthetic AI","kind":"ai"}}}"#
        let sample = try XCTUnwrap(ReaderAppearanceSample.decode(Data(source.utf8)))
        let now = Date(timeIntervalSince1970: 1000)
        let english = DailyWidgetProjection(
            locale: "en", timezone: "GMT", arabicVisible: true, translationVisible: true)
        let preview = try XCTUnwrap(
            WidgetGalleryResumeExample.ownerSample(sample, resume: nil, projection: english, allowed: true, now: now))
        XCTAssertEqual(preview.excerpt?.text, "synthetic source")
        XCTAssertNil(preview.progressFraction)
        XCTAssertNil(preview.excerpt?.authenticityMark)
        XCTAssertNil(
            WidgetGalleryResumeExample.ownerSample(sample, resume: nil, projection: english, allowed: false, now: now))
        let onlyTranslation = DailyWidgetProjection(
            locale: "kk", timezone: "GMT", arabicVisible: false, translationVisible: true)
        XCTAssertNil(
            WidgetGalleryResumeExample.ownerSample(
                sample, resume: nil, projection: onlyTranslation, allowed: true, now: now))
        let both = DailyWidgetProjection(locale: "kk", timezone: "GMT", arabicVisible: true, translationVisible: true)
        XCTAssertEqual(
            WidgetGalleryResumeExample.ownerSample(sample, resume: nil, projection: both, allowed: true, now: now)?
                .excerpt?.language, "ar")
    }

    func testOnlyDefaultAppIconCanBeAppliedWithoutVerifiedPlus() {
        for preset in ReaderPreset.allCases {
            XCTAssertEqual(preset.canApplyIcon(verifiedPlus: false), preset == .original)
            XCTAssertTrue(preset.canApplyIcon(verifiedPlus: true))
        }
    }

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
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
        XCTAssertTrue(try XCTUnwrap(store.translationDisclosure()).enabled)
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
        store.setAutomaticTranslation(true, for: .guest)
        audience = a
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
        store.setAutomaticTranslation(true, for: a)
        audience = nil
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
        store.setAutomaticTranslation(false, for: a)
        audience = b
        store.setAutomaticTranslation(true, for: a)
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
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
        XCTAssertEqual(relaunched.readerSnapshot.automaticTranslationChoice, true)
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
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
        store.acceptTranslationDisclosure(draft, for: account)
        audience = account
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
        draft.enabled = false
        store.acceptTranslationDisclosure(draft, for: account)
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, false)
        draft.enabled = true
        store.acceptTranslationDisclosure(draft, for: account)
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, false)
        let other = AutomaticTranslationAudience.account(.init(id: "second", subject: "B"))
        audience = other
        store.acceptTranslationDisclosure(draft, for: other)
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
        var newChoice = try XCTUnwrap(store.translationDisclosure())
        XCTAssertTrue(newChoice.enabled)
        newChoice.enabled = true
        store.acceptTranslationDisclosure(newChoice, for: other)
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
        audience = .guest
        store.acceptTranslationDisclosure(draft, for: .guest)
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
    }

    @MainActor
    func testReaderDefaultsOnRespectExplicitLocalOptOutAcrossRelaunch() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(userDefaults: defaults)
        XCTAssertTrue(store.preferences.showsPublisherExplanation)
        XCTAssertNil(store.readerSnapshot.automaticTranslationChoice)
        store.translationAudience = { .guest }
        XCTAssertEqual(store.readerSnapshot.automaticTranslationChoice, true)
        store.setShowsPublisherExplanation(false)
        store.setAutomaticTranslation(false, for: .guest)
        let relaunched = PreferencesStore(userDefaults: defaults)
        relaunched.translationAudience = { .guest }
        XCTAssertFalse(relaunched.preferences.showsPublisherExplanation)
        XCTAssertEqual(relaunched.readerSnapshot.automaticTranslationChoice, false)
        relaunched.translationAudience = { .account(.init(id: "verified", subject: "other")) }
        XCTAssertEqual(relaunched.readerSnapshot.automaticTranslationChoice, true)
        relaunched.translationAudience = { .guest }
        XCTAssertEqual(relaunched.readerSnapshot.automaticTranslationChoice, false)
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
        XCTAssertEqual(preferences.arabicFontSize, 24)
        XCTAssertTrue(preferences.arabicVisible)
        XCTAssertTrue(preferences.translationVisible)
        XCTAssertEqual(preferences.schemaVersion, 2)
    }

    func testArabicTypeRefreshPreservesExplicitSizesAndCompactLeading() throws {
        let stored = try JSONDecoder().decode(
            ReaderPreferences.self, from: Data(#"{"arabicFontSize":26}"#.utf8))
        XCTAssertEqual(stored.arabicFontSize, 26)
        XCTAssertEqual(Theme.readerArabicLineSpacing(24), 9.6, accuracy: 0.01)
        XCTAssertEqual(Theme.readerArabicLineSpacing(24, spacing: 20), 11.52, accuracy: 0.01)
        XCTAssertTrue(stored.layoutProjection.contains("readerArabicStyle=2"))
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
