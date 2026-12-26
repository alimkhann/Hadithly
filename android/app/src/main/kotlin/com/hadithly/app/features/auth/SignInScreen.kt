package com.hadithly.app.features.auth

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonColors
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.hadithly.app.BuildConfig
import com.hadithly.app.R
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeOpacity
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.PrimaryAction
import com.hadithly.app.core.theme.SemanticInk
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.WadiBackdrop
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.onboarding.AccountBooks
import com.hadithly.app.features.onboarding.IntroHeading
import com.hadithly.app.features.onboarding.PreviewOnboardingCopy

@Composable
fun SignInScreen(
    onAuthenticated: () -> Unit,
    onDismiss: () -> Unit,
    initialSignUp: Boolean = false,
    onCreationResult: ((Boolean?) -> Unit)? = null,
    onAuthenticationFailure: (() -> Unit)? = null,
    previewMode: SignInMode? = null,
) {
    val scope = rememberCoroutineScope()
    val viewModel = remember(initialSignUp, previewMode) { SignInViewModel(scope) }
    val state by viewModel.state.collectAsStateWithLifecycle()
    val colors = LocalHadithlyColors.current
    val motionAllowed = com.hadithly.app.core.theme.rememberMotionAllowed()
    var ready by remember { mutableStateOf(false) }

    androidx.compose.runtime.LaunchedEffect(initialSignUp, previewMode) {
        if (BuildConfig.DEBUG && previewMode != null) viewModel.seedPreview(previewMode)
        else if (initialSignUp) viewModel.showSignUp()
        ready = true
    }

    androidx.compose.runtime.LaunchedEffect(state.errorMessage) {
        if (state.errorMessage != null) onAuthenticationFailure?.invoke()
    }

    androidx.compose.runtime.LaunchedEffect(state.completedSessionId) {
        val creation = state.completedCreation
        if (state.completedSessionId != null && viewModel.consumeCompletion()) {
            onCreationResult?.invoke(creation)
            onAuthenticated()
        }
    }

    BackHandler { if (state.mode == SignInMode.METHODS || state.isBusy) onDismiss() else viewModel.goBack() }
    Box(Modifier.fillMaxSize().pointerInput(Unit) {
        awaitPointerEventScope { while (true) awaitPointerEvent() }
    }) {
        WadiBackdrop()
        Column(
            Modifier.align(
                Alignment.Center
            ).widthIn(
                max = 620.dp
            ).fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding()
        ) {
            Box(
                Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp),
                contentAlignment = Alignment.Center
            ) {
                if (state.mode ==
                    SignInMode.METHODS
                ) {
                    Text(
                        stringResource(R.string.la2_sign_in),
                        style = ChromeType.section,
                        color = colors.textPrimary
                    )
                }
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    if (state.mode != SignInMode.METHODS) {
                        TextButton(
                            onClick = viewModel::goBack,
                            enabled = !state.isBusy,
                            modifier = Modifier.testTag("signin.back")
                        ) {
                            Text(nativeText("Back"), color = colors.textSecondary)
                        }
                    }
                    Spacer(Modifier.weight(1f))
                    IconButton(
                        onClick = onDismiss,
                        modifier = Modifier.size(
                            46.dp
                        ).wadiGlass(ChromeShapes.pill).testTag("signin.close")
                    ) {
                        Icon(Icons.Filled.Close, nativeText("Close"), tint = colors.textPrimary)
                    }
                }
            }
            if (ready) AnimatedContent(targetState = state, contentKey = { it.mode }, label = "authentication step",
                modifier = Modifier.weight(1f), transitionSpec = {
                    fadeIn(tween(if (motionAllowed) com.hadithly.app.core.theme.InterfaceMotion.STEP else 0)) togetherWith
                        fadeOut(tween(if (motionAllowed) com.hadithly.app.core.theme.InterfaceMotion.QUICK else 0))
                }) { ui ->
                BoxWithConstraints(Modifier.fillMaxSize().testTag("signin.screen.${ui.mode.name.lowercase()}")) {
                    val viewport = maxHeight
                    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState())) {
                        when (ui.mode) {
                            SignInMode.METHODS -> MethodsScreen(
                                state = ui,
                                modifier = Modifier.heightIn(min = viewport),
                                onGoogle = { viewModel.signInWithGoogle() },
                            )
                            SignInMode.PASSWORD_SIGN_IN -> PasswordSignInScreen(
                                state = ui,
                                modifier = Modifier.heightIn(min = viewport),
                                onIdentifierChanged = { viewModel.setIdentifier(it) },
                                onPasswordChanged = { viewModel.setPassword(it) },
                                onSignIn = { viewModel.signInWithPassword() },
                                onForgotPassword = { viewModel.showForgotPassword() },
                                onUseCode = { viewModel.showEmailEntry() },
                            )
                            SignInMode.SIGN_UP -> SignUpScreen(
                                state = ui,
                                modifier = Modifier.heightIn(min = viewport),
                                onEmailChanged = { viewModel.setEmail(it) },
                                onPasswordChanged = { viewModel.setPassword(it) },
                                onConfirmPasswordChanged = { viewModel.setConfirmPassword(it) },
                                onSubmit = { viewModel.submitSignUp() },
                            )
                            SignInMode.EMAIL_ENTRY -> EmailEntryScreen(
                                state = ui,
                                modifier = Modifier.heightIn(min = viewport),
                                onEmailChanged = { viewModel.setEmail(it) },
                                onSendCode = { viewModel.startEmailFlow() },
                            )
                            SignInMode.CODE_ENTRY -> CodeEntryScreen(
                                state = ui,
                                modifier = Modifier.heightIn(min = viewport),
                                onCodeChanged = { viewModel.setCode(it) },
                                onVerify = { viewModel.submitCode() },
                                onResend = { viewModel.resendCode() },
                                onBack = { viewModel.backToMethods() },
                            )
                            SignInMode.FORGOT_PASSWORD_ENTRY -> ForgotPasswordScreen(
                                state = ui,
                                modifier = Modifier.heightIn(min = viewport),
                                onEmailChanged = { viewModel.setEmail(it) },
                                onSendCode = { viewModel.startPasswordReset() },
                            )
                            SignInMode.RESET_PASSWORD -> ResetPasswordScreen(
                                state = ui,
                                modifier = Modifier.heightIn(min = viewport),
                                onCodeChanged = { viewModel.setCode(it) },
                                onNewPasswordChanged = { viewModel.setNewPassword(it) },
                                onSubmit = { viewModel.submitPasswordReset() },
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun AuthHeader(title: String, subtitle: String) {
    val colors = LocalHadithlyColors.current
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Text(
            text = nativeText(title),
            style = androidx.compose.material3.MaterialTheme.typography.headlineMedium,
            textAlign = TextAlign.Center,
            fontWeight = FontWeight.Bold,
            color = colors.textPrimary,
        )
        Text(
            text = nativeText(subtitle),
            style = ChromeType.body,
            color = colors.textSecondary,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .padding(top = Spacing.sm)
                .padding(horizontal = Spacing.sm),
        )
    }
}

@Composable
private fun MethodsScreen(
    state: SignInUiState,
    modifier: Modifier = Modifier,
    onGoogle: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val lastUsed = rememberLastUsedAuthProvider() == AuthProviderIdentity.GOOGLE
    val preferences by rememberApp().preferences.preferences.collectAsStateWithLifecycle()
    Column(
        modifier.fillMaxWidth().padding(horizontal = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        IntroHeading(
            nativeText("Sync bookmarks and notes across devices."),
            Modifier.fillMaxWidth().padding(top = 24.dp)
        )
        Spacer(Modifier.weight(1f))
        AccountBooks(Modifier.padding(vertical = 20.dp))
        Spacer(Modifier.weight(1f))
        ProviderButton(
            title = "Continue with Google",
            container = Color.Transparent,
            content = colors.textPrimary,
            busy = state.isBusy,
            googleMark = true,
            lastUsed = lastUsed,
            locale = preferences.uiLocale,
            onClick = onGoogle
        )
        state.errorMessage?.let { AuthErrorBanner(it, Modifier.padding(top = Spacing.lg)) }
        LegalLine(modifier = Modifier.padding(vertical = Spacing.xl))
    }
}

@Composable
private fun PasswordSignInScreen(
    state: SignInUiState,
    modifier: Modifier = Modifier,
    onIdentifierChanged: (String) -> Unit,
    onPasswordChanged: (String) -> Unit,
    onSignIn: () -> Unit,
    onForgotPassword: () -> Unit,
    onUseCode: () -> Unit,
) {
    val colors = LocalHadithlyColors.current
    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = Spacing.xl),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(modifier = Modifier.height(Spacing.xl))
        AuthHeader(title = "Continue with email", subtitle = "Sign in with your email or username.")

        Spacer(modifier = Modifier.height(Spacing.xl))

        AuthTextField(
            value = state.identifier,
            tag = "auth.field.identifier",
            onValueChange = onIdentifierChanged,
            placeholder = "Email or username",
            keyboardType = KeyboardType.Email,
            colors = colors,
        )

        Spacer(modifier = Modifier.height(Spacing.md))

        AuthTextField(
            value = state.password,
            tag = "auth.field.password",
            onValueChange = onPasswordChanged,
            placeholder = "Password",
            keyboardType = KeyboardType.Password,
            isPassword = true,
            colors = colors,
        )

        Spacer(modifier = Modifier.height(Spacing.lg))

        AccentButton(
            text = "Sign in",
            onClick = onSignIn,
            enabled = !state.isBusy && state.identifier.isNotBlank() && state.password.isNotEmpty(),
            busy = state.isBusy,
        )

        TextButton(onClick = onForgotPassword, enabled = !state.isBusy, modifier = Modifier.testTag("signin.forgot")) {
            Text(
                nativeText("Forgot password?"),
                color = colors.textSecondary,
                style = ChromeType.body
            )
        }
        TextButton(onClick = onUseCode, enabled = !state.isBusy, modifier = Modifier.testTag("signin.useCode")) {
            Text(
                nativeText("Sign in with a code instead"),
                color = colors.accent,
                style = ChromeType.label
            )
        }

        state.errorMessage?.let { message ->
            AuthErrorBanner(message = message, modifier = Modifier.padding(top = Spacing.lg))
        }

        Spacer(modifier = Modifier.weight(1f))
    }
}

@Composable
private fun SignUpScreen(
    state: SignInUiState,
    modifier: Modifier = Modifier,
    onEmailChanged: (String) -> Unit,
    onPasswordChanged: (String) -> Unit,
    onConfirmPasswordChanged: (String) -> Unit,
    onSubmit: () -> Unit,
) {
    val colors = LocalHadithlyColors.current
    val inputValid = state.email.isNotBlank() &&
        state.password.length >= 8 &&
        state.confirmPassword == state.password
    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = Spacing.xl),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(modifier = Modifier.height(Spacing.xl))
        AuthHeader(title = "Create your account", subtitle = "Carry your bookmarks and notes across devices.")

        Spacer(modifier = Modifier.height(Spacing.xl))

        AuthTextField(
            value = state.email,
            tag = "auth.field.email",
            onValueChange = onEmailChanged,
            placeholder = "you@example.com",
            label = "Email",
            keyboardType = KeyboardType.Email,
            colors = colors,
        )

        Spacer(modifier = Modifier.height(Spacing.md))

        AuthTextField(
            value = state.password,
            tag = "auth.field.password",
            onValueChange = onPasswordChanged,
            placeholder = "Password",
            keyboardType = KeyboardType.Password,
            isPassword = true,
            colors = colors,
        )

        Spacer(modifier = Modifier.height(Spacing.md))

        AuthTextField(
            value = state.confirmPassword,
            tag = "auth.field.confirmPassword",
            onValueChange = onConfirmPasswordChanged,
            placeholder = "Repeat password",
            keyboardType = KeyboardType.Password,
            isPassword = true,
            colors = colors,
        )

        if (state.confirmPassword.isNotEmpty() && state.confirmPassword != state.password) {
            Text(
                text = nativeText("Passwords do not match."),
                style = ChromeType.label,
                color = colors.destructive,
                modifier = Modifier.padding(top = Spacing.sm),
            )
        }

        Spacer(modifier = Modifier.height(Spacing.lg))

        AccentButton(
            text = "Create account",
            onClick = onSubmit,
            enabled = !state.isBusy && inputValid,
            busy = state.isBusy,
        )

        LegalLine(modifier = Modifier.padding(top = Spacing.md))

        state.errorMessage?.let { message ->
            AuthErrorBanner(message = message, modifier = Modifier.padding(top = Spacing.lg))
        }

        Spacer(modifier = Modifier.height(Spacing.xl))
    }
}

