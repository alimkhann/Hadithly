@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.activity

import android.icu.text.MeasureFormat
import android.icu.util.Measure
import android.icu.util.MeasureUnit
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.hadithly.app.R
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.FloatingSheet
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.floatingSheetScrollEdge
import com.hadithly.app.core.theme.paletteSwitchColors
import com.hadithly.app.core.theme.sheetCloseGlass
import com.hadithly.app.core.theme.wadiGlass
import java.text.NumberFormat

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
internal fun ReadingActivitySheet(
    progress: ReadingProgress,
    storageUnavailable: Boolean = false,
    optOutPending: Boolean = false,
    resetPending: Boolean = false,
    onTracking: (Boolean) -> Unit,
    onReset: () -> Unit,
    onDismiss: () -> Unit,
    account: Boolean = false,
    plusTrends: Boolean = false,
    onSeePlus: (() -> Unit)? = null,
    privacyOnly: Boolean = false
) {
    val colors = LocalHadithlyColors.current
    var resetting by rememberSaveable { mutableStateOf(false) }
    val scroll = rememberScrollState()
    LaunchedEffect(resetting, storageUnavailable) { scroll.scrollTo(0) }
    FloatingSheet(
        fraction = if (privacyOnly) .58f else .72f,
        onDismiss = onDismiss,
        fitContent = privacyOnly,
        shouldDismiss = {
            if (resetting) {
                resetting = false
                false
            } else {
                true
            }
        }
    ) { close, closeThen ->
        Column(
            Modifier.fillMaxWidth().padding(horizontal = Spacing.lg, vertical = Spacing.md),
            verticalArrangement = Arrangement.spacedBy(Spacing.md)
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    stringResource(
                        if (resetting) {
                            R.string.activity_reset
                        } else if (privacyOnly) {
                            R.string.activity_track
                        } else {
                            R.string.activity_activity
                        }
                    ),
                    modifier = Modifier.weight(1f).semantics { heading() },
                    style = ChromeType.title
                )
                IconButton(onClick = {
                    if (resetting) resetting = false else close()
                }, modifier = Modifier.size(44.dp).sheetCloseGlass()) {
                    Icon(Icons.Default.Close, nativeText(if (resetting) "Cancel" else "Done"))
                }
            }
            Column(
                Modifier.fillMaxWidth().weight(
                    1f,
                    fill = !privacyOnly
                ).floatingSheetScrollEdge(scroll).verticalScroll(scroll),
                verticalArrangement = Arrangement.spacedBy(Spacing.md)
            ) {
                if (resetting) {
                    // Keep the confirmation inside the current modal. No stacking a second
                    // AlertDialog over an account-bound operation; cancellation never mutates data.
                    Text(
                        stringResource(R.string.activity_reset_detail),
                        color = colors.textSecondary,
                        style = ChromeType.body
                    )
                } else {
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
                    } else if (storageUnavailable) {
                        ActivityError(R.string.activity_storage_error, "activity.storageError")
                    }
                    if (!storageUnavailable) {
                        if (!privacyOnly) ActivitySummary(progress)
                        if (!privacyOnly && !resetPending && !optOutPending &&
                            (plusTrends || onSeePlus != null)
                        ) {
                            HorizontalDivider(color = colors.divider)
                            ReadingTrendSection(
                                progress.trends,
                                plusTrends,
                                onSeePlus?.let { offer ->
                                    { closeThen(offer) }
                                }
                            )
                        }
                        if (!privacyOnly) HorizontalDivider(color = colors.divider)
                        SwitchRow(
                            R.string.activity_track,
                            progress.trackingEnabled,
                            "activity.tracking",
                            onTracking
                        )
                        Text(
                            stringResource(R.string.activity_purpose),
                            color = colors.textSecondary,
                            style = ChromeType.caption
                        )
                        Text(
                            stringResource(
                                if (account) {
                                    R.string.home_activity_local
                                } else {
                                    R.string.activity_guest
                                }
                            ),
                            color = colors.textSecondary,
                            style = ChromeType.caption
                        )
                    }
                    if (storageUnavailable && progress.trackingEnabled) {
                        SwitchRow(R.string.activity_track, true, "activity.tracking", onTracking)
                    }
                    if (!resetPending &&
                        (storageUnavailable || progress.trackingEnabled || progress.totalMillis > 0)
                    ) {
                        TextButton({ resetting = true }, Modifier.testTag("activity.reset")) {
                            Text(
                                stringResource(R.string.activity_reset),
                                color = colors.destructive
                            )
                        }
                    }
                }
            }
            when {
                resetting -> {
                    Button(
                        onClick = {
                            resetting = false
                            onReset()
                        },
                        modifier = Modifier.fillMaxWidth().testTag("activity.reset.confirm"),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = colors.destructive,
                            contentColor = Color.White
                        )
                    ) { Text(stringResource(R.string.activity_reset)) }
                    TextButton(onClick = {
                        resetting = false
                    }, modifier = Modifier.fillMaxWidth().testTag("activity.reset.cancel")) {
                        Text(nativeText("Cancel"))
                    }
                }
            }
        }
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
private fun ReadingTrendSection(
    trends: ReadingTrends?,
    unlocked: Boolean,
    onSeePlus: (() -> Unit)?
) {
    val colors = LocalHadithlyColors.current
    var range by rememberSaveable { mutableStateOf(ReadingTrendRange.WEEK) }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(
            stringResource(R.string.activity_trend_title),
            style = ChromeType.section,
            modifier = Modifier.semantics {
                heading()
            }
        )
        if (unlocked && trends != null) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ReadingTrendRange.entries.forEach { item ->
                    FilterChip(
                        selected = range == item,
                        onClick = { range = item },
                        label = {
                            Text(
                                stringResource(
                                    if (item ==
                                        ReadingTrendRange.WEEK
                                    ) {
                                        R.string.activity_trend_7_days
                                    } else {
                                        R.string.activity_trend_30_days
                                    }
                                )
                            )
                        },
                        modifier = Modifier.testTag(
                            if (item ==
                                ReadingTrendRange.WEEK
                            ) {
                                "activity.trendRange.7"
                            } else {
                                "activity.trendRange.30"
                            }
                        )
                    )
                }
            }
            val comparison = trends.comparison(range)
            val maximum = maxOf(comparison.recent.millis, comparison.previous.millis, 1L)
            ReadingTrendPeriod(
                if (range ==
                    ReadingTrendRange.WEEK
                ) {
                    R.string.activity_trend_last_7
                } else {
                    R.string.activity_trend_last_30
                },
                comparison.recent,
                maximum,
                true,
                Modifier.testTag("activity.trendRecent")
            )
            ReadingTrendPeriod(
                if (range ==
                    ReadingTrendRange.WEEK
                ) {
                    R.string.activity_trend_previous_7
                } else {
                    R.string.activity_trend_previous_30
                },
                comparison.previous,
                maximum,
                false,
                Modifier.testTag("activity.trendPrevious")
            )
            Text(
                stringResource(R.string.activity_trend_local),
                color = colors.textSecondary,
                style = ChromeType.caption
            )
        } else if (unlocked) {
            Text(
                stringResource(R.string.activity_no_reading),
                color = colors.textSecondary,
                style = ChromeType.body,
                modifier = Modifier.testTag("activity.trendEmpty")
            )
        } else if (onSeePlus != null) {
            Row(
                Modifier.fillMaxWidth().heightIn(min = 56.dp).wadiGlass()
                    .clickable(role = Role.Button, onClick = onSeePlus)
                    .padding(Spacing.md).testTag("activity.trendUnlock"),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Icon(Icons.Default.BarChart, contentDescription = null, tint = colors.textPrimary)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        stringResource(R.string.activity_trend_unlock),
                        color = colors.textPrimary,
                        style = ChromeType.body
                    )
                    Text(
                        stringResource(R.string.activity_trend_compare),
                        color = colors.textSecondary,
                        style = ChromeType.caption
                    )
                }
                Icon(
                    Icons.AutoMirrored.Filled.NavigateNext,
                    contentDescription = null,
                    tint = colors.textSecondary
                )
            }
        }
    }
}

