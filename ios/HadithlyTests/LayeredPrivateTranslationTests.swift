import XCTest

@testable import Hadithly

@MainActor
final class LayeredPrivateTranslationTests: XCTestCase {
    private enum Call: Equatable {
        case inspect(LayeredGenerationTarget)
        case generate(LayeredGenerationTarget, String)
        case status(String)
        case cancel(String)
    }

    @MainActor
    private final class Fixture {
        var calls: [Call] = []
        var selected: String?
        var subject: String?
        var inspection = LayeredGenerationInspection(state: .eligible, jobId: nil, retryAt: nil)
        var onInspect: (() async -> Void)?
        var onCancel: () async throws -> Bool = { true }
        let (stream, events) = AsyncThrowingStream<LayeredGenerationUpdate?, Error>.makeStream()

        func transport() -> LayeredTranslationTransport {
            .init(
                generate: { target, subject, current in
                    guard current() else { throw CancellationError() }
                    self.calls.append(.generate(target, subject))
                    return "job"
                },
                status: { job in
                    self.calls.append(.status(job))
                    return self.stream
                },
                cancel: { job in
                    self.calls.append(.cancel(job))
                    return try await self.onCancel()
                },
                resolveOpened: { target, subject, digest in
                    self.calls.append(.inspect(target))
                    self.selected = digest
                    self.subject = subject
                    let reply = self.inspection
                    await self.onInspect?()
                    return reply
                })
        }
    }

    private let target = LayeredGenerationTarget(
        collectionId: "fawaz-ara-bukhari", editionId: "fawaz:ara-bukhari",
        arabicManifestSHA256: String(repeating: "a", count: 64), canonicalId: "bukhari:1", locale: "ru")
    private let digest = String(repeating: "b", count: 64)
    private let publisherDigest = String(repeating: "c", count: 64)

    private func selection(publisherIsRendered: Bool = false) -> LayeredPrivateTranslation.Selection {
        .init(
            source: .init(target: target, originalRevision: digest, accessExpiresAt: 100_000),
            subject: "account-A", publisherIsRendered: publisherIsRendered, selectedPublisherDigest: publisherDigest)
    }

    private func update(
        _ phase: CuratedGenerationUpdate.Phase,
        result: LayeredGenerationUpdate.Result? = nil
    ) -> LayeredGenerationUpdate {
        .init(target: target, originalRevision: digest, phase: phase, result: result, retryAt: nil)
    }

    private func waitFor(
        _ model: LayeredPrivateTranslation, _ state: LayeredPrivateTranslation.State, line: UInt = #line
    ) async {
        for _ in 0..<100 where model.state != state { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.state, state, line: line)
    }

    func testOpenedPassageRequiresDisclosureBeforeGeneration() async {
        let fixture = Fixture()
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        model.open()
        model.inspect(automatic: false, isCurrent: { true }, resolve: { self.selection() })
        await waitFor(model, .eligible)
        XCTAssertEqual(fixture.calls, [.inspect(target)])
        model.inspect(automatic: true, isCurrent: { true }, resolve: { self.selection() })
        await waitFor(model, .checkingJob)
        XCTAssertEqual(
            fixture.calls, [.inspect(target), .inspect(target), .generate(target, "account-A"), .status("job")])
    }

    func testOpenedPublisherLoadsExactManifestWithoutStartingGeneration() async {
        let fixture = Fixture()
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        fixture.inspection = .init(state: .publisher, jobId: nil, retryAt: nil, manifestSHA256: publisherDigest)
        var requested: String?
        model.open()
        model.inspect(
            automatic: true, readPublisher: { requested = $0 },
            isCurrent: { true }, resolve: { self.selection() })
        await waitFor(model, .publisher)
        XCTAssertEqual(requested, publisherDigest)
        XCTAssertEqual(fixture.calls, [.inspect(target)])
    }

    func testOptionsReuseOnlyCurrentSharedTextAfterAnExactPublisherGap() async {
        let fixture = Fixture()
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        let shared = CuratedTranslationState.Shared(
            revisionId: "rev", originalRevision: digest, locale: "ru", kind: "community",
            content: "Text", validUntil: 90_000)
        fixture.inspection = .init(state: .shared, jobId: nil, retryAt: nil, translation: shared)
        model.open()
        model.inspect(isCurrent: { true }, resolve: { self.selection() })
        await waitFor(model, .result(.init(content: "Text", expiresAt: 90_000, shared: shared)))
        model.generate()
        XCTAssertEqual(fixture.calls, [.inspect(target)])
        fixture.inspection.translation = .init(
            revisionId: "rev", originalRevision: publisherDigest, locale: "ru", kind: "community",
            content: "Other passage", validUntil: 90_000)
        model.inspect(isCurrent: { true }, resolve: { self.selection() })
        await waitFor(model, .unavailable)
    }