@Composable
private fun EmailEntryScreen(
    state: SignInUiState,
    modifier: Modifier = Modifier,
    onEmailChanged: (String) -> Unit,
    onSendCode: () -> Unit,
) {
    val colors = LocalHadithlyColors.current
    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = Spacing.xl),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(modifier = Modifier.height(Spacing.xl))
        AuthHeader(title = "What's your email?", subtitle = "We'll send a six-digit sign-in code.")

        Spacer(modifier = Modifier.height(Spacing.xl))

        AuthTextField(
            value = state.email,
            tag = "auth.field.email",
            onValueChange = onEmailChanged,
            placeholder = "you@example.com",
            label = "Email",
            keyboardType = KeyboardType.Email,
            colors = colors,
        )

        Spacer(modifier = Modifier.height(Spacing.lg))

        AccentButton(
            text = "Send code",
            onClick = onSendCode,
            enabled = !state.isBusy && state.email.isNotBlank(),
            busy = state.isBusy,
        )

        state.errorMessage?.let { message ->
            AuthErrorBanner(message = message, modifier = Modifier.padding(top = Spacing.lg))
        }

        Spacer(modifier = Modifier.weight(1f))
    }
}

@Composable
private fun CodeEntryScreen(
    state: SignInUiState,
    modifier: Modifier = Modifier,
    onCodeChanged: (String) -> Unit,
    onVerify: () -> Unit,
    onResend: () -> Unit,
    onBack: () -> Unit,
) {
    val colors = LocalHadithlyColors.current
    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = Spacing.xl),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(modifier = Modifier.height(Spacing.xl))
        AuthHeader(title = "Check your email", subtitle = authEmailCodePrompt(state.email))

        Spacer(modifier = Modifier.height(Spacing.xl))

        AuthTextField(
            value = state.code,
            tag = "auth.field.code",
            onValueChange = onCodeChanged,
            placeholder = "000000",
            label = "Verification code",
            keyboardType = KeyboardType.NumberPassword,
            colors = colors,
        )

        Spacer(modifier = Modifier.height(Spacing.lg))

        AccentButton(
            text = "Verify",
            onClick = onVerify,
            enabled = !state.isBusy && state.code.length >= 6,
            busy = state.isBusy,
        )

        TextButton(onClick = onResend, enabled = !state.isBusy) {
            Text(nativeText("Resend code"), color = colors.accent, style = ChromeType.body)
        }
        TextButton(onClick = onBack, enabled = !state.isBusy) {
            Text(
                nativeText("Use a different email"),
                color = colors.textSecondary,
                style = ChromeType.body
            )
        }

        state.errorMessage?.let { message ->
            AuthErrorBanner(message = message, modifier = Modifier.padding(top = Spacing.lg))
        }

        Spacer(modifier = Modifier.weight(1f))
    }
}

