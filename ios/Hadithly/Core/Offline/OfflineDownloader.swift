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
        if offset > 0 {
            request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
        }
        return try await OfflineDownloadOperation().run(request, progress: progress)
    }
}

private actor OfflineDownloadOperation {
    private var session: URLSession?
    private var continuation: CheckedContinuation<OfflineDownloadResponse, Error>?

    func run(
        _ request: URLRequest, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> OfflineDownloadResponse {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let delegate = OfflineDownloadDelegate(operation: self, progress: progress)
                let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
                self.continuation = continuation
                self.session = session
                session.downloadTask(with: request).resume()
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

private final class OfflineDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private weak var operation: OfflineDownloadOperation?
    private let progress: @Sendable (Double) -> Void

    init(operation: OfflineDownloadOperation, progress: @escaping @Sendable (Double) -> Void) {
        self.operation = operation
        self.progress = progress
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
        guard let error else { return }
        let failure = (error as? URLError)?.code == .cancelled ? CancellationError() : error
        Task { await operation?.finish(.failure(failure)) }
    }
}
