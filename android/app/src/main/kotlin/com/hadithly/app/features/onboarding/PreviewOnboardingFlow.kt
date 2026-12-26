package com.hadithly.app.features.onboarding

import android.Manifest
import android.content.Intent
import android.content.res.Resources
import android.os.Build
import android.provider.Settings
import android.view.HapticFeedbackConstants
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedContentScope
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterExitState
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.app.NotificationManagerCompat
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.R
import com.hadithly.app.core.analytics.AnalyticsMetric
import com.hadithly.app.core.data.FirstReadingOrigin
import com.hadithly.app.core.data.FirstReadingResult
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.HadithlyWordmark
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalOnboardingGlassBackdrop
import com.hadithly.app.core.theme.LocalWadiFixtures
import com.hadithly.app.core.theme.WadiBackdrop
import com.hadithly.app.core.theme.WadiBackdropProfile
import com.hadithly.app.core.theme.dockBackdropLayer
import com.hadithly.app.core.theme.onboardingGlass
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.rememberOnboardingGlassBackdrop
import com.hadithly.app.features.activity.confirmPreviewReadingGoal
import com.hadithly.app.features.activity.finishPreviewReadingGoal
import com.hadithly.app.features.auth.AuthErrorBanner
import com.hadithly.app.features.auth.AuthProviderIdentity
import com.hadithly.app.features.auth.LastUsedAuthBadge
import com.hadithly.app.features.auth.SignInViewModel
import com.hadithly.app.features.auth.lastUsedProviderSemantics
import com.hadithly.app.features.auth.rememberLastUsedAuthProvider
import com.hadithly.app.features.reader.ReaderEntry
import com.hadithly.app.features.reader.ReaderOpenTarget
import java.util.UUID
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

internal enum class PreviewChapter(val metric: AnalyticsMetric) {
    Welcome(AnalyticsMetric.onboardingStepWelcomeViewed),
    Language(AnalyticsMetric.onboardingStepLanguageViewed),
    Intent(AnalyticsMetric.onboardingStepOrderedIntent),
    Source(AnalyticsMetric.onboardingStepOrderedSource),
    Theme(AnalyticsMetric.onboardingStepOrderedAppearance),
    Reading(AnalyticsMetric.onboardingStepDemoViewed),
    Daily(AnalyticsMetric.onboardingStepOrderedDailyGoal),
    Weekly(AnalyticsMetric.onboardingStepOrderedWeeklyGoal),
    Reminder(AnalyticsMetric.onboardingStepOrderedReminder),
    Account(AnalyticsMetric.onboardingStepEntryViewed)
}

