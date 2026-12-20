import SwiftUI
import AuthenticationServices
import ClerkKit

extension Error {
    var isCancellation: Bool {
        self is CancellationError
            || (self as? URLError)?.code == .cancelled
            || (self as? ASAuthorizationError)?.code == .canceled
            || (self as? ASWebAuthenticationSessionError)?.code == .canceledLogin
    }
}

enum AuthFailureMessage: String, CaseIterable, Error {
    case action = "This action could not be completed. Please try again."
    case password = "The password is incorrect. Try again or reset it."
    case code = "That code is incorrect. Try again."
    case expired = "This code has expired. Request a new one."
    case longer = "Use a longer password."
    case stronger = "Choose a stronger password."
    case breached = "Choose a different password. This one appears in a data breach."
    case existing = "An account already uses that email or username. Try signing in."
    case rate = "Too many attempts. Wait a moment and try again."
    case connection = "Check your connection and try again."
    case session = "This session expired. Please start again."
    case step = "Another sign-in step is required. Use another sign-in method."
    case missing = "No account found for that identifier. Create an account first."
    case used = "This code was already used. Please request a new one."
    case mismatch = "Passwords do not match."

    static func select(code: String?, status: Int? = nil, network: Bool = false) -> Self {
        if status == 429 { return .rate }
        switch code {
        case "form_password_incorrect": return .password
        case "form_code_incorrect", "totp_incorrect_code": return .code
        case "verification_expired": return .expired
        case "form_password_length_too_short": return .longer
        case "form_password_not_strong_enough": return .stronger
        case "form_password_pwned": return .breached
        case "form_identifier_exists": return .existing
        case "form_identifier_not_found": return .missing
        case "too_many_requests", "verification_code_too_many_requests", "verification_code_too_many_attempts": return .rate
        default: return network ? .connection : .action
        }
    }

    static func from(_ error: Error) -> Self {
        select(code: (error as? ClerkAPIError)?.code,
               network: error is URLError || (error as NSError).domain == NSURLErrorDomain)
    }

    static func local(_ source: String) -> Self {
        if let message = Self(rawValue: source) { return message }
        switch source {
        case "The sign-up session expired. Please start again.", "The sign-in session expired. Please start again.", "The reset session expired. Please start again.": return .session
        case "Sign-in needs another step. This flow is not fully supported yet.", "Sign-in needs another step. Please try again.": return .step
        case "No account found for that email. Create an account first.": return .missing
        default: return .action
        }
    }
}

struct PasswordRecovery {
    let attemptID: String

    @MainActor
    func submit(
        current: () -> SignIn?,
        verify: (SignIn) async throws -> SignIn,
        reset: (SignIn) async throws -> SignIn
    ) async throws -> SignIn {
        guard let attempt = current(), attempt.id == attemptID else { throw AuthFailureMessage.session }
        let verified = attempt.status == .needsFirstFactor ? try await verify(attempt) : attempt
        guard verified.id == attemptID, current()?.id == attemptID else { throw AuthFailureMessage.session }
        guard verified.status == .needsNewPassword else { throw AuthFailureMessage.step }
        return try await reset(verified)
    }
}

struct SignInView: View {
    @Environment(\.readerPalette) private var palette
    var onAuthenticated: () async -> Void

    var onDismiss: () -> Void = {}
    var onCreationResult: ((Bool?) -> Void)? = nil
    var onAuthenticationFailure: (() -> Void)? = nil

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    private enum Mode: Hashable {
        case methods
        case forgotPasswordEntry
        case resetPassword
        #if DEBUG
        case passwordSignIn
        case signUp
        case emailEntry
        case codeEntry(isSignUp: Bool)
        #endif
    }

    private enum Provider { case apple, google }

    private let embeddedInNavigation: Bool
    private let providersOnly: Bool
    @State private var mode: Mode
    @State private var email = ""
    @State private var recovery: PasswordRecovery?
    @State private var newPassword = ""
    @State private var code = ""
    @State private var isBusy = false
    @State private var activeProvider: Provider?
    @State private var errorMessage: String?
    #if DEBUG
    @State private var password = ""
    @State private var confirmPassword = ""
    #endif

