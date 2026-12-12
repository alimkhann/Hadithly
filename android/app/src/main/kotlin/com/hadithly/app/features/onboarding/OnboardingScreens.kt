package com.hadithly.app.features.onboarding

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.Translate
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.ui.unit.sp
import com.hadithly.app.core.theme.insetPanel
import com.hadithly.app.core.theme.PrimaryAction
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.R
import com.hadithly.app.core.analytics.AnalyticsMetric
import com.hadithly.app.core.data.FirstReadingDocument
import com.hadithly.app.core.data.FirstReadingResult
import com.hadithly.app.core.data.FirstReadingTextKind
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.OpeningBook
import com.hadithly.app.core.theme.HadithReadingText
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.features.auth.SignInScreen
import com.hadithly.app.features.library.CollectionCover
import com.hadithly.app.features.reader.ReaderEntry
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.readerEntryBackdrop
import com.hadithly.app.features.reader.rememberReaderCardOrigin
import kotlin.math.abs
import kotlinx.coroutines.launch

@Composable
fun OnboardingFlow(selectedLanguage: String, onSelectLanguage: (String) -> Unit, onComplete: () -> Unit) {
    val app = LocalContext.current.applicationContext as HadithlyApplication
    val prefs = remember { app.getSharedPreferences("onboarding", 0) }
    var step by remember { mutableIntStateOf(prefs.getInt("step", 0).coerceIn(0, 3)) }
    var completedCreation by remember { mutableStateOf<Boolean?>(null) }
    var auth by remember { mutableStateOf(false) }
    var openedFirstReading by remember { mutableStateOf<ReaderOpenTarget?>(null) }
    val readingPreferences by app.preferences.preferences.collectAsState()
    val colors = LocalHadithlyColors.current
    fun advance(value: Int) { prefs.edit().putInt("step", value).apply(); step = value }
    fun finish(metric: AnalyticsMetric) {
        app.analytics.completeOnboarding(metric)
        prefs.edit().clear().apply()
        onComplete()
    }
    LaunchedEffect(step) {
        val bit = 1 shl step
        val visited = prefs.getInt("visited", 0)
        if (visited and bit == 0) {
            prefs.edit().putInt("visited", visited or bit).apply()
            app.analytics.record(listOf(AnalyticsMetric.onboardingStepWelcomeViewed, AnalyticsMetric.onboardingStepLanguageViewed,
                AnalyticsMetric.onboardingStepDemoViewed, AnalyticsMetric.onboardingStepEntryViewed)[step])
        }
        if (step > 0) app.analytics.startOnboarding()
    }
    if (auth) {
        SignInScreen(onAuthenticated = {
            app.appScope.launch {
                app.session.completeSignIn()
                auth = false
                if (!app.isSignedIn()) app.analytics.record(AnalyticsMetric.onboardingStepAuthFailed)
                else finish(when (completedCreation) {
                    true -> AnalyticsMetric.onboardingCompletedAccountNew
                    false -> AnalyticsMetric.onboardingCompletedAccountExisting
                    null -> AnalyticsMetric.onboardingCompletedAccountUnknown
                })
            }
        }, onDismiss = {
            app.analytics.record(AnalyticsMetric.onboardingStepAuthCancelled)
            auth = false
        }, onCreationResult = { completedCreation = it }, onAuthenticationFailure = {
            app.analytics.record(AnalyticsMetric.onboardingStepAuthFailed)
        })
        return
    }
    Box(Modifier.fillMaxSize()) {
        if (step == 3) {
            com.hadithly.app.core.theme.EntryArtworkBackdrop()
        } else {
            Box(Modifier.matchParentSize().background(colors.background))
        }
        Column(
            Modifier.fillMaxSize().readerEntryBackdrop(
                openedFirstReading != null
            ).statusBarsPadding().navigationBarsPadding()
        ) {
            if (step > 0) {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = Spacing.lg),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    TextButton(
                        onClick = { advance(step - 1) },
                        modifier = Modifier.testTag("onboarding.back")
                    ) {
                        Text(stringResource(R.string.la2_back))
                    }
                    Spacer(Modifier.weight(1f))
                    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                        repeat(4) { index ->
                            val active = index <= step
                            Box(
                                Modifier.size(
                                    20.dp,
                                    4.dp
                                ).background(
                                    if (active) colors.interactive else colors.divider,
                                    ChromeShapes.pill
                                )
                            )
                        }
                    }
                }
            }
            val motionAllowed = com.hadithly.app.core.theme.rememberMotionAllowed()
            val stepDistance = with(androidx.compose.ui.platform.LocalDensity.current) { com.hadithly.app.core.theme.InterfaceMotion.TRAVEL_DP.dp.roundToPx() } *
                if (androidx.compose.ui.platform.LocalLayoutDirection.current == androidx.compose.ui.unit.LayoutDirection.Rtl) -1 else 1
            AnimatedContent(targetState = step, label = "onboarding step", modifier = Modifier.weight(1f), transitionSpec = {
                val distance = if (motionAllowed) { if (targetState > initialState) stepDistance else -stepDistance } else 0
                (fadeIn(tween(if (motionAllowed) com.hadithly.app.core.theme.InterfaceMotion.STEP else 0)) + slideInHorizontally(tween(if (motionAllowed) com.hadithly.app.core.theme.InterfaceMotion.STEP else 0)) { distance }) togetherWith fadeOut(tween(if (motionAllowed) com.hadithly.app.core.theme.InterfaceMotion.QUICK else 0))
            }) { currentStep ->
                when (currentStep) {
                    0 -> WelcomeScreen()
                    1 -> LanguagePickerScreen(selectedLanguage, onSelectLanguage)
                    2 -> TranslationDemonstration(readingPreferences.translationLocale, onChooseLanguage = { advance(1) }, onOpen = { openedFirstReading = it })
                    3 -> AccountEntryScreen()
                }
            }
            if (step == 3) {
                Column(
                    Modifier.fillMaxWidth().padding(horizontal = Spacing.xl, vertical = Spacing.xl),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    AccentButton(
                        stringResource(R.string.la2_guest),
                        { finish(AnalyticsMetric.onboardingCompletedGuest) },
                        "onboarding.guest"
                    )
                    TextButton(
                        onClick = {
                            completedCreation = null
                            app.analytics.record(AnalyticsMetric.onboardingStepAuthStarted)
                            auth = true
                        },
                        modifier = Modifier.fillMaxWidth().heightIn(
                            min = 52.dp
                        ).testTag("onboarding.signIn")
                    ) {
                        Text(stringResource(R.string.la2_sign_in), color = colors.textPrimary)
                    }
                }
            } else {
                val label = if (step == 0) stringResource(R.string.la2_get_started) else stringResource(R.string.la2_continue)
                Box(Modifier.padding(Spacing.xl)) {
                    AccentButton(label, {
                        if (step == 0) app.analytics.startOnboarding()
                        advance(step + 1)
                    }, if (step == 0) "onboarding.getStarted" else "onboarding.continue")
                }
            }
        }
        openedFirstReading?.let { ReaderEntry(it, onClose = { openedFirstReading = null }) }
    }
}

