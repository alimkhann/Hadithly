package com.hadithly.app.features.onboarding

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.hadithly.app.BuildConfig
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.analytics.AnalyticsMetric
import com.hadithly.app.core.data.FirstReadingDocument
import com.hadithly.app.core.data.FirstReadingOrigin
import com.hadithly.app.core.data.FirstReadingResult
import com.hadithly.app.core.data.FirstReadingTextKind
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.preferences.authenticityText
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.ContentSkeleton
import com.hadithly.app.core.theme.HadithReadingText
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalWadiFixtures
import com.hadithly.app.core.theme.SemanticInk
import com.hadithly.app.core.theme.SkeletonKind
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.rememberReaderCardOrigin
import com.hadithly.app.features.settings.PreferenceSwitch
import com.hadithly.app.features.settings.ReadingLanguageChoices
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json

internal fun HadithlyApplication.firstReadingSource(
    locale: String,
    fixtures: Boolean
): Flow<FirstReadingResult> {
    if (!BuildConfig.AUTOMATION || !fixtures) return repository.observeFirstReading(locale)
    return flow {
        if (locale == "en" || locale == "ar") {
            val data = assets.open("first-reading/wadi-en.json").bufferedReader().use {
                it.readText()
            }
            val result = Json.decodeFromString<FirstReadingResult>(data) as FirstReadingResult.Ready
            if (locale == "en") {
                emit(result)
            } else {
                emit(
                    result.copy(
                        locale = locale,
                        reading = result.reading.copy(
                            text = result.reading.text.copy(
                                kind = FirstReadingTextKind.ORIGINAL,
                                language = locale,
                                text = result.reading.arabicText
                            )
                        )
                    )
                )
            }
        } else {
            emit(FirstReadingResult.Unavailable(locale, "not_prepared", null))
        }
    }.flowOn(Dispatchers.IO)
}

internal sealed interface FirstReadingPhase {
    data object Loading : FirstReadingPhase
    data object Failed : FirstReadingPhase
    data class Result(val value: FirstReadingResult) : FirstReadingPhase
}

internal class ReadingState(val phase: FirstReadingPhase, val retry: () -> Unit)

@Composable
internal fun rememberFirstReading(
    locale: String,
    source: (String) -> Flow<FirstReadingResult>
): ReadingState {
    var phase by remember(locale) { mutableStateOf<FirstReadingPhase>(FirstReadingPhase.Loading) }
    var retry by remember(locale) { mutableIntStateOf(0) }
    LaunchedEffect(locale, retry) {
        phase = FirstReadingPhase.Loading
        try {
            source(locale).collect { result ->
                phase = if (result.locale != locale) {
                    FirstReadingPhase.Failed
                } else if (result is FirstReadingResult.Ready && result.validUntil != null &&
                    result.validUntil <= System.currentTimeMillis()
                ) {
                    FirstReadingPhase.Result(
                        FirstReadingResult.Unavailable(locale, "not_prepared", result.daily)
                    )
                } else {
                    FirstReadingPhase.Result(result)
                }
            }
        } catch (
            cancelled: kotlinx.coroutines.CancellationException
        ) {
            throw cancelled
        } catch (_: Exception) {
            phase = FirstReadingPhase.Failed
        }
    }
    val ready = (phase as? FirstReadingPhase.Result)?.value as? FirstReadingResult.Ready
    LaunchedEffect(ready) {
        val expiry = ready?.validUntil ?: return@LaunchedEffect
        kotlinx.coroutines.delay((expiry - System.currentTimeMillis()).toLong().coerceAtLeast(0))
        if ((phase as? FirstReadingPhase.Result)?.value ==
            ready
        ) {
            phase =
                FirstReadingPhase.Result(
                    FirstReadingResult.Unavailable(locale, "not_prepared", ready.daily)
                )
        }
    }
    return ReadingState(phase) { retry++ }
}

@Composable
internal fun ReadingPreview(
    state: ReadingState,
    selection: FirstReadingSelection,
    open: (ReaderOpenTarget) -> Unit
) {
    val app = LocalContext.current.applicationContext as HadithlyApplication
    val preferences by app.preferences.preferences.collectAsState()
    val origin = rememberReaderCardOrigin()
    var choosingLanguage by rememberSaveable { mutableStateOf(false) }
    var recorded by remember { mutableStateOf(false) }
    FirstReadingContent(state.phase, state.retry, { choosingLanguage = true }, onOpen = { reading ->
        ReaderOpenTarget.firstReading(reading, origin.capture())?.let(open)
    }, openModifier = origin.modifier, onRendered = {
        if (!recorded) {
            recorded = true
            app.analytics.record(AnalyticsMetric.onboardingStepDemoUsed)
        }
    }, selection = selection, readingChoices = {
        ReadingLanguageChoices(
            language = preferences.translationLocale,
            availableLocales = remember { SupportedLanguages.all.map { it.first } },
            prefix = "onboarding",
            expanded = choosingLanguage,
            onToggle = { choosingLanguage = !choosingLanguage },
            onLanguage = app.preferences::setTranslationLocale
        )
        if (preferences.translationLocale != "ar") {
            PreferenceSwitch("Arabic", preferences.arabicVisible, "onboarding.visibility.arabic") {
                app.preferences.setVisibility(arabic = it)
            }
            PreferenceSwitch(
                "Translation",
                preferences.translationVisible,
                "onboarding.visibility.translation"
            ) {
                app.preferences.setVisibility(translation = it)
            }
        }
    })
}