    init(
        onAuthenticated: @escaping () async -> Void,
        onDismiss: @escaping () -> Void = {},
        onCreationResult: ((Bool?) -> Void)? = nil,
        onAuthenticationFailure: (() -> Void)? = nil,
        embeddedInNavigation: Bool = false,
        providersOnly: Bool = false,
        recoveringAccount: Bool = false
    ) {
        self.embeddedInNavigation = embeddedInNavigation
        self.providersOnly = providersOnly
        self.onAuthenticated = onAuthenticated
        self.onDismiss = onDismiss
        self.onCreationResult = onCreationResult
        self.onAuthenticationFailure = onAuthenticationFailure
        _mode = State(initialValue: recoveringAccount ? .forgotPasswordEntry : .methods)
    }

    @ViewBuilder
    var body: some View {
        if providersOnly {
            providerChoices
        } else if embeddedInNavigation {
            form
        } else {
            NavigationStack { form }
        }
    }

    private var form: some View {
        GeometryReader { geometry in
            ScrollView {
                Group {
                    switch mode {
                    case .methods: methodsScreen
                    case .forgotPasswordEntry: forgotPasswordEntryScreen
                    case .resetPassword: resetPasswordScreen
                    #if DEBUG
                    case .passwordSignIn: passwordSignInScreen
                    case .signUp: signUpScreen
                    case .emailEntry: emailEntryScreen
                    case .codeEntry(let isSignUp): codeEntryScreen(isSignUp: isSignUp)
                    #endif
                    }
                }
                .frame(maxWidth: 540, minHeight: geometry.size.height, alignment: .top)
                .frame(maxWidth: .infinity)
                .id(mode)
                .transition(.opacity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .background { DashboardBackdrop() }
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.step), value: mode)
        .navigationTitle(
            mode == .forgotPasswordEntry || mode == .resetPassword ? Text("Reset password") : Text("Sign in")
        )
        .appBarTypography()
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if mode != .methods && mode != .forgotPasswordEntry {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back", systemImage: "chevron.backward", action: goBack)
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("signin.back")
                        .disabled(isBusy)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Close", systemImage: "xmark", action: onDismiss)
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("signin.close")
                    .disabled(isBusy)
            }
        }
    }

    private func goBack() {
        errorMessage = nil
        switch mode {
        case .methods, .forgotPasswordEntry: onDismiss()
        case .resetPassword:
            recovery = nil
            code = ""
            newPassword = ""
            mode = .forgotPasswordEntry
        #if DEBUG
        case .passwordSignIn, .signUp, .emailEntry: mode = .methods
        case .codeEntry(let signUp): mode = signUp ? .signUp : .emailEntry
        #endif
        }
    }

#if DEBUG
    static func preview(_ step: String) -> SignInView {
        var view = SignInView(onAuthenticated: {})
        let mode: Mode = switch step {
        case "password": .passwordSignIn
        case "signup": .signUp
        case "email": .emailEntry
        case "code": .codeEntry(isSignUp: true)
            case "otp": .codeEntry(isSignUp: false)
        case "forgot": .forgotPasswordEntry
        case "reset": .resetPassword
        default: .methods
        }
        view._mode = State(initialValue: mode)
        if ["code", "otp", "reset"].contains(step) { view._email = State(initialValue: "reader@example.org") }
        return view
    }
#endif

