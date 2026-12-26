package com.hadithly.app.core.theme

import android.app.ActivityManager
import android.content.Intent
import android.content.IntentFilter
import android.graphics.ColorMatrixColorFilter
import android.graphics.RenderEffect
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.os.Build
import android.os.PowerManager
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.drawOutline
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import com.hadithly.app.BuildConfig
import kotlin.math.ceil

internal val LocalOnboardingGlassBackdrop = staticCompositionLocalOf<DockBackdrop?> { null }

internal enum class OnboardingGlassLayer { Scene, Embedded }

internal fun capturesOnboardingScene(
    layer: OnboardingGlassLayer,
    backdropAvailable: Boolean
): Boolean = layer == OnboardingGlassLayer.Scene && backdropAvailable

internal fun supportsOnboardingBackdrop(
    sdk: Int,
    hardwareAccelerated: Boolean,
    lowRam: Boolean,
    powerSave: Boolean,
    highContrast: Boolean,
    thermalSevere: Boolean = false
): Boolean =
    sdk >= 31 && hardwareAccelerated && !lowRam && !powerSave && !highContrast && !thermalSevere

internal fun supportsMaterialGlassPreview(
    sdk: Int,
    memoryClassMb: Int,
    debugPreview: Boolean
): Boolean = debugPreview && sdk >= 34 && memoryClassMb >= 192

internal fun glassFrostMatrix(dark: Boolean, saturation: Float, contrast: Float): FloatArray {
    val red = .213f * (1f - saturation) * contrast
    val green = .715f * (1f - saturation) * contrast
    val blue = .072f * (1f - saturation) * contrast
    val diagonal = saturation * contrast
    val offset = (if (dark) .25f else .80f) * 255f * (1f - contrast)
    return floatArrayOf(
        red + diagonal, green, blue, 0f, offset,
        red, green + diagonal, blue, 0f, offset,
        red, green, blue + diagonal, 0f, offset,
        0f, 0f, 0f, 1f, 0f
    )
}

internal fun onboardingGlassFrostMatrix(dark: Boolean): FloatArray =
    glassFrostMatrix(dark, .52f, .82f)

@RequiresApi(31)
internal fun frostedGlassBackdrop(blur: Float, matrix: FloatArray): RenderEffect =
    RenderEffect.createColorFilterEffect(
        ColorMatrixColorFilter(matrix),
        RenderEffect.createBlurEffect(blur, blur, Shader.TileMode.CLAMP)
    )

