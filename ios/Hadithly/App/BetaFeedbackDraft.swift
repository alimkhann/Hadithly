import Foundation
import Observation

struct BetaFeedbackDraft: Sendable {
    static let maximumCharacters = 2_000

    static func bounded(_ value: String) -> String {
        // Server limits are measured in Unicode code points. Never split a grapheme.
        var count = 0
        return String(value.prefix(while: { character in
            count += character.unicodeScalars.count
            return count <= maximumCharacters
        }))
    }

    static func isEnabled(in info: [String: Any]?, functionalLocalPreview: Bool = false) -> Bool {
        if functionalLocalPreview, info?["CFBundleIdentifier"] as? String == "com.hadithly.live-preview.functional" {
            return true
        }
        let channel = info?["HadithlyReleaseChannel"] as? String
        return channel == "external-beta" || channel == "testflight-beta"
    }

    static func canDictate(in info: [String: Any]?, functionalLocalPreview: Bool = false) -> Bool {
        guard isEnabled(in: info, functionalLocalPreview: functionalLocalPreview) else { return false }
        return ["NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"].allSatisfy { key in
            guard let description = info?[key] as? String else { return false }
            return !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !description.contains("$(") && !description.contains("${")
        }
    }

    let text: String
    let subject: String?
    let appVersion: String
    private let withinLimit: Bool

    init(text: String, subject: String? = nil, info: [String: Any]?) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.subject = subject?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.text = subject == nil ? Self.bounded(message).trimmingCharacters(in: .whitespacesAndNewlines) : message
        withinLimit = subject == nil || ((self.subject?.unicodeScalars.count ?? 0) + 2 + message.unicodeScalars.count <= Self.maximumCharacters)
        let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        let number = info?["CFBundleVersion"] as? String ?? ""
        let display = number.isEmpty ? version : "\(version) (\(number))"
        appVersion = display.utf8.count <= 64 && display.utf8.allSatisfy { (32...126).contains($0) }
            && !display.isEmpty ? display : "unknown"
    }

    var canSubmit: Bool {
        guard withinLimit, !text.isEmpty,
              !text.unicodeScalars.contains(where: {
                  let value = $0.value
                  return value == 127 || (value < 32 && value != 9 && value != 10 && (subject == nil || value != 13))
              }) else { return false }
        guard let subject else { return true }
        return !subject.isEmpty && subject.unicodeScalars.count <= 120
            && !subject.unicodeScalars.contains { $0.value < 32 || (127...159).contains($0.value) || CharacterSet.newlines.contains($0) }
    }
}

/// A manual feedback entry never captures the screen. Shake captures once,
/// before the report sheet is shown, and the image remains local until Submit.
@Observable
final class FeedbackAttachment<Image>: Identifiable {
    enum Entry { case feedback, settings, shake }
    let entry: Entry
    private(set) var image: Image?

    init(_ entry: Entry, capture: () -> Image?) {
        self.entry = entry
        image = entry == .shake ? capture() : nil
    }

    func clear() { image = nil }
}

enum FeedbackLimits {
    static let images = 3
    static let videos = 1
    static let imageBytes = 4 * 1024 * 1024
    static let videoBytes = 15 * 1024 * 1024
    static let maximumDuration = 30.0
    static let hostedBytes = 25 * 1024 * 1024
    static let localBytes = 19 * 1024 * 1024
}

enum FeedbackError: Error {
    case invalidMedia, limits, unavailable, rejected
}

/// Only a configured first-party HTTPS origin or the functional preview's
/// explicitly configured private API/site pair may receive a report.
struct FeedbackEndpoint: Sendable {
    let url: URL
    let localQAKey: String?
    let maximumBytes: Int

    private init(url: URL, localQAKey: String?, maximumBytes: Int) {
        self.url = url; self.localQAKey = localQAKey; self.maximumBytes = maximumBytes
    }

