import ConvexMobile
import Foundation
import Observation

struct LayeredGenerationTarget: Decodable, Equatable, Sendable {
    let schemaVersion: Int
    let collectionId: String
    let editionId: String
    let arabicManifestSHA256: String
    let canonicalId: String
    let locale: String
    let profile: String

    init(collectionId: String, editionId: String, arabicManifestSHA256: String, canonicalId: String, locale: String) {
        schemaVersion = 3
        self.collectionId = collectionId
        self.editionId = editionId
        self.arabicManifestSHA256 = arabicManifestSHA256
        self.canonicalId = canonicalId
        self.locale = locale
        profile = "arabic-direct-v1"
    }

    var arguments: [String: ConvexEncodable?] {
        [
            "schemaVersion": Double(schemaVersion), "collectionId": collectionId, "editionId": editionId,
            "arabicManifestSHA256": arabicManifestSHA256, "canonicalId": canonicalId, "locale": locale,
            "profile": profile,
        ]
    }
}

struct LayeredTranslationSource: Equatable, Sendable {
    let target: LayeredGenerationTarget
    let originalRevision: String
    let accessExpiresAt: Double
}

struct LayeredGenerationUpdate: Decodable {
    struct Result: Decodable, Equatable {
        let content: String
        let expiresAt: Double
        var shared: CuratedTranslationState.Shared?

        enum CodingKeys: String, CodingKey { case content, expiresAt }
    }

    let target: LayeredGenerationTarget
    let originalRevision: String
    let phase: CuratedGenerationUpdate.Phase
    let result: Result?
    let retryAt: Double?
}

enum LayeredPublisherState: String, Decodable {
    case publisher
    case missing = "publisher_missing"
    case sourceMissing = "source_missing"
    case sourceChanged = "source_changed"
    case signInRequired = "sign_in_required"
    case temporaryFailure = "temporary_failure"
}

struct LayeredGenerationInspection: Decodable {
    enum State: String, Decodable {
        case publisher, shared, eligible, job, unavailable, held
        case privateCached = "private_cached"
        case quotaExhausted = "quota_exhausted"
        case processingDenied = "processing_denied"
        case signInRequired = "sign_in_required"
        case sourceMissing = "source_missing"
        case sourceChanged = "source_changed"
        case temporaryFailure = "temporary_failure"
    }

    let state: State
    let jobId: String?
    let retryAt: Double?
    var translation: CuratedTranslationState.Shared?
    var manifestSHA256: String?
}

@MainActor
struct LayeredTranslationTransport {
    var publisher: (LayeredGenerationTarget, String, String?) async throws -> LayeredPublisherState
    var inspect: (LayeredGenerationTarget) async throws -> LayeredGenerationInspection
    var generate: (LayeredGenerationTarget, String, @MainActor () -> Bool) async throws -> String
    var status: (String) -> AsyncThrowingStream<LayeredGenerationUpdate?, Error>
    var cancel: (String) async throws -> Bool

    var resolveOpened: (LayeredGenerationTarget, String?) async throws -> LayeredGenerationInspection

    static func convex(_ client: ConvexClientWithAuth<String>, automatic: Bool = false) -> Self {
        .init(
            publisher: { target, subject, selectedDigest in
                var args: [String: ConvexEncodable?] = ["target": target.arguments, "expectedSubject": subject]
                if let selectedDigest { args["expectedTranslationManifestSHA256"] = selectedDigest }
                return try await client.action("layeredTranslation:inspectPublisher", with: args)
            },
            inspect: { target in
                let inspection = try await client.subscribe(
                    to: "v2TranslationJobs:inspectLayered", with: ["target": target.arguments],
                    yielding: LayeredGenerationInspection.self
                ).values.first(where: { _ in true })
                guard let inspection else { throw LayeredPrivateTranslationFailure.unavailable }
                return inspection
            },
            generate: { target, subject, isCurrent in
                try await GenerationRequest.startLayered(
                    target: target, expectedSubject: subject, isCurrent: isCurrent, convex: client,
                    automatic: automatic)
            },
            status: { jobId in
                AsyncThrowingStream { continuation in
                    let task = Task {
                        do {
                            for try await event in client.subscribe(
                                to: "v2TranslationJobs:status", with: ["jobId": jobId],
                                yielding: LayeredGenerationUpdate?.self
                            ).values {
                                continuation.yield(event)
                            }
                            continuation.finish()
                        } catch { continuation.finish(throwing: error) }
                    }
                    continuation.onTermination = { _ in task.cancel() }
                }
            },
            cancel: { jobId in
                try await client.mutation("v2TranslationJobs:cancel", with: ["jobId": jobId])
            },
            resolveOpened: { target, subject in
                var args: [String: ConvexEncodable?] = ["target": target.arguments]
                if let subject { args["expectedSubject"] = subject }
                #if DEBUG
                if !AppMode.isPrivatePreview, !AutomationContext.allows("-IsolatedReaderFixture"),
                    let key = Bundle.main.object(forInfoDictionaryKey: "LocalQaKey") as? String
                {
                    args["localQaKey"] = key
                }
                #endif
                return try await client.action("layeredTranslation:resolveOpened", with: args)
            })
    }
}

