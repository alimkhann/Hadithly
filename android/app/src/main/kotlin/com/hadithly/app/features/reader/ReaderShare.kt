package com.hadithly.app.features.reader

import com.hadithly.app.core.data.CuratedGenerationStatus
import com.hadithly.app.core.data.CuratedTranslationState
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderTranslation

internal data class ReaderCopyTranslation(val text: String, val source: String, val isAi: Boolean)

/**
 * R5 copy/share text helpers. Copy carries the visible text plus a source
 * line; share carries only the canonical URL (see CanonicalHadithUrl).
 */
object ReaderShare {

    internal fun visibleTranslation(
        hadith: ReaderHadith,
        language: String,
        visible: Boolean,
        layered: ReaderTranslation?,
        loaded: ReaderTranslation?,
        curated: CuratedTranslationState?,
        draft: CuratedGenerationStatus?,
        opened: LayeredAiStage.Complete?,
        now: Long,
        communityLabel: String,
        aiBrand: String
    ): ReaderCopyTranslation? {
        if (!visible || language == "ar") return null
        fun shared(content: String, kind: String) = ReaderCopyTranslation(
            content,
            if (kind == "community") communityLabel else aiBrand,
            kind == "gemini_ai"
        )
        fun stored(value: ReaderTranslation) = ReaderCopyTranslation(
            value.translation,
            listOfNotNull(
                value.sourceLabel,
                value.layeredOriginalReference?.takeIf(String::isNotBlank)
            )
                .distinct().joinToString(" · "),
            value.source == "gemini_ai"
        )
        if (hadith.provider == "layered") {
            return layered?.let(::stored)
                ?: opened?.let { shared(it.text, it.shared?.kind ?: "gemini_ai") }
        }
        val editions = hadith.sourceEditions
        if (editions != null) {
            val edition = editions[language]?.firstOrNull()
            edition?.text?.let { return ReaderCopyTranslation(it, edition.source.label, false) }
            curated?.translation?.takeIf { it.locale == language && it.validUntil > now }?.let {
                return shared(it.content, it.kind)
            }
            if (curated?.generationAvailable == true) {
                draft?.result?.takeIf {
                    it.expiresAt > now
                }?.let { return shared(it.content, "gemini_ai") }
            }
            return null
        }
        if (loaded?.source != "official" && language == "en" &&
            !hadith.englishText.isNullOrEmpty()
        ) {
            return ReaderCopyTranslation(hadith.englishText, hadith.authenticity.sourceName, false)
        }
        return loaded?.let(::stored)
    }

    /**
     * Formats clipboard text for one hadith: the visible Arabic when shown,
     * the visible translation when shown, then a source line
     * `— {collectionName} · Hadith {id} · {sourceName}` with an ` · AI
     * translation` suffix only when the copied translation is AI-generated.
     * The canonical URL is never included in copied text. Interface labels come from the selected UI locale.
     */
    fun formatCopyText(
        arabicText: String?,
        translationText: String?,
        translationIsAi: Boolean,
        collectionName: String,
        providerHadithId: String?,
        sourceName: String,
        hadithLabel: String,
        aiLabel: String,
    ): String {
        val includedTranslation = translationText?.takeIf { it.isNotBlank() }
        val body = listOfNotNull(
            arabicText?.takeIf { it.isNotBlank() },
            includedTranslation
        ).joinToString("\n\n")
        val sourceLine = CopyAttribution.line(
            collectionName,
            providerHadithId,
            sourceName,
            includedTranslation != null && translationIsAi,
            hadithLabel,
            aiLabel
        )
        return if (body.isEmpty()) sourceLine else "$body\n\n$sourceLine"
    }
}

internal object CopyAttribution {
    fun line(
        collection: String,
        id: String?,
        source: String,
        isAi: Boolean,
        hadithLabel: String,
        aiLabel: String
    ): String {
        val number = id?.let { " · $hadithLabel $it" }.orEmpty()
        return "— $collection$number · $source" + if (isAi) " · $aiLabel" else ""
    }
}
