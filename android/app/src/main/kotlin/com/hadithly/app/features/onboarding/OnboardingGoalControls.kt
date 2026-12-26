package com.hadithly.app.features.onboarding

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Resources
import android.icu.text.DisplayContext
import android.icu.text.MeasureFormat
import android.icu.text.RelativeDateTimeFormatter
import android.icu.util.Measure
import android.icu.util.MeasureUnit
import android.icu.util.ULocale
import android.os.BatteryManager
import android.os.Build
import android.os.SystemClock
import android.text.format.DateFormat
import android.view.HapticFeedbackConstants
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.foundation.layout.absolutePadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.BatteryFull
import androidx.compose.material.icons.filled.Call
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.PhotoCamera
import androidx.compose.material.icons.filled.SignalCellular4Bar
import androidx.compose.material.icons.filled.Wifi
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.core.graphics.drawable.toBitmap
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.hadithly.app.R
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.HandsetPreviewColors
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalWadiScene
import com.hadithly.app.core.theme.LocalWadiSelect
import com.hadithly.app.core.theme.OnboardingGlassLayer
import com.hadithly.app.core.theme.ScenerySample
import com.hadithly.app.core.theme.WadiScene
import com.hadithly.app.core.theme.onboardingGlass
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.features.activity.ReadingGoal
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.time.format.TextStyle
import java.time.temporal.WeekFields
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

internal fun goalDuration(minutes: Int, locale: Locale): String {
    val value = minutes.coerceIn(ReadingGoal.MIN_MINUTES, ReadingGoal.MAX_MINUTES)
    val formatter = MeasureFormat.getInstance(locale, MeasureFormat.FormatWidth.NARROW)
    val measures = buildList {
        if (value >= 60) add(Measure(value / 60, MeasureUnit.HOUR))
        if (value % 60 > 0) add(Measure(value % 60, MeasureUnit.MINUTE))
    }
    return formatter.formatMeasures(*measures.toTypedArray())
}

private fun goalCopy(key: String, localeTag: String): String =
    PreviewOnboardingCopy.get(key, localeTag)

