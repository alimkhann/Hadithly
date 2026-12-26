package com.hadithly.app.core.preferences

import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder

/**
 * Reader preference contracts (F2). Mirrors backend/convex/lib/preferences.ts
 * and the iOS Core/Preferences port. The wire shape is flat JSON; numbers are
 * encoded as Double because Convex `v.number()` rejects integer wrappers.
 */

@Serializable
enum class ReadingDirection(val wire: String) {
    @SerialName("auto") AUTO("auto"),
    @SerialName("rtl") RTL("rtl"),
    @SerialName("ltr") LTR("ltr");

    companion object {
        fun fromWire(raw: String?): ReadingDirection? =
            raw?.let { wire -> entries.firstOrNull { it.wire == wire } }
    }
}

@Serializable
enum class ReaderTheme(val wire: String) {
    @SerialName("system") SYSTEM("system"),
    @SerialName("light") LIGHT("light"),
    @SerialName("paper") PAPER("paper"),
    @SerialName("dark") DARK("dark");

    companion object {
        fun fromWire(raw: String?): ReaderTheme? =
            raw?.let { wire -> entries.firstOrNull { it.wire == wire } }
    }
}

@Serializable
enum class ReaderAppearance(val title: String) {
    LIGHT("Light"), DARK("Dark"), DEVICE("Match device"), SURROUNDINGS("Match surroundings")
}

@Serializable
enum class ReaderPreset(val title: String, val legacyTheme: ReaderTheme, val arabic: ArabicFont, val translation: TranslationFont) {
    ORIGINAL("Original", ReaderTheme.SYSTEM, ArabicFont.SYSTEM, TranslationFont.SYSTEM),
    PAPER("Paper", ReaderTheme.PAPER, ArabicFont.AMIRI, TranslationFont.LITERATA),
    QUIET("Quiet", ReaderTheme.SYSTEM, ArabicFont.NOTO_NASKH_ARABIC, TranslationFont.NOTO_SANS),
    CLASSIC("Classic", ReaderTheme.SYSTEM, ArabicFont.SCHEHERAZADE_NEW, TranslationFont.LITERATA),
    BOLD("Bold", ReaderTheme.SYSTEM, ArabicFont.AMIRI, TranslationFont.SYSTEM),
    SERENE("Serene", ReaderTheme.SYSTEM, ArabicFont.NOTO_NASKH_ARABIC, TranslationFont.LITERATA),
}

@Serializable
data class ReaderStyle(
    val preset: ReaderPreset,
    val appearance: ReaderAppearance,
    val projectedTheme: ReaderTheme,
    val presetSelected: Boolean = true,
)

/** Licensed Arabic font ids (docs/FONT_LICENSES.md). Unknown ids fall back. */
enum class ArabicFont(val wire: String) {
    SYSTEM("system"),
    AMIRI("amiri"),
    SCHEHERAZADE_NEW("scheherazade-new"),
    NOTO_NASKH_ARABIC("noto-naskh-arabic");

    companion object {
        fun fromWire(raw: String?): ArabicFont =
            raw?.let { wire -> entries.firstOrNull { it.wire == wire } } ?: SYSTEM
    }
}

/** Lenient decode: a newer build's font id falls back to system, matching iOS. */
object ArabicFontSerializer : KSerializer<ArabicFont> {
    override val descriptor: SerialDescriptor =
        PrimitiveSerialDescriptor("ArabicFont", PrimitiveKind.STRING)

    override fun serialize(encoder: Encoder, value: ArabicFont) =
        encoder.encodeString(value.wire)

    override fun deserialize(decoder: Decoder): ArabicFont =
        ArabicFont.fromWire(decoder.decodeString())
}

enum class TranslationFont(val wire: String, val displayName: String) {
    SYSTEM("system", "System"), LITERATA("literata", "Literata"), NOTO_SANS("noto-sans", "Noto Sans"),
    SYSTEM_SERIF("system-serif", "System Serif"), MONOSPACE("monospace", "Monospace");

