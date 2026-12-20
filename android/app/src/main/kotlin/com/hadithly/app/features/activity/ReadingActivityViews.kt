@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.activity

import android.icu.text.MeasureFormat
import android.icu.util.Measure
import android.icu.util.MeasureUnit
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.hadithly.app.R
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.paletteSwitchColors
import com.hadithly.app.core.theme.wadiGlass
import java.text.NumberFormat
import java.time.DayOfWeek
import java.time.format.TextStyle
import java.time.temporal.WeekFields

@Composable
private fun readingTime(millis: Long): String {
    val locale = LocalConfiguration.current.locales[0]
    val measure =
        remember(locale) { MeasureFormat.getInstance(locale, MeasureFormat.FormatWidth.SHORT) }
    val minutes = millis / 60_000
    return when {
        millis in 1L..59_999L -> measure.formatMeasures(Measure(millis / 1_000, MeasureUnit.SECOND))
        minutes < 60 -> measure.formatMeasures(Measure(minutes, MeasureUnit.MINUTE))
        minutes % 60 == 0L -> measure.formatMeasures(Measure(minutes / 60, MeasureUnit.HOUR))
        else -> measure.formatMeasures(
            Measure(minutes / 60, MeasureUnit.HOUR),
            Measure(minutes % 60, MeasureUnit.MINUTE)
        )
    }
}

@Composable
private fun ReadingToday(progress: ReadingProgress, modifier: Modifier = Modifier) {
    val colors = LocalHadithlyColors.current
    val target = progress.targetMinutes * 60_000L
    val elapsed = readingTime(progress.todayMillis)
    val label = when {
        progress.completedToday -> R.string.activity_goal_met
        progress.goal != null && target == 0L -> R.string.activity_rest
        else -> R.string.activity_today
    }
    Row(
        modifier.semantics(mergeDescendants = true) { },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.md)
    ) {
        if (target > 0) {
            Box(
                Modifier.size(40.dp).clearAndSetSemantics { },
                contentAlignment = Alignment.Center
            ) {
                CircularProgressIndicator(
                    progress = { (progress.todayMillis.toFloat() / target).coerceIn(0f, 1f) },
                    color = colors.interactive,
                    trackColor = colors.interactiveSoft
                )
                if (progress.completedToday) {
                    Icon(
                        Icons.Default.Check,
                        null,
                        tint = colors.interactive
                    )
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            Text(stringResource(label), style = ChromeType.label, color = colors.textSecondary)
            Text(
                if (target > 0) "$elapsed / " + readingTime(target) else elapsed,
                style = ChromeType.title,
                color = colors.textPrimary
            )
        }
    }
}

@Composable
internal fun ReadingGoalEditor(
    minutes: Int,
    weekdays: Int,
    onMinutes: (Int) -> Unit,
    onWeekdays: (Int) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val locale = LocalConfiguration.current.locales[0]
    val first = WeekFields.of(locale).firstDayOfWeek
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(Spacing.md)) {
        Text(
            stringResource(R.string.activity_minutes),
            style = ChromeType.section,
            color = colors.textPrimary
        )
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(
                NumberFormat.getIntegerInstance(locale).format(minutes),
                style = ChromeType.rootHeading,
                color = colors.textPrimary,
                modifier = Modifier.weight(1f).testTag("onboarding.minutes")
            )
            IconButton(
                {
                    onMinutes(minutes - 1)
                },
                Modifier.testTag("onboarding.minutes.-1"),
                enabled = minutes > 1
            ) {
                Icon(Icons.Default.Remove, stringResource(R.string.activity_decrease))
            }
            IconButton(
                {
                    onMinutes(minutes + 1)
                },
                Modifier.testTag("onboarding.minutes.1"),
                enabled = minutes < 60
            ) {
                Icon(Icons.Default.Add, stringResource(R.string.activity_increase))
            }
        }
        HorizontalDivider(color = colors.divider)
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(
                stringResource(R.string.activity_weekdays),
                Modifier.weight(1f),
                style = ChromeType.section,
                color = colors.textPrimary
            )
            Text(
                NumberFormat.getIntegerInstance(locale).format(Integer.bitCount(weekdays)) + " / " +
                    NumberFormat.getIntegerInstance(locale).format(7),
                style = ChromeType.tabular,
                color = colors.textSecondary
            )
        }
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val expanded = LocalDensity.current.fontScale >= 1.3f
            val columns = when {
                expanded -> 1
                maxWidth >= 336.dp + Spacing.xs * 6 -> 7
                else -> 4
            }
            FlowRow(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(
                    Spacing.xs,
                    Alignment.CenterHorizontally
                ),
                verticalArrangement = Arrangement.spacedBy(Spacing.xs),
                maxItemsInEachRow = columns
            ) {
                repeat(7) { position ->
                    val day = first.plus(position.toLong())
                    val bit = 1 shl (day.value - 1)
                    val selected = weekdays and bit != 0
                    val fullName = day.getDisplayName(TextStyle.FULL_STANDALONE, locale)
                    val ink = if (selected) colors.onInteractive else colors.textPrimary
                    val modifier = Modifier.widthIn(min = 48.dp).heightIn(min = 48.dp)
                        .clip(ChromeShapes.control)
                        .background(if (selected) colors.interactive else colors.interactiveSoft)
                        .toggleable(selected, role = Role.Checkbox) {
                            onWeekdays(weekdays xor bit)
                        }
                        .semantics { contentDescription = fullName }
                        .testTag("onboarding.day." + day.name)
                        .padding(Spacing.xs)
                    if (expanded) {
                        Row(
                            modifier.fillMaxWidth().padding(horizontal = Spacing.sm),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                fullName,
                                modifier = Modifier.weight(1f).clearAndSetSemantics { },
                                color = ink,
                                style = ChromeType.label
                            )
                            if (selected) Icon(Icons.Default.Check, null, tint = ink)
                        }
                    } else {
                        Column(
                            modifier,
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center
                        ) {
                            Text(
                                day.getDisplayName(TextStyle.NARROW_STANDALONE, locale),
                                modifier = Modifier.clearAndSetSemantics { },
                                color = ink,
                                style = ChromeType.label
                            )
                            Box(Modifier.size(16.dp)) {
                                if (selected) Icon(Icons.Default.Check, null, tint = ink)
                            }
                        }
                    }
                }
            }
        }
        Text(
            stringResource(R.string.activity_purpose),
            color = colors.textSecondary,
            style = ChromeType.label
        )
    }
}

