import Foundation
import SQLite3

/// A disposable index of one immutable installed layer. The installation owns its authorization.
struct LayeredSearchIndex {
    struct Hit {
        let id: String
        let shard: Int
        let row: Int
        let reference: String
        let snippet: String
    }

    enum Failure: Error {
        case open(Int32)
        case statement(Int32, String)

        var corrupt: Bool {
            switch self {
            case .open(let code), .statement(let code, _):
                [SQLITE_CORRUPT, SQLITE_NOTADB].contains(code & 0xFF)
            }
        }
    }
    private enum Binding {
        case integer(Int)
        case text(String)
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private let db: OpaquePointer

    init(file: URL, create: Bool = false) throws {
        var handle: OpaquePointer?
        let flags = create ? SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE : SQLITE_OPEN_READONLY
        let opened = sqlite3_open_v2(file.path, &handle, flags, nil)
        guard opened == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            throw Failure.open(opened)
        }
        db = handle
    }

    func close() { sqlite3_close(db) }

    func matches(manifestDigest: String) throws -> Bool {
        let current = try statement("PRAGMA user_version") { query in
            guard sqlite3_step(query) == SQLITE_ROW else { throw databaseFailure() }
            return sqlite3_column_int(query, 0) == 3
        }
        guard current else { return false }
        return try statement("SELECT digest FROM indexed_layer") { query in
            guard sqlite3_step(query) == SQLITE_ROW, let digest = sqlite3_column_text(query, 0) else { return false }
            return String(cString: digest) == manifestDigest && sqlite3_step(query) == SQLITE_DONE
        }
    }