@Composable
private fun ReadingTrendPeriod(
    label: Int,
    summary: ReadingPeriodSummary,
    maximum: Long,
    recent: Boolean,
    modifier: Modifier = Modifier
) {
    val colors = LocalHadithlyColors.current
    val numbers = NumberFormat.getIntegerInstance(LocalConfiguration.current.locales[0])
    Column(
        modifier.fillMaxWidth().semantics(mergeDescendants = true) {
        },
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Text(stringResource(label), style = ChromeType.body, color = colors.textPrimary)
        if (summary.millis > 0L) {
            Text(
                readingTime(summary.millis),
                style = ChromeType.title.copy(fontWeight = FontWeight.SemiBold),
                color = colors.textPrimary
            )
            ActivityStat(R.string.activity_days_read, numbers.format(summary.daysRead))
        } else {
            Text(
                stringResource(R.string.activity_no_reading),
                style = ChromeType.caption,
                color = colors.textSecondary
            )
        }
        Box(
            Modifier.fillMaxWidth().height(
                6.dp
            ).clip(ChromeShapes.pill).background(colors.divider).clearAndSetSemantics {
            }
        ) {
            Box(
                Modifier.fillMaxWidth(
                    (summary.millis.toDouble() / maximum.toDouble()).toFloat().coerceIn(0f, 1f)
                )
                    .height(
                        6.dp
                    ).clip(
                        ChromeShapes.pill
                    ).background(if (recent) colors.interactive else colors.textSecondary)
            )
        }
    }
}

@Composable
private fun ActivitySummary(progress: ReadingProgress) {
    val colors = LocalHadithlyColors.current
    val numbers = NumberFormat.getIntegerInstance(LocalConfiguration.current.locales[0])
    Column(
        Modifier.fillMaxWidth().testTag("activity.basicSummary"),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                stringResource(R.string.activity_all),
                style = ChromeType.caption,
                color = colors.textSecondary
            )
            Text(
                readingTime(progress.totalMillis),
                style = ChromeType.rootHeading,
                color = colors.textPrimary
            )
        }
        ActivityStat(R.string.activity_week, readingTime(progress.weekMillis))
        ActivityStat(R.string.activity_days_read, numbers.format(progress.daysRead))
    }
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