    private var methodsScreen: some View {
        VStack(spacing: Theme.Spacing.xl) {
            Text("Sync bookmarks and notes across devices.")
                .appFont(.largeTitle, weight: .bold)
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            AccountShelfArt()
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            providerChoices
            #if DEBUG
            if AutomationContext.allows("-ClerkDevelopmentPasswordAcceptance"),
                environment.config.clerkPublishableKey.hasPrefix("pk_test_")
            {
                Button("Continue with email") {
                    resetFields()
                    mode = .passwordSignIn
                }
                .accessibilityIdentifier("signin.email")
                Button("Create account") {
                    resetFields()
                    mode = .signUp
                }
                .accessibilityIdentifier("signin.createAccount")
            }
            #endif
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var providerChoices: some View {
        VStack(spacing: Theme.Spacing.md) {
            providerButton(.apple, title: "Continue with Apple")
                .accessibilityIdentifier("signin.apple")
            providerButton(.google, title: "Continue with Google")
                .accessibilityIdentifier("signin.google")
            if let errorMessage { AuthErrorBanner(message: errorMessage) }
            LegalText(
                termsURL: environment.config.termsOfUseURL ?? SettingsLinks.terms,
                privacyURL: environment.config.privacyPolicyURL ?? SettingsLinks.privacy
            )
            .padding(.top, Theme.Spacing.xs)
        }
        .task(id: activeProvider) {
            if let activeProvider { await authenticate(activeProvider) }
        }
    }

    private func providerButton(_ provider: Provider, title: LocalizedStringKey) -> some View {
        Button {
            guard !isBusy else { return }
            isBusy = true
            activeProvider = provider
            errorMessage = nil
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                if provider == .apple {
                    Image(systemName: "apple.logo").accessibilityHidden(true)
                } else {
                    GoogleBrandMark().frame(width: 20, height: 20)
                }
                Text(title)
                    .multilineTextAlignment(.center)
            }
            .appFont(.headline)
            .opacity(activeProvider == provider ? 0 : 1)
            .frame(maxWidth: .infinity, minHeight: 38)
            .overlay {
                if activeProvider == provider { ProgressView() }
            }
        }
        .modifier(ProviderButtonStyle(isApple: provider == .apple))
        .disabled(isBusy)
    }

    private func authenticate(_ provider: Provider) async {
        defer {
            activeProvider = nil
            isBusy = false
        }
        do {
            switch provider {
            case .apple:
                let result = try await Clerk.shared.auth.signInWithApple(transferable: true)
                switch result {
                case .signIn(let attempt) where attempt.status == .complete:
                    await finishAuthentication(sessionID: attempt.createdSessionId, created: false)
                case .signUp(let attempt) where attempt.status == .complete:
                    await finishAuthentication(sessionID: attempt.createdSessionId, created: true)
                default:
                    onAuthenticationFailure?()
                    errorMessage = AuthFailureMessage.step.rawValue
                }
            case .google:
                let session = try await Clerk.shared.auth.startHostedAuth()
                await finishAuthentication(sessionID: session.id)
            }
        } catch {
            if !Task.isCancelled && !error.isCancellation { present(error) }
        }
    }

    #if DEBUG
    private var passwordSignInScreen: some View {
        VStack(spacing: 0) {
            VStack(spacing: Theme.Spacing.sm) {
                Text("Continue with email")
                    .appFont(.title, weight: .bold)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(palette.textPrimary)
                Text("Sign in with your email or username.")
                    .appFont(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.top, Theme.Spacing.xl)

            TextField("Email or username", text: $email)
                .accessibilityLabel("Email or username")
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .appFont(.body)
                .modifier(AuthFieldSurface(palette: palette))
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.xl)
                .accessibilityIdentifier("signin.identifier.field")

            SecureField("Password", text: $password)
                .accessibilityLabel("Password")
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .appFont(.body)
                .modifier(AuthFieldSurface(palette: palette))
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.md)
                .accessibilityIdentifier("signin.password.field")

            Button {
                Task { await submitPasswordSignIn() }
            } label: {
                authActionLabel("Sign in")
            }
            .modifier(AuthPrimaryGlass())
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.lg)
            .disabled(isBusy || normalizedEmail.isEmpty || password.isEmpty)
            .accessibilityIdentifier("signin.password.submit")

            Button("Forgot password?") {
                errorMessage = nil
                mode = .forgotPasswordEntry
            }
            .appFont(.subheadline)
            .foregroundStyle(palette.textSecondary)
            .frame(minHeight: 44)
            .disabled(isBusy)

            Button("Sign in with a code instead") {
                errorMessage = nil
                mode = .emailEntry
            }
            .appFont(.subheadline, weight: .medium)
            .foregroundStyle(palette.interactive)
            .frame(minHeight: 44)
            .disabled(isBusy)

            if let errorMessage {
                AuthErrorBanner(message: errorMessage)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.top, Theme.Spacing.lg)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }

    // MARK: - Sign-up

