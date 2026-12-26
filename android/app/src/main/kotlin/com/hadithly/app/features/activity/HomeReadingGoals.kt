@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.activity

import android.view.HapticFeedbackConstants
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.hadithly.app.R
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.CalendarMilestoneColors
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.FloatingSheet
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.PrimaryAction
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.floatingSheetScrollEdge
import com.hadithly.app.core.theme.homeCardSurface
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.rememberReaderSheetSurface
import com.hadithly.app.core.theme.rememberStrongGlassContrast
import com.hadithly.app.features.onboarding.OnboardingDailyGoal
import com.hadithly.app.features.onboarding.OnboardingWeeklyGoal
import com.hadithly.app.features.onboarding.goalDuration
import java.text.NumberFormat
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.format.TextStyle
import java.time.temporal.WeekFields
import java.util.Locale

internal fun readingElapsedClock(millis: Long, locale: Locale): String {
    val seconds = (millis / 1_000L).coerceAtLeast(0)
    val whole = NumberFormat.getIntegerInstance(locale).apply { isGroupingUsed = false }
    val padded = NumberFormat.getIntegerInstance(locale).apply {
        isGroupingUsed = false
        minimumIntegerDigits = 2
    }
    val hours = seconds / 3600
    return buildString {
        if (hours > 0) {
            append(whole.format(hours)).append(':').append(padded.format(seconds / 60 % 60))
        } else {
            append(whole.format(seconds / 60))
        }
        append(':').append(padded.format(seconds % 60))
    }
}

internal fun readingGoalFraction(millis: Long, targetMinutes: Int): Float = if (targetMinutes <=
    0
) {
    0f
} else {
    (millis.toDouble() / (targetMinutes * 60_000L)).coerceIn(0.0, 1.0).toFloat()
}

@Composable
internal fun HomeReadingGoals(
    uiLocale: String,
    onKeepReading: (() -> Unit)?,
    modifier: Modifier = Modifier,
    widgetRequest: Long? = null,
    onWidgetConsumed: () -> Unit = {}
) {
    val access = LocalGuestReadingActivity.current
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    var editing by remember(access) { mutableStateOf(false) }
    LaunchedEffect(access) { access?.refresh() }
    LaunchedEffect(widgetRequest, access) {
        if (widgetRequest != null) {
            if (access == null) {
                kotlinx.coroutines.delay(2000)
            } else {
                access.refresh()
                if (!access.storageUnavailable) editing = true
            }
            onWidgetConsumed()
        }
    }
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(Spacing.md)) {
        Text(
            stringResource(R.string.home_reading_goals),
            modifier = Modifier.semantics { heading() },
            style = ChromeType.section,
            color = colors.textPrimary
        )
        Column(
            Modifier.fillMaxWidth().homeCardSurface(
                colors,
                rememberStrongGlassContrast()
            ).padding(Spacing.xl)
                .testTag("today.readingGoals"),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(Spacing.lg)
        ) {
            if (access != null && !access.storageUnavailable) {
                val progress = access.progress
                ReadingGoalDial(progress, uiLocale) {
                    view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    editing = true
                }
                PrimaryAction(
                    text = stringResource(R.string.home_keep_reading),
                    enabled = onKeepReading != null,
                    onClick = {
                        view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                        onKeepReading?.invoke()
                    },
                    modifier = Modifier.fillMaxWidth().testTag("today.keepReading")
                )
                if (progress.trackingEnabled) {
                    ReadingGoalWeek(progress, uiLocale)
                    if (progress.streak > 0) {
                        val count = NumberFormat.getIntegerInstance(Locale.forLanguageTag(uiLocale))
                            .format(progress.streak)
                        Text(
                            "${stringResource(R.string.activity_streak)}: $count",
                            style = ChromeType.caption,
                            color = colors.textSecondary,
                            textAlign = TextAlign.Center
                        )
                    }
                }
            } else {
                Text(
                    stringResource(
                        if (access ==
                            null
                        ) {
                            R.string.home_activity_unavailable
                        } else {
                            R.string.activity_storage_error
                        }
                    ),
                    color = colors.textSecondary,
                    style = ChromeType.label,
                    textAlign = TextAlign.Center
                )
                PrimaryAction(
                    text = stringResource(R.string.home_keep_reading),
                    enabled = onKeepReading != null,
                    onClick = { onKeepReading?.invoke() },
                    modifier = Modifier.fillMaxWidth().testTag("today.keepReading")
                )
            }
        }
    }
    if (editing && access != null) {
        HomeReadingGoalSheet(access, uiLocale) { editing = false }
    }
}