    static func configured(in info: [String: Any]?, functionalLocalPreview: Bool) -> Self? {
        guard BetaFeedbackDraft.isEnabled(in: info, functionalLocalPreview: functionalLocalPreview) else { return nil }
        if functionalLocalPreview, info?["CFBundleIdentifier"] as? String == "com.hadithly.live-preview.functional" {
            guard let origin = info?["ConvexURL"] as? String,
                  var components = URLComponents(string: origin), components.scheme == "http",
                  let host = components.host, isPrivateHost(host), let port = components.port, (1024..<65535).contains(port),
                  bareOrigin(components) else { return nil }
            let key = info?["LocalQaKey"] as? String
            if let key, !key.isEmpty,
               !(key.utf8.count == 64 && key.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })) {
                return nil
            }
            components.port = port + 1
            components.path = "/feedback/v1/report"
            guard let url = components.url else { return nil }
            return Self(url: url, localQAKey: key?.isEmpty == false ? key : nil, maximumBytes: FeedbackLimits.localBytes)
        }
        guard let configured = info?["FeedbackServiceURL"] as? String,
              var components = URLComponents(string: configured), components.scheme == "https",
              components.host == "feedback.hadithly.app", components.port == nil,
              bareOrigin(components) else { return nil }
        components.path = "/feedback/v1/report"
        guard let url = components.url else { return nil }
        return Self(url: url, localQAKey: nil, maximumBytes: FeedbackLimits.hostedBytes)
    }

    private static func bareOrigin(_ value: URLComponents) -> Bool {
        value.user == nil && value.password == nil && value.query == nil && value.fragment == nil
            && (value.path.isEmpty || value.path == "/")
    }

    private static func isPrivateHost(_ host: String) -> Bool {
        #if targetEnvironment(simulator)
        if host == "127.0.0.1" { return true }
        #endif
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let octets = parts.compactMap { UInt8($0) }
        guard parts.count == 4, octets.count == 4, octets.map(String.init).joined(separator: ".") == host else { return false }
        return octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
    }
}

/// Owned files disappear on removal, dismissal, rejected import or cancelled
/// upload. Uploads stream from a separate, protected temporary file.
final class FeedbackTemporaryFile: @unchecked Sendable {
    let directory: URL
    let url: URL

