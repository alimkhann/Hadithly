package com.hadithly.app.features.purchases

import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.PowerManager
import androidx.annotation.RequiresApi
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.hadithly.app.core.theme.PlusMaterialColors
import com.hadithly.app.core.theme.rememberMotionAllowed
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.roundToInt
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

internal data class PlateLightPoint(val x: Float, val y: Float)

/** Identical bounded lighting response to the Swift implementation. */
internal object PlateLightMotion {
    val neutral = PlateLightPoint(.18f, -.40f)
    val sweepOrigin = PlateLightPoint(-.76f, -.46f)
    const val DURATION = .72f
    fun ramp(value: Float): Float {
        val t = value.coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }
    fun target(gravity: PlateLightPoint, baseline: PlateLightPoint): PlateLightPoint =
        PlateLightPoint(
            (neutral.x + (gravity.x - baseline.x) * 2.1f).coerceIn(-.88f, .88f),
            (neutral.y + (gravity.y - baseline.y) * 1.8f).coerceIn(-.82f, .78f)
        )
    fun touchTarget(x: Float, y: Float, width: Float, height: Float): PlateLightPoint =
        if (width <= 0f || height <= 0f) {
            neutral
        } else {
            PlateLightPoint(
                ((x / width * 2 - 1) * 1.35f).coerceIn(-.98f, .98f),
                ((y / height * 2 - 1) * 1.1f).coerceIn(-.88f, .88f)
            )
        }
    fun approach(current: PlateLightPoint, target: PlateLightPoint, delta: Float): PlateLightPoint {
        val amount = 1f - exp(-8f * delta.coerceIn(0f, .1f))
        return PlateLightPoint(
            current.x + (target.x - current.x) * amount,
            current.y + (target.y - current.y) * amount
        )
    }
    fun sweep(progress: Float): PlateLightPoint {
        val amount = ramp(progress)
        return PlateLightPoint(
            sweepOrigin.x + (neutral.x - sweepOrigin.x) * amount,
            sweepOrigin.y + (neutral.y - sweepOrigin.y) * amount
        )
    }
}

private class PlateLightController {
    var light by mutableStateOf(PlateLightMotion.sweepOrigin)
    var reveal by mutableFloatStateOf(0f)
    var bandPhase by mutableFloatStateOf(0f)
    var entered = false
    var touchTarget: PlateLightPoint? = null
    var tilt by mutableStateOf(PlateLightPoint(0f, 0f))
    var faceAngle by mutableFloatStateOf(0f)
    var releaseAt: Long? = null
    var ambient = true
    private var manualReturn: Job? = null

    fun touch(
        x: Float,
        y: Float,
        width: Float,
        height: Float,
        scope: CoroutineScope,
        pulse: Boolean = false
    ) {
        manualReturn?.cancel()
        val next = PlateLightMotion.touchTarget(x, y, width, height)
        touchTarget = next
        tilt = PlateLightPoint(next.x * 10f, next.y * -8f)
        releaseAt = if (pulse) System.nanoTime() + 280_000_000L else null
        if (!ambient) {
            light = next
            reveal = 1f
            if (pulse) scheduleManualReturn(scope, 280L)
        }
    }

    fun releaseTouch(scope: CoroutineScope) {
        tilt = PlateLightPoint(0f, 0f)
        if (touchTarget == null) return
        if (!ambient) {
            scheduleManualReturn(scope, 120L)
        } else {
            releaseAt = System.nanoTime() + 120_000_000L
        }
    }

    fun resetTouch() {
        manualReturn?.cancel()
        manualReturn = null
        touchTarget = null
        releaseAt = null
        tilt = PlateLightPoint(0f, 0f)
    }

    private fun scheduleManualReturn(scope: CoroutineScope, milliseconds: Long) {
        manualReturn?.cancel()
        manualReturn = scope.launch {
            delay(milliseconds)
            if (!ambient) {
                touchTarget = null
                releaseAt = null
                light = PlateLightMotion.neutral
            }
        }
    }
    var baseline: PlateLightPoint? = null
    var target = PlateLightMotion.neutral
    fun sample(gravity: PlateLightPoint) {
        val anchor = baseline ?: gravity.also { baseline = it }
        target = PlateLightMotion.target(gravity, anchor)
    }
}

