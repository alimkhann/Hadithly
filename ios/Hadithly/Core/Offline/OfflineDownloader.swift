import Foundation

protocol OfflineDownloadTransport: Sendable {
    func download(
        from url: URL,
        to file: URL,
        byteSize: Int64,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws
}

enum OfflineDownloadError: Error, Equatable {
    case noData
    case httpStatus(Int)
    case convexFunctionFailure(Data)
    case invalidRange
    case changedRevision
    case wifiOnly
}

struct URLSessionOfflineTransport: OfflineDownloadTransport {
    func download(
        from url: URL,
        to file: URL,
        byteSize: Int64,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws {
        try await download(from: url, to: file, byteSize: byteSize, authorization: nil, progress: progress)
    }

    func download(
        from url: URL, to file: URL, byteSize: Int64, authorization: String?,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws {
        let retained = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64) ?? 0
        if retained == byteSize { return }
        let offset = retained < byteSize ? retained : 0
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        let digest = url.lastPathComponent.wholeMatch(of: /^pack-([0-9a-f]{64})\.json$/)?.1
        let etag = digest.map { "\"\($0)\"" }
        if etag != nil || offset > 0 {
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        }
        if offset > 0 {
            request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
            request.setValue(etag, forHTTPHeaderField: "If-Range")
        }
        _ = try await OfflineDownloadOperation().run(
            request, destination: .file(file, size: byteSize, offset: offset, etag: etag), progress: progress)
    }

    static func fetchBoundedArtifact(from url: URL, decodedSize: Int, authorization: String? = nil) async throws -> Data
    {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        return try await fetchBounded(request, limit: decodedSize, exactLength: true)
    }

    static func fetchBounded(
        _ request: URLRequest, limit: Int, exactLength: Bool, capturesConvexFailure: Bool = false
    ) async throws -> Data {
        try await OfflineDownloadOperation().run(
            request, destination: .memory(limit, exactLength: exactLength, capturesConvexFailure: capturesConvexFailure)
        ) { _ in }
    }
}

private enum OfflineDownloadDestination: Sendable {
    case memory(Int, exactLength: Bool, capturesConvexFailure: Bool)
    case file(URL, size: Int64, offset: Int64, etag: String?)

    var permitsRedirect: Bool {
        if case .file(_, _, _, etag: nil) = self { return true }
        return false
    }
}

private actor OfflineDownloadOperation {
    private var session: URLSession?
    private var continuation: CheckedContinuation<Data, Error>?

    func run(
        _ request: URLRequest, destination: OfflineDownloadDestination,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> Data {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let delegate = OfflineDownloadDelegate(operation: self, destination: destination, progress: progress)
                let configuration = URLSessionConfiguration.ephemeral
                if case .memory = destination { configuration.timeoutIntervalForResource = 6 }
                let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
                self.continuation = continuation
                self.session = session
                session.dataTask(with: request).resume()
            }
        } onCancel: {
            Task { await self.cancel() }
        }
    }

    func finish(_ result: Result<Data, Error>) {
        session?.finishTasksAndInvalidate()
        session = nil
        let completion = continuation
        continuation = nil
        completion?.resume(with: result)
    }

    private func cancel() {
        session?.invalidateAndCancel()
    }
}

private final class OfflineDownloadDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private weak var operation: OfflineDownloadOperation?
    private let destination: OfflineDownloadDestination
    private let progress: @Sendable (Double) -> Void
    // URLSession serializes response, data and completion callbacks.
    private var bytes = Data()
    private var capturedConvexFailure = false
    private var handle: FileHandle?
    private var written: Int64 = 0
    private var reportedPercent = -1
    private var failure: Error?

    init(
        operation: OfflineDownloadOperation, destination: OfflineDownloadDestination,
        progress: @escaping @Sendable (Double) -> Void
    ) {
        self.operation = operation
        self.destination = destination
        self.progress = progress
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(destination.permitsRedirect ? request : nil)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        do {
            guard let response = response as? HTTPURLResponse else { throw OfflineDownloadError.noData }
            switch destination {
            case .memory(_, _, let capturesConvexFailure):
                capturedConvexFailure = capturesConvexFailure && response.statusCode == 560
                guard response.statusCode == 200 || capturedConvexFailure,
                    response.url == dataTask.originalRequest?.url
                else {
                    throw OfflineDownloadError.httpStatus(response.statusCode)
                }
            case .file(let file, let size, let offset, let etag):
                try openFile(file, size: size, offset: offset, etag: etag, response: response)
            }
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    private func openFile(_ file: URL, size: Int64, offset: Int64, etag: String?, response: HTTPURLResponse) throws {
        let append = response.statusCode == 206
        guard response.statusCode == 200 || append else {
            if response.statusCode == 416, offset > 0 { try? FileManager.default.removeItem(at: file) }
            throw OfflineDownloadError.httpStatus(response.statusCode)
        }
        let encoding = response.value(forHTTPHeaderField: "Content-Encoding")
        let identity = encoding == nil || encoding?.lowercased() == "identity"
        if append {
            let range = response.value(forHTTPHeaderField: "Content-Range")?.lowercased()
                .wholeMatch(of: /bytes ([0-9]+)-([0-9]+)\/([0-9]+)/)
            guard identity, offset > 0, let range, Int64(range.1) == offset,
                Int64(range.2) == size - 1, Int64(range.3) == size
            else {
                try? FileManager.default.removeItem(at: file)
                throw OfflineDownloadError.invalidRange
            }
            if let etag, let responseTag = response.value(forHTTPHeaderField: "ETag"), responseTag != etag {
                try? FileManager.default.removeItem(at: file)
                throw OfflineDownloadError.changedRevision
            }
        } else if !identity, etag != nil {
            throw OfflineDownloadError.invalidRange
        }
        written = append ? offset : 0
        if identity, response.expectedContentLength >= 0, response.expectedContentLength != size - written {
            throw OfflineDownloadError.noData
        }
        if !FileManager.default.fileExists(atPath: file.path) {
            try Data().write(to: file)
        }
        let handle = try FileHandle(forWritingTo: file)
        self.handle = handle
        if append {
            guard try handle.seekToEnd() == UInt64(offset) else { throw OfflineDownloadError.invalidRange }
        } else {
            try handle.truncate(atOffset: 0)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil else { return }
        do {
            switch destination {
            case .memory(let size, _, _):
                let limit = capturedConvexFailure ? min(size, 8192) : size
                guard data.count <= limit - bytes.count else { throw OfflineDownloadError.noData }
                bytes.append(data)
            case .file(_, let size, _, _):
                guard let handle, Int64(data.count) <= size - written else { throw OfflineDownloadError.noData }
                try handle.write(contentsOf: data)
                written += Int64(data.count)
                let fraction = Double(written) / Double(size)
                let percent = Int(fraction * 100)
                if percent > reportedPercent {
                    reportedPercent = percent
                    progress(fraction)
                }
            }
        } catch {
            failure = error
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let result = Result {
            try handle?.close()
            if let failure { throw failure }
            if (error as? URLError)?.code == .cancelled { throw CancellationError() }
            if let error { throw error }
            switch destination {
            case .memory(let size, let exactLength, _):
                if capturedConvexFailure { throw OfflineDownloadError.convexFunctionFailure(bytes) }
                guard !exactLength || bytes.count == size else { throw OfflineDownloadError.noData }
            case .file(_, let size, _, _):
                guard written == size else { throw OfflineDownloadError.noData }
            }
            return bytes
        }
        handle = nil
        Task { await operation?.finish(result) }
    }
}