@Composable
internal fun ReadingActivitySheet(
    progress: ReadingProgress,
    storageUnavailable: Boolean = false,
    optOutPending: Boolean = false,
    resetPending: Boolean = false,
    onGoal: (ReadingGoal?) -> Boolean,
    onTracking: (Boolean) -> Unit,
    onReset: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    var editing by rememberSaveable { mutableStateOf(false) }
    var minutes by rememberSaveable { mutableIntStateOf(5) }
    var days by rememberSaveable { mutableIntStateOf(127) }
    var resetting by rememberSaveable { mutableStateOf(false) }
    var saveFailed by remember { mutableStateOf(false) }
    val scroll = rememberScrollState()
    LaunchedEffect(editing, storageUnavailable, saveFailed) {
        scroll.scrollTo(0)
    }
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.background,
        contentColor = colors.textPrimary
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(scroll).navigationBarsPadding()
                .padding(horizontal = Spacing.xl, vertical = Spacing.lg),
            verticalArrangement = Arrangement.spacedBy(Spacing.md)
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    stringResource(
                        if (editing) R.string.activity_goal else R.string.activity_activity
                    ),
                    modifier = Modifier.weight(1f).semantics { heading() },
                    style = ChromeType.title
                )
                IconButton({
                    if (editing) {
                        saveFailed = false
                        editing = false
                    } else {
                        onDismiss()
                    }
                }) {
                    Icon(Icons.Default.Close, nativeText(if (editing) "Cancel" else "Done"))
                }
            }
            if (resetPending) {
                Text(stringResource(R.string.activity_reset), style = ChromeType.section)
                ActivityError(R.string.activity_storage_error, "activity.resetPending")
                TextButton(
                    onClick = { resetting = true },
                    modifier = Modifier.testTag("activity.retryReset")
                ) { Text(nativeText("Retry")) }
            } else if (optOutPending) {
                ActivityError(R.string.activity_opt_out_pending, "activity.optOutPending")
                TextButton(
                    onClick = { onTracking(false) },
                    modifier = Modifier.testTag("activity.retryOptOut")
                ) { Text(nativeText("Retry")) }
            } else if (storageUnavailable || saveFailed) {
                ActivityError(R.string.activity_storage_error, "activity.storageError")
            }
            if (editing) {
                ReadingGoalEditor(minutes, days, { minutes = it }, { days = it })
                Button(
                    onClick = {
                        saveFailed = !onGoal(ReadingGoal(minutes, days))
                        if (!saveFailed) editing = false
                    },
                    enabled = days != 0 && !storageUnavailable,
                    modifier = Modifier.fillMaxWidth().testTag("activity.saveGoal")
                ) { Text(nativeText("Save")) }
            } else if (!storageUnavailable) {
                if (progress.trackingEnabled || progress.totalMillis > 0) {
                    ActivitySummary(progress)
                    HorizontalDivider(color = colors.divider)
                }
                SwitchRow(
                    R.string.activity_track,
                    progress.trackingEnabled,
                    "activity.tracking",
                    onTracking
                )
                val editLabel = if (progress.goal == null) {
                    R.string.activity_set
                } else {
                    R.string.activity_edit
                }
                TextButton(
                    onClick = {
                        minutes = progress.goal?.minutes ?: 5
                        days = progress.goal?.weekdays ?: 127
                        saveFailed = false
                        editing = true
                    },
                    modifier = Modifier.testTag("activity.editGoal")
                ) { Text(stringResource(editLabel)) }
                if (progress.goal != null) {
                    TextButton({ saveFailed = !onGoal(null) }) {
                        Text(stringResource(R.string.activity_remove))
                    }
                }
                Text(
                    stringResource(R.string.activity_purpose),
                    color = colors.textSecondary,
                    style = ChromeType.label
                )
                Text(
                    stringResource(R.string.activity_guest),
                    color = colors.textSecondary,
                    style = ChromeType.label
                )
            }
            if (!editing && storageUnavailable && progress.trackingEnabled) {
                SwitchRow(R.string.activity_track, true, "activity.tracking", onTracking)
            }
            if (!editing && !resetPending &&
                (storageUnavailable || progress.trackingEnabled || progress.totalMillis > 0)
            ) {
                TextButton({ resetting = true }, Modifier.testTag("activity.reset")) {
                    Text(stringResource(R.string.activity_reset), color = colors.destructive)
                }
            }
        }
    }
    if (resetting) {
        AlertDialog(
            onDismissRequest = { resetting = false },
            title = { Text(stringResource(R.string.activity_reset)) },
            text = { Text(stringResource(R.string.activity_reset_detail)) },
            confirmButton = {
                TextButton({
                    resetting = false
                    saveFailed = false
                    onReset()
                }) { Text(stringResource(R.string.activity_reset), color = colors.destructive) }
            },
            dismissButton = { TextButton({ resetting = false }) { Text(nativeText("Cancel")) } }
        )
    }
}