@Composable
private fun ReadingGoalDial(progress: ReadingProgress, uiLocale: String, onEdit: () -> Unit) {
    val colors = LocalHadithlyColors.current
    val locale = remember(uiLocale) { Locale.forLanguageTag(uiLocale) }
    val target = progress.targetMinutes
    val actualFraction = readingGoalFraction(progress.todayMillis, target)
    val motion = rememberMotionAllowed()
    val fraction by animateFloatAsState(
        actualFraction,
        tween(if (motion) 300 else 0),
        label = "reading goal"
    )
    val elapsed = readingElapsedClock(progress.todayMillis, locale)
    val goalText = when {
        progress.goal == null -> stringResource(R.string.activity_set)
        target == 0 -> stringResource(R.string.activity_rest)
        else -> stringResource(R.string.home_goal_of, goalDuration(target, locale))
    }
    val spoken = if (progress.trackingEnabled) {
        "${stringResource(R.string.activity_today)}, $elapsed, $goalText"
    } else {
        goalText
    }
    val label = stringResource(R.string.activity_today)
    val largeType = LocalDensity.current.fontScale > 1.35f
    val title: @Composable () -> Unit = {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            Text(label, style = ChromeType.label, color = colors.textSecondary)
            Text(
                if (progress.trackingEnabled) elapsed else "—",
                style = ChromeType.rootHeading.copy(
                    fontSize = 43.sp,
                    lineHeight = 50.sp,
                    fontWeight = FontWeight.Normal,
                    fontFeatureSettings = "tnum"
                ),
                color = colors.textPrimary,
                textAlign = TextAlign.Center,
                maxLines = 1
            )
        }
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        BoxWithConstraints(
            Modifier.widthIn(max = 252.dp).fillMaxWidth(),
            contentAlignment = Alignment.BottomCenter
        ) {
            val width = maxWidth
            Box(
                Modifier.fillMaxWidth().height(width / 2 + 3.dp),
                contentAlignment = Alignment.BottomCenter
            ) {
                Canvas(
                    Modifier.fillMaxWidth().height(width / 2 + 3.dp)
                        .semantics {
                            contentDescription = spoken
                            if (target >
                                0
                            ) {
                                progressBarRangeInfo =
                                    ProgressBarRangeInfo(actualFraction, 0f..1f)
                            }
                        }
                        .testTag("today.readingGoalRing")
                ) {
                    val stroke = 4.dp.toPx()
                    val diameter = (size.width - stroke).coerceAtLeast(0f)
                    val topLeft = Offset(stroke / 2f, stroke / 2f)
                    val bounds = Size(diameter, diameter)
                    val style = Stroke(stroke, cap = StrokeCap.Round)
                    drawArc(
                        colors.textSecondary.copy(alpha = .28f),
                        180f,
                        180f,
                        false,
                        topLeft,
                        bounds,
                        style = style
                    )
                    if (fraction > 0f) {
                        drawArc(
                            colors.textPrimary,
                            180f,
                            180f * fraction,
                            false,
                            topLeft,
                            bounds,
                            style = style
                        )
                    }
                }
                if (!largeType) {
                    Box(
                        Modifier.padding(bottom = 4.dp).clearAndSetSemantics {
                        }
                    ) { title() }
                }
            }
        }
        if (largeType) title()
        Row(
            Modifier.heightIn(min = 48.dp).clickable(role = Role.Button, onClick = onEdit)
                .testTag("today.editReadingGoal").padding(horizontal = Spacing.sm),
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                goalText,
                color = colors.textSecondary,
                style = ChromeType.label,
                textAlign = TextAlign.Center
            )
            Icon(
                Icons.AutoMirrored.Filled.KeyboardArrowRight,
                null,
                tint = colors.textSecondary,
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

@Composable
private fun ReadingGoalWeek(progress: ReadingProgress, uiLocale: String) {
    val colors = LocalHadithlyColors.current
    val locale = remember(uiLocale) { Locale.forLanguageTag(uiLocale) }
    val met = stringResource(R.string.activity_goal_met)
    val rest = stringResource(R.string.activity_rest)
    Row(
        Modifier.fillMaxWidth().testTag("today.readingGoalWeek"),
        horizontalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        progress.days.forEach { day ->
            val date = LocalDate.parse(day.day)
            val short = date.dayOfWeek.getDisplayName(
                if (locale.language ==
                    "ru"
                ) {
                    TextStyle.SHORT_STANDALONE
                } else {
                    TextStyle.NARROW_STANDALONE
                },
                locale
            ).trimEnd('.')
            val described = buildString {
                append(date.dayOfWeek.getDisplayName(TextStyle.FULL_STANDALONE, locale))
                append(", ").append(readingElapsedClock(day.millis, locale))
                if (day.completed) {
                    append(", ").append(met)
                } else if (day.targetMinutes == 0) {
                    append(", ").append(rest)
                }
            }
            val fraction = readingGoalFraction(day.millis, day.targetMinutes)
            Box(
                Modifier.weight(1f).clearAndSetSemantics {
                    contentDescription = described
                },
                contentAlignment = Alignment.Center
            ) {
                Box(
                    Modifier.size(29.dp).background(
                        when {
                            day.completed -> colors.interactive
                            day.millis > 0 -> colors.interactiveSoft
                            else -> Color.Transparent
                        },
                        CircleShape
                    ),
                    contentAlignment = Alignment.Center
                ) {
                    if (!day.completed) {
                        Canvas(Modifier.matchParentSize()) {
                            val stroke = (if (day.day == progress.today) 1.6f else 1f).dp.toPx()
                            drawCircle(
                                colors.textSecondary.copy(
                                    alpha = if (day.targetMinutes >
                                        0
                                    ) {
                                        .55f
                                    } else {
                                        .22f
                                    }
                                ),
                                radius = (size.minDimension - stroke) / 2f,
                                style = Stroke(stroke)
                            )
                            if (fraction > 0f) {
                                drawArc(
                                    colors.textPrimary,
                                    -90f,
                                    360f * fraction,
                                    false,
                                    Offset(stroke / 2, stroke / 2),
                                    Size(size.width - stroke, size.height - stroke),
                                    style = Stroke(stroke, cap = StrokeCap.Round)
                                )
                            }
                        }
                    }
                    Text(
                        short,
                        maxLines = 1,
                        style = ChromeType.caption.copy(fontSize = 11.sp),
                        color = if (day.completed) colors.onInteractive else colors.textPrimary
                    )
                }
            }
        }
    }
}

@Composable
private fun HomeReadingGoalSheet(
    access: GuestReadingCoordinator.Access,
    uiLocale: String,
    onDismiss: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    var minutes by remember(access) { mutableIntStateOf(access.progress.goal?.minutes ?: 5) }
    var weekdays by remember(access) { mutableIntStateOf(access.progress.goal?.weekdays ?: 127) }
    var failed by remember(access) { mutableStateOf(false) }
    var saved by remember(access) { mutableStateOf(false) }
    val editable = minutes in ReadingGoal.MIN_MINUTES..ReadingGoal.MAX_MINUTES &&
        weekdays in 0..127 && !access.storageUnavailable
    val controls: @Composable ColumnScope.() -> Unit = {
        OnboardingDailyGoal(localeTag = uiLocale, goalMinutes = minutes, onGoalMinutes = {
            minutes =
                it
        })
        OnboardingWeeklyGoal(localeTag = uiLocale, goalDays = weekdays, onGoalDays = {
            weekdays = it
        })
        Text(
            "${stringResource(
                R.string.activity_purpose
            )} ${stringResource(R.string.home_activity_local)}",
            color = colors.textSecondary,
            style = ChromeType.caption
        )
        if (failed || access.storageUnavailable) {
            Text(
                stringResource(R.string.activity_storage_error),
                color = colors.destructive,
                style = ChromeType.label
            )
        }
    }
    FloatingSheet(fraction = .66f, onDismiss = onDismiss) { close, _ ->
        val focus = LocalFocusManager.current
        val view = LocalView.current
        Column(
            Modifier.fillMaxWidth().padding(Spacing.lg),
            verticalArrangement = Arrangement.spacedBy(Spacing.md)
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    stringResource(R.string.activity_goal),
                    style = ChromeType.title,
                    modifier = Modifier.weight(1f).semantics { heading() }
                )
                IconButton(
                    onClick = close,
                    modifier = Modifier.size(44.dp).background(colors.surfaceElevated, CircleShape)
                ) {
                    Icon(Icons.Default.Close, nativeText("Cancel"))
                }
            }
            val bodyScroll = rememberScrollState()
            Column(
                Modifier.fillMaxWidth().weight(
                    1f
                ).floatingSheetScrollEdge(bodyScroll).verticalScroll(bodyScroll),
                verticalArrangement = Arrangement.spacedBy(Spacing.md),
                content = controls
            )
            PrimaryAction(
                text = nativeText("Save"),
                enabled = editable && !saved,
                onClick = {
                    focus.clearFocus(force = true)
                    // A deliberate zero-day schedule removes the goal without resetting measured history.
                    failed = !access.setGoal(ReadingGoal(minutes, weekdays).takeIf { it.isValid })
                    if (!failed) {
                        saved = true
                        close()
                    } else {
                        view.performAppHapticFeedback(HapticFeedbackConstants.REJECT)
                    }
                },
                modifier = Modifier.fillMaxWidth().testTag("today.saveReadingGoal")
            )
        }
    }
}

