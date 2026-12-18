package com.hadithly.app.core.widgets

/** Both Today and the preference observer write the same snapshot. */
internal class DailyWidgetRefresh(private val currentKey: () -> Key) {
    data class Key(
        val locale: String,
        val arabicVisible: Boolean,
        val translationVisible: Boolean,
        val timezone: String
    ) {
        fun matches(snapshot: DailyWidgetSnapshot): Boolean =
            snapshot.locale == locale && snapshot.arabicVisible == arabicVisible &&
                snapshot.translationVisible == translationVisible && snapshot.timezone == timezone
        fun matches(payload: DailyWidgetPayload): Boolean =
            payload.locale == locale && payload.arabicVisible == arabicVisible &&
                payload.translationVisible == translationVisible && payload.timezone == timezone
    }

    class Request(val key: Key)
    data class Observation(val key: Key, val generation: Long)
    private var latest: Request? = null
    private var generation = 0L

    @Synchronized
    fun observe(key: Key): Observation = Observation(key, generation)

    @Synchronized
    fun begin(key: Key, offline: Boolean = false, observation: Observation? = null): Request? {
        if (key != currentKey() || (offline && latest?.key == key)) return null
        if (observation != null && observation != Observation(key, generation)) return null
        generation++
        return Request(key).also { latest = it }
    }

    @Synchronized
    fun isCurrent(request: Request): Boolean = request === latest && request.key == currentKey()

    @Synchronized
    fun complete(request: Request, write: () -> Unit): Boolean {
        if (!isCurrent(request)) return false
        finish(request)
        write()
        return true
    }

    @Synchronized
    fun finish(request: Request) {
        if (latest !== request) return
        latest = null
        generation++
    }
}
