package com.hadithly.app.features.settings

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.hadithly.app.BuildConfig
import com.hadithly.app.R
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.ArabicTypefaces
import com.hadithly.app.core.theme.ReaderPalettes
import com.hadithly.app.core.theme.ReaderSurroundings
import com.hadithly.app.core.theme.Scenery
import com.hadithly.app.core.theme.SemanticInk
import com.hadithly.app.core.theme.TranslationTypefaces
import com.hadithly.app.core.theme.WadiBackdropProfile
import com.hadithly.app.core.theme.readerWordSpacedText
import com.hadithly.app.core.theme.translationLetterSpacing
import com.hadithly.app.features.main.rememberApp
import java.net.URI
import java.text.NumberFormat
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive

/** A bounded, reviewed presentation fixture. Never passed to reading, sync, quota or AI flows. */
@Serializable
internal data class ReaderAppearanceExample(
    val canonicalId: String,
    val collectionSlug: String,
    val hadithNumber: JsonPrimitive,
    val arabic: String,
    val source: Source,
    val translations: Map<String, Translation>
) {
    @Serializable
    data class Source(
        val publisher: String,
        val edition: String,
        val url: String,
        val licenseScope: String
    )

    @Serializable
    data class Translation(
        val text: String,
        val kind: String,
        val publisher: String? = null,
        val url: String? = null
    ) {
        val sourceMarker: String get() = when {
            kind == "ai" -> "AI"
            kind == "source" -> publisher?.let {
                com.hadithly.app.features.reader.publisherProvenanceMark(it)
            }.orEmpty()
            else -> ""
        }
    }

    fun translation(locale: String): Translation? =
        LocaleFallback.canonicalizeLocaleTag(locale)?.let(translations::get)
            ?.takeIf {
                it.text.isNotBlank() && (
                    it.kind == "ai" ||
                        it.kind == "source" && !it.publisher.isNullOrBlank() && isSourceURL(it.url)
                    )
            }

    companion object {
        private val parser = Json { ignoreUnknownKeys = true }
        private const val CANONICAL_FIRST =
            "fawaz-fc6ca3ef2fb5a723054895cc3fad084a6ab4cffff26cf392963648c6c4ae088b"
        private fun isSourceURL(value: String?): Boolean = runCatching {
            val url = URI(requireNotNull(value))
            url.scheme == "https" && !url.host.isNullOrBlank() && url.userInfo == null
        }.getOrDefault(false)

        internal fun parse(data: String): ReaderAppearanceExample? = runCatching {
            require(data.length <= 160_000)
            parser.decodeFromString<ReaderAppearanceExample>(data).also {
                require(
                    it.collectionSlug == "fawaz-ara-bukhari" && it.hadithNumber.content == "1" &&
                        it.canonicalId == CANONICAL_FIRST && it.arabic.isNotBlank() &&
                        it.source.publisher == "Fawaz Hadith API" &&
                        it.source.edition.isNotBlank() &&
                        it.source.licenseScope.isNotBlank() && isSourceURL(it.source.url)
                )
            }
        }.getOrNull()

        internal fun load(context: Context): ReaderAppearanceExample? {
            // Owner-local temporary content is never a release payload.
            if (!BuildConfig.DEBUG) return null
            return runCatching {
                context.assets.open("reader_appearance_bukhari.json").bufferedReader().use {
                    parse(it.readText())
                }
            }.getOrNull()
        }
    }
}

