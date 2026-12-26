package com.hadithly.app.core.data

import com.hadithly.app.core.offline.LayeredPassageGrade
import com.hadithly.app.core.preferences.ReaderPreferences
import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient

@Serializable
data class AuthenticityClaim(
    val kind: String,
    val normalizedGrade: String? = null,
    val claimScope: String,
    val sourceLabel: String,
    val sourceName: String,
    val sourceUrl: String,
    val verificationMethod: String,
) {
    val displayLabel: String
        get() {
            val grade = normalizedGrade?.replaceFirstChar { it.uppercase() }
            return when {
                claimScope == "hadith" && grade != null -> "$grade hadith · $sourceName"
                claimScope == "collection" && grade != null -> "$grade collection scope · $sourceName"
                else -> "Authenticity not verified · $sourceName"
            }
        }
}

/**
 * Wire types for the reader, decoded straight from Convex action results.
 * Mirrors ios/Hadithly/Features/Reader/ReaderModels.swift.
 */
@Serializable
data class ReaderHadith(
    val _id: String,
    val provider: String,
    val canonicalId: String,
    val providerHadithId: String,
    val collectionSlug: String,
    val volumeId: String? = null,
    val chapterId: String? = null,
    val arabicText: String,
    val englishText: String? = null,
    val narrator: String? = null,
    // R6 round 3: Arabic narrator line from the provider's Arabic language
    // map. Optional so rows cached before this field existed keep decoding;
    // a missing value stays hidden in Arabic-only mode.
    val narratorAr: String? = null,
    val referenceDisplay: String,
    val collectionName: String,
    val chapterName: String? = null,
    val authenticity: AuthenticityClaim,
    val sourceEditions: Map<String, List<com.hadithly.app.core.offline.PublisherEdition>>? = null,
    val layeredArabicIndexSHA256: String? = null,
    val layeredArabicEdition: com.hadithly.app.core.offline.LayeredEdition? = null,
    val layeredLegacyAnchor: ReadingPositionAnchor? = null,
    val layeredPublisherDetails: com.hadithly.app.core.offline.LayeredPublisherDetails? = null,
    val layeredGrades: List<LayeredPassageGrade>? = null,
    @Transient internal val arabicManifestDigest: String? = null,
    @Transient val layeredPrimaryNumber: String? = null
) {
    val rangeDisplayNumber: String?
        get() = (if (provider == "layered") layeredPrimaryNumber else providerHadithId)
            ?.takeIf { it.isNotBlank() }

    internal val readingReference: String
        get() = if (provider == "layered") {
            layeredPrimaryNumber?.let { "$collectionName · $it" } ?: collectionName
        } else {
            referenceDisplay
        }

    /** Internal id used by actions/ai:translateHadith. */
    val internalId: String
        get() = canonicalId
}

@Serializable
data class ReaderPageResult(
    val items: List<ReaderHadith> = emptyList(),
    // Convex numbers travel as floats on the wire (7.0), so numeric fields
    // must be Double or decoding fails.
    val page: Double = 0.0,
    val pageSize: Double = 0.0,
    val totalPages: Double = 0.0,
    val hasMore: Boolean = false,
    val contentVersion: String = "legacy",
    val paginationVersion: Double = 1.0,
    val pageKey: String = "legacy",
) {
    /** Skipped-by-jump pages start as page == 0 sentinels and load on demand. */
    val isPlaceholder: Boolean get() = page == 0.0
    val pageNumber: Int get() = page.toInt()
    val totalPagesInt: Int get() = totalPages.toInt()
}

@Serializable
data class OutlineChapter(
    val chapterId: String? = null,
    val title: String,
    val arabicTitle: String? = null,
    val hadithCount: Double = 0.0,
    val firstProviderHadithId: String,
    val isBookHeading: Boolean = false,
    val isLayeredHeading: Boolean = false
)

@Serializable
data class OutlineVolume(
    val volumeId: String,
    val title: String,
    val firstChapterTitle: String? = null,
    val hadithCount: Double = 0.0,
    // R5: source-provided chapters. Optional so outlines cached before R5
    // still decode; fresh outlines always include it. Never synthesized.
    val chapters: List<OutlineChapter> = emptyList(),
    val minProviderHadithId: String? = null,
    val maxProviderHadithId: String? = null,
    @Transient val sourceSectionNumber: Int? = null,
    val firstChapterArabicTitle: String? = null
) {
    val displayTitle: String get() = title.ifEmpty { volumeId }

    val navigationTitle: String
        get() {
            val name = title.trim()
            if (name.isNotEmpty() &&
                !Regex("^Volume\\s+\\d+$", RegexOption.IGNORE_CASE).matches(name) &&
                name != volumeId
            ) {
                return name
            }
            (firstChapterTitle ?: chapters.firstOrNull()?.title)?.takeIf {
                it.isNotBlank()
            }?.let { return it }
            if (name.isNotEmpty() && name != volumeId) return name
            val number = volumeId.removePrefix("volume-").toIntOrNull()
            return if (number != null && number > 0) "Volume $number" else "Volume"
        }
}

