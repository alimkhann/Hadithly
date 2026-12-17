import XCTest
@testable import Hadithly

final class EvidenceLocalDraftTests: XCTestCase {
    func testFileSelectionIsOneShotAndBoundToItsLaunchingDraft() {
        var picker = EvidencePicker()
        let a = LibrarySyncSession(id: "session-a", subject: "a")
        let b = LibrarySyncSession(id: "session-b", subject: "b")
        let generation = UUID()
        let origin = EvidencePickerScope(session: a, draft: "draft-a", draftKey: "initial", generation: generation)
        let other = EvidencePickerScope(session: b, draft: "draft-b", draftKey: "initial", generation: UUID())
        let returned = EvidencePickerScope(session: a, draft: "draft-a", draftKey: "initial", generation: UUID())
        let replacement = EvidencePickerScope(
            session: a, draft: "draft-a", draftKey: "replacement", generation: generation)
        let staleScopes: [EvidencePickerScope?] = [other, returned, replacement, nil]
        for scope in staleScopes {
            XCTAssertTrue(picker.begin(origin, replacing: "item-a"))
            XCTAssertFalse(picker.begin(other, replacing: nil))
            XCTAssertNil(picker.finish(current: scope, hasSelection: true))
            XCTAssertNil(picker.finish(current: origin, hasSelection: true))
        }
        XCTAssertTrue(picker.begin(origin, replacing: nil))
        XCTAssertNil(picker.finish(current: origin, hasSelection: false))
        XCTAssertTrue(picker.begin(origin, replacing: "item-a"))
        XCTAssertEqual(picker.finish(current: origin, hasSelection: true)?.replacement, "item-a")
        XCTAssertNil(picker.finish(current: origin, hasSelection: true))
    }

    func testFilePickerRequiresTheActiveSessionToOwnTheLoadedDraft() {
        let a = LibrarySyncSession(id: "session-a", subject: "a")
        let generation = UUID()
        func scope(session: LibrarySyncSession?, owner: String?, fixture: Bool = false) -> EvidencePickerScope? {
            EvidencePickerScope.current(
                session: session, draftOwner: owner, draft: "draft", draftKey: "initial",
                generation: generation, permitsGuestFixture: fixture
            )
        }
        XCTAssertNil(scope(session: a, owner: "b"))
        XCTAssertNil(scope(session: a, owner: nil))
        XCTAssertNil(scope(session: nil, owner: "a"))
        XCTAssertNil(scope(session: nil, owner: nil))
        XCTAssertEqual(scope(session: a, owner: "a")?.session, a)
        XCTAssertNotNil(scope(session: nil, owner: nil, fixture: true))
        XCTAssertNil(scope(session: a, owner: "b", fixture: true))
    }

    func testEvidenceProgressKeepsWholePercentTruncationInEveryLocale() {
        for tag in ["en", "ar", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es-419", "pt-BR", "sw", "hi", "bn"] {
            let locale = Locale(identifier: tag)
            for (value, percent) in [(0.0, 0), (0.001, 0), (0.429, 42), (0.999, 99), (1.0, 100)] {
                let expected = (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
                XCTAssertEqual(EvidenceItemCopy.progressLabel(value, locale: locale), expected)
            }
        }
    }

    func testEvidencePreflightBoundaries() {
        XCTAssertFalse(EvidenceClientPolicy.acceptsFileSize(0))
        XCTAssertTrue(EvidenceClientPolicy.acceptsFileSize(10_000_000))
        XCTAssertFalse(EvidenceClientPolicy.acceptsFileSize(10_000_001))
        XCTAssertEqual(EvidenceClientPolicy.httpsURL(" https://example.org/source ")?.host, "example.org")
        for value in ["http://example.org", "https://user:password@example.org", "https:/source"] {
            XCTAssertNil(EvidenceClientPolicy.httpsURL(value))
        }
    }

    func testAccountDeletionClearsOnlyOwnedDraftsAndFiles() throws {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "EvidenceDrafts", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let first = directory.appending(path: UUID().uuidString)
        let second = directory.appending(path: UUID().uuidString)
        try Data([1]).write(to: first)
        try Data([2]).write(to: second)
        let firstOwner = "test-\(UUID().uuidString)"
        let secondOwner = "test-\(UUID().uuidString)"
        let firstKey = "evidence.draft.\(firstOwner).hadith"
        let secondKey = "evidence.draft.\(secondOwner).hadith"
        defer {
            UserDefaults.standard.removeObject(forKey: firstKey)
            UserDefaults.standard.removeObject(forKey: secondKey)
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        for (key, file) in [(firstKey, first), (secondKey, second)] {
            let payload: [String: Any] = [
                "draftKey": UUID().uuidString,
                "proposedContent": "Private suggestion",
                "urlInput": "",
                "choices": [["id": "file", "kind": "file", "label": "Evidence", "fileURL": file.absoluteString]],
                "createdAt": 1_000.0,
            ]
            UserDefaults.standard.set(try JSONSerialization.data(withJSONObject: payload), forKey: key)
        }

        EvidenceLocalDrafts.clear(for: firstOwner)

        XCTAssertNil(UserDefaults.standard.data(forKey: firstKey))
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))
        XCTAssertNotNil(UserDefaults.standard.data(forKey: secondKey))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
    }
}
