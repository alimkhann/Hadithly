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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonColors
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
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
import com.hadithly.app.core.theme.EntryArtworkBackdrop
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.hadithly.app.BuildConfig
import com.hadithly.app.R
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeOpacity
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.SemanticInk
import com.hadithly.app.core.theme.Spacing
/**
 * Custom sign-in flow (no Clerk hosted UI): Google via the system browser,
 * email + password for standard accounts, and email-code fallback. Sign-up
 * asks for an email and password only; a username is generated from the
 * email address and can be changed in Settings. Every method ends in
 * onAuthenticated, which runs the post-sign-in sync and dismisses. Mirrors
 * iOS SignInView.
 */
@Composable
fun SignInScreen(
    onAuthenticated: () -> Unit,
    onDismiss: () -> Unit,
    initialSignUp: Boolean = false,
    onCreationResult: ((Boolean?) -> Unit)? = null,
    onAuthenticationFailure: (() -> Unit)? = null,
    previewMode: SignInMode? = null,
) {
    val viewModel: SignInViewModel = viewModel()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val colors = LocalHadithlyColors.current
    val motionAllowed = com.hadithly.app.core.theme.rememberMotionAllowed()
    var ready by remember { mutableStateOf(false) }

    androidx.compose.runtime.LaunchedEffect(initialSignUp, previewMode) {
        viewModel.resetForPresentation()
        if (BuildConfig.DEBUG && previewMode != null) viewModel.seedPreview(previewMode)
        else if (initialSignUp) viewModel.showSignUp()
        ready = true
    }

    androidx.compose.runtime.LaunchedEffect(state.errorMessage) {
        if (state.errorMessage != null) onAuthenticationFailure?.invoke()
    }

    // Flow completion: the custom email flow reports completion directly.
    if (state.flowComplete) {
        onCreationResult?.invoke(state.completedCreation)
        viewModel.consumeCompletion()
        onAuthenticated()
    }

    BackHandler { if (state.mode == SignInMode.METHODS || state.isBusy) onDismiss() else viewModel.goBack() }
    Box(Modifier.fillMaxSize().pointerInput(Unit) {
        // Own the full screen's hit path, including blank form space.
        awaitPointerEventScope { while (true) awaitPointerEvent() }
    }) {
        EntryArtworkBackdrop()
        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding()) {
            Row(Modifier.fillMaxWidth().padding(horizontal = Spacing.sm), verticalAlignment = Alignment.CenterVertically) {
                if (state.mode != SignInMode.METHODS) {
                    TextButton(onClick = viewModel::goBack, enabled = !state.isBusy, modifier = Modifier.testTag("signin.back")) { Text(nativeText("Back"), color = colors.textSecondary) }
                }
                Spacer(Modifier.weight(1f))
                TextButton(onClick = onDismiss, modifier = Modifier.testTag("signin.close")) { Text(nativeText("Close"), color = colors.textSecondary) }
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
                                onPasswordSignIn = { viewModel.showPasswordSignIn() },
                                onSignUp = { viewModel.showSignUp() },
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
    onGoogle: () -> Unit,
    onPasswordSignIn: () -> Unit,
    onSignUp: () -> Unit,
) {
    val colors = LocalHadithlyColors.current
    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = Spacing.xl),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(Modifier.height(Spacing.xxl))
        Text(
            nativeText("Welcome back"),
            style = androidx.compose.material3.MaterialTheme.typography.headlineLarge,
            fontWeight = FontWeight.Bold,
            color = colors.textPrimary,
            modifier = Modifier.fillMaxWidth()
        )
        Spacer(Modifier.height(Spacing.sm))
        Text(
            nativeText("Sync bookmarks and notes across devices."),
            style = ChromeType.body,
            color = colors.textSecondary,
            modifier = Modifier.fillMaxWidth()
        )
        Spacer(Modifier.height(Spacing.xxl))
        AccentButton(text = "Continue with email", onClick = onPasswordSignIn, enabled = !state.isBusy)
        TextButton(
            onClick = onSignUp,
            enabled = !state.isBusy,
            modifier = Modifier.fillMaxWidth().testTag("signin.createAccount")
        ) {
            Text(nativeText("Create account"), color = colors.textPrimary, style = ChromeType.body)
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Spacing.md),
            modifier = Modifier.padding(vertical = Spacing.xl)
        ) {
            Box(Modifier.weight(1f).height(1.dp).background(colors.divider))
            Text(nativeText("or"), style = ChromeType.label, color = colors.textSecondary)
            Box(Modifier.weight(1f).height(1.dp).background(colors.divider))
        }
        ProviderButton(
            title = "Continue with Google",
            container = colors.surfaceElevated,
            content = colors.textPrimary,
            busy = state.isBusy,
            googleMark = true,
            onClick = onGoogle
        )
        Text(
            nativeText("Google sign-in opens in your browser and returns here."),
            style = ChromeType.caption,
            color = colors.textSecondary,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(top = Spacing.md)
        )
        Spacer(Modifier.weight(1f))
        LegalLine(modifier = Modifier.padding(vertical = Spacing.xl))

        state.errorMessage?.let { message ->
            AuthErrorBanner(message = message, modifier = Modifier.padding(top = Spacing.lg))
        }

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
private fun LegalLine(modifier: Modifier = Modifier) {
    val colors = LocalHadithlyColors.current
    val termsUrl = BuildConfig.TERMS_OF_USE_URL
    val privacyUrl = BuildConfig.PRIVACY_POLICY_URL

    val templateResource = androidx.compose.ui.platform.LocalResources.current
    val template = templateResource.getString(com.hadithly.app.R.string.native_legal_placeholder, "\uE000", "\uE001")
    val termsLabel = nativeText("Terms of Use")
    val privacyLabel = nativeText("Privacy Policy")
    val annotated = remember(template, termsLabel, privacyLabel, termsUrl, privacyUrl, colors) {
        buildAnnotatedString {
            for (character in template) {
                when (character) {
                    '\uE000' -> withLink(androidx.compose.ui.text.LinkAnnotation.Url(termsUrl,
                        androidx.compose.ui.text.TextLinkStyles(style = SpanStyle(color = colors.interactive)))) { append(termsLabel) }
                    '\uE001' -> withLink(androidx.compose.ui.text.LinkAnnotation.Url(privacyUrl,
                        androidx.compose.ui.text.TextLinkStyles(style = SpanStyle(color = colors.interactive)))) { append(privacyLabel) }
                    else -> append(character)
                }
            }
        }
    }
    Text(annotated, color = colors.textSecondary,
        style = ChromeType.caption.copy(textAlign = TextAlign.Center),
        modifier = modifier.padding(horizontal = Spacing.sm).testTag("signin.legal"))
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
        } else null,
        textStyle = if (tag == "auth.field.code") {
            androidx.compose.material3.MaterialTheme.typography.headlineSmall.copy(letterSpacing = 6.sp, textAlign = TextAlign.Center)
        } else ChromeType.body,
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
            cursorColor = colors.interactive,
        ),
        modifier = Modifier.fillMaxWidth().testTag(tag).semantics { contentDescription = accessibleName },
    )
}