    static func key(_ text: String) -> String {
        let folded = text.precomposedStringWithCompatibilityMapping.lowercased()
        return String(
            String.UnicodeScalarView(
                folded.unicodeScalars.filter {
                    $0.value != 0x640
                        && !((0x600...0x8FF).contains($0.value)
                            && CharacterSet.nonBaseCharacters.contains($0))
                })
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func arabicTopic(_ query: String) -> String? {
        switch key(query) {
        case "النوايا", "niyyah", "intention", "intentions", "намерение", "намерения", "ниет": "الأعمال بالنيات"
        case "ضبط الغضب", "la taghdab", "control your anger", "do not get angry", "не гневайся", "ашуланба":
            "لا تغضب"
        case "purity is half of faith", "тазалық иманның жартысы": "الطهور شطر الإيمان"
        case "la darar wa la dirar", "do no harm": "لا ضرر ولا ضرار"
        case "five pillars of islam", "пять столпов ислама": "بني الإسلام على خمس"
        case "speak good or remain silent", "говори благое или молчи": "فليقل خيرا أو ليصمت"
        case "إكرام الجار", "honor your neighbor": "فليكرم جاره"
        default: nil
        }
    }

    static func terms(_ text: String) -> String {
        var result = ""
        for scalar in key(text).unicodeScalars {
            switch scalar.value {
            case 0x3041...0x3096, 0x309D...0x309F, 0x30A1...0x30FA, 0x30FC...0x30FF,
                0x3400...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF:
                result += " " + String(scalar) + " "
            default:
                if CharacterSet.alphanumerics.contains(scalar) || CharacterSet.nonBaseCharacters.contains(scalar) {
                    result.unicodeScalars.append(scalar)
                } else {
                    result += " "
                }
            }
        }
        return result.split(separator: " ").joined(separator: " ")
    }

    func build(_ manifest: LayeredManifest, manifestDigest: String, read: (LayeredArtifact) throws -> Data) throws {
        try run(
            """
            PRAGMA page_size=4096;
            PRAGMA max_page_count=8192;
            PRAGMA journal_mode=OFF;
            CREATE TABLE passages (ordinal INTEGER PRIMARY KEY, id TEXT UNIQUE, shard INTEGER, row INTEGER,
                reference TEXT, preview TEXT);
            CREATE TABLE aliases (printed INTEGER, label TEXT, ordinal INTEGER,
                PRIMARY KEY(printed, label, ordinal)) WITHOUT ROWID;
            CREATE VIRTUAL TABLE lexical USING fts4(terms, content='', tokenize=unicode61);
            BEGIN;
            """)
        let passageSQL = "INSERT INTO passages VALUES (?, ?, ?, ?, ?, ?)"
        let aliasSQL = "INSERT OR IGNORE INTO aliases VALUES (?, ?, ?)"
        let lexicalSQL = "INSERT INTO lexical(docid, terms) VALUES (?, ?)"
        try statement(passageSQL) { insert in
            try statement(aliasSQL) { alias in
                try statement(lexicalSQL) { lexical in
                    var ordinal = 0
                    for (shardNumber, shard) in manifest.shards.enumerated() {
                        try Task.checkCancellation()
                        let index = try LayeredContent.index(read(shard.index), shard: shard)
                        let pack = try read(shard.pack)
                        for (row, entry) in index.enumerated() {
                            let passage = try LayeredContent.passage(
                                pack, entry: entry, endOfPack: row == index.count - 1, isArabic: manifest.kind == "base"
                            )
                            ordinal += 1
                            try execute(
                                insert,
                                [
                                    .integer(ordinal), .text(passage.canonicalId), .integer(shardNumber), .integer(row),
                                    .text(passage.printedNumbers.map(\.label).joined(separator: " / ")),
                                    .text(String(passage.text.unicodeScalars.prefix(240))),
                                ])
                            try execute(lexical, [.integer(ordinal), .text(Self.terms(passage.text))])
                            for number in passage.printedNumbers {
                                try execute(alias, [.integer(1), .text(number.label), .integer(ordinal)])
                                var labels = [number.label, number.scheme + ":" + number.label]
                                if let book = passage.bookId { labels.append(book + ":" + number.label) }
                                for label in labels {
                                    try execute(alias, [.integer(0), .text(Self.key(label)), .integer(ordinal)])
                                }
                            }
                        }
                    }
                }
            }
        }
        try run("CREATE TABLE indexed_layer (digest TEXT NOT NULL)")
        try statement("INSERT INTO indexed_layer VALUES (?)") { try execute($0, [.text(manifestDigest)]) }
        try run("PRAGMA user_version=3; COMMIT")
    }

    static let maxQueryBytes = 1024

    func exact(
        _ text: String, limit: Int, referencesOnly: Bool = false, foldPrintedDigits: Bool = false
    ) throws -> [Hit] {
        guard text.utf8.count <= Self.maxQueryBytes else { return [] }
        let label = referencesOnly ? text.trimmingCharacters(in: .whitespacesAndNewlines) : Self.key(text)
        func lookup(_ label: String, printed: Bool) throws -> [Hit] {
            try hits(
                """
                SELECT id, shard, row, reference, preview FROM aliases
                JOIN passages USING (ordinal) WHERE printed = ? AND label = ? ORDER BY ordinal LIMIT ?
                """, [.integer(printed ? 1 : 0), .text(label), .integer(limit)])
        }
        let literal = try lookup(label, printed: referencesOnly)
        if literal.isEmpty, referencesOnly || foldPrintedDigits,
            let ascii = Self.asciiPrintedLabel(text.trimmingCharacters(in: .whitespacesAndNewlines))
        {
            return try lookup(ascii, printed: true)
        }
        return literal
    }

    func lexical(_ text: String, limit: Int) throws -> [Hit] {
        guard text.utf8.count <= Self.maxQueryBytes else { return [] }
        let terms = Self.terms(text)
        guard !terms.isEmpty else { return [] }
        return try hits(
            """
            SELECT id, shard, row, reference, preview FROM lexical
            JOIN passages ON ordinal = docid WHERE lexical MATCH ? ORDER BY docid LIMIT ?
            """, [.text("\"\(terms)\""), .integer(limit)])
    }

    func portableMatches(
        _ text: String, locale: String, limit: Int, referencesOnly: Bool = false, foldPrintedDigits: Bool = false,
        manifestDigest: String? = nil
    ) throws -> [(id: String, reference: String)] {
        let input = referencesOnly ? text : text.precomposedStringWithCompatibilityMapping
        let normalized = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, normalized.utf8.count <= Self.maxQueryBytes, normalized.unicodeScalars.count <= 256
        else { return [] }
        let resultColumns = "id.canonicalId, COALESCE((SELECT min(label) FROM aliases WHERE ordinal=id.ordinal), '')"
        let explicit =
            referencesOnly
            ? [normalized[...]]
            : normalized.split(
                separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let label = explicit.count == 2 ? String(explicit[1]) : normalized
        func lookup(_ label: String) throws -> [(id: String, reference: String)] {
            try portableRows(
                "SELECT \(resultColumns) FROM passages id JOIN aliases a USING(ordinal) WHERE a.label=? "
                    + (explicit.count == 2 ? "AND a.scheme=? " : "")
                    + "GROUP BY id.ordinal ORDER BY id.ordinal LIMIT ?",
                [.text(label)] + (explicit.count == 2 ? [.text(String(explicit[0]))] : []) + [.integer(limit)])
        }
        let aliases = try lookup(label)
        if locale == "ar", explicit.count == 1, aliases.isEmpty, referencesOnly || foldPrintedDigits,
            let ascii = Self.asciiPrintedLabel(text.trimmingCharacters(in: .whitespacesAndNewlines))
        {
            let folded = try lookup(ascii)
            if referencesOnly || !folded.isEmpty { return folded }
        }
        if referencesOnly || !aliases.isEmpty { return aliases }
        let language = locale.split(separator: "-").first ?? ""
        let cjk = language == "ja" || language == "zh"
        let lowered = normalized.lowercased()
        let base = ["ar", "fa", "ps", "ur"].contains(language) ? Self.key(lowered) : lowered
        let column: String
        let expression: String
        if cjk, base.unicodeScalars.count == 1, let scalar = base.unicodeScalars.first, Self.portableCJK(scalar) {
            column = "characters"
            expression = base
        } else {
            column = "tokens"
            expression = Self.portableTerms(base, cjk: cjk)
        }
        guard !expression.isEmpty else { return [] }
        let hits = try portableRows(
            "SELECT \(resultColumns) FROM lexical JOIN passages id ON id.ordinal=lexical.docid "
                + "WHERE \(column) MATCH ? ORDER BY id.ordinal LIMIT ?",
            [.text("\"\(expression)\""), .integer(limit)])
        guard hits.count < limit, locale == "ar", let manifestDigest,
            let catalog = ReadingTopics.catalog(for: manifestDigest)
        else { return hits }
        let ids = catalog.matches(text)
        guard !ids.isEmpty else { return hits }
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let topics = try portableRows(
            "SELECT \(resultColumns) FROM passages id WHERE id.canonicalId IN (\(placeholders)) "
                + "ORDER BY id.ordinal LIMIT ?", ids.map(Binding.text) + [.integer(limit)])
        let seen = Set(hits.map(\.id))
        return Array((hits + topics.filter { !seen.contains($0.id) }).prefix(limit))
    }

    private static func asciiPrintedLabel(_ label: String) -> String? {
        let ascii = String(
            String.UnicodeScalarView(
                label.unicodeScalars.map { scalar in
                    switch scalar.value {
                    case 0x0660...0x0669: Unicode.Scalar(scalar.value - 0x0660 + 0x30) ?? scalar
                    case 0x06F0...0x06F9: Unicode.Scalar(scalar.value - 0x06F0 + 0x30) ?? scalar
                    default: scalar
                    }
                }))
        guard ascii != label, ascii.wholeMatch(of: #/[0-9]+(?:\.[0-9]+)*[A-Za-z]?/#) != nil else { return nil }
        return ascii
    }

    private static func portableCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3041...0x30FF, 0x3400...0x9FFF, 0x20000...0x2FA1F: true
        default: false
        }
    }

    private static func portableTerms(_ text: String, cjk: Bool) -> String {
        let scalars = Array(text.unicodeScalars)
        var normalized = ""
        for i in scalars.indices {
            let scalar = scalars[i]
            if cjk && portableCJK(scalar) {
                let hasPrevious = i > 0 && portableCJK(scalars[i - 1])
                let hasNext = i + 1 < scalars.count && portableCJK(scalars[i + 1])
                if !hasPrevious || hasNext {
                    normalized += " " + String(scalar) + (hasNext ? String(scalars[i + 1]) : "") + " "
                }
            } else if CharacterSet.alphanumerics.contains(scalar) || CharacterSet.nonBaseCharacters.contains(scalar) {
                normalized.unicodeScalars.append(scalar)
            } else {
                normalized += " "
            }
        }
        return normalized.split(separator: " ").joined(separator: " ")
    }

    private func portableRows(_ sql: String, _ values: [Binding]) throws -> [(id: String, reference: String)] {
        try statement(sql) { query in
            try bind(query, values)
            var matches: [(String, String)] = []
            var code = sqlite3_step(query)
            while code == SQLITE_ROW {
                guard let id = sqlite3_column_text(query, 0), let reference = sqlite3_column_text(query, 1) else {
                    throw Failure.statement(SQLITE_CORRUPT, "Missing portable search result fields")
                }
                matches.append((String(cString: id), String(cString: reference)))
                code = sqlite3_step(query)
            }
            guard code == SQLITE_DONE else { throw databaseFailure() }
            return matches
        }
    }

    func location(for id: String) throws -> Hit? {
        try hits("SELECT id, shard, row, reference, preview FROM passages WHERE id = ?", [.text(id)]).first
    }

    private func hits(_ sql: String, _ values: [Binding]) throws -> [Hit] {
        try statement(sql) { query in
            try bind(query, values)
            var hits: [Hit] = []
            var status = sqlite3_step(query)
            while status == SQLITE_ROW {
                func string(_ column: Int32) -> String { String(cString: sqlite3_column_text(query, column)) }
                hits.append(
                    Hit(
                        id: string(0), shard: Int(sqlite3_column_int(query, 1)), row: Int(sqlite3_column_int(query, 2)),
                        reference: string(3), snippet: string(4)))
                status = sqlite3_step(query)
            }
            guard status == SQLITE_DONE else { throw databaseFailure() }
            return hits
        }
    }

    private func databaseFailure() -> Failure {
        .statement(sqlite3_extended_errcode(db), String(cString: sqlite3_errmsg(db)))
    }

    private func run(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw databaseFailure() }
    }

    private func statement<T>(_ sql: String, _ body: (OpaquePointer) throws -> T) throws -> T {
        var query: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK, let query else { throw databaseFailure() }
        defer { sqlite3_finalize(query) }
        return try body(query)
    }

    private func bind(_ query: OpaquePointer, _ values: [Binding]) throws {
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            let status: Int32
            switch value {
            case .integer(let value):
                status = sqlite3_bind_int64(query, position, Int64(value))
            case .text(let value):
                status = sqlite3_bind_text(query, position, value, -1, Self.transient)
            }
            guard status == SQLITE_OK else { throw databaseFailure() }
        }
    }

    private func execute(_ query: OpaquePointer, _ values: [Binding]) throws {
        try bind(query, values)
        guard sqlite3_step(query) == SQLITE_DONE, sqlite3_reset(query) == SQLITE_OK else { throw databaseFailure() }
    }
}