    func testReadOnlyLanguageCanUseSharedTextWithoutStartingGeneration() async {
        let fixture = Fixture()
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        let tamil = LayeredGenerationTarget(
            collectionId: target.collectionId, editionId: target.editionId,
            arabicManifestSHA256: target.arabicManifestSHA256, canonicalId: target.canonicalId, locale: "ta")
        let reading = LayeredPrivateTranslation.Selection(
            source: .init(target: tamil, originalRevision: digest, accessExpiresAt: 100_000),
            subject: "account-A", publisherIsRendered: false, selectedPublisherDigest: nil)
        let shared = CuratedTranslationState.Shared(
            revisionId: "rev", originalRevision: digest, locale: "ta", kind: "community",
            content: "Text", validUntil: 90_000)
        fixture.inspection = .init(state: .shared, jobId: nil, retryAt: nil, translation: shared)
        model.open()
        model.inspect(isCurrent: { true }, resolve: { reading })
        await waitFor(model, .result(.init(content: "Text", expiresAt: 90_000, shared: shared)))
        fixture.inspection = .init(state: .eligible, jobId: nil, retryAt: nil)
        model.inspect(automatic: true, isCurrent: { true }, resolve: { reading })
        await waitFor(model, .unavailable)
        XCTAssertEqual(fixture.calls, [.inspect(tamil), .inspect(tamil)])
    }

    func testOpenedGuestReceivesOnlyVerifiedSharedContent() async {
        let fixture = Fixture()
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        let shared = CuratedTranslationState.Shared(
            revisionId: "rev", originalRevision: digest, locale: "ru", kind: "community",
            content: "Text", validUntil: 90_000)
        fixture.inspection = .init(state: .shared, jobId: nil, retryAt: nil, translation: shared)
        let guest = LayeredPrivateTranslation.Selection(
            source: selection().source, subject: nil, publisherIsRendered: false, selectedPublisherDigest: nil)
        model.open()
        model.inspect(automatic: true, isCurrent: { true }, resolve: { guest })
        await waitFor(model, .result(.init(content: "Text", expiresAt: 90_000, shared: shared)))
        fixture.inspection = .init(state: .eligible, jobId: nil, retryAt: nil)
        model.inspect(automatic: true, isCurrent: { true }, resolve: { guest })
        await waitFor(model, .signInRequired)
        fixture.inspection = .init(state: .temporaryFailure, jobId: nil, retryAt: nil)
        model.inspect(isCurrent: { true }, resolve: { guest })
        await waitFor(model, .failed(nil))
        XCTAssertEqual(fixture.calls, [.inspect(target), .inspect(target), .inspect(target)])
    }

    func testClosedAndRenderedPublisherNeverCallAITransport() async {
        let fixture = Fixture()
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        model.inspect(isCurrent: { true }, resolve: { self.selection() })
        model.generate()
        XCTAssertEqual(model.state, .closed)
        XCTAssertTrue(fixture.calls.isEmpty)
        model.open()
        model.inspect(isCurrent: { true }, resolve: { self.selection(publisherIsRendered: true) })
        await waitFor(model, .publisher)
        model.generate()
        XCTAssertTrue(fixture.calls.isEmpty)
    }

    func testPublisherPriorityStopsEligibilityAndGeneration() async {
        let fixture = Fixture()
        fixture.inspection = .init(state: .publisher, jobId: nil, retryAt: nil, manifestSHA256: publisherDigest)
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        model.open()
        model.inspect(isCurrent: { true }, resolve: { self.selection() })
        await waitFor(model, .publisher)
        model.generate()
        XCTAssertEqual(fixture.calls, [.inspect(target)])
        XCTAssertEqual(fixture.selected, publisherDigest)
        XCTAssertEqual(fixture.subject, "account-A")
    }