@Composable
internal fun AccountEntryScreen() {
    val colors = LocalHadithlyColors.current
    Column(
        Modifier.fillMaxSize().verticalScroll(
            rememberScrollState()
        ).padding(horizontal = Spacing.xl),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        OpeningBook(Modifier.widthIn(max = 440.dp).fillMaxWidth())
        Spacer(Modifier.height(Spacing.xxl))
        Text(
            stringResource(R.string.la2_account_title),
            style = MaterialTheme.typography.headlineLarge.copy(lineBreak = LineBreak.Heading),
            fontWeight = FontWeight.Bold,
            color = colors.textPrimary,
            textAlign = TextAlign.Center
        )
        Spacer(Modifier.height(12.dp))
        Text(stringResource(R.string.la2_account_body), style = MaterialTheme.typography.bodyLarge, color = colors.textSecondary, textAlign = TextAlign.Center)
    }
}

@Composable
fun WelcomeScreen() {
    val colors = LocalHadithlyColors.current
    BoxWithConstraints(Modifier.fillMaxSize().background(colors.background)) {
        val available = maxHeight
        val large = LocalDensity.current.fontScale > 1.5f
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = available),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(Spacing.lg)
        ) {
            Row(
                Modifier.padding(top = Spacing.xl),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Spacing.sm)
            ) {
                Icon(Icons.AutoMirrored.Filled.MenuBook, null, tint = colors.textPrimary)
                Text(
                    "Hadithly",
                    style = MaterialTheme.typography.titleMedium,
                    color = colors.textPrimary
                )
            }
            Spacer(Modifier.weight(1f))
            WelcomeShelf(
                Modifier.fillMaxWidth().height(
                    (available * if (large) 0.30f else 0.55f).coerceIn(192.dp, 420.dp)
                )
            )
            Spacer(Modifier.weight(1f))
            Text(
                stringResource(R.string.la2_welcome),
                style = MaterialTheme.typography.headlineLarge.copy(lineBreak = LineBreak.Heading),
                fontWeight = FontWeight.Bold,
                color = colors.textPrimary,
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(horizontal = Spacing.xl).widthIn(max = 280.dp)
            )
            Text(
                stringResource(R.string.la2_reading_free),
                style = MaterialTheme.typography.bodyLarge,
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(horizontal = Spacing.xl).padding(bottom = Spacing.lg)
            )
        }
    }
}