@Composable
private fun SwitchRow(label: Int, checked: Boolean, tag: String, toggle: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(
            min = 48.dp
        ).toggleable(checked, role = Role.Switch, onValueChange = toggle)
            .testTag(tag),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.md)
    ) {
        Text(stringResource(label), Modifier.weight(1f), style = ChromeType.body)
        Switch(checked, onCheckedChange = null, colors = paletteSwitchColors())
    }
}

@Composable
private fun ActivityError(message: Int, tag: String) {
    Text(
        stringResource(message),
        modifier = Modifier.testTag(tag).semantics { liveRegion = LiveRegionMode.Polite },
        style = ChromeType.body,
        color = LocalHadithlyColors.current.destructive
    )
}

@Composable
private fun ActivitySummary(progress: ReadingProgress) {
    val numbers = NumberFormat.getIntegerInstance(LocalConfiguration.current.locales[0])
    if (progress.trackingEnabled) ReadingToday(progress)
    ActivityStat(R.string.activity_week, readingTime(progress.weekMillis))
    ActivityWeek(progress)
    if (progress.weekGoalDays > 0) {
        ActivityStat(
            R.string.activity_goal_days,
            numbers.format(progress.weekCompletedDays) + " / " +
                numbers.format(progress.weekGoalDays)
        )
    }
    if (progress.goal != null) {
        ActivityStat(R.string.activity_streak, numbers.format(progress.streak))
    }
    ActivityStat(R.string.activity_all, readingTime(progress.totalMillis))
    ActivityStat(R.string.activity_days_read, numbers.format(progress.daysRead))
}