    private var signUpScreen: some View {
        VStack(spacing: 0) {
            VStack(spacing: Theme.Spacing.sm) {
                Text("Create your account")
                    .appFont(.title, weight: .bold)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(palette.textPrimary)
                Text("Carry your bookmarks and notes across devices.")
                    .appFont(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.top, Theme.Spacing.xl)

            VStack(spacing: Theme.Spacing.md) {
                    TextField("you@example.com", text: $email)
                .accessibilityLabel("Email")
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .appFont(.body)
                    .modifier(AuthFieldSurface(palette: palette))
                        .accessibilityIdentifier("signup.email.field")

                    SecureField("Password", text: $password)
                .accessibilityLabel("Password")
                        .textContentType(.newPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .appFont(.body)
                    .modifier(AuthFieldSurface(palette: palette))
                        .accessibilityIdentifier("signup.password.field")

                    SecureField("Repeat password", text: $confirmPassword)
                .accessibilityLabel("Repeat password")
                        .textContentType(.newPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .appFont(.body)
                    .modifier(AuthFieldSurface(palette: palette))
                        .accessibilityIdentifier("signup.confirmPassword.field")

                    if !confirmPassword.isEmpty && confirmPassword != password {
                        Text("Passwords do not match.")
                            .appFont(.footnote)
                        .foregroundStyle(palette.destructive)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button {
                        Task { await submitSignUp() }
                    } label: {
                    authActionLabel("Create account")
                    }
                .modifier(AuthPrimaryGlass())
                    .disabled(isBusy || !signUpInputIsValid)
                    .accessibilityIdentifier("signup.submit")

                    LegalText(
                        termsURL: environment.config.termsOfUseURL,
                        privacyURL: environment.config.privacyPolicyURL
                    )

                    if let errorMessage {
                        AuthErrorBanner(message: errorMessage)
                    }
                }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.xl)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }

    private var signUpInputIsValid: Bool {
        !normalizedEmail.isEmpty
            && password.count >= 8
            && confirmPassword == password
    }

    // MARK: - Email entry (code sign-in fallback)

    private var emailEntryScreen: some View {
        VStack(spacing: 0) {
            VStack(spacing: Theme.Spacing.sm) {
                Text("What's your email?")
                    .appFont(.title, weight: .bold)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(palette.textPrimary)
                Text("We'll send a six-digit sign-in code.")
                    .appFont(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.top, Theme.Spacing.xl)

            TextField("you@example.com", text: $email)
                .accessibilityLabel("Email")
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .appFont(.body)
                .modifier(AuthFieldSurface(palette: palette))
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.xl)
                .accessibilityIdentifier("signin.email.field")

            Button {
                Task { await startEmailFlow() }
            } label: {
                authActionLabel("Send code")
            }
            .modifier(AuthPrimaryGlass())
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.lg)
            .disabled(isBusy || normalizedEmail.isEmpty)
            .accessibilityIdentifier("signin.email.send")

            if let errorMessage {
                AuthErrorBanner(message: errorMessage)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.top, Theme.Spacing.lg)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }

    // MARK: - Code entry

    private func codeEntryScreen(isSignUp: Bool) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: Theme.Spacing.sm) {
                Text("Check your email")
                    .appFont(.title, weight: .bold)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(palette.textPrimary)
                Text("Enter the code we sent to \(email).")
                    .appFont(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, Theme.Spacing.xl)

            TextField("000000", text: $code)
                .accessibilityLabel("Verification code")
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .appFont(.title, monospacedDigits: true)
                .tracking(6)
                .modifier(AuthFieldSurface(palette: palette))
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.xl)
                .onChange(of: code) { _, newValue in
                    code = String(newValue.filter(\.isNumber).prefix(6))
                }
                .onSubmit { Task { await submitCode(isSignUp: isSignUp) } }
                .accessibilityIdentifier("signin.code.field")

            Button {
                Task { await submitCode(isSignUp: isSignUp) }
            } label: {
                authActionLabel("Verify")
            }
            .modifier(AuthPrimaryGlass())
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.lg)
            .disabled(isBusy || code.count < 6)
            .accessibilityIdentifier("signin.code.verify")

            Button("Resend code") {
                Task { await resendCode(isSignUp: isSignUp) }
            }
            .appFont(.subheadline)
            .foregroundStyle(palette.interactive)
            .padding(.top, Theme.Spacing.md)
            .disabled(isBusy)

            if let errorMessage {
                AuthErrorBanner(message: errorMessage)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.top, Theme.Spacing.lg)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }

    #endif

    private var forgotPasswordEntryScreen: some View {
        VStack(spacing: 0) {
            VStack(spacing: Theme.Spacing.sm) {
                Text("Reset your password")
                    .appFont(.title, weight: .bold)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(palette.textPrimary)
                Text("We'll send a code to your email address.")
                    .appFont(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.top, Theme.Spacing.xl)

            TextField("you@example.com", text: $email)
                .accessibilityIdentifier("signin.forgotEmail.field")
                .accessibilityLabel("Email")
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .appFont(.body)
                .modifier(AuthFieldSurface(palette: palette))
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.xl)

            Button {
                Task { await startPasswordReset() }
            } label: {
                authActionLabel("Send code")
            }
            .modifier(AuthPrimaryGlass())
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.lg)
            .disabled(isBusy || normalizedEmail.isEmpty)

            if let errorMessage {
                AuthErrorBanner(message: errorMessage)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.top, Theme.Spacing.lg)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }

    private var resetPasswordScreen: some View {
        VStack(spacing: 0) {
            VStack(spacing: Theme.Spacing.sm) {
                Text("Choose a new password")
                    .appFont(.title, weight: .bold)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(palette.textPrimary)
                Text("Enter the code sent to \(email) and your new password.")
                    .appFont(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, Theme.Spacing.xl)

            TextField("000000", text: $code)
                .accessibilityIdentifier("signin.resetCode.field")
                .accessibilityLabel("Verification code")
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .appFont(.title, monospacedDigits: true)
                .tracking(6)
                .modifier(AuthFieldSurface(palette: palette))
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.xl)
                .onChange(of: code) { _, newValue in
                    code = String(newValue.filter(\.isNumber).prefix(6))
                }

            SecureField("New password", text: $newPassword)
                .accessibilityIdentifier("signin.newPassword.field")
                .accessibilityLabel("New password")
                .textContentType(.newPassword)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .appFont(.body)
                .modifier(AuthFieldSurface(palette: palette))
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.md)

            Button {
                Task { await submitPasswordReset() }
            } label: {
                authActionLabel("Set new password")
            }
            .modifier(AuthPrimaryGlass())
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.lg)
            .disabled(isBusy || code.count < 6 || newPassword.count < 8)

            if let errorMessage {
                AuthErrorBanner(message: errorMessage)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.top, Theme.Spacing.lg)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }

