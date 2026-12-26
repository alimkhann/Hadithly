package com.hadithly.app.features.onboarding

import android.app.ActivityManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas as NativeCanvas
import android.graphics.Color as NativeColor
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.graphics.Typeface
import android.view.HapticFeedbackConstants
import android.view.accessibility.AccessibilityManager
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LaunchWordmark
import com.hadithly.app.core.theme.rememberMotionAllowed
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tan
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Owner-preview welcome scene. Seven real cover textures are projected onto depth-sorted
 * cuboids. A single directional reveal lights their opaque surfaces, rather than fading
 * the books in. There are no external assets, network requests or render-library dependencies.
 */
@Composable
internal fun PreviewCinematicWelcome(
    settled: Boolean,
    onSettled: () -> Unit,
    modifier: Modifier = Modifier,
    landingProgress: () -> Float = { 1.95f },
    shelfRouteModifier: Modifier = Modifier,
    heroRouteModifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val view = LocalView.current
    val complete by rememberUpdatedState(onSettled)
    val motion = rememberMotionAllowed()
    val constrainedDevice = remember(context) {
        context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true ||
            context.getSystemService(AccessibilityManager::class.java)?.isTouchExplorationEnabled ==
            true
    }
    var passed by remember { mutableStateOf(false) }
    var flying by remember { mutableStateOf(false) }
    val elapsed = remember { mutableFloatStateOf(0f) }
    val flight = remember { mutableFloatStateOf(-1f) }
    val flightStart = remember { mutableFloatStateOf(0f) }
    val arrival = remember { mutableFloatStateOf(0f) }
    val textures by produceState<List<Bitmap>>(emptyList(), settled, constrainedDevice) {
        if (!settled && !constrainedDevice) {
            value = withContext(Dispatchers.IO) {
                // Use the opaque front jackets inside the exact iOS USDZs, not
                // the transparent 2-D render (which already contains a spine and ribbon).
                listOf(
                    "bukhari",
                    "muslim",
                    "sunan_nasai",
                    "abu_dawood",
                    "tirmidhi",
                    "ibn_majah",
                    "mishkat"
                ).mapNotNull { name ->
                    runCatching {
                        context.assets.open("preview_books/$name.png").use {
                            BitmapFactory.decodeStream(it)
                        }
                    }.getOrNull()
                }
            }
        }
    }
    val renderer = remember(textures) { textures.takeIf { it.size == 7 }?.let(::BookFieldRenderer) }
    val ready = renderer != null
    val rendererReady by rememberUpdatedState(ready)
    val exploreReady by remember { derivedStateOf { elapsed.floatValue >= REVEAL_END } }
    LaunchedEffect(settled, motion, constrainedDevice, ready) {
        if (settled) {
            passed = true
            return@LaunchedEffect
        }
        if (!motion || constrainedDevice) {
            passed = true
            complete()
            return@LaunchedEffect
        }
        if (!ready || passed) return@LaunchedEffect
        val start = withFrameNanos { it }
        while (!passed) {
            withFrameNanos { now ->
                elapsed.floatValue = ((now - start) / 1_000_000_000.0).toFloat()
            }
        }
    }
    LaunchedEffect(flying, motion) {
        if (!flying || passed) return@LaunchedEffect
        if (!motion) {
            passed = true
            complete()
            return@LaunchedEffect
        }
        val start = withFrameNanos { it }
        flightStart.floatValue = elapsed.floatValue
        flight.floatValue = 0f
        while (flight.floatValue < CAMERA_ARRIVAL) {
            withFrameNanos { now ->
                flight.floatValue =
                    ((now - start) / 1_000_000_000.0).toFloat().coerceIn(0f, CAMERA_ARRIVAL)
            }
        }
        passed = true
        val settleStart = withFrameNanos { it }
        while (arrival.floatValue < 1f) {
            withFrameNanos { now ->
                arrival.floatValue =
                    ((now - settleStart) / 440_000_000.0).toFloat().coerceIn(0f, 1f)
            }
        }
        complete()
    }
    // Decoding failed: reveal the usable welcome instead of stranding it.
    LaunchedEffect(settled, constrainedDevice, motion) {
        if (!settled && !constrainedDevice && motion) {
            kotlinx.coroutines.delay(3000)
            if (!rendererReady && !passed) {
                passed = true
                complete()
            }
        }
    }

    BoxWithConstraints(modifier.fillMaxSize()) {
        if (!settled) {
            // Keep the same final camera frame behind the settling carousel;
            // the hero cannot blink out between the Canvas and native shelf.
            Canvas(
                Modifier.fillMaxSize().background(Color.Black).graphicsLayer {
                    alpha = if (passed) 1f - smoothStep(arrival.floatValue) else 1f
                }
            ) {
                renderer?.let { field ->
                    drawIntoCanvas { canvas ->
                        field.draw(
                            canvas.nativeCanvas,
                            size.width,
                            size.height,
                            elapsed.floatValue,
                            flight.floatValue,
                            flightStart.floatValue
                        )
                    }
                }
            }
        }
        if (settled || passed) {
            WelcomeShelf(
                Modifier.align(Alignment.Center)
                    .offset(y = maxHeight * -.0685f)
                    .then(shelfRouteModifier)
                    .fillMaxWidth()
                    .height((maxHeight * .53f).coerceIn(150.dp, 376.dp))
                    .graphicsLayer {
                        alpha = if (settled) 1f else smoothStep(arrival.floatValue)
                    },
                clearEdges = true,
                sideReveal = { if (settled) 1f else smoothStep(arrival.floatValue) }
            )
            if (settled) {
                IntroHeading(
                    PreviewOnboardingCopy.get(
                        "la2.welcome",
                        LocalConfiguration.current.locales[0]?.toLanguageTag() ?: "en"
                    ),
                    Modifier.align(Alignment.BottomStart).fillMaxWidth()
                        .padding(start = 24.dp, end = 24.dp, bottom = maxHeight * .19f)
                        .then(heroRouteModifier).graphicsLayer {
                            val p = arrivalBeat(landingProgress(), .36f, .70f)
                            alpha = p
                            translationY = if (motion) (1f - p) * 12.dp.toPx() else 0f
                            if (motion && android.os.Build.VERSION.SDK_INT >= 31 && p < .95f) {
                                val blur = (1f - p) * 9.dp.toPx()
                                renderEffect = BlurEffect(blur, blur, TileMode.Decal)
                            } else {
                                renderEffect = null
                            }
                        },
                    welcome = true
                )
            }
        } else {
            LaunchWordmark({ elapsed.floatValue }, modifier = Modifier.fillMaxSize())
            val canExplore = ready && exploreReady && !flying
            if (canExplore) {
                Box(
                    Modifier.fillMaxSize().clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        role = Role.Button
                    ) {
                        if (!flying) {
                            view.performAppHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                            flying = true
                        }
                    }.testTag("onboarding.tapToExplore"),
                    contentAlignment = Alignment.BottomCenter
                ) {
                    Text(
                        PreviewOnboardingCopy.get(
                            "Tap to explore",
                            LocalConfiguration.current.locales[0]?.toLanguageTag() ?: "en"
                        ),
                        style = ChromeType.body,
                        color = Color.White.copy(alpha = .66f),
                        modifier = Modifier.padding(bottom = 42.dp)
                            .graphicsLayer {
                                val progress = smoothStep((elapsed.floatValue - REVEAL_END) / .65f)
                                alpha = progress
                                translationY = (1f - progress) * 12.dp.toPx()
                                if (android.os.Build.VERSION.SDK_INT >= 31 && progress < .96f) {
                                    val blur = (1f - progress) * 11.dp.toPx()
                                    renderEffect = BlurEffect(blur, blur, TileMode.Decal)
                                } else {
                                    renderEffect = null
                                }
                                compositingStrategy = CompositingStrategy.Offscreen
                            }
                            .drawWithContent {
                                drawContent()
                                val x =
                                    -.65f +
                                        2.30f * ((elapsed.floatValue - REVEAL_END) % 2.8f / 2.8f)
                                drawRect(
                                    Brush.horizontalGradient(
                                        listOf(
                                            Color.Transparent,
                                            Color.White.copy(alpha = .93f),
                                            Color.Transparent
                                        ),
                                        startX = (x - .24f) * size.width,
                                        endX = (x + .24f) * size.width
                                    ),
                                    blendMode = BlendMode.SrcAtop
                                )
                            }
                    )
                }
            }
        }
    }
}

