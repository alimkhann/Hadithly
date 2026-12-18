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

    @MainActor func testAccountDeletionClearsOnlyOwnedDraftsAndFiles() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let suite = "evidence-delete-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = LibrarySyncSession(id: "fixture-session", subject: "fixture-a")
        let aKey = "evidence.draft.\(a.subject).first"
        let aSecondKey = "evidence.draft.\(a.subject).second"
        let bKey = "evidence.draft.fixture-b.hadith"
        let aFile = directory.appending(path: "a-first")
        let aSecondFile = directory.appending(path: "a-second")
        let bFile = directory.appending(path: "b")
        for (key, files) in [(aKey, [aFile]), (aSecondKey, [aSecondFile]), (bKey, [bFile])] {
            for file in files { try Data([1]).write(to: file) }
            let payload: [String: Any] = [
                "draftKey": UUID().uuidString,
                "proposedContent": "Private suggestion",
                "urlInput": "",
                "choices": files.map {
                    ["id": $0.lastPathComponent, "kind": "file", "label": "Evidence", "fileURL": $0.absoluteString]
                },
                "createdAt": 1_000.0,
            ]
            defaults.set(try JSONSerialization.data(withJSONObject: payload), forKey: key)
        }

        let store = GuestDataStore(inMemory: true)
        var failRemoval = true
        var firstRemovedFile: URL?
        var serverCalls = 0
        var identityCalls = 0
        let flow = LibraryAccountDeletion(
            store: store, namespace: "fixture", currentSession: { a }, invalidate: {},
            prepare: {
                .init(
                    subject: a.subject, authorization: "fixture", validUntil: Date.now.millisecondsSinceEpoch + 60_000)
            },
            erase: { _ in
                serverCalls += 1
                return .init(subject: a.subject, deleted: true)
            },
            cleanup: { subject in
                try EvidenceLocalDrafts.clear(for: subject, defaults: defaults, directory: directory) { file in
                    if failRemoval {
                        if firstRemovedFile != nil { throw CocoaError(.fileWriteNoPermission) }
                        firstRemovedFile = file
                    }
                    try FileManager.default.removeItem(at: file)
                }
            }, deleteIdentity: { _ in identityCalls += 1 })
        do {
            try await flow.run(a)
            XCTFail("An undeleted attachment must stop account deletion")
        } catch let error as CocoaError {
            XCTAssertEqual(error.code, .fileWriteUnknown)
        }
        XCTAssertEqual(serverCalls, 1)
        XCTAssertEqual(identityCalls, 0)
        XCTAssertEqual(try store.deletionPhase(subject: a.subject, namespace: "fixture"), .identityPending)
        XCTAssertNotNil(defaults.data(forKey: aKey))
        XCTAssertNotNil(defaults.data(forKey: aSecondKey))
        let removedName = try XCTUnwrap(firstRemovedFile).lastPathComponent
        for file in [aFile, aSecondFile] {
            XCTAssertEqual(FileManager.default.fileExists(atPath: file.path), file.lastPathComponent != removedName)
        }
        XCTAssertNotNil(defaults.data(forKey: bKey))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bFile.path))

        failRemoval = false
        try await flow.run(a)
        XCTAssertEqual(serverCalls, 1)
        XCTAssertEqual(identityCalls, 1)
        XCTAssertNil(try store.deletionPhase(subject: a.subject, namespace: "fixture"))
        XCTAssertNil(defaults.data(forKey: aKey))
        XCTAssertNil(defaults.data(forKey: aSecondKey))
        XCTAssertFalse(FileManager.default.fileExists(atPath: aFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: aSecondFile.path))
        XCTAssertNotNil(defaults.data(forKey: bKey))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bFile.path))
    }

    func testAccountCleanupAcceptsAncestorAliasButRejectsStagingSymlinks() throws {
        let files = FileManager.default
        let temporary = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let parent = temporary.appending(path: "parent", directoryHint: .isDirectory)
        let stage = parent.appending(path: "stage", directoryHint: .isDirectory)
        try files.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: temporary) }
        let alias = temporary.appending(path: "alias", directoryHint: .isDirectory)
        try files.createSymbolicLink(at: alias, withDestinationURL: parent)
        let aliasedStage = alias.appending(path: "stage", directoryHint: .isDirectory)
        let suite = "evidence-paths-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = "evidence.draft.fixture-a.hadith"
        func save(_ url: URL) throws {
            let payload: [String: Any] = [
                "draftKey": "fixture", "proposedContent": "", "urlInput": "", "createdAt": 1_000.0,
                "choices": [["id": "file", "kind": "file", "label": "Evidence", "fileURL": url.absoluteString]],
            ]
            defaults.set(try JSONSerialization.data(withJSONObject: payload), forKey: key)
        }

        let attachment = stage.appending(path: "attachment")
        try Data([1]).write(to: attachment)
        try save(aliasedStage.appending(path: "attachment"))
        try EvidenceLocalDrafts.clear(for: "fixture-a", defaults: defaults, directory: aliasedStage)
        XCTAssertFalse(files.fileExists(atPath: attachment.path))
        XCTAssertNil(defaults.data(forKey: key))

        let outside = temporary.appending(path: "outside")
        let outsideBytes = Data([2])
        try outsideBytes.write(to: outside)
        try save(outside)
        try EvidenceLocalDrafts.clear(for: "fixture-a", defaults: defaults, directory: aliasedStage)
        XCTAssertEqual(try Data(contentsOf: outside), outsideBytes)

        let linkedFile = stage.appending(path: "linked")
        try files.createSymbolicLink(at: linkedFile, withDestinationURL: outside)
        try save(linkedFile)
        XCTAssertThrowsError(
            try EvidenceLocalDrafts.clear(for: "fixture-a", defaults: defaults, directory: aliasedStage))
        XCTAssertNotNil(defaults.data(forKey: key))
        XCTAssertEqual(try Data(contentsOf: outside), outsideBytes)

        let linkedStage = parent.appending(path: "redirected", directoryHint: .isDirectory)
        try files.createSymbolicLink(at: linkedStage, withDestinationURL: temporary)
        try save(linkedStage.appending(path: "outside"))
        XCTAssertThrowsError(
            try EvidenceLocalDrafts.clear(for: "fixture-a", defaults: defaults, directory: linkedStage))
        XCTAssertNotNil(defaults.data(forKey: key))
        defaults.set(Data([0]), forKey: key)
        try EvidenceLocalDrafts.clear(for: "fixture-a", defaults: defaults, directory: linkedStage)
        XCTAssertNil(defaults.data(forKey: key))
        XCTAssertEqual(try Data(contentsOf: outside), outsideBytes)
    }
}
