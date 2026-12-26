import XCTest
@testable import Hadithly

@MainActor
final class FirstLaunchPreferencesTests: XCTestCase {
    func testLanguageDialCommitsOnlyTheSettledHighlightedIdentity() throws {
        var release = LanguageDialRelease()
        XCTAssertFalse(release.settle(), "A programmatic snap or tap is not scroll selection")
        release.track()
        XCTAssertTrue(release.acceptsTap)
        release.interact()
        XCTAssertFalse(release.acceptsTap)
        XCTAssertTrue(release.settle())
        let first = try XCTUnwrap(release.pending)
        release.centerChangedWhileSettling()
        XCTAssertFalse(release.canCommit(first))
        let stable = try XCTUnwrap(release.pending)
        XCTAssertTrue(release.canCommit(stable))
        let available: Set<String> = ["ru", "kk", "en"]
        XCTAssertEqual(LanguageDialRelease.code(for: "3:kk", looping: true, available: available, cycles: 5), "kk")
        for invalid in ["2:xx", "5:kk", "01:en", "1:en:ru", "kk"] {
            XCTAssertNil(LanguageDialRelease.code(for: invalid, looping: true, available: available, cycles: 5))
        }
        release.track()
        XCTAssertFalse(release.canCommit(stable), "A new finger-down cancels any previous pending release")
        XCTAssertTrue(release.acceptsTap)
        release.interact()
        XCTAssertTrue(release.settle())
        release.cancel()
        XCTAssertNil(release.pending, "Search or leaving the dial must cancel pending selection")
    }

    func testLanguageDialFadeTracksSearchAndKeepsStopsOrdered() {
        for height: CGFloat in [240, 480, 700] {
            let fade = LanguageDialFade(height: height, searchHeight: 44, rowHeight: 58)
            let stops = fade.stops
            XCTAssertEqual(stops.first?.opacity, 0)
            XCTAssertEqual(stops[1].location, 44 / height, accuracy: 0.001)
            XCTAssertEqual(stops.last?.opacity, 0)
            XCTAssertTrue(zip(stops, stops.dropFirst()).allSatisfy { pair in pair.0.location <= pair.1.location })
            XCTAssertEqual(fade.requestStops.map(\.location), stops.prefix(6).map(\.location) + [1])
            XCTAssertEqual(fade.requestStops.last?.opacity, 1)
        }
    }

    func testEveryOfferedLanguageCanBeDetectedBeforeWelcome() {
        let cases = [
            ("en-US", "en"), ("ar-SA", "ar"), ("ru-RU", "ru"), ("kk-KZ", "kk"), ("ky-KG", "ky"), ("uz-Latn-UZ", "uz"),
            ("tr-TR", "tr"), ("id-ID", "id"), ("ur-PK", "ur"), ("fr-FR", "fr"), ("es-MX", "es-419"), ("pt-PT", "pt-BR"),
            ("sw-KE", "sw"), ("hi-IN", "hi"), ("bn-BD", "bn"),
        ]
        for (device, expected) in cases {
            XCTAssertEqual(PreferencesStore.suggestedLanguage([device]), expected, device)
        }
        XCTAssertEqual(PreferencesStore.suggestedLanguage(["de-DE", "fr-CA", "en-US"]), "fr")
    }

    func testFreshStoreFollowsSystemAndPreservesLaterChoice() {
        let suite = "first-launch-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = PreferencesStore(userDefaults: defaults, preferredLanguages: ["ru-RU"])
        XCTAssertEqual(first.preferences.appTheme, .system)
        XCTAssertEqual(first.preferences.uiLocale, "ru")
        XCTAssertEqual(first.preferences.translationLocale, "ru")
        first.setTheme(.paper)
        first.setUILocale("kk")
        let reopened = PreferencesStore(userDefaults: defaults, preferredLanguages: ["fr-FR"])
        XCTAssertEqual(reopened.preferences.appTheme, .paper)
        XCTAssertEqual(reopened.preferences.uiLocale, "kk")
    }
}