// Exact current iOS WelcomeCinematicTiming and camera plan. The local
// wordmark occupies 2.42 s before the sunny falling scene begins.
private const val WORDMARK_END = 2.42f
private const val LIGHT_RISE = 8.5f / 1.5f
private const val REVEAL_END = WORDMARK_END + LIGHT_RISE
private const val CAMERA_ARRIVAL = 2.18f
private fun smoothStep(value: Float): Float {
    val x = value.coerceIn(0f, 1f)
    return x * x * (3f - 2f * x)
}

private fun smoother(value: Float): Float {
    val x = value.coerceIn(0f, 1f)
    return x * x * x * (x * (x * 6f - 15f) + 10f)
}
private data class V3(val x: Float, val y: Float, val z: Float) {
    operator fun plus(b: V3) = V3(x + b.x, y + b.y, z + b.z)
    operator fun minus(b: V3) = V3(x - b.x, y - b.y, z - b.z)
    operator fun times(f: Float) = V3(x * f, y * f, z * f)
    fun dot(b: V3) = x * b.x + y * b.y + z * b.z
    fun unit(): V3 = this * (1f / sqrt(dot(this)).coerceAtLeast(.001f))
}
private data class FallLane(
    val book: Int,
    val x: Float,
    val z: Float,
    val phase: Float,
    val yaw: Float,
    val spin: Float,
    val coverage: Float
)
private enum class Material { Jacket, Cloth, Paper, Spine, Ribbon }
private enum class BookPart { Back, Pages, Front, Binding, Bookmark }
private data class MeshFace(
    val corners: List<V3>,
    val normal: V3,
    val material: Material,
    val part: BookPart,
    val pageGrainAcrossU: Boolean
)
private data class VisibleFace(
    val bookDepth: Float,
    val layer: Int,
    val surfaceDepth: Float,
    val corners: FloatArray,
    val shade: Float,
    val shine: Float,
    val material: Material,
    val book: Int,
    val pageGrainAcrossU: Boolean
)