enum LayeredPrivateTranslationFailure: Error {
    case unavailable
}

@MainActor
@Observable
final class LayeredPrivateTranslation {
    enum State: Equatable {
        case closed, chooseLanguage, checking, publisher, eligible, starting, checkingJob, pending
        case cancelling, cancelUnconfirmed, cancelled, signInRequired, unavailable, processingDenied
        case quota(Double?)
        case held(Double?)
        case failed(Double?)
        case result(LayeredGenerationUpdate.Result)
    }

    static let locales = [
        "bn", "de", "en", "es-419", "fa", "fr", "ha", "hi", "id", "it", "ja", "kk", "ko", "ky", "ms", "pl", "pt-BR",
        "ru", "so", "sw", "tr", "uk", "ur", "uz", "zh-Hans",
    ]

    struct Selection {
        let source: LayeredTranslationSource
        let subject: String?
        let publisherIsRendered: Bool
        let selectedPublisherDigest: String?
    }

    private(set) var state: State = .closed

    var displayedState: State {
        guard let isCurrent else { return state }
        guard isCurrent() else { return .closed }
        if let selection, selection.source.accessExpiresAt <= now() { return .unavailable }
        if case .result(let result) = state, result.expiresAt <= now() { return .unavailable }
        return state
    }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var cancelTask: Task<Void, Never>?
    private var stamp = 0
    private var jobId: String?
    private var selection: Selection?
    private var isCurrent: (@MainActor () -> Bool)?
    private let transport: LayeredTranslationTransport
    private let now: () -> Double

    init(
        transport: LayeredTranslationTransport,
        now: @escaping () -> Double = { Date().timeIntervalSince1970 * 1000 }
    ) {
        self.transport = transport
        self.now = now
    }

    func open() { reset(to: .chooseLanguage) }
    func close() { reset(to: .closed) }
    func requiresSignIn() { reset(to: .signInRequired) }

    private func reset(to state: State) {
        stamp += 1
        task?.cancel()
        task = nil
        expiryTask?.cancel()
        expiryTask = nil
        cancelTask?.cancel()
        cancelTask = nil
        jobId = nil
        selection = nil
        isCurrent = nil
        self.state = state
    }

    func inspect(
        automatic: Bool? = nil,
        readPublisher: @escaping @MainActor (String) async throws -> Void = { _ in },
        isCurrent: @escaping @MainActor () -> Bool,
        resolve: @escaping @MainActor () async throws -> Selection
    ) {
        guard state != .closed else { return }
        reset(to: .checking)
        self.isCurrent = isCurrent
        let ticket = stamp
        task = Task { [weak self] in
            guard let self, accepts(ticket) else { return }
            do {
                let found = try await resolve()
                guard accepts(ticket) else { return }
                guard found.source.accessExpiresAt > now() else {
                    state = .unavailable
                    return
                }
                selection = found
                expireAccess(at: found.source.accessExpiresAt, ticket: ticket)
                let target = found.source.target
                if found.publisherIsRendered {
                    state = .publisher
                    return
                }
                if automatic != nil || found.subject == nil || !Self.locales.contains(target.locale) {
                    let reply = try await transport.resolveOpened(target, found.subject)
                    guard accepts(ticket) else { return }
                    if reply.state == .publisher {
                        guard let digest = reply.manifestSHA256, digest.count == 64,
                            digest.allSatisfy({ $0.isHexDigit })
                        else { throw LayeredPrivateTranslationFailure.unavailable }
                        try await readPublisher(digest)
                        guard accepts(ticket) else { return }
                    }
                    if found.subject == nil {
                        switch reply.state {
                        case .shared, .publisher, .temporaryFailure, .sourceMissing, .sourceChanged, .unavailable:
                            break
                        default:
                            state = .signInRequired
                            return
                        }
                    }
                    if reply.state == .eligible && !Self.locales.contains(target.locale) {
                        state = .unavailable
                        return
                    }
                    await apply(reply, ticket: ticket)
                    if automatic == true && accepts(ticket) && state == .eligible { generate() }
                    return
                }
                guard let subject = found.subject else {
                    state = .signInRequired
                    return
                }
                let publisher = try await transport.publisher(target, subject, found.selectedPublisherDigest)
                guard accepts(ticket) else { return }
                switch publisher {
                case .publisher: state = .publisher
                case .signInRequired: state = .signInRequired
                case .sourceMissing, .sourceChanged: state = .unavailable
                case .temporaryFailure: state = .failed(nil)
                case .missing:
                    let eligibility = try await transport.inspect(target)
                    guard accepts(ticket) else { return }
                    await apply(eligibility, ticket: ticket)
                }
            } catch {
                if accepts(ticket) { state = .failed(nil) }
            }
        }
    }