    val isDeviceOnly: Boolean get() = this == SYSTEM_SERIF || this == MONOSPACE

    companion object {
        fun fromWire(raw: String?): TranslationFont = entries.firstOrNull { it.wire == raw } ?: SYSTEM
    }
}

object TranslationFontSerializer : KSerializer<TranslationFont> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("TranslationFont", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: TranslationFont) = encoder.encodeString(value.wire)
    override fun deserialize(decoder: Decoder): TranslationFont = TranslationFont.fromWire(decoder.decodeString())
}

enum class PageDirection { RTL, LTR }

enum class ReaderPageTurn { PREVIOUS, NEXT }

enum class SwipeDirection { LEFT, RIGHT }

data class ReaderPagingPolicy(val pageDirection: PageDirection) {
    constructor(preferences: ReaderPreferences) : this(
        ReaderPreferencesValidator.directionMetadata(preferences).pageDirection,
    )

    val reverseLayout: Boolean get() = pageDirection == PageDirection.RTL

    fun turn(swipe: SwipeDirection): ReaderPageTurn = when (pageDirection to swipe) {
        PageDirection.LTR to SwipeDirection.LEFT,
        PageDirection.RTL to SwipeDirection.RIGHT -> ReaderPageTurn.NEXT
        PageDirection.LTR to SwipeDirection.RIGHT,
        PageDirection.RTL to SwipeDirection.LEFT -> ReaderPageTurn.PREVIOUS
        else -> error("Unhandled page direction and swipe pair")
    }

    fun destination(index: Int, pageCount: Int, turn: ReaderPageTurn): Int? {
        if (pageCount <= 0 || index !in 0 until pageCount) return null
        val candidate = if (turn == ReaderPageTurn.NEXT) index + 1 else index - 1
        return candidate.takeIf { it in 0 until pageCount }
    }

    val endControlOrder: List<ReaderPageTurn>
        get() = if (pageDirection == PageDirection.LTR) {
            listOf(ReaderPageTurn.PREVIOUS, ReaderPageTurn.NEXT)
        } else {
            listOf(ReaderPageTurn.NEXT, ReaderPageTurn.PREVIOUS)
        }
}

/** Direction metadata consumed by R3 paging and R4 layout. */
data class DirectionMetadata(
    val pageDirection: PageDirection,
    /** Arabic blocks always lay out RTL, including inside mixed pages. */
    val arabicBlocksRtl: Boolean = true,
)

sealed class PreferencesException(message: String) : Exception(message) {
    class InvalidLocale(tag: String) :
        PreferencesException("INVALID_LOCALE: $tag")
    class InvalidArabicFont(id: String) :
        PreferencesException("INVALID_ARABIC_FONT: $id")
    class AllHiddenVisibility :
        PreferencesException("VISIBILITY_ALL_HIDDEN: Arabic and translation visibility cannot both be disabled")
}

object ReaderPreferencesVersionSerializer : KSerializer<Int> {
    override val descriptor = PrimitiveSerialDescriptor("ReaderPreferencesVersion", PrimitiveKind.INT)
    override fun deserialize(decoder: Decoder): Int {
        val value = decoder.decodeDouble()
        if (!value.isFinite() || value % 1.0 != 0.0 || value < Int.MIN_VALUE || value > Int.MAX_VALUE) {
            throw kotlinx.serialization.SerializationException("Preference schema version must be an integral 32-bit number")
        }
        return value.toInt()
    }
    override fun serialize(encoder: Encoder, value: Int) = encoder.encodeInt(value)
}

