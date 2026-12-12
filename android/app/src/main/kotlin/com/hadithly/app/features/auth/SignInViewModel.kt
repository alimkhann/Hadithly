package com.hadithly.app.features.auth

import com.clerk.api.Clerk
import com.clerk.api.auth.HostedAuthMode
import com.clerk.api.auth.types.VerificationType
import com.clerk.api.hostedauth.HostedAuthCancellationException
import com.clerk.api.network.serialization.ClerkResult
import com.clerk.api.network.serialization.errorMessage
import com.clerk.api.network.serialization.flatMap
import com.clerk.api.network.serialization.onFailure
import com.clerk.api.network.serialization.onSuccess
import com.clerk.api.signin.SignIn
import com.clerk.api.signin.resetPassword
import com.clerk.api.signin.sendCode
import com.clerk.api.signin.sendResetPasswordCode
import com.clerk.api.signin.verifyCode
import com.clerk.api.signup.SignUp
import com.clerk.api.signup.sendCode
import com.clerk.api.signup.verifyCode
import com.hadithly.app.core.session.currentLibrarySession
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

internal enum class AuthFailureMessage(val source: String) {
    ACTION("This action could not be completed. Please try again."),
    PASSWORD("The password is incorrect. Try again or reset it."),
    CODE("That code is incorrect. Try again."),
    EXPIRED("This code has expired. Request a new one."),
    LONGER("Use a longer password."),
    STRONGER("Choose a stronger password."),
    BREACHED("Choose a different password. This one appears in a data breach."),
    EXISTING("An account already uses that email or username. Try signing in."),
    RATE("Too many attempts. Wait a moment and try again."),
    CONNECTION("Check your connection and try again."),
    SESSION("This session expired. Please start again."),
    STEP("Another sign-in step is required. Use another sign-in method."),
    MISSING("No account found for that identifier. Create an account first."),
    USED("This code was already used. Please request a new one."),
    MISMATCH("Passwords do not match.");

    companion object {
        fun select(code: String?, status: Int? = null, network: Boolean = false): AuthFailureMessage {
            if (status == 429) return RATE
            return when (code) {
                "form_password_incorrect" -> PASSWORD
                "form_code_incorrect", "totp_incorrect_code" -> CODE
                "verification_expired" -> EXPIRED
                "form_password_length_too_short" -> LONGER
                "form_password_not_strong_enough" -> STRONGER
                "form_password_pwned" -> BREACHED
                "form_identifier_exists" -> EXISTING
                "form_identifier_not_found" -> MISSING
                "too_many_requests", "verification_code_too_many_requests", "verification_code_too_many_attempts" -> RATE
                else -> if (network) CONNECTION else ACTION
            }
        }
        fun from(failure: ClerkResult.Failure<com.clerk.api.network.model.error.ClerkErrorResponse>): AuthFailureMessage =
            select(failure.error?.errors?.firstOrNull()?.code, failure.code, failure.throwable is java.io.IOException)

        fun local(source: String): AuthFailureMessage = entries.firstOrNull { it.source == source } ?: when (source) {
            "The sign-up session expired. Please start again.", "The sign-in session expired. Please start again.", "The reset session expired. Please start again." -> SESSION
            "Sign-in needs another step. This flow is not fully supported yet.", "Sign-in needs another step. Please try again." -> STEP
            "No account found for that email. Create an account first." -> MISSING
            else -> ACTION
        }
    }
}

enum class SignInMode {
    METHODS,
    PASSWORD_SIGN_IN,
    SIGN_UP,
    EMAIL_ENTRY,
    CODE_ENTRY,
    FORGOT_PASSWORD_ENTRY,
    RESET_PASSWORD,
}

data class SignInUiState(
    val mode: SignInMode = SignInMode.METHODS,
    val identifier: String = "",
    val email: String = "",
    val password: String = "",
    val confirmPassword: String = "",
    val newPassword: String = "",
    val code: String = "",
    val isSignUp: Boolean = false,
    val isBusy: Boolean = false,
    val errorMessage: String? = null,
    val completedSessionId: String? = null,
    val completedCreation: Boolean? = null,
)