@Composable
private fun WelcomeShelf(modifier: Modifier) {
    val volumes = remember { listOf(6, 5, 2, 1, 3, 4, 7) }
    val pager = rememberPagerState(initialPage = volumes.indexOf(1)) { volumes.size }
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val motion = rememberMotionAllowed()
    val entrance = remember { Animatable(if (motion) 0f else 1f) }
    LaunchedEffect(motion) {
        if (motion) entrance.animateTo(1f, tween(480)) else entrance.snapTo(1f)
    }
    BoxWithConstraints(modifier.clearAndSetSemantics {}) {
        val width = minOf(maxWidth * 0.47f, maxHeight * 0.49f)
        val light = LocalHadithlyColors.current.textPrimary
        val radius = with(LocalDensity.current) { width.toPx() }
        HorizontalPager(
            state = pager,
            contentPadding = PaddingValues(horizontal = (maxWidth - width) / 2),
            pageSpacing = Spacing.sm,
            modifier = Modifier.fillMaxSize()
                .background(
                    Brush.radialGradient(
                        listOf(light.copy(alpha = 0.16f), Color.Transparent),
                        radius = radius
                    )
                )
                .graphicsLayer {
                    alpha = entrance.value
                    scaleX = 0.91f + 0.09f * entrance.value
                    scaleY = scaleX
                }
        ) { page ->
            CollectionCover(
                volumes[page],
                Modifier.size(width, width / 0.66f).graphicsLayer {
                    val delta = (page - pager.currentPage - pager.currentPageOffsetFraction)
                        .coerceIn(-1f, 1f) * if (rtl) -1 else 1
                    val distance = abs(delta)
                    scaleX = 1f - distance * 0.17f
                    scaleY = scaleX
                    cameraDistance = size.width * 3
                    rotationY = -delta * 32f
                    rotationZ = delta * 7f
                    translationX = -delta * size.width * 0.095f
                    translationY = distance * size.width * 0.08f
                    alpha = 1f - distance * 0.43f
                }
            )
        }
    }
}

