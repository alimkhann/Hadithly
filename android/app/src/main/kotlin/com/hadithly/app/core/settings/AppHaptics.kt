package com.hadithly.app.core.settings

import android.content.Context
import android.content.SharedPreferences
import android.view.View
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback

/** Keep user-controlled app feedback separate from the platform's own haptic policy. */
internal object AppHaptics {
    const val KEY = "ui.hapticsEnabled.v1"

    fun preferences(context: Context): SharedPreferences =
        context.applicationContext.getSharedPreferences("hadithly", Context.MODE_PRIVATE)

    fun isEnabled(prefs: SharedPreferences): Boolean = prefs.getBoolean(KEY, true)

    fun performIfEnabled(prefs: SharedPreferences, feedback: () -> Boolean): Boolean =
        if (isEnabled(prefs)) feedback() else false
}

/** Use the normal View API without flags that bypass the system's setting. */
internal fun View.performAppHapticFeedback(constant: Int): Boolean =
    AppHaptics.performIfEnabled(AppHaptics.preferences(context)) { performHapticFeedback(constant) }

/** Compose controls that use LocalHapticFeedback share the same live preference. */
@Composable
internal fun WithAppHapticFeedback(content: @Composable () -> Unit) {
    val context = LocalContext.current
    val delegate = LocalHapticFeedback.current
    val prefs = remember(context) { AppHaptics.preferences(context) }
    val gated = remember(delegate, prefs) {
        object : HapticFeedback {
            override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) {
                AppHaptics.performIfEnabled(prefs) {
                    delegate.performHapticFeedback(hapticFeedbackType)
                    true
                }
            }
        }
    }
    CompositionLocalProvider(LocalHapticFeedback provides gated, content = content)
}