@Composable
internal fun OnboardingDailyGoal(
    localeTag: String = LocalConfiguration.current.locales[0]?.toLanguageTag() ?: "en",
    goalMinutes: Int? = null,
    onGoalMinutes: ((Int) -> Unit)? = null
) {
    val context = LocalContext.current
    val view = LocalView.current
    val colors = LocalHadithlyColors.current
    val motion = rememberMotionAllowed()
    val prefs = remember(context) { context.getSharedPreferences("reading.goal", 0) }
    var storedMinutes by remember {
        mutableIntStateOf(
            prefs.getInt("minutes", 5).coerceIn(ReadingGoal.MIN_MINUTES, ReadingGoal.MAX_MINUTES)
        )
    }
    val minutes = goalMinutes ?: storedMinutes
    var editing by remember { mutableStateOf(false) }
    var compact by remember { mutableStateOf(false) }
    var hadFocus by remember { mutableStateOf(false) }
    var sawKeyboard by remember { mutableStateOf(false) }
    var draft by remember { mutableStateOf(TextFieldValue()) }
    val requester = remember { FocusRequester() }
    val focus = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    val density = LocalDensity.current
    val imeVisible = WindowInsets.ime.getBottom(density) > 0
    val locale = remember(localeTag) { Locale.forLanguageTag(localeTag) }
    val number = remember(locale) { NumberFormat.getIntegerInstance(locale) }
    val label = goalCopy("Minutes per day", localeTag)
    fun update(candidate: Int) {
        val value = candidate.coerceIn(ReadingGoal.MIN_MINUTES, ReadingGoal.MAX_MINUTES)
        if (onGoalMinutes != null) {
            onGoalMinutes(value)
        } else {
            storedMinutes = value
            prefs.edit().putInt("minutes", value).apply()
        }
    }
    fun finishEditing() {
        focus.clearFocus()
        keyboard?.hide()
        editing = false
    }
    fun beginEditing() {
        val text = minutes.toString()
        draft = TextFieldValue(text, TextRange(0, text.length))
        compact = true
        hadFocus = false
        sawKeyboard = false
        editing = true
    }
    LaunchedEffect(editing) {
        if (editing) {
            requester.requestFocus()
            keyboard?.show()
        }
    }
    LaunchedEffect(editing, imeVisible) {
        if (editing) {
            if (imeVisible) {
                sawKeyboard = true
            } else if (sawKeyboard) {
                finishEditing()
            }
        } else if (!imeVisible && compact) {
            // The departing page may still be fading out after Continue clears
            // focus. Keep the card near the title until the IME has retired.
            if (motion) delay(300)
            compact = false
        }
    }
    val compactProgress by animateFloatAsState(
        if (compact) 1f else 0f,
        tween(if (motion) 240 else 0),
        label = "daily goal keyboard"
    )

    val cardContent: @Composable ColumnScope.() -> Unit = {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                label,
                color = colors.textSecondary,
                style = ChromeType.section.copy(fontSize = 17.sp, lineHeight = 22.sp)
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                val style = ChromeType.rootHeading.copy(
                    fontSize = 48.sp,
                    lineHeight = 58.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = colors.textPrimary,
                    fontFeatureSettings = "tnum"
                )
                Box(
                    Modifier.weight(1f).heightIn(min = 58.dp),
                    contentAlignment = Alignment.CenterStart
                ) {
                    if (editing) {
                        BasicTextField(
                            value = draft,
                            onValueChange = { raw ->
                                val digits = raw.text.mapNotNull {
                                    it.digitToIntOrNull()
                                }.joinToString("")
                                val significant = digits.trimStart('0')
                                val normalized = when {
                                    digits.isEmpty() -> ""
                                    significant.isEmpty() -> "0"
                                    significant.length > 4 -> ReadingGoal.MAX_MINUTES.toString()
                                    else -> significant.toInt().coerceAtMost(
                                        ReadingGoal.MAX_MINUTES
                                    ).toString()
                                }
                                draft =
                                    if (raw.text ==
                                        normalized
                                    ) {
                                        raw
                                    } else {
                                        TextFieldValue(normalized, TextRange(normalized.length))
                                    }
                                normalized.toIntOrNull()?.takeIf {
                                    it > 0 && it != minutes
                                }?.let(::update)
                            },
                            modifier = Modifier.fillMaxWidth().focusRequester(requester)
                                .onFocusChanged {
                                    if (it.isFocused) {
                                        hadFocus = true
                                    } else if (hadFocus) {
                                        editing = false
                                    }
                                }.semantics {
                                    contentDescription = label
                                }.testTag("onboarding.dailyMinutes.field"),
                            keyboardOptions = KeyboardOptions(
                                keyboardType = KeyboardType.Number,
                                imeAction = ImeAction.Done
                            ),
                            keyboardActions = KeyboardActions(onDone = { finishEditing() }),
                            cursorBrush = SolidColor(colors.textPrimary),
                            textStyle = style,
                            singleLine = true
                        )
                    } else {
                        Text(
                            goalDuration(minutes, locale),
                            modifier = Modifier.fillMaxWidth().heightIn(min = 58.dp)
                                .clickable(role = Role.Button) {
                                    view.performAppHapticFeedback(
                                        HapticFeedbackConstants.KEYBOARD_TAP
                                    )
                                    beginEditing()
                                }.testTag("onboarding.dailyMinutes"),
                            style = style,
                            autoSize = TextAutoSize.StepBased(
                                minFontSize = 26.sp,
                                maxFontSize = 48.sp,
                                stepSize = 1.sp
                            ),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
                val editInteraction = remember { MutableInteractionSource() }
                val editingPressed by editInteraction.collectIsPressedAsState()
                Box(
                    Modifier.size(
                        48.dp
                    ).clickable(
                        interactionSource = editInteraction,
                        indication = null,
                        role = Role.Button
                    ) {
                        view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                        if (editing) finishEditing() else beginEditing()
                    },
                    contentAlignment = Alignment.Center
                ) {
                    Box(
                        Modifier.size(44.dp).onboardingGlass(
                            ChromeShapes.pill,
                            pressed = editingPressed,
                            layer = OnboardingGlassLayer.Embedded
                        ),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            if (editing) Icons.Filled.Check else Icons.Filled.Edit,
                            if (editing) goalCopy("Done", localeTag) else label,
                            tint = colors.textPrimary,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }
            }
        }
        val rows = if (density.fontScale >
            1.35f
        ) {
            listOf(listOf(5, 10), listOf(15, 20))
        } else {
            listOf(listOf(5, 10, 15, 20))
        }
        rows.forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { candidate ->
                    GoalOption(
                        text = number.format(candidate),
                        selected = candidate == minutes,
                        modifier = Modifier.weight(1f).testTag("onboarding.dailyGoal.$candidate"),
                        visualHeight = 44.dp,
                        onClick = {
                            finishEditing()
                            if (candidate !=
                                minutes
                            ) {
                                view.performAppHapticFeedback(
                                    HapticFeedbackConstants.CLOCK_TICK
                                )
                            }
                            update(candidate)
                        }
                    )
                }
            }
        }
    }
    if (onGoalMinutes != null) {
        Column(
            Modifier.fillMaxWidth().onboardingGlass().padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            content = cardContent
        )
        return
    }
    val window = LocalWindowInfo.current.containerSize
    var availableTopY by remember(window) { mutableIntStateOf(window.height / 2) }
    var cardHeight by remember { mutableIntStateOf(0) }
    BoxWithConstraints(
        Modifier.fillMaxSize().onGloballyPositioned { coordinates ->
            val page = coordinates.parentLayoutCoordinates?.parentLayoutCoordinates
            val top = if (page != null && page.size.height > coordinates.size.height) {
                page.positionInRoot().y + page.size.height - coordinates.size.height
            } else {
                coordinates.positionInRoot().y
            }
            availableTopY = top.roundToInt()
        },
        contentAlignment = Alignment.TopCenter
    ) {
        Column(
            Modifier.fillMaxWidth().offset {
                val measured = if (cardHeight > 0) cardHeight else 196.dp.roundToPx()
                val maxTop = (maxHeight.roundToPx() - measured).coerceAtLeast(0)
                val centered = (window.height / 2 - availableTopY - measured / 2).coerceIn(
                    0,
                    maxTop
                )
                val nearTitle = 8.dp.roundToPx().coerceAtMost(maxTop)
                IntOffset(
                    0,
                    (centered + (nearTitle - centered) * compactProgress).roundToInt().coerceIn(
                        0,
                        maxTop
                    )
                )
            }.padding(horizontal = 24.dp).heightIn(max = maxHeight)
                .onSizeChanged { cardHeight = it.height }
                .onboardingGlass().verticalScroll(rememberScrollState()).padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            content = cardContent
        )
    }
}

