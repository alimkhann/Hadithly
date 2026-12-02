import Foundation
import SQLite3

private let pinnedRevision = "df57907be35291c91ad6a6691180e22ca9920784"

enum FawazFileError: LocalizedError {
    case invalidFile, readFailure

    var errorDescription: String? {
        switch self {
        case .invalidFile: "This file is not a supported Fawaz Preview database."
        case .readFailure: "The preview could not read the database. Try importing a fresh copy."
        }
    }
}

struct FawazDatabase {
    private let handle: OpaquePointer

    init(url: URL) throws {
        var database: OpaquePointer?
        let result = sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil)
        guard result == SQLITE_OK, let database else {
            sqlite3_close(database)
            throw FawazFileError.invalidFile
        }
        handle = database
        do {
            try rows("PRAGMA trusted_schema = OFF") { _ in }
            guard try value("PRAGMA application_id", read: Self.integer) == 0x4657_415A,
                try value("PRAGMA user_version", read: Self.integer) == 1,
                try value("PRAGMA journal_mode", read: Self.string) == "delete"
            else {
                throw FawazFileError.invalidFile
            }
        } catch {
            close()
            throw error
        }
    }

    func close() { sqlite3_close(handle) }

    func catalog(checkIntegrity: Bool = false) throws -> FawazCatalog {
        guard let revision = try value("SELECT revision FROM snapshot", read: Self.string) else {
            throw FawazFileError.invalidFile
        }
        if checkIntegrity, try value("PRAGMA quick_check(1)", read: Self.string) != "ok" {
            throw FawazFileError.invalidFile
        }
        var editionsByCollection: [String: [FawazEdition]] = [:]
        var locales: Set<String> = []
        try rows(
            """
            SELECT id, collection, locale, language, title, credit, source, comments, rtl, populated, total
            FROM edition ORDER BY id
            """
        ) { row in
            let edition = FawazEdition(
                id: Self.string(row, 0), locale: Self.string(row, 2), language: Self.string(row, 3),
                title: Self.string(row, 4), credit: Self.string(row, 5), source: Self.string(row, 6),
                comments: Self.string(row, 7), rightToLeft: Self.integer(row, 8) != 0,
                populated: Self.integer(row, 9), total: Self.integer(row, 10)
            )
            editionsByCollection[Self.string(row, 1), default: []].append(edition)
            locales.insert(edition.locale)
        }
        var collections: [FawazCollection] = []
        try rows("SELECT id, title FROM collection ORDER BY title") { row in
            let id = Self.string(row, 0)
            let editions = editionsByCollection.removeValue(forKey: id) ?? []
            guard editions.contains(where: \.isArabic) else { throw FawazFileError.invalidFile }
            collections.append(FawazCollection(id: id, title: Self.string(row, 1), editions: editions))
        }
        let editionCount = collections.reduce(0) { $0 + $1.editions.count }
        guard editionsByCollection.isEmpty,
            Self.isSupported(revision, collections.count, editionCount, locales.count)
        else {
            throw FawazFileError.invalidFile
        }
        if checkIntegrity { try validatePassages() }
        return FawazCatalog(
            revision: revision, collections: collections, editionCount: editionCount, languageCount: locales.count
        )
    }

    private func validatePassages() throws {
        guard
            try value(
                """
                SELECT 1 FROM edition e
                WHERE e.total != (SELECT count(*) FROM passage p WHERE p.edition = e.id)
                LIMIT 1
                """, read: Self.integer) == nil
        else {
            throw FawazFileError.invalidFile
        }
        guard
            try value(
                """
                SELECT 1 FROM passage p
                LEFT JOIN book b ON b.edition = p.edition AND b.number = p.book
                LEFT JOIN edition e ON e.id = p.edition
                WHERE b.edition IS NULL OR e.id IS NULL LIMIT 1
                """, read: Self.integer) == nil
        else {
            throw FawazFileError.invalidFile
        }
        try rows("PRAGMA foreign_key_check") { _ in throw FawazFileError.invalidFile }
    }

    private static func isSupported(_ revision: String, _ collections: Int, _ editions: Int, _ languages: Int) -> Bool {
        #if targetEnvironment(simulator)
        if revision == "synthetic" { return collections > 0 && editions > 0 && languages > 0 }
        #endif
        return revision == pinnedRevision && collections == 10 && editions == 74 && languages == 9
    }

    func outline(collection: String, arabic: String) throws -> FawazOutline {
        var passages: [FawazReference] = []
        try rows(
            """
            SELECT p.number, min(p.book), min(p.book_number) FROM passage p
            JOIN edition e ON p.edition = e.id
            WHERE e.collection = ? GROUP BY p.number ORDER BY min(p.ordinal)
            """, [collection]
        ) { row in
            passages.append(
                FawazReference(
                    id: Self.string(row, 0), book: Self.integer(row, 1), numberInBook: Self.integer(row, 2)
                ))
        }
        let groups = Dictionary(grouping: passages, by: \.book)
        let bookOrder = Dictionary(
            passages.enumerated().map { ($0.element.book, $0.offset) }, uniquingKeysWith: { first, _ in first })
        var books: [FawazBook] = []
        try rows(
            """
            SELECT a.number, coalesce(b.title, '')
            FROM (SELECT DISTINCT b.number FROM book b JOIN edition e ON b.edition = e.id WHERE e.collection = ?) AS a
            LEFT JOIN book AS b ON a.number = b.number AND b.edition = ?
            ORDER BY a.number
            """, [collection, arabic]
        ) { row in
            let number = Self.integer(row, 0)
            guard let entries = groups[number] else { return }
            books.append(
                FawazBook(
                    id: number, title: Self.string(row, 1), passages: entries
                ))
        }
        books.sort { (bookOrder[$0.id] ?? Int.max) < (bookOrder[$1.id] ?? Int.max) }
        return FawazOutline(passages: passages, books: books)
    }

    func entries(edition: String, numbers: [String]) throws -> [String: FawazText] {
        guard !numbers.isEmpty else { return [:] }
        let placeholders = Array(repeating: "?", count: numbers.count).joined(separator: ",")
        var entries: [String: FawazText] = [:]
        try rows(
            "SELECT number, text, arabic_number FROM passage WHERE edition = ? AND number IN (\(placeholders))",
            [edition] + numbers
        ) { row in
            entries[Self.string(row, 0)] = FawazText(
                text: Self.string(row, 1), arabicNumber: Self.optionalString(row, 2))
        }
        return entries
    }

    private func value<T>(
        _ sql: String, _ bindings: [String] = [], read: (OpaquePointer, Int32) -> T
    ) throws -> T? {
        var result: T?
        try rows(sql, bindings) { row in result = read(row, 0) }
        return result
    }

    private func rows(_ sql: String, _ bindings: [String] = [], read: (OpaquePointer) throws -> Void) throws {
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &prepared, nil) == SQLITE_OK, let prepared else {
            throw FawazFileError.readFailure
        }
        defer { sqlite3_finalize(prepared) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, value) in bindings.enumerated() {
            guard sqlite3_bind_text(prepared, Int32(offset + 1), value, -1, transient) == SQLITE_OK else {
                throw FawazFileError.readFailure
            }
        }
        while true {
            switch sqlite3_step(prepared) {
            case SQLITE_ROW: try read(prepared)
            case SQLITE_DONE: return
            default: throw FawazFileError.readFailure
            }
        }
    }

    private static func integer(_ row: OpaquePointer, _ column: Int32) -> Int {
        Int(sqlite3_column_int64(row, column))
    }

    private static func string(_ row: OpaquePointer, _ column: Int32) -> String {
        optionalString(row, column) ?? ""
    }

    private static func optionalString(_ row: OpaquePointer, _ column: Int32) -> String? {
        guard let value = sqlite3_column_text(row, column) else { return nil }
        let bytes = UnsafeBufferPointer(start: value, count: Int(sqlite3_column_bytes(row, column)))
        return String(decoding: bytes, as: UTF8.self)
    }
}
