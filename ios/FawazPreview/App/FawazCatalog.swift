import Foundation

struct FawazCatalog: Sendable {
    let revision: String
    let collections: [FawazCollection]
    let editionCount: Int
    let languageCount: Int
}

struct FawazCollection: Identifiable, Sendable {
    let id: String
    let title: String
    let editions: [FawazEdition]
}

struct FawazEdition: Identifiable, Sendable {
    let id: String
    let locale: String
    let language: String
    let title: String
    let credit: String
    let source: String
    let comments: String
    let rightToLeft: Bool
    let populated: Int
    let total: Int

    var isArabic: Bool { locale == "ar" }

    var name: String {
        isArabic && id.hasSuffix("1") ? "\(language) · without diacritics" : language
    }
}

struct FawazOutline: Sendable {
    let passages: [FawazReference]
    let books: [FawazBook]
}

struct FawazBook: Identifiable, Sendable {
    let id: Int
    let heading: String
    let rightToLeft: Bool
    let passages: [FawazReference]
}

struct FawazReference: Identifiable, Hashable, Sendable {
    let id: String
    let book: Int
    let numberInBook: Int
}

struct FawazText: Sendable {
    let text: String
    let arabicNumber: String?
}

struct FawazReading: Sendable {
    let arabic: FawazText?
    let translation: FawazText?
}