    func testExplicitGenerationAndCancellationBindExactTargetAndSubject() async {
        let fixture = Fixture()
        let cancelled = expectation(description: "The validated job was sent to cancel")
        fixture.onCancel = {
            cancelled.fulfill()
            return true
        }
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        model.open()
        model.inspect(isCurrent: { true }, resolve: { self.selection() })
        await waitFor(model, .eligible)
        XCTAssertEqual(fixture.calls, [.inspect(target)])
        model.generate()
        await waitFor(model, .checkingJob)
        model.cancel()
        XCTAssertFalse(fixture.calls.contains(.cancel("job")))
        fixture.events.yield(update(.queued))
        await waitFor(model, .pending)
        model.cancel()
        await fulfillment(of: [cancelled], timeout: 2)
        fixture.events.yield(update(.cancelled))
        await waitFor(model, .cancelled)
        XCTAssertEqual(fixture.calls.suffix(3), [.generate(target, "account-A"), .status("job"), .cancel("job")])
    }

    func testExplanationStartsOnlyOnTapAndReopensFromPrivateCache() async {
        let explanation = LayeredGenerationTarget(
            collectionId: target.collectionId, editionId: target.editionId,
            arabicManifestSHA256: target.arabicManifestSHA256, canonicalId: target.canonicalId,
            locale: target.locale, explanation: true)
        let selection = LayeredPrivateTranslation.Selection(
            source: .init(target: explanation, originalRevision: digest, accessExpiresAt: 100_000),
            subject: "account-A", publisherIsRendered: false, selectedPublisherDigest: nil)
        for cached in [false, true] {
            let fixture = Fixture()
            if cached { fixture.inspection = .init(state: .privateCached, jobId: "job", retryAt: nil) }
            let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
            defer { model.close() }
            model.open()
            model.inspect(isCurrent: { true }, resolve: { selection })
            if !cached {
                await waitFor(model, .eligible)
                XCTAssertEqual(fixture.calls, [.inspect(explanation)])
                model.generate()
            }
            await waitFor(model, .checkingJob)
            let result = LayeredGenerationUpdate.Result(content: "Пояснение", expiresAt: 90_000)
            fixture.events.yield(
                .init(
                    target: explanation, originalRevision: digest, phase: .complete, result: result,
                    retryAt: nil))
            await waitFor(model, .result(result))
            XCTAssertEqual(fixture.calls.contains(.generate(explanation, "account-A")), !cached)
        }
    }

    func testExplanationRejectsHadithResultForSamePassageAndDigest() async {
        let fixture = Fixture()
        fixture.inspection = .init(state: .privateCached, jobId: "job", retryAt: nil)
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        let explanation = LayeredGenerationTarget(
            collectionId: target.collectionId, editionId: target.editionId,
            arabicManifestSHA256: target.arabicManifestSHA256, canonicalId: target.canonicalId,
            locale: target.locale, explanation: true)
        model.open()
        model.inspect(
            isCurrent: { true },
            resolve: {
                .init(
                    source: .init(target: explanation, originalRevision: self.digest, accessExpiresAt: 100_000),
                    subject: "account-A", publisherIsRendered: false, selectedPublisherDigest: nil)
            })
        await waitFor(model, .checkingJob)
        fixture.events.yield(update(.complete, result: .init(content: "Wrong task", expiresAt: 90_000)))
        await waitFor(model, .unavailable)
        XCTAssertEqual(fixture.calls, [.inspect(explanation), .status("job")])
    }

    func testEligibilityReusesOwnerJobAndRejectsWrongOriginalDigest() async {
        let fixture = Fixture()
        fixture.inspection = .init(state: .privateCached, jobId: "job", retryAt: nil)
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        model.open()
        model.inspect(isCurrent: { true }, resolve: { self.selection() })
        await waitFor(model, .checkingJob)
        model.cancel()
        XCTAssertFalse(fixture.calls.contains(.cancel("job")))
        fixture.events.yield(
            .init(
                target: target, originalRevision: publisherDigest, phase: .complete,
                result: .init(content: "Mismatched private output", expiresAt: 90_000), retryAt: nil))
        await waitFor(model, .unavailable)
        XCTAssertEqual(
            fixture.calls, [.inspect(target), .status("job")])
    }

