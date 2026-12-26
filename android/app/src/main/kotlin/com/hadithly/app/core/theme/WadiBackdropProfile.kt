package com.hadithly.app.core.theme

internal enum class WadiBackdropProfile(
    val heightFraction: Float,
    val stops: List<Pair<Float, Float>>
) {
    Welcome(1f, listOf(0f to .60f, .44f to .86f, 1f to .10f)),
    Home(.56f, scenicStops(.64f)),
    Library(.56f, scenicStops(.64f)),
    Reader(.56f, scenicStops(.52f)),
    Flat(0f, listOf(0f to 0f, 1f to 0f));

    fun height(screenHeight: Float): Float =
        if (heightFraction == 1f) screenHeight else minOf(640f, screenHeight * heightFraction)

    fun visibility(at: Float, dim: Float): Float {
        val y = at.coerceIn(0f, 1f)
        val (a, b) = stops.zipWithNext().first { y <= it.second.first }
        val fraction = (y - a.first) / (b.first - a.first)
        return (a.second + (b.second - a.second) * fraction) * (1f - dim.coerceIn(0f, 1f))
    }
}

private fun scenicStops(strength: Float) = listOf(
    0f to strength,
    .44f to strength,
    .64f to strength * .82f,
    .83f to strength * .33f,
    .99f to 0f,
    1f to 0f
)

/** Restrained travel in dp, only from actual consumed vertical scroll. */
internal fun scenicParallax(previous: Float, consumed: Float): Float =
    (previous + consumed * .10f).coerceIn(-18f, 18f)

private const val READER_SCENIC_TRAVEL_LIMIT = 280f
private const val READER_SCENIC_SCROLL_LIMIT = 1400f

internal data class ReaderScenicPose(
    val translation: Float,
    val overscan: Float,
    val headerTranslation: Float
)

internal fun readerScenicPose(offsetDp: Float, heightDp: Float): ReaderScenicPose {
    val extent = heightDp.coerceAtLeast(0f)
    val overscan = minOf(extent * .45f, READER_SCENIC_TRAVEL_LIMIT * .48f)
    val scrolled = if (offsetDp.isFinite()) offsetDp.coerceAtLeast(0f) else 0f
    val progress = (
        (scrolled - overscan / .48f) / (extent * 1.6f).coerceAtLeast(
            1f
        )
        ).coerceIn(0f, 1f)
    return ReaderScenicPose(
        -minOf(overscan, scrolled * .48f),
        overscan,
        -extent * progress * progress * (3f - 2f * progress)
    )
}

internal class ReaderScenicOffset {
    private val sizes = FloatArray(32) { Float.NaN }
    private var previous = 0f

    fun measure(
        firstIndex: Int,
        firstOffsetDp: Float,
        measuredSizes: List<Pair<Int, Float>>
    ): Float {
        measuredSizes.forEach { (index, size) ->
            if (index in sizes.indices && size.isFinite() && size >= 0f) sizes[index] = size
        }
        if (firstIndex < 0 || !firstOffsetDp.isFinite()) return previous
        var absolute = firstOffsetDp.coerceAtLeast(0f)
        if (firstIndex >= sizes.size) {
            previous = READER_SCENIC_SCROLL_LIMIT
            return previous
        }
        for (index in 0 until firstIndex) {
            if (!sizes[index].isFinite()) {
                previous = READER_SCENIC_SCROLL_LIMIT
                return previous
            }
            absolute += sizes[index]
            if (absolute >= READER_SCENIC_SCROLL_LIMIT) break
        }
        previous = absolute.coerceAtMost(READER_SCENIC_SCROLL_LIMIT)
        return previous
    }
}
