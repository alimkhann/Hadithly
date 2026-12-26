package com.hadithly.app.features.reader

import kotlin.math.abs

/** A reversal must move real content far enough to change chrome; small correction
 * drags, horizontal scroll and a list that consumed no distance never toggle. */
internal class ReaderChromeScroll {
    private var distance = 0f

    fun reset() {
        distance = 0f
    }

    fun observe(consumedYDp: Float, chromeVisible: Boolean): Boolean? {
        if (!consumedYDp.isFinite() || abs(consumedYDp) < 0.01f) return null
        val show = consumedYDp > 0f
        if (show == chromeVisible) {
            reset()
            return null
        }
        distance += abs(consumedYDp)
        if (distance < 32f) return null
        reset()
        return show
    }
}