    private func authActionLabel(_ title: LocalizedStringKey) -> some View {
        Group {
            if isBusy {
                ProgressView().tint(palette.onInteractive)
            } else {
                Text(title).appFont(.headline)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 36)
    }

    #if DEBUG
    private func submitPasswordSignIn() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let signIn = try await Clerk.shared.auth.signInWithPassword(
                identifier: normalizedEmail,
                password: password
            )
            if signIn.status == .complete {
                await finishAuthentication(sessionID: signIn.createdSessionId, created: false)
            } else {
                errorMessage = "Sign-in needs another step. Please try again."
            }
        } catch let error as ClerkAPIError
        where ["form_identifier_not_found", "invitation_account_not_exists"].contains(error.code) {
            errorMessage = "No account found for that identifier. Create an account first."
        } catch {
            if !error.isCancellation {
                present(error)
            }
        }
    }

    private func submitSignUp() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        let generatedUsername = Self.generatedUsername(from: normalizedEmail)
        do {
            let signUp = try await Clerk.shared.auth.signUp(
                emailAddress: normalizedEmail,
                password: password,
                username: generatedUsername
            )
            _ = try await signUp.sendEmailCode()
            mode = .codeEntry(isSignUp: true)
        } catch let error as ClerkAPIError
        where ["form_username_in_use", "form_param_format_invalid"].contains(error.code) && !generatedUsername.hasSuffix("0") {
            isBusy = true
            defer { isBusy = false }
            do {
                let suffix = String(format: "%03d", Int.random(in: 100...999))
                let signUp = try await Clerk.shared.auth.signUp(
                    emailAddress: normalizedEmail,
                    password: password,
                    username: String(generatedUsername.prefix(24)) + suffix
                )
                _ = try await signUp.sendEmailCode()
                mode = .codeEntry(isSignUp: true)
            } catch {
                present(error)
            }
        } catch {
            present(error)
        }
    }

    private static func generatedUsername(from email: String) -> String {
        let base = String(email.split(separator: "@").first ?? "")
            .filter { $0.isLetter || $0.isNumber }
            .lowercased()
        let trimmed = String(base.prefix(24))
        if trimmed.count >= 3 {
            return trimmed
        }
        return "reader\(Int.random(in: 100...999))"
    }

    private func startEmailFlow() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            _ = try await Clerk.shared.auth.signInWithEmailCode(
                emailAddress: normalizedEmail
            )
            mode = .codeEntry(isSignUp: false)
        } catch let error as ClerkAPIError
        where ["form_identifier_not_found", "invitation_account_not_exists"].contains(error.code) {
            errorMessage = "No account found for that email. Create an account first."
        } catch {
            present(error)
        }
    }

    private func submitCode(isSignUp: Bool) async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            if isSignUp {
                guard let signUp = Clerk.shared.auth.currentSignUp else {
                    errorMessage = "The sign-up session expired. Please start again."
                    return
                }
                let updated = try await signUp.verifyEmailCode(code)
                if updated.status == .complete {
                    await finishAuthentication(sessionID: updated.createdSessionId, created: true)
                } else {
                    errorMessage = "Sign-up could not be completed. Please try again."
                }
            } else {
                guard let signIn = Clerk.shared.auth.currentSignIn else {
                    errorMessage = "The sign-in session expired. Please start again."
                    return
                }
                let updated = try await signIn.verifyCode(code)
                if updated.status == .complete {
                    await finishAuthentication(sessionID: updated.createdSessionId, created: false)
                } else {
                    errorMessage = AuthFailureMessage.step.rawValue
                }
            }
        } catch let error as ClerkAPIError where error.code == "verification_already_verified" {
            await handleAlreadyVerified(isSignUp: isSignUp)
        } catch {
            present(error)
        }
    }

    private func handleAlreadyVerified(isSignUp: Bool) async {
        if isSignUp, let signUp = Clerk.shared.auth.currentSignUp, signUp.status == .complete {
            await finishAuthentication(sessionID: signUp.createdSessionId, created: true)
        } else if !isSignUp, let signIn = Clerk.shared.auth.currentSignIn, signIn.status == .complete {
            await finishAuthentication(sessionID: signIn.createdSessionId, created: false)
        } else {
            errorMessage = "This code was already used. Please request a new one."
        }
    }

    #endif

    private func startPasswordReset() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let signIn = try await Clerk.shared.auth.signIn(normalizedEmail)
            let prepared = try await signIn.sendResetPasswordEmailCode()
            recovery = PasswordRecovery(attemptID: prepared.id)
            mode = .resetPassword
        } catch {
            present(error)
        }
    }

    private func submitPasswordReset() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            guard let recovery else { throw AuthFailureMessage.session }
            let reset = try await recovery.submit(
                current: { Clerk.shared.auth.currentSignIn },
                verify: { try await $0.verifyCode(code) },
                reset: { try await $0.resetPassword(newPassword: newPassword) }
            )
            guard reset.status == .complete else { throw AuthFailureMessage.step }
            await finishAuthentication(sessionID: reset.createdSessionId, created: false)
        } catch let failure as AuthFailureMessage {
            errorMessage = failure.rawValue
        } catch {
            present(error)
        }
    }

    #if DEBUG
    private func resendCode(isSignUp: Bool) async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            if isSignUp {
                if let signUp = Clerk.shared.auth.currentSignUp {
                    _ = try await signUp.sendEmailCode()
                }
            } else if let signIn = Clerk.shared.auth.currentSignIn {
                _ = try await signIn.sendEmailCode()
            }
        } catch {
            present(error)
        }
    }

    private func resetFields() {
        email = ""
        password = ""
        confirmPassword = ""
        newPassword = ""
        code = ""
    }

    #endif

    private var normalizedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func finishAuthentication(sessionID: String?, created: Bool? = nil) async {
        guard !Task.isCancelled else { return }
        guard let sessionID, currentLibrarySession()?.id == sessionID else {
            onAuthenticationFailure?()
            errorMessage = AuthFailureMessage.session.rawValue
            return
        }
        onCreationResult?(created)
        await onAuthenticated()
    }

    private func present(_ error: Error) {
        onAuthenticationFailure?()
        let failure = AuthFailureMessage.from(error)
        errorMessage = (failure == .missing || failure == .existing ? AuthFailureMessage.action : failure).rawValue
    }
}