@Composable
internal fun AppearanceReaderHandset(theme: ReaderTheme, scenery: Scenery) {
    val app = rememberApp()
    val context = LocalContext.current.applicationContext
    val prefs by app.preferences.preferences.collectAsStateWithLifecycle()
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val profileRevision by app.preferences.readingProfileRevision.collectAsStateWithLifecycle()
    val subject = currentLibrarySession()?.takeIf { it.id == session?.id }?.subject
    val profile =
        remember(subject, profileRevision) { app.preferences.readingProfile("bukhari", subject) }
    val locale = profile.language ?: prefs.translationLocale
    val example by produceState<ReaderAppearanceExample?>(null, context) {
        value = withContext(Dispatchers.IO) { ReaderAppearanceExample.load(context) }
    }
    val showArabic = locale == "ar" || (profile.arabicVisible ?: prefs.arabicVisible)
    val showTranslation = locale != "ar" && (profile.translationVisible ?: prefs.translationVisible)
    val translation = example?.translation(locale)?.takeIf { showTranslation }
    val translatedSource = when (translation?.kind) {
        "ai" -> nativeText("AI translation")
        "source" -> translation.publisher
        else -> null
    }
    val palette = ReaderPalettes.resolved(
        prefs.readerStyle?.takeIf {
            prefs.usesSeparateReaderTheme &&
                it.projectedTheme == theme
        },
        theme,
        isSystemInDarkTheme(),
        ReaderSurroundings()
    )
    val title = "Sahih al-Bukhari"
    val number = NumberFormat.getIntegerInstance(Locale.forLanguageTag(prefs.uiLocale)).format(1)
    val description = listOfNotNull(
        scenery.scene.title,
        title,
        nativeText("Page %1\$@", number),
        example?.source?.publisher,
        translatedSource
    ).joinToString(", ")
    CroppedAppearanceHandset(
        "settings.appearance.reader.phonePreview",
        palette,
        scenery,
        WadiBackdropProfile.Reader,
        description
    ) {
            _,
            scale
        ->
        // Real typography scaled to handset width; full text remains unmodified in
        // the fixture and the finite editorial viewport is visibly cropped.
        val mini = scale * .64f
        val arSize = prefs.arabicFontSize * mini
        val trSize = prefs.translationFontSize * mini
        Column(
            Modifier.fillMaxWidth().padding(
                top = 27.dp * scale,
                start = 12.dp * scale,
                end =
                12.dp * scale
            ),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(5.dp * scale)
        ) {
            Text(
                nativeText("Volume %lld", 1),
                color = palette.textSecondary,
                fontSize = (9f * scale).sp,
                lineHeight = (11f * scale).sp,
                fontWeight = FontWeight.Medium
            )
            Text(
                title,
                color = palette.textPrimary,
                fontSize = (15f * scale).sp,
                lineHeight = (
                    18f *
                        scale
                    ).sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp * scale)
            ) {
                for (label in listOf(
                    nativeText("page"),
                    stringResource(R.string.reader_volume_pill_suffix)
                )) {
                    Box(
                        Modifier.weight(1f).height(25.dp * scale)
                            .background(palette.textPrimary.copy(alpha = .11f), CircleShape)
                            .border(.5.dp, palette.textPrimary.copy(alpha = .22f), CircleShape),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            number + " " + label,
                            color = palette.textPrimary,
                            fontSize = (10f * scale).sp,
                            lineHeight = (12f * scale).sp,
                            maxLines = 1
                        )
                    }
                }
            }
            Spacer(Modifier.height(9.dp * scale))
            val item = example
            if (item == null) {
                Text(
                    stringResource(R.string.reader_opening_empty_page),
                    color = palette.textSecondary,
                    textAlign = TextAlign.Center,
                    fontSize = (10f * scale).sp,
                    lineHeight = (
                        14f *
                            scale
                        ).sp
                )
            } else {
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp * scale)
                ) {
                    // The fixture does not claim a hadith-specific grade; use the same neutral dot as Reader.
                    Box(
                        Modifier.size(
                            5.dp * scale
                        ).background(SemanticInk.unverified.on(palette.background), CircleShape)
                    )
                    Text(
                        title + " · " + number,
                        color = palette.textPrimary,
                        modifier = Modifier.weight(1f),
                        fontSize = (10f * scale).sp,
                        lineHeight = (12f * scale).sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    val marker = translation?.sourceMarker ?: item.source.publisher
                        .takeIf {
                            showArabic
                        }?.let { com.hadithly.app.features.reader.publisherProvenanceMark(it) }
                    if (!marker.isNullOrEmpty()) {
                        Text(
                            marker,
                            color = palette.textSecondary,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = (8f * scale).sp,
                            lineHeight = (10f * scale).sp
                        )
                    }
                }
                if (showArabic) {
                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                        Text(
                            readerWordSpacedText(
                                item.arabic,
                                0.sp,
                                arSize,
                                0,
                                prefs.typography.arabicWordSpacing
                            ),
                            color = palette.textPrimary,
                            fontFamily = ArabicTypefaces.forFont(
                                prefs.arabicFont
                            ),
                            fontWeight =
                            if (prefs.typography.arabicBold) {
                                FontWeight.Bold
                            } else {
                                FontWeight.Medium
                            },
                            fontSize = arSize.sp,
                            lineHeight = (
                                arSize +
                                    arSize * .75f * (1f + prefs.typography.arabicSpacing / 100f)
                                ).sp,
                            textAlign =
                            if (prefs.typography.arabicJustified) {
                                TextAlign.Justify
                            } else {
                                TextAlign.Start
                            },
                            modifier = Modifier.fillMaxWidth().padding(
                                horizontal =
                                prefs.typography.arabicMargin.dp * mini
                            ),
                            maxLines = if (showTranslation) 5 else 12,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
                if (showTranslation) {
                    if (translation != null) {
                        CompositionLocalProvider(
                            LocalLayoutDirection provides
                                if (LocaleFallback.isRTL(
                                        locale
                                    )
                                ) {
                                    LayoutDirection.Rtl
                                } else {
                                    LayoutDirection.Ltr
                                }
                        ) {
                            Text(
                                readerWordSpacedText(
                                    translation.text.replace("\\n", "\n"),
                                    0.sp,
                                    trSize,
                                    prefs.typography.translationTracking,
                                    prefs.typography.translationWordSpacing
                                ),
                                color = palette.textPrimary.copy(alpha = .92f),
                                fontFamily = TranslationTypefaces.forFont(prefs.translationFont),
                                fontWeight =
                                if (prefs.typography.translationBold) {
                                    FontWeight.Bold
                                } else {
                                    FontWeight.Normal
                                },
                                fontSize = trSize.sp,
                                lineHeight = (
                                    trSize +
                                        7f * mini *
                                        (1f + prefs.typography.translationSpacing / 100f)
                                    ).sp,
                                letterSpacing = translationLetterSpacing(
                                    0.sp,
                                    trSize,
                                    prefs.typography.translationTracking
                                ),
                                textAlign =
                                if (prefs.typography.translationJustified) {
                                    TextAlign.Justify
                                } else {
                                    TextAlign.Start
                                },
                                modifier = Modifier.fillMaxWidth().padding(
                                    horizontal =
                                    prefs.typography.translationMargin.dp * mini
                                ),
                                maxLines = if (showArabic) 8 else 17,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    } else {
                        Text(
                            nativeText("Translation temporarily unavailable"),
                            color = palette.textSecondary,
                            fontSize = (9f * scale).sp,
                            lineHeight = (12f * scale).sp,
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                }
            }
        }
    }
}