@Composable
private fun GoalOption(
    text: String,
    selected: Boolean,
    modifier: Modifier,
    fullName: String = text,
    checkable: Boolean = false,
    visualHeight: Dp? = null,
    animateSelection: Boolean = false,
    onClick: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val glass = Modifier.onboardingGlass(
        CircleShape,
        selected = selected && !animateSelection,
        pressed = pressed,
        layer = OnboardingGlassLayer.Embedded,
        fillsSelection = true
    )
    val input = if (checkable) {
        Modifier.toggleable(
            selected,
            interactionSource = interaction,
            indication = null,
            role = Role.Checkbox,
            onValueChange = { onClick() }
        )
    } else {
        Modifier.selectable(
            selected,
            interactionSource = interaction,
            indication = null,
            role = Role.RadioButton,
            onClick = onClick
        )
    }
    Box(
        modifier.heightIn(min = 48.dp)
            .then(if (visualHeight == null) glass else Modifier)
            .then(input)
            .semantics { contentDescription = fullName },
        contentAlignment = Alignment.Center
    ) {
        val ink = if (selected) colors.onInteractive else colors.textPrimary
        if (visualHeight == null) {
            Text(text, color = ink, style = ChromeType.section)
        } else if (!animateSelection) {
            Box(
                Modifier.fillMaxWidth().height(visualHeight).then(glass),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text,
                    color = ink,
                    style = ChromeType.section.copy(fontSize = 17.sp, lineHeight = 22.sp)
                )
            }
        } else {
            val motion = rememberMotionAllowed()
            val fill by animateFloatAsState(
                if (selected) 1f else 0f,
                tween(if (motion) 160 else 0),
                label = "weekday selection"
            )
            val textInk by animateColorAsState(
                ink,
                tween(if (motion) 160 else 0),
                label = "weekday text"
            )
            val scale by animateFloatAsState(
                if (motion &&
                    pressed
                ) {
                    .975f
                } else {
                    1f
                },
                tween(if (motion) 130 else 0),
                label = "weekday touch"
            )
            Box(
                Modifier.fillMaxWidth().height(visualHeight)
                    .graphicsLayer {
                        scaleX = scale
                        scaleY = scale
                    }
                    .then(glass).background(colors.interactive.copy(alpha = fill), CircleShape),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text,
                    color = textInk,
                    style = ChromeType.section.copy(fontSize = 17.sp, lineHeight = 22.sp),
                    maxLines = 1,
                    autoSize = TextAutoSize.StepBased(
                        minFontSize = 13.sp,
                        maxFontSize = 17.sp,
                        stepSize = 1.sp
                    )
                )
            }
        }
    }
}

@Composable
internal fun OnboardingWeeklyGoal(
    localeTag: String = LocalConfiguration.current.locales[0]?.toLanguageTag() ?: "en",
    goalDays: Int? = null,
    onGoalDays: ((Int) -> Unit)? = null
) {
    val context = LocalContext.current
    val view = LocalView.current
    val colors = LocalHadithlyColors.current
    val prefs = remember(context) { context.getSharedPreferences("reading.goal", 0) }
    var storedDays by remember { mutableIntStateOf(prefs.getInt("days", 127).coerceIn(0, 127)) }
    val days = goalDays ?: storedDays
    val locale = remember(localeTag) { Locale.forLanguageTag(localeTag) }
    val number = remember(locale) { NumberFormat.getIntegerInstance(locale) }
    val weekdays =
        remember(locale) { List(7) { WeekFields.of(locale).firstDayOfWeek.plus(it.toLong()) } }
    val window = LocalWindowInfo.current.containerSize
    var availableCenterY by remember(window) { mutableIntStateOf(window.height / 2) }
    var panelHeight by remember { mutableIntStateOf(0) }
    BoxWithConstraints(
        (
            if (onGoalDays !=
                null
            ) {
                Modifier.fillMaxWidth()
            } else {
                Modifier.fillMaxSize()
            }
            ).onGloballyPositioned { coordinates ->
            val page = coordinates.parentLayoutCoordinates?.parentLayoutCoordinates
            val top = if (page != null && page.size.height > coordinates.size.height) {
                page.positionInRoot().y + page.size.height - coordinates.size.height
            } else {
                coordinates.positionInRoot().y
            }
            availableCenterY = (top + coordinates.size.height / 2f).roundToInt()
        },
        contentAlignment = Alignment.Center
    ) {
        // Seven compact weekday buttons match the iOS grid. Narrow and enlarged-text
        // configurations wrap instead of stealing space from an accessible hit area.
        val innerWidth = maxWidth - if (onGoalDays != null) 24.dp else 72.dp
        val columns = when {
            LocalDensity.current.fontScale > 1.35f -> 3
            innerWidth >= 320.dp -> 7
            else -> 4
        }
        val headline = ChromeType.section.copy(fontSize = 17.sp, lineHeight = 22.sp)
        val position = if (onGoalDays != null) {
            Modifier.fillMaxWidth()
        } else {
            Modifier.fillMaxWidth().offset {
                val measured = if (panelHeight > 0) panelHeight else 110.dp.roundToPx()
                val availableShift = ((maxHeight.roundToPx() - measured) / 2).coerceAtLeast(0)
                IntOffset(
                    0,
                    (window.height / 2 - availableCenterY).coerceIn(-availableShift, availableShift)
                )
            }.padding(horizontal = 24.dp).heightIn(max = maxHeight)
                .onSizeChanged { panelHeight = it.height }
        }
        Column(
            position.onboardingGlass().then(
                if (onGoalDays != null) Modifier else Modifier.verticalScroll(rememberScrollState())
            ).padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    goalCopy("Reading days", localeTag),
                    color = colors.textPrimary,
                    style = headline,
                    modifier = Modifier.weight(1f)
                )
                Text(
                    "${number.format(Integer.bitCount(days))} / ${number.format(7)}",
                    color = colors.textPrimary,
                    style = headline.copy(fontFeatureSettings = "tnum"),
                    modifier = Modifier.testTag("onboarding.weeklyGoal")
                )
            }
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                weekdays.chunked(columns).forEach { row ->
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        row.forEach { day ->
                            val bit = 1 shl (day.value - 1)
                            val short = if (locale.language == "ru") {
                                // Russian narrow symbols repeat П/В/С; two letters
                                // uniquely identify the weekday without relying on position.
                                day.getDisplayName(TextStyle.SHORT_STANDALONE, locale)
                                    .trimEnd('.').replaceFirstChar { it.titlecase(locale) }
                            } else {
                                day.getDisplayName(TextStyle.NARROW_STANDALONE, locale)
                            }
                            GoalOption(
                                text = short,
                                selected = days and bit != 0,
                                modifier = Modifier.weight(
                                    1f
                                ).testTag("onboarding.day.${day.name}"),
                                fullName = day.getDisplayName(TextStyle.FULL_STANDALONE, locale),
                                checkable = true,
                                visualHeight = 44.dp,
                                animateSelection = true,
                                onClick = {
                                    val updated = days xor bit
                                    if (onGoalDays != null) {
                                        onGoalDays(updated)
                                    } else {
                                        storedDays = updated
                                        prefs.edit().putInt("days", updated).apply()
                                    }
                                    view.performAppHapticFeedback(
                                        HapticFeedbackConstants.CLOCK_TICK
                                    )
                                }
                            )
                        }
                        repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
            }
        }
    }
}

