package com.hadithly.app.core.theme

import android.app.ActivityManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.PowerManager
import android.provider.Settings
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.requiredHeight
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.requireLayoutCoordinates
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.hadithly.app.R
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal enum class WadiScene(val title: String, val photo: Int) {
    WADI_RUM("Wadi Rum", R.drawable.wadi_rum),
    ERG_CHEBBI("Erg Chebbi", R.drawable.wadi_erg_chebbi),
    AL_AHSA("Al-Ahsa", R.drawable.wadi_al_ahsa),
    PETRA("Petra", R.drawable.wadi_petra),
    SINAI("Sinai", R.drawable.wadi_sinai),
    MUSANDAM("Musandam", R.drawable.wadi_musandam)
}

internal data class Scenery(
    val scene: WadiScene = WadiScene.WADI_RUM,
    val visible: Boolean = true,
    val dim: Float = 0f
)
internal const val DEFAULT_READER_DIM = .35f

/** Reader inherits the app image and visibility, but always owns its dimming. */
internal fun readerScenery(
    app: Scenery,
    reader: Scenery,
    separate: Boolean,
    preset: WadiScene? = null
): Scenery =
    if (separate) reader.copy(scene = preset ?: reader.scene) else app.copy(dim = reader.dim)

internal val LocalReaderGlass = staticCompositionLocalOf { false }
internal val LocalWadiFixtures = staticCompositionLocalOf { false }
internal val LocalWadiScene = staticCompositionLocalOf { WadiScene.WADI_RUM }
internal val LocalWadiSelect = staticCompositionLocalOf<(WadiScene) -> Unit> { {} }
internal val LocalAppScenery = staticCompositionLocalOf { Scenery() }
internal val LocalReaderScenery = staticCompositionLocalOf { Scenery(dim = DEFAULT_READER_DIM) }
internal val LocalEditScenery = staticCompositionLocalOf<(Boolean, Scenery) -> Unit> { { _, _ -> } }

private class LightField(val photo: ImageBitmap, val frost: ImageBitmap, allowRefraction: Boolean) {
    val refraction = if (allowRefraction && android.os.Build.VERSION.SDK_INT >= 33) {
        runCatching { GlassLens(photo, frost) }.getOrNull()
    } else {
        null
    }
}

@androidx.annotation.RequiresApi(33)
private class GlassLens(photo: ImageBitmap, frost: ImageBitmap) {
    private val shader = android.graphics.RuntimeShader(
        """
        uniform shader original;
        uniform shader frosted;
        uniform float4 geometry;
        uniform float4 mapping;
        half4 main(float2 p) {
            float2 axis = p - geometry.xy;
            float radius = geometry.z;
            float2 q = abs(axis) - geometry.xy + radius;
            float2 corner = max(q, float2(0.0));
            float distance = max(0.0, radius - length(corner) - min(max(q.x,q.y),0.0));
            float edge = 1.0 - smoothstep(0.0, geometry.w, distance);
            float2 normal = sign(axis) * corner / max(length(corner),0.001);
            float2 bent = (p + mapping.xy - normal * (edge * edge * geometry.w * 1.25)) * mapping.z;
            half4 haze = frosted.eval(bent * mapping.w);
            half4 sharp = original.eval(bent);
            float light = max(0.0, dot(normal,float2(-0.40,-0.92)));
            half3 col = mix(haze.rgb, sharp.rgb, half(0.7 * edge));
            half luma = dot(col, half3(0.213, 0.715, 0.072));
            col = mix(half3(luma), col, 0.52);
            col += half3(half(light * edge * edge * 0.10));
            return half4(col,1.0);
        }
        """.trimIndent()
    )
    private val brush = ShaderBrush(shader)
    private val ratio = frost.width.toFloat() / photo.width

    init {
        fun sample(image: ImageBitmap) = android.graphics.BitmapShader(
            image.asAndroidBitmap(),
            android.graphics.Shader.TileMode.CLAMP,
            android.graphics.Shader.TileMode.CLAMP
        ).apply { filterMode = android.graphics.BitmapShader.FILTER_MODE_LINEAR }
        shader.setInputShader("original", sample(photo))
        shader.setInputShader("frosted", sample(frost))
    }

