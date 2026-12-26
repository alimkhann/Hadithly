package com.hadithly.app.features.activity

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import com.hadithly.app.BuildConfig

internal enum class ReadingTrendPreview(val title: String) {
    ACCOUNT("Account"),
    FREE("Free"),
    PLUS("Plus")
}

internal fun readingTrendVisible(
    verifiedScope: Boolean,
    verifiedEntitlement: Boolean,
    previewAllowed: Boolean,
    preview: ReadingTrendPreview
): Boolean = verifiedScope && when {
    !previewAllowed || preview == ReadingTrendPreview.ACCOUNT -> verifiedEntitlement
    else -> preview == ReadingTrendPreview.PLUS
}

// The local QA key is injected only for the explicit local development profile.
// This is a visual override, not a purchase entitlement or a server quota override.
internal val localReadingTrendPreviewAllowed: Boolean
    get() = BuildConfig.DEBUG && !BuildConfig.AUTOMATION &&
        BuildConfig.LOCAL_QA_KEY.matches(Regex("[0-9a-f]{64}"))

internal class LocalReadingTrendPreview(context: Context) {
    private val preferences = context.getSharedPreferences("debug_reading_ui", Context.MODE_PRIVATE)
    private val key = "simulatedPlan"
    fun read(): ReadingTrendPreview = if (localReadingTrendPreviewAllowed) {
        preferences.getString(key, null)?.let { value ->
            ReadingTrendPreview.entries.firstOrNull {
                it.name ==
                    value
            }
        }
            ?: ReadingTrendPreview.ACCOUNT
    } else {
        ReadingTrendPreview.ACCOUNT
    }
    fun set(value: ReadingTrendPreview) {
        if (localReadingTrendPreviewAllowed) preferences.edit().putString(key, value.name).apply()
    }
    fun observe(onChanged: () -> Unit): () -> Unit {
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, changed ->
            if (changed == key) onChanged()
        }
        preferences.registerOnSharedPreferenceChangeListener(listener)
        return { preferences.unregisterOnSharedPreferenceChangeListener(listener) }
    }
}

@Composable
internal fun rememberReadingTrendPreview(): Pair<
    ReadingTrendPreview,
    (
        ReadingTrendPreview
    ) -> Unit
    > {
    if (!localReadingTrendPreviewAllowed) {
        return ReadingTrendPreview.ACCOUNT to
            { _: ReadingTrendPreview -> }
    }
    val context = LocalContext.current
    val preference = remember(context) { LocalReadingTrendPreview(context) }
    var current by remember(preference) { mutableStateOf(preference.read()) }
    DisposableEffect(preference) {
        val remove = preference.observe { current = preference.read() }
        onDispose(remove)
    }
    return current to { value ->
        preference.set(value)
        current = preference.read()
    }
}
