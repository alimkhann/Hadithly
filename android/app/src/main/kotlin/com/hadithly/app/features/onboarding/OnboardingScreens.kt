package com.hadithly.app.features.onboarding

import android.Manifest
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.app.NotificationManagerCompat
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.R
import com.hadithly.app.core.analytics.AnalyticsMetric
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalWadiFixtures
import com.hadithly.app.core.theme.WadiBackdrop
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.settings.AutomaticTranslationControl
import com.hadithly.app.features.auth.SignInScreen
import com.hadithly.app.features.reader.ReaderEntry
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.readerEntryBackdrop
import kotlinx.coroutines.launch

private enum class Chapter(val metric: AnalyticsMetric? = null) {
    Welcome(AnalyticsMetric.onboardingStepWelcomeViewed),
    Language(AnalyticsMetric.onboardingStepLanguageViewed),
    Theme(AnalyticsMetric.onboardingStepOrderedAppearance),
    Reading(AnalyticsMetric.onboardingStepDemoViewed),
    Goal(AnalyticsMetric.onboardingStepOrderedWeeklyGoal),
    Reminder(AnalyticsMetric.onboardingStepOrderedReminder),
    Account(AnalyticsMetric.onboardingStepEntryViewed)
}

@Composable
fun OnboardingFlow(
    selectedLanguage: String,
    onSelectLanguage: (String) -> Unit,
    onComplete: () -> Unit
) {
    // Automation retains the historical LA2 fixture surface; shipping and owner builds share the modern route.
    if (!com.hadithly.app.BuildConfig.AUTOMATION) {
        PreviewOnboardingFlow(
            selectedLanguage,
            onSelectLanguage,
            onComplete,
            ownerPreview = com.hadithly.app.BuildConfig.DEBUG
        )
        return
    }
    val context = LocalContext.current
    val app = context.applicationContext as HadithlyApplication
    val prefs = remember { app.getSharedPreferences("onboarding", 0) }
    var step by remember {
        val old = when (prefs.getInt("step", 0)) {
            1 -> Chapter.Language
            2 -> Chapter.Reading
            3 -> Chapter.Account
            else -> Chapter.Welcome
        }
        mutableStateOf(Chapter.entries.find { it.name == prefs.getString("chapter", null) } ?: old)
    }
    var completedCreation by remember { mutableStateOf<Boolean?>(null) }
    var auth by rememberSaveable { mutableStateOf(false) }
    var opened by remember { mutableStateOf<ReaderOpenTarget?>(null) }
    val preferences by app.preferences.preferences.collectAsState()
    val colors = LocalHadithlyColors.current
    val motion = rememberMotionAllowed()
    var denied by rememberSaveable { mutableStateOf(false) }
    fun advance(value: Chapter) {
        prefs.edit().putString("chapter", value.name).apply()
        step = value
    }
    fun finish(metric: AnalyticsMetric) {
        app.analytics.completeOnboarding(metric)
        prefs.edit().clear().apply()
        onComplete()
    }
    fun accepted() {
        app.settings.consumeOnboardingNotificationPrompt(currentLibrarySession()?.subject)
        app.session.acceptOnboardingNotificationGrant()
        advance(Chapter.Account)
    }
    val launcher =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) accepted() else denied = true
        }
    val settings =
        rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) {
            if (NotificationManagerCompat.from(app).areNotificationsEnabled()) accepted()
        }
    fun ask() {
        when {
            NotificationManagerCompat.from(app).areNotificationsEnabled() -> accepted()
            !denied && Build.VERSION.SDK_INT >= 33 -> launcher.launch(
                Manifest.permission.POST_NOTIFICATIONS
            )
            else -> settings.launch(
                Intent(
                    Settings.ACTION_APP_NOTIFICATION_SETTINGS
                ).putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName)
            )
        }
    }
    LaunchedEffect(step) {
        val bit = 1 shl step.ordinal
        val visited = prefs.getInt("visited.chapters", 0)
        if (visited and bit == 0) {
            prefs.edit().putInt("visited.chapters", visited or bit).apply()
            step.metric?.let { app.analytics.record(it) }
        }
        if (step != Chapter.Welcome) app.analytics.startOnboarding()
    }
    if (auth) {
        SignInScreen(onAuthenticated = {
            app.appScope.launch {
                app.session.completeSignIn()
                auth = false
                if (!app.isSignedIn()) {
                    app.analytics.record(AnalyticsMetric.onboardingStepAuthFailed)
                } else {
                    finish(
                        when (completedCreation) {
                            true -> AnalyticsMetric.onboardingCompletedAccountNew
                            false -> AnalyticsMetric.onboardingCompletedAccountExisting
                            null -> AnalyticsMetric.onboardingCompletedAccountUnknown
                        }
                    )
                }
            }
        }, onDismiss = {
            app.analytics.record(AnalyticsMetric.onboardingStepAuthCancelled)
            auth = false
        }, onCreationResult = { completedCreation = it }, onAuthenticationFailure = {
            app.analytics.record(AnalyticsMetric.onboardingStepAuthFailed)
        })
        return
    }
    fun back() {
        if (step.ordinal > 0) advance(Chapter.entries[step.ordinal - 1])
    }
    BackHandler(enabled = step != Chapter.Welcome && opened == null, onBack = ::back)
    val fixtures = LocalWadiFixtures.current
    val readingSelection = FirstReadingSelection(
        preferences.translationLocale,
        preferences.arabicVisible,
        preferences.translationVisible
    )
    val reading = if (step == Chapter.Theme || step == Chapter.Reading) {
        rememberFirstReading(readingSelection.locale) { app.firstReadingSource(it, fixtures) }
    } else {
        null
    }
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val stepDistance = with(LocalDensity.current) { 22.dp.roundToPx() } * if (rtl) -1 else 1
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        WadiBackdrop(
            Modifier.matchParentSize(),
            profile = com.hadithly.app.core.theme.WadiBackdropProfile.Welcome
        )
        Column(
            Modifier.widthIn(max = 620.dp).fillMaxSize().readerEntryBackdrop(opened != null)
                .statusBarsPadding().navigationBarsPadding()
        ) {
            if (step != Chapter.Welcome) {
                AnimatedContent(targetState = rtl, label = "reading direction", transitionSpec = {
                    fadeIn(tween(if (motion) 230 else 0)) togetherWith
                        fadeOut(tween(if (motion) 140 else 0))
                }) { mirrored ->
                    CompositionLocalProvider(
                        LocalLayoutDirection provides
                            if (mirrored) LayoutDirection.Rtl else LayoutDirection.Ltr
                    ) {
                        Row(
                            Modifier.fillMaxWidth().padding(horizontal = 24.dp).padding(top = 8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            IconButton(
                                onClick = ::back,
                                modifier = Modifier.size(
                                    50.dp
                                ).wadiGlass(ChromeShapes.pill).testTag("onboarding.back")
                            ) {
                                Icon(
                                    Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                                    stringResource(R.string.la2_back),
                                    tint = colors.textPrimary
                                )
                            }
                            Spacer(Modifier.weight(1f))
                            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                repeat(Chapter.entries.size) { index ->
                                    Box(
                                        Modifier.size(18.dp, 4.dp).background(
                                            colors.textPrimary.copy(
                                                alpha = if (index <=
                                                    step.ordinal
                                                ) {
                                                    1f
                                                } else {
                                                    .26f
                                                }
                                            ),
                                            ChromeShapes.pill
                                        )
                                    )
                                }
                            }
                        }
                    }
                }
            }
            AnimatedContent(
                targetState = step,
                label = "onboarding chapter",
                modifier = Modifier.weight(
                    1f
                ).fillMaxWidth(),
                transitionSpec = {
                    val distance = if (targetState > initialState) stepDistance else -stepDistance
                    (
                        fadeIn(tween(if (motion) 260 else 0)) +
                            slideInHorizontally(tween(if (motion) 290 else 0)) { distance }
                        ) togetherWith
                        (
                            fadeOut(tween(if (motion) 150 else 0)) +
                                slideOutHorizontally(tween(if (motion) 180 else 0)) { -distance }
                            )
                }
            ) { current ->
                if (current == Chapter.Welcome) {
                    WelcomeScreen()
                } else {
                    val title = when (current) {
                        Chapter.Language -> stringResource(R.string.settings_app_language)
                        Chapter.Theme -> nativeText("Choose a theme")
                        Chapter.Reading -> nativeText("First reading")
                        Chapter.Goal -> nativeText("Choose your reading days")
                        Chapter.Reminder -> nativeText("Daily hadith")
                        Chapter.Account -> stringResource(R.string.la2_account_title)
                        else -> ""
                    }
                    val centered =
                        current == Chapter.Goal || current == Chapter.Reminder ||
                            current == Chapter.Reading
                    BoxWithConstraints(Modifier.fillMaxSize()) {
                        val compact = maxHeight < 444.dp || LocalDensity.current.fontScale > 1.3f
                        val headingLimit = maxHeight * .39f
                        Column(Modifier.fillMaxSize()) {
                            Column(
                                Modifier.fillMaxWidth().padding(
                                    horizontal = 24.dp
                                ).padding(top = 14.dp)
                                    .heightIn(
                                        max = headingLimit
                                    ).verticalScroll(rememberScrollState())
                            ) {
                                IntroHeading(title)
                                if (current == Chapter.Account) {
                                    Spacer(Modifier.height(10.dp))
                                    Text(
                                        stringResource(R.string.la2_account_body),
                                        style = ChromeType.body,
                                        color = colors.textPrimary
                                    )
                                }
                            }
                            Box(
                                Modifier.weight(1f).fillMaxWidth(),
                                contentAlignment = Alignment.Center
                            ) {
                                when (current) {
                                    Chapter.Language -> LanguagePickerScreen(
                                        selectedLanguage,
                                        onSelectLanguage
                                    )
                                    Chapter.Theme -> SceneryPicker()
                                    Chapter.Account -> Column(
                                        Modifier.padding(horizontal = 24.dp)
                                            .verticalScroll(rememberScrollState()),
                                        horizontalAlignment = Alignment.CenterHorizontally
                                    ) {
                                        AutomaticTranslationControl(
                                            preferences.automaticTranslationChoice ?: false,
                                            "onboarding",
                                            app.preferences::setAutomaticTranslation
                                        )
                                        AccountBooks()
                                    }
                                    else -> if (compact) {
                                        IntroCard(current, reading, readingSelection, {
                                            opened =
                                                it
                                        })
                                    }
                                }
                            }
                        }
                        if (centered && !compact) {
                            val density = LocalDensity.current
                            val status =
                                with(density) { WindowInsets.statusBars.getTop(density).toDp() }
                            val nav =
                                with(density) {
                                    WindowInsets.navigationBars.getBottom(density).toDp()
                                }
                            val footer = if (current == Chapter.Reminder) 124.dp else 86.dp
                            val offset = (nav + footer - status - 58.dp) / 2
                            Box(
                                Modifier.fillMaxSize().offset(
                                    y = offset
                                ).padding(vertical = 110.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                IntroCard(current, reading, readingSelection, {
                                    opened =
                                        it
                                })
                            }
                        }
                    }
                }
            }
            Column(
                Modifier.padding(horizontal = 24.dp).padding(
                    top = 10.dp,
                    bottom = if (step ==
                        Chapter.Account ||
                        step == Chapter.Reminder
                    ) {
                        12.dp
                    } else {
                        24.dp
                    }
                )
            ) {
                when (step) {
                    Chapter.Account -> {
                        AccentButton(stringResource(R.string.la2_sign_in), {
                            completedCreation = null
                            app.analytics.record(AnalyticsMetric.onboardingStepAuthStarted)
                            auth = true
                        }, "onboarding.signIn")
                        TextButton(
                            {
                                finish(AnalyticsMetric.onboardingCompletedGuest)
                            },
                            Modifier.fillMaxWidth().heightIn(
                                min = 50.dp
                            ).testTag("onboarding.guest")
                        ) {
                            Text(
                                stringResource(R.string.la2_guest),
                                color = colors.textPrimary,
                                style = ChromeType.body
                            )
                        }
                    }
                    Chapter.Reminder -> {
                        AccentButton(
                            nativeText(if (denied) "Open Settings" else "Allow notifications"),
                            ::ask,
                            "onboarding.allow"
                        )
                        TextButton(
                            {
                                advance(Chapter.Account)
                            },
                            Modifier.fillMaxWidth().heightIn(
                                min = 50.dp
                            ).testTag("onboarding.notNow")
                        ) {
                            Text(
                                nativeText(if (denied) "Continue" else "Not now"),
                                color = colors.textPrimary,
                                style = ChromeType.body
                            )
                        }
                    }
                    else -> {
                        val welcome = step == Chapter.Welcome
                        AccentButton(
                            stringResource(
                                if (welcome) R.string.la2_get_started else R.string.la2_continue
                            ),
                            {
                                if (welcome) app.analytics.startOnboarding()
                                advance(Chapter.entries[step.ordinal + 1])
                            },
                            if (welcome) "onboarding.getStarted" else "onboarding.continue"
                        )
                    }
                }
            }
        }
        opened?.let { ReaderEntry(it, onClose = { opened = null }) }
    }
}