private fun bitmap(context: Context, name: String): ImageBitmap? = runCatching {
    context.assets.open(name).use { BitmapFactory.decodeStream(it)?.asImageBitmap() }
}.getOrNull()

/** Original gold relief; device rotation moves the emitter. Touch alone tilts the plate. */
@Composable
internal fun HadithlyPlusPlateHero(
    modifier: Modifier = Modifier,
    ribbonColor: Color = PlusMaterialColors.plateRibbonDefault,
    ribbonReveal: () -> Float = { 1f },
    animateAmbient: Boolean = true
) {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val motionAllowed = rememberMotionAllowed()
    val power = context.getSystemService(PowerManager::class.java)
    var lowPower by remember(power) { mutableStateOf(power?.isPowerSaveMode == true) }
    var resumed by remember(lifecycle) {
        mutableStateOf(lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED))
    }
    val lowRam =
        remember(context) {
            context.getSystemService(ActivityManager::class.java)?.isLowRamDevice ==
                true
        }
    val height = remember(context) { bitmap(context, "plate-height.png") }
    val backHeight = remember(context) { bitmap(context, "plate-back-height.png") }
    val fallback = remember(context) { bitmap(context, "plate-static.png") }
    val band = remember(context) { bitmap(context, "plate-band.png") }
    val renderer = remember(height, backHeight) {
        if (Build.VERSION.SDK_INT >= 33 &&
            height != null
        ) {
            runCatching { PlateShader(height, backHeight ?: height) }.getOrNull()
        } else {
            null
        }
    }
    val still = renderer == null
    val ambientMotion = animateAmbient && !still && motionAllowed && !lowPower && !lowRam && resumed
    val controller = remember { PlateLightController() }
    val scope = rememberCoroutineScope()
    val interactionMotion = motionAllowed && !lowPower && !lowRam && !still
    val tiltX by animateFloatAsState(
        if (interactionMotion) controller.tilt.y else 0f,
        animationSpec = if (interactionMotion) {
            spring(
                dampingRatio = .72f,
                stiffness = 360f
            )
        } else {
            snap()
        },
        label = "plate pitch"
    )
    val touchY by animateFloatAsState(
        if (interactionMotion) controller.tilt.x else 0f,
        animationSpec = if (interactionMotion) {
            spring(
                dampingRatio = .72f,
                stiffness = 360f
            )
        } else {
            snap()
        },
        label = "plate yaw"
    )
    val faceY by animateFloatAsState(
        controller.faceAngle,
        animationSpec = if (interactionMotion) {
            spring(
                dampingRatio = .90f,
                stiffness = 105f
            )
        } else {
            snap()
        },
        label = "plate flip"
    )
    val backVisible by remember {
        derivedStateOf {
            kotlin.math.cos(Math.toRadians((faceY + touchY).toDouble())) < 0
        }
    }

    val manager = remember(context) { context.getSystemService(SensorManager::class.java) }
    val sensor = remember(manager) {
        manager?.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
            ?: manager?.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
            ?: manager?.getDefaultSensor(Sensor.TYPE_GRAVITY)
            ?: manager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    }
    DisposableEffect(context, lifecycle, power) {
        val observer = LifecycleEventObserver { _, _ ->
            resumed = lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
        }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context?, intent: Intent?) {
                lowPower = power?.isPowerSaveMode == true
            }
        }
        lifecycle.addObserver(observer)
        if (Build.VERSION.SDK_INT >= 33) {
            context.registerReceiver(
                receiver,
                IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED),
                Context.RECEIVER_NOT_EXPORTED
            )
        } else {
            @Suppress("DEPRECATION")
            context.registerReceiver(
                receiver,
                IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
            )
        }
        onDispose {
            lifecycle.removeObserver(observer)
            context.unregisterReceiver(receiver)
        }
    }
    DisposableEffect(manager, sensor, ambientMotion) {
        controller.baseline = null
        controller.target = PlateLightMotion.neutral
        val rotation = FloatArray(9)
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                val isGravity =
                    event.sensor.type == Sensor.TYPE_GRAVITY ||
                        event.sensor.type == Sensor.TYPE_ACCELEROMETER
                if (!isGravity) SensorManager.getRotationMatrixFromVector(rotation, event.values)
                // Component convention matches CoreMotion; an accelerometer/
                // gravity sensor keeps tilt available even without rotation vector.
                val x = if (isGravity) {
                    -event.values[0] / SensorManager.GRAVITY_EARTH
                } else {
                    -rotation[6]
                }
                val z = if (isGravity) {
                    -event.values[2] / SensorManager.GRAVITY_EARTH
                } else {
                    -rotation[8]
                }
                if (x.isFinite() && z.isFinite()) controller.sample(PlateLightPoint(x, z))
            }
            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
        }
        val registered = ambientMotion && sensor != null && manager?.registerListener(
            listener,
            sensor,
            SensorManager.SENSOR_DELAY_GAME
        ) == true
        onDispose { if (registered) manager?.unregisterListener(listener) }
    }
    LaunchedEffect(ambientMotion, resumed) {
        controller.ambient = ambientMotion
        controller.resetTouch()
        if (!ambientMotion) {
            if (resumed) {
                controller.entered = true
                controller.light = PlateLightMotion.neutral
                controller.reveal = 1f
            }
            return@LaunchedEffect
        }
        val animate = !controller.entered
        controller.entered = true
        val start = System.nanoTime()
        var previous = start
        while (true) {
            val now = System.nanoTime()
            val progress = ((now - start) / 1e9f / PlateLightMotion.DURATION).coerceIn(0f, 1f)
            val delta = ((now - previous) / 1e9f).coerceIn(0f, .1f)
            controller.bandPhase = (controller.bandPhase + delta * .46f) % 1f
            if (controller.releaseAt?.let { now >= it } == true) {
                controller.touchTarget = null
                controller.releaseAt = null
            }
            if (animate && progress < 1f && controller.touchTarget == null) {
                controller.light = PlateLightMotion.sweep(progress)
                controller.reveal = PlateLightMotion.ramp(progress)
            } else {
                controller.reveal = 1f
                val next = PlateLightMotion.approach(
                    controller.light,
                    controller.touchTarget ?: controller.target,
                    delta
                )
                if (abs(next.x - controller.light.x) + abs(next.y - controller.light.y) > .0006f) {
                    controller.light = next
                }
            }
            previous = now
            delay(33)
        }
    }
    BoxWithConstraints(modifier.clipToBounds(), contentAlignment = Alignment.Center) {
        val width = minOf(324.dp, maxWidth * .75f, maxHeight * 1.82f)
        val plateHeight = width * .5f
        if (band != null) {
            Canvas(Modifier.fillMaxSize()) {
                val bandHeight = minOf(42.dp.toPx(), size.width * .093f)
                val tileWidth = (bandHeight * band.width / band.height).roundToInt().coerceAtLeast(
                    1
                )
                val tileHeight = bandHeight.roundToInt().coerceAtLeast(1)
                val span = size.width * .85f + bandHeight
                val count = ceil(span / tileWidth).toInt() + 2
                val phase = if (ambientMotion) controller.bandPhase else 0f
                val opacity =
                    ribbonReveal() *
                        if (ambientMotion) {
                            PlateLightMotion.ramp(
                                (controller.reveal - .38f) / .62f
                            )
                        } else {
                            1f
                        }
                rotate(-15f, pivot = center) {
                    drawRect(
                        color = ribbonColor,
                        topLeft = Offset(
                            center.x - span - tileWidth,
                            center.y - tileHeight / 2f
                        ),
                        size = Size((span + tileWidth) * 2f, tileHeight.toFloat()),
                        alpha = opacity
                    )
                    for (index in -count..count) {
                        drawImage(
                            band,
                            dstOffset = IntOffset(
                                (center.x + (index - phase) * tileWidth).roundToInt(),
                                (
                                    center.y -
                                        tileHeight / 2f
                                    ).roundToInt()
                            ),
                            dstSize = IntSize(tileWidth, tileHeight),
                            alpha = opacity
                        )
                    }
                }
            }
        }
        if (still && fallback != null) {
            Image(
                fallback,
                contentDescription = null,
                contentScale = ContentScale.FillBounds,
                modifier = Modifier.size(width, plateHeight)
            )
        } else if (renderer != null && Build.VERSION.SDK_INT >= 33) {
            Canvas(
                Modifier.size(width, plateHeight)
                    .testTag(if (backVisible) "paywall.plate.back" else "paywall.plate.front")
                    .pointerInput(controller, interactionMotion, backHeight != null) {
                        awaitEachGesture {
                            val down = awaitFirstDown(requireUnconsumed = false)
                            var dragging = false
                            var displacement = 0f
                            var completed = false
                            if (interactionMotion) {
                                controller.touch(
                                    down.position.x,
                                    down.position.y,
                                    size.width.toFloat(),
                                    size.height.toFloat(),
                                    scope
                                )
                            }
                            try {
                                while (true) {
                                    val change =
                                        awaitPointerEvent().changes.firstOrNull { it.id == down.id }
                                            ?: break
                                    if (!change.pressed) {
                                        completed = !change.isConsumed
                                        if (!dragging && !change.isConsumed) {
                                            controller.touch(
                                                change.position.x,
                                                change.position.y,
                                                size.width.toFloat(),
                                                size.height.toFloat(),
                                                scope,
                                                pulse = true
                                            )
                                        }
                                        break
                                    }
                                    if (change.isConsumed) break
                                    val shift = change.position - down.position
                                    if (!dragging) {
                                        if (abs(shift.y) > viewConfiguration.touchSlop &&
                                            abs(shift.y) > abs(shift.x)
                                        ) {
                                            break
                                        }
                                        if (abs(shift.x) > viewConfiguration.touchSlop &&
                                            abs(shift.x) > abs(shift.y)
                                        ) {
                                            dragging = true
                                        }
                                    }
                                    if (dragging) {
                                        displacement = shift.x
                                        change.consume()
                                        controller.touch(
                                            change.position.x,
                                            change.position.y,
                                            size.width.toFloat(),
                                            size.height.toFloat(),
                                            scope
                                        )
                                    }
                                }
                            } finally {
                                if (interactionMotion && backHeight != null && completed &&
                                    dragging &&
                                    kotlin.math.abs(displacement) >= size.width * .27f
                                ) {
                                    controller.faceAngle += if (displacement > 0f) 180f else -180f
                                }
                                controller.releaseTouch(scope)
                            }
                        }
                    }.graphicsLayer {
                        // Keep the touch target in the untransformed parent coordinate system.
                        rotationX = tiltX
                        rotationY = faceY + touchY
                        cameraDistance = size.width * 3f
                    }
            ) {
                // Reads animate only the native GPU draw, not the paywall layout.
                renderer.paint(
                    size.width,
                    size.height,
                    controller.light,
                    controller.reveal,
                    backVisible
                )
                drawRect(renderer.brush)
            }
        }
    }
}