@Serializable
data class ReaderTypography(
    val arabicBold: Boolean = false,
    val arabicSpacing: Int = 0,
    val translationBold: Boolean = false,
    val translationSpacing: Int = 0,
    @Transient val translationMargin: Int = 0,
    @Transient val arabicMargin: Int = 0,
    @Transient val translationTracking: Int = 0,
    @Transient val translationWordSpacing: Int = 0,
    @Transient val translationJustified: Boolean = false,
    @Transient val arabicJustified: Boolean = false,
    @Transient val arabicWordSpacing: Int = 0,
) {
    fun normalized() = copy(
        arabicSpacing = normalizeSpacing(arabicSpacing),
        translationSpacing = normalizeSpacing(translationSpacing),
        translationMargin = ((translationMargin.coerceIn(0, 24) + 2) / 4) * 4,
        translationTracking = translationTracking.coerceIn(0, 10),
        translationWordSpacing = translationWordSpacing.coerceIn(0, 40),
        arabicWordSpacing = arabicWordSpacing.coerceIn(0, 40),
        arabicMargin = ((arabicMargin.coerceIn(0, 24) + 2) / 4) * 4,
    )

    companion object {
        const val MIN_SPACING = -20
        const val MAX_SPACING = 40
        const val SPACING_STEP = 10
        private fun normalizeSpacing(value: Int): Int =
            (kotlin.math.round(value.coerceIn(MIN_SPACING, MAX_SPACING) / 10f).toInt() * SPACING_STEP)
    }
}

@Serializable
data class ReaderPreferences(
    @Serializable(with = ReaderPreferencesVersionSerializer::class)
    val schemaVersion: Int = SCHEMA_VERSION,
    val uiLocale: String = "en",
    val translationLocale: String = "en",
    val readingDirection: ReadingDirection = ReadingDirection.AUTO,
    val appTheme: ReaderTheme = ReaderTheme.SYSTEM,
    val readerTheme: ReaderTheme = ReaderTheme.SYSTEM,
    val usesSeparateReaderTheme: Boolean = false,
    @Serializable(with = ArabicFontSerializer::class)
    val arabicFont: ArabicFont = ArabicFont.SYSTEM,
    val arabicFontSize: Float = DEFAULT_ARABIC_FONT_SIZE,
    val translationFontSize: Float = DEFAULT_TRANSLATION_FONT_SIZE,
    @Serializable(with = TranslationFontSerializer::class)
    val translationFont: TranslationFont = TranslationFont.SYSTEM,
    val arabicVisible: Boolean = true,
    val translationVisible: Boolean = true,
    val updatedAt: Double = 0.0,
    @Transient val typography: ReaderTypography = ReaderTypography(),
    @Transient val automaticTranslationChoice: Boolean? = null,
    @Transient val readerStyle: ReaderStyle? = null,
    @Transient val showPublisherExplanations: Boolean = true
) {
    companion object {
        const val SCHEMA_VERSION = 2
        const val MIN_ARABIC_FONT_SIZE = 18f
        const val MAX_ARABIC_FONT_SIZE = 40f
        const val DEFAULT_ARABIC_FONT_SIZE = 24f
        const val DEFAULT_TRANSLATION_FONT_SIZE = 16f

        /** The accessible Arabic type ladder behind the A−/A+ stepper. */
        val ARABIC_FONT_SIZE_STEPS = listOf(18f, 22f, 26f, 30f, 34f, 40f)
        val TRANSLATION_FONT_SIZE_STEPS = listOf(14f, 16f, 18f, 20f, 22f)
    }

    /**
     * The layout-affecting projection used to recompute the layout signature
     * and re-anchor the semantic position when reading preferences change.
     */
    val layoutProjection: String
        get() = listOf(
            translationLocale,
            if (arabicVisible) "1" else "0",
            if (translationVisible) "1" else "0",
            arabicFont.wire,
            (arabicFontSize * 1000).toInt().toString(),
            (translationFontSize * 1000).toInt().toString(),
            translationFont.wire,
            typography.arabicSpacing.toString(),
            typography.arabicMargin.toString(),
            typography.translationBold.toString(), typography.translationSpacing.toString(),
            typography.translationMargin.toString(), typography.translationTracking.toString(), typography.translationWordSpacing.toString(), typography.translationJustified.toString(), typography.arabicJustified.toString(), typography.arabicWordSpacing.toString(),
        ).joinToString("|") +
            (if (arabicVisible) "|readerArabicStyle=2" else "") +
            (if (showPublisherExplanations) "|publisher-explanations" else "")
}