/** The same scoped, local ledger as Reading goals; no remote or sample records. */
@Composable
internal fun HomeReadingCalendar(
    uiLocale: String,
    modifier: Modifier = Modifier,
    widgetRequest: Long? = null,
    onWidgetConsumed: () -> Unit = {}
) {
    val available = LocalGuestReadingActivity.current
    LaunchedEffect(widgetRequest, available) {
        if (widgetRequest != null && (available == null || available.storageUnavailable)) {
            if (available == null) kotlinx.coroutines.delay(2000)
            onWidgetConsumed()
        }
    }
    val access = available ?: return
    if (access.storageUnavailable) return
    val progress = access.progress
    val month =
        remember(progress.today) {
            runCatching { YearMonth.from(LocalDate.parse(progress.today)) }.getOrNull()
        } ?: return
    val snapshot = remember(access, progress, month) { access.calendarMonth(month) } ?: return
    val colors = LocalHadithlyColors.current
    val locale = remember(uiLocale) { Locale.forLanguageTag(uiLocale) }
    val view = LocalView.current
    var opened by remember(access) { mutableStateOf(false) }
    LaunchedEffect(widgetRequest, access) {
        if (widgetRequest != null) {
            access.refresh()
            opened = true
            onWidgetConsumed()
        }
    }
    val title = stringResource(R.string.activity_calendar)
    val readLabel = stringResource(R.string.activity_days_read)
    val numbers = NumberFormat.getIntegerInstance(locale)
    val summary = "$title, ${calendarMonthTitle(
        month,
        locale,
        false
    )}, $readLabel ${numbers.format(snapshot.daysRead)}"
    fun open() {
        view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        opened = true
    }
    Column(
        modifier.fillMaxWidth().homeCardSurface(colors, rememberStrongGlassContrast())
            .clickable(role = Role.Button, onClick = ::open).padding(Spacing.xl)
            .clearAndSetSemantics {
                contentDescription = summary
                role = Role.Button
                onClick {
                    open()
                    true
                }
            }
            .testTag("today.readingCalendar"),
        verticalArrangement = Arrangement.spacedBy(Spacing.md)
    ) {
        Row(
            Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Text(
                title,
                style = ChromeType.section,
                color = colors.textPrimary,
                modifier = Modifier.weight(1f)
            )
            Text(
                calendarMonthTitle(month, locale, true),
                style = ChromeType.caption,
                color = colors.textSecondary
            )
            Icon(
                Icons.AutoMirrored.Filled.KeyboardArrowRight,
                null,
                tint = colors.textSecondary,
                modifier = Modifier.size(16.dp)
            )
        }
        ReadingCalendarGrid(snapshot, locale, numbered = false)
        Row(
            horizontalArrangement = Arrangement.spacedBy(5.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                numbers.format(snapshot.daysRead),
                style = ChromeType.label,
                color = colors.textPrimary
            )
            Text(readLabel, style = ChromeType.label, color = colors.textSecondary)
        }
    }
    if (opened) {
        ReadingCalendarDetail(access, progress, locale) { opened = false }
    }
}