@Composable
internal fun FirstReadingSession(
    locale: String,
    source: (String) -> Flow<FirstReadingResult>,
    onChooseLanguage: () -> Unit = {},
    onOpen: (FirstReadingDocument) -> Unit = {},
    openModifier: Modifier = Modifier,
    onRendered: () -> Unit = {}
) {
    val state = rememberFirstReading(locale, source)
    FirstReadingContent(
        state.phase,
        state.retry,
        onChooseLanguage,
        onOpen,
        onRendered,
        openModifier
    )
}

@Composable
internal fun FirstReadingContent(
    phase: FirstReadingPhase,
    onRetry: () -> Unit,
    onChooseLanguage: () -> Unit,
    onOpen: (FirstReadingDocument) -> Unit,
    onRendered: () -> Unit = {},
    openModifier: Modifier = Modifier,
    selection: FirstReadingSelection? = null,
    readingChoices: (@Composable () -> Unit)? = null
) {
    val colors = LocalHadithlyColors.current
    val scroll = rememberScrollState()
    val scope = rememberCoroutineScope()
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 24.dp).verticalScroll(scroll)
            .then(openModifier).wadiGlass().padding(22.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        readingChoices?.invoke()
        when (phase) {
            FirstReadingPhase.Loading -> ContentSkeleton(
                kind = SkeletonKind.Daily,
                label = nativeText("Loading…"),
                modifier = Modifier.fillMaxWidth().testTag("onboarding.dailyLoading")
            )
            FirstReadingPhase.Failed -> {
                Text(nativeText("Reading could not load"), color = colors.textPrimary)
                TextButton(onRetry, Modifier.testTag("onboarding.dailyRetry")) {
                    Text(nativeText("Try again"), color = colors.textPrimary)
                }
            }
            is FirstReadingPhase.Result -> when (val result = phase.value) {
                is FirstReadingResult.Unavailable -> {
                    Text(
                        nativeText("No reading in this language is available yet."),
                        color = colors.textPrimary,
                        modifier = Modifier.testTag("onboarding.readingUnavailable")
                    )
                    TextButton(
                        onClick = {
                            onChooseLanguage()
                            if (readingChoices != null) scope.launch { scroll.animateScrollTo(0) }
                        },
                        modifier = Modifier.testTag("onboarding.chooseReadingLanguage")
                    ) {
                        Text(nativeText("Choose another language"), color = colors.textPrimary)
                    }
                }
                is FirstReadingResult.Ready -> {
                    val item = result.reading
                    val grade = item.authenticity
                    val label =
                        authenticityText(grade.claimScope, grade.normalizedGrade, grade.sourceName)
                    val ink = when (
                        grade.normalizedGrade.takeIf {
                            grade.claimScope == "collection" ||
                                grade.claimScope == "hadith"
                        }
                    ) {
                        "sahih" -> SemanticInk.sahih
                        "hasan" -> SemanticInk.hasan
                        "daif" -> SemanticInk.daif
                        else -> SemanticInk.unverified
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(7.dp)
                    ) {
                        Box(
                            Modifier.size(
                                8.dp
                            ).background(ink.on(colors.background), ChromeShapes.pill).semantics {
                                contentDescription =
                                    label
                            }
                        )
                        val reference = if (item.collectionSlug ==
                            "bukhari"
                        ) {
                            "Bukhari · ${item.providerHadithId}"
                        } else {
                            item.referenceDisplay
                        }
                        Text(
                            reference,
                            style = ChromeType.label,
                            color = colors.textPrimary,
                            modifier = Modifier.testTag("onboarding.readingReference")
                        )
                    }
                    if (result.origin == FirstReadingOrigin.DAILY) {
                        Text(
                            nativeText("Today's hadith"),
                            style = ChromeType.label,
                            color = colors.textPrimary,
                            modifier = Modifier.testTag("onboarding.readingOrigin")
                        )
                    }
                    val original = item.text.kind == FirstReadingTextKind.ORIGINAL
                    Column(
                        Modifier.testTag("onboarding.dailyText"),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        if (original || selection?.showsArabic != false) {
                            HadithReadingText(
                                item.arabicText,
                                null,
                                "ar",
                                colors.textPrimary,
                                arabicFontSize = 28.sp,
                                arabicLineHeight = 43.sp
                            )
                        }
                        if (!original && selection?.showsTranslation != false) {
                            TranslationSweep(item)
                        }
                    }
                    if (item.text.isAI && selection?.showsTranslation != false) {
                        Text(
                            nativeText("AI translation"),
                            style = ChromeType.label,
                            color = colors.textPrimary
                        )
                    }
                    if (!LocalWadiFixtures.current ||
                        item.text.credits.isNotEmpty()
                    ) {
                        ReadingCredits(item, onOpen)
                    }
                    LaunchedEffect(item.canonicalId, item.text.language) {
                        withFrameNanos { }
                        onRendered()
                    }
                }
            }
        }
    }
}

