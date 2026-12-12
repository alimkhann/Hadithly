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