@MainActor
final class WordmarkLaunchPolicyTests: XCTestCase {
    func testOnlyFreshWelcomeGetsFullColdLaunchSequence() {
        XCTAssertTrue(WordmarkLaunchPolicy.isFirstWelcome(completed: false, step: 0, visited: 0))
        XCTAssertFalse(WordmarkLaunchPolicy.isFirstWelcome(completed: false, step: 0, visited: 1))
        XCTAssertFalse(WordmarkLaunchPolicy.isFirstWelcome(completed: false, step: 1, visited: 0))
        XCTAssertFalse(WordmarkLaunchPolicy.isFirstWelcome(completed: true, step: 0, visited: 0))

        XCTAssertEqual(
            WordmarkLaunchPolicy.mode(
                enabled: true, coldProcess: true,
                explicitReplay: false, firstWelcome: true, accessibility: false), .firstWelcome)
        XCTAssertEqual(
            WordmarkLaunchPolicy.mode(
                enabled: true, coldProcess: true,
                explicitReplay: false, firstWelcome: false, accessibility: false), .responsive)
    }

    func testForegroundAndViewRecreationDoNotReplayUnlessExplicit() {
        XCTAssertEqual(
            WordmarkLaunchPolicy.mode(
                enabled: true, coldProcess: false,
                explicitReplay: false, firstWelcome: true, accessibility: false), .none)
        XCTAssertEqual(
            WordmarkLaunchPolicy.mode(
                enabled: true, coldProcess: false,
                explicitReplay: true, firstWelcome: false, accessibility: false), .firstWelcome)
        XCTAssertEqual(
            WordmarkLaunchPolicy.mode(
                enabled: false, coldProcess: true,
                explicitReplay: false, firstWelcome: true, accessibility: false), .none)
    }

    func testAccessibleAndOrdinaryColdLaunchNeverWaitForCinematic() {
        XCTAssertEqual(
            WordmarkLaunchPolicy.mode(
                enabled: true, coldProcess: true,
                explicitReplay: false, firstWelcome: true, accessibility: true), .responsive)
        XCTAssertTrue(
            WordmarkLaunchPolicy.mayExit(
                .responsive, elapsed: 0,
                layoutReady: true, waitsForCinematic: true, cinematicReady: false))
        XCTAssertFalse(
            WordmarkLaunchPolicy.mayExit(
                .responsive, elapsed: 0.2,
                layoutReady: false, waitsForCinematic: true, cinematicReady: false))
        XCTAssertTrue(
            WordmarkLaunchPolicy.mayExit(
                .responsive,
                elapsed: WordmarkLaunchPolicy.responsiveLimit,
                layoutReady: false, waitsForCinematic: true, cinematicReady: false))
    }

    func testWelcomeHoldsItsExistingSequenceWithBoundedSceneWarmup() {
        XCTAssertFalse(
            WordmarkLaunchPolicy.mayExit(
                .firstWelcome, elapsed: 1,
                layoutReady: true, waitsForCinematic: true, cinematicReady: true))
        XCTAssertFalse(
            WordmarkLaunchPolicy.mayExit(
                .firstWelcome,
                elapsed: WordmarkLaunchPolicy.welcomeHold,
                layoutReady: true, waitsForCinematic: true, cinematicReady: false))
        XCTAssertTrue(
            WordmarkLaunchPolicy.mayExit(
                .firstWelcome,
                elapsed: WordmarkLaunchPolicy.welcomeHold,
                layoutReady: true, waitsForCinematic: true, cinematicReady: true))
        XCTAssertTrue(
            WordmarkLaunchPolicy.mayExit(
                .firstWelcome,
                elapsed: WordmarkLaunchPolicy.welcomeHold,
                layoutReady: true, waitsForCinematic: false, cinematicReady: false))
        XCTAssertTrue(
            WordmarkLaunchPolicy.mayExit(
                .firstWelcome,
                elapsed: WordmarkLaunchPolicy.cinematicDeadline,
                layoutReady: false, waitsForCinematic: true, cinematicReady: false))
    }
}

@MainActor
final class OnboardingMediaTests: XCTestCase {
    func testEverySceneHasExactlyOnePackagedLoop() {
        let names = ReaderPreset.allCases.map(OnboardingMediaResource.movieName(for:))
        XCTAssertEqual(Set(names), Set(["WadiRum", "ErgChebbi", "AlAhsa", "Petra", "Sinai", "Musandam"]))
        XCTAssertEqual(Set(names).count, names.count)
        for name in names {
            XCTAssertNotNil(
                Bundle.main.url(forResource: name, withExtension: "mp4", subdirectory: "onboarding-media"), name)
        }
    }

    func testAmbientTrackIsPackagedAndMissingResourceDoesNotEscapeBundle() {
        XCTAssertNotNil(Bundle.main.url(forResource: "hadithly-ambiment", withExtension: "m4a"))
        XCTAssertNil(
            OnboardingMediaResource.url(
                name: "missing-onboarding-\(UUID())", extension: "mp4", subdirectory: "onboarding-media"))
    }
}