    fun paint(
        scope: ContentDrawScope,
        x: Float,
        y: Float,
        scale: Float,
        capsule: Boolean,
        visibility: Float
    ) = with(scope) {
        val radius = if (capsule) {
            size.minDimension * .5f
        } else {
            minOf(
                size.minDimension * .5f,
                20.dp.toPx()
            )
        }
        shader.setFloatUniform(
            "geometry",
            size.width * .5f,
            size.height * .5f,
            radius,
            minOf(radius, 10.dp.toPx())
        )
        shader.setFloatUniform("mapping", x, y, 1f / (ratio * scale), ratio)
        drawRect(brush, alpha = visibility)
    }
}
private val LocalLightField = staticCompositionLocalOf<LightField?> { null }
internal val LocalScenery = staticCompositionLocalOf { Scenery() }

internal fun Context.readScenery(key: String): Scenery {
    val store = getSharedPreferences("scenery", Context.MODE_PRIVATE)
    return Scenery(
        WadiScene.entries.firstOrNull { it.name == store.getString("$key.photo", null) }
            ?: WadiScene.WADI_RUM,
        store.getBoolean("$key.visible", true),
        store.getFloat("$key.dim", if (key == "reader") DEFAULT_READER_DIM else 0f).coerceIn(0f, 1f)
    )
}

@Composable
internal fun WadiEnvironment(content: @Composable () -> Unit) {
    val context = LocalContext.current.applicationContext
    var app by remember(context) { mutableStateOf(context.readScenery("app")) }
    var reader by remember(context) { mutableStateOf(context.readScenery("reader")) }
    val edit = remember(context) {
        var widgetRefresh: kotlinx.coroutines.Job? = null
        val applyScenery: (Boolean, Scenery) -> Unit = { forReader, value ->
            val key = if (forReader) "reader" else "app"
            if (forReader) reader = value else app = value
            context.getSharedPreferences("scenery", Context.MODE_PRIVATE).edit()
                .putString("$key.photo", value.scene.name)
                .putBoolean("$key.visible", value.visible)
                .putFloat("$key.dim", value.dim).apply()
            if (!forReader) {
                (context as? com.hadithly.app.HadithlyApplication)?.let { application ->
                    widgetRefresh?.cancel()
                    widgetRefresh = application.appScope.launch {
                        kotlinx.coroutines.delay(240)
                        com.hadithly.app.features.widgets.refreshWidgetsForScenery(application)
                    }
                }
            }
        }
        applyScenery
    }
    val select = remember(edit) { { scene: WadiScene -> edit(false, app.copy(scene = scene)) } }
    CompositionLocalProvider(
        LocalWadiScene provides app.scene,
        LocalWadiSelect provides select,
        LocalAppScenery provides app,
        LocalReaderScenery provides reader,
        LocalEditScenery provides edit
    ) { ProvideScenery(app, content) }
}

@Composable
internal fun ProvideScenery(value: Scenery, content: @Composable () -> Unit) {
    if (LocalLightField.current != null && LocalScenery.current == value) {
        content()
        return
    }
    val context = LocalContext.current.applicationContext
    val highContrast = remember(context) {
        Settings.Secure.getInt(context.contentResolver, "high_text_contrast_enabled", 0) == 1
    }
    val lowRam = remember(context) {
        context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true
    }
    val powerSave =
        remember(context) {
            context.getSystemService(PowerManager::class.java)?.isPowerSaveMode ==
                true
        }
    val allowRefraction = !lowRam && !powerSave && LocalView.current.isHardwareAccelerated
    val photo = value.scene.photo.takeIf { !highContrast && value.visible }
    val field by produceState<LightField?>(null, photo, context, allowRefraction) {
        this.value = if (photo == null) {
            null
        } else {
            withContext(Dispatchers.Default) {
                val source = BitmapFactory.decodeResource(context.resources, photo)
                var small = source
                while (small.width > 40) {
                    small =
                        Bitmap.createScaledBitmap(small, small.width / 2, small.height / 2, true)
                }
                LightField(source.asImageBitmap(), small.asImageBitmap(), allowRefraction)
            }
        }
    }
    CompositionLocalProvider(
        LocalLightField provides field,
        LocalScenery provides value,
        content = content
    )
}

@Composable
internal fun ProvideFlatBackdrop(enabled: Boolean, content: @Composable () -> Unit) {
    val field = LocalLightField.current
    val scenery = LocalScenery.current
    CompositionLocalProvider(
        LocalLightField provides if (enabled) null else field,
        LocalScenery provides if (enabled) scenery.copy(visible = false, dim = 0f) else scenery,
        content = content
    )
}