#if DEBUG
struct AuthFailureCopyAuditFixture: View {
    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                TodayGreetingText(name: nil)
                    .accessibilityIdentifier("authAudit.greetingGuest")
                TodayGreetingText(name: "Original %lld %@ اسم")
                    .accessibilityIdentifier("authAudit.greetingName")
                ForEach(AuthFailureMessage.allCases, id: \.self) { message in
                    AuthErrorBanner(message: message.rawValue)
                        .accessibilityIdentifier("authAudit.error.\(message)")
                }
            }.padding(20)
        }
    }
}
#endif

private struct ProviderButtonStyle: ViewModifier {
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let isApple: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            if isApple {
                content
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(palette.isDark ? Color.white : .black)
                    .foregroundStyle(palette.isDark ? Color.black : .white)
            } else {
                content
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .foregroundStyle(palette.textPrimary)
            }
        } else {
            content
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(isApple ? palette.interactive : palette.surfaceElevated)
                .foregroundStyle(isApple ? palette.onInteractive : palette.textPrimary)
        }
    }
}

private struct AuthPrimaryGlass: ViewModifier {
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isEnabled) private var enabled

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(enabled ? palette.interactive : palette.surfaceElevated)
                .foregroundStyle(enabled ? palette.onInteractive : palette.textPrimary)
        } else {
            content.buttonStyle(PrimaryActionStyle())
        }
    }
}