@Composable
private fun IntroCard(
    chapter: Chapter,
    reading: ReadingState?,
    selection: FirstReadingSelection,
    open: (ReaderOpenTarget) -> Unit
) {
    val colors = LocalHadithlyColors.current
    when (chapter) {
        Chapter.Reading -> reading?.let { ReadingPreview(it, selection, open) }
        Chapter.Goal -> ReadingGoal()
        Chapter.Reminder -> Row(
            Modifier.fillMaxWidth().padding(
                horizontal = 24.dp
            ).verticalScroll(rememberScrollState()).wadiGlass().padding(16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Icon(
                Icons.Outlined.Notifications,
                null,
                Modifier.size(44.dp).wadiGlass(ChromeShapes.pill).padding(10.dp),
                tint = colors.textPrimary
            )
            Column {
                Text(
                    nativeText("One hadith a day"),
                    color = colors.textPrimary,
                    style = ChromeType.section
                )
                Text(
                    nativeText("Sign in to receive the daily hadith on this device."),
                    color = colors.textPrimary,
                    style = ChromeType.label
                )
            }
        }
        else -> Unit
    }
}

@Composable
internal fun IntroHeading(title: String, modifier: Modifier = Modifier, welcome: Boolean = false) {
    Text(
        title,
        color = LocalHadithlyColors.current.textPrimary,
        modifier = modifier,
        style = ChromeType.rootHeading.copy(
            fontSize = if (welcome) 36.sp else 32.sp,
            lineHeight = if (welcome) 42.sp else 39.sp,
            letterSpacing = (-.9).sp,
            lineBreak = LineBreak.Heading
        )
    )
}

@Composable
fun AccentButton(text: String, onClick: () -> Unit, tag: String = "") {
    val colors = LocalHadithlyColors.current
    val motion = rememberMotionAllowed()
    val interactions = remember { MutableInteractionSource() }
    val pressed by interactions.collectIsPressedAsState()
    val scale = animateFloatAsState(
        if (pressed &&
            motion
        ) {
            1.036f
        } else {
            1f
        },
        spring(dampingRatio = .78f, stiffness = 480f),
        label = "glass press"
    )
    Box(
        Modifier.fillMaxWidth().heightIn(min = 52.dp).graphicsLayer {
            scaleX = scale.value
            scaleY =
                scale.value
        }
            .wadiGlass(
                ChromeShapes.pill
            ).background(colors.interactive.copy(alpha = .86f)).clickable(
                interactionSource = interactions,
                indication = null,
                role = Role.Button,
                onClick = onClick
            ).testTag(tag).padding(horizontal = 16.dp, vertical = 12.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(text, color = colors.onInteractive, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
}