/**
 * iOS geometry/projection port. Dimensions are normalized from the project's USDZ models
 * by the same 1/3 factor as ShelfBookModels: .667 × 1 × .168 boards;
 * .639 × .976 × .128 inset warm paper; a separate .170 × 1 cloth spine.
 * Android's Canvas rasterizer uses the existing jacket artwork and a spatially lit,
 * depth-tested-by-painter layered solid instead of RealityKit's PBR pipeline.
 */
private class BookFieldRenderer(private val covers: List<Bitmap>) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val path = Path()
    private val matrix = Matrix()
    private val tau = 6.2831855f
    private val tangent = tan(37f * kotlin.math.PI.toFloat() / 360f)
    private val startZ = 7.2f
    private val endZ = -4.35f
    private val rowZ = -9.35f
    private val cameraY = .06f
    private val frontColor = NativeColor.WHITE
    private val paperColor = NativeColor.rgb(184, 171, 150)
    private val cloth = intArrayOf(
        0x29292a,
        0xb9b9b6,
        0x1b3059,
        0x611821,
        0x1b3a29,
        0x492a39,
        0x533425
    )
        .map { it or 0xff000000.toInt() }

    // sRGB conversion of the actual USDZ untextured cloth base colors.
    private val boards = listOf(
        V3(.004559755f, .004559755f, .0065849572f),
        V3(.3940831f, .37867627f, .36859092f),
        V3(.0029323183f, .022012996f, .09387587f),
        V3(.06575388f, .0025858255f, .004116177f),
        V3(.0016869153f, .016988052f, .0060405936f),
        V3(.037028514f, .016988052f, .04298701f),
        V3(.06381487f, .020951131f, .007155037f)
    ).map { c ->
        fun srgb(x: Float) = (
            (
                if (x <=
                    .0031308f
                ) {
                    12.92f * x
                } else {
                    1.055f * x.pow(1f / 2.4f) - .055f
                }
                ) * 255f
            ).toInt().coerceIn(0, 255)
        NativeColor.rgb(srgb(c.x), srgb(c.y), srgb(c.z))
    }
    private val clothTextures = boards.map(::wovenCover)
    private val paperTextureAcrossU = paperEdges(acrossU = true)
    private val paperTextureAcrossV = paperEdges(acrossU = false)
    private val names =
        listOf(
            "Sahih al-Bukhari",
            "Sahih Muslim",
            "Sunan an-Nasa'i",
            "Sunan Abi Dawud",
            "Jami' at-Tirmidhi",
            "Sunan Ibn Majah",
            "Mishkat al-Masabih"
        )
    private val spines = names.mapIndexed { index, title -> makeSpine(index, title) }

    // The exact iOS order, lanes, spin directions, phases, projected-size strata.
    private val lanes = listOf(
        FallLane(5, -.86f, 1.15f, .78f, 1.38f, 1f, .27f),
        FallLane(4, .76f, -.55f, .45f, 2.66f, -1f, .22f),
        FallLane(1, -.58f, .35f, .43f, -2.93f, 1f, .23f),
        FallLane(0, .57f, 2f, .20f, -2f, 1f, .34f),
        FallLane(2, .83f, -2.25f, .70f, 5.13f, -1f, .17f),
        FallLane(3, -.73f, -1.15f, .09f, .49f, -1f, .18f),
        FallLane(6, 1.04f, -2.95f, .95f, .61f, 1f, .14f)
    )
    private val mesh = buildList {
        // Warm paper held slightly inside the covers. Separate front/back board,
        // full-height binding strip, and the woven bookmark below the end.
        addAll(box(-.326f, .313f, -.488f, .488f, -.064f, .064f, Material.Paper, BookPart.Pages))
        addAll(
            box(
                -.333f,
                .333f,
                -.5f,
                .5f,
                .062f,
                .084f,
                Material.Cloth,
                BookPart.Front,
                front = Material.Jacket
            )
        )
        addAll(box(-.333f, .333f, -.5f, .5f, -.084f, -.062f, Material.Cloth, BookPart.Back))
        addAll(
            box(
                -.342f,
                -.313f,
                -.5f,
                .5f,
                -.085f,
                .085f,
                Material.Cloth,
                BookPart.Binding,
                left = Material.Spine
            )
        )
        addAll(
            box(-.286f, -.254f, -.555f, -.485f, -.005f, .004f, Material.Ribbon, BookPart.Bookmark)
        )
    }

    private fun makeSpine(i: Int, title: String): Bitmap {
        val bitmap = Bitmap.createBitmap(144, 848, Bitmap.Config.ARGB_8888)
        val c = NativeCanvas(bitmap)
        c.drawColor(cloth[i])
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        p.shader = LinearGradient(
            0f,
            0f,
            144f,
            0f,
            intArrayOf(0x2e000000, 0, 0, 0x2e000000),
            floatArrayOf(0f, .14f, .86f, 1f),
            Shader.TileMode.CLAMP
        )
        c.drawRect(0f, 0f, 144f, 848f, p)
        p.shader = null
        for (col in 0 until 144) {
            p.color =
                if (i ==
                    1
                ) {
                    NativeColor.argb((col * 17 % 11) * 3 / 4, 0, 0, 0)
                } else {
                    NativeColor.argb((col * 17 % 11) * 3 / 4, 255, 255, 255)
                }
            c.drawRect(col.toFloat(), 0f, col + 1f, 848f, p)
        }
        c.save()
        c.translate(72f, 424f)
        c.rotate(90f)
        p.color = if (i == 1) NativeColor.BLACK else NativeColor.WHITE
        p.typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        p.textSize = 52f
        p.textSize *= minOf(1f, 652f / p.measureText(title).coerceAtLeast(1f))
        p.textAlign = Paint.Align.CENTER
        c.drawText(title, 0f, -(p.ascent() + p.descent()) / 2, p)
        c.restore()
        return bitmap
    }

    private fun box(
        x0: Float,
        x1: Float,
        y0: Float,
        y1: Float,
        z0: Float,
        z1: Float,
        base: Material,
        part: BookPart,
        front: Material = base,
        left: Material = base
    ): List<MeshFace> {
        val v = listOf(
            V3(x0, y1, z1),
            V3(x1, y1, z1),
            V3(x1, y0, z1),
            V3(x0, y0, z1),
            V3(x0, y1, z0),
            V3(x1, y1, z0),
            V3(x1, y0, z0),
            V3(x0, y0, z0)
        )
        fun face(
            a: Int,
            b: Int,
            c: Int,
            d: Int,
            n: V3,
            m: Material,
            grainAcrossU: Boolean = false
        ) = MeshFace(listOf(v[a], v[b], v[c], v[d]), n, m, part, grainAcrossU)
        return listOf(
            face(0, 1, 2, 3, V3(0f, 0f, 1f), front),
            face(5, 4, 7, 6, V3(0f, 0f, -1f), base),
            face(4, 0, 3, 7, V3(-1f, 0f, 0f), left, true),
            face(1, 5, 6, 2, V3(1f, 0f, 0f), base, true),
            face(4, 5, 1, 0, V3(0f, 1f, 0f), base),
            face(3, 2, 6, 7, V3(0f, -1f, 0f), base)
        )
    }

    fun draw(
        canvas: NativeCanvas,
        width: Float,
        height: Float,
        seconds: Float,
        flightTime: Float,
        flightStart: Float
    ) {
        val lightElapsed = (seconds - WORDMARK_END).coerceAtLeast(0f)
        val lighting = (lightElapsed / LIGHT_RISE).coerceIn(0f, 1f).pow(2)
        val flying = flightTime >= 0f
        val travel = if (flying) smoother(flightTime / CAMERA_ARRIVAL) else 0f
        val cameraZ = startZ + (endZ - startZ) * travel
        val eye = V3(0f, cameraY, cameraZ)
        val focal = height / (2f * tangent)
        val aspect = width / height
        val visible = ArrayList<VisibleFace>(80)
        for ((i, lane) in lanes.withIndex()) {
            val clock = if (flying) (flightStart - WORDMARK_END).coerceAtLeast(0f) else lightElapsed
            val initial = (clock / 7.9f + lane.phase) % 1f
            val phase = initial + if (flying) flightTime / 7.9f else 0f
            val spin = lane.yaw + phase * tau * lane.spin
            val halfHeight = (startZ - lane.z) * tangent
            val halfWidth = halfHeight * aspect
            val scale = 2f * halfHeight * lane.coverage
            val y = halfHeight * (1.51f - phase * 3.02f)
            val depth = cameraZ - lane.z
            if (phase >= 1f || depth < .04f) continue
            val pass = if (flying) smoother((2.25f - depth) / 2.5f) else 0f
            val side = if (lane.x >= 0f) 1f else -1f
            val x = halfWidth * (
                lane.x + .085f * sin(
                    phase * tau + .7f * side
                )
                ) + .62f * side * pass
            addBook(
                visible, lane.book, V3(x, y, lane.z), scale,
                yaw = spin,
                pitch = .12f + .26f * sin(
                    spin + i
                ),
                roll = .16f * cos(spin * .5f + i) - .11f * side,
                eye = eye,
                focal = focal,
                width = width,
                height = height,
                lighting = lighting,
                arrival = 0f
            )
        }

        // Near the end of the camera flight, the independently lit Bukhari
        // occupies its destination at the same depth as iOS's hero. The native
        // settled shelf replaces it after camera travel, retaining real touch.
        if (flying) {
            val enter = smoothStep((flightTime - 1.32f) / .86f)
            if (enter > .001f) {
                val rowDistance = endZ - rowZ
                val unit = 2f * rowDistance * tangent / height
                // Solve perspective at the actual front board, not at the book center.
                val coverWidth = width * .425f
                val boardWidth = .666f
                val scale = coverWidth * rowDistance / (focal * boardWidth + coverWidth * .084f)
                val faceDistance = rowDistance - .084f * scale
                val rowY =
                    cameraY + height * .076f * faceDistance / focal - 16f * unit * (1f - enter)
                // Face the eye at the end of the flight, as the native carousel
                // cover does. A parallel board above the optical axis otherwise
                // exposes its bottom paper as an artificial white line.
                val frontalPitch = atan2(rowY - eye.y, eye.z - rowZ)
                addBook(
                    visible, 0,
                    V3(
                        0f,
                        rowY,
                        rowZ
                    ),
                    scale, 0f, frontalPitch, 0f, eye, focal, width, height, lighting, enter
                )
            }
        }
        // Plane-average depth alone is incorrect for the inset page block: it
        // can paint the far page face over part of the near jacket. Draw complete
        // books far to near, then their far board, core, near board, binding.
        visible.sortWith(
            compareByDescending<VisibleFace> { it.bookDepth }
                .thenBy { it.layer }.thenByDescending { it.surfaceDepth }
        )
        for (face in visible) drawFace(canvas, face)
    }

    private fun addBook(
        visible: MutableList<VisibleFace>,
        book: Int,
        center: V3,
        scale: Float,
        yaw: Float,
        pitch: Float,
        roll: Float,
        eye: V3,
        focal: Float,
        width: Float,
        height: Float,
        lighting: Float,
        arrival: Float
    ) {
        val sx = sin(pitch)
        val cx = cos(pitch)
        val sy = sin(yaw)
        val cy = cos(yaw)
        val sz = sin(roll)
        val cz = cos(roll)

        // RealityKit orientation = yaw * pitch * roll.
        fun rotate(v: V3): V3 {
            val a = V3(cz * v.x - sz * v.y, sz * v.x + cz * v.y, v.z)
            val b = V3(a.x, cx * a.y - sx * a.z, sx * a.y + cx * a.z)
            return V3(cy * b.x + sy * b.z, b.y, -sy * b.x + cy * b.z)
        }
        val bookDepth = eye.z - center.z
        val frontVisible = rotate(V3(0f, 0f, 1f)).dot(eye - center) > 0f
        // The camera crosses each book only after lateral clearance. Reject
        // an entire near-plane crossing solid rather than popping separate faces.
        // That avoids giant inverted texture quads when a corner passes the eye.
        val nearReach = scale * .62f
        if (bookDepth <= nearReach + .035f) {
            val maxVisibleX = bookDepth.coerceAtLeast(0f) * tangent * width / height
            if (kotlin.math.abs(center.x) - nearReach > maxVisibleX) return
        }
        fun layer(part: BookPart, material: Material) = when (part) {
            BookPart.Bookmark -> 0
            BookPart.Front -> if (frontVisible) 3 else 1
            BookPart.Back -> if (frontVisible) 1 else 3
            BookPart.Pages -> 2
            BookPart.Binding -> if (material == Material.Spine) 4 else 2
        }
        for (face in mesh) {
            val normal = rotate(face.normal)
            val localCenter =
                (face.corners[0] + face.corners[1] + face.corners[2] + face.corners[3]) * .25f
            val faceCenter = rotate(localCenter * scale) + center
            val toEye = eye - faceCenter
            if (normal.dot(toEye) <= 0f) continue
            val world = face.corners.map { rotate(it * scale) + center }
            if (world.any { eye.z - it.z <= .035f }) continue
            val q = FloatArray(8)
            world.forEachIndexed { j, p ->
                val d = eye.z - p.z
                q[j * 2] = width * .5f + focal * p.x / d
                q[j * 2 + 1] = height * .5f - focal * (p.y - eye.y) / d
            }
            val minX = minOf(q[0], q[2], q[4], q[6])
            val maxX = maxOf(q[0], q[2], q[4], q[6])
            val minY = minOf(q[1], q[3], q[5], q[7])
            val maxY = maxOf(q[1], q[3], q[5], q[7])
            if (maxX < 0f || minX > width || maxY < 0f || minY > height) continue
            val (shade, shine) = light(
                faceCenter,
                normal,
                toEye.unit(),
                lighting,
                arrival,
                face.material
            )
            visible.add(
                VisibleFace(
                    bookDepth,
                    layer(
                        face.part,
                        face.material
                    ),
                    toEye.z, q, shade, shine, face.material, book, face.pageGrainAcrossU
                )
            )
        }
    }

    private fun light(
        center: V3,
        normal: V3,
        view: V3,
        t: Float,
        arrival: Float,
        material: Material
    ): Pair<Float, Float> {
        val sweep = smoothStep(t)
        val azimuth = -.42f + 1.28f * sweep
        val key = V3(6.8f * cos(azimuth), 1.2f + 1.2f * sweep, 6.8f * sin(azimuth) + .3f).unit()
        val fill = V3(-2.8f, .9f, 5f).unit()
        val rim = V3(-4f, 2.4f, -2.7f).unit()
        val sunGain = smoothStep((t - .08f) / .84f)
        val fillGain = smoothStep((t - .32f) / .68f)
        val along = smoothStep((t - .04f) / .78f)
        val spread = smoothStep((t - .13f) / .56f)
        val scanGain = smoothStep(t / .20f) * (1f - smoothStep((t - .58f) / .42f))
        val emitter = V3(3f, 4f, 5.4f)
        val target = V3(1.45f - 2.25f * along, 2.55f - 4.05f * along, 1.1f - 1.7f * along)
        val spot = (emitter - center).unit()
        val angleCos = spot.dot((emitter - target).unit())
        val inner = cos((7f + 29f * spread) * kotlin.math.PI.toFloat() / 180f)
        val outer = cos((16f + 38f * spread) * kotlin.math.PI.toFloat() / 180f)
        val scan = smoothStep((angleCos - outer) / (inner - outer).coerceAtLeast(.01f)) * scanGain
        fun lambert(direction: V3) = normal.dot(direction).coerceAtLeast(0f)
        val diffuse =
            .88f * sunGain * lambert(
                key
            ) + .25f * fillGain * lambert(fill) + .42f * sunGain * lambert(rim) +
                .78f * scan * lambert(spot)
        val ambient = .12f * fillGain
        // The destination spotlight lights independently, so the printed face
        // remains black until it approaches and stays saturated under sunlight.
        val lit = if (arrival >
            0f
        ) {
            arrival * (.28f + .72f * lambert(V3(.38f, .45f, 1f).unit()))
        } else {
            ambient + diffuse
        }
        val shade = lit.coerceIn(0f, 1f).pow(.58f)
        val gloss = when (material) {
            Material.Jacket -> .21f
            Material.Spine, Material.Cloth -> .095f
            else -> .018f
        }
        val spec = normal.dot((key + view).unit()).coerceAtLeast(0f).pow(
            if (material ==
                Material.Jacket
            ) {
                11f
            } else {
                8f
            }
        )
        val shine = (spec * gloss * (if (arrival > 0f) arrival else sunGain)).coerceIn(0f, .24f)
        return shade to shine
    }

    private fun wovenCover(base: Int): Bitmap {
        val width = 128
        val height = 192
        val pixels = IntArray(width * height)
        var seed = base
        for (y in 0 until height) {
            for (x in 0 until width) {
                seed = seed * 1664525 + 1013904223
                val noise = ((seed ushr 24) - 128) / 128f
                val weave = if ((x + y) % 4 < 2) 1f else -1f
                val delta = (weave * 1.7f + noise * 2.4f).toInt()
                fun channel(value: Int) = (value + delta).coerceIn(0, 255)
                pixels[y * width + x] =
                    NativeColor.rgb(
                        channel(NativeColor.red(base)),
                        channel(NativeColor.green(base)),
                        channel(NativeColor.blue(base))
                    )
            }
        }
        return Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
    }

    private fun paperEdges(acrossU: Boolean): Bitmap {
        // Real page stack lines run parallel to the cover along the fore-edge,
        // not as broad horizontal ribs. Generate fine, low contrast grain across depth.
        val width = 192
        val height = 192
        val pixels = IntArray(width * height)
        for (y in 0 until height) {
            for (x in 0 until width) {
                val across = if (acrossU) x else y
                val along = if (acrossU) y else x
                val seam = if (across % 3 == 0) {
                    -3
                } else if (across % 7 == 0) {
                    -1
                } else {
                    1
                }
                val texture = ((along * 19 + across * 11) % 5) - 2
                val delta = seam + texture
                pixels[y * width + x] = NativeColor.rgb(
                    (NativeColor.red(paperColor) + delta).coerceIn(0, 255),
                    (NativeColor.green(paperColor) + delta).coerceIn(0, 255),
                    (NativeColor.blue(paperColor) + delta).coerceIn(0, 255)
                )
            }
        }
        return Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
    }

    private fun drawFace(canvas: NativeCanvas, face: VisibleFace) {
        val q = face.corners
        path.reset()
        path.moveTo(q[0], q[1])
        for (i in 1..3)path.lineTo(q[i * 2], q[i * 2 + 1])
        path.close()
        paint.shader = null
        when (face.material) {
            Material.Jacket, Material.Spine, Material.Cloth, Material.Paper -> {
                val image = when (face.material) {
                    Material.Jacket -> covers[face.book]
                    Material.Spine -> spines[face.book]
                    Material.Cloth -> clothTextures[face.book]
                    else -> if (face.pageGrainAcrossU) paperTextureAcrossU else paperTextureAcrossV
                }
                val src =
                    floatArrayOf(
                        0f,
                        0f,
                        image.width.toFloat(),
                        0f,
                        image.width.toFloat(),
                        image.height.toFloat(),
                        0f,
                        image.height.toFloat()
                    )
                matrix.reset()
                if (matrix.setPolyToPoly(src, 0, q, 0, 4)) {
                    paint.color = when (face.material) {
                        Material.Paper -> paperColor
                        Material.Spine -> cloth[face.book]
                        else -> boards[face.book]
                    }
                    paint.alpha = 255
                    canvas.drawPath(path, paint)
                    val clip = canvas.save()
                    canvas.clipPath(path)
                    paint.color = frontColor
                    canvas.drawBitmap(image, matrix, paint)
                    canvas.restoreToCount(clip)
                }
            }
            else -> {
                paint.color = cloth[face.book]
                canvas.drawPath(path, paint)
            }
        }
        // Opaque surfaces from absolute black to lit. Paper never receives
        // the varnish highlight; covers get a directional satin reflection.
        paint.color = NativeColor.argb(((1f - face.shade) * 255).toInt(), 0, 0, 0)
        canvas.drawPath(path, paint)
        if (face.shine > .003f) {
            val gain = (face.shine * 255f).toInt()
            paint.shader = LinearGradient(
                q[2],
                q[3],
                q[6],
                q[7],
                intArrayOf(
                    NativeColor.argb(gain, 255, 248, 237),
                    NativeColor.argb(gain / 4, 255, 248, 237),
                    0
                ),
                floatArrayOf(0f, .44f, 1f),
                Shader.TileMode.CLAMP
            )
            paint.alpha = 255
            canvas.drawPath(path, paint)
            paint.shader = null
        }
    }
}
