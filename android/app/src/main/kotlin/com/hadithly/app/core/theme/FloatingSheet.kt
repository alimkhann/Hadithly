package com.hadithly.app.core.theme

import android.app.ActivityManager
import android.os.Build
import android.os.PowerManager
import android.view.HapticFeedbackConstants
import android.view.WindowManager
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import com.hadithly.app.core.settings.performAppHapticFeedback
import java.util.function.Consumer
import kotlin.math.abs
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

private enum class SheetPanSource { NONE, DIRECT, SCROLL }

/** A small pull returns; a deliberate long drag or fast flick dismisses the panel. */
internal fun shouldDismissFloatingSheet(
    distance: Float,
    panelHeight: Float,
    velocity: Float,
    density: Float
): Boolean {
    if (distance <= 0f || panelHeight <= 0f || density <= 0f) return false
    val threshold = (panelHeight * .18f).coerceIn(56f * density, 112f * density)
    return distance >= threshold || (distance >= 18f * density && velocity >= 850f * density)
}

/**
 * A floating, bottom-anchored sheet for fixed-height app-owned editors.
 * A close action may replace dismissal (e.g. proceed to another destination) only after
 * the panel leaves. System pickers and platform-auth flows should remain separate.
 */
@Composable
internal fun FloatingSheet(
    fraction: Float,
    onDismiss: () -> Unit,
    shouldDismiss: () -> Boolean = { true },
    fitContent: Boolean = false,
    content: @Composable (close: () -> Unit, closeThen: (() -> Unit) -> Unit) -> Unit
) {
    val context = LocalContext.current
    val hapticView = LocalView.current
    val motion = rememberMotionAllowed()
    val colors = LocalHadithlyColors.current
    val fullHeight =
        with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() }
    val accessible = LocalDensity.current.fontScale > 1.3f
    val lowPower = context.getSystemService(PowerManager::class.java)?.isPowerSaveMode == true
    val lowRam = context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true
    val highContrast = rememberStrongGlassContrast()
    val manager = context.getSystemService(WindowManager::class.java)
    var blurEnabled by remember(manager) {
        mutableStateOf(
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                manager?.isCrossWindowBlurEnabled == true
        )
    }
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && manager != null) {
        DisposableEffect(manager) {
            val listener = Consumer<Boolean> { blurEnabled = it }
            manager.addCrossWindowBlurEnabledListener(context.mainExecutor, listener)
            onDispose { manager.removeCrossWindowBlurEnabledListener(listener) }
        }
    }
    // Use actual cross-window blur; the shared Reader material supplies only a
    // restrained tint and a solid fallback on devices that cannot render frost.
    val glass =
        blurEnabled && !lowPower && !lowRam && !highContrast &&
            LocalView.current.isHardwareAccelerated
    val sheetSurface = remember(colors, glass, highContrast) {
        colors.sheetGlassSurface(blurred = glass, highContrast = highContrast)
    }
    val progress = remember { Animatable(if (motion) 0f else 1f) }
    val scope = rememberCoroutineScope()
    val dismissAction by rememberUpdatedState(onDismiss)
    val dismissGuard by rememberUpdatedState(shouldDismiss)
    var closing by remember { mutableStateOf(false) }
    var pressed by remember { mutableStateOf(false) }
    val touchHighlight by animateFloatAsState(
        targetValue = if (pressed && motion && glass && !closing) 1f else 0f,
        animationSpec = tween(if (pressed) 100 else 180),
        label = "sheet press"
    )
    var dragOffset by remember { mutableFloatStateOf(0f) }
    var panSource by remember { mutableStateOf(SheetPanSource.NONE) }
    var panelHeight by remember { mutableFloatStateOf(1f) }
    var returnJob by remember { mutableStateOf<Job?>(null) }
    val visibleFraction = progress.value * (1f - dragOffset / panelHeight).coerceIn(0f, 1f)
    val motionNow by rememberUpdatedState(motion)
    val closeThen: (() -> Unit) -> Unit = { action ->
        if (!closing) {
            closing = true
            hapticView.performAppHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            panSource = SheetPanSource.NONE
            returnJob?.cancel()
            scope.launch {
                if (motionNow) {
                    progress.animateTo(
                        0f,
                        tween(270, easing = CubicBezierEasing(.35f, 0f, .7f, 1f))
                    )
                } else {
                    progress.snapTo(0f)
                }
                action()
            }
        }
    }
    val close: () -> Unit = {
        if (!closing) {
            if (dismissGuard()) {
                closeThen { dismissAction() }
            } else {
                // Inline confirmations intercept the first Back/outside gesture.
                // If the user dragged rather than tapped, return the sheet to its detent.
                returnJob?.cancel()
                returnJob = scope.launch {
                    animate(
                        dragOffset,
                        0f,
                        animationSpec = spring(dampingRatio = .85f, stiffness = 550f)
                    ) {
                            value,
                            _
                        ->
                        dragOffset = value.coerceAtLeast(0f)
                    }
                }
            }
        }
    }
    LaunchedEffect(motion) {
        if (!closing) {
            if (motion) {
                progress.animateTo(1f, tween(320, easing = CubicBezierEasing(.18f, .78f, .2f, 1f)))
            } else {
                progress.snapTo(1f)
            }
        }
    }

    Dialog(
        onDismissRequest = close,
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            dismissOnClickOutside = false,
            dismissOnBackPress = !closing,
            decorFitsSystemWindows = false
        )
    ) {
        val window = (LocalView.current.parent as? DialogWindowProvider)?.window
        val density = LocalDensity.current
        val blurRadius = with(density) { 16.dp.toPx() }
        DisposableEffect(window) {
            window?.setWindowAnimations(0)
            window?.setDimAmount(0f)
            onDispose {}
        }
        SideEffect {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && window != null) {
                val flag = WindowManager.LayoutParams.FLAG_BLUR_BEHIND
                val hasBlur = window.attributes.flags and flag != 0
                if (glass) {
                    if (!hasBlur) window.addFlags(flag)
                    val attributes = window.attributes
                    val radius = (blurRadius * visibleFraction).toInt()
                    // WindowManager relayout is considerably more expensive than a
                    // layer transform. Update only when the native integer radius changes.
                    if (attributes.blurBehindRadius != radius) {
                        attributes.blurBehindRadius = radius
                        window.attributes = attributes
                    }
                } else if (hasBlur) {
                    window.clearFlags(flag)
                }
            }
        }

        Box(
            Modifier.fillMaxSize().background(
                Color.Black.copy(
                    alpha =
                    (if (glass) .32f else .44f) * visibleFraction
                )
            )
        ) {
            Box(
                Modifier.fillMaxSize().clearAndSetSemantics {}
                    .clickable(
                        interactionSource = remember {
                            MutableInteractionSource()
                        },
                        indication = null,
                        enabled = !closing,
                        onClick = close
                    )
            )
            BoxWithConstraints(
                Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)
                    .imePadding().padding(horizontal = 8.dp, vertical = 8.dp),
                contentAlignment = Alignment.BottomCenter
            ) {
                val targetHeight = (fullHeight * if (accessible) .9f else fraction)
                    .coerceAtMost(maxHeight)
                val latestClose by rememberUpdatedState(close)
                val latestClosing by rememberUpdatedState(closing)
                val imeVisible = WindowInsets.ime.getBottom(density) > 0
                fun restorePan(velocity: Float = 0f) {
                    panSource = SheetPanSource.NONE
                    returnJob?.cancel()
                    if (dragOffset <= 0f) return
                    returnJob = scope.launch {
                        animate(
                            dragOffset,
                            0f,
                            velocity.coerceAtMost(0f),
                            spring(dampingRatio = .88f, stiffness = 550f)
                        ) { value, _ ->
                            dragOffset = value.coerceAtLeast(0f)
                        }
                    }
                }
                fun beginPan(source: SheetPanSource): Boolean {
                    if (latestClosing || progress.value < .90f ||
                        (panSource != SheetPanSource.NONE && panSource != source)
                    ) {
                        return false
                    }
                    returnJob?.cancel()
                    panSource = source
                    pressed = false
                    return true
                }
                fun movePan(amount: Float): Float {
                    val old = dragOffset
                    dragOffset = (old + amount).coerceIn(0f, panelHeight)
                    return dragOffset - old
                }
                fun finishPan(velocity: Float) {
                    if (latestClosing) return
                    panSource = SheetPanSource.NONE
                    if (shouldDismissFloatingSheet(
                            dragOffset,
                            panelHeight,
                            velocity,
                            density.density
                        )
                    ) {
                        latestClose()
                    } else {
                        restorePan(velocity)
                    }
                }

                // Direct header/background drags use coordinates outside the translated
                // panel. A child that has consumed its drag remains in full control.
                val latestBegin by rememberUpdatedState(::beginPan)
                val latestMove by rememberUpdatedState(::movePan)
                val latestFinish by rememberUpdatedState(::finishPan)
                val latestRestore by rememberUpdatedState(::restorePan)
                val drag = if (motion) {
                    Modifier.pointerInput(Unit) {
                        val tracker = VelocityTracker()
                        var ownsPan = false
                        detectVerticalDragGestures(
                            onDragStart = { _ ->
                                tracker.resetTracking()
                                ownsPan = latestBegin(SheetPanSource.DIRECT)
                            },
                            onDragCancel = {
                                if (ownsPan && panSource == SheetPanSource.DIRECT) latestRestore(0f)
                                ownsPan = false
                            },
                            onDragEnd = {
                                if (ownsPan &&
                                    panSource == SheetPanSource.DIRECT
                                ) {
                                    latestFinish(tracker.calculateVelocity().y)
                                }
                                ownsPan = false
                            }
                        ) { change, amount ->
                            if (ownsPan && !latestClosing && panSource == SheetPanSource.DIRECT) {
                                tracker.addPosition(change.uptimeMillis, change.position)
                                change.consume()
                                latestMove(amount)
                            }
                        }
                    }
                } else {
                    Modifier
                }

                // A vertical child scroll consumes the drag normally until the top.
                // Only its unconsumed positive distance then moves the sheet. Reversing
                // first returns the sheet to its detent, then scrolls the content.
                val nestedEnabled by rememberUpdatedState(motion && !imeVisible)
                val nested = remember {
                    object : NestedScrollConnection {
                        override fun onPreScroll(
                            available: Offset,
                            source: NestedScrollSource
                        ): Offset {
                            if (!nestedEnabled || latestClosing ||
                                source != NestedScrollSource.UserInput ||
                                panSource != SheetPanSource.SCROLL ||
                                dragOffset <= 0f
                            ) {
                                return Offset.Zero
                            }
                            return Offset(0f, latestMove(available.y))
                        }

                        override fun onPostScroll(
                            consumed: Offset,
                            available: Offset,
                            source: NestedScrollSource
                        ): Offset {
                            if (!nestedEnabled || latestClosing ||
                                source != NestedScrollSource.UserInput ||
                                available.y <= 0f || panSource == SheetPanSource.DIRECT ||
                                abs(consumed.x + available.x) >= abs(consumed.y + available.y)
                            ) {
                                return Offset.Zero
                            }
                            if (!latestBegin(SheetPanSource.SCROLL)) return Offset.Zero
                            return Offset(0f, latestMove(available.y))
                        }

                        override suspend fun onPreFling(available: Velocity): Velocity {
                            if (panSource != SheetPanSource.SCROLL) return Velocity.Zero
                            if (dragOffset <= 0f) {
                                panSource = SheetPanSource.NONE
                                return Velocity.Zero
                            }
                            latestFinish(available.y)
                            return Velocity(0f, available.y)
                        }

                        override suspend fun onPostFling(
                            consumed: Velocity,
                            available: Velocity
                        ): Velocity {
                            if (panSource != SheetPanSource.SCROLL) return Velocity.Zero
                            latestFinish(available.y)
                            return Velocity(0f, available.y)
                        }
                    }
                }
                LaunchedEffect(motion, imeVisible) {
                    if ((!motion || imeVisible) && panSource == SheetPanSource.SCROLL) restorePan()
                }
                // Observe without consuming: scroll/drag/text inputs still receive the original
                // gesture. Cancel illumination as soon as any movement exceeds ordinary touch slop.
                val press = if (glass && motion && !closing) {
                    Modifier.pointerInput(Unit) {
                        awaitEachGesture {
                            val first =
                                awaitFirstDown(
                                    requireUnconsumed = false,
                                    pass = PointerEventPass.Initial
                                )
                            pressed = true
                            try {
                                do {
                                    val event = awaitPointerEvent(PointerEventPass.Initial)
                                    val tracked = event.changes.firstOrNull { it.id == first.id }
                                    if (tracked == null || !tracked.pressed ||
                                        (tracked.position - first.position).getDistance() >
                                        viewConfiguration.touchSlop
                                    ) {
                                        pressed = false
                                    }
                                } while (event.changes.any { it.pressed })
                            } finally {
                                pressed = false
                            }
                        }
                    }
                } else {
                    Modifier
                }
                val shape = RoundedCornerShape(36.dp)
                val dark = colors.surface.luminance() < .5f
                val rimTone = if (dark) Color.White else Color.Black
                val rim = Brush.verticalGradient(
                    listOf(
                        rimTone.copy(alpha = .14f + .10f * touchHighlight),
                        rimTone.copy(alpha = .04f + .05f * touchHighlight),
                        rimTone.copy(alpha = .10f + .07f * touchHighlight)
                    )
                )
                Surface(
                    modifier = Modifier.widthIn(max = 520.dp).fillMaxWidth()
                        .then(
                            if (fitContent) {
                                Modifier.heightIn(
                                    max = targetHeight
                                )
                            } else {
                                Modifier.height(targetHeight)
                            }
                        )
                        .onSizeChanged { panelHeight = it.height.toFloat().coerceAtLeast(1f) }
                        .testTag("floatingSheet.surface")
                        .then(press)
                        .then(drag)
                        .then(if (motion) Modifier.nestedScroll(nested) else Modifier)
                        .graphicsLayer {
                            translationY =
                                if (motion) {
                                    (size.height + 16.dp.toPx()) * (1f - progress.value) +
                                        dragOffset * progress.value
                                } else {
                                    0f
                                }
                            val scale = 1f + .007f * touchHighlight
                            scaleX = scale
                            scaleY = scale
                        }
                        .then(if (glass) Modifier.border(.7.dp, rim, shape) else Modifier)
                        .then(
                            if (closing) {
                                Modifier.clearAndSetSemantics {}.pointerInput(Unit) {
                                    awaitPointerEventScope {
                                        while (true) {
                                            awaitPointerEvent(
                                                PointerEventPass.Initial
                                            ).changes.forEach {
                                                it.consume()
                                            }
                                        }
                                    }
                                }
                            } else {
                                Modifier
                            }
                        ),
                    shape = shape,
                    color = sheetSurface,
                    contentColor = colors.textPrimary
                ) {
                    Box(
                        (if (fitContent) Modifier.fillMaxWidth() else Modifier.fillMaxSize()).then(
                            if (glass) {
                                Modifier.background(
                                    Color.White.copy(
                                        alpha =
                                        .025f * touchHighlight
                                    )
                                )
                            } else {
                                Modifier
                            }
                        )
                    ) {
                        content(close, closeThen)
                    }
                }
            }
        }
    }
}