/** Passive observer: never consumes scroll and never participates in layout. */
internal class ScenicParallax(private val density: Float, val enabled: Boolean) :
    NestedScrollConnection {
    private var travel by mutableStateOf(0f)
    val pixels: Float get() = if (enabled) travel * density else 0f
    override fun onPostScroll(
        consumed: Offset,
        available: Offset,
        source: NestedScrollSource
    ): Offset {
        if (enabled) travel = scenicParallax(travel, consumed.y / density)
        return Offset.Zero
    }
}

@Composable
internal fun rememberScenicParallax(): ScenicParallax {
    val context = LocalContext.current
    val density = LocalDensity.current.density
    val lowRam =
        remember(context) {
            context.getSystemService(ActivityManager::class.java)?.isLowRamDevice ==
                true
        }
    val powerSave =
        remember(context) {
            context.getSystemService(PowerManager::class.java)?.isPowerSaveMode ==
                true
        }
    val motion = rememberMotionAllowed()
    val accelerated = LocalView.current.isHardwareAccelerated
    val enabled = motion && !lowRam && !powerSave && accelerated
    return remember(density, enabled) { ScenicParallax(density, enabled) }
}

@Composable
internal fun WadiBackdrop(
    modifier: Modifier = Modifier,
    profile: WadiBackdropProfile? = null,
    parallax: ScenicParallax? = null,
    readerScroll: State<Float>? = null
) {
    val field = LocalLightField.current
    val background = LocalHadithlyColors.current.background
    val dim = LocalScenery.current.dim
    val dark = background.luminance() < .5f
    val veil = remember(background, profile, dark, dim) {
        val stops =
            profile?.stops ?: listOf(0f to .60f, .44f to if (dark) .86f else .62f, 1f to .10f)
        Brush.verticalGradient(
            *stops.map { (at, visible) ->
                at to background.copy(alpha = 1f - visible * (1f - dim))
            }.toTypedArray()
        )
    }
    BoxWithConstraints(
        modifier.fillMaxSize().background(background)
            .then(if (profile == WadiBackdropProfile.Reader) Modifier.clipToBounds() else Modifier)
    ) {
        if (field != null && profile != WadiBackdropProfile.Flat) {
            val height = profile?.height(maxHeight.value)?.dp ?: maxHeight
            val readerOverscan = if (profile == WadiBackdropProfile.Reader) {
                readerScenicPose(0f, height.value).overscan.dp
            } else {
                0.dp
            }
            Box(
                Modifier.fillMaxWidth().height(height)
                    .then(
                        if (profile == WadiBackdropProfile.Reader && readerScroll != null) {
                            Modifier.graphicsLayer {
                                translationY =
                                    readerScenicPose(
                                        readerScroll.value,
                                        height.value
                                    ).headerTranslation.dp.toPx()
                            }
                        } else {
                            Modifier
                        }
                    )
                    .clip(androidx.compose.ui.graphics.RectangleShape)
            ) {
                Image(
                    field.photo,
                    null,
                    (
                        if (profile == WadiBackdropProfile.Reader) {
                            Modifier.fillMaxWidth().wrapContentHeight(
                                Alignment.Top,
                                unbounded = true
                            )
                                .requiredHeight(height + readerOverscan)
                        } else {
                            Modifier.matchParentSize()
                        }
                        ).graphicsLayer {
                        if (profile == WadiBackdropProfile.Reader && readerScroll != null) {
                            translationY =
                                readerScenicPose(
                                    readerScroll.value,
                                    height.value
                                ).translation.dp.toPx()
                        } else if (parallax?.enabled == true) {
                            val overscan = 36.dp.toPx() / size.height.coerceAtLeast(1f)
                            scaleX = 1f + overscan
                            scaleY = 1f + overscan
                            translationY = parallax.pixels
                        }
                    },
                    contentScale = ContentScale.Crop
                )
                Box(Modifier.matchParentSize().background(veil))
            }
        }
    }
}