    init(extension suffix: String) throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("hadithly-feedback-\(UUID().uuidString)", isDirectory: true)
        url = directory.appendingPathComponent("attachment").appendingPathExtension(suffix)
        var attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        #if os(iOS)
        attributes[.protectionKey] = FileProtectionType.complete
        #endif
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: attributes)
    }

    /// After a force-quit, only our own abandoned temporary directories are removed.
    static func cleanupAbandoned(now: Date = .now) {
        let root = FileManager.default.temporaryDirectory
        for url in (try? FileManager.default.contentsOfDirectory(at: root,
            includingPropertiesForKeys: [.creationDateKey, .isDirectoryKey, .isSymbolicLinkKey])) ?? [] {
            let prefix = "hadithly-feedback-"
            guard url.lastPathComponent.hasPrefix(prefix),
                  UUID(uuidString: String(url.lastPathComponent.dropFirst(prefix.count))) != nil,
                  let properties = try? url.resourceValues(forKeys: [.creationDateKey, .isDirectoryKey, .isSymbolicLinkKey]),
                  properties.isDirectory == true, properties.isSymbolicLink != true,
                  let created = properties.creationDate, now.timeIntervalSince(created) > 86_400 else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}

struct FeedbackMedia: Identifiable, Sendable {
    enum Kind: String, Codable { case image, video }
    let id = UUID()
    let kind: Kind
    let mimeType: String
    let byteSize: Int
    let file: FeedbackTemporaryFile
    let thumbnail: Data?
    let duration: Double?

    static func validate(_ media: [FeedbackMedia], maximumBytes: Int) -> Bool {
        guard media.count <= FeedbackLimits.images + FeedbackLimits.videos,
              media.filter({ $0.kind == .image }).count <= FeedbackLimits.images,
              media.filter({ $0.kind == .video }).count <= FeedbackLimits.videos,
              media.allSatisfy({ item in
                  guard item.byteSize > 0 else { return false }
                  switch item.kind {
                  case .image: return ["image/jpeg", "image/png"].contains(item.mimeType)
                      && item.byteSize <= FeedbackLimits.imageBytes && item.duration == nil
                  case .video: return ["video/mp4", "video/quicktime"].contains(item.mimeType)
                      && item.byteSize <= FeedbackLimits.videoBytes
                      && item.duration.map { $0.isFinite && $0 > 0 && $0 <= FeedbackLimits.maximumDuration } == true
                  }
              }) else { return false }
        return media.reduce(0) { $0 + $1.byteSize } <= maximumBytes
    }
}

struct FeedbackRequestIdentity {
    private(set) var requestID = UUID()
    mutating func contentChanged() { requestID = UUID() }
}

enum FeedbackUpload {
    struct Attachment: Encodable {
        let kind: FeedbackMedia.Kind
        let mimeType: String
        let byteSize: Int
    }
    struct Metadata: Encodable {
        let version = 1
        let requestId: String
        let installId: String
        let platform = "ios"
        let appVersion: String
        let text: String
        let kind: String?
        let subject: String?
        let consent = true
        let attachments: [Attachment]
    }
    struct Receipt: Decodable, Equatable {
        let status: String
        let reportId: String
    }
    struct Multipart: Sendable {
        let file: FeedbackTemporaryFile
        let boundary: String
    }

    static func multipart(draft: BetaFeedbackDraft, media: [FeedbackMedia], requestID: UUID,
                          installID: UUID, maximumBytes: Int) throws -> Multipart {
        guard draft.canSubmit, (draft.subject == nil || media.isEmpty), FeedbackMedia.validate(media, maximumBytes: maximumBytes) else { throw FeedbackError.limits }
        let boundary = "HadithlyFeedback-\(UUID().uuidString)"
        let file = try FeedbackTemporaryFile(extension: "multipart")
        guard FileManager.default.createFile(atPath: file.url.path, contents: nil) else { throw FeedbackError.unavailable }
        let output = try FileHandle(forWritingTo: file.url)
        defer { try? output.close() }
        func write(_ text: String) throws { try output.write(contentsOf: Data(text.utf8)) }
        let metadata = Metadata(requestId: requestID.uuidString.lowercased(), installId: installID.uuidString.lowercased(),
            appVersion: draft.appVersion, text: draft.text, kind: draft.subject == nil ? nil : "general", subject: draft.subject,
            attachments: media.map { Attachment(kind: $0.kind, mimeType: $0.mimeType, byteSize: $0.byteSize) })
        try write("--\(boundary)\r\nContent-Disposition: form-data; name=\"metadata\"\r\n\r\n")
        let metadataBytes = try JSONEncoder().encode(metadata)
        guard metadataBytes.count <= 16 * 1024 else { throw FeedbackError.limits }
        try output.write(contentsOf: metadataBytes)
        try write("\r\n")
        for (index, item) in media.enumerated() {
            try Task.checkCancellation()
            guard try item.file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize == item.byteSize else { throw FeedbackError.invalidMedia }
            let suffix = ["image/jpeg": "jpg", "image/png": "png", "video/mp4": "mp4", "video/quicktime": "mov"][item.mimeType]!
            try write("--\(boundary)\r\nContent-Disposition: form-data; name=\"attachment\(index)\"; filename=\"feedback-\(index).\(suffix)\"\r\nContent-Type: \(item.mimeType)\r\n\r\n")
            let input = try FileHandle(forReadingFrom: item.file.url)
            defer { try? input.close() }
            var copied = 0
            while let bytes = try input.read(upToCount: 64 * 1024), !bytes.isEmpty {
                try Task.checkCancellation()
                copied += bytes.count
                guard copied <= item.byteSize else { throw FeedbackError.invalidMedia }
                try output.write(contentsOf: bytes)
            }
            guard copied == item.byteSize else { throw FeedbackError.invalidMedia }
            try write("\r\n")
        }
        try write("--\(boundary)--\r\n")
        return Multipart(file: file, boundary: boundary)
    }

    static func accepted(_ data: Data, status: Int) throws -> Receipt {
        guard (status == 200 || status == 201), data.count <= 16 * 1024,
              let receipt = try? JSONDecoder().decode(Receipt.self, from: data),
              receipt.status == "accepted", UUID(uuidString: receipt.reportId) != nil else { throw FeedbackError.rejected }
        return receipt
    }

    static func send(body: Multipart, endpoint: FeedbackEndpoint, token: String?,
                     report: @escaping @Sendable (Double) -> Void) async throws -> Receipt {
        try Task.checkCancellation()
        let request = makeRequest(body: body, endpoint: endpoint, token: token)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 90
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let delegate = FeedbackUploadDelegate(report: report)
        let (data, response) = try await session.upload(for: request, fromFile: body.file.url, delegate: delegate)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.url == endpoint.url else { throw FeedbackError.rejected }
        return try accepted(data, status: http.statusCode)
    }

    static func makeRequest(body: Multipart, endpoint: FeedbackEndpoint, token: String?) -> URLRequest {
        var request = URLRequest(url: endpoint.url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("multipart/form-data; boundary=\(body.boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let key = endpoint.localQAKey { request.setValue(key, forHTTPHeaderField: "X-Hadithly-Local-QA") }
        return request
    }
}

private final class FeedbackUploadDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let report: @Sendable (Double) -> Void
    init(report: @escaping @Sendable (Double) -> Void) { self.report = report }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        if totalBytesExpectedToSend > 0 {
            report(min(1, max(0, Double(totalBytesSent) / Double(totalBytesExpectedToSend))))
        }
    }

    // A redirect must never transport the report or auth headers elsewhere.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