object ReaderPreferencesValidator {

    /**
     * Normalizes a preference object at the boundary. Rejects the all-hidden
     * visibility state in shared domain logic; clamps the font size.
     */
    fun validated(preferences: ReaderPreferences): ReaderPreferences {
        val ui = LocaleFallback.canonicalizeLocaleTag(preferences.uiLocale)
            ?: throw PreferencesException.InvalidLocale(preferences.uiLocale)
        val translation = LocaleFallback.canonicalizeLocaleTag(preferences.translationLocale)
            ?: throw PreferencesException.InvalidLocale(preferences.translationLocale)
        if (!preferences.arabicFont.wire.matches(Regex("^[A-Za-z0-9_-]{1,64}$"))) {
            throw PreferencesException.InvalidArabicFont(preferences.arabicFont.wire)
        }
        if (!preferences.arabicVisible && !preferences.translationVisible) {
            throw PreferencesException.AllHiddenVisibility()
        }
        return preferences.copy(
            schemaVersion = ReaderPreferences.SCHEMA_VERSION,
            uiLocale = ui,
            translationLocale = translation,
            typography = preferences.typography.normalized(),
            arabicFontSize = preferences.arabicFontSize
                .coerceIn(ReaderPreferences.MIN_ARABIC_FONT_SIZE, ReaderPreferences.MAX_ARABIC_FONT_SIZE),
        )
    }

    /**
     * Resolves `auto` direction: RTL for Arabic-only reading, the
     * translation script for translation-only and mixed pages.
     */
    fun directionMetadata(preferences: ReaderPreferences): DirectionMetadata = when (preferences.readingDirection) {
        ReadingDirection.RTL -> DirectionMetadata(PageDirection.RTL)
        ReadingDirection.LTR -> DirectionMetadata(PageDirection.LTR)
        ReadingDirection.AUTO -> {
            val arabicOnly = preferences.arabicVisible && !preferences.translationVisible
            if (arabicOnly) {
                DirectionMetadata(PageDirection.RTL)
            } else {
                val translationRtl = LocaleFallback.isRTL(preferences.translationLocale)
                DirectionMetadata(if (translationRtl) PageDirection.RTL else PageDirection.LTR)
            }
        }
    }
}

/** Step helpers over the accessible Arabic type ladder. */
object ArabicTypeSize {
    fun nearest(size: Float): Float =
        ReaderPreferences.ARABIC_FONT_SIZE_STEPS.minByOrNull { kotlin.math.abs(it - size) }
            ?: ReaderPreferences.DEFAULT_ARABIC_FONT_SIZE

    fun stepUp(size: Float): Float =
        ReaderPreferences.ARABIC_FONT_SIZE_STEPS.firstOrNull { it > size + 0.5f }
            ?: ReaderPreferences.MAX_ARABIC_FONT_SIZE

    fun stepDown(size: Float): Float =
        ReaderPreferences.ARABIC_FONT_SIZE_STEPS.lastOrNull { it < size - 0.5f }
            ?: ReaderPreferences.MIN_ARABIC_FONT_SIZE
}

/** Convex wire encoding. All numbers travel as Double. */
fun ReaderPreferences.toWireMap(includeTranslationFont: Boolean = false): Map<String, Any?> = mapOf(
    "schemaVersion" to schemaVersion.toDouble(),
    "uiLocale" to uiLocale,
    "translationLocale" to translationLocale,
    "readingDirection" to readingDirection.wire,
    "appTheme" to appTheme.wire,
    "readerTheme" to readerTheme.wire,
    "usesSeparateReaderTheme" to usesSeparateReaderTheme,
    "arabicFont" to arabicFont.wire,
    "arabicFontSize" to arabicFontSize.toDouble(),
    "translationFontSize" to translationFontSize.toDouble(),
    "arabicVisible" to arabicVisible,
    "translationVisible" to translationVisible,
    "updatedAt" to updatedAt,
) + if (includeTranslationFont && !translationFont.isDeviceOnly) mapOf("translationFont" to translationFont.wire) else emptyMap()
