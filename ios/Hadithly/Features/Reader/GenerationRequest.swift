import ClerkKit
import ConvexMobile
import CryptoKit
import DeviceCheck
import Foundation

struct TranslationAllowance: Decodable, Equatable {
    let limit: Double
    let remaining: Double
    let retryAt: Double?
}

/// The profile reads the same rolling allowance used by generation.
struct ProfileAIAllowance: Decodable, Equatable {
    let limit: Double
    let remaining: Double
    let used: Double?
    let reserved: Double?
    let retryAt: Double?
    let nextCreditAt: Double?
    let windowMs: Double?

    var isValid: Bool {
        func count(_ value: Double) -> Bool {
            value.isFinite && value >= 0 && value <= 100_000 && value.rounded() == value
        }
        guard count(limit), limit > 0, count(remaining), remaining <= limit,
            used.map(count) ?? true, reserved.map(count) ?? true
        else { return false }
        if let used, let reserved, remaining != max(0, limit - used - reserved) { return false }
        return true
    }

    var remainingFraction: Double { isValid ? remaining / limit : 0 }

    var nextDate: Date? {
        let value = remaining == 0 ? retryAt : nextCreditAt
        guard let value, value.isFinite, value > 0 else { return nil }
        return Date(timeIntervalSince1970: value / 1000)
    }
    #if DEBUG
    static func preview(plan: DebugPlan, consumed: Int) -> Self? {
        guard plan != .account else { return nil }
        let count = min(plan.limit, max(0, consumed))
        return Self(
            limit: Double(plan.limit), remaining: Double(plan.limit - count), used: Double(count),
            reserved: 0, retryAt: nil, nextCreditAt: nil, windowMs: 7 * 86_400_000)
    }
    #endif
}

struct ReaderDefaultTranslation: Decodable {
    let hadithInternalId: String
    let translation: StoredReaderTranslation?
}

private struct GenerationChallenge: Decodable {
    let challengeId: String
    let payload: String
    let keyRegistered: Bool
    let allowUnavailable: Bool
}

private struct CuratedGenerationChallenge: Decodable {
    let kind: String
    let jobId: String?
    let challenge: GenerationChallenge?
}

@MainActor
enum GenerationRequest {
    static func arguments(hadithId: String, language: String, convex: ConvexClientWithAuth<String>) async throws
        -> [String: ConvexEncodable?]
    {
        var arguments: [String: ConvexEncodable?] = ["hadithInternalId": hadithId, "targetLanguage": language]
        let credentials = try await proof { keyId in
            if let keyId { arguments["keyId"] = keyId }
            return try await convex.mutation("generationIntegrity:beginChallenge", with: arguments)
        }
        guard let credentials else { throw GenerationRequestError.integrity }
        arguments.removeValue(forKey: "keyId")
        return arguments.merging(credentials) { _, proof in proof }
    }

    static func curatedArguments(
        target: CuratedGenerationTarget, convex: ConvexClientWithAuth<String>
    ) async throws -> [String: ConvexEncodable?]? {
        let credentials = try await proof { keyId in
            let response: CuratedGenerationChallenge = try await convex.mutation(
                "generationIntegrity:beginV2Challenge", with: ["target": target.arguments, "keyId": keyId])
            if response.kind == "cached" { return nil }
            guard response.kind == "challenge", let challenge = response.challenge else {
                throw GenerationRequestError.integrity
            }
            return challenge
        }
        return credentials?.merging(["target": target.arguments]) { _, target in target }
    }

    static func startLayered(
        target: LayeredGenerationTarget, expectedSubject: String, isCurrent: @MainActor () -> Bool,
        convex: ConvexClientWithAuth<String>, automatic: Bool = false
    ) async throws -> String {
        guard isCurrent(), Clerk.shared.user?.id == expectedSubject else { throw CancellationError() }
        var base: [String: ConvexEncodable?] = ["target": target.arguments, "expectedSubject": expectedSubject]
        if automatic { base["background"] = true }
        var existing: String?
        let credentials = try await proof { keyId in
            guard isCurrent() else { throw CancellationError() }
            var request = base
            if let keyId { request["keyId"] = keyId }
            let response: CuratedGenerationChallenge = try await convex.mutation(
                "generationIntegrity:beginV2Challenge", with: request)
            guard isCurrent() else { throw CancellationError() }
            if response.kind == "existing", let jobId = response.jobId {
                existing = jobId
                return nil
            }
            guard response.kind == "challenge", let challenge = response.challenge else {
                throw GenerationRequestError.integrity
            }
            return challenge
        }
        guard isCurrent() else { throw CancellationError() }
        if let existing { return existing }
        guard let credentials else { throw GenerationRequestError.integrity }
        let admission: CuratedGenerationAdmission = try await convex.action(
            "actions/v2TranslationGeneration:start", with: base.merging(credentials) { _, proof in proof })
        guard isCurrent() else { throw CancellationError() }
        guard admission.kind == "job", let jobId = admission.jobId else { throw GenerationRequestError.integrity }
        return jobId
    }

    private static func proof(
        begin: (String?) async throws -> GenerationChallenge?
    ) async throws -> [String: ConvexEncodable?]? {
        let service = DCAppAttestService.shared
        guard let accountId = Clerk.shared.user?.id else { throw GenerationRequestError.signIn }
        let storageKey = "q1.appAttest.\(accountId)"
        var keyId = UserDefaults.standard.string(forKey: storageKey)
        if service.isSupported && keyId == nil {
            keyId = try await service.generateKey()
            UserDefaults.standard.set(keyId, forKey: storageKey)
        }
        guard let challenge = try await begin(keyId) else { return nil }
        let proof: [String: ConvexEncodable?]
        if service.isSupported, let keyId {
            let hash = Data(SHA256.hash(data: Data(challenge.payload.utf8)))
            do {
                if challenge.keyRegistered {
                    let assertion = try await service.generateAssertion(keyId, clientDataHash: hash)
                    proof = ["kind": "app_attest", "keyId": keyId, "assertion": assertion.base64EncodedString()]
                } else {
                    let attestation = try await service.attestKey(keyId, clientDataHash: hash)
                    proof = ["kind": "app_attest", "keyId": keyId, "attestation": attestation.base64EncodedString()]
                }
            } catch {
                // An ambiguous registration can be retried with a fresh hardware key.
                UserDefaults.standard.removeObject(forKey: storageKey)
                throw error
            }
        } else {
            guard challenge.allowUnavailable else { throw GenerationRequestError.integrity }
            proof = ["kind": "unavailable"]
        }
        return ["challengeId": challenge.challengeId, "proof": proof]
    }
}

private enum GenerationRequestError: Error {
    case signIn
    case integrity
}