/** One scenery layer stays mounted while root tabs change. Saved only fades it out. */
@Composable
internal fun RootScenicBackdrop(
    profile: WadiBackdropProfile,
    modifier: Modifier = Modifier,
    parallax: ScenicParallax? = null
) {
    val field = LocalLightField.current
    val background = LocalHadithlyColors.current.background
    val dim = LocalScenery.current.dim
    val motion = rememberMotionAllowed()
    val visible = profile != WadiBackdropProfile.Flat
    val opacity = remember { Animatable(if (visible) 1f else 0f) }
    LaunchedEffect(visible, motion) {
        val next = if (visible) 1f else 0f
        if (motion) {
            opacity.animateTo(next, tween(InterfaceMotion.STEP))
        } else {
            opacity.snapTo(next)
        }
    }
    Canvas(modifier.fillMaxSize().background(background)) {
        val alpha = if (motion) {
            opacity.value
        } else if (visible) {
            1f
        } else {
            0f
        }
        val photo = field?.photo ?: return@Canvas
        if (alpha <= 0f || size.width <= 0f || size.height <= 0f) return@Canvas
        val height = WadiBackdropProfile.Home.height(size.height.toDp().value).dp.toPx()
        val overscan = if (parallax?.enabled == true) 36.dp.toPx() else 0f
        val scale = max(size.width / photo.width, (height + overscan) / photo.height)
        val width = (photo.width * scale).roundToInt().coerceAtLeast(1)
        val photoHeight = (photo.height * scale).roundToInt().coerceAtLeast(1)
        // Crop the same source around its center. Geometry changes only in this draw pass;
        // the tabs, cards and scroll viewport do not remeasure or move.
        clipRect(bottom = height) {
            drawImage(
                image = photo,
                dstOffset = IntOffset(
                    ((size.width - width) * .5f).roundToInt(),
                    ((height - photoHeight) * .5f + (parallax?.pixels ?: 0f)).roundToInt()
                ),
                dstSize = IntSize(width, photoHeight),
                filterQuality = FilterQuality.Low,
                alpha = alpha
            )
            drawRect(
                Brush.verticalGradient(
                    *WadiBackdropProfile.Home.stops.map { (at, strength) ->
                        at to background.copy(alpha = 1f - strength * (1f - dim))
                    }.toTypedArray(),
                    startY = 0f,
                    endY = height
                ),
                size = Size(size.width, height)
            )
        }
    }
}

internal fun floatingGlassTintAlpha(dark: Boolean, strength: Float, dim: Float): Float = if (dark) {
    (.31f * strength + .18f * dim).coerceIn(.28f, .50f)
} else {
    (.66f * strength + .12f * dim).coerceIn(.56f, .84f)
}

internal fun floatingGlassHighlightAlpha(dark: Boolean, dim: Float): Float =
    (if (dark) .12f else .055f) * (1f - .65f * dim)

@Composable
internal fun Modifier.wadiGlass(
    shape: Shape = ChromeShapes.panel,
    strength: Float = 1f,
    translucentFallback: Boolean = false
): Modifier {
    val field = LocalLightField.current
    val viewport = LocalWindowInfo.current.containerSize
    val colors = LocalHadithlyColors.current
    val base = colors.background
    val dark = base.luminance() < .5f
    val dim = LocalScenery.current.dim
    val surface = colors.surface
    val highContrast = rememberStrongGlassContrast()
    val reader = LocalReaderGlass.current
    if (shape == ChromeShapes.panel && strength == 1f) {
        return dashboardCardSurface(colors, highContrast, shape)
    }
    val inner = clip(shape)
    if (highContrast) return inner.background(surface)
    if (field == null) {
        val alpha = if (translucentFallback) .92f else 1f
        return inner.background(surface.copy(alpha = alpha))
    }
    val tint = remember(surface, dark, strength, dim) {
        surface.copy(
            alpha = ((if (dark) .83f else .89f) * strength + dim * .10f).coerceIn(.76f, .96f)
        )
    }
    val rim = remember(colors.textPrimary) {
        Brush.linearGradient(
            listOf(
                colors.textPrimary.copy(alpha = .20f),
                colors.textPrimary.copy(alpha = .045f),
                colors.textPrimary.copy(alpha = .12f)
            )
        )
    }
    val sampleVisibility = .36f * (1f - dim)
    // Reader sheets already sit over their real canvas; do not sample the raw scenic artwork.
    val layer = if (reader || sampleVisibility <= 0f) {
        inner
    } else {
        inner.then(FrostElement(field, viewport, shape == ChromeShapes.pill, sampleVisibility))
    }
    return layer.drawWithCache {
        val floating = shape == ChromeShapes.pill &&
            size.minDimension <= 64.dp.toPx() && size.maxDimension <= 152.dp.toPx()
        val fill = if (floating) {
            surface.copy(
                alpha = floatingGlassTintAlpha(dark, strength, dim)
            )
        } else {
            tint
        }
        val highlight = if (floating) {
            val amount = floatingGlassHighlightAlpha(dark, dim)
            Brush.verticalGradient(
                0f to Color.White.copy(alpha = amount * 1.15f),
                .55f to Color.White.copy(alpha = amount),
                1f to Color.White.copy(alpha = amount * .85f)
            )
        } else {
            null
        }
        onDrawWithContent {
            drawRect(fill)
            if (highlight != null) drawRect(highlight)
            drawContent()
        }
    }.border(.65.dp, rim, shape)
}