@Composable
private fun ProviderButton(
    title: String,
    container: Color,
    content: Color,
    busy: Boolean,
    googleMark: Boolean = false,
    onClick: () -> Unit,
) {
    Button(
        onClick = onClick,
        enabled = !busy,
        shape = ChromeShapes.control,
        colors = authButtonColors(container, content, busy),
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)
    ) {
        if (busy) {
            CircularProgressIndicator(color = content, strokeWidth = 2.dp)
        } else {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Spacing.md)
            ) {
                if (googleMark) GoogleMark()
                Text(nativeText(title), style = ChromeType.body, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

@Composable
private fun GoogleMark() {
    Image(painter = painterResource(R.drawable.google_g), contentDescription = null,
        modifier = Modifier.size(20.dp))
}

@Composable
private fun AccentButton(
    text: String,
    onClick: () -> Unit,
    enabled: Boolean = true,
    busy: Boolean = false,
) {
    val colors = LocalHadithlyColors.current
    Button(
        onClick = onClick,
        enabled = enabled,
        shape = ChromeShapes.control,
        colors = authButtonColors(colors.accent, colors.onInteractive, busy),
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)
    ) {
        if (busy) {
            CircularProgressIndicator(color = colors.onInteractive, strokeWidth = 2.dp)
        } else {
            Text(nativeText(text), style = ChromeType.body, fontWeight = FontWeight.SemiBold)
        }
    }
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
