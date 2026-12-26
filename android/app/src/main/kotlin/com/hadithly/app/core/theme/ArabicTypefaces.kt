package com.hadithly.app.core.theme

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.TextUnitType
import androidx.compose.ui.unit.sp
import com.hadithly.app.R
import com.hadithly.app.core.preferences.ArabicFont
import com.hadithly.app.core.preferences.TranslationFont

/**
 * Licensed Arabic faces (R4). Binaries live in res/font with the OFL license
 * text in assets/font-licenses; records in docs/FONT_LICENSES.md. The system
 * fallback keeps the preference contract safe when a face is unavailable.
 */
object ArabicTypefaces {
    val amiri = FontFamily(Font(R.font.amiri_regular))
    val scheherazadeNew = FontFamily(Font(R.font.scheherazade_new_regular))
    val notoNaskhArabic = FontFamily(Font(R.font.noto_naskh_arabic_regular))
    val system = FontFamily.Default

    /** Compact, comfortable baselines for fully vocalized Arabic. */
    fun readerLineHeight(fontSize: Float, spacing: Int = 0): TextUnit =
        (fontSize * (1f + 0.52f * (1f + spacing / 100f))).sp

    fun forFont(font: ArabicFont): FontFamily = when (font) {
        ArabicFont.SYSTEM -> system
        ArabicFont.AMIRI -> amiri
        ArabicFont.SCHEHERAZADE_NEW -> scheherazadeNew
        ArabicFont.NOTO_NASKH_ARABIC -> notoNaskhArabic
    }
}

object TranslationTypefaces {
    private val literata = FontFamily(Font(R.font.literata_regular))
    private val notoSans = FontFamily(Font(R.font.noto_sans_regular))

    fun forFont(font: TranslationFont): FontFamily = when (font) {
        TranslationFont.SYSTEM -> FontFamily.Default
        TranslationFont.LITERATA -> literata
        TranslationFont.NOTO_SANS -> notoSans
        TranslationFont.SYSTEM_SERIF -> FontFamily.Serif
        TranslationFont.MONOSPACE -> FontFamily.Monospace
    }
}

internal fun translationLetterSpacing(inherited: TextUnit, fontSize: Float, tracking: Int): TextUnit {
    if (tracking == 0) return TextUnit.Unspecified
    val base = when (inherited.type) {
        TextUnitType.Sp -> inherited.value
        TextUnitType.Em -> inherited.value * fontSize
        else -> 0f
    }
    return (base + tracking / 10f).sp
}

internal fun readerWordSpacedText(text: String, inherited: TextUnit, fontSize: Float, tracking: Int, wordSpacing: Int): AnnotatedString {
    if (wordSpacing == 0) return AnnotatedString(text)
    val spacing = translationLetterSpacing(inherited, fontSize, tracking + wordSpacing)
    return buildAnnotatedString {
        append(text)
        text.forEachIndexed { index, character ->
            if (character == ' ' || character == '\u00a0' || character == '\u202f') addStyle(SpanStyle(letterSpacing = spacing), index, index + 1)
        }
    }
}