    func testAcceptedResultExpiresAndHidesAfterSessionChanges() async {
        let fixture = Fixture()
        fixture.inspection = .init(state: .job, jobId: "job", retryAt: nil)
        var current = true
        var now: Double = 1
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { now })
        defer { model.close() }
        model.open()
        model.inspect(isCurrent: { current }, resolve: { self.selection() })
        await waitFor(model, .checkingJob)
        let result = LayeredGenerationUpdate.Result(content: "Exact private output", expiresAt: 90_000)
        fixture.events.yield(update(.complete, result: result))
        fixture.events.finish()
        await waitFor(model, .result(result))
        now = result.expiresAt
        XCTAssertEqual(model.displayedState, .unavailable)
        current = false
        XCTAssertEqual(model.displayedState, .closed)
        model.close()
        current = true
        XCTAssertEqual(model.displayedState, .closed)
    }

    func testCancelFailureRecoversThroughExplicitRecheck() async {
        for returnsFalse in [true, false] {
            let fixture = Fixture()
            fixture.inspection = .init(state: .job, jobId: "job", retryAt: nil)
            fixture.onCancel = {
                if returnsFalse { return false }
                throw URLError(.networkConnectionLost)
            }
            let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
            defer { model.close() }
            model.open()
            model.inspect(isCurrent: { true }, resolve: { self.selection() })
            await waitFor(model, .checkingJob)
            fixture.events.yield(update(.generating))
            await waitFor(model, .pending)
            model.cancel()
            await waitFor(model, .cancelUnconfirmed)
            fixture.inspection = .init(state: .eligible, jobId: nil, retryAt: nil)
            model.inspect(isCurrent: { true }, resolve: { self.selection() })
            await waitFor(model, .eligible)
            XCTAssertEqual(fixture.calls.filter { $0 == .cancel("job") }.count, 1)
            XCTAssertEqual(fixture.calls.filter { $0 == .inspect(target) }.count, 2)
        }
    }

    func testCompletedStatusWinsWhileCancellationIsAwaitingReply() async {
        let fixture = Fixture()
        fixture.inspection = .init(state: .job, jobId: "job", retryAt: nil)
        let (hold, release) = AsyncStream<Void>.makeStream()
        let cancelStarted = expectation(description: "Cancellation is awaiting acknowledgement")
        fixture.onCancel = {
            cancelStarted.fulfill()
            for await _ in hold {}
            return false
        }
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer {
            release.finish()
            model.close()
        }
        model.open()
        model.inspect(isCurrent: { true }, resolve: { self.selection() })
        await waitFor(model, .checkingJob)
        fixture.events.yield(update(.generating))
        await waitFor(model, .pending)
        model.cancel()
        await fulfillment(of: [cancelStarted], timeout: 2)
        let result = LayeredGenerationUpdate.Result(content: "Completed before cancellation", expiresAt: 90_000)
        fixture.events.yield(update(.complete, result: result))
        await waitFor(model, .result(result))
        release.finish()
        fixture.events.finish()
        await waitFor(model, .result(result))
    }

    func testValidatedResultClearsWhenAuthorizationIsWithdrawn() async {
        let fixture = Fixture()
        fixture.inspection = .init(state: .privateCached, jobId: "job", retryAt: nil)
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        model.open()
        model.inspect(isCurrent: { true }, resolve: { self.selection() })
        await waitFor(model, .checkingJob)
        model.cancel()
        XCTAssertFalse(fixture.calls.contains(.cancel("job")))
        let result = LayeredGenerationUpdate.Result(content: "Valid cached translation", expiresAt: 90_000)
        fixture.events.yield(update(.complete, result: result))
        await waitFor(model, .result(result))
        fixture.events.yield(update(.superseded))
        await waitFor(model, .unavailable)
    }

    func testDelayedOldEligibilityCannotReenterAfterLeavingAndReturning() async {
        let fixture = Fixture()
        let (hold, release) = AsyncStream<Void>.makeStream()
        let reachedInspect = expectation(description: "Old request reached eligibility")
        fixture.onInspect = {
            reachedInspect.fulfill()
            for await _ in hold {}
        }
        let model = LayeredPrivateTranslation(transport: fixture.transport(), now: { 1 })
        defer { model.close() }
        model.open()
        model.inspect(isCurrent: { true }, resolve: { self.selection() })
        await fulfillment(of: [reachedInspect], timeout: 2)
        model.close()
        model.open()
        release.finish()
        fixture.onInspect = nil
        fixture.inspection = .init(state: .publisher, jobId: nil, retryAt: nil, manifestSHA256: publisherDigest)
        model.inspect(isCurrent: { true }, resolve: { self.selection() })
        await waitFor(model, .publisher)
        model.generate()
        XCTAssertEqual(fixture.calls, [.inspect(target), .inspect(target)])
    }
}
