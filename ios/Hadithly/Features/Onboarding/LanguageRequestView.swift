import ConvexMobile
import Foundation
import SwiftUI
import UIKit

struct LanguageRequestView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.accessibilityReduceTransparency) private var reducedTransparency
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @State private var query: String
    @State private var selected: LanguageRequestOption?
    @State private var result: LanguageRequestResult?
    @State private var sending = false
    @State private var sendAttempt = LanguageRequestSendAttempt()
    @State private var sendTask: Task<Void, Never>?
    @State private var timeoutTask: Task<Void, Never>?
    @FocusState private var focused: Bool
    private let onboardingRequestID: String?
    private let onCompleted: () -> Void

    init(query: String, onboardingRequestID: String? = nil, onCompleted: @escaping () -> Void = {}) {
        _query = State(initialValue: query)
        self.onboardingRequestID = onboardingRequestID
        self.onCompleted = onCompleted
    }

    private var options: [LanguageRequestOption] { LanguageRequestCatalog.matching(query, locale: locale) }
    private var completed: Bool { result == .accepted || result == .duplicate || result == .onboardingComplete }

    var body: some View {
        let matches = options
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            header
                .padding(.horizontal, Theme.Spacing.xl)
            search
                .padding(.horizontal, Theme.Spacing.xl)
            if matches.isEmpty {
                Text("No results")
                    .appFont(.body)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { viewport in
                    let viewportHeight = viewport.size.height
                    let shouldBlur = !reducedMotion && !reducedTransparency
                    ScrollView {
                        LazyVStack(spacing: Theme.Spacing.sm) {
                            ForEach(matches) { option in
                                row(option)
                                    .visualEffect { [viewportHeight, shouldBlur] content, proxy in
                                        let frame = proxy.frame(in: .scrollView(axis: .vertical))
                                        let remaining = min(frame.midY, viewportHeight - frame.midY)
                                        let blur = shouldBlur ? max(0, min(1, 1 - remaining / 36)) * 4 : 0
                                        return content.blur(radius: blur)
                                    }
                            }
                        }
                        .padding(.horizontal, Theme.Spacing.xl)
                        .padding(.vertical, Theme.Spacing.md)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                    .modifier(LanguageListEdgeFade(enabled: true))
                    .disabled(sending || completed)
                }
            }
            if let result {
                Text(result.message)
                    .appFont(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .accessibilityIdentifier("languageRequest.result")
            }
            Button(action: completed ? { dismiss() } : send) {
                Group {
                    if sending {
                        ProgressView()
                    } else {
                        Text(completed ? LocalizedStringKey("Close") : LocalizedStringKey("Send request")).appFont(
                            .headline)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(palette.textPrimary)
                .readerControlSurface(in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(sending || (!completed && selected == nil))
            .opacity(!completed && selected == nil ? 0.5 : 1)
            .accessibilityIdentifier("languageRequest.send")
            .padding(.horizontal, Theme.Spacing.xl)
        }
        .padding(.vertical, Theme.Spacing.md)
        .background(palette.background)
        .interactiveDismissDisabled(sending)
        .onDisappear { cancelSend() }
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.md) {
            Button {
                AppHaptics.impact(.soft)
                dismiss()
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .readerControlSurface(in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.textPrimary)
            .accessibilityLabel("Back")
            .disabled(sending)
            Text("Request a language")
                .appFont(.headline)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity)
            Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
        }
    }

    private var search: some View {
        HStack(spacing: Theme.Spacing.sm) {
            TextField("Search", text: $query)
                .textFieldStyle(.plain)
                .focused($focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { focused = false }
                .accessibilityIdentifier("languageRequest.search")
            Button {
                query = ""
                focused = true
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .scaleEffect(query.isEmpty ? 0.75 : 1)
                    .opacity(query.isEmpty ? 0 : 1)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear search")
            .accessibilityIdentifier("languageRequest.clear")
            .allowsHitTesting(!query.isEmpty)
            .accessibilityHidden(query.isEmpty)
            .animation(reducedMotion ? nil : .easeOut(duration: 0.18), value: query.isEmpty)
        }
        .padding(.leading, Theme.Spacing.lg)
        .frame(minHeight: 44)
        .readerControlSurface(in: Capsule())
    }

    private func row(_ option: LanguageRequestOption) -> some View {
        let active = selected?.code == option.code
        let localName = locale.localizedString(forIdentifier: option.code) ?? option.englishName
        return Button {
            guard !sending, !completed else { return }
            if selected?.code != option.code { AppHaptics.selection() }
            selected = option
            focused = false
            result = nil
        } label: {
            HStack(spacing: Theme.Spacing.md) {
                Text(verbatim: requestLanguageFlag(option.code))
                    .appFont(.title2)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(option.name).appFont(.headline).foregroundStyle(palette.textPrimary)
                    if localName.localizedCaseInsensitiveCompare(option.name) != .orderedSame {
                        Text(localName).appFont(.subheadline).foregroundStyle(palette.textSecondary)
                    }
                }
                Spacer()
                if active {
                    Image(systemName: "checkmark")
                        .foregroundStyle(palette.textPrimary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.md)
            .frame(minHeight: 56)
            .frame(maxWidth: .infinity, alignment: .leading)
            .readerControlSurface(in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("languageRequest.option.\(option.code)")
    }

    private func requestLanguageFlag(_ code: String) -> String {
        switch code {
        case "hy": "🇦🇲"
        case "az": "🇦🇿"
        case "ka": "🇬🇪"
        case "be": "🇧🇾"
        case "bg": "🇧🇬"
        case "cs": "🇨🇿"
        case "da": "🇩🇰"
        case "et": "🇪🇪"
        case "fi": "🇫🇮"
        case "el": "🇬🇷"
        case "hu": "🇭🇺"
        case "is": "🇮🇸"
        case "lv": "🇱🇻"
        case "lt": "🇱🇹"
        case "mk": "🇲🇰"
        case "pl": "🇵🇱"
        case "ro": "🇷🇴"
        case "sk": "🇸🇰"
        case "sl": "🇸🇮"
        case "sv": "🇸🇪"
        case "th": "🇹🇭"
        case "vi": "🇻🇳"
        case "mn": "🇲🇳"
        case "ne": "🇳🇵"
        case "my": "🇲🇲"
        case "km": "🇰🇭"
        case "lo": "🇱🇦"
        case "si": "🇱🇰"
        case "dv": "🇲🇻"
        case "dz": "🇧🇹"
        default: "🌐"
        }
    }

    private func send() {
        guard let code = selected?.code, !sending else { return }
        let requestID = LanguageRequestReceipt.token(for: code)
        let endpoint = LanguageRequestTransport.endpoint(configured: environment?.config.convexURL)
        sending = true
        let attempt = sendAttempt.begin()
        result = nil
        focused = false
        sendTask = Task { @MainActor in
            let response: LanguageRequestResult
            if endpoint != nil {
                response = await LanguageRequestTransport.send(
                    code: code, requestID: requestID, onboardingRequestID: onboardingRequestID, endpoint: endpoint)
            } else if let environment, environment.hasConfiguredBackend {
                response = await LanguageRequestTransport.sendHosted(
                    code: code, requestID: requestID, onboardingRequestID: onboardingRequestID,
                    config: environment.config, client: environment.convex)
            } else {
                response = .unavailable
            }
            // A late response after timeout cannot complete a newer submission.
            guard !Task.isCancelled, sendAttempt.finish(attempt) else { return }
            timeoutTask?.cancel()
            timeoutTask = nil
            sendTask = nil
            if response == .accepted || response == .duplicate || response == .onboardingComplete {
                if let onboardingRequestID { LanguageRequestReceipt.markOnboardingCompleted(onboardingRequestID) }
                onCompleted()
            }
            result = response
            sending = false
        }
        timeoutTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(10)) } catch { return }
            guard sendAttempt.finish(attempt) else { return }
            sendTask?.cancel()
            sendTask = nil
            timeoutTask = nil
            // A retry uses the same request ID, so an already accepted server
            // mutation remains idempotent even if the response was lost.
            sending = false
            result = .failed
        }
    }

    private func cancelSend() {
        sendAttempt.cancel()
        sendTask?.cancel()
        timeoutTask?.cancel()
        sendTask = nil
        timeoutTask = nil
        sending = false
    }
}

/// Only the current explicitly submitted request may update a visible sheet.
struct LanguageRequestSendAttempt {
    private var active: UUID?

    mutating func begin() -> UUID {
        let attempt = UUID()
        active = attempt
        return attempt
    }

    mutating func finish(_ attempt: UUID) -> Bool {
        guard active == attempt else { return false }
        active = nil
        return true
    }

    mutating func cancel() { active = nil }
}

enum LanguageRequestResult: String, Decodable, Equatable {
    case accepted, duplicate, limited, disabled, invalid, offered, onboardingComplete
    case unavailable, failed

    var message: LocalizedStringKey {
        switch self {
        case .accepted: "Request sent"
        case .duplicate, .onboardingComplete: "Language already requested"
        case .limited: "Too many requests. Try again later."
        case .disabled, .unavailable: "Requests are unavailable right now."
        case .invalid, .offered, .failed: "Could not send request"
        }
    }
}

enum LanguageRequestReceipt {
    static func token(for code: String, defaults: UserDefaults = .standard) -> String {
        let key = "language-request.v1.token.\(code)"
        if let existing = defaults.string(forKey: key), UUID(uuidString: existing) != nil {
            return existing.lowercased()
        }
        let value = UUID().uuidString.lowercased()
        defaults.set(value, forKey: key)
        return value
    }

    static func onboardingCompleted(_ session: String, defaults: UserDefaults = .standard) -> Bool {
        defaults.string(forKey: "language-request.v1.completedOnboarding") == session
    }

    static func markOnboardingCompleted(_ session: String, defaults: UserDefaults = .standard) {
        defaults.set(session, forKey: "language-request.v1.completedOnboarding")
    }

}

enum LanguageRequestTransport {
    static func pickerPermits(
        unrestricted: Bool, completed: Bool,
        websitePreview: Bool, onboarding: Bool, settings: Bool
    ) -> Bool {
        unrestricted && !completed && (websitePreview || onboarding || settings)
    }

    static func validatedLocalEndpoint(_ candidate: String) -> URL? {
        guard let components = URLComponents(string: candidate), components.scheme == "http",
            components.user == nil, components.password == nil, components.query == nil,
            components.fragment == nil, components.path.isEmpty || components.path == "/",
            let port = components.port, (1024..<65535).contains(port), let host = components.host
        else { return nil }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let bytes = parts.compactMap { UInt8($0) }
        guard parts.count == 4, bytes.count == 4, bytes.map(String.init).joined(separator: ".") == host else {
            return nil
        }
        let local =
            host == "127.0.0.1" || bytes[0] == 10 || (bytes[0] == 172 && (16...31).contains(bytes[1]))
            || (bytes[0] == 192 && bytes[1] == 168)
        guard local, let url = components.url else { return nil }
        return url.appending(path: "api/mutation")
    }

    static func endpoint(configured: String?) -> URL? {
        #if DEBUG
        if let explicit = ProcessInfo.processInfo.environment["LANGUAGE_REQUESTS_CONVEX_URL"] {
            return validatedLocalEndpoint(explicit)
        }
        if AppMode.isFunctionalLocalPreview, let configured {
            return validatedLocalEndpoint(configured)
        }
        #endif
        return nil
    }

    static func hostedAvailable(configured: String?, enabled: Bool) -> Bool {
        guard enabled, let configured, let url = URLComponents(string: configured),
            url.scheme == "https", url.host?.hasSuffix(".convex.cloud") == true,
            url.host != ".convex.cloud", url.port == nil,
            url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
            url.path.isEmpty || url.path == "/"
        else { return false }
        return true
    }

    static func sendHosted(
        code: String, requestID: String, onboardingRequestID: String? = nil,
        config: AppConfig, client: ConvexClientWithAuth<String>
    ) async -> LanguageRequestResult {
        guard hostedAvailable(configured: config.convexURL, enabled: config.languageRequestsEnabled),
            LanguageRequestCatalog.codes.contains(code), UUID(uuidString: requestID) != nil
        else { return .unavailable }
        var args: [String: ConvexEncodable?] = ["code": code, "requestId": requestID]
        if let onboardingRequestID {
            guard UUID(uuidString: onboardingRequestID) != nil else { return .unavailable }
            args["onboardingRequestId"] = onboardingRequestID.lowercased()
        }
        do {
            let result: LanguageRequestResult = try await client.mutation("languageRequests:request", with: args)
            return result
        } catch {
            return .failed
        }
    }

    private struct Envelope: Decodable {
        let status: String
        let value: LanguageRequestResult?
    }

    static func send(code: String, requestID: String, onboardingRequestID: String? = nil, endpoint: URL?) async
        -> LanguageRequestResult
    {
        guard let endpoint, var base = URLComponents(url: endpoint, resolvingAgainstBaseURL: false),
            base.path == "/api/mutation",
            LanguageRequestCatalog.codes.contains(code),
            UUID(uuidString: requestID) != nil
        else { return .unavailable }
        base.path = ""
        guard let origin = base.string, validatedLocalEndpoint(origin) == endpoint else { return .unavailable }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 5
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        let session = URLSession(
            configuration: configuration, delegate: LanguageRequestSessionDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var args = ["code": code, "requestId": requestID]
        if let onboardingRequestID {
            guard UUID(uuidString: onboardingRequestID) != nil else { return .unavailable }
            args["onboardingRequestId"] = onboardingRequestID.lowercased()
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "path": "languageRequests:request", "args": args, "format": "json",
        ])
        guard let (data, response) = try? await session.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 4096,
            let decoded = try? JSONDecoder().decode(Envelope.self, from: data),
            decoded.status == "success", let result = decoded.value
        else { return .failed }
        return result
    }
}

private final class LanguageRequestSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
