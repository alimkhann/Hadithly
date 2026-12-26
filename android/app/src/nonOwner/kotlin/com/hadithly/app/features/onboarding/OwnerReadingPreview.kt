package com.hadithly.app.features.onboarding

import android.content.Context
import androidx.compose.runtime.Composable

/** Release/automation deliberately have no owner source, fetcher, or pinned text. */
@Suppress("UNUSED_PARAMETER")
internal object OwnerReadingPreview {
    fun available(locale: String): Boolean = false
    fun cachedNotification(locale: String): OwnerReadingNotification? = null
    suspend fun notification(context: Context, locale: String): OwnerReadingNotification? = null

    @Composable
    fun Content(
        enabled: Boolean,
        readingLanguage: String,
        uiLocale: String,
        showsArabic: Boolean,
        showsTranslation: Boolean,
        fallback: @Composable () -> Unit,
    ) = fallback()
}
