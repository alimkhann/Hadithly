import Foundation

struct OfflineDownloadResponse: Sendable {
    let data: Data
    let statusCode: Int
}

/// The store can resume from its staged bytes when the server honors Range.
protocol OfflineDownloadTransport: Sendable {
    func download(
        from url: URL,
        resumingFrom offset: Int64,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> OfflineDownloadResponse
}

enum OfflineDownloadError: Error, Equatable {
    case noData
    case httpStatus(Int)
}

struct URLSessionOfflineTransport: OfflineDownloadTransport {
    func download(
        from url: URL,
        resumingFrom offset: Int64,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> OfflineDownloadResponse {
        var request = URLRequest(url: url)
        if Self.isImmutablePack(url) {
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        }
        if offset > 0 {
            request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
        }
        return try await OfflineDownloadOperation().run(request, progress: progress)
    }

    fileprivate static func isImmutablePack(_ url: URL?) -> Bool {
        url?.lastPathComponent.wholeMatch(of: /^pack-[0-9a-f]{64}\.json$/) != nil
    }

    static func fetchBoundedArtifact(from url: URL, decodedSize: Int) async throws -> Data {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        return try await OfflineDownloadOperation().run(request, decodedSize: decodedSize) { _ in }.data
    }
}

private actor OfflineDownloadOperation {
    private var session: URLSession?
    private var continuation: CheckedContinuation<OfflineDownloadResponse, Error>?

    func run(
        _ request: URLRequest, decodedSize: Int? = nil, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> OfflineDownloadResponse {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let delegate = OfflineDownloadDelegate(operation: self, decodedSize: decodedSize, progress: progress)
                let configuration: URLSessionConfiguration = decodedSize == nil ? .default : .ephemeral
                if decodedSize != nil { configuration.timeoutIntervalForResource = 6 }
                let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
                self.continuation = continuation
                self.session = session
                if decodedSize == nil {
                    session.downloadTask(with: request).resume()
                } else {
                    session.dataTask(with: request).resume()
                }
            }
        } onCancel: {
            Task { await self.cancel() }
        }
    }

    func finish(_ result: Result<OfflineDownloadResponse, Error>) {
        session?.finishTasksAndInvalidate()
        session = nil
        let completion = continuation
        continuation = nil
        completion?.resume(with: result)
    }

    private func cancel() {
        session?.invalidateAndCancel()
        session = nil
        finish(.failure(CancellationError()))
    }
}

private final class OfflineDownloadDelegate: NSObject, URLSessionDownloadDelegate, URLSessionDataDelegate,
    @unchecked Sendable
{
    private weak var operation: OfflineDownloadOperation?
    private let progress: @Sendable (Double) -> Void
    private let decodedSize: Int?
    // The session delivers its delegate callbacks on a single serial queue.
    private var bytes = Data()

    init(operation: OfflineDownloadOperation, decodedSize: Int?, progress: @escaping @Sendable (Double) -> Void) {
        self.operation = operation
        self.decodedSize = decodedSize
        self.progress = progress
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let immutablePack = URLSessionOfflineTransport.isImmutablePack(task.originalRequest?.url)
        let permitsRedirect = decodedSize == nil && !immutablePack
        completionHandler(permitsRedirect ? request : nil)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
            response.url == dataTask.originalRequest?.url
        else {
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let decodedSize, data.count <= decodedSize - bytes.count else {
            dataTask.cancel()
            return
        }
        bytes.append(data)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        // URLSession may remove location as soon as this delegate call returns.
        let result = Result {
            guard let status = (downloadTask.response as? HTTPURLResponse)?.statusCode else {
                throw OfflineDownloadError.noData
            }
            guard (200...299).contains(status) else {
                throw OfflineDownloadError.httpStatus(status)
            }
            return OfflineDownloadResponse(data: try Data(contentsOf: location), statusCode: status)
        }
        Task { await operation?.finish(result) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            let failure = (error as? URLError)?.code == .cancelled ? CancellationError() : error
            Task { await operation?.finish(.failure(failure)) }
        } else if let decodedSize {
            let result: Result<OfflineDownloadResponse, Error> =
                bytes.count == decodedSize
                ? .success(OfflineDownloadResponse(data: bytes, statusCode: 200))
                : .failure(OfflineDownloadError.noData)
            Task { await operation?.finish(result) }
        }
    }
}
