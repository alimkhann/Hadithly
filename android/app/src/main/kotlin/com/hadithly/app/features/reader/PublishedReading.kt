package com.hadithly.app.features.reader

import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.offline.LayeredContent
import com.hadithly.app.core.offline.LayeredReadingTranslation
import com.hadithly.app.core.offline.LayeredTranslationOption

data class LayeredPublishedPassage(
    val locale: String,
    val primary: LayeredReadingTranslation?,
    val comparisonLocale: String?,
    val comparison: LayeredReadingTranslation?,
    val selectedBySearch: Boolean,
    val filledFromAlternative: Boolean,
    val privateResult: PrivateReadingResult? = null
)

internal class ReaderNeighborPublications<Scope> {
    private var scope: Scope? = null
    private val rows = linkedMapOf<ReaderHadith, LayeredPublishedPassage>()

    fun clear() {
        rows.clear()
        scope = null
    }

    fun remember(scope: Scope, row: ReaderHadith, block: LayeredPublishedPassage) {
        if (this.scope != scope) {
            clear()
            this.scope = scope
        }
        if (!reusable(block)) return
        rows.remove(row)
        rows[row] = block
        if (rows.size > 2) rows.remove(rows.keys.first())
    }

    fun read(
        scope: Scope,
        row: ReaderHadith,
        allows: (LayeredPublishedPassage) -> Boolean
    ): LayeredPublishedPassage? {
        if (this.scope != scope) return null
        return rows[row]?.takeIf(allows)
    }

    fun authorizedBlocks(
        scope: Scope,
        allows: (LayeredPublishedPassage) -> Boolean
    ): List<LayeredPublishedPassage> =
        if (this.scope == scope) rows.values.filter(allows) else emptyList()

    companion object {
        fun reusable(block: LayeredPublishedPassage): Boolean = block.privateResult == null &&
            (block.primary == null || block.primary is LayeredReadingTranslation.Available) &&
            (block.comparison == null || block.comparison is LayeredReadingTranslation.Available)
    }
}

internal fun translationLocaleForSearch(readingLocale: String, searchLocale: String?): String =
    searchLocale?.takeUnless { it == "ar" } ?: readingLocale

internal fun LayeredReadingTranslation.Available.publisherExplanation(
    readingLocale: String,
    now: Long
): String? {
    if (readingLocale == "ar" || readingLocale != option.locale ||
        !expiresAt.isFinite() || expiresAt <= now || text.source != "official" ||
        text.translation.isBlank() || option.publisher.isBlank()
    ) {
        return null
    }
    val details = text.layeredPublisherDetails ?: return null
    val citation = text.sourceReferenceUrl ?: return null
    if (!LayeredContent.isSourceUrl(citation) ||
        (details.sourceUrl != null && details.sourceUrl != citation)
    ) {
        return null
    }
    return details.explanation.takeIf(String::isNotBlank)
}

data class PrivateReadingResult(
    val accountSubject: String,
    val canonicalPassageId: String,
    val referenceManifestDigest: String,
    val sourceRevision: String,
    val locale: String,
    val resultId: String,
    val expiresAt: Double
)

internal fun acceptsPublishedSourceChange(
    profileChanged: Boolean,
    hasSearchSelection: Boolean,
    explicitDefaultSource: Boolean,
    hasGuestPublisherPin: Boolean
): Boolean = profileChanged || hasSearchSelection || (explicitDefaultSource && hasGuestPublisherPin)

internal fun publishedTranslationRequested(
    locale: String,
    visible: Boolean,
    exactPin: Boolean = false
): Boolean = locale != "ar" && (visible || exactPin)

internal fun publishedArabicVisible(
    layered: Boolean,
    locale: String,
    preference: Boolean
): Boolean = preference || (layered && locale == "ar")

internal data class PublishedReadingResolution(
    val result: LayeredReadingTranslation,
    val filledFromAlternative: Boolean = false
) {
    val option: LayeredTranslationOption?
        get() = when (result) {
            is LayeredReadingTranslation.Available -> result.option
            is LayeredReadingTranslation.MissingText -> result.option
            else -> null
        }
}

internal suspend fun resolvePublishedReading(
    locale: String,
    preferred: String?,
    fillsMissing: Boolean,
    options: suspend () -> List<LayeredTranslationOption>,
    read: suspend (locale: String, expectedDigest: String?) -> LayeredReadingTranslation
): PublishedReadingResolution {
    val selected = read(locale, preferred)
    if (!fillsMissing || selected !is LayeredReadingTranslation.MissingText) {
        return PublishedReadingResolution(selected)
    }
    val alternatives = options()
        .filter { it.locale == locale && it.manifestDigest != selected.option.manifestDigest }
        .distinctBy { it.manifestDigest }
        .sortedBy { it.manifestDigest }
    for (alternative in alternatives.take(2)) {
        val result = read(locale, alternative.manifestDigest)
        if (result !is LayeredReadingTranslation.MissingText) {
            return PublishedReadingResolution(
                result,
                filledFromAlternative = result is LayeredReadingTranslation.Available
            )
        }
    }
    return PublishedReadingResolution(selected)
}