/** Source label ranges take precedence over counts from older outlines. */
internal fun volumeIdForProviderReference(
    hadithNumber: String,
    volumes: List<OutlineVolume>
): String? {
    val target = hadithNumber.substringBefore('.').toLongOrNull() ?: return null
    val ranges = volumes.mapNotNull { volume ->
        val first = volume.minProviderHadithId?.substringBefore('.')?.toLongOrNull()
        val last = volume.maxProviderHadithId?.substringBefore('.')?.toLongOrNull()
        if (first != null && last != null && first <= last) volume.volumeId to first..last else null
    }
    if (ranges.size == volumes.size) return ranges.firstOrNull { target in it.second }?.first
    if (target == 0L) return volumes.firstOrNull()?.volumeId
    var lower = 0.0
    for (volume in volumes) {
        val upper = lower + volume.hadithCount
        if (target > lower && target <= upper) return volume.volumeId
        lower = upper
    }
    return null
}

@Serializable
data class CollectionOutlineResult(
    val volumes: List<OutlineVolume> = emptyList(),
    val canonicalVolumeId: String? = null
)

@Serializable
data class CollectionProgressSummary(
    val collectionSlug: String,
    val state: String,
    val totalHadiths: Double? = null,
    val readOrdinal: Double? = null,
)

@Serializable
data class ReaderCitation(
    val url: String,
    val title: String? = null,
    val domain: String? = null,
)

@Serializable
data class ReaderTranslation(
    val translationId: String,
    val translation: String,
    val confidence: Double? = null,
    val riskFlags: List<String> = emptyList(),
    val glossaryNotes: List<String> = emptyList(),
    val source: String,
    val sourceLabel: String,
    val aiModel: String? = null,
    val groundingUsed: Boolean = false,
    val citations: List<ReaderCitation> = emptyList(),
    val sourceReferenceUrl: String? = null,
    val cached: Boolean = false,
    val layeredPublisherDetails: com.hadithly.app.core.offline.LayeredPublisherDetails? = null,
    val layeredOriginalReference: String? = null
)

@Serializable
data class StoredReaderTranslation(
    val _id: String,
    val content: String,
    val source: String,
    val sourceLabel: String,
    val aiModel: String? = null,
    val confidence: Double? = null,
    val riskFlags: List<String> = emptyList(),
    val groundingUsed: Boolean = false,
    val citations: List<ReaderCitation> = emptyList(),
    val sourceReferenceUrl: String? = null
) {
    fun readerTranslation() = ReaderTranslation(
        _id, content, confidence, riskFlags, emptyList(), source, sourceLabel, aiModel,
        groundingUsed, citations, sourceReferenceUrl, true
    )
}

@Serializable
data class DailyTranslation(
    val text: String,
    val language: String,
    val source: String,
    val sourceLabel: String,
    val isAI: Boolean,
)

@Serializable
data class DailyHadith(
    val _id: String,
    val provider: String,
    val canonicalId: String,
    val providerHadithId: String,
    val collectionSlug: String,
    val collectionName: String,
    val volumeId: String? = null,
    val arabicText: String,
    val englishText: String? = null,
    val translation: DailyTranslation? = null,
    val referenceDisplay: String,
    val authenticity: AuthenticityClaim,
    val readerTarget: ReaderEntryPassage? = null,
    val readingReference: String? = null
)

@Serializable
data class TranslationAIReview(
    val model: String,
    val score: Double,
    val riskFlags: List<String> = emptyList(),
    val missingMeaning: List<String>? = null,
    val addedMeaning: List<String>? = null,
    val glossaryIssues: List<String>? = null,
    val recommendation: String,
) {
    val reviewNotes: List<String>
        get() = riskFlags +
            (missingMeaning ?: emptyList()).map { "Missing meaning: $it" } +
            (addedMeaning ?: emptyList()).map { "Added meaning: $it" } +
            (glossaryIssues ?: emptyList()).map { "Terminology: $it" }
}

@Serializable
data class TranslationSubmissionResult(
    val submissionId: String,
    val aiReview: TranslationAIReview,
    val status: String,
)

@Serializable
data class TranslationReportResult(val ok: Boolean)

@Serializable
data class AdminSubmissionHadith(
    val referenceDisplay: String,
    val arabicText: String,
    val englishText: String? = null,
)

@Serializable
data class AdminSubmissionContributor(
    val displayName: String? = null,
    val email: String? = null,
)

@Serializable
data class AdminTranslationSubmission(
    val _id: String,
    val language: String,
    val proposedContent: String,
    val aiReview: TranslationAIReview,
    val status: String,
    val createdAt: Double,
    val hadith: AdminSubmissionHadith? = null,
    val contributor: AdminSubmissionContributor? = null,
)

/**
 * Maps Convex action failures to reader-facing states. The backend reports
 * the quota wall with the literal message "AI_GENERATION_QUOTA_EXCEEDED"
 * (convex/quotas.ts) and guests fail requireIdentity with "Unauthenticated".
 */
sealed interface TranslationFailure {
    data object QuotaExceeded : TranslationFailure
    data object RequiresSignIn : TranslationFailure
    data class Failed(val message: String) : TranslationFailure