@Composable
private fun ForgotPasswordScreen(
    state: SignInUiState,
    modifier: Modifier = Modifier,
    onEmailChanged: (String) -> Unit,
    onSendCode: () -> Unit,
) {
    val colors = LocalHadithlyColors.current
    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = Spacing.xl),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(modifier = Modifier.height(Spacing.xl))
        AuthHeader(title = "Reset your password", subtitle = "We'll send a code to your email address.")

        Spacer(modifier = Modifier.height(Spacing.xl))

        AuthTextField(
            value = state.email,
            tag = "auth.field.email",
            onValueChange = onEmailChanged,
            placeholder = "you@example.com",
            label = "Email",
            keyboardType = KeyboardType.Email,
            colors = colors,
        )

        Spacer(modifier = Modifier.height(Spacing.lg))

        AccentButton(
            text = "Send code",
            onClick = onSendCode,
            enabled = !state.isBusy && state.email.isNotBlank(),
            busy = state.isBusy,
        )

        state.errorMessage?.let { message ->
            AuthErrorBanner(message = message, modifier = Modifier.padding(top = Spacing.lg))
        }

        Spacer(modifier = Modifier.weight(1f))
    }
}

@Composable
private fun ResetPasswordScreen(
    state: SignInUiState,
    modifier: Modifier = Modifier,
    onCodeChanged: (String) -> Unit,
    onNewPasswordChanged: (String) -> Unit,
    onSubmit: () -> Unit,
) {
    val colors = LocalHadithlyColors.current
    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = Spacing.xl),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(modifier = Modifier.height(Spacing.xl))
        AuthHeader(
            title = "Choose a new password",
            subtitle = nativeText("Enter the code sent to %@ and your new password.", state.email),
        )

        Spacer(modifier = Modifier.height(Spacing.xl))

        AuthTextField(
            value = state.code,
            tag = "auth.field.code",
            onValueChange = onCodeChanged,
            placeholder = "000000",
            label = "Verification code",
            keyboardType = KeyboardType.NumberPassword,
            colors = colors,
        )

        Spacer(modifier = Modifier.height(Spacing.md))

        AuthTextField(
            value = state.newPassword,
            tag = "auth.field.newPassword",
            onValueChange = onNewPasswordChanged,
            placeholder = "New password",
            keyboardType = KeyboardType.Password,
            isPassword = true,
            colors = colors,
        )

        Spacer(modifier = Modifier.height(Spacing.lg))

        AccentButton(
            text = "Set new password",
            onClick = onSubmit,
            enabled = !state.isBusy && state.code.length >= 6 && state.newPassword.length >= 8,
            busy = state.isBusy,
        )

        state.errorMessage?.let { message ->
            AuthErrorBanner(message = message, modifier = Modifier.padding(top = Spacing.lg))
        }

        Spacer(modifier = Modifier.weight(1f))
    }
}