private data class FrostElement(
    val field: LightField,
    val viewport: IntSize,
    val capsule: Boolean,
    val visibility: Float
) : ModifierNodeElement<FrostNode>() {
    override fun create() = FrostNode(field, viewport, capsule, visibility)
    override fun update(node: FrostNode) {
        node.field = field
        node.capsule = capsule
        node.viewport = viewport
        node.visibility = visibility
    }
}

private val scenicFrostFilter = ColorFilter.colorMatrix(
    ColorMatrix().apply {
        setToSaturation(.52f)
    }
)

private class FrostNode(
    var field: LightField,
    var viewport: IntSize,
    var capsule: Boolean,
    var visibility: Float
) : Modifier.Node(),
    DrawModifierNode {
    override fun ContentDrawScope.draw() {
        val texture = field.frost
        val position = requireLayoutCoordinates().positionInRoot()
        val scale = max(
            viewport.width.toFloat() / texture.width,
            viewport.height.toFloat() / texture.height
        )
        val width = (texture.width * scale).roundToInt()
        val height = (texture.height * scale).roundToInt()
        if (width > 0 && height > 0 && position.x.isFinite() && position.y.isFinite()) {
            val lens = field.refraction
            if (android.os.Build.VERSION.SDK_INT >= 33 && lens != null) {
                lens.paint(
                    this,
                    position.x - (viewport.width - width) * .5f,
                    position.y - (viewport.height - height) * .5f,
                    scale,
                    capsule,
                    visibility
                )
            } else {
                drawImage(
                    image = texture,
                    dstOffset = IntOffset(
                        (viewport.width - width) / 2 - position.x.roundToInt(),
                        (viewport.height - height) / 2 - position.y.roundToInt()
                    ),
                    dstSize = IntSize(width, height),
                    filterQuality = FilterQuality.Low,
                    alpha = visibility,
                    colorFilter = scenicFrostFilter
                )
            }
        }
        drawContent()
    }
}

private val miniatureCache = object : android.util.LruCache<Int, ImageBitmap>(22 * 1024 * 1024) {
    override fun sizeOf(key: Int, value: ImageBitmap) = value.width * value.height * 4
}

@Composable
internal fun SampledArtwork(resource: Int, modifier: Modifier, scale: ContentScale, sample: Int) {
    val context = LocalContext.current.applicationContext
    val key = resource * 31 + sample
    val current by produceState(miniatureCache.get(key), context, resource, sample) {
        value = miniatureCache.get(key) ?: withContext(Dispatchers.Default) {
            val options = BitmapFactory.Options().apply { inSampleSize = sample }
            val decoded = BitmapFactory.decodeResource(
                context.resources,
                resource,
                options
            ).asImageBitmap()
            miniatureCache.put(key, decoded)
            decoded
        }
    }
    Box(modifier) {
        current?.let { Image(it, null, Modifier.matchParentSize(), contentScale = scale) }
    }
}

@Composable
internal fun ScenerySample(scene: WadiScene, modifier: Modifier) =
    SampledArtwork(scene.photo, modifier, ContentScale.Crop, 2)

private val spineCloth = listOf(
    Color(0xFF222020),
    Color(0xFF8C8885),
    Color(0xFF162D57),
    Color(0xFF61181B),
    Color(0xFF29432E),
    Color(0xFF51243B),
    Color(0xFF624432)
)

internal fun volumeCloth(index: Int): Color = spineCloth.getOrNull(index) ?: Color(0xFF393431)
