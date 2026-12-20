package com.hadithly.app.core.theme

import android.app.ActivityManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.provider.Settings
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.requireLayoutCoordinates
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.hadithly.app.R
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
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
internal val LocalReaderGlass = staticCompositionLocalOf { false }
internal val LocalWadiFixtures = staticCompositionLocalOf { false }
internal val LocalWadiScene = staticCompositionLocalOf { WadiScene.WADI_RUM }
internal val LocalWadiSelect = staticCompositionLocalOf<(WadiScene) -> Unit> { {} }
internal val LocalAppScenery = staticCompositionLocalOf { Scenery() }
internal val LocalReaderScenery = staticCompositionLocalOf { Scenery() }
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
            col += half3(half(light * edge * edge * 0.25));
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

    fun paint(scope: ContentDrawScope, x: Float, y: Float, scale: Float, capsule: Boolean) =
        with(scope) {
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
            drawRect(brush, alpha = .85f)
        }
}
private val LocalLightField = staticCompositionLocalOf<LightField?> { null }
private val LocalScenery = staticCompositionLocalOf { Scenery() }

private fun Context.readScenery(key: String): Scenery {
    val store = getSharedPreferences("scenery", Context.MODE_PRIVATE)
    return Scenery(
        WadiScene.entries.firstOrNull { it.name == store.getString("$key.photo", null) }
            ?: WadiScene.WADI_RUM,
        store.getBoolean("$key.visible", true),
        store.getFloat("$key.dim", 0f).coerceIn(0f, 1f)
    )
}

@Composable
internal fun WadiEnvironment(content: @Composable () -> Unit) {
    val context = LocalContext.current.applicationContext
    var app by remember(context) { mutableStateOf(context.readScenery("app")) }
    var reader by remember(context) { mutableStateOf(context.readScenery("reader")) }
    val edit = remember(context) {
        { forReader: Boolean, value: Scenery ->
            val key = if (forReader) "reader" else "app"
            if (forReader) reader = value else app = value
            context.getSharedPreferences("scenery", Context.MODE_PRIVATE).edit()
                .putString("$key.photo", value.scene.name)
                .putBoolean("$key.visible", value.visible)
                .putFloat("$key.dim", value.dim).apply()
        }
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
    val allowRefraction = !lowRam && LocalView.current.isHardwareAccelerated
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

@Composable
internal fun WadiBackdrop(modifier: Modifier = Modifier, profile: WadiBackdropProfile? = null) {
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
    BoxWithConstraints(modifier.fillMaxSize().background(background)) {
        if (field != null && profile != WadiBackdropProfile.Flat) {
            val height = profile?.height(maxHeight.value)?.dp ?: maxHeight
            Box(Modifier.fillMaxWidth().height(height)) {
                Image(
                    field.photo,
                    null,
                    Modifier.matchParentSize(),
                    contentScale = ContentScale.Crop
                )
                Box(Modifier.matchParentSize().background(veil))
            }
        }
    }
}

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
    val sheen = remember(base, dark, strength, dim) {
        val alpha = ((if (dark) .56f else .73f) * strength + dim * .28f).coerceIn(.12f, .98f)
        Brush.verticalGradient(
            listOf(
                surface.copy(alpha = alpha * .92f),
                surface.copy(alpha = alpha),
                surface.copy(alpha = alpha * .96f)
            )
        )
    }
    val rim = remember(dark) {
        Brush.linearGradient(
            listOf(
                Color.White.copy(alpha = if (dark) .32f else .88f),
                Color.White.copy(alpha = if (dark) .06f else .25f),
                Color.White.copy(alpha = if (dark) .15f else .64f)
            )
        )
    }
    val inner = clip(shape)
    if (field == null) {
        val context = LocalContext.current
        val highContrast = remember(context) {
            Settings.Secure.getInt(context.contentResolver, "high_text_contrast_enabled", 0) == 1
        }
        val alpha = if (translucentFallback && !highContrast) .86f else 1f
        return inner.background(colors.surface.copy(alpha = alpha))
    }
    val baseLayer = if (LocalReaderGlass.current) {
        inner
    } else {
        inner.then(
            FrostElement(
                field,
                viewport,
                shape == ChromeShapes.pill
            )
        )
    }
    return baseLayer.background(sheen)
        .background(Color.White.copy(alpha = if (dark) .06f else .08f))
        .border(.65.dp, rim, shape)
}

private data class FrostElement(
    val field: LightField,
    val viewport: IntSize,
    val capsule: Boolean
) : ModifierNodeElement<FrostNode>() {
    override fun create() = FrostNode(field, viewport, capsule)
    override fun update(node: FrostNode) {
        node.field = field
        node.capsule = capsule
        node.viewport = viewport
    }
}

private class FrostNode(var field: LightField, var viewport: IntSize, var capsule: Boolean) :
    Modifier.Node(),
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
                    capsule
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
                    alpha = .85f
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
