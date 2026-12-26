package com.hadithly.app.core.theme

internal enum class WadiBackdropProfile(
    val heightFraction: Float,
    val stops: List<Pair<Float, Float>>
) {
    Welcome(1f, listOf(0f to .60f, .44f to .86f, 1f to .10f)),
    Home(.56f, scenicStops(.64f)),
    Library(.50f, scenicStops(.56f)),
    Reader(1f, listOf(0f to .52f, .27f to .32f, .72f to .38f, 1f to .48f)),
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

/** Interpolate the original crop and veil, not two independently rendered scenery layers. */
internal fun rootSceneryHeight(viewportHeight: Float, libraryBlend: Float): Float =
    lerpScenery(WadiBackdropProfile.Home.height(viewportHeight),
        WadiBackdropProfile.Library.height(viewportHeight), libraryBlend)

internal fun rootSceneryStops(libraryBlend: Float, dim: Float): List<Pair<Float, Float>> =
    WadiBackdropProfile.Home.stops.zip(WadiBackdropProfile.Library.stops).map { (home, library) ->
        home.first to lerpScenery(home.second, library.second, libraryBlend) * (1f - dim.coerceIn(0f, 1f))
    }

private fun lerpScenery(start: Float, end: Float, fraction: Float): Float =
    start + (end - start) * fraction.coerceIn(0f, 1f)
