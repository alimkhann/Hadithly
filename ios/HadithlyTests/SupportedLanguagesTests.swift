import XCTest
import SwiftUI
@testable import Hadithly

final class SupportedLanguagesTests: XCTestCase {
    func testEnglishIsDefaultAndPresent() {
        XCTAssertTrue(SupportedLanguages.all.contains { $0.code == "en" })
    }

    func testLanguageCodesAreUnique() {
        let codes = SupportedLanguages.all.map(\.code)
        XCTAssertEqual(codes.count, Set(codes).count)
    }

    func testWaveOneContainsTheContractLocalesInOrder() {
        XCTAssertEqual(
            SupportedLanguages.all.map(\.code),
            ["en", "ar", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es-419", "pt-BR", "sw", "hi", "bn"],
        )
    }

    func testKazakhstanPrioritizesPhoneThenOtherLocalLanguageThenEnglish() {
        for (phone, expected) in [
            ("ru-KZ", ["ru", "kk", "en"]),
            ("kk-Cyrl-KZ", ["kk", "ru", "en"]),
        ] {
            let result = SupportedLanguages.ordered(
                preferredLanguages: [phone, "en-US"], region: "KZ", locale: Locale(identifier: phone)
            )
            XCTAssertEqual(Array(result.prefix(3)).map(\.code), expected)
            XCTAssertEqual(Set(result), Set(SupportedLanguages.all))
            XCTAssertEqual(result.count, SupportedLanguages.all.count)
        }
    }

    func testNativePickersUseCountryPriorityWithoutExpandingReleasedLanguages() {
        for (country, regional) in [("KZ", "kk"), ("KG", "ky"), ("UZ", "uz"), ("TJ", "tg"), ("TM", "tk")] {
            let preview = SupportedLanguages.pickerLanguages(
                websitePreview: true, preferredLanguages: ["ru-RU"], region: country)
            XCTAssertEqual(Array(preview.prefix(3)).map(\.code), [regional, "ru", "en"])
            let release = SupportedLanguages.pickerLanguages(
                websitePreview: false, preferredLanguages: ["ru-RU"], region: country)
            let allowed = Set(SupportedLanguages.all.map(\.code))
            XCTAssertEqual(Set(release.map(\.code)), allowed)
            let expected = [regional, "ru", "en"].filter { allowed.contains($0) }
            XCTAssertEqual(Array(release.prefix(expected.count)).map(\.code), expected)
        }
        let restricted = SupportedLanguages.pickerLanguages(
            available: ["en", "ru"], websitePreview: true, preferredLanguages: ["kk-KZ"], region: "KZ"
        )
        XCTAssertEqual(restricted.map(\.code), ["ru", "en"])
        XCTAssertFalse(restricted.contains { $0.code == "kk" })
        let resolved = SupportedLanguages.pickerLanguages(
            websitePreview: false, preferredLanguages: ["en-US"], region: "US",
            resolvedSuggestions: ["kk", "ru", "en"])
        XCTAssertEqual(Array(resolved.prefix(3)).map(\.code), ["kk", "ru", "en"])
    }

    func testWebsitePreviewPinsKazakhRegardlessOfDeviceLanguage() {
        for preferred in [["ru-KZ"], ["en-US"], ["kk-Cyrl-KZ"]] {
            let result = SupportedLanguages.websiteOrdered(preferredLanguages: preferred, region: "KZ")
            XCTAssertEqual(Array(result.prefix(3)).map(\.code), ["kk", "ru", "en"])
            XCTAssertEqual(Set(result), Set(SupportedLanguages.websiteAll))
        }
    }

    func testWebsitePreviewOrderingPreservesNativeCoverageAndAvailability() {
        let cases: [([String], String, [String])] = [
            (["uz-UZ"], "UZ", ["uz", "ru", "en"]),
            (["ky-KG"], "KG", ["ky", "ru", "en"]),
            (["en-US"], "TJ", ["tg", "ru", "en"]),
            (["en-US"], "TM", ["tk", "ru", "en"]),
            (["fr-CA"], "CA", ["fr", "en"]),
            (["en-US"], "US", ["en", "es-419"]),
            (["pt-PT"], "BR", ["pt-PT", "pt-BR", "es-419"]),
            (["de-DE"], "DE", ["de", "en"]),
            (["es-ES"], "ES", ["es", "en", "fr"]),
        ]
        for (preferred, region, expected) in cases {
            let result = SupportedLanguages.websiteOrdered(preferredLanguages: preferred, region: region)
            XCTAssertEqual(Array(result.prefix(expected.count)).map(\.code), expected)
            XCTAssertEqual(Set(result), Set(SupportedLanguages.websiteAll))
            XCTAssertEqual(result.count, SupportedLanguages.websiteAll.count)
        }
        let restricted = SupportedLanguages.websiteOrdered(
            available: ["fr", "en"], preferredLanguages: ["kk-KZ"], region: "KZ"
        )
        XCTAssertEqual(restricted.map(\.code), ["en", "fr"])
    }

    func testNetworkCountryFirstRecommendationOverridesConflictingDeviceRegion() {
        let response = WebsiteLanguageRecommendation(
            language: "kk", suggestions: ["kk", "ru", "en"], countryFirst: true)
        let suggestions = response.supportedSuggestions(preferredLanguages: ["en-US"])
        XCTAssertEqual(suggestions, ["kk", "ru", "en"])
        let ordered = SupportedLanguages.websiteOrdered(
            preferredLanguages: ["en-US"], region: "US", resolvedSuggestions: suggestions
        )
        XCTAssertEqual(Array(ordered.prefix(3)).map(\.code), ["kk", "ru", "en"])
        XCTAssertEqual(Set(ordered), Set(SupportedLanguages.websiteAll))
    }

    func testNetworkRecommendationRetainsDevicePreferenceOutsideCountryFirstRegions() {
        let response = WebsiteLanguageRecommendation(language: "fr", suggestions: ["fr", "en"], countryFirst: false)
        XCTAssertEqual(response.supportedSuggestions(preferredLanguages: ["es-MX"]), ["es-419", "fr", "en"])
        let unsupported = WebsiteLanguageRecommendation(language: "de", suggestions: ["de", "en"], countryFirst: false)
        XCTAssertEqual(unsupported.supportedSuggestions(preferredLanguages: ["de-DE"]), ["de", "en"])
        XCTAssertEqual(
            unsupported.supportedSuggestions(preferredLanguages: ["de-DE"], available: SupportedLanguages.all), ["en"])
        let absent = WebsiteLanguageRecommendation(language: nil, suggestions: [], countryFirst: false)
        XCTAssertEqual(absent.supportedSuggestions(preferredLanguages: ["kk-KZ"]), [])
    }

    func testWebsitePreviewCatalogAndAliasesMatchSiteWithoutExpandingReleaseLanguages() {
        let preview = Set(SupportedLanguages.websiteAll.map(\.code))
        let release = Set(SupportedLanguages.all.map(\.code))
        XCTAssertEqual(preview.count, 28)
        XCTAssertEqual(release.count, 15)
        XCTAssertEqual(
            preview.subtracting(release),
            [
                "de", "es", "it", "ja", "ko", "ms", "nl", "pt-PT", "tg", "tk", "uk", "yue-Hant", "zh-Hans",
            ])
        for (tag, code) in [
            ("es", "es"), ("es-ES", "es"), ("es-MX", "es-419"), ("pt-PT", "pt-PT"), ("pt-BR", "pt-BR"), ("pt", "pt-PT"),
            ("zh", "zh-Hans"), ("zh-CN", "zh-Hans"), ("zh-Hans-SG", "zh-Hans"),
            ("zh-HK", "yue-Hant"), ("zh-Hant-HK", "yue-Hant"), ("zh-MO", "yue-Hant"),
            ("yue", "yue-Hant"),
        ] {
            XCTAssertEqual(SupportedLanguages.websitePreferredCode([tag]), code, tag)
        }
        XCTAssertNil(SupportedLanguages.websitePreferredCode(["zh-Hant-TW"]))
        let matches = SupportedLanguages.websiteMatching(
            "香港", in: SupportedLanguages.websiteAll, locale: Locale(identifier: "en"))
        XCTAssertEqual(matches.map(\.code), ["yue-Hant"])
    }

    func testCentralAsianIPCountryOverridesEveryDeviceLanguage() {
        for (country, native) in [("KZ", "kk"), ("KG", "ky"), ("UZ", "uz"), ("TJ", "tg"), ("TM", "tk")] {
            for device in ["en-US", "ru-RU", "ar-SA", "de-DE"] {
                let suggestions = SupportedLanguages.websiteSuggestions(preferredLanguages: [device], region: country)
                XCTAssertEqual(suggestions, [native, "ru", "en"])
                let legacyServer = WebsiteLanguageRecommendation(
                    language: "ru", suggestions: ["ru", "en"], countryFirst: true, country: country
                )
                XCTAssertEqual(legacyServer.supportedSuggestions(preferredLanguages: [device]), suggestions)
            }
        }
        XCTAssertEqual(SupportedLanguages.websitePreferredCode(["tg-Cyrl-TJ"]), "tg")
        XCTAssertEqual(SupportedLanguages.websitePreferredCode(["tk-Latn-TM"]), "tk")
    }

    #if DEBUG
    func testTraceParserAcceptsOnlyCountryLine() {
        XCTAssertEqual(WebsiteLanguageLookup.country(fromTrace: "ip=198.51.100.3\nloc=KG\nfl=1\n"), "KG")
        XCTAssertNil(WebsiteLanguageLookup.country(fromTrace: "ip=198.51.100.3\nloc=XX\n"))
        XCTAssertNil(WebsiteLanguageLookup.country(fromTrace: "loc=T1\n"))
        XCTAssertNil(WebsiteLanguageLookup.country(fromTrace: "not a trace"))
    }
    #endif

    func testSecondaryRegionalLanguagesAndLocalizedAlphabeticRemainder() {
        let locale = Locale(identifier: "en-CA")
        let options = SupportedLanguages.ordered(preferredLanguages: ["en-CA"], region: "CA", locale: locale)
        XCTAssertEqual(options.first?.code, "en")
        XCTAssertTrue(options.prefix(3).contains { $0.code == "fr" })
        let tail = SupportedLanguages.ordered(
            available: ["tr", "fr", "uz", "sw", "id", "en", "es-419"],
            preferredLanguages: ["es-MX"], region: nil, locale: locale
        )
        XCTAssertEqual(tail.map(\.code), ["es-419", "en", "id", "fr", "sw", "uz", "tr"])
    }

    func testEditionChoicesKeepAvailableVariantsWithoutAddingUnsupportedSuggestions() {
        let available = ["pt-BR", "pt-PT", "kk", "de", "de"]
        let choices = SupportedLanguages.ordered(
            available: available, preferredLanguages: ["pt-PT"], region: "KZ", locale: Locale(identifier: "en")
        )
        XCTAssertEqual(choices.map(\.code), ["pt-PT", "kk", "de", "pt-BR"])
        XCTAssertEqual(SupportedLanguages.ordered(available: []), [])
    }

    func testSearchFindsNativeLocalizedAndEnglishNamesWithoutChangingTheDisplayLanguage() {
        let locale = Locale(identifier: "ru-KZ")
        for (query, expected) in [
            ("ҚАЗАҚ", "kk"), ("казахский", "kk"), ("Kazakh", "kk"), ("русск", "ru"),
            ("francais", "fr"), ("TURKCE", "tr"), ("ozbekcha", "uz"),
            ("\u{200F}الـعَرَبِيَّة", "ar"), ("اردو", "ur"), ("বাংলা", "bn"),
        ] {
            let matches = SupportedLanguages.matching(query, in: SupportedLanguages.all, locale: locale)
            XCTAssertEqual(matches.first?.code, expected, query)
        }
    }

    func testSearchNormalizesCodesAndKeepsAvailabilityAndOrder() {
        let locale = Locale(identifier: "en")
        let subset = ["de", "pt-BR", "pt-PT", "ja", "es-419"].map(SupportedLanguages.language(for:))
        func matches(_ query: String) -> [String] {
            SupportedLanguages.matching(query, in: subset, locale: locale).map(\.code)
        }
        XCTAssertEqual(matches("  PT_pt "), ["pt-PT"])
        XCTAssertEqual(matches("es-419"), ["es-419"])
        XCTAssertEqual(matches("portuguese"), ["pt-BR", "pt-PT"])
        XCTAssertEqual(matches("pt"), ["pt-BR", "pt-PT"])
        XCTAssertEqual(matches("  \n"), subset.map(\.code))
        XCTAssertEqual(matches("Arabic"), [])
        XCTAssertEqual(matches("not a language"), [])
    }

    func testColorHexParsing() {
        XCTAssertEqual(Color(hex: "0D0D0D"), Color(hex: "#0D0D0D"))
    }
}
