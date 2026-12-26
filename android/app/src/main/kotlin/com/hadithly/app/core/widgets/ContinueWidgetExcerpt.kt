package com.hadithly.app.core.widgets

import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.offline.GuestLayeredContinue
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.UnifiedReadingProfile
import kotlinx.serialization.Serializable

/** Local-only, bounded display copy. No raw account identifiers, AI request,
 * navigation token, or note content. A separate committed resume identity gates use. */
@Serializable
internal data class ContinueWidgetExcerpt(
    val scope: String,
    val positionKey: String,
    val collectionSlug: String,
    val referenceCollectionSlug: String,
    val displayKey: String,
    val locale: String,
    val arabic: String?,
    val translation: String?,
    val translatedByAI: Boolean,
    val authenticityMark: String?,
    val sourceScope: String?,
    val baseDigest: String,
    val translationDigest: String?,
    val expiresAt: Long,
    val capturedAt: Long = System.currentTimeMillis()
) {
    fun matches(
        snapshot: ContinueWidgetSnapshot?,
        activeScope: String?,
        expectedDisplay: String?,
        now: Long
    ): Boolean = activeScope != null && scope == activeScope && snapshot != null &&
        snapshot.scope == scope &&
        snapshot.positionKey == positionKey && snapshot.collectionSlug == collectionSlug &&
        !snapshot.unavailable && expectedDisplay == displayKey && expiresAt > now &&
        (arabic?.isNotBlank() == true || translation?.isNotBlank() == true)
}

internal fun ReadingPosition.continueWidgetKey() = readingWidgetScopeDigest(
    anchor.provider,
    anchor.collectionSlug,
    anchor.providerHadithId,
    contentVersion,
    volumeId,
    pageKey
)

internal fun GuestLayeredContinue.continueWidgetKey() = readingWidgetScopeDigest(
    collectionId,
    editionId,
    manifestSHA256,
    canonicalId,
    volumeId,
    indexSHA256,
    arabicContentSHA256
)

internal fun continueDisplayKey(
    preferences: ReaderPreferences,
    profile: UnifiedReadingProfile
): String {
    val locale = profile.language ?: preferences.translationLocale
    val arabic = locale == "ar" || (profile.arabicVisible ?: preferences.arabicVisible)
    val translation =
        locale != "ar" && (profile.translationVisible ?: preferences.translationVisible)
    return readingWidgetScopeDigest(
        locale,
        arabic.toString(),
        translation.toString(),
        profile.preferredFor(locale)?.manifestDigest.orEmpty(),
        profile.comparison?.manifestDigest.orEmpty(),
        profile.fillsMissing.toString(),
        profile.referenceEdition.orEmpty(),
        profile.sourceReferenceEdition.orEmpty()
    )
}

internal fun boundedWidgetExcerpt(text: String?, limit: Int = 1000): String? {
    val clean = text?.trim()?.takeIf(String::isNotEmpty) ?: return null
    if (clean.length <= limit) return clean
    val end = clean.offsetByCodePoints(0, minOf(clean.codePointCount(0, clean.length), limit))
    val prefix = clean.substring(0, end)
    val wordBoundary = prefix.indexOfLast(Char::isWhitespace).takeIf { it >= end * .8 } ?: end
    return prefix.substring(0, wordBoundary).trimEnd() + "…"
}