@Composable
internal fun OnboardingThemePicker(
    localeTag: String = LocalConfiguration.current.locales[0]?.toLanguageTag()
        ?: "en"
) {
    val scene = LocalWadiScene.current
    val select = LocalWadiSelect.current
    val currentSelect by rememberUpdatedState(select)
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    val motion = rememberMotionAllowed()
    val scope = rememberCoroutineScope()
    val pager = rememberPagerState(initialPage = scene.ordinal) { WadiScene.entries.size }
    var tapTarget by remember { mutableStateOf<Int?>(null) }
    var chosenPage by remember { mutableIntStateOf(scene.ordinal) }
    fun choose(page: Int) {
        if (page == chosenPage) return
        chosenPage = page
        currentSelect(WadiScene.entries[page])
        view.performAppHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
    }
    LaunchedEffect(scene) {
        // External preference changes follow the actual selection. A tap already owns
        // its pager animation, so that animation must not be replaced with a jump.
        if (tapTarget == null && !pager.isScrollInProgress) {
            chosenPage = scene.ordinal
            if (pager.settledPage != scene.ordinal) pager.scrollToPage(scene.ordinal)
        }
    }
    LaunchedEffect(pager) {
        var previous = pager.settledPage
        snapshotFlow { pager.settledPage }.collect { settled ->
            if (settled != previous) {
                previous = settled
                if (tapTarget == null || tapTarget == settled) choose(settled)
            }
        }
    }
    val window = LocalWindowInfo.current.containerSize
    var availableCenterY by remember(window) { mutableIntStateOf(window.height / 2) }
    BoxWithConstraints(
        Modifier.fillMaxSize().onGloballyPositioned { coordinates ->
            // Theme lives below a wrapping title and above the footer. Anchor its
            // group to the physical viewport, not the midpoint of that leftover space.
            // Measure against the enclosing unanimated page layout rather than its
            // animated content Box, so the route's entering motion remains intact.
            val page = coordinates.parentLayoutCoordinates?.parentLayoutCoordinates
            val top = if (page != null && page.size.height > coordinates.size.height) {
                page.positionInRoot().y + page.size.height - coordinates.size.height
            } else {
                coordinates.positionInRoot().y
            }
            availableCenterY = (top + coordinates.size.height / 2f).roundToInt()
        },
        contentAlignment = Alignment.Center
    ) {
        val fontScale = LocalDensity.current.fontScale
        val labelHeight = 44.dp * fontScale.coerceAtLeast(1f)
        val width =
            minOf(
                170.dp,
                maxWidth * .44f,
                ((maxHeight - labelHeight - 8.dp) * (166f / 204f)).coerceAtLeast(48.dp)
            )
        val artHeight = width * (204f / 166f)
        val groupHeight = artHeight + 8.dp + labelHeight
        HorizontalPager(
            state = pager,
            modifier = Modifier.fillMaxWidth().offset {
                val availableShift = ((maxHeight - groupHeight) / 2).roundToPx().coerceAtLeast(0)
                val shift = (window.height / 2 - availableCenterY).coerceIn(
                    -availableShift,
                    availableShift
                )
                IntOffset(0, shift)
            }.testTag("onboarding.scenery"),
            contentPadding = PaddingValues(horizontal = (maxWidth - width) / 2),
            pageSpacing = 8.dp
        ) { page ->
            val item = WadiScene.entries[page]
            val selected = item == scene
            val interaction = remember { MutableInteractionSource() }
            val pressed by interaction.collectIsPressedAsState()
            val pressScale by animateFloatAsState(
                if (motion && pressed) .98f else 1f,
                tween(if (motion) 130 else 0),
                label = "scenery touch"
            )
            val outline by animateColorAsState(
                if (selected) colors.interactive.copy(alpha = .68f) else Color.Transparent,
                tween(if (motion) 220 else 0),
                label = "scenery selection"
            )
            val labelInk by animateColorAsState(
                if (selected) colors.textPrimary else colors.textSecondary,
                tween(if (motion) 220 else 0),
                label = "scenery label"
            )
            Column(
                Modifier.graphicsLayer {
                    val delta = abs(
                        page - pager.currentPage - pager.currentPageOffsetFraction
                    ).coerceAtMost(1f)
                    scaleX = if (motion) (1f - delta * .17f) * pressScale else 1f
                    scaleY = scaleX
                    alpha = if (motion) 1f - delta * .23f else 1f
                }.selectable(
                    selected = selected,
                    interactionSource = interaction,
                    indication = null,
                    role = Role.RadioButton,
                    onClick = {
                        tapTarget = page
                        choose(page)
                        scope.launch {
                            try {
                                if (motion) {
                                    pager.animateScrollToPage(
                                        page
                                    )
                                } else {
                                    pager.scrollToPage(page)
                                }
                            } finally {
                                if (tapTarget == page) tapTarget = null
                            }
                        }
                    }
                ).testTag("onboarding.theme.${item.name}"),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                val shape = RoundedCornerShape(27.dp)
                Box(
                    Modifier.width(
                        width
                    ).height(artHeight).onboardingGlass(shape, pressed = pressed)
                        .border(1.5.dp, outline, shape).padding(5.dp)
                ) {
                    ScenerySample(item, Modifier.fillMaxSize().clip(RoundedCornerShape(22.dp)))
                }
                Spacer(Modifier.height(8.dp))
                Box(
                    Modifier.width(width).height(labelHeight),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        goalCopy(item.title, localeTag),
                        color = labelInk,
                        style = ChromeType.section.copy(fontSize = 17.sp, lineHeight = 22.sp),
                        textAlign = TextAlign.Center,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }
    }
}

/** A visual illustration only, not a posted system notification. Permission belongs to the flow. */
@Composable
internal fun OnboardingNotificationPreview(
    hadith: String? = null,
    source: String? = null,
    localeTag: String = LocalConfiguration.current.locales[0]?.toLanguageTag() ?: "en"
) {
    val context = LocalContext.current
    val view = LocalView.current
    val colors = LocalHadithlyColors.current
    val motion = rememberMotionAllowed()
    val largeType = LocalDensity.current.fontScale > 1.35f
    val animatePreview = motion && !largeType
    val locale = remember(localeTag) { Locale.forLanguageTag(localeTag) }
    val scene = LocalWadiScene.current
    val prefs = remember(context) { context.getSharedPreferences("reading.goal", 0) }
    val minutes =
        remember(prefs) {
            prefs.getInt("minutes", 5).coerceIn(ReadingGoal.MIN_MINUTES, ReadingGoal.MAX_MINUTES)
        }
    val passage = hadith?.trim()?.takeIf { it.isNotEmpty() }
    val attribution = source?.trim()?.takeIf { it.isNotEmpty() }
    val readingTitle = goalCopy("Reading goal", localeTag)
    val readingTime = goalCopy("Time to read", localeTag)
    val dailyTitle = goalCopy("Daily hadith", localeTag)
    val duration = goalDuration(minutes, locale)
    val previewLabel = goalCopy("Notification preview", localeTag)
    val relativeTime = remember(locale) {
        RelativeDateTimeFormatter.getInstance(
            ULocale.forLocale(locale),
            null,
            RelativeDateTimeFormatter.Style.SHORT,
            DisplayContext.CAPITALIZATION_NONE
        )
    }
    val resources = LocalResources.current
    val configuration = LocalConfiguration.current
    val appIcon = remember(context, resources, configuration) {
        runCatching {
            resources.getDrawable(context.applicationInfo.icon, context.theme)
                ?.toBitmap(144, 144)?.asImageBitmap()
        }.getOrNull()
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var goalEmittedAt by remember {
        mutableStateOf(if (animatePreview) null else SystemClock.elapsedRealtime())
    }
    var dailyEmittedAt by remember(passage) {
        mutableStateOf(
            if (animatePreview ||
                passage == null
            ) {
                null
            } else {
                SystemClock.elapsedRealtime()
            }
        )
    }
    val goalVisible = goalEmittedAt != null
    val dailyVisible = dailyEmittedAt != null
    var now by remember { mutableStateOf(Date()) }
    var elapsedNow by remember { mutableStateOf(SystemClock.elapsedRealtime()) }
    fun refreshTime() {
        now = Date()
        elapsedNow = SystemClock.elapsedRealtime()
    }
    fun arrivalHaptic() {
        // This represents an in-app notification arrival without posting a real one.
        // The view's platform haptic honors the device user's haptic preferences.
        if (!view.hasWindowFocus() || !view.isShown) return
        view.performAppHapticFeedback(
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                HapticFeedbackConstants.CONFIRM
            } else {
                HapticFeedbackConstants.CONTEXT_CLICK
            }
        )
    }
    LaunchedEffect(lifecycle, goalEmittedAt, dailyEmittedAt) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            val filter = IntentFilter().apply {
                addAction(Intent.ACTION_TIME_TICK)
                addAction(Intent.ACTION_TIME_CHANGED)
                addAction(Intent.ACTION_TIMEZONE_CHANGED)
                addAction(Intent.ACTION_DATE_CHANGED)
            }
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {
                    refreshTime()
                }
            }
            ContextCompat.registerReceiver(
                context,
                receiver,
                filter,
                ContextCompat.RECEIVER_NOT_EXPORTED
            )
            try {
                while (true) {
                    refreshTime()
                    // Wake at the next displayed clock or relative-age boundary, not on every frame.
                    val untilClock = 60_000L - now.time % 60_000L
                    val untilAge = listOfNotNull(goalEmittedAt, dailyEmittedAt)
                        .minOfOrNull { emitted ->
                            val age = (elapsedNow - emitted).coerceAtLeast(0)
                            val interval = when {
                                age < 3_600_000L -> 60_000L
                                age < 86_400_000L -> 3_600_000L
                                else -> 86_400_000L
                            }
                            interval - age % interval
                        } ?: 60_000L
                    delay(minOf(untilClock, untilAge).coerceAtLeast(1L))
                }
            } finally {
                context.unregisterReceiver(receiver)
            }
        }
    }
    // The reading-goal arrival is independent of the async hadith source.
    // A late cache/delivery result must not restart or suppress its animation.
    LaunchedEffect(lifecycle, animatePreview) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            if (goalEmittedAt == null) {
                if (animatePreview) delay(1850)
                goalEmittedAt = SystemClock.elapsedRealtime()
                refreshTime()
                if (animatePreview) arrivalHaptic()
            }
        }
    }
    LaunchedEffect(lifecycle, animatePreview, passage, goalEmittedAt) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            val goalTime = goalEmittedAt ?: return@repeatOnLifecycle
            if (passage != null && dailyEmittedAt == null) {
                if (animatePreview) {
                    delay(
                        (goalTime + 3600L - SystemClock.elapsedRealtime()).coerceAtLeast(0L)
                    )
                }
                dailyEmittedAt = SystemClock.elapsedRealtime()
                refreshTime()
                if (animatePreview) arrivalHaptic()
            }
        }
    }
    fun timestamp(emitted: Long?): String {
        val age = ((elapsedNow - (emitted ?: elapsedNow)).coerceAtLeast(0)) / 60_000L
        return when {
            age == 0L -> relativeTime.format(
                RelativeDateTimeFormatter.Direction.PLAIN,
                RelativeDateTimeFormatter.AbsoluteUnit.NOW
            )
            age < 60L -> relativeTime.format(
                age.toDouble(),
                RelativeDateTimeFormatter.Direction.LAST,
                RelativeDateTimeFormatter.RelativeUnit.MINUTES
            )
            age < 1440L -> relativeTime.format(
                (age / 60L).toDouble(),
                RelativeDateTimeFormatter.Direction.LAST,
                RelativeDateTimeFormatter.RelativeUnit.HOURS
            )
            else -> relativeTime.format(
                (age / 1440L).toDouble(),
                RelativeDateTimeFormatter.Direction.LAST,
                RelativeDateTimeFormatter.RelativeUnit.DAYS
            )
        }.orEmpty()
    }
    if (largeType) {
        Column(
            Modifier.fillMaxWidth().padding(
                horizontal = 24.dp
            ).verticalScroll(rememberScrollState()).onboardingGlass().padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(readingTitle, color = colors.textPrimary, style = ChromeType.section)
            Text("$readingTime\n$duration", color = colors.textPrimary, style = ChromeType.body)
            if (passage != null) {
                Text(dailyTitle, color = colors.textPrimary, style = ChromeType.section)
                Text(passage, color = colors.textPrimary, style = ChromeType.body)
                attribution?.let {
                    Text(it, color = colors.textSecondary, style = ChromeType.caption)
                }
            }
        }
        return
    }
    val fullDescription = listOf(
        previewLabel,
        readingTitle,
        readingTime,
        duration,
        dailyTitle.takeIf {
            passage !=
                null
        }.orEmpty(),
        passage.orEmpty(),
        attribution.orEmpty()
    ).filter { it.isNotEmpty() }.joinToString(". ")
    // The phone clock follows its system locale, not the in-app language.
    val applicationLocale = LocalConfiguration.current.locales[0] ?: Locale.ENGLISH
    val systemLocale = Resources.getSystem().configuration.locales[0] ?: applicationLocale
    val twentyFourHour = DateFormat.is24HourFormat(context)
    val clock = remember(now, systemLocale, twentyFourHour) {
        SimpleDateFormat(if (twentyFourHour) "HH:mm" else "h:mm", systemLocale).format(now)
    }
    val meridiem = if (twentyFourHour) {
        null
    } else {
        remember(now, systemLocale) {
            SimpleDateFormat("a", systemLocale).format(now)
        }
    }
    val date = remember(locale, now) {
        SimpleDateFormat(DateFormat.getBestDateTimePattern(locale, "EEE MMM d"), locale).format(now)
    }
    val batteryLevel = remember(context, now) {
        context.getSystemService(
            BatteryManager::class.java
        )?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            ?.takeIf { it in 0..100 }
    }
    val batteryLabel =
        remember(batteryLevel, systemLocale) {
            batteryLevel?.let { NumberFormat.getIntegerInstance(systemLocale).format(it) }
        }
    val dim by animateFloatAsState(
        if (dailyVisible) {
            .31f
        } else if (goalVisible) {
            .23f
        } else {
            .10f
        },
        tween(if (animatePreview) 360 else 0),
        label = "lockscreen notification dim"
    )
    val arrivalDuration = if (animatePreview) 360 else 0

    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        // Galaxy S26 Ultra body 78.1 × 163.6 mm, matching the website model.
        // The slim black bezel, single punch
        // hole and right-side rocker distinguish it from an iPhone frame.
        val aspect = 78.1f / 163.6f
        val w = minOf(276.dp, maxWidth * .64f, maxHeight * aspect)
        val scale = (w / 250.dp).coerceAtLeast(.4f)
        val h = w / aspect
        val bodyShape = RoundedCornerShape(23.dp * scale)
        val screenShape = RoundedCornerShape(16.dp * scale)
        val metal = Brush.linearGradient(
            HandsetPreviewColors.frameGradient
        )
        Box(
            Modifier.width(w).height(h).clearAndSetSemantics {
                contentDescription = fullDescription
            }
        ) {
            Box(
                Modifier.align(AbsoluteAlignment.TopRight).absoluteOffset(
                    x = 1.5.dp * scale,
                    y =
                    h * .19f
                ).size(3.dp * scale, h * .12f)
                    .background(HandsetPreviewColors.sideButton, RoundedCornerShape(2.dp * scale))
            )
            Box(
                Modifier.align(AbsoluteAlignment.TopRight).absoluteOffset(
                    x = 1.5.dp * scale,
                    y =
                    h * .37f
                ).size(3.dp * scale, h * .08f)
                    .background(HandsetPreviewColors.sideButton, RoundedCornerShape(2.dp * scale))
            )
            Box(
                Modifier.fillMaxSize()
                    .shadow(5.dp * scale, bodyShape).clip(bodyShape).background(metal)
                    .border(.8.dp, Color.White.copy(alpha = .33f), bodyShape)
                    .padding(
                        3.5.dp * scale
                    ).clip(RoundedCornerShape(19.dp * scale)).background(Color.Black)
                    .padding(4.5.dp * scale).clip(screenShape).background(Color.Black)
            ) {
                ScenerySample(scene, Modifier.fillMaxSize())
                Box(
                    Modifier.fillMaxSize().background(
                        Brush.verticalGradient(
                            0f to Color.Black.copy(alpha = .27f),
                            .40f to Color.Transparent,
                            1f to Color.Black.copy(alpha = .23f)
                        )
                    )
                )
                Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = dim)))

                // One UI Cards mode retains the single central front camera and compact status row.
                Box(
                    Modifier.align(
                        Alignment.TopCenter
                    ).padding(top = 8.dp * scale).size(8.dp * scale)
                        .clip(CircleShape).background(Color.Black)
                )
                Row(
                    Modifier.align(AbsoluteAlignment.TopRight).absolutePadding(
                        top = 8.dp * scale,
                        right =
                        10.dp * scale
                    ),
                    horizontalArrangement = Arrangement.spacedBy(2.dp * scale),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    listOf(Icons.Filled.SignalCellular4Bar, Icons.Filled.Wifi).forEach { symbol ->
                        Icon(
                            symbol,
                            contentDescription = null,
                            tint = Color.White,
                            modifier = Modifier.size(9.dp * scale)
                        )
                    }
                    if (batteryLabel != null) {
                        Box(
                            Modifier.height(
                                9.dp * scale
                            ).clip(CircleShape).background(Color.White.copy(alpha = .94f))
                                .padding(horizontal = 3.dp * scale),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                batteryLabel,
                                color = HandsetPreviewColors.batteryInk,
                                fontSize = (6.8f * scale).sp,
                                lineHeight = (8f * scale).sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    } else {
                        Icon(
                            Icons.Filled.BatteryFull,
                            contentDescription = null,
                            tint = Color.White,
                            modifier = Modifier.size(9.dp * scale)
                        )
                    }
                }
                Icon(
                    Icons.Filled.Lock,
                    contentDescription = null,
                    tint = Color.White,
                    modifier = Modifier.align(
                        Alignment.TopCenter
                    ).padding(top = 25.dp * scale).size(11.dp * scale)
                )

                Column(
                    Modifier.fillMaxWidth().padding(horizontal = 11.dp * scale).padding(
                        top =
                        47.dp * scale,
                        bottom = 62.dp * scale
                    ),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    // Samsung's default clock style shows the date below the clock.
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp * scale)) {
                        Text(
                            clock,
                            color = Color.White,
                            fontSize = (46 * scale).sp,
                            lineHeight = (
                                55 *
                                    scale
                                ).sp,
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                            modifier = Modifier.alignByBaseline(),
                            style = androidx.compose.ui.text.TextStyle(fontFeatureSettings = "tnum")
                        )
                        meridiem?.let {
                            Text(
                                it,
                                color = Color.White.copy(alpha = .94f),
                                fontSize = (15 * scale).sp,
                                fontWeight = FontWeight.Medium,
                                modifier = Modifier.alignByBaseline(),
                                maxLines = 1
                            )
                        }
                    }
                    Text(
                        date,
                        color = Color.White,
                        fontSize = (13 * scale).sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1
                    )
                    Spacer(Modifier.height(17.dp * scale))
                    // One UI sorts the newest notification first. Expanding the new
                    // card's actual height moves the earlier card down without a jump.
                    Column {
                        AnimatedVisibility(
                            dailyVisible && passage != null,
                            enter = fadeIn(tween(arrivalDuration)) +
                                slideInVertically(tween(arrivalDuration)) { -it / 5 } +
                                expandVertically(tween(arrivalDuration), expandFrom = Alignment.Top)
                        ) {
                            SamsungNotificationCard(
                                dailyTitle,
                                passage.orEmpty(),
                                attribution,
                                timestamp(dailyEmittedAt),
                                appIcon,
                                scale,
                                modifier = Modifier.padding(bottom = 6.dp * scale)
                            )
                        }
                        AnimatedVisibility(
                            goalVisible,
                            enter = fadeIn(tween(arrivalDuration)) +
                                slideInVertically(tween(arrivalDuration)) { -it / 5 } +
                                expandVertically(tween(arrivalDuration), expandFrom = Alignment.Top)
                        ) {
                            SamsungNotificationCard(
                                readingTitle,
                                "$readingTime\n$duration",
                                null,
                                timestamp(goalEmittedAt),
                                appIcon,
                                scale
                            )
                        }
                    }
                }

                // Native phone and camera shortcuts, just as on the Samsung lockscreen.
                Box(
                    Modifier.align(AbsoluteAlignment.BottomLeft).absolutePadding(
                        left =
                        18.dp * scale,
                        bottom = 26.dp * scale
                    )
                        .size(
                            27.dp * scale
                        ).clip(CircleShape).background(Color.White.copy(alpha = .21f)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Filled.Call,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(14.dp * scale)
                    )
                }
                Box(
                    Modifier.align(AbsoluteAlignment.BottomRight).absolutePadding(
                        right =
                        18.dp * scale,
                        bottom = 26.dp * scale
                    )
                        .size(
                            27.dp * scale
                        ).clip(CircleShape).background(Color.White.copy(alpha = .21f)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Filled.PhotoCamera,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(14.dp * scale)
                    )
                }
                Box(
                    Modifier.align(Alignment.BottomCenter).padding(bottom = 7.dp * scale)
                        .size(
                            68.dp * scale,
                            2.dp * scale
                        ).clip(CircleShape).background(Color.White.copy(alpha = .83f))
                )
            }
        }
    }
}

