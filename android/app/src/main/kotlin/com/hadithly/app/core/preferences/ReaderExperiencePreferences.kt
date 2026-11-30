package com.hadithly.app.core.preferences

import android.content.SharedPreferences
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow

enum class ReaderPageTransition(val wire: String, val title: String) {
    SLIDE("slide", "Slide"), CURL("curl", "Curl"), FAST_FADE("fast-fade", "Fast Fade");

    companion object {
        fun fromWire(value: String?) = entries.firstOrNull { it.wire == value } ?: SLIDE
    }
}

class ReaderExperiencePreferences(private val preferences: SharedPreferences) {
    private val transition = MutableStateFlow(ReaderPageTransition.fromWire(preferences.getString("reader.pageTransition", null)))
    val pageTransition = transition.asStateFlow()
    private val hint = MutableStateFlow(false)
    val showsActionHint = hint.asStateFlow()

    fun setPageTransition(mode: ReaderPageTransition) {
        preferences.edit().putString("reader.pageTransition", mode.wire).apply()
        transition.value = mode
    }

    fun offerActionHint() {
        if (preferences.getBoolean("reader.actionsHintSeen", false)) return
        preferences.edit().putBoolean("reader.actionsHintSeen", true).apply()
        hint.value = true
    }

    fun dismissActionHint() { hint.value = false }
}