@Composable
fun LanguagePickerScreen(selection: String, onSelect: (String) -> Unit) {
    val colors = LocalHadithlyColors.current
    val wideText = LocalDensity.current.fontScale > 1.3f
    LazyVerticalGrid(
        columns = GridCells.Adaptive(if (wideText) 300.dp else 146.dp),
        modifier = Modifier.widthIn(max = 620.dp).fillMaxSize(),
        contentPadding = PaddingValues(Spacing.xl),
        horizontalArrangement = Arrangement.spacedBy(Spacing.md),
        verticalArrangement = Arrangement.spacedBy(Spacing.md)
    ) {
        item(span = { GridItemSpan(maxLineSpan) }) {
            Text(
                stringResource(R.string.la2_language),
                style = MaterialTheme.typography.headlineLarge.copy(lineBreak = LineBreak.Heading),
                fontWeight = FontWeight.Bold,
                color = colors.textPrimary
            )
        }
        item(span = { GridItemSpan(maxLineSpan) }) {
            PreparedTranslationExample.translations[selection]?.let { preview ->
                Text(
                    preview,
                    style = MaterialTheme.typography.titleLarge,
                    color = colors.textSecondary,
                    modifier = Modifier.heightIn(min = 76.dp).testTag("onboarding.languagePreview")
                )
            }
        }
        items(SupportedLanguages.all, key = { it.first }) { (code, name) ->
            val active = selection == code
            Column(
                modifier = Modifier.fillMaxWidth().insetPanel(active)
                    .selectable(selected = active, role = Role.RadioButton, onClick = {
                        onSelect(code)
                    })
                    .testTag("onboarding.language.$code")
                    .padding(Spacing.lg).heightIn(min = 64.dp),
                verticalArrangement = Arrangement.spacedBy(Spacing.md)
            ) {
                Row(
                    Modifier.fillMaxWidth().clearAndSetSemantics {
                    },
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(SupportedLanguages.flag(code), style = MaterialTheme.typography.titleLarge)
                    Spacer(Modifier.weight(1f))
                    Icon(
                        if (active) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked,
                        contentDescription = null,
                        tint = if (active) colors.interactive else colors.textSecondary,
                        modifier = Modifier.size(20.dp)
                    )
                }
                Text(
                    name,
                    style = MaterialTheme.typography.bodyLarge,
                    fontWeight = FontWeight.Medium,
                    color = colors.textPrimary
                )
            }
        }
        item(span = { GridItemSpan(maxLineSpan) }) {
            Text(
                stringResource(R.string.la2_suggested),
                style = MaterialTheme.typography.bodySmall,
                color = colors.textSecondary
            )
        }
    }
}

internal sealed interface FirstReadingPhase {
    data object Loading : FirstReadingPhase
    data object Failed : FirstReadingPhase
    data class Result(val value: FirstReadingResult) : FirstReadingPhase
}

@Composable
internal fun TranslationDemonstration(locale: String, onChooseLanguage: () -> Unit = {}, onOpen: (ReaderOpenTarget) -> Unit = {}) {
    val app = LocalContext.current.applicationContext as HadithlyApplication
    val origin = rememberReaderCardOrigin()
    FirstReadingSession(
        locale, app.repository::observeFirstReading, onChooseLanguage,
        onOpen = { reading ->
            onOpen(ReaderOpenTarget(reading.collectionSlug, reading.collectionName, reading.volumeId,
                reading.providerHadithId, ReaderTargetSource.CANONICAL_LINK, entryOrigin = origin.capture()))
        },
        openModifier = origin.modifier,
        onRendered = { app.analytics.record(AnalyticsMetric.onboardingStepDemoUsed) },
    )
}

@Composable
internal fun FirstReadingSession(locale: String, source: (String) -> kotlinx.coroutines.flow.Flow<FirstReadingResult>, onChooseLanguage: () -> Unit = {}, onOpen: (FirstReadingDocument) -> Unit = {}, openModifier: Modifier = Modifier, onRendered: () -> Unit = {}) {
    var phase by remember(locale) { mutableStateOf<FirstReadingPhase>(FirstReadingPhase.Loading) }
    var retry by remember(locale) { mutableIntStateOf(0) }
    var recorded by remember(locale) { mutableStateOf(false) }
    LaunchedEffect(locale, retry) {
        phase = FirstReadingPhase.Loading
        try {
            source(locale).collect { result ->
                phase = if (result.locale != locale) FirstReadingPhase.Failed
                else if (result is FirstReadingResult.Ready && result.validUntil != null && result.validUntil <= System.currentTimeMillis()) {
                    FirstReadingPhase.Result(FirstReadingResult.Unavailable(locale, "not_prepared", result.daily))
                } else FirstReadingPhase.Result(result)
            }
        } catch (cancelled: kotlinx.coroutines.CancellationException) { throw cancelled }
        catch (_: Exception) { phase = FirstReadingPhase.Failed }
    }
    val ready = (phase as? FirstReadingPhase.Result)?.value as? FirstReadingResult.Ready
    LaunchedEffect(ready?.validUntil) {
        val expiry = ready?.validUntil ?: return@LaunchedEffect
        kotlinx.coroutines.delay((expiry - System.currentTimeMillis()).toLong().coerceAtLeast(0))
        if ((phase as? FirstReadingPhase.Result)?.value == ready) phase = FirstReadingPhase.Result(FirstReadingResult.Unavailable(locale, "not_prepared", ready.daily))
    }
    FirstReadingContent(
        phase, { retry++ }, onChooseLanguage, onOpen,
        onRendered = { if (!recorded) { recorded = true; onRendered() } },
        openModifier = openModifier,
    )
}