@Composable
private fun ReadingCredits(item: FirstReadingDocument, onOpen: (FirstReadingDocument) -> Unit) {
    val uri = LocalUriHandler.current
    val colors = LocalHadithlyColors.current
    var expanded by remember(item.canonicalId) { mutableStateOf(false) }
    TextButton({ expanded = !expanded }, Modifier.testTag("onboarding.readingCredits")) {
        Text(nativeText("Sources"), color = colors.textPrimary)
    }
    if (!expanded) return
    Text(
        item.text.sourceLabel,
        style = ChromeType.label,
        color = colors.textPrimary,
        modifier = Modifier.testTag("onboarding.translationSource")
    )
    item.text.sourceUrl?.let { url ->
        TextButton({
            uri.openUri(url)
        }) { Text(nativeText("Translation source"), color = colors.textPrimary) }
    }
    item.referenceUrl?.takeUnless { it == item.text.sourceUrl }?.let { url ->
        TextButton({
            uri.openUri(url)
        }) { Text(nativeText("Original source"), color = colors.textPrimary) }
    }
    for (credit in item.text.credits) {
        Text(credit.attribution, style = ChromeType.label, color = colors.textPrimary)
        if (credit.url !=
            null
        ) {
            TextButton({
                uri.openUri(credit.url)
            }) { Text(credit.licenseName, color = colors.textPrimary) }
        } else {
            Text(credit.licenseName, style = ChromeType.caption, color = colors.textPrimary)
        }
    }
    TextButton({
        onOpen(item)
    }, Modifier.testTag("onboarding.openReading")) {
        Text(item.referenceDisplay, color = colors.textPrimary)
    }
}

@Composable
private fun TranslationSweep(item: FirstReadingDocument) {
    val colors = LocalHadithlyColors.current
    val motion = rememberMotionAllowed()
    val rtl = LocaleFallback.isRTL(item.text.language)
    val phase = remember(item.text) { Animatable(if (motion) 0f else 3f) }
    var layout by remember(item.text) { mutableStateOf<TextLayoutResult?>(null) }
    LaunchedEffect(phase, motion) {
        if (motion && phase.value < 3f) {
            phase.animateTo(2f, tween(1040, easing = LinearEasing))
            phase.animateTo(3f, tween(980, easing = LinearEasing))
        } else {
            phase.snapTo(3f)
        }
    }
    HadithReadingText(
        "", item.text.text, item.text.language, colors.textPrimary, arabicVisible = false,
        translationFontSize = 20.sp, translationLineHeight = 30.sp, onTranslationTextLayout = {
            layout =
                it
        },
        modifier = Modifier.drawWithContent {
            val frame = phase.value
            val lines = layout
            if (frame >= 3f) {
                drawContent()
            } else if (lines != null) {
                val sweep = if (frame < 2f) frame % 1f else frame - 2f
                val x = size.width * (if (rtl) 1.25f - 1.5f * sweep else 1.5f * sweep - .25f)
                val width = size.width * .27f
                val brush = Brush.horizontalGradient(
                    listOf(.13f, .47f, .13f).map { colors.textPrimary.copy(alpha = it) },
                    x - width,
                    x + width
                )
                val edge = if (frame <
                    2f
                ) {
                    if (rtl) size.width else 0f
                } else {
                    x.coerceIn(0f, size.width)
                }
                clipRect(left = if (rtl) edge else 0f, right = if (rtl) size.width else edge) {
                    this@drawWithContent.drawContent()
                }
                clipRect(left = if (rtl) 0f else edge, right = if (rtl) edge else size.width) {
                    for (i in 0 until lines.lineCount) {
                        val left =
                            lines.getLineLeft(i) + if (rtl) size.width - lines.size.width else 0f
                        val mid = (lines.getLineTop(i) + lines.getLineBottom(i)) * .5f
                        val h = (lines.getLineBottom(i) - lines.getLineTop(i)) * .51f
                        drawRoundRect(
                            brush,
                            Offset(left, mid - h / 2),
                            Size(lines.getLineRight(i) - lines.getLineLeft(i), h),
                            CornerRadius(h / 2)
                        )
                    }
                }
            }
        }
    )
}