@Composable
internal fun PreviewOnboardingFlow(
    selectedLanguage: String,
    onSelectLanguage: (String) -> Unit,
    onComplete: () -> Unit,
    ownerPreview: Boolean
) {
    val context = LocalContext.current
    val app = context.applicationContext as HadithlyApplication
    val pref = remember {
        val current = app.getSharedPreferences(
            if (ownerPreview) "onboarding.preview" else "onboarding.modern",
            0
        )
        if (!ownerPreview && !current.contains("legacyMigrated")) {
            val legacy = app.getSharedPreferences("onboarding", 0)
            val route = resumedOnboardingChapter(
                current.getString("route", null),
                legacy.getString("chapter", null),
                legacy.getInt("step", 0)
            )
            val visited = migrateLegacyOnboardingViews(legacy.getInt("visited.chapters", 0))
            // The old combined goal did not carry explicit weekly consent.
            app.getSharedPreferences(
                "reading.goal",
                0
            ).edit().remove("preview.explicitGoal").apply()
            current.edit().putBoolean("legacyMigrated", true).putString("route", route.name)
                .putBoolean("languageChosen", route.ordinal > PreviewChapter.Language.ordinal)
                .putStringSet("viewed", visited.map { it.name }.toSet()).apply()
        }
        current
    }
    val preferences by app.preferences.preferences.collectAsState()
    val isFixture = LocalWadiFixtures.current
    var route by rememberSaveable {
        mutableStateOf(resumedOnboardingChapter(pref.getString("route", null)))
    }
    var settled by rememberSaveable { mutableStateOf(route != PreviewChapter.Welcome) }
    var everSettled by rememberSaveable { mutableStateOf(settled) }
    val arrival = remember { Animatable(if (settled) 1.95f else 0f) }
    var intents by remember {
        mutableStateOf(pref.getStringSet("intents", emptySet()).orEmpty().toSet())
    }
    var referral by rememberSaveable { mutableStateOf(pref.getString("referral", null)) }
    var social by rememberSaveable { mutableStateOf(pref.getString("social", null)) }
    val requestId = remember {
        pref.getString("request", null)
            ?: UUID.randomUUID().toString().also { pref.edit().putString("request", it).apply() }
    }
    var auth by rememberSaveable { mutableStateOf(false) }
    var finishing by remember { mutableStateOf(false) }
    val uiScope = rememberCoroutineScope()
    // Reuse the actual Clerk hosted-auth model from the existing Android sign-in screen.
    val authModel = remember { SignInViewModel(uiScope) }
    val authState by authModel.state.collectAsState()
    val lastAuthProvider = rememberLastUsedAuthProvider()
    var denied by rememberSaveable { mutableStateOf(false) }
    var granted by remember {
        mutableStateOf(NotificationManagerCompat.from(context).areNotificationsEnabled())
    }
    var opened by remember { mutableStateOf<ReaderOpenTarget?>(null) }
    var firstReadingSeen by rememberSaveable { mutableStateOf(pref.getBoolean("demo.used", false)) }
    val motion = rememberMotionAllowed()
    LaunchedEffect(settled, route, motion) {
        if (route != PreviewChapter.Welcome || !motion) {
            arrival.snapTo(1.95f)
        } else if (settled && arrival.value < 1.95f) {
            arrival.animateTo(
                1.95f,
                tween(((1.95f - arrival.value) * 1000).toInt(), easing = LinearEasing)
            )
        }
    }
    val colors = LocalHadithlyColors.current
    val focus = LocalFocusManager.current
    val view = LocalView.current
    val systemLocales = remember { Resources.getSystem().configuration.locales }
    val localeList =
        remember(systemLocales) {
            (0 until systemLocales.size()).map { systemLocales[it].toLanguageTag() }
        }
    val region = remember(systemLocales) { systemLocales[0]?.country }
    var hints by remember {
        mutableStateOf(PreviewLanguagePolicy.cachedSuggestions(context, localeList, region))
    }
    fun applyLanguage(code: String) {
        onSelectLanguage(code)
        app.preferences.setTranslationLocale(code)
        app.preferences.setVisibility(arabic = true, translation = code != "ar")
    }
    fun select(code: String) {
        if (route != PreviewChapter.Language) return
        pref.edit().putString("chosenLocale", code).putBoolean("languageChosen", true).apply()
        applyLanguage(code)
    }
    LaunchedEffect(Unit) {
        pref.getString("chosenLocale", null)?.takeIf { preview ->
            PreviewLanguagePolicy.languages.any { it.code == preview }
        }?.let { code -> if (selectedLanguage != code) onSelectLanguage(code) }
        val resolved = PreviewLanguagePolicy.lookup(localeList, region, context)
        hints = resolved
        if (!pref.getBoolean("languageChosen", false) && route == PreviewChapter.Welcome) {
            resolved.firstOrNull()?.let { code ->
                applyLanguage(code)
            }
        }
    }
    fun navigate(next: PreviewChapter) {
        if (next == route) return
        focus.clearFocus(force = true)
        pref.edit().putString("route", next.name).apply()
        if (next == PreviewChapter.Welcome) settled = everSettled
        route = next
    }
    fun back() {
        if (route != PreviewChapter.Welcome) {
            view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            navigate(PreviewChapter.entries[route.ordinal - 1])
        }
    }
    fun finish(metric: AnalyticsMetric) {
        finishPreviewReadingGoal(
            context,
            guest = metric == AnalyticsMetric.onboardingCompletedGuest && !isFixture,
            account = metric != AnalyticsMetric.onboardingCompletedGuest && !isFixture
        )
        app.analytics.completeOnboarding(metric)
        onComplete()
        pref.edit().clear().apply()
        if (!ownerPreview) app.getSharedPreferences("onboarding", 0).edit().clear().apply()
    }
    fun accepted() {
        granted = true
        app.settings.consumeOnboardingNotificationPrompt(currentLibrarySession()?.subject)
        app.session.acceptOnboardingNotificationGrant()
        if (route == PreviewChapter.Reminder) navigate(PreviewChapter.Account)
    }
    val permission =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { allowed ->
            if (allowed) accepted() else denied = true
        }
    val settings =
        rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) {
            if (NotificationManagerCompat.from(context).areNotificationsEnabled()) {
                accepted()
            } else {
                denied = true
            }
        }
    fun ask() {
        when {
            granted || NotificationManagerCompat.from(
                context
            ).areNotificationsEnabled() -> accepted()
            !denied && Build.VERSION.SDK_INT >= 33 -> permission.launch(
                Manifest.permission.POST_NOTIFICATIONS
            )
            else -> settings.launch(
                Intent(
                    Settings.ACTION_APP_NOTIFICATION_SETTINGS
                ).putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName)
            )
        }
    }
    LaunchedEffect(route) {
        if (route != PreviewChapter.Welcome) app.analytics.startOnboarding()
        val viewed = pref.getStringSet("viewed", emptySet()).orEmpty()
        if (route.name !in viewed) {
            pref.edit().putStringSet("viewed", viewed + route.name).apply()
            app.analytics.record(route.metric)
        }
    }
    fun cancelAuth() {
        if (!auth || authState.isBusy || authState.completedSessionId != null || finishing) return
        view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        authModel.backToMethods()
        app.analytics.record(AnalyticsMetric.onboardingStepAuthCancelled)
        auth = false
    }
    LaunchedEffect(authState.errorMessage) {
        if (auth &&
            authState.errorMessage != null
        ) {
            app.analytics.record(AnalyticsMetric.onboardingStepAuthFailed)
        }
    }
    LaunchedEffect(authState.completedSessionId) {
        if (!auth || authState.completedSessionId == null) return@LaunchedEffect
        val captured = currentLibrarySession()
        val creation = authState.completedCreation
        if (authModel.consumeCompletion() && captured != null) {
            finishing = true
            app.appScope.launch {
                app.session.completeSignIn()
                if (currentLibrarySession() != captured || !app.isSignedIn()) {
                    app.analytics.record(AnalyticsMetric.onboardingStepAuthFailed)
                    finishing = false
                } else {
                    finish(
                        when (creation) {
                            true -> AnalyticsMetric.onboardingCompletedAccountNew
                            false -> AnalyticsMetric.onboardingCompletedAccountExisting
                            null -> AnalyticsMetric.onboardingCompletedAccountUnknown
                        }
                    )
                }
            }
        }
    }
    BackHandler(auth && route == PreviewChapter.Account, onBack = ::cancelAuth)
    BackHandler(!auth && route != PreviewChapter.Welcome && opened == null, onBack = ::back)
    val readingSelection =
        FirstReadingSelection(
            preferences.translationLocale,
            preferences.arabicVisible,
            preferences.translationVisible
        )
    val fixture = LocalWadiFixtures.current && com.hadithly.app.BuildConfig.AUTOMATION
    var readingPrepared by rememberSaveable {
        mutableStateOf(route.ordinal >= PreviewChapter.Theme.ordinal)
    }
    LaunchedEffect(route) {
        if (route.ordinal >=
            PreviewChapter.Theme.ordinal
        ) {
            readingPrepared = true
        }
    }
    val reading = if (readingPrepared) {
        rememberFirstReading(readingSelection.locale) {
            app.firstReadingSource(it, fixture)
        }
    } else {
        null
    }
    val notificationLocale = readingSelection.locale
    val pinnedAvailable = ownerPreview && OwnerReadingPreview.available(notificationLocale)
    var pinnedNotification by remember(notificationLocale) {
        mutableStateOf(
            if (pinnedAvailable) {
                OwnerReadingPreview.cachedNotification(
                    notificationLocale
                )
            } else {
                null
            }
        )
    }
    var pinnedResolved by remember(notificationLocale) {
        mutableStateOf(!pinnedAvailable || pinnedNotification != null)
    }
    LaunchedEffect(route, notificationLocale) {
        if (route == PreviewChapter.Reminder && pinnedAvailable && pinnedNotification == null) {
            pinnedResolved = false
            pinnedNotification =
                OwnerReadingPreview.notification(context.applicationContext, notificationLocale)
            pinnedResolved = true
        }
    }
    val notificationItem =
        ((reading?.phase as? FirstReadingPhase.Result)?.value as? FirstReadingResult.Ready)
            ?.takeIf { it.origin == FirstReadingOrigin.DAILY }?.reading
            ?.takeIf { pinnedResolved && it.text.language == notificationLocale }
    val backdrop = rememberOnboardingGlassBackdrop()
    val showUI = route != PreviewChapter.Welcome || settled
    val landing = route == PreviewChapter.Welcome
    val actionReady by remember(landing) { derivedStateOf { !landing || arrival.value >= 1.40f } }
    val currentLocale = selectedLanguage
    CompositionLocalProvider(LocalOnboardingGlassBackdrop provides backdrop) {
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            if (showUI) {
                WadiBackdrop(
                    Modifier.matchParentSize().graphicsLayer {
                        alpha = if (landing) arrivalBeat(arrival.value, 0f, 1.95f) else 1f
                    }.dockBackdropLayer(backdrop),
                    WadiBackdropProfile.Welcome
                )
            }
            PreviewAnimatedBackdrop(
                visible = showUI,
                sound = !auth && !finishing,
                ownerPreview = ownerPreview,
                modifier = Modifier.matchParentSize().graphicsLayer {
                    alpha =
                        if (landing) arrivalBeat(arrival.value, 0f, 1.95f) else 1f
                }
            )
            AnimatedVisibility(
                visible = route == PreviewChapter.Welcome,
                modifier = Modifier.matchParentSize(),
                enter = EnterTransition.None,
                exit = ExitTransition.None,
                label = "persistent cinematic stage"
            ) {
                val easing = CubicBezierEasing(.25f, .46f, .3f, 1f)
                fun enter(delay: Int) =
                    fadeIn(tween(if (motion) 350 else 0, if (motion) delay else 0, easing)) +
                        slideInVertically(
                            tween(if (motion) 350 else 0, if (motion) delay else 0, easing)
                        ) {
                            if (motion) 12 else 0
                        }
                fun exit(delay: Int) =
                    fadeOut(tween(if (motion) 275 else 0, if (motion) delay else 0, easing)) +
                        slideOutVertically(
                            tween(if (motion) 275 else 0, if (motion) delay else 0, easing)
                        ) {
                            if (motion) 12 else 0
                        }
                PreviewCinematicWelcome(
                    settled,
                    onSettled = {
                        settled = true
                        everSettled = true
                    },
                    modifier = Modifier.fillMaxSize(),
                    landingProgress = { arrival.value },
                    shelfRouteModifier = Modifier.animateEnterExit(enter(0), exit(65)),
                    heroRouteModifier = Modifier.animateEnterExit(enter(70), exit(0))
                )
            }
            if (showUI) {
                Column(
                    Modifier.align(
                        Alignment.Center
                    ).widthIn(
                        max = 620.dp
                    ).fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding()
                ) {
                    Box(
                        Modifier.fillMaxWidth().height(86.dp).padding(horizontal = 24.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        HadithlyWordmark(
                            colors.textPrimary,
                            Modifier.offset(y = 10.dp).width(137.dp).graphicsLayer {
                                val p = if (landing) arrivalBeat(arrival.value, 0f, .70f) else 1f
                                alpha = p
                                translationY = if (motion) (1f - p) * 12.dp.toPx() else 0f
                            }
                        )
                        if (route != PreviewChapter.Welcome) {
                            PreviewBackAction(
                                Modifier.align(Alignment.CenterStart).offset(y = 10.dp),
                                onClick = if (auth) ::cancelAuth else ::back,
                                closing = auth,
                                enabled =
                                !auth ||
                                    (
                                        !authState.isBusy && authState.completedSessionId == null &&
                                            !finishing
                                        )
                            )
                        }
                    }
                    AnimatedContent(
                        targetState = route,
                        modifier = Modifier.fillMaxWidth().weight(1f),
                        transitionSpec = {
                            (EnterTransition.None togetherWith ExitTransition.None).using(
                                SizeTransform(clip = false)
                            )
                        },
                        label = "onboarding route"
                    ) { chapter ->
                        val scope = this
                        when (chapter) {
                            PreviewChapter.Welcome -> Spacer(Modifier.fillMaxSize())
                            PreviewChapter.Language -> CompositionLocalProvider(
                                LocalPreviewRouteScope provides scope
                            ) {
                                PreviewOnboardingLanguageScreen(
                                    selectedLanguage,
                                    ::select,
                                    requestId,
                                    hints
                                )
                            }
                            PreviewChapter.Intent -> CompositionLocalProvider(
                                LocalPreviewRouteScope provides scope
                            ) {
                                PreviewOnboardingIntentPage(intents, currentLocale) { values ->
                                    intents =
                                        values
                                    pref.edit().putStringSet("intents", values).apply()
                                }
                            }
                            PreviewChapter.Source -> CompositionLocalProvider(
                                LocalPreviewRouteScope provides scope
                            ) {
                                PreviewOnboardingReferralPage(referral, social, currentLocale) {
                                        primary,
                                        sub
                                    ->
                                    referral = primary
                                    social = sub
                                    pref.edit().putString(
                                        "referral",
                                        primary
                                    ).putString("social", sub).apply()
                                }
                            }
                            PreviewChapter.Reading -> CompositionLocalProvider(
                                LocalPreviewRouteScope provides scope
                            ) {
                                OnboardingReadingStage(
                                    enableOwnerReading = ownerPreview,
                                    readingLanguage = preferences.translationLocale,
                                    uiLocale = currentLocale,
                                    arabicVisible = preferences.arabicVisible,
                                    translationVisible = preferences.translationVisible,
                                    onLanguage = { code ->
                                        app.preferences.setTranslationLocale(code)
                                        app.preferences.setVisibility(
                                            arabic = true,
                                            translation =
                                            code != "ar"
                                        )
                                    },
                                    onVisibility = { arabic, translation ->
                                        app.preferences.setVisibility(
                                            arabic = arabic,
                                            translation = translation
                                        )
                                    }
                                ) { chooseLanguage ->
                                    reading?.let { state ->
                                        FirstReadingContent(
                                            phase = state.phase,
                                            onRetry = state.retry,
                                            onChooseLanguage = chooseLanguage,
                                            onOpen = { item ->
                                                ReaderOpenTarget.firstReading(item, null)?.let {
                                                    opened =
                                                        it
                                                }
                                            },
                                            onRendered = {
                                                if (!firstReadingSeen) {
                                                    firstReadingSeen = true
                                                    pref.edit().putBoolean(
                                                        "demo.used",
                                                        true
                                                    ).apply()
                                                    app.analytics.record(
                                                        AnalyticsMetric.onboardingStepDemoUsed
                                                    )
                                                }
                                            },
                                            selection = readingSelection
                                        )
                                    }
                                }
                            }
                            PreviewChapter.Account -> CompositionLocalProvider(
                                LocalPreviewRouteScope provides scope
                            ) {
                                PreviewAccountPage(currentLocale)
                            }
                            else -> {
                                val title = when (chapter) {
                                    PreviewChapter.Theme -> "Choose a theme"
                                    PreviewChapter.Daily -> "Set your daily reading goal"
                                    PreviewChapter.Weekly -> "Choose your reading days"
                                    PreviewChapter.Reminder -> "Daily hadith"
                                    else -> ""
                                }
                                Column(
                                    Modifier.fillMaxSize(),
                                    horizontalAlignment = Alignment.CenterHorizontally
                                ) {
                                    IntroHeading(
                                        PreviewOnboardingCopy.get(title, currentLocale),
                                        Modifier.fillMaxWidth().padding(
                                            horizontal = 24.dp,
                                            vertical = 12.dp
                                        ).then(scope.beat(0, 2, motion))
                                    )
                                    Box(
                                        Modifier.fillMaxWidth().weight(
                                            1f
                                        ).then(scope.beat(1, 2, motion)),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        when (chapter) {
                                            PreviewChapter.Theme -> OnboardingThemePicker(
                                                localeTag = currentLocale
                                            )
                                            PreviewChapter.Daily -> OnboardingDailyGoal(
                                                localeTag = currentLocale
                                            )
                                            PreviewChapter.Weekly -> OnboardingWeeklyGoal(
                                                localeTag = currentLocale
                                            )
                                            PreviewChapter.Reminder ->
                                                OnboardingNotificationPreview(
                                                    pinnedNotification?.text
                                                        ?: notificationItem?.text?.text,
                                                    pinnedNotification?.reference
                                                        ?: notificationItem?.referenceDisplay,
                                                    localeTag = currentLocale
                                                )
                                            else -> Unit
                                        }
                                    }
                                }
                            }
                        }
                    }
                    val enabled = when (route) {
                        PreviewChapter.Intent -> intents.isNotEmpty()
                        PreviewChapter.Source ->
                            referral != null &&
                                (referral != "social" || social != null)
                        else -> true
                    }
                    val button = when (route) {
                        PreviewChapter.Welcome -> PreviewOnboardingCopy.get(
                            "la2.get_started",
                            currentLocale
                        )
                        PreviewChapter.Reminder -> if (granted) {
                            PreviewOnboardingCopy.get(
                                "la2.continue",
                                currentLocale
                            )
                        } else {
                            PreviewOnboardingCopy.get(
                                if (denied) "Open Settings" else "Allow notifications",
                                currentLocale
                            )
                        }
                        PreviewChapter.Account -> PreviewOnboardingCopy.get(
                            if (auth) "Continue with Google" else "la2.sign_in",
                            currentLocale
                        )
                        else -> PreviewOnboardingCopy.get("la2.continue", currentLocale)
                    }
                    val tag = when (route) {
                        PreviewChapter.Welcome -> "onboarding.getStarted"
                        PreviewChapter.Reminder -> "onboarding.allow"
                        PreviewChapter.Account -> if (auth) "signin.google" else "onboarding.signIn"
                        else -> "onboarding.continue"
                    }
                    Column(
                        Modifier.padding(horizontal = 24.dp).padding(top = 10.dp, bottom = 44.dp),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        if (route == PreviewChapter.Reminder &&
                            !granted
                        ) {
                            TextButton({
                                navigate(PreviewChapter.Account)
                            }, Modifier.testTag("onboarding.notNow")) {
                                Text(
                                    PreviewOnboardingCopy.get(
                                        if (denied) "la2.continue" else "Not now",
                                        currentLocale
                                    ),
                                    color = colors.textPrimary
                                )
                            }
                        }
                        Box(
                            Modifier.fillMaxWidth().graphicsLayer {
                                val p = if (landing) arrivalBeat(arrival.value, .70f, .70f) else 1f
                                alpha = p
                                translationY = if (motion) (1f - p) * 12.dp.toPx() else 0f
                            }
                        ) {
                            PreviewPrimaryAction(
                                button,
                                enabled && !finishing,
                                tag,
                                interactive = actionReady,
                                providerMark = route == PreviewChapter.Account && auth,
                                busy =
                                auth && authState.isBusy,
                                lastUsed =
                                route == PreviewChapter.Account && auth &&
                                    lastAuthProvider == AuthProviderIdentity.GOOGLE,
                                locale = currentLocale
                            ) {
                                when (route) {
                                    PreviewChapter.Account -> {
                                        if (auth) {
                                            authModel.signInWithGoogle()
                                        } else {
                                            app.analytics.record(
                                                AnalyticsMetric.onboardingStepAuthStarted
                                            )
                                            auth =
                                                true
                                        }
                                    }
                                    PreviewChapter.Reminder -> ask()
                                    PreviewChapter.Reading -> {
                                        if (!firstReadingSeen &&
                                            !pref.getBoolean("demo.skipped", false)
                                        ) {
                                            pref.edit().putBoolean("demo.skipped", true).apply()
                                            app.analytics.record(
                                                AnalyticsMetric.onboardingStepDemoSkipped
                                            )
                                        }
                                        navigate(PreviewChapter.Daily)
                                    }
                                    PreviewChapter.Weekly -> {
                                        confirmPreviewReadingGoal(context)
                                        navigate(PreviewChapter.Reminder)
                                    }
                                    else -> navigate(PreviewChapter.entries[route.ordinal + 1])
                                }
                            }
                        }
                        AnimatedVisibility(
                            visible = route == PreviewChapter.Account,
                            enter =
                            expandVertically(animationSpec = tween(if (motion) 380 else 0)) +
                                fadeIn(
                                    tween(
                                        if (motion) 220 else 0,
                                        delayMillis = if (motion) 140 else 0
                                    )
                                ),
                            exit = fadeOut(tween(if (motion) 160 else 0)) +
                                shrinkVertically(animationSpec = tween(if (motion) 380 else 0))
                        ) {
                            Column(
                                Modifier.fillMaxWidth(),
                                horizontalAlignment = Alignment.CenterHorizontally
                            ) {
                                if (auth) {
                                    authState.errorMessage?.let {
                                        AuthErrorBanner(it, Modifier.padding(top = 8.dp))
                                    }
                                }
                                PreviewAccountSecondary(
                                    auth,
                                    currentLocale,
                                    enabled = route == PreviewChapter.Account && !finishing && !auth
                                ) {
                                    if (route == PreviewChapter.Account && !finishing && !auth) {
                                        view.performAppHapticFeedback(
                                            HapticFeedbackConstants.KEYBOARD_TAP
                                        )
                                        finishing = true
                                        uiScope.launch {
                                            if (motion) delay(430)
                                            finish(AnalyticsMetric.onboardingCompletedGuest)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            opened?.let { ReaderEntry(it, onClose = { opened = null }) }
        }
    }
}

private val LocalPreviewRouteScope = staticCompositionLocalOf<AnimatedContentScope?> { null }

@Composable
internal fun Modifier.previewRouteBeat(index: Int, count: Int): Modifier {
    val motion = rememberMotionAllowed()
    return then(LocalPreviewRouteScope.current?.beat(index, count, motion) ?: Modifier)
}

@Composable
private fun AnimatedContentScope.beat(index: Int, count: Int, motion: Boolean): Modifier {
    val easing = CubicBezierEasing(.25f, .46f, .3f, 1f)
    val progress by transition.animateFloat(
        transitionSpec = {
            if (!motion) {
                tween(0)
            } else if (targetState == EnterExitState.Visible) {
                tween(350, 170 + index * 70, easing)
            } else {
                tween(275, (count - 1 - index) * 65, easing)
            }
        },
        label = "route beat $index"
    ) { state -> if (state == EnterExitState.Visible) 1f else 0f }
    val allowBlur = motion && LocalOnboardingGlassBackdrop.current != null
    return Modifier.graphicsLayer {
        alpha = progress
        translationY = if (motion) (1f - progress) * 12.dp.toPx() else 0f
        val blur = (1f - progress) * 5.dp.toPx()
        renderEffect =
            if (allowBlur && blur > .5f && progress > .03f &&
                android.os.Build.VERSION.SDK_INT >= 31
            ) {
                BlurEffect(blur, blur, TileMode.Decal)
            } else {
                null
            }
    }
}

@Composable
internal fun PreviewPrimaryAction(
    text: String,
    enabled: Boolean,
    tag: String,
    interactive: Boolean = true,
    providerMark: Boolean = false,
    busy: Boolean = false,
    lastUsed: Boolean = false,
    locale: String = "en",
    onClick: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    val motion = rememberMotionAllowed()
    val alpha by androidx.compose.animation.core.animateFloatAsState(
        if (enabled) 1f else .09f,
        tween(if (motion) 240 else 0),
        label = "action ready"
    )
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val glass = LocalOnboardingGlassBackdrop.current != null
    val scale by androidx.compose.animation.core.animateFloatAsState(
        if (enabled && pressed &&
            motion &&
            glass
        ) {
            1.035f
        } else {
            1f
        },
        tween(if (motion) 120 else 0),
        label = "action touch"
    )
    Box(Modifier.fillMaxWidth()) {
        Box(
            Modifier.fillMaxWidth().heightIn(min = 58.dp).graphicsLayer {
                scaleX = scale
                scaleY =
                    scale
            }.onboardingGlass(
                ChromeShapes.pill,
                pressed = pressed
            ).background(colors.interactive.copy(alpha = alpha), ChromeShapes.pill)
                .clickable(
                    enabled = enabled && interactive && !busy,
                    interactionSource = interaction,
                    indication = null,
                    role = Role.Button
                ) {
                    view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    onClick()
                }.testTag(
                    tag
                ).lastUsedProviderSemantics(
                    if (lastUsed) PreviewOnboardingCopy.get("Last used", locale) else null
                ),
            contentAlignment = Alignment.Center
        ) {
            if (busy) {
                CircularProgressIndicator(
                    Modifier.size(22.dp),
                    color = colors.onInteractive,
                    strokeWidth = 2.dp
                )
            } else {
                AnimatedContent(text to providerMark, transitionSpec = {
                    (
                        EnterTransition.None togetherWith
                            ExitTransition.None
                        ).using(SizeTransform(clip = false))
                }, label = "action label") { (title, googleMark) ->
                    val entering = transition.targetState == EnterExitState.Visible
                    val visible by transition.animateFloat(transitionSpec = {
                        if (!motion) {
                            tween(0)
                        } else if (targetState == EnterExitState.Visible) {
                            tween(280, 140, CubicBezierEasing(.25f, .46f, .3f, 1f))
                        } else {
                            tween(240, easing = CubicBezierEasing(.25f, .46f, .3f, 1f))
                        }
                    }, label = "glyph wave") { if (it == EnterExitState.Visible) 1f else 0f }
                    val glyphs = Modifier.graphicsLayer {
                        this.alpha = if (motion) if (visible <= 0f) 0f else 1f else visible
                        translationY = if (motion) (1f - visible) * 6.dp.toPx() else 0f
                        compositingStrategy = CompositingStrategy.Offscreen
                        val blur = (1f - visible) * 3.5.dp.toPx()
                        renderEffect =
                            if (glass && motion && blur > .5f &&
                                android.os.Build.VERSION.SDK_INT >= 31
                            ) {
                                BlurEffect(blur, blur, TileMode.Decal)
                            } else {
                                null
                            }
                    }.drawWithContent {
                        drawContent()
                        if (motion && visible < .999f) {
                            val p = if (entering) visible else 1f - visible
                            val edge = 1.3f * p - .15f
                            drawRect(
                                Brush.horizontalGradient(
                                    if (entering) {
                                        listOf(
                                            Color.White,
                                            Color.Transparent
                                        )
                                    } else {
                                        listOf(Color.Transparent, Color.White)
                                    },
                                    startX = (edge - .15f) * size.width,
                                    endX =
                                    (edge + .15f) * size.width
                                ),
                                blendMode = BlendMode.DstIn
                            )
                        }
                    }.padding(10.dp)
                    val textColor = if (enabled) {
                        colors.onInteractive
                    } else {
                        colors.textSecondary.copy(
                            alpha = .65f
                        )
                    }
                    if (googleMark) {
                        Row(
                            glyphs,
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Image(
                                painterResource(R.drawable.google_g),
                                contentDescription = null,
                                modifier = Modifier.size(20.dp)
                            )
                            Text(
                                title,
                                color = textColor,
                                fontWeight = FontWeight.SemiBold,
                                fontSize = 17.sp
                            )
                        }
                    } else {
                        Text(
                            title,
                            glyphs,
                            color = textColor,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 17.sp
                        )
                    }
                }
            }
        }
        if (lastUsed) {
            LastUsedAuthBadge(
                locale,
                onboarding = true,
                modifier = Modifier.align(Alignment.TopEnd)
            )
        }
    }
}

@Composable
private fun PreviewBackAction(
    modifier: Modifier,
    onClick: () -> Unit,
    closing: Boolean = false,
    enabled: Boolean = true
) {
    val colors = LocalHadithlyColors.current
    val motion = rememberMotionAllowed()
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val glass = LocalOnboardingGlassBackdrop.current != null
    val scale by androidx.compose.animation.core.animateFloatAsState(
        if (pressed && motion &&
            glass
        ) {
            1.07f
        } else {
            1f
        },
        tween(if (motion) 130 else 0),
        label = "back touch"
    )
    Box(
        modifier.size(48.dp).graphicsLayer {
            scaleX = scale
            scaleY = scale
        }
            .onboardingGlass(ChromeShapes.pill, pressed = pressed)
            .clickable(
                enabled = enabled,
                interactionSource = interaction,
                indication = null,
                role = Role.Button,
                onClick = onClick
            )
            .testTag(if (closing) "signin.close" else "onboarding.back"),
        contentAlignment = Alignment.Center
    ) {
        AnimatedContent(closing, transitionSpec = {
            fadeIn(tween(if (motion) 180 else 0)) togetherWith
                fadeOut(tween(if (motion) 130 else 0))
        }, label = "account close") { close ->
            Icon(
                if (close) Icons.Filled.Close else Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                if (close) nativeText("Close") else stringResource(R.string.la2_back),
                tint = colors.textPrimary
            )
        }
    }
}

internal fun arrivalBeat(seconds: Float, start: Float, duration: Float): Float {
    val t = ((seconds - start) / duration).coerceIn(0f, 1f)
    return t * t * (3f - 2f * t)
}