@Composable
private fun ActivityStat(label: Int, value: String) {
    val colors = LocalHadithlyColors.current
    FlowRow(
        Modifier.fillMaxWidth().semantics(mergeDescendants = true) { },
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Text(stringResource(label), style = ChromeType.body, color = colors.textPrimary)
        Text(value, style = ChromeType.tabular, color = colors.textSecondary)
    }
}

@Composable
private fun ActivityWeek(progress: ReadingProgress) {
    val colors = LocalHadithlyColors.current
    val locale = LocalConfiguration.current.locales[0]
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val expanded = maxWidth < 264.dp || LocalDensity.current.fontScale >= 1.3f
        if (expanded) {
            Column(verticalArrangement = Arrangement.spacedBy(Spacing.sm)) {
                progress.days.forEachIndexed { index, day ->
                    val name = DayOfWeek.of(
                        index + 1
                    ).getDisplayName(TextStyle.FULL_STANDALONE, locale)
                    FlowRow(
                        Modifier.fillMaxWidth().semantics(mergeDescendants = true) { },
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(name, style = ChromeType.body, color = colors.textPrimary)
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            if (day.completed) {
                                Icon(
                                    Icons.Default.Check,
                                    stringResource(R.string.activity_goal_met)
                                )
                            }
                            Text(
                                readingTime(day.millis),
                                style = ChromeType.tabular,
                                color = colors.textSecondary
                            )
                        }
                    }
                }
            }
        } else {
            ActivityChart(progress)
        }
    }
}

@Composable
private fun ActivityChart(progress: ReadingProgress) {
    val colors = LocalHadithlyColors.current
    val locale = LocalConfiguration.current.locales[0]
    val maximum = progress.days.maxOfOrNull { it.millis }?.coerceAtLeast(1L) ?: return
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        progress.days.forEachIndexed { index, day ->
            val weekday = DayOfWeek.of(index + 1)
            val full = weekday.getDisplayName(TextStyle.FULL_STANDALONE, locale)
            val completion = if (day.completed) stringResource(R.string.activity_goal_met) else ""
            val description = listOf(
                full,
                readingTime(day.millis),
                completion
            ).filter(String::isNotEmpty).joinToString(", ")
            Column(
                Modifier.weight(1f).clearAndSetSemantics { contentDescription = description },
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(Spacing.xs)
            ) {
                Box(
                    Modifier.width(
                        24.dp
                    ).height(44.dp).background(colors.interactiveSoft, CircleShape),
                    contentAlignment = Alignment.BottomCenter
                ) {
                    if (day.millis > 0) {
                        Box(
                            Modifier.fillMaxWidth().height(
                                (44f * day.millis / maximum).coerceAtLeast(4f).dp
                            )
                                .background(colors.interactive, CircleShape)
                        )
                    }
                    if (day.completed) {
                        Icon(
                            Icons.Default.Check,
                            null,
                            Modifier.size(20.dp).background(colors.interactive, CircleShape),
                            tint = colors.onInteractive
                        )
                    }
                }
                Text(
                    weekday.getDisplayName(TextStyle.NARROW_STANDALONE, locale),
                    style = ChromeType.caption,
                    color = colors.textPrimary
                )
            }
        }
    }
}