class SignInViewModel(
    private val scope: CoroutineScope,
    private val currentSessionId: () -> String? = { currentLibrarySession()?.id }
) {
    private val _state = MutableStateFlow(SignInUiState())
    val state: StateFlow<SignInUiState> = _state
    private var recoveryId: String? = null

    fun consumeCompletion(): Boolean {
        val completed = _state.value.completedSessionId ?: return false
        val active = currentSessionId() == completed
        _state.value =
            if (active) {
                SignInUiState()
            } else {
                SignInUiState(
                    errorMessage = AuthFailureMessage.SESSION.source
                )
            }
        return active
    }

    fun setIdentifier(identifier: String) =
        _state.update { it.copy(identifier = identifier, errorMessage = null) }

    fun setEmail(email: String) = _state.update { it.copy(email = email, errorMessage = null) }

    fun setPassword(password: String) =
        _state.update { it.copy(password = password, errorMessage = null) }

    fun setConfirmPassword(password: String) =
        _state.update { it.copy(confirmPassword = password, errorMessage = null) }

    fun setNewPassword(password: String) =
        _state.update { it.copy(newPassword = password, errorMessage = null) }

    fun setCode(code: String) =
        _state.update { it.copy(code = code.filter(Char::isDigit).take(6), errorMessage = null) }

    internal fun seedPreview(mode: SignInMode) {
        check(com.hadithly.app.BuildConfig.DEBUG)
        _state.value = SignInUiState(mode = mode,
            email = if (mode == SignInMode.CODE_ENTRY || mode == SignInMode.RESET_PASSWORD) "reader@example.org" else "",
            isSignUp = mode == SignInMode.CODE_ENTRY || mode == SignInMode.SIGN_UP)
    }

    fun showPasswordSignIn() =
        _state.update {
            it.copy(
                mode = SignInMode.PASSWORD_SIGN_IN,
                identifier = "",
                password = "",
                errorMessage = null,
            )
        }

    fun showSignUp() =
        _state.update {
            it.copy(
                mode = SignInMode.SIGN_UP,
                email = "",
                password = "",
                confirmPassword = "",
                errorMessage = null,
            )
        }

    fun showEmailEntry() = _state.update { it.copy(mode = SignInMode.EMAIL_ENTRY, errorMessage = null) }

    fun showForgotPassword() =
        _state.update { it.copy(mode = SignInMode.FORGOT_PASSWORD_ENTRY, errorMessage = null) }

    fun goBack() {
        recoveryId = null
        _state.update { state ->
            val destination = when (state.mode) {
                SignInMode.CODE_ENTRY -> if (state.isSignUp) SignInMode.SIGN_UP else SignInMode.EMAIL_ENTRY
                SignInMode.FORGOT_PASSWORD_ENTRY -> SignInMode.PASSWORD_SIGN_IN
                SignInMode.RESET_PASSWORD -> SignInMode.FORGOT_PASSWORD_ENTRY
                else -> SignInMode.METHODS
            }
            state.copy(mode = destination, errorMessage = null, code = "", newPassword = "")
        }
    }

    fun backToMethods() =
        _state.update {
            it.copy(
                mode = SignInMode.METHODS,
                identifier = "",
                email = "",
                password = "",
                confirmPassword = "",
                newPassword = "",
                code = "",
                errorMessage = null,
            )
        }

    fun signInWithGoogle() {
        if (_state.value.isBusy) return
        _state.update { it.copy(isBusy = true, errorMessage = null) }
        scope.launch {
            Clerk.auth.startHostedAuth(HostedAuthMode.SIGN_IN)
                .onSuccess { session -> finishActivation(session.id, created = null) }
                .onFailure { failure ->
                    val cancelled = failure.throwable is HostedAuthCancellationException
                    finishHostedFailure(if (cancelled) null else AuthFailureMessage.from(failure))
                }
        }
    }

    internal fun finishHostedFailure(error: AuthFailureMessage?) {
        _state.value = SignInUiState(errorMessage = error?.source)
    }

    fun signInWithPassword() {
        val current = _state.value
        val identifier = current.identifier.trim().lowercase()
        if (identifier.isEmpty() || current.password.isEmpty()) return
        scope.launch {
            _state.update { it.copy(isBusy = true, errorMessage = null) }
            Clerk.auth.signInWithPassword {
                this.identifier = identifier
                this.password = current.password
            }
                .onSuccess { signIn -> finishSignIn(signIn) }
                .onFailure { failure ->
                    _state.update {
                        if (failure.isAccountMissing()) {
                            it.copy(
                                isBusy = false,
                                errorMessage = "No account found for that identifier. Create an account first.",
                            )
                        } else {
                            it.copy(isBusy = false, errorMessage = AuthFailureMessage.from(failure).source)
                        }
                    }
                }
        }
    }

    fun submitSignUp() {
        val current = _state.value
        val email = current.email.trim().lowercase()
        if (email.isEmpty() || current.password.length < 8) return
        if (current.confirmPassword != current.password) {
            _state.update { it.copy(errorMessage = "Passwords do not match.") }
            return
        }
        scope.launch {
            _state.update { it.copy(isBusy = true, errorMessage = null) }
            createSignUp(email = email, password = current.password, username = generatedUsername(email))
        }
    }

    private fun createSignUp(email: String, password: String, username: String, retried: Boolean = false) {
        scope.launch {
            Clerk.auth.signUp {
                this.email = email
                this.username = username
                this.password = password
            }
                .flatMap { signUp -> signUp.sendCode { this.email = email } }
                .onSuccess {
                    _state.update { it.copy(isBusy = false, mode = SignInMode.CODE_ENTRY, isSignUp = true) }
                }
                .onFailure { failure ->
                    val usernameTaken = failure.errorMessage.contains("username", ignoreCase = true) &&
                        failure.errorMessage.contains("already", ignoreCase = true) ||
                        failure.errorMessage.contains("form_username_in_use", ignoreCase = true)
                    if (usernameTaken && !retried) {
                        createSignUp(
                            email = email,
                            password = password,
                            username = "$username${(100..999).random()}",
                            retried = true,
                        )
                    } else {
                        presentError(failure)
                    }
                }
        }
    }

    private fun generatedUsername(email: String): String {
        val base = email.substringBefore('@')
            .filter { it.isLetterOrDigit() }
            .lowercase()
            .take(24)
        return if (base.length >= 3) base else "reader${(100..999).random()}"
    }

    fun startEmailFlow() {
        val email = _state.value.email.trim().lowercase()
        scope.launch {
            _state.update { it.copy(isBusy = true, errorMessage = null) }
            Clerk.auth.signInWithOtp { this.email = email }
                .onSuccess {
                    _state.update { it.copy(isBusy = false, mode = SignInMode.CODE_ENTRY, isSignUp = false) }
                }
                .onFailure { failure ->
                    if (failure.isAccountMissing()) {
                        _state.update {
                            it.copy(
                                isBusy = false,
                                errorMessage = "No account found for that email. Create an account first.",
                            )
                        }
                    } else {
                        presentError(failure)
                    }
                }
            _state.update { it.copy(isBusy = false) }
        }
    }

    fun startPasswordReset() {
        val email = _state.value.email.trim().lowercase()
        if (email.isEmpty()) return
        scope.launch {
            _state.update { it.copy(isBusy = true, errorMessage = null) }
            Clerk.auth.signIn { this.email = email }
                .flatMap { signIn -> signIn.sendResetPasswordCode { this.email = email } }
                .onSuccess { prepared ->
                    recoveryId = prepared.id
                    _state.update {
                        it.copy(
                            isBusy = false,
                            mode = SignInMode.RESET_PASSWORD,
                            code = "",
                            newPassword = ""
                        )
                    }
                }
                .onFailure(::presentError)
        }
    }

    fun submitPasswordReset() {
        val current = _state.value
        if (current.code.length < 6 || current.newPassword.length < 8) return
        scope.launch {
            _state.update { it.copy(isBusy = true, errorMessage = null) }
            val signIn = Clerk.auth.currentSignIn
            if (signIn == null || signIn.id != recoveryId) {
                _state.update {
                    it.copy(isBusy = false, errorMessage = AuthFailureMessage.SESSION.source)
                }
                return@launch
            }
            when (signIn.status) {
                SignIn.Status.NEEDS_FIRST_FACTOR -> signIn.verifyCode(current.code)
                    .onSuccess { resetVerifiedPassword(it, current.newPassword) }
                    .onFailure(::presentError)
                SignIn.Status.NEEDS_NEW_PASSWORD -> resetVerifiedPassword(
                    signIn,
                    current.newPassword
                )
                else -> _state.update { it.copy(errorMessage = AuthFailureMessage.STEP.source) }
            }
            _state.update { it.copy(isBusy = false) }
        }
    }

    private suspend fun resetVerifiedPassword(attempt: SignIn, password: String) {
        if (attempt.id != recoveryId || Clerk.auth.currentSignIn?.id != recoveryId) {
            _state.update { it.copy(errorMessage = AuthFailureMessage.SESSION.source) }
            return
        }
        if (attempt.status != SignIn.Status.NEEDS_NEW_PASSWORD) {
            _state.update { it.copy(errorMessage = AuthFailureMessage.STEP.source) }
            return
        }
        attempt.resetPassword(password)
            .onSuccess { finishSignIn(it) }
            .onFailure(::presentError)
    }

    fun submitCode() {
        val current = _state.value
        val code = current.code
        if (code.length < 6) return
        scope.launch {
            _state.update { it.copy(isBusy = true, errorMessage = null) }
            if (current.isSignUp) {
                val signUp = Clerk.auth.currentSignUp
                if (signUp == null) {
                    _state.update {
                        it.copy(isBusy = false, errorMessage = "The sign-up session expired. Please start again.")
                    }
                    return@launch
                }
                signUp.verifyCode(code, VerificationType.EMAIL)
                    .onSuccess { updated ->
                        if (updated.status == SignUp.Status.COMPLETE) {
                            setActiveAndFinish(updated.createdSessionId, created = true)
                        } else {
                            _state.update {
                                it.copy(isBusy = false, errorMessage = "Sign-up could not be completed. Please try again.")
                            }
                        }
                    }
                    .onFailure { failure ->
                        if (failure.isAlreadyVerified()) {
                            handleAlreadyVerified(isSignUp = true)
                        } else {
                            presentError(failure)
                        }
                    }
            } else {
                val signIn = Clerk.auth.currentSignIn
                if (signIn == null) {
                    _state.update {
                        it.copy(isBusy = false, errorMessage = "The sign-in session expired. Please start again.")
                    }
                    return@launch
                }
                signIn.verifyCode(code)
                    .onSuccess { finishSignIn(it) }
                    .onFailure { failure ->
                        if (failure.isAlreadyVerified()) {
                            handleAlreadyVerified(isSignUp = false)
                        } else {
                            presentError(failure)
                        }
                    }
            }
            _state.update { it.copy(isBusy = false) }
        }
    }

    fun resendCode() {
        val email = _state.value.email.trim().lowercase()
        scope.launch {
            _state.update { it.copy(isBusy = true, errorMessage = null) }
            if (_state.value.isSignUp) {
                Clerk.auth.currentSignUp?.sendCode { this.email = email }
                    ?.onFailure(::presentError)
            } else {
                Clerk.auth.currentSignIn?.sendCode { this.email = email }
                    ?.onFailure(::presentError)
            }
            _state.update { it.copy(isBusy = false) }
        }
    }

    private suspend fun finishSignIn(signIn: SignIn) {
        if (signIn.status == SignIn.Status.COMPLETE) {
            setActiveAndFinish(signIn.createdSessionId)
        } else {
            _state.update {
                it.copy(isBusy = false, errorMessage = "Sign-in needs another step. Please try again.")
            }
        }
    }

    private suspend fun setActiveAndFinish(createdSessionId: String?, created: Boolean = false) {
        if (createdSessionId == null || currentSessionId() != null) {
            finishActivation(createdSessionId, created)
            return
        }
        Clerk.auth.setActive(sessionId = createdSessionId)
            .onSuccess { finishActivation(createdSessionId, created) }
            .onFailure(::presentError)
    }

    internal fun finishActivation(sessionId: String?, created: Boolean?) {
        _state.value = if (sessionId != null && sessionId == currentSessionId()) {
            SignInUiState(completedSessionId = sessionId, completedCreation = created)
        } else {
            SignInUiState(errorMessage = AuthFailureMessage.SESSION.source)
        }
    }

    private suspend fun handleAlreadyVerified(isSignUp: Boolean) {
        if (isSignUp) {
            val signUp = Clerk.auth.currentSignUp
            if (signUp?.status == SignUp.Status.COMPLETE) {
                setActiveAndFinish(signUp.createdSessionId, created = true)
                return
            }
        } else {
            val signIn = Clerk.auth.currentSignIn
            if (signIn?.status == SignIn.Status.COMPLETE) {
                setActiveAndFinish(signIn.createdSessionId)
                return
            }
        }
        _state.update {
            it.copy(isBusy = false, errorMessage = "This code was already used. Please request a new one.")
        }
    }

    private fun presentError(failure: ClerkResult.Failure<com.clerk.api.network.model.error.ClerkErrorResponse>) {
        _state.update { it.copy(isBusy = false, errorMessage = AuthFailureMessage.from(failure).source) }
    }

    private fun ClerkResult.Failure<com.clerk.api.network.model.error.ClerkErrorResponse>.isAccountMissing(): Boolean =
        errorMessage.contains("not found", ignoreCase = true) ||
            errorMessage.contains("form_identifier_not_found", ignoreCase = true) ||
            errorMessage.contains("couldn't find", ignoreCase = true) ||
            errorMessage.contains("could not find", ignoreCase = true) ||
            errorMessage.contains("doesn't exist", ignoreCase = true)

    private fun ClerkResult.Failure<com.clerk.api.network.model.error.ClerkErrorResponse>.isAlreadyVerified(): Boolean =
        errorMessage.contains("verification_already_verified", ignoreCase = true) ||
            errorMessage.contains("already verified", ignoreCase = true)
}