@RequiresApi(33)
private class PlateShader(height: ImageBitmap, backHeight: ImageBitmap) {
    private val shader = RuntimeShader(PLATE_METAL_AGSL)
    val brush = ShaderBrush(shader)
    private val heightShader = BitmapShader(
        height.asAndroidBitmap(),
        Shader.TileMode.CLAMP,
        Shader.TileMode.CLAMP
    ).apply { filterMode = BitmapShader.FILTER_MODE_LINEAR }
    private val backShader = BitmapShader(
        backHeight.asAndroidBitmap(),
        Shader.TileMode.CLAMP,
        Shader.TileMode.CLAMP
    ).apply { filterMode = BitmapShader.FILTER_MODE_LINEAR }
    init {
        shader.setInputShader("heightMap", heightShader)
        shader.setInputShader("backHeightMap", backShader)
    }
    fun paint(
        width: Float,
        height: Float,
        light: PlateLightPoint,
        reveal: Float,
        reverse: Boolean
    ) {
        shader.setFloatUniform("size", width, height)
        shader.setFloatUniform("light", light.x, light.y)
        shader.setFloatUniform("reveal", reveal)
        shader.setFloatUniform("reverse", if (reverse) 1f else 0f)
    }
}

// Shared front/back relief, conductor reflectance, and matching silhouette as Metal.
private const val PLATE_METAL_AGSL = """
uniform shader heightMap;
uniform shader backHeightMap;
uniform float2 size;
uniform float2 light;
uniform float reveal;
uniform float reverse;
float relief(float2 p) {
    if (reverse < 0.5) return heightMap.eval(p).a;
    // The page itself is rotating; pre-mirror the selected back image
    // so the original Hadithly relief faces the viewer in reading orientation.
    return backHeightMap.eval(float2(960.0 - p.x, p.y)).a;
}
half4 main(float2 position) {
    float2 mapSize = float2(960.0, 480.0);
    float2 uv = clamp(position / max(size, float2(1.0)), 0.0, 1.0);
    float2 p = uv * mapSize;
    float2 q = abs(p - mapSize * 0.5) - (mapSize * 0.5 - 32.0);
    float distance = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 24.0;
    distance = max(distance, max(35.0 - length(p - float2(-4.0, 240.0)),
                                35.0 - length(p - float2(964.0, 240.0))));
    float alpha = smoothstep(0.0, 1.0, 0.75 - distance);
    if (alpha <= 0.0) return half4(0.0);
    float h = relief(p);
    float dx = (relief(p + float2(2.0, 0.0)) - relief(p - float2(2.0, 0.0))) * 0.25;
    float dy = (relief(p + float2(0.0, 2.0)) - relief(p - float2(0.0, 2.0))) * 0.25;
    float3 normal = normalize(float3(-dx * 54.0, -dy * 54.0, 1.0));
    float2 xy = uv * 2.0 - 1.0;
    float3 L = normalize(float3(light - xy * float2(0.98, 0.72), 0.93));
    float3 H = normalize(L + float3(0.0, 0.0, 1.0));
    float ndh = max(0.0, dot(normal, H));
    float ndl = max(0.0, dot(normal, L));
    float broad = 1.00 * pow(ndh, 12.0);
    float gloss = 3.20 * pow(ndh, 68.0);
    float3 fillL = normalize(float3(-light.x * 0.38 - xy.x * 0.55, -0.65 - xy.y * 0.43, 0.90));
    float3 fillH = normalize(fillL + float3(0.0, 0.0, 1.0));
    float fill = 0.27 * pow(max(0.0, dot(normal, fillH)), 14.0);
    float ambient = 0.045 + 0.060 * max(normal.z, 0.0);
    float shade = 0.70 + 0.30 * sin((xy.x - xy.y * 0.32) * 2.4 + 0.52);
    float occlusion = 1.0 - 0.53 * smoothstep(0.0, 0.095, 0.65 - h);
    float grain = 0.985 + 0.015 * sin(p.y * 2.8 + p.x * 0.09);
    float intensity = (ambient + (broad + gloss) * ndl + fill) * shade * occlusion
        * grain * (0.02 + 0.98 * reveal);
    float3 linear = intensity * mix(float3(1.0, 0.67, 0.24), float3(1.0, 0.82, 0.46), smoothstep(0.8, 2.7, gloss));
    float3 color = pow(max(1.0 - exp(-linear * 0.92), 0.0), float3(1.0 / 2.2));
    return half4(color * alpha, alpha);
}
"""
