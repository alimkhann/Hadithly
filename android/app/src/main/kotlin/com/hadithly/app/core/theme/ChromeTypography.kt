package com.hadithly.app.core.theme

import android.graphics.Typeface
import android.icu.util.ULocale
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalFontFamilyResolver
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import com.hadithly.app.R
import java.util.Locale

private val PlatformTypography = Typography()

@OptIn(ExperimentalTextApi::class)
private val Sora = FontFamily(
    listOf(
        FontWeight.Normal,
        FontWeight.Medium,
        FontWeight.SemiBold,
        FontWeight.Bold
    ).map { weight ->
        Font(
            resId = R.font.sora_variable,
            weight = weight,
            variationSettings = FontVariation.Settings(FontVariation.weight(weight.weight))
        )
    }
)
private val SoraTypography = PlatformTypography.run {
    copy(
        displayLarge = displayLarge.copy(fontFamily = Sora),
        displayMedium = displayMedium.copy(fontFamily = Sora),
        displaySmall = displaySmall.copy(fontFamily = Sora),
        headlineLarge = headlineLarge.copy(fontFamily = Sora),
        headlineMedium = headlineMedium.copy(fontFamily = Sora),
        headlineSmall = headlineSmall.copy(fontFamily = Sora),
        titleLarge = titleLarge.copy(fontFamily = Sora),
        titleMedium = titleMedium.copy(fontFamily = Sora),
        titleSmall = titleSmall.copy(fontFamily = Sora),
        bodyLarge = bodyLarge.copy(fontFamily = Sora),
        bodyMedium = bodyMedium.copy(fontFamily = Sora),
        bodySmall = bodySmall.copy(fontFamily = Sora),
        labelLarge = labelLarge.copy(fontFamily = Sora),
        labelMedium = labelMedium.copy(fontFamily = Sora),
        labelSmall = labelSmall.copy(fontFamily = Sora)
    )
}

internal fun chromeTypography(locale: Locale): Typography =
    when (ULocale.addLikelySubtags(ULocale.forLocale(locale)).script) {
        "Latn" -> SoraTypography
        else -> PlatformTypography
    }

@Composable
internal fun chromeTypeface(weight: FontWeight): Typeface = LocalFontFamilyResolver.current.resolve(
    MaterialTheme.typography.bodyMedium.fontFamily,
    fontWeight = weight
).value as Typeface