/**
 * "By continuing, you agree to our Terms of Use and Privacy Policy." shown on
 * the method chooser and the email sign-up screen. Terms of Use and Privacy
 * Policy are tappable links that open the public policy pages.
 */
@Composable
internal fun LegalLine(
    modifier: Modifier = Modifier,
    templateOverride: String? = null,
    termsOverride: String? = null,
    privacyOverride: String? = null
) {
    val colors = LocalHadithlyColors.current
    val termsUrl = BuildConfig.TERMS_OF_USE_URL
    val privacyUrl = BuildConfig.PRIVACY_POLICY_URL

    val templateResource = androidx.compose.ui.platform.LocalResources.current
    val template =
        templateOverride
            ?: templateResource.getString(
                com.hadithly.app.R.string.native_legal_placeholder,
                "\uE000",
                "\uE001"
            )
    val termsLabel = termsOverride ?: nativeText("Terms of Use")
    val privacyLabel = privacyOverride ?: nativeText("Privacy Policy")
    val annotated = remember(template, termsLabel, privacyLabel, termsUrl, privacyUrl, colors) {
        buildAnnotatedString {
            for (character in template) {
                when (character) {
                    '\uE000' -> withLink(
                        androidx.compose.ui.text.LinkAnnotation.Url(
                            termsUrl,
                            androidx.compose.ui.text.TextLinkStyles(
                                style = SpanStyle(color = colors.interactive)
                            )
                        )
                    ) {
                        append(termsLabel)
                    }
                    '\uE001' -> withLink(
                        androidx.compose.ui.text.LinkAnnotation.Url(
                            privacyUrl,
                            androidx.compose.ui.text.TextLinkStyles(
                                style = SpanStyle(color = colors.interactive)
                            )
                        )
                    ) {
                        append(privacyLabel)
                    }
                    else -> append(character)
                }
            }
        }
    }
    Text(
        annotated,
        color = colors.textSecondary,
        style = ChromeType.caption.copy(textAlign = TextAlign.Center),
        modifier = modifier.padding(horizontal = Spacing.sm).testTag("signin.legal")
    )
}

