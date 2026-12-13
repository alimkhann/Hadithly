package com.hadithly.app.core.preferences

import kotlinx.serialization.Serializable

@Serializable
data class PublishedReadingSource(val locale: String, val manifestDigest: String)

@Serializable
data class UnifiedReadingProfile(
    val referenceEdition: String? = null,
    val preferredSource: PublishedReadingSource? = null,
    val comparison: PublishedReadingSource? = null,
    val fillsMissing: Boolean = false,
    val language: String? = null,
    val arabicVisible: Boolean? = null,
    val translationVisible: Boolean? = null,
    val sourceReferenceEdition: String? = null
) {
    fun preferredFor(locale: String) = preferredSource?.takeIf { it.locale == locale }

    fun allowsResolution(locale: String) = preferredFor(locale) == null || fillsMissing

    fun forLanguage(locale: String) = copy(
        language = null,
        comparison = comparison?.takeUnless { it.locale == locale }
    )

    fun forReference(slug: String): UnifiedReadingProfile = if (sourceReferenceEdition == slug) {
        this
    } else {
        copy(
            preferredSource = null,
            comparison = null,
            fillsMissing = false,
            sourceReferenceEdition = slug
        )
    }
}
