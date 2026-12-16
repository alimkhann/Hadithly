package com.hadithly.app.core.offline

import com.hadithly.app.core.data.ReaderTranslation
import kotlinx.serialization.Serializable

@Serializable
internal data class LayeredReadingSelection(
    val status: String,
    val translation: AuthorizedLayer? = null,
    val artifactPath: String? = null
)

data class LayeredTranslationOption(
    val locale: String,
    val manifestDigest: String,
    val publisher: String,
    val editionId: String,
    val revision: String,
    val passageCount: Int? = null,
    val isDefault: Boolean? = null
) {
    val label: String get() = "$publisher · $editionId · $revision"
}

sealed interface LayeredReadingTranslation {
    data class Available(
        val text: ReaderTranslation,
        val option: LayeredTranslationOption,
        val expiresAt: Double,
        val chapterTitle: String? = null
    ) : LayeredReadingTranslation

    data class MissingText(val option: LayeredTranslationOption) : LayeredReadingTranslation
    data object NoEligibleSource : LayeredReadingTranslation
    data object NotDownloaded : LayeredReadingTranslation
    data object Offline : LayeredReadingTranslation
    data object AccessUnavailable : LayeredReadingTranslation
    data object TransportFailure : LayeredReadingTranslation
    data object UnverifiedMapping : LayeredReadingTranslation
}