@Composable
private fun AuthTextField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    tag: String,
    keyboardType: KeyboardType,
    colors: com.hadithly.app.core.theme.HadithlyColors,
    isPassword: Boolean = false,
    label: String = placeholder,
) {
    val accessibleName = nativeText(label)
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        label = { Text(accessibleName, color = colors.textSecondary) },
        placeholder = if (placeholder != label) {
            { Text(nativeText(placeholder), color = colors.textSecondary) }
        } else {
            null
        },
        textStyle = if (tag == "auth.field.code") {
            androidx.compose.material3.MaterialTheme.typography.headlineSmall.copy(
                letterSpacing = 6.sp,
                textAlign = TextAlign.Center
            )
        } else {
            ChromeType.body
        },
        singleLine = true,
        visualTransformation = if (isPassword) {
            PasswordVisualTransformation()
        } else {
            androidx.compose.ui.text.input.VisualTransformation.None
        },
        keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
        shape = ChromeShapes.control,
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = colors.interactive,
            focusedContainerColor = colors.surface,
            unfocusedContainerColor = colors.surface,
            unfocusedBorderColor = colors.surfaceElevated,
            focusedTextColor = colors.textPrimary,
            unfocusedTextColor = colors.textPrimary,
            cursorColor = colors.interactive
        ),
        modifier = Modifier.fillMaxWidth().testTag(tag).semantics { contentDescription = accessibleName },
    )
}

