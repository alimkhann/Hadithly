package com.hadithly.app.features.reader

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.theme.rememberMotionAllowed
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.roundToInt

private const val BAND_DURATION_MILLIS = 240
private const val MAXIMUM_STAGGER_MILLIS = 180
private const val PHRASE_STEP_MILLIS = 32

internal class TranslationInk(val modifier: Modifier, val onTextLayout: (TextLayoutResult) -> Unit)

@Composable
internal fun rememberTranslationInk(text: String): TranslationInk? {
    var finished by remember(text) { mutableStateOf(false) }
    if (finished) return null
    if (!rememberMotionAllowed()) {
        SideEffect { finished = true }
        return null
    }

    var layout by remember(text) { mutableStateOf<TextLayoutResult?>(null) }
    val elapsed = remember(text) { Animatable(0f) }
    val phrases = remember(text) { inkPhrases(text) }
    val ready = layout != null
    LaunchedEffect(ready) {
        val lines = layout?.lineCount ?: return@LaunchedEffect
        val duration = BAND_DURATION_MILLIS + bandStagger(phrases.size.takeIf { it > 1 } ?: lines)
        elapsed.animateTo(duration.toFloat(), tween(duration, easing = LinearEasing))
        finished = true
    }

    val modifier = Modifier.drawWithCache {
        val textLayout = layout ?: return@drawWithCache onDrawWithContent {}
        if (textLayout.lineCount == 0) return@drawWithCache onDrawWithContent { drawContent() }
        val ranges = if (phrases.size > 1) phrases else List(textLayout.lineCount) { line ->
            textLayout.getLineStart(line) until textLayout.getLineEnd(line)
        }
        val stagger = bandStagger(ranges.size)
        val source = obtainGraphicsLayer()
        val padding = ceil(2.dp.toPx())
        val bands = ranges.mapIndexedNotNull { index, range ->
            val clip = textLayout.getPathForRange(range.first, range.last + 1)
            val bounds = clip.getBounds()
            if (bounds.isEmpty) return@mapIndexedNotNull null
            InkBand(
                clip,
                floor(bounds.left) - padding,
                floor(bounds.top) - padding,
                IntSize(ceil(bounds.width + 2 * padding + 1).toInt(), ceil(bounds.height + 2 * padding + 1).toInt()),
                index * stagger.toFloat() / (ranges.size - 1).coerceAtLeast(1),
            )
        }
        val layers = List(bands.size) { obtainGraphicsLayer() }
        val blur = List(5) { index ->
            if (index == 0 || android.os.Build.VERSION.SDK_INT < 31) null
            else BlurEffect((index * 0.5f).dp.toPx(), (index * 0.5f).dp.toPx(), TileMode.Decal)
        }
        var recorded = false
        onDrawWithContent {
            if (!recorded) {
                source.record { this@onDrawWithContent.drawContent() }
                bands.zip(layers).forEach { (band, layer) ->
                    layer.record(size = band.size) {
                        translate(left = -band.left, top = -band.top) {
                            clipPath(band.clip) { drawLayer(source) }
                        }
                    }
                }
                recorded = true
            }
            val time = elapsed.value
            bands.forEachIndexed { index, band ->
                val linear = ((time - band.delay) / BAND_DURATION_MILLIS).coerceIn(0f, 1f)
                if (linear <= 0f) return@forEachIndexed
                val progress = FastOutSlowInEasing.transform(linear)
                val layer = layers[index]
                layer.alpha = progress
                layer.translationX = band.left
                layer.translationY = band.top + 4.dp.toPx() * (1f - progress)
                layer.renderEffect = blur[((1f - progress) * blur.lastIndex).roundToInt()]
                drawLayer(layer)
            }
        }
    }
    return TranslationInk(modifier) { layout = it }
}

private data class InkBand(val clip: Path, val left: Float, val top: Float, val size: IntSize, val delay: Float)

private val InkWords = Regex("\\S+")

private fun inkPhrases(text: String): List<IntRange> {
    val words = InkWords.findAll(text).toList()
    val target = maxOf(6, (words.size + 8) / 9)
    var firstWord = 0
    var start = 0
    return buildList {
        for ((index, word) in words.withIndex()) {
            val count = index - firstWord + 1
            val pause = word.value.last() in ".!?،؛؟,;"
            if (index + 1 < words.size && (count >= target || count >= target / 2 && pause)) {
                val end = words[index + 1].range.first
                add(start until end)
                firstWord = index + 1
                start = end
            }
        }
        if (start < text.length) add(start until text.length)
    }
}

private fun bandStagger(count: Int) =
    ((count - 1) * PHRASE_STEP_MILLIS).coerceIn(0, MAXIMUM_STAGGER_MILLIS)
