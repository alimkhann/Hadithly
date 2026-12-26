package com.hadithly.app.features.today

import android.view.HapticFeedbackConstants
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.hadithly.app.R
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.activity.LocalGuestReadingActivity
import com.hadithly.app.features.activity.ReadingProgress
import com.hadithly.app.features.activity.readingElapsedClock
import com.hadithly.app.features.activity.readingGoalFraction
import com.hadithly.app.features.onboarding.goalDuration
import java.text.NumberFormat
import java.util.Locale

internal data class TodayGoalRingState(
    val elapsedMinutes: Long?,
    val targetMinutes: Int?,
    val fraction: Float
)

internal fun todayGoalRingState(progress: ReadingProgress?): TodayGoalRingState =
    TodayGoalRingState(
        elapsedMinutes = progress?.takeIf { it.trackingEnabled }?.todayMillis?.div(60_000L),
        targetMinutes = progress?.targetMinutes?.takeIf { it > 0 },
        fraction = progress?.let { readingGoalFraction(it.todayMillis, it.targetMinutes) } ?: 0f
    )

@Composable
internal fun TodayReadingGoalButton(uiLocale: String, onClick: () -> Unit) {
    val access = LocalGuestReadingActivity.current
    val progress = access?.takeUnless { it.storageUnavailable }?.progress
    val state = todayGoalRingState(progress)
    val colors = LocalHadithlyColors.current
    val locale = remember(uiLocale) { Locale.forLanguageTag(uiLocale) }
    val formatter = remember(locale) {
        NumberFormat.getIntegerInstance(locale).apply { isGroupingUsed = false }
    }
    val elapsed = state.elapsedMinutes?.let { formatter.format(it) } ?: "—"
    val target = state.targetMinutes?.let { formatter.format(it) } ?: "—"
    val section = stringResource(R.string.home_reading_goals)
    val description = when {
        progress == null -> "$section, ${stringResource(R.string.home_activity_unavailable)}"
        !progress.trackingEnabled -> "$section, ${stringResource(R.string.activity_set)}"
        else -> {
            val duration = readingElapsedClock(progress.todayMillis, locale)
            val goal = when {
                state.targetMinutes != null -> stringResource(
                    R.string.home_goal_of,
                    goalDuration(state.targetMinutes, locale)
                )
                progress.goal != null -> stringResource(R.string.activity_rest)
                else -> stringResource(R.string.activity_set)
            }
            "$section, $duration, $goal"
        }
    }
    val motion = rememberMotionAllowed()
    val fill by animateFloatAsState(
        state.fraction,
        tween(if (motion) 250 else 0),
        label = "today goal ring"
    )
    val view = LocalView.current
    IconButton(
        onClick = {
            view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            onClick()
        },
        modifier = Modifier.size(48.dp).wadiGlass(CircleShape, strength = .74f)
            .semantics {
                contentDescription = description
                if (state.targetMinutes !=
                    null
                ) {
                    progressBarRangeInfo = ProgressBarRangeInfo(state.fraction, 0f..1f)
                }
            }.testTag("today.readingGoalShortcut")
    ) {
        Box(Modifier.size(42.dp).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
            Canvas(Modifier.size(38.dp)) {
                val stroke = 2.5.dp.toPx()
                val topLeft = Offset(stroke / 2f, stroke / 2f)
                val arcBounds = Size(size.width - stroke, size.height - stroke)
                val style = Stroke(stroke, cap = StrokeCap.Round)
                drawArc(
                    colors.textSecondary.copy(alpha = .40f),
                    125f,
                    290f,
                    false,
                    topLeft,
                    arcBounds,
                    style = style
                )
                if (fill > 0f) {
                    drawArc(
                        colors.textPrimary,
                        125f,
                        290f * fill,
                        false,
                        topLeft,
                        arcBounds,
                        style = style
                    )
                }
            }
            Text(
                elapsed,
                modifier = Modifier.align(Alignment.Center).size(width = 28.dp, height = 18.dp),
                style = ChromeType.tabular.copy(
                    fontSize = 14.sp,
                    lineHeight = 16.sp,
                    fontWeight = FontWeight.SemiBold,
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center
                ),
                autoSize = TextAutoSize.StepBased(
                    minFontSize = 8.sp,
                    maxFontSize = 14.sp,
                    stepSize = 1.sp
                ),
                maxLines = 1,
                color = colors.textPrimary
            )
            Text(
                target,
                modifier = Modifier.align(
                    Alignment.BottomCenter
                ).size(width = 26.dp, height = 11.dp),
                style = ChromeType.caption.copy(
                    fontSize = 8.sp,
                    lineHeight = 10.sp,
                    fontFeatureSettings = "tnum",
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center
                ),
                autoSize = TextAutoSize.StepBased(
                    minFontSize = 6.sp,
                    maxFontSize = 8.sp,
                    stepSize = 1.sp
                ),
                maxLines = 1,
                color = colors.textPrimary
            )
        }
    }
}