@Composable
internal fun ProviderButton(
    title: String,
    container: Color,
    content: Color,
    busy: Boolean,
    googleMark: Boolean = false,
    lastUsed: Boolean = false,
    locale: String = "en",
    onClick: () -> Unit
) {
    Box(Modifier.fillMaxWidth()) {
        Button(
            onClick = onClick,
            enabled = !busy,
            shape = ChromeShapes.pill,
            colors = authButtonColors(container, content, busy),
            modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).wadiGlass(ChromeShapes.pill)
                .testTag("auth.provider.google")
                .lastUsedProviderSemantics(
                    if (lastUsed) PreviewOnboardingCopy.get("Last used", locale) else null
                )
        ) {
            if (busy) {
                CircularProgressIndicator(color = content, strokeWidth = 2.dp)
            } else {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(Spacing.md)
                ) {
                    if (googleMark) GoogleMark()
                    Text(
                        nativeText(title),
                        style = ChromeType.body,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
        }
        if (lastUsed) {
            LastUsedAuthBadge(
                locale,
                onboarding = false,
                modifier = Modifier.align(Alignment.TopEnd)
            )
        }
    }
}

@Composable
private fun GoogleMark() {
    Image(
        painter = painterResource(R.drawable.google_g),
        contentDescription = null,
        modifier = Modifier.size(20.dp)
    )
}

@Composable
private fun AccentButton(
    text: String,
    onClick: () -> Unit,
    enabled: Boolean = true,
    busy: Boolean = false,
) {
    PrimaryAction(nativeText(text), onClick, enabled = enabled, busy = busy)
}

@Composable
private fun authButtonColors(container: Color, content: Color, busy: Boolean): ButtonColors {
    val colors = ButtonDefaults.buttonColors(containerColor = container, contentColor = content)
    return if (busy) {
        colors.copy(disabledContainerColor = container, disabledContentColor = content)
    } else {
        colors
    }
}

@Composable
internal fun AuthErrorBanner(message: String, modifier: Modifier = Modifier) {
    val ink = SemanticInk.error.on(LocalHadithlyColors.current.background)
    Text(
        text = nativeText(AuthFailureMessage.local(message).source),
        color = ink,
        style = ChromeType.label,
        textAlign = TextAlign.Center,
        modifier = modifier
            .fillMaxWidth()
            .background(ink.copy(alpha = ChromeOpacity.ERROR_FILL), ChromeShapes.control)
            .padding(vertical = Spacing.md, horizontal = Spacing.md)
    )
}

@Composable
internal fun authEmailCodePrompt(email: String): String = nativeText("Enter the code we sent to %@.", email)
