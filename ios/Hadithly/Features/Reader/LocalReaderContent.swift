import Foundation

@MainActor
struct LocalReaderContent {
    let outline: CollectionOutlineResult
    let pages: ReaderPageContentStore
    let translationLocales: [String]
    let bookForReference: (String) -> String?
    let translations: ([ReaderHadith], String) async throws -> [String: LocalReaderTranslation]
    let search: (String, Int) -> [EnglishSearchResult]
}

struct LocalReaderTranslation {
    let text: ReaderTranslation?
    let sourceLabel: String
}
