import Foundation

actor OfflineProbe {
    static let shared = OfflineProbe()

    private static let probeTimeout = 3.0
    private static let cacheTTL = 30.0

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = probeTimeout
        config.timeoutIntervalForResource = probeTimeout
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private var lastCheck = Date.distantPast
    private var lastResult = false

    func isReachable(_ baseURL: URL) async -> Bool {
        if Date.now.timeIntervalSince(lastCheck) < Self.cacheTTL {
            return lastResult
        }
        let result = await probe(baseURL)
        lastCheck = .now
        lastResult = result
        return result
    }

    private func probe(_ baseURL: URL) async -> Bool {
        do {
            let (_, response) = try await Self.session.data(from: baseURL)
            return response is HTTPURLResponse
        } catch {
            return false
        }
    }

    func reset() {
        lastCheck = .distantPast
    }
}
