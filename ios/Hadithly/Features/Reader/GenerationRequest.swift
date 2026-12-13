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
        if automatic { base["automatic"] = true }
        var existing: String?
        let credentials = try await proof(automatic: automatic) { keyId in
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
        automatic: Bool = false,
        begin: (String?) async throws -> GenerationChallenge?
    ) async throws -> [String: ConvexEncodable?]? {
        if automatic {
            guard let challenge = try await begin(nil) else { return nil }
            guard challenge.allowUnavailable else { throw GenerationRequestError.integrity }
            let unavailable: [String: ConvexEncodable?] = ["kind": "unavailable"]
            return ["challengeId": challenge.challengeId, "proof": unavailable]
        }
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
