import Foundation

actor FawazStore {
    private let files = FileManager.default
    private static let extensionName = "fawazpreview"
    private static let sizeLimit = 512 * 1024 * 1024

    func prepareIncomingFolder() throws {
        _ = try directory(.documentDirectory)
    }

    func catalog() throws -> FawazCatalog? {
        let destination = try databaseLocation()
        try discardInterruptedImport(in: destination.deletingLastPathComponent())
        guard files.fileExists(atPath: destination.path) else { return nil }
        return try readDatabase(destination) { try $0.catalog() }
    }

    func incomingFiles() throws -> [URL] {
        let documents = try directory(.documentDirectory)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        let candidates = try files.contentsOfDirectory(
            at: documents, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )
        return candidates.filter { candidate in
            guard candidate.pathExtension == Self.extensionName,
                let values = try? candidate.resourceValues(forKeys: keys)
            else { return false }
            return values.isRegularFile == true && values.isSymbolicLink == false
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    func importFile(_ filename: String) throws -> FawazCatalog {
        guard let incoming = try incomingFiles().first(where: { $0.lastPathComponent == filename }),
            let size = try incoming.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            (1...Self.sizeLimit).contains(size)
        else {
            throw FawazFileError.invalidFile
        }
        let destination = try databaseLocation()
        let folder = destination.deletingLastPathComponent()
        try discardInterruptedImport(in: folder)
        let candidate = folder.appending(path: "Importing.fawazpreview")
        defer { try? files.removeItem(at: candidate) }
        try copyProtectedFile(from: incoming, to: candidate, size: size)
        let catalog = try readDatabase(candidate) { try $0.catalog(checkIntegrity: true) }
        guard rename(candidate.path, destination.path) == 0 else { throw FawazFileError.readFailure }
        return catalog
    }

    func remove() throws {
        let destination = try databaseLocation()
        try discardInterruptedImport(in: destination.deletingLastPathComponent())
        if files.fileExists(atPath: destination.path) { try files.removeItem(at: destination) }
    }

    func outline(arabic: FawazEdition, translation: FawazEdition?) throws -> FawazOutline {
        try readDatabase(databaseLocation()) { try $0.outline(arabic: arabic.id, translation: translation) }
    }

    func reading(arabic: FawazEdition, translation: FawazEdition?, reference: String) throws -> FawazReading {
        try readDatabase(databaseLocation()) {
            try $0.reading(arabic: arabic.id, translation: translation?.id, reference: reference)
        }
    }

    private func copyProtectedFile(from source: URL, to destination: URL, size: Int) throws {
        guard
            files.createFile(
                atPath: destination.path, contents: nil, attributes: [.protectionKey: FileProtectionType.complete]
            )
        else { throw FawazFileError.readFailure }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        var remaining = size
        while remaining > 0 {
            guard let chunk = try input.read(upToCount: min(remaining, 1024 * 1024)), !chunk.isEmpty else {
                throw FawazFileError.invalidFile
            }
            try output.write(contentsOf: chunk)
            remaining -= chunk.count
        }
        guard try input.read(upToCount: 1)?.isEmpty != false else { throw FawazFileError.invalidFile }
        try output.synchronize()
    }

    private func databaseLocation() throws -> URL {
        let folder = try directory(.applicationSupportDirectory)
        return folder.appending(path: "Active.fawazpreview")
    }

    private func directory(_ kind: FileManager.SearchPathDirectory) throws -> URL {
        var folder = try files.url(for: kind, in: .userDomainMask, appropriateFor: nil, create: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder
    }

    private func discardInterruptedImport(in folder: URL) throws {
        let candidate = folder.appending(path: "Importing.fawazpreview")
        if files.fileExists(atPath: candidate.path) { try files.removeItem(at: candidate) }
    }

    private func readDatabase<T>(_ url: URL, read: (FawazDatabase) throws -> T) throws -> T {
        let database = try FawazDatabase(url: url)
        defer { database.close() }
        return try read(database)
    }
}