@Composable
internal fun rememberOnboardingGlassBackdrop(): DockBackdrop? {
    val context = LocalContext.current.applicationContext
    val activityManager =
        remember(context) { context.getSystemService(ActivityManager::class.java) }
    val powerManager = remember(context) { context.getSystemService(PowerManager::class.java) }
    var powerSave by remember(powerManager) {
        mutableStateOf(powerManager?.isPowerSaveMode == true)
    }
    var thermalSevere by remember(powerManager) {
        mutableStateOf(
            Build.VERSION.SDK_INT >= 29 &&
                (powerManager?.currentThermalStatus ?: 0) >= PowerManager.THERMAL_STATUS_SEVERE
        )
    }
    DisposableEffect(powerManager) {
        if (Build.VERSION.SDK_INT >= 29 && powerManager != null) {
            val listener = PowerManager.OnThermalStatusChangedListener { status ->
                thermalSevere = status >= PowerManager.THERMAL_STATUS_SEVERE
            }
            powerManager.addThermalStatusListener(context.mainExecutor, listener)
            onDispose { powerManager.removeThermalStatusListener(listener) }
        } else {
            onDispose { }
        }
    }
    DisposableEffect(context, powerManager) {
        val receiver = object : android.content.BroadcastReceiver() {
            override fun onReceive(context: android.content.Context, intent: Intent) {
                powerSave = powerManager?.isPowerSaveMode == true
            }
        }
        ContextCompat.registerReceiver(
            context,
            receiver,
            IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        powerSave = powerManager?.isPowerSaveMode == true
        onDispose { context.unregisterReceiver(receiver) }
    }
    if (!supportsOnboardingBackdrop(
            sdk = Build.VERSION.SDK_INT,
            hardwareAccelerated = LocalView.current.isHardwareAccelerated,
            lowRam = activityManager?.isLowRamDevice == true,
            powerSave = powerSave,
            highContrast = rememberStrongGlassContrast(),
            thermalSevere = thermalSevere
        )
    ) {
        return null
    }
    return rememberDockBackdrop()
}

@Composable
internal fun Modifier.onboardingGlass(
    shape: Shape = ChromeShapes.panel,
    source: DockBackdrop? = LocalOnboardingGlassBackdrop.current,
    selected: Boolean = false,
    pressed: Boolean = false,
    layer: OnboardingGlassLayer = OnboardingGlassLayer.Scene,
    fillsSelection: Boolean = false
): Modifier {
    val colors = LocalHadithlyColors.current
    if (layer == OnboardingGlassLayer.Embedded) {
        return embeddedOnboardingGlass(shape, selected, pressed, fillsSelection)
    }
    val clipped = clip(shape)
    if (!capturesOnboardingScene(layer, source != null) || Build.VERSION.SDK_INT < 31 ||
        source == null
    ) {
        return clipped.background(
            if (selected) {
                colors.interactiveSoft.compositeOver(
                    colors.surfaceElevated
                )
            } else {
                colors.surfaceElevated
            }
        )
            .drawWithContent {
                if (pressed) drawRect(colors.textPrimary.copy(alpha = .09f))
                drawContent()
            }
            .border(
                if (selected) 1.5.dp else .65.dp,
                if (selected) colors.interactive else colors.divider,
                shape
            )
    }
    val dark = colors.background.luminance() < .5f
    val optical = Build.VERSION.SDK_INT >= 33
    val context = LocalContext.current.applicationContext
    val materialGlass = remember(context) {
        val memoryClass = context.getSystemService(ActivityManager::class.java)?.memoryClass ?: 0
        supportsMaterialGlassPreview(
            Build.VERSION.SDK_INT,
            memoryClass,
            BuildConfig.DEBUG && !BuildConfig.AUTOMATION
        )
    }
    val tintValue =
        colors.surface.red * .213f + colors.surface.green * .715f + colors.surface.blue * .072f
    val tint = Color(tintValue, tintValue, tintValue, alpha = if (selected) .20f else .12f)
    val frostMatrix = remember(dark) { onboardingGlassFrostMatrix(dark) }
    val rim = remember(dark) {
        Brush.linearGradient(
            0f to Color.White.copy(alpha = if (dark) .22f else .48f),
            .43f to Color.White.copy(alpha = if (dark) .06f else .16f),
            1f to Color.White.copy(alpha = if (dark) .15f else .30f)
        )
    }
    val sheen = remember(dark) {
        Brush.verticalGradient(
            0f to Color.White.copy(alpha = if (dark) .075f else .16f),
            .48f to Color.White.copy(alpha = if (dark) .04f else .09f),
            1f to Color.White.copy(alpha = if (dark) .045f else .10f)
        )
    }
    val motion = rememberMotionAllowed()
    val touchLight by animateFloatAsState(
        targetValue = if (pressed) .10f else 0f,
        animationSpec = tween(if (motion) 125 else 0),
        label = "onboarding glass light"
    )
    val filtered = rememberGraphicsLayer()
    var position by remember { mutableStateOf<Offset?>(null) }
    return clipped.onGloballyPositioned { position = it.positionInRoot() }
        .drawWithCache {
            val outline = shape.createOutline(size, layoutDirection, this)
            val roundness = (outline as? Outline.Rounded)?.roundRect?.topLeftCornerRadius?.x ?: 0f
            val small = size.minDimension < 64.dp.toPx()
            val blur = if (small) 11.dp.toPx() else 14.dp.toPx()
            val lensArea = size.width * size.height <= 68_000f * density * density
            val bevel = if (lensArea) minOf(10.dp.toPx(), roundness * .42f) else 0f
            val shift = minOf(4.dp.toPx(), bevel * .55f)
            val richLens =
                materialGlass && lensArea && roundness > 0f && size.minDimension >= 28.dp.toPx()
            val richBevel = minOf(20.dp.toPx(), size.minDimension * .21f)
            val extrusion = minOf(6.dp.toPx(), size.minDimension * .068f)
            val strength = minOf(72f, 16.dp.toPx(), size.minDimension * .40f)
            val aberration = minOf(4f, strength * .07f)
            val sampleReach =
                blur * 2f + if (richLens) maxOf(strength + aberration, shift) else shift
            val pad = ceil(sampleReach).toInt()
            val extent = IntSize(
                ceil(size.width).toInt() + pad * 2,
                ceil(size.height).toInt() + pad * 2
            )
            val frost = frostedGlassBackdrop(blur, frostMatrix)
            val richEffect = if (richLens && Build.VERSION.SDK_INT >= 34) {
                runCatching {
                    materialGlassOnboardingLens(
                        frost, pad.toFloat(), size.width, size.height,
                        roundness, richBevel, extrusion, strength, aberration, tint
                    )
                }.onSuccess { Log.d("OnboardingGlass", "MaterialGlass optics active") }
                    .onFailure {
                        Log.w(
                            "OnboardingGlass",
                            "MaterialGlass optics unavailable; using fallback",
                            it
                        )
                    }
                    .getOrNull()
            } else {
                null
            }
            filtered.renderEffect =
                richEffect ?: if (optical && Build.VERSION.SDK_INT >= 33 && bevel > 0f) {
                    runCatching {
                        onboardingLens(
                            frost,
                            pad.toFloat(),
                            size.width,
                            size.height,
                            roundness,
                            bevel,
                            shift
                        )
                    }.getOrElse { frost.asComposeRenderEffect() }
                } else {
                    frost.asComposeRenderEffect()
                }
            onDrawWithContent {
                val origin = source.position
                val target = position
                if (origin != null && target != null && source.layer.size.width > 0) {
                    val delta = origin - target
                    filtered.record(size = extent) {
                        translate(delta.x + pad, delta.y + pad) { drawLayer(source.layer) }
                    }
                    translate(-pad.toFloat(), -pad.toFloat()) { drawLayer(filtered) }
                    if (richEffect == null) drawRect(tint)
                    drawRect(sheen)
                } else {
                    drawRect(colors.surfaceElevated)
                }
                if (touchLight > 0f) drawRect(colors.textPrimary.copy(alpha = touchLight))
                drawContent()
                if (richEffect == null) drawOutline(outline, rim, style = Stroke(1.3.dp.toPx()))
            }
        }
        .then(
            if (selected) {
                Modifier.border(
                    1.dp,
                    colors.interactive.copy(alpha = .82f),
                    shape
                )
            } else {
                Modifier
            }
        )
}

@Composable
private fun Modifier.embeddedOnboardingGlass(
    shape: Shape,
    selected: Boolean,
    pressed: Boolean,
    fillsSelection: Boolean
): Modifier {
    val colors = LocalHadithlyColors.current
    val filled = selected && fillsSelection
    val strong = rememberStrongGlassContrast()
    val dark = colors.background.luminance() < .5f
    val fill = when {
        filled -> colors.interactive
        strong -> if (selected) {
            colors.interactiveSoft.compositeOver(
                colors.surfaceElevated
            )
        } else {
            colors.surfaceElevated
        }
        selected -> colors.textPrimary.copy(alpha = .16f)
        else -> colors.textPrimary.copy(alpha = if (dark) .085f else .065f)
    }
    val rim = remember(dark, colors.textPrimary) {
        val ink = colors.textPrimary
        Brush.linearGradient(
            0f to ink.copy(alpha = .17f),
            .48f to ink.copy(alpha = .055f),
            1f to ink.copy(alpha = .12f)
        )
    }
    val motion = rememberMotionAllowed()
    val light by animateFloatAsState(
        if (pressed) .09f else 0f,
        tween(if (motion) 125 else 0),
        label = "embedded glass light"
    )
    val surface = clip(shape).background(fill).drawWithContent {
        if (light >
            0f
        ) {
            drawRect(
                (if (filled) colors.onInteractive else colors.textPrimary).copy(alpha = light)
            )
        }
        drawContent()
    }
    return when {
        filled -> surface
        selected -> surface.border(1.dp, colors.interactive.copy(alpha = .76f), shape)
        strong -> surface.border(.65.dp, colors.divider, shape)
        else -> surface.border(.55.dp, rim, shape)
    }
}

@RequiresApi(33)
private fun onboardingLens(
    frost: RenderEffect,
    pad: Float,
    width: Float,
    height: Float,
    radius: Float,
    bevel: Float,
    shift: Float
): androidx.compose.ui.graphics.RenderEffect {
    val shader = RuntimeShader(
        """
        uniform shader background;
        uniform float4 geometry;
        uniform float3 optical;
        half4 main(float2 p) {
            float2 axis = p - geometry.xy - optical.x;
            float2 q = abs(axis) - geometry.xy + geometry.z;
            float2 corner = max(q, float2(0.0));
            float cornerLen = length(corner);
            float distance = cornerLen + min(max(q.x, q.y), 0.0) - geometry.z;
            float2 normal = cornerLen > 0.001 ? corner / cornerLen :
                (q.x > q.y ? float2(1, 0) : float2(0, 1));
            normal *= sign(axis);
            float edge = 1.0 - smoothstep(0.0, geometry.w, max(0.0, -distance));
            float lens = edge * edge;
            half4 color = background.eval(p - normal * lens * optical.y);
            float highlight = max(0.0, dot(normal, float2(-0.52, -0.85))) * lens;
            color.rgb = min(color.rgb + half3(half(highlight * optical.z)) * color.a, half3(color.a));
            return color;
        }
        """.trimIndent()
    )
    shader.setFloatUniform("geometry", width / 2f, height / 2f, radius, bevel)
    shader.setFloatUniform("optical", pad, shift, .055f)
    val refracted = RenderEffect.createRuntimeShaderEffect(shader, "background")
    return RenderEffect.createChainEffect(refracted, frost).asComposeRenderEffect()
}
