package com.hadithly.app.core.theme

import android.database.ContentObserver
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.compose.animation.core.*
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.hadithly.app.core.preferences.nativeText
object InterfaceMotion {
    const val QUICK = 150
    const val STEP = 250
    const val REVEAL = 400
    const val SHIMMER = 2000
    const val TRAVEL_DP = 8
}

@Composable
fun rememberMotionAllowed(): Boolean {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    fun animationsEnabled() = Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
    var enabled by remember { mutableStateOf(animationsEnabled()) }
    var active by remember { mutableStateOf(lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) }
    DisposableEffect(context, lifecycle) {
        val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) { enabled = animationsEnabled() }
        }
        val lifecycleObserver = LifecycleEventObserver { _, _ ->
            active = lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
            enabled = animationsEnabled()
        }
        context.contentResolver.registerContentObserver(Settings.Global.getUriFor(Settings.Global.ANIMATOR_DURATION_SCALE), false, observer)
        lifecycle.addObserver(lifecycleObserver)
        onDispose {
            context.contentResolver.unregisterContentObserver(observer)
            lifecycle.removeObserver(lifecycleObserver)
        }
    }
    return enabled && active
}

@Composable
internal fun rememberSkeletonShimmer(
    animated: Boolean = true,
    duration: Int = InterfaceMotion.SHIMMER
): State<Float>? {
    if (!animated || !rememberMotionAllowed()) return null
    val transition = rememberInfiniteTransition(label = "loading shimmer")
    return transition.animateFloat(
        0f,
        1f,
        infiniteRepeatable(tween(duration, easing = LinearEasing)),
        label = "shimmer position"
    )
}

private fun ContentDrawScope.highlight(progress: Float, color: Color) {
    val start = size.width * (progress * 2 - 0.5f)
    drawRect(
        Brush.linearGradient(
            listOf(Color.Transparent, color, Color.Transparent),
            start = Offset(start, 0f),
            end = Offset(start + size.width * .5f, size.height)
        )
    )
}

enum class SkeletonKind { Paragraph, Daily, Rows, Compact }

@Composable
fun ContentSkeleton(
    kind: SkeletonKind = SkeletonKind.Paragraph,
    animated: Boolean = true,
    label: String = nativeText("Loading…"),
    modifier: Modifier = Modifier,
    arabicVisible: Boolean = true,
    translationVisible: Boolean = true,
    translationRTL: Boolean = false,
    arabicLineHeight: Dp = 42.dp
) {
    val colors = LocalHadithlyColors.current
    val progress = rememberSkeletonShimmer(animated)
    val accessibleLabel = nativeText(label)
    Column(
        modifier.testTag("loading.skeleton").clearAndSetSemantics {
            contentDescription =
                accessibleLabel
        }
    ) {
        when (kind) {
            SkeletonKind.Compact -> SkeletonLines(listOf(.78f, .48f), 7.dp, 7.dp, progress)
            SkeletonKind.Paragraph -> SkeletonLines(
                listOf(.96f, .88f, .63f),
                11.dp,
                10.dp,
                progress
            )
            SkeletonKind.Daily -> Column(verticalArrangement = Arrangement.spacedBy(13.dp)) {
                // Real Daily card has the source/reference row above independently
                // directed paragraphs, not one generic LTR placeholder block.
                Row(
                    Modifier.fillMaxWidth().height(42.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(Spacing.sm)
                ) {
                    SkeletonBlock(Modifier.size(8.dp), progress)
                    SkeletonBlock(Modifier.fillMaxWidth(.48f).height(10.dp), progress)
                }
                if (arabicVisible) {
                    val bar = (arabicLineHeight * .42f).coerceIn(12.dp, 24.dp)
                    SkeletonLines(
                        listOf(.94f, .86f, .58f),
                        bar,
                        (arabicLineHeight - bar).coerceAtLeast(8.dp),
                        progress,
                        alignment = AbsoluteAlignment.Right,
                        tag = "loading.daily.arabic"
                    )
                }
                if (translationVisible) {
                    SkeletonLines(
                        listOf(.96f, .84f, .64f),
                        11.dp,
                        11.dp,
                        progress,
                        alignment =
                        if (translationRTL) AbsoluteAlignment.Right else AbsoluteAlignment.Left,
                        tag = "loading.daily.translation"
                    )
                }
            }
            SkeletonKind.Rows -> Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                repeat(3) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Box(
                            Modifier.size(
                                46.dp,
                                60.dp
                            ).clip(RoundedCornerShape(10.dp)).background(colors.surfaceElevated)
                        )
                        SkeletonLines(listOf(.92f, .62f, .42f), 10.dp, 9.dp, progress)
                    }
                }
            }
        }
    }
}

@Composable
internal fun SkeletonBlock(
    modifier: Modifier,
    progress: State<Float>?,
    shape: Shape = ChromeShapes.pill
) {
    val colors = LocalHadithlyColors.current
    Box(
        modifier.clip(shape).background(colors.surfaceElevated).drawWithContent {
            drawContent()
            // Read the animation in draw, not composition: frame updates repaint
            // shapes without remeasuring or rebuilding the screen.
            progress?.value?.let { highlight(it, colors.interactive.copy(alpha = .12f)) }
        }
    )
}

@Composable
internal fun SkeletonLines(
    widths: List<Float>,
    height: Dp,
    gap: Dp,
    progress: State<Float>?,
    alignment: Alignment.Horizontal = Alignment.Start,
    tag: String? = null
) {
    Column(
        Modifier.fillMaxWidth().then(if (tag != null) Modifier.testTag(tag) else Modifier),
        verticalArrangement = Arrangement.spacedBy(gap),
        horizontalAlignment = alignment
    ) {
        widths.forEachIndexed { index, fraction ->
            SkeletonBlock(
                Modifier.fillMaxWidth(fraction).height(height)
                    .then(if (tag != null) Modifier.testTag("$tag.$index") else Modifier),
                progress
            )
        }
    }
}

@Composable
fun ArticleLoadingView(title: String, modifier: Modifier = Modifier) {
    Text(title, modifier.fillMaxSize().padding(horizontal = 24.dp).padding(top = 96.dp),
        style = MaterialTheme.typography.bodyMedium, color = LocalHadithlyColors.current.textSecondary)
}