    func generate() {
        guard state == .eligible, let selection, let subject = selection.subject, accepts(stamp) else { return }
        let ticket = stamp
        state = .starting
        task = Task { [weak self] in
            guard let self, accepts(ticket) else { return }
            do {
                let job = try await transport.generate(selection.source.target, subject) { [weak self] in
                    self?.accepts(ticket) == true
                }
                guard accepts(ticket) else { return }
                await observe(job, ticket: ticket)
            } catch {
                guard accepts(ticket) else { return }
                let failure = TranslationFailure(error: error)
                switch failure {
                case .quotaExceeded: state = .quota(nil)
                case .requiresSignIn: state = .signInRequired
                case .failed: state = .failed(failure.retryAt)
                }
            }
        }
    }

    func cancel() {
        guard state == .pending, let jobId, accepts(stamp) else { return }
        let ticket = stamp
        state = .cancelling
        cancelTask = Task { [weak self] in
            guard let self, accepts(ticket) else { return }
            let accepted = try? await transport.cancel(jobId)
            if accepted == true {
                try? await Task.sleep(for: .seconds(2))
            }
            guard accepts(ticket), self.jobId == jobId, state == .cancelling else { return }
            state = .cancelUnconfirmed
        }
    }

    private func accepts(_ ticket: Int) -> Bool {
        !Task.isCancelled && stamp == ticket && isCurrent?() == true
            && (selection.map { $0.source.accessExpiresAt > now() } ?? true)
    }

    private func apply(_ eligibility: LayeredGenerationInspection, ticket: Int) async {
        switch eligibility.state {
        case .publisher: state = .publisher
        case .shared:
            guard let source = selection?.source, let shared = eligibility.translation,
                shared.locale == source.target.locale, shared.originalRevision == source.originalRevision,
                !shared.revisionId.isEmpty, ["community", "gemini_ai"].contains(shared.kind),
                !shared.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                shared.validUntil.isFinite, shared.validUntil > now()
            else {
                state = .unavailable
                return
            }
            let deadline = min(source.accessExpiresAt, shared.validUntil)
            state = .result(.init(content: shared.content, expiresAt: deadline, shared: shared))
            expireAccess(at: deadline, ticket: ticket)
        case .eligible: state = .eligible
        case .signInRequired: state = .signInRequired
        case .processingDenied: state = .processingDenied
        case .quotaExhausted: state = .quota(eligibility.retryAt)
        case .held: state = .held(eligibility.retryAt)
        case .temporaryFailure: state = .failed(eligibility.retryAt)
        case .sourceMissing, .sourceChanged, .unavailable: state = .unavailable
        case .job, .privateCached:
            guard let job = eligibility.jobId else {
                state = .unavailable
                return
            }
            await observe(job, ticket: ticket)
        }
    }

    private func observe(_ job: String, ticket: Int) async {
        guard let source = selection?.source else { return }
        jobId = job
        state = .checkingJob
        defer {
            if stamp == ticket {
                jobId = nil
                cancelTask?.cancel()
                cancelTask = nil
            }
        }
        do {
            for try await event in transport.status(job) {
                guard accepts(ticket) else { return }
                guard let event, event.target == source.target, event.originalRevision == source.originalRevision else {
                    state = .unavailable
                    return
                }
                switch event.phase {
                case .queued, .verifyingSource, .generating:
                    if state == .checkingJob { state = .pending }
                case .complete:
                    guard let result = event.result, !result.content.isEmpty else {
                        state = .unavailable
                        return
                    }
                    let deadline = min(source.accessExpiresAt, result.expiresAt)
                    guard deadline > now() else {
                        state = .unavailable
                        return
                    }
                    state = .result(result)
                    expireAccess(at: deadline, ticket: ticket)
                case .cancelled:
                    state = .cancelled
                    return
                case .superseded:
                    state = .unavailable
                    return
                case .failed:
                    state = .failed(event.retryAt)
                    return
                }
            }
        } catch {
            guard accepts(ticket) else { return }
            state = state == .cancelling || state == .cancelUnconfirmed ? .cancelUnconfirmed : .failed(nil)
            return
        }
        guard accepts(ticket) else { return }
        switch state {
        case .result, .cancelUnconfirmed: break
        case .cancelling: state = .cancelUnconfirmed
        default: state = .failed(nil)
        }
    }

    private func expireAccess(at deadline: Double, ticket: Int) {
        expiryTask?.cancel()
        expiryTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(max(0, (deadline - now()) / 1000)))
            guard !Task.isCancelled, stamp == ticket else { return }
            reset(to: .unavailable)
        }
    }
}