@Composable
private fun SamsungNotificationCard(
    title: String,
    body: String,
    attribution: String?,
    nowLabel: String,
    appIcon: ImageBitmap?,
    scale: Float,
    modifier: Modifier = Modifier
) {
    // Native, dark One UI notification card rather than a Hadithly glass surface.
    Row(
        modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp * scale))
            .background(
                HandsetPreviewColors.notificationSurface.copy(alpha = .92f)
            ).padding(10.dp * scale),
        verticalAlignment = Alignment.Top,
        horizontalArrangement = Arrangement.spacedBy(8.dp * scale)
    ) {
        if (appIcon != null) {
            Image(
                appIcon,
                contentDescription = null,
                modifier = Modifier.size(28.dp * scale).clip(RoundedCornerShape(8.dp * scale))
            )
        } else {
            // The bundled wordmark is part of our actual adaptive launcher icon.
            Box(
                Modifier.size(
                    28.dp * scale
                ).clip(
                    RoundedCornerShape(8.dp * scale)
                ).background(HandsetPreviewColors.launcherFallback),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    painterResource(R.drawable.ic_launcher_wordmark),
                    contentDescription = null,
                    tint = Color.White,
                    modifier = Modifier.size(22.dp * scale)
                )
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp * scale)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "Hadithly",
                    color = Color.White.copy(alpha = .68f),
                    fontSize = (10 * scale).sp,
                    maxLines = 1,
                    modifier = Modifier.weight(1f)
                )
                if (nowLabel.isNotEmpty()) {
                    Text(
                        nowLabel,
                        color = Color.White.copy(alpha = .58f),
                        fontSize = (
                            10 *
                                scale
                            ).sp,
                        maxLines = 1
                    )
                }
            }
            Text(
                title,
                color = Color.White,
                fontSize = (13 * scale).sp,
                lineHeight = (16 * scale).sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                body,
                color = Color.White.copy(alpha = .91f),
                fontSize = (12 * scale).sp,
                lineHeight = (
                    15 *
                        scale
                    ).sp,
                maxLines = if (attribution != null) 5 else 4,
                overflow = TextOverflow.Ellipsis
            )
            attribution?.let {
                Text(
                    it,
                    color = Color.White.copy(alpha = .65f),
                    fontSize = (10.5f * scale).sp,
                    lineHeight = (13 * scale).sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}
