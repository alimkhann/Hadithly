package com.hadithly.app.core.preferences

import android.content.SharedPreferences
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.decodeFromJsonElement

private val storeJson = Json { ignoreUnknownKeys = true; encodeDefaults = true }

/**
 * Persists the F2 reader preference contract and performs the one-time
 * migration from the legacy single-language settings. The stored payload is
 * a versioned JSON blob under "reader.preferences.v1" in the shared
 * "hadithly" preferences file; the legacy keys ("user.preferredLanguage",
 * "reader.arabicFontSize") stay readable for the migration and keep being
 * written for backend compatibility. Mirrors the iOS PreferencesStore.
 */
class PreferencesStore(
    sharedPrefs: SharedPreferences,
    private val preferredLanguages: List<String> = systemLanguages()
) {

    var translationFontSyncSession: com.hadithly.app.core.data.LibrarySyncSession? = null
    internal var automaticTranslationAudienceKnown: () -> Boolean = { false }

    data class MigrationResult(
        val preferences: ReaderPreferences,
        /** True when the seed came from the legacy language key. */
        val seededFromLegacy: Boolean,
    )

    private val prefs: SharedPreferences = sharedPrefs

    private val _preferences = MutableStateFlow(load(prefs))
    val preferences: StateFlow<ReaderPreferences> = _preferences

    /** Fired after every explicit local change (not after server adoption). */
    var onPreferencesChanged: ((ReaderPreferences) -> Unit)? = null

    companion object {
        private fun systemLanguages(): List<String> {
            val locales = android.content.res.Resources.getSystem().configuration.locales
            return (0 until locales.size()).map { locales[it].toLanguageTag() }
        }
        fun suggestedLanguage(preferred: List<String>): String {
            val supported = com.hadithly.app.core.data.SupportedLanguages.all.map { it.first }
            for (tag in preferred) {
                val canonical = LocaleFallback.canonicalizeLocaleTag(tag) ?: continue
                if (canonical in supported) return canonical
                val base = canonical.substringBefore('-')
                supported.firstOrNull { it.substringBefore('-') == base }?.let { return it }
            }
            return "en"
        }
        private const val AUTOMATIC_KEY = "reader.automaticTranslation.v1"

        internal fun effectiveAutomaticChoice(
            audienceKnown: Boolean,
            explicitChoice: Boolean?
        ): Boolean? = if (audienceKnown) explicitChoice ?: true else null
        private const val PUBLISHER_EXPLANATIONS_KEY = "reader.publisherExplanations.local.v1"
        const val STORE_KEY = "reader.preferences.v1"
        const val TYPOGRAPHY_KEY = "reader.typography.v1"
        const val TRANSLATION_WORD_SPACING_KEY = "reader.translationWordSpacing.v1"
        const val TRANSLATION_JUSTIFIED_KEY = "reader.translationJustified.v1"
        const val ARABIC_JUSTIFIED_KEY = "reader.arabicJustified.v1"
        const val ARABIC_WORD_SPACING_KEY = "reader.arabicWordSpacing.v1"
        const val TRANSLATION_TRACKING_KEY = "reader.translationTracking.v1"
        const val TRANSLATION_MARGIN_KEY = "reader.translationMargin.v1"
        const val ARABIC_MARGIN_KEY = "reader.arabicMargin.v1"
        const val READER_STYLE_KEY = "reader.style.local.v1"
        const val LEGACY_LANGUAGE_KEY = "user.preferredLanguage"
        const val LEGACY_ARABIC_FONT_SIZE_KEY = "reader.arabicFontSize"

        /**
         * One-time migration: an existing v1 payload wins (a later explicit
         * choice is never reset); otherwise both locales seed from the legacy
         * translation-language setting. With neither source, defaults to en/en.
         */
        fun migrate(
            storedJson: String?,
            legacyLanguage: String?,
            legacyArabicFontSize: Float? = null,
        ): MigrationResult {
            if (storedJson != null) {
                runCatching {
                    val stored = storeJson.parseToJsonElement(storedJson) as JsonObject
                    val legacyTheme = stored["theme"]
                    val migrated = if (legacyTheme != null && "appTheme" !in stored) {
                        JsonObject(stored + mapOf(
                            "schemaVersion" to JsonPrimitive(ReaderPreferences.SCHEMA_VERSION),
                            "appTheme" to legacyTheme,
                            "readerTheme" to legacyTheme,
                        ))
                    } else stored
                    storeJson.decodeFromJsonElement<ReaderPreferences>(migrated)
                }
                    .getOrNull()
                    ?.let { stored ->
                        return MigrationResult(
                            preferences = stored.copy(schemaVersion = ReaderPreferences.SCHEMA_VERSION),
                            seededFromLegacy = false,
                        )
                    }
            }
            val canonical = legacyLanguage?.let { LocaleFallback.canonicalizeLocaleTag(it) }
            if (canonical != null) {
                var seeded = ReaderPreferences(
                    uiLocale = canonical,
                    translationLocale = canonical,
                )
                if (legacyArabicFontSize != null) {
                    seeded = seeded.copy(
                        arabicFontSize = legacyArabicFontSize
                            .coerceIn(ReaderPreferences.MIN_ARABIC_FONT_SIZE, ReaderPreferences.MAX_ARABIC_FONT_SIZE),
                    )
                }
                return MigrationResult(preferences = seeded, seededFromLegacy = true)
            }
            return MigrationResult(preferences = ReaderPreferences(), seededFromLegacy = false)
        }
    }

    // Mutations

    fun setUILocale(code: String) {
        val canonical = LocaleFallback.canonicalizeLocaleTag(code) ?: return
        update { it.copy(uiLocale = canonical) }
    }

    internal fun effectiveAutomaticTranslationChoice(): Boolean? = effectiveAutomaticChoice(
        automaticTranslationAudienceKnown(),
        if (prefs.contains(AUTOMATIC_KEY)) prefs.getBoolean(AUTOMATIC_KEY, false) else null
    )

    internal fun refreshAutomaticTranslationAudience() {
        _preferences.value =
            _preferences.value.copy(
                automaticTranslationChoice = effectiveAutomaticTranslationChoice()
            )
    }

    fun setAutomaticTranslation(enabled: Boolean) {
        if (!automaticTranslationAudienceKnown()) return
        prefs.edit().putBoolean(AUTOMATIC_KEY, enabled).apply()
        refreshAutomaticTranslationAudience()
    }

    fun setShowPublisherExplanations(enabled: Boolean) {
        if (_preferences.value.showPublisherExplanations == enabled) return
        prefs.edit().putBoolean(PUBLISHER_EXPLANATIONS_KEY, enabled).apply()
        _preferences.value = _preferences.value.copy(showPublisherExplanations = enabled)
    }

    fun setTranslationLocale(code: String) {
        val canonical = LocaleFallback.canonicalizeLocaleTag(code) ?: return
        update { it.copy(translationLocale = canonical) }
        writeLegacyLanguage(canonical)
    }

    private val _readingProfileRevision = MutableStateFlow(0)
    internal val readingProfileRevision: StateFlow<Int> = _readingProfileRevision

    internal fun readingProfile(workId: String, subject: String?): UnifiedReadingProfile =
        prefs.getString(unifiedReadingKey(workId, subject), null)?.let {
            runCatching { storeJson.decodeFromString<UnifiedReadingProfile>(it) }.getOrNull()
        } ?: UnifiedReadingProfile()

    internal fun setReadingProfile(
        workId: String,
        subject: String?,
        profile: UnifiedReadingProfile
    ) {
        prefs.edit().putString(
            unifiedReadingKey(workId, subject),
            storeJson.encodeToString(UnifiedReadingProfile.serializer(), profile)
        ).apply()
        _readingProfileRevision.value += 1
    }

    private fun unifiedReadingKey(workId: String, subject: String?): String {
        val scope = subject?.let {
            java.security.MessageDigest.getInstance("SHA-256").digest(it.toByteArray())
                .joinToString("") { byte -> "%02x".format(byte.toInt() and 0xff) }
        } ?: "guest"
        return "reader.unifiedProfile.v1.$scope.$workId"
    }

    fun setReadingDirection(direction: ReadingDirection) =
        update { it.copy(readingDirection = direction) }

    fun setTheme(theme: ReaderTheme) = update {
        it.copy(appTheme = theme, readerTheme = if (it.usesSeparateReaderTheme) it.readerTheme else theme)
    }
    fun setSeparateReaderTheme(enabled: Boolean) = update { it.copy(usesSeparateReaderTheme = enabled) }
    fun setReaderTheme(theme: ReaderTheme) = update { it.copy(readerTheme = theme) }
    fun setReaderPreset(preset: ReaderPreset) {
        val current = _preferences.value
        if (current.readerStyle?.preset == preset && current.readerStyle.presetSelected) {
            if (!current.usesSeparateReaderTheme) update { it.copy(readerTheme = it.appTheme, usesSeparateReaderTheme = true) }
            return
        }
        val effectiveTheme = if (current.usesSeparateReaderTheme) current.readerTheme else current.appTheme
        val appearance = current.readerStyle?.appearance ?: when (effectiveTheme) {
            ReaderTheme.DARK -> ReaderAppearance.DARK
            ReaderTheme.LIGHT, ReaderTheme.PAPER -> ReaderAppearance.LIGHT
            ReaderTheme.SYSTEM -> ReaderAppearance.DEVICE
        }
        update {
            it.copy(
                usesSeparateReaderTheme = true,
                readerTheme = preset.legacyTheme,
                arabicFont = preset.arabic,
                translationFont = preset.translation,
                readerStyle = ReaderStyle(preset, appearance, preset.legacyTheme),
            )
        }
    }

    fun setReaderAppearance(appearance: ReaderAppearance) {
        val current = _preferences.value
        val effectiveTheme = if (current.usesSeparateReaderTheme) current.readerTheme else current.appTheme
        val style = current.readerStyle ?: ReaderStyle(
            if (effectiveTheme == ReaderTheme.PAPER) ReaderPreset.PAPER else ReaderPreset.ORIGINAL,
            appearance,
            effectiveTheme,
            presetSelected = false,
        )
        val next = current.copy(readerStyle = style.copy(appearance = appearance))
        if (next == current) return
        _preferences.value = next
        persist()
    }
    fun setTranslationFontSize(size: Float) = update {
        it.copy(translationFontSize = size.coerceIn(14f, 22f))
    }
    fun setTranslationFont(font: TranslationFont) = update { it.copy(translationFont = font) }
    fun setTranslationType(font: TranslationFont, size: Float, bold: Boolean = _preferences.value.typography.translationBold, spacing: Int = _preferences.value.typography.translationSpacing, margin: Int = _preferences.value.typography.translationMargin, tracking: Int = _preferences.value.typography.translationTracking, wordSpacing: Int = _preferences.value.typography.translationWordSpacing, justified: Boolean = _preferences.value.typography.translationJustified) = updateType {
        it.copy(
            translationFont = font,
            translationFontSize = size.coerceIn(14f, 22f),
            typography = it.typography.copy(translationBold = bold, translationSpacing = spacing, translationMargin = margin, translationTracking = tracking, translationWordSpacing = wordSpacing, translationJustified = justified).normalized(),
        )
    }

    fun stepVisibleTextSize(larger: Boolean) = update {
        it.copy(
            arabicFontSize = if (!it.arabicVisible) it.arabicFontSize else if (larger) ArabicTypeSize.stepUp(it.arabicFontSize) else ArabicTypeSize.stepDown(it.arabicFontSize),
            translationFontSize = if (it.translationVisible) (it.translationFontSize + if (larger) 2f else -2f).coerceIn(14f, 22f) else it.translationFontSize,
        )
    }

    fun setArabicFont(font: ArabicFont) = update { it.copy(arabicFont = font) }
    fun setArabicType(font: ArabicFont, size: Float, bold: Boolean = _preferences.value.typography.arabicBold, spacing: Int = _preferences.value.typography.arabicSpacing, margin: Int = _preferences.value.typography.arabicMargin, justified: Boolean = _preferences.value.typography.arabicJustified, wordSpacing: Int = _preferences.value.typography.arabicWordSpacing) = updateType {
        it.copy(
            arabicFont = font,
            arabicFontSize = size.coerceIn(ReaderPreferences.MIN_ARABIC_FONT_SIZE, ReaderPreferences.MAX_ARABIC_FONT_SIZE),
            typography = it.typography.copy(arabicBold = bold, arabicSpacing = spacing, arabicMargin = margin, arabicJustified = justified, arabicWordSpacing = wordSpacing).normalized(),
        )
    }

    fun setArabicFontSize(size: Float) = update {
        it.copy(
            arabicFontSize = size.coerceIn(
                ReaderPreferences.MIN_ARABIC_FONT_SIZE,
                ReaderPreferences.MAX_ARABIC_FONT_SIZE,
            ),
        )
    }

    /**
     * Rejects the all-hidden state: returns false without a preference
     * update when both layers would be hidden.
     */
    fun setVisibility(arabic: Boolean? = null, translation: Boolean? = null): Boolean {
        val current = _preferences.value
        val nextArabic = arabic ?: current.arabicVisible
        val nextTranslation = translation ?: current.translationVisible
        if (!nextArabic && !nextTranslation) return false
        update { it.copy(arabicVisible = nextArabic, translationVisible = nextTranslation) }
        return true
    }

    /**
     * Adopts server-side preferences only when they are newer than the local
     * state (last-write-wins by updatedAt). Does not re-emit
     * onPreferencesChanged (no sync loop).
     */
    fun adoptServer(incoming: ReaderPreferences, preserveTranslationFont: Boolean = false) {
        val merged = incoming.copy(
            automaticTranslationChoice = _preferences.value.automaticTranslationChoice,
            showPublisherExplanations = _preferences.value.showPublisherExplanations,
            translationFont = if (preserveTranslationFont || _preferences.value.translationFont.isDeviceOnly) _preferences.value.translationFont else incoming.translationFont,
            typography = _preferences.value.typography,
            readerStyle = _preferences.value.readerStyle?.takeIf {
                it.projectedTheme == if (incoming.usesSeparateReaderTheme) incoming.readerTheme else incoming.appTheme
            },
        )
        val validated = runCatching { ReaderPreferencesValidator.validated(merged) }.getOrNull() ?: return
        if (validated.updatedAt <= _preferences.value.updatedAt) return
        _preferences.value = validated
        persist()
        writeLegacyLanguage(validated.translationLocale)
    }

    // Internals

    private fun load(target: SharedPreferences): ReaderPreferences {
        val storedJson = target.getString(STORE_KEY, null)
        val legacyLanguage = target.getString(LEGACY_LANGUAGE_KEY, null)
        val legacySize = if (target.contains(LEGACY_ARABIC_FONT_SIZE_KEY)) {
            target.getFloat(LEGACY_ARABIC_FONT_SIZE_KEY, 26f)
        } else {
            null
        }
        val result = migrate(storedJson, legacyLanguage, legacySize)
        val localTypography = (
            target.getString(TYPOGRAPHY_KEY, null)?.let {
                runCatching {
                    storeJson.decodeFromString(ReaderTypography.serializer(), it).normalized()
                }.getOrNull()
            } ?: ReaderTypography()
            ).copy(
            translationMargin = target.getInt(TRANSLATION_MARGIN_KEY, 0),
            translationTracking = target.getInt(TRANSLATION_TRACKING_KEY, 0),
            translationWordSpacing = target.getInt(TRANSLATION_WORD_SPACING_KEY, 0),
            translationJustified = target.getBoolean(TRANSLATION_JUSTIFIED_KEY, false),
            arabicJustified = target.getBoolean(ARABIC_JUSTIFIED_KEY, false),
            arabicWordSpacing = target.getInt(ARABIC_WORD_SPACING_KEY, 0),
            arabicMargin = target.getInt(ARABIC_MARGIN_KEY, 0)
        ).normalized()
        val localStyle = target.getString(READER_STYLE_KEY, null)?.let {
            runCatching { storeJson.decodeFromString(ReaderStyle.serializer(), it) }.getOrNull()
        }
        val initial = (
            if (storedJson == null && legacyLanguage == null) {
                val suggested = suggestedLanguage(preferredLanguages)
                result.preferences.copy(
                    uiLocale = suggested,
                    translationLocale = suggested,
                    appTheme = ReaderTheme.DARK,
                    readerTheme = ReaderTheme.DARK
                )
            } else {
                result.preferences
            }
            ).let { loaded ->
            val effectiveTheme = if (loaded.usesSeparateReaderTheme) loaded.readerTheme else loaded.appTheme
            loaded.copy(
                automaticTranslationChoice = null,
                typography = localTypography,
                showPublisherExplanations = target.getBoolean(PUBLISHER_EXPLANATIONS_KEY, true),
                readerStyle = localStyle?.takeIf { it.projectedTheme == effectiveTheme }
            )
        }
        target.edit().putString(STORE_KEY, storeJson.encodeToString(initial)).apply()
        return initial
    }

    private fun updateType(mutate: (ReaderPreferences) -> ReaderPreferences) {
        val current = _preferences.value
        val edited = mutate(current)
        val syncedChanged = edited.copy(typography = current.typography) != current
        val next = if (syncedChanged) edited.copy(updatedAt = System.currentTimeMillis().toDouble()) else edited
        val validated = runCatching { ReaderPreferencesValidator.validated(next) }.getOrNull() ?: return
        if (validated == current) return
        prefs.edit()
            .putString(STORE_KEY, storeJson.encodeToString(validated))
            .putString(TYPOGRAPHY_KEY, storeJson.encodeToString(validated.typography))
            .putInt(TRANSLATION_MARGIN_KEY, validated.typography.translationMargin)
            .putInt(TRANSLATION_TRACKING_KEY, validated.typography.translationTracking)
            .putInt(TRANSLATION_WORD_SPACING_KEY, validated.typography.translationWordSpacing)
            .putBoolean(TRANSLATION_JUSTIFIED_KEY, validated.typography.translationJustified)
            .putBoolean(ARABIC_JUSTIFIED_KEY, validated.typography.arabicJustified)
            .putInt(ARABIC_WORD_SPACING_KEY, validated.typography.arabicWordSpacing)
            .putInt(ARABIC_MARGIN_KEY, validated.typography.arabicMargin)
            .apply()
        _preferences.value = validated
        if (syncedChanged) onPreferencesChanged?.invoke(validated)
    }

    private fun update(mutate: (ReaderPreferences) -> ReaderPreferences) {
        val edited = mutate(_preferences.value)
        val effectiveTheme = if (edited.usesSeparateReaderTheme) edited.readerTheme else edited.appTheme
        val next = edited.copy(readerStyle = edited.readerStyle?.takeIf { it.projectedTheme == effectiveTheme })
            .copy(updatedAt = System.currentTimeMillis().toDouble())
        val validated = runCatching { ReaderPreferencesValidator.validated(next) }.getOrElse { return }
        _preferences.value = validated
        persist()
        onPreferencesChanged?.invoke(validated)
    }

    private fun persist() {
        val edit = prefs.edit().putString(STORE_KEY, storeJson.encodeToString(_preferences.value))
        val style = _preferences.value.readerStyle
        if (style == null) edit.remove(READER_STYLE_KEY)
        else edit.putString(READER_STYLE_KEY, storeJson.encodeToString(ReaderStyle.serializer(), style))
        edit.apply()
    }

    private fun writeLegacyLanguage(code: String) {
        prefs.edit().putString(LEGACY_LANGUAGE_KEY, code).apply()
    }
}