@Composable
internal fun FirstReadingContent(phase: FirstReadingPhase, onRetry: () -> Unit, onChooseLanguage: () -> Unit, onOpen: (FirstReadingDocument) -> Unit, onRendered: () -> Unit = {}, openModifier: Modifier = Modifier) {
    val colors = LocalHadithlyColors.current
    val uri = androidx.compose.ui.platform.LocalUriHandler.current
    Column(
        Modifier.fillMaxSize().verticalScroll(
            rememberScrollState()
        ).padding(horizontal = Spacing.xl, vertical = 28.dp),
        verticalArrangement = Arrangement.spacedBy(Spacing.xl)
    ) {
        if (phase !is FirstReadingPhase.Result || phase.value !is FirstReadingResult.Ready) {
            Text(
                stringResource(R.string.la2_demo_title),
                style = MaterialTheme.typography.headlineLarge,
                color = colors.textPrimary
            )
        }
        when (phase) {
            FirstReadingPhase.Loading -> com.hadithly.app.core.theme.ContentSkeleton(kind = com.hadithly.app.core.theme.SkeletonKind.Daily, label = nativeText("Loading…"), modifier = Modifier.fillMaxWidth().testTag("onboarding.dailyLoading"))
            FirstReadingPhase.Failed -> {
                Text(nativeText("Reading could not load"), color = colors.textSecondary)
                TextButton(onClick = onRetry, modifier = Modifier.heightIn(min = 48.dp).testTag("onboarding.dailyRetry")) { Text(nativeText("Try again")) }
            }
            is FirstReadingPhase.Result -> when (val result = phase.value) {
                is FirstReadingResult.Unavailable -> {
                    Text(nativeText("No reading in this language is available yet."), color = colors.textSecondary, modifier = Modifier.testTag("onboarding.readingUnavailable"))
                    TextButton(onClick = onChooseLanguage, modifier = Modifier.heightIn(min = 48.dp).testTag("onboarding.chooseReadingLanguage")) { Text(nativeText("Choose another language")) }
                }
                is FirstReadingResult.Ready -> {
                    val item = result.reading
                    Text(
                        nativeText(
                            if (result.origin ==
                                com.hadithly.app.core.data.FirstReadingOrigin.DAILY
                            ) {
                                "Today's hadith"
                            } else {
                                "A first reading"
                            }
                        ),
                        style = MaterialTheme.typography.headlineLarge,
                        fontWeight = FontWeight.Bold,
                        color = colors.textPrimary,
                        modifier = Modifier.testTag("onboarding.readingOrigin")
                    )
                    Column(
                        Modifier.fillMaxWidth().insetPanel().padding(Spacing.lg),
                        verticalArrangement = Arrangement.spacedBy(Spacing.md)
                    ) {
                        Row(
                            openModifier.fillMaxWidth().heightIn(min = 48.dp)
                                .clickable { onOpen(item) }.testTag("onboarding.openReading"),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(Spacing.sm)
                        ) {
                            Icon(
                                Icons.AutoMirrored.Filled.MenuBook,
                                null,
                                tint = colors.textPrimary
                            )
                            Text(
                                item.referenceDisplay,
                                style = MaterialTheme.typography.titleMedium,
                                color = colors.textPrimary,
                                modifier = Modifier.weight(1f)
                            )
                            Icon(
                                Icons.AutoMirrored.Filled.ArrowForward,
                                null,
                                tint = colors.textPrimary
                            )
                        }
                        HorizontalDivider(color = colors.divider)
                        val sourceLabel = if (item.text.isAI) {
                            nativeText(
                                "AI translation"
                            )
                        } else {
                            item.text.sourceLabel
                        }
                        val language = SupportedLanguages.all.firstOrNull {
                            it.first ==
                                item.text.language
                        }?.second
                        val attribution = listOfNotNull(sourceLabel, language).joinToString(" · ")
                        Row(
                            Modifier.fillMaxWidth().testTag("onboarding.translationSource"),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(Spacing.sm)
                        ) {
                            if (item.text.isAI) {
                                Icon(
                                    Icons.Filled.Translate,
                                    null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(18.dp)
                                )
                            }
                            Text(
                                attribution,
                                color = colors.textSecondary,
                                style = MaterialTheme.typography.labelLarge,
                                modifier = Modifier.weight(1f)
                            )
                            item.text.sourceUrl?.let { url ->
                                IconButton(onClick = { uri.openUri(url) }) {
                                    Icon(
                                        Icons.AutoMirrored.Filled.ArrowForward,
                                        nativeText("Translation source"),
                                        tint = colors.interactive
                                    )
                                }
                            }
                        }
                        HadithReadingText(
                            arabicText = item.arabicText,
                            translation = if (item.text.kind ==
                                FirstReadingTextKind.TRANSLATION
                            ) {
                                item.text.text
                            } else {
                                null
                            },
                            translationLanguage = item.text.language,
                            textColor = colors.textPrimary,
                            translationFontSize = 20.sp,
                            translationLineHeight = 30.sp,
                            arabicVisible = item.text.kind == FirstReadingTextKind.ORIGINAL,
                            modifier = Modifier.testTag("onboarding.dailyText")
                        )
                        if (item.text.kind == FirstReadingTextKind.TRANSLATION) {
                            var arabicExpanded by remember(item.canonicalId) {
                                mutableStateOf(false)
                            }
                            HorizontalDivider(color = colors.divider)
                            ReadingDisclosure(
                                nativeText("Arabic"),
                                "onboarding.readingArabic",
                                arabicExpanded
                            ) {
                                arabicExpanded =
                                    !arabicExpanded
                            }
                            if (arabicExpanded) {
                                HadithReadingText(
                                    arabicText = item.arabicText,
                                    translation = null,
                                    translationLanguage = "ar",
                                    textColor = colors.textPrimary
                                )
                            }
                        }
                    }
                    Text(
                        com.hadithly.app.core.preferences.authenticityText(
                            item.authenticity.claimScope,
                            item.authenticity.normalizedGrade,
                            item.authenticity.sourceName
                        ),
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.textSecondary
                    )
                    var creditsExpanded by remember(item.canonicalId) { mutableStateOf(false) }
                    ReadingDisclosure(
                        nativeText("Sources"),
                        "onboarding.readingCredits",
                        creditsExpanded
                    ) {
                        creditsExpanded = !creditsExpanded
                    }
                    val originalUrl = item.referenceUrl
                    if (creditsExpanded &&
                        originalUrl != null &&
                        originalUrl != item.text.sourceUrl
                    ) {
                        TextButton(onClick = { uri.openUri(originalUrl) }) {
                            Text(nativeText("Original source"), color = colors.textSecondary)
                        }
                    }
                    if (creditsExpanded) for (credit in item.text.credits) {
                        Column(verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                            Text(nativeText(if (credit.scope == "original") "Original source" else "Translation source"), style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
                            Text(credit.attribution, style = MaterialTheme.typography.bodySmall, color = colors.textPrimary)
                            if (credit.url != null) TextButton(onClick = { uri.openUri(credit.url) }) { Text(credit.licenseName, color = colors.textSecondary) }
                            else Text(credit.licenseName, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                        }
                    }
                    LaunchedEffect(item.canonicalId, item.text.language) { withFrameNanos { }; onRendered() }
                }
            }
        }
    }
}

@Composable
fun AccentButton(text: String, onClick: () -> Unit, tag: String = "") {
    PrimaryAction(text, onClick, Modifier.testTag(tag))
}

@Composable
private fun ReadingDisclosure(title: String, tag: String, expanded: Boolean, onClick: () -> Unit) {
    val colors = LocalHadithlyColors.current
    Row(
        Modifier.fillMaxWidth().heightIn(
            min = 48.dp
        ).clickable(role = Role.Button, onClick = onClick).testTag(tag),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            title,
            color = colors.textPrimary,
            style = MaterialTheme.typography.titleMedium,
            modifier = Modifier.weight(1f)
        )
        Icon(
            if (expanded) Icons.Filled.KeyboardArrowUp else Icons.Filled.KeyboardArrowDown,
            null,
            tint = colors.textSecondary
        )
    }
}