private struct AuthFieldSurface: ViewModifier {
    let palette: ReaderPalette
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .padding(Theme.Spacing.lg)
            .frame(minHeight: 56)
            .foregroundStyle(palette.textPrimary)
            .background(palette.surface.opacity(0.34), in: Theme.Shape.control)
            .readerControlSurface(in: Theme.Shape.control)
            .overlay {
                Theme.Shape.control.strokeBorder(
                    focused ? palette.interactive : palette.divider, lineWidth: focused ? 1.5 : 1
                )
                .allowsHitTesting(false)
            }
    }
}

struct AuthErrorBanner: View {
    @Environment(\.readerPalette) private var palette
    let message: String

    var body: some View {
        Text(LocalizedStringKey(AuthFailureMessage.local(message).rawValue))
            .appFont(.footnote)
            .foregroundStyle(palette.destructive)
            .multilineTextAlignment(.center)
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity)
            .background(palette.surface)
            .clipShape(Theme.Shape.control)
    }
}

/// Terms acceptance and a separate Privacy Policy notice shown on
/// the method chooser and the email sign-up screen. Terms of Use and Privacy
/// Policy are tappable links that open the public policy pages.
private struct LegalText: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    let termsURL: URL?
    let privacyURL: URL?

    var body: some View {
        if let terms = termsURL, let privacy = privacyURL {
            legalLine(terms: terms, privacy: privacy)
        }
    }

    private func legalLine(terms: URL, privacy: URL) -> some View {
        let template = String(format: AppLocalization.string("By continuing, you agree to our %1$@. Read our %2$@.", locale: locale), locale: locale, "\u{E000}", "\u{E001}")
        var text = AttributedString()
        for character in template {
            let isTerms = character == "\u{E000}"
            let isPrivacy = character == "\u{E001}"
            var part = AttributedString(isTerms ? AppLocalization.string("Terms of Use", locale: locale) : isPrivacy ? AppLocalization.string("Privacy Policy", locale: locale) : String(character))
            part.foregroundColor = isTerms || isPrivacy ? palette.interactive : palette.textSecondary
            if isTerms { part.link = terms }
            if isPrivacy { part.link = privacy }
            text += part
        }
        return Text(text)
            .accessibilityIdentifier("signin.legal")
            .appFont(.caption)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

#Preview {
    SignInView(
        onAuthenticated: {},
        onDismiss: {}
    )
}

private struct GoogleBrandMark: View {
    var body: some View {
        Image("GoogleG")
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}