private fun calendarMonthTitle(month: YearMonth, locale: Locale, compact: Boolean): String {
    val pattern = android.text.format.DateFormat.getBestDateTimePattern(
        locale,
        if (compact) "MMM" else "MMMM y"
    )
    return month.atDay(1).format(DateTimeFormatter.ofPattern(pattern, locale))
}

@Composable
private fun ReadingCalendarGrid(
    month: ReadingCalendarMonth,
    locale: Locale,
    numbered: Boolean,
    joined: LocalDate? = null,
    showWeekdays: Boolean = true,
    modifier: Modifier = Modifier
) {
    val colors = LocalHadithlyColors.current
    val columns = if (numbered) 7 else 11
    val gap = if (numbered) 6.dp else 4.dp
    val leading = if (numbered) month.leadingDays(locale) else 0
    val entries = List<ReadingCalendarDay?>(leading) { null } + month.days
    val padded =
        entries + List<ReadingCalendarDay?>((columns - entries.size % columns) % columns) { null }
    val number = NumberFormat.getIntegerInstance(locale)
    val dateFormatter = DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL).withLocale(locale)
    val noReading = stringResource(R.string.activity_no_reading)
    val futureDate = stringResource(R.string.activity_future_date)
    val goalMet = stringResource(R.string.activity_goal_met)
    val todayLabel = stringResource(R.string.activity_today)
    val beforeJoin = stringResource(R.string.activity_before_join)
    Column(modifier, verticalArrangement = Arrangement.spacedBy(gap)) {
        if (numbered && showWeekdays) ReadingCalendarWeekdays(locale)
        padded.chunked(columns).forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(gap)) {
                row.forEach { day ->
                    if (day == null) {
                        Spacer(Modifier.weight(1f).aspectRatio(1f))
                    } else {
                        val today = day.date.toEpochDay() == month.today
                        val future = day.date.toEpochDay() > month.today
                        val active = !future && day.millis > 0
                        val complete = !future && day.completed
                        val predatesJoin = !future && calendarDayPredatesJoin(day, joined)
                        val shape = RoundedCornerShape(if (numbered) 9.dp else 5.dp)
                        val fill = when {
                            complete -> colors.interactive
                            active -> colors.interactive.copy(alpha = .40f)
                            future || predatesJoin -> colors.textPrimary.copy(alpha = .035f)
                            else -> colors.textPrimary.copy(alpha = .09f)
                        }
                        val duration = when {
                            future -> futureDate
                            predatesJoin -> beforeJoin
                            active -> readingElapsedClock(day.millis, locale)
                            else -> noReading
                        }
                        val label = listOfNotNull(
                            day.date.format(dateFormatter),
                            duration,
                            goalMet.takeIf {
                                complete
                            },
                            todayLabel.takeIf { today }
                        ).joinToString(", ")
                        Box(
                            Modifier.weight(1f).aspectRatio(1f)
                                .background(fill, shape)
                                .then(
                                    if (today) {
                                        Modifier.border(
                                            1.5.dp,
                                            if (complete) {
                                                colors.onInteractive
                                            } else {
                                                colors.interactive
                                            },
                                            shape
                                        )
                                    } else {
                                        Modifier
                                    }
                                )
                                .clearAndSetSemantics { if (numbered) contentDescription = label },
                            contentAlignment = Alignment.Center
                        ) {
                            if (numbered) {
                                Text(
                                    number.format(day.date.dayOfMonth),
                                    style = ChromeType.label,
                                    fontWeight = if (today ||
                                        complete
                                    ) {
                                        FontWeight.SemiBold
                                    } else {
                                        FontWeight.Medium
                                    },
                                    color = if (complete) {
                                        colors.onInteractive
                                    } else if (future ||
                                        predatesJoin
                                    ) {
                                        colors.textSecondary.copy(alpha = .42f)
                                    } else {
                                        colors.textPrimary
                                    },
                                    maxLines = 1,
                                    overflow = TextOverflow.Clip
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ReadingCalendarWeekdays(locale: Locale) {
    val colors = LocalHadithlyColors.current
    val first = WeekFields.of(locale).firstDayOfWeek
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        repeat(7) { index ->
            val day = first.plus(index.toLong())
            Text(
                day.getDisplayName(TextStyle.NARROW_STANDALONE, locale),
                modifier = Modifier.weight(1f).semantics {
                    contentDescription = day.getDisplayName(TextStyle.FULL_STANDALONE, locale)
                },
                style = ChromeType.caption,
                color = colors.textSecondary,
                textAlign = TextAlign.Center
            )
        }
    }
}

@Composable
private fun ReadingCalendarDetail(
    access: GuestReadingCoordinator.Access,
    progress: ReadingProgress,
    locale: Locale,
    onDismiss: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val user by Clerk.userFlow.collectAsStateWithLifecycle()
    val owner = currentLibrarySession()?.takeIf { access.ownsVerifiedSession(it) }
    val createdAt = owner?.let {
        user?.takeIf { candidate -> candidate.id == it.subject }?.createdAt
            ?: session?.takeIf { candidate -> candidate.id == it.id }?.user?.takeIf { candidate ->
                candidate.id ==
                    it.subject
            }?.createdAt
    }
    val today = remember(progress.today) { LocalDate.parse(progress.today) }
    val history =
        remember(progress.historyStartDay) {
            runCatching { LocalDate.parse(progress.historyStartDay) }.getOrNull()
        }
    val join =
        verifiedCalendarJoinDate(
            createdAt,
            owner != null,
            System.currentTimeMillis(),
            ZoneId.systemDefault()
        )
    val timeline = remember(today, history, join) { readingCalendarTimeline(today, history, join) }
    val state = rememberLazyListState(initialFirstVisibleItemIndex = timeline.currentIndex)
    val visibleMonth by remember(timeline, state) {
        derivedStateOf { timeline.month(state.firstVisibleItemIndex) }
    }
    // Preserve the current-month opening when verified account dates arrive after the sheet mounts.
    LaunchedEffect(timeline.first, timeline.current) { state.scrollToItem(timeline.currentIndex) }
    val close = nativeText("Close")
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = rememberReaderSheetSurface(),
        contentColor = colors.textPrimary,
        dragHandle = null
    ) {
        Column(
            Modifier.fillMaxWidth().navigationBarsPadding()
                .height(
                    with(LocalDensity.current) {
                        LocalWindowInfo.current.containerSize.height.toDp()
                    } * .89f
                )
                .padding(horizontal = Spacing.lg, vertical = Spacing.md)
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    stringResource(R.string.activity_calendar),
                    style = ChromeType.section,
                    modifier = Modifier.weight(1f)
                )
                IconButton(onClick = onDismiss) { Icon(Icons.Filled.Close, close) }
            }
            Text(
                calendarMonthTitle(visibleMonth, locale, false),
                style = ChromeType.rootHeading,
                color = colors.textPrimary,
                modifier = Modifier.padding(vertical = Spacing.md).semantics {
                    heading()
                }
            )
            ReadingCalendarWeekdays(locale)
            Spacer(Modifier.height(Spacing.md))
            LazyColumn(
                state = state,
                modifier = Modifier.fillMaxWidth().weight(1f).testTag("calendar.monthTimeline"),
                verticalArrangement = Arrangement.spacedBy(Spacing.lg)
            ) {
                items(timeline.count, key = { timeline.month(it).toString() }) { index ->
                    val month = timeline.month(index)
                    val snapshot = remember(access, progress, month) { access.calendarMonth(month) }
                    if (snapshot != null) {
                        val beforeJoin = calendarMonthPredatesJoin(snapshot, timeline.joined)
                        val futureMonth = month > timeline.current
                        val beforeLabel = stringResource(R.string.activity_before_join)
                        Column(
                            Modifier.fillMaxWidth(),
                            verticalArrangement = Arrangement.spacedBy(Spacing.md)
                        ) {
                            timeline.anchorDate?.takeIf { YearMonth.from(it) == month }?.let {
                                CalendarJoinMarker(it, timeline.verifiedJoin, locale)
                            }
                            val fading = if (beforeJoin) {
                                Modifier.alpha(
                                    .36f
                                ).blur(1.5.dp)
                            } else {
                                Modifier
                            }
                            ReadingCalendarGrid(
                                snapshot,
                                locale,
                                numbered = true,
                                joined = timeline.joined,
                                showWeekdays = false,
                                modifier = fading
                            )
                            if (beforeJoin) {
                                Text(
                                    beforeLabel,
                                    style = ChromeType.caption,
                                    color = colors.textSecondary
                                )
                            } else if (!futureMonth) {
                                Row(
                                    Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.spacedBy(Spacing.lg)
                                ) {
                                    CalendarStatistic(
                                        NumberFormat.getIntegerInstance(
                                            locale
                                        ).format(snapshot.daysRead),
                                        stringResource(R.string.activity_days_read),
                                        Modifier.weight(1f)
                                    )
                                    CalendarStatistic(
                                        readingElapsedClock(snapshot.totalMillis, locale),
                                        stringResource(R.string.activity_reading_time),
                                        Modifier.weight(1f)
                                    )
                                }
                            }
                            if (index + 1 < timeline.count) {
                                val next = timeline.month(index + 1)
                                Text(
                                    calendarMonthTitle(next, locale, true),
                                    style = ChromeType.section,
                                    color = colors.textPrimary,
                                    modifier = Modifier.padding(top = Spacing.md).semantics {
                                        heading()
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun CalendarJoinMarker(date: LocalDate, verifiedJoin: Boolean, locale: Locale) {
    val colors = LocalHadithlyColors.current
    val accent = CalendarMilestoneColors.accent(colors.background)
    Column(
        Modifier.fillMaxWidth().background(accent.copy(alpha = .09f), RoundedCornerShape(12.dp))
            .padding(vertical = 11.dp, horizontal = 12.dp).testTag("calendar.joinMarker"),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(3.dp)
    ) {
        Text(
            stringResource(
                if (verifiedJoin) R.string.activity_joined_hadithly else R.string.activity_began
            ),
            style = ChromeType.section,
            color = accent,
            fontWeight = FontWeight.SemiBold
        )
        Text(
            date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale)),
            style = ChromeType.caption,
            color = colors.textPrimary
        )
    }
}

@Composable
private fun CalendarStatistic(value: String, label: String, modifier: Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Text(value, style = ChromeType.section, color = LocalHadithlyColors.current.textPrimary)
        Text(label, style = ChromeType.caption, color = LocalHadithlyColors.current.textSecondary)
    }
}
