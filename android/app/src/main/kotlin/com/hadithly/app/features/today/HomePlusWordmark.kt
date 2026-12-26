package com.hadithly.app.features.today

import android.app.ActivityManager
import android.os.PowerManager
import android.view.HapticFeedbackConstants
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import com.hadithly.app.R
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.HadithlyWordmark
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalWadiScene
import com.hadithly.app.core.theme.plusThemeAccent
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.rememberStrongGlassContrast
import kotlinx.coroutines.delay

internal const val HOME_PLUS_REVEAL_MILLIS = 300
internal const val HOME_PLUS_SETTLE_MILLIS = 100L

@Composable
internal fun HomePlusWordmark(
    modifier: Modifier,
    available: Boolean,
    entitled: Boolean,
    pending: Boolean,
    authority: Any?,
    onOpenPlus: (() -> Unit)?
) {
    val colors = LocalHadithlyColors.current
    val context = LocalContext.current
    val view = LocalView.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val lifecycleState by lifecycle.currentStateAsState()
    val motion = rememberMotionAllowed()
    val highContrast = rememberStrongGlassContrast()
    val lowRam =
        remember(context) {
            context.getSystemService(ActivityManager::class.java)?.isLowRamDevice ==
                true
        }
    val powerSave = context.getSystemService(PowerManager::class.java)?.isPowerSaveMode == true
    val animate =
        motion && !highContrast && !lowRam && !powerSave &&
            lifecycleState.isAtLeast(Lifecycle.State.RESUMED)
    val direction = LocalLayoutDirection.current
    val darkScene = colors.background.luminance() < .5f
    val accent = plusThemeAccent(LocalWadiScene.current, darkScene)
    val highlight = lerp(accent, Color.White, if (darkScene) .55f else .27f)
    val shadow = lerp(accent, Color.Black, if (darkScene) .20f else .16f)
    val density = LocalDensity.current
    var wordmarkHeight by remember { mutableIntStateOf(0) }
    // The shipped 420×55 logo has a 51px-high visible alpha bounding box. Match the ink,
    // not the padded image bounds, at any actual measured width or font scale.
    val glyphSize = if (wordmarkHeight >
        0
    ) {
        with(density) { (wordmarkHeight * 51f / 55f).toDp() }
    } else {
        17.dp
    }
    val availableOffer = available && !entitled && onOpenPlus != null
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val pressScale by animateFloatAsState(
        if (pressed && animate) .96f else 1f,
        animationSpec = if (animate) spring(dampingRatio = .76f, stiffness = 520f) else snap(),
        label = "plus press"
    )
    var rowOrigin by remember { mutableStateOf<Offset?>(null) }
    var plusCenter by remember { mutableStateOf<Offset?>(null) }
    val sweep = remember { Animatable(0f) }
    val ripple = remember { Animatable(0f) }
    var activation by remember(authority, entitled, available) {
        mutableStateOf<(() -> Unit)?>(null)
    }
    val activating = activation != null

    LaunchedEffect(animate, available, entitled, activating, authority, pending) {
        sweep.snapTo(0f)
        if (!animate || !available || entitled || activating || pending) return@LaunchedEffect
        delay(1200)
        while (true) {
            sweep.animateTo(1f, tween(650, easing = LinearEasing))
            sweep.snapTo(0f)
            delay(7350)
        }
    }
    LaunchedEffect(activating, authority, entitled, available, animate, lifecycleState, pending) {
        if (!activating) {
            if (!animate) {
                ripple.snapTo(0f)
            } else if (!pending && ripple.value > 0f) {
                ripple.animateTo(0f, tween(170))
            }
            return@LaunchedEffect
        }
        if (!available || entitled || !lifecycleState.isAtLeast(Lifecycle.State.RESUMED)) {
            activation = null
            return@LaunchedEffect
        }
        if (animate) {
            ripple.animateTo(1f, tween(HOME_PLUS_REVEAL_MILLIS, easing = FastOutSlowInEasing))
            delay(HOME_PLUS_SETTLE_MILLIS)
        }
        activation?.invoke()
        activation = null
    }

    Row(
        modifier.heightIn(min = 48.dp)
            .onGloballyPositioned { rowOrigin = it.positionInRoot() }
            .drawWithContent {
                val fraction = ripple.value
                val origin = rowOrigin
                val center = plusCenter
                if (animate && fraction > 0f && fraction < 1f && origin != null && center != null) {
                    val source = center - origin
                    val fade = (1f - fraction) * kotlin.math.sin(fraction * Math.PI / 2).toFloat()
                    val radius = 8.dp.toPx() + fraction * size.width.coerceAtMost(170.dp.toPx())
                    // The theme-colored pressure wave can reach the wordmark, but cannot spill over the other header controls.
                    clipRect(top = -6.dp.toPx(), bottom = size.height + 6.dp.toPx()) {
                        drawCircle(
                            Brush.radialGradient(
                                0f to Color.Transparent,
                                .78f to Color.Transparent,
                                .93f to accent.copy(alpha = .36f * fade),
                                1f to Color.Transparent,
                                center = source,
                                radius = radius
                            ),
                            radius = radius,
                            center = source
                        )
                        drawCircle(
                            highlight.copy(alpha = .65f * fade),
                            radius = radius * .93f,
                            center = source,
                            style = Stroke(width = 1.dp.toPx())
                        )
                    }
                }
                drawContent()
            },
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            Modifier.weight(1f, fill = false).heightIn(min = 44.dp)
                .semantics(mergeDescendants = true) { heading() }.testTag("today.homeHeading"),
            contentAlignment = Alignment.CenterStart
        ) {
            val wordmark = Modifier.widthIn(max = 142.dp * density.fontScale).fillMaxWidth()
                .onSizeChanged { wordmarkHeight = it.height }
                .graphicsLayer {
                    compositingStrategy =
                        if (ripple.value >
                            0f
                        ) {
                            CompositingStrategy.Offscreen
                        } else {
                            CompositingStrategy.Auto
                        }
                }
                .drawWithContent {
                    drawContent()
                    val fraction = ripple.value.coerceIn(0f, 1f)
                    if (fraction <= 0f || size.width <= 0f) return@drawWithContent
                    // SrcAtop confines the material to the existing glyph alpha, without redrawing
                    // the wordmark or allocating another bitmap. The front feathers into the old ink.
                    val material = Brush.verticalGradient(
                        0f to highlight,
                        .24f to accent,
                        .48f to shadow,
                        .73f to lerp(accent, highlight, .38f),
                        1f to accent
                    )
                    if (fraction >= 1f) {
                        drawRect(material, blendMode = BlendMode.SrcAtop)
                    } else {
                        val ltr = direction == LayoutDirection.Ltr
                        val front = if (ltr) size.width * (1f - fraction) else size.width * fraction
                        val feather = 11.dp.toPx().coerceAtMost(
                            size.width * .2f
                        ).coerceAtMost(size.width * (1f - fraction))
                        val solid = if (ltr) {
                            (front + feather).coerceAtMost(size.width)
                        } else {
                            (
                                front -
                                    feather
                                ).coerceAtLeast(0f)
                        }
                        clipRect(
                            left = if (ltr) solid else 0f,
                            right = if (ltr) size.width else solid
                        ) {
                            drawRect(material, blendMode = BlendMode.SrcAtop)
                        }
                        // Four thin translucent strips make the edge read as a soft travelling frost, not a hard wipe.
                        repeat(4) { index ->
                            val a = index / 4f
                            val b = (index + 1) / 4f
                            val x1 = if (ltr) {
                                front + (solid - front) * a
                            } else {
                                front +
                                    (solid - front) * b
                            }
                            val x2 = if (ltr) {
                                front + (solid - front) * b
                            } else {
                                front +
                                    (solid - front) * a
                            }
                            if (x2 > x1) {
                                clipRect(left = x1, right = x2) {
                                    drawRect(
                                        material,
                                        alpha = (a + b) / 2f,
                                        blendMode = BlendMode.SrcAtop
                                    )
                                }
                            }
                        }
                    }
                }
            HadithlyWordmark(colors.textPrimary, wordmark, stringResource(R.string.app_today))
        }
        Box(
            Modifier.size(48.dp).then(
                if (availableOffer) {
                    Modifier.clickable(
                        enabled = !activating && !pending,
                        role = Role.Button,
                        interactionSource = interaction,
                        indication = null,
                        onClick = {
                            view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                            activation = onOpenPlus
                        }
                    ).semantics { contentDescription = "Hadithly+" }.testTag("today.homePlus")
                } else if (entitled) {
                    Modifier.semantics {
                        contentDescription = "Hadithly+"
                    }.testTag("today.homePlusActive")
                } else {
                    Modifier
                }
            ),
            // A fixed-size invisible touch target preserves the goal/profile position;
            // only the actual glyph is visible, directly beside the wordmark.
            contentAlignment = Alignment.CenterStart
        ) {
            if (availableOffer || entitled) {
                Canvas(
                    Modifier.padding(start = 5.dp).size(glyphSize)
                        .onGloballyPositioned {
                            plusCenter =
                                it.positionInRoot() +
                                Offset(it.size.width / 2f, it.size.height / 2f)
                        }
                        .graphicsLayer {
                            val pulse = if (animate &&
                                !activating
                            ) {
                                kotlin.math.sin(sweep.value * Math.PI).toFloat() * .025f
                            } else {
                                0f
                            }
                            val touch = if (activating) {
                                kotlin.math.sin(ripple.value * Math.PI).toFloat() *
                                    .04f
                            } else {
                                0f
                            }
                            scaleX = pressScale * (1f + pulse + touch)
                            scaleY = scaleX
                        }
                ) {
                    val stroke = size.height * .28f
                    val inset = stroke / 2f
                    val horizontalStart = Offset(inset, center.y)
                    val horizontalEnd = Offset(size.width - inset, center.y)
                    val verticalStart = Offset(center.x, inset)
                    val verticalEnd = Offset(center.x, size.height - inset)
                    val material = Brush.verticalGradient(
                        0f to highlight,
                        .42f to accent,
                        1f to shadow
                    )
                    drawLine(
                        material,
                        horizontalStart,
                        horizontalEnd,
                        strokeWidth = stroke,
                        cap = StrokeCap.Round
                    )
                    drawLine(
                        material,
                        verticalStart,
                        verticalEnd,
                        strokeWidth = stroke,
                        cap = StrokeCap.Round
                    )
                    if (animate && sweep.value > 0f && !activating) {
                        // Draw the shine on the cross itself, never a rectangular/circular plate.
                        val x = size.width * (sweep.value * 1.9f - .45f)
                        val shine = Brush.linearGradient(
                            listOf(
                                Color.Transparent,
                                Color.White.copy(alpha = .58f),
                                Color.Transparent
                            ),
                            Offset(x - size.width * .24f, 0f),
                            Offset(x + size.width * .24f, size.height)
                        )
                        drawLine(
                            shine,
                            horizontalStart,
                            horizontalEnd,
                            strokeWidth = stroke,
                            cap = StrokeCap.Round
                        )
                        drawLine(
                            shine,
                            verticalStart,
                            verticalEnd,
                            strokeWidth = stroke,
                            cap = StrokeCap.Round
                        )
                    }
                }
            }
        }
    }
}