    val retryAt: Double?
        get() = (this as? Failed)?.message?.let { message ->
            Regex("""retryAt["\\\s]*[:=]\s*([0-9]+)""").find(message)?.groupValues?.get(1)?.toDoubleOrNull()
        }

    companion object {
        fun of(message: String): TranslationFailure = when {
            message.contains("AI_GENERATION_QUOTA_EXCEEDED") -> QuotaExceeded
            message.lowercase().contains("unauthenticated") -> RequiresSignIn
            else -> Failed(message)
        }
    }
}

/**
 * The seven collections, in reading order. Mirrors
 * DEFAULT_COLLECTION_ORDER in backend/convex/lib/sunnahNow.ts.
 */
object Collections {
    val all: List<Pair<String, String>> = listOf(
        "bukhari" to "Sahih al-Bukhari",
        "muslim" to "Sahih Muslim",
        "sunan-nasai" to "Sunan an-Nasa'i",
        "abu-dawood" to "Abu Dawood",
        "tirmidhi" to "Jami` at-Tirmidhi",
        "ibn-majah" to "Ibn Majah",
        "mishkat-al-masabih" to "Mishkat al-Masabih",
    )

    /** Reverse lookup used by guest-side saved items, which only store the name. */
    fun slugForName(name: String?): String =
        all.firstOrNull { name != null && it.second.equals(name, ignoreCase = true) }?.first
            ?: "bukhari"
}

/** Languages the app actively supports for translations. Mirrors iOS SupportedLanguages. */
object SupportedLanguages {
    fun flag(code: String): String = when (code) {
        "en" -> "🇬🇧"
        "ar" -> "🇸🇦"
        "ru" -> "🇷🇺"
        "kk" -> "🇰🇿"
        "ky" -> "🇰🇬"
        "uz" -> "🇺🇿"
        "tr" -> "🇹🇷"
        "id" -> "🇮🇩"
        "ur" -> "🇵🇰"
        "fr" -> "🇫🇷"
        "es-419" -> "🌎"
        "pt-BR" -> "🇧🇷"
        "sw" -> "🇰🇪"
        "hi" -> "🇮🇳"
        "bn" -> "🇧🇩"
        else -> "🌐"
    }

    val all: List<Pair<String, String>> = listOf(
        "en" to "English",
        "ar" to "العربية",
        "ru" to "Русский",
        "kk" to "Қазақша",
        "ky" to "Кыргызча",
        "uz" to "Oʻzbekcha",
        "tr" to "Türkçe",
        "id" to "Bahasa Indonesia",
        "ur" to "اردو",
        "fr" to "Français",
        "es-419" to "Español (Latinoamérica)",
        "pt-BR" to "Português (Brasil)",
        "sw" to "Kiswahili",
        "hi" to "हिन्दी",
        "bn" to "বাংলা",
    )
}

/** One-shot reader preference adoption payload (F2). */
@Serializable
data class UserPreferencesResult(
    val readerPreferences: ReaderPreferences? = null,
    val translationFontSupported: Boolean = false,
)

@Serializable
data class SubscriptionStatusResult(
    val subscriptionTier: String? = null,
    val entitlementExpiresAt: Double? = null,
    val phase: String? = null,
    val store: String? = null,
    val accountId: String? = null
) {
    internal fun visibleTo(subject: String, now: Long): SubscriptionStatusResult? {
        if (accountId != null && accountId != subject) return null
        val expiry = entitlementExpiresAt
        if (subscriptionTier != "pro" || expiry == null || !expiry.isFinite() || expiry <= now) {
            val freePhase = phase.takeIf { subscriptionTier == "free" && accountId == subject }
            return SubscriptionStatusResult(
                subscriptionTier = "free",
                accountId = subject,
                phase = freePhase
            )
        }
        return this
    }
}

/**
 * One R6 reader-menu English search hit (`hadiths:searchEnglish`, cached
 * provider English only). Defaults keep decoding tolerant; blank queries
 * never reach the backend (the repository returns [] first).
 */
data class MeaningSearchReceipt(val locale: String, val value: String) {
    val isValid: Boolean
        get() = locale.isNotEmpty() && locale.toByteArray().size <= 35 &&
            com.hadithly.app.core.offline.LayeredContent.isDigest(value)
}

@Serializable
data class EnglishSearchResult(
    val hadithId: String = "",
    val canonicalId: String = "",
    val collectionSlug: String = "",
    val providerHadithId: String = "",
    val referenceDisplay: String = "",
    val snippet: String = "",
    @kotlinx.serialization.Transient internal val layeredLocation:
    com.hadithly.app.core.offline.LayeredPassageLocation? = null,
    @kotlinx.serialization.Transient internal val searchSource: String? = null,
    @kotlinx.serialization.Transient internal val searchLocale: String? = null,
    @kotlinx.serialization.Transient internal val searchDigest: String? = null,
    @kotlinx.serialization.Transient internal val searchDeadline: Double? = null,
    @kotlinx.serialization.Transient internal val meaningReceipt: MeaningSearchReceipt? = null,
    @Transient internal val topicCaptions: Map<String, String> = emptyMap()
)
