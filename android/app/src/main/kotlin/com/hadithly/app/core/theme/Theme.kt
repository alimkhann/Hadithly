package com.hadithly.app.core.theme

import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SwitchColors
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.preferences.ReaderPreset

/**
 * Design tokens: near-black canvas, elevated dark surfaces, neutral-white
 * accent. Hierarchy comes from luminance, not hue; emerald survives only as
 * a semantic color (brand mark, grade dots, success states). Mirrors
 * ios/Hadithly/Core/Theme/Theme.swift — keep the two in sync.
 */
object ThemeColors {
    val Background = Color(0xFF0D0D0D)
    val Surface = Color(0xFF1A1A1A)
    val SurfaceElevated = Color(0xFF2A2A2C)

    val TextPrimary = Color(0xFFF2F2F2)
    val TextSecondary = Color(0xFF98989E)

    val Accent = Color(0xFFFFFFFF)
    val AccentSoft = Accent.copy(alpha = 0.15f)

    val Brand = Color(0xFF10B981)
    val ToggleOnDark = Color(0xFF1CA663)
    val ToggleOnLight = Color(0xFF137C45)
}

data class HadithlyColors(
    val background: Color = ThemeColors.Background,
    val surface: Color = ThemeColors.Surface,
    val surfaceElevated: Color = ThemeColors.SurfaceElevated,
    val textPrimary: Color = ThemeColors.TextPrimary,
    val textSecondary: Color = ThemeColors.TextSecondary,
    val accent: Color = ThemeColors.Accent,
    val accentSoft: Color = ThemeColors.AccentSoft,
    val brand: Color = ThemeColors.Brand,
    /**
     * Palette-aware monochrome interactive tint. App chrome uses the white
     * accent; reader palettes override this per surface (dark stays white,
     * light goes near-black, paper goes umber) so selections, links, and
     * buttons keep contrast on every theme.
     */
    val interactive: Color = ThemeColors.Accent,
    val interactiveSoft: Color = ThemeColors.AccentSoft,
    /** Text/icons drawn on top of [interactive] fills. */
    val onInteractive: Color = Color(0xFF000000),
    val divider: Color = ThemeColors.SurfaceElevated,
) {
    val destructive: Color get() = SemanticInk.error.on(background)
    val bookmark: Color get() = SemanticInk.bookmark.on(background)
    val favorite: Color get() = SemanticInk.favorite.on(background)
}

val LocalHadithlyColors = staticCompositionLocalOf { HadithlyColors() }

@Composable
fun ReaderSystemBars(reader: HadithlyColors, app: HadithlyColors) {
    val view = LocalView.current
    val activity = generateSequence(view.context) { context ->
        (context as? android.content.ContextWrapper)?.baseContext
    }.filterIsInstance<ComponentActivity>().firstOrNull()
    fun apply(colors: HadithlyColors) {
        val style = if (colors.background.luminance() < 0.5f) {
            SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        } else {
            SystemBarStyle.light(android.graphics.Color.TRANSPARENT, colors.background.toArgb())
        }
        activity?.enableEdgeToEdge(statusBarStyle = style, navigationBarStyle = style)
    }
    SideEffect { apply(reader) }
    DisposableEffect(activity, app) {
        onDispose { apply(app) }
    }
}

internal fun HadithlyColors.toggleTrack(): Color =
    if (background.luminance() < 0.5f) ThemeColors.ToggleOnDark else ThemeColors.ToggleOnLight

@Composable
internal fun paletteSwitchColors(): SwitchColors {
    val colors = LocalHadithlyColors.current
    return SwitchDefaults.colors(
        checkedTrackColor = colors.toggleTrack(),
        checkedThumbColor = Color.White,
        uncheckedTrackColor = colors.surfaceElevated,
        uncheckedThumbColor = colors.textSecondary,
        uncheckedBorderColor = colors.textSecondary,
    )
}

/**
 * Reader-scoped palettes (R4). The reader honors the F2 `ReaderTheme`
 * preference: System follows the OS appearance; Light, Paper, and Dark are
 * explicit. Mirrors ios/Hadithly/Core/Theme/ReaderPalette.swift.
 */
object ReaderPalettes {
    val light = HadithlyColors(
        background = Color(0xFFFFFFFF),
        surface = Color(0xFFF0F1F4),
        surfaceElevated = Color(0xFFE1E3E9),
        textPrimary = Color(0xFF1C1C1E),
        textSecondary = Color(0xFF60636B),
        divider = Color(0xFFD1D4DC),
        interactive = Color(0xFF1C1C1E),
        interactiveSoft = Color(0xFF1C1C1E).copy(alpha = 0.08f),
        onInteractive = Color(0xFFFFFFFF),
        accent = Color(0xFF1C1C1E),
        accentSoft = Color(0xFF1C1C1E).copy(alpha = 0.08f),
    )

    val paper = HadithlyColors(
        background = Color(0xFFF6EFDF),
        surface = Color(0xFFEFE6D0),
        surfaceElevated = Color(0xFFE5DABE),
        textPrimary = Color(0xFF33301F),
        textSecondary = Color(0xFF645D44),
        divider = Color(0xFFD6C9A4),
        interactive = Color(0xFF33301F),
        interactiveSoft = Color(0xFF33301F).copy(alpha = 0.10f),
        onInteractive = Color(0xFFFFFFFF),
        accent = Color(0xFF33301F),
        accentSoft = Color(0xFF33301F).copy(alpha = 0.10f),
    )

    val dark = HadithlyColors()

    private fun palette(background: Long, surface: Long, elevated: Long, text: Long, secondary: Long, divider: Long, dark: Boolean): HadithlyColors {
        val ink = Color(text)
        return HadithlyColors(
            background = Color(background), surface = Color(surface), surfaceElevated = Color(elevated),
            textPrimary = ink, textSecondary = Color(secondary), divider = Color(divider),
            interactive = ink, interactiveSoft = ink.copy(alpha = if (dark) 0.15f else 0.10f),
            onInteractive = if (dark) Color(background) else Color.White,
            accent = ink, accentSoft = ink.copy(alpha = if (dark) 0.15f else 0.10f),
        )
    }

    private fun preset(preset: ReaderPreset, dark: Boolean): HadithlyColors = when (preset) {
        ReaderPreset.ORIGINAL -> if (dark) this.dark else light
        ReaderPreset.PAPER -> if (!dark) {
            paper
        } else {
            palette(
                0xFF211D17,
                0xFF302A21,
                0xFF40372A,
                0xFFF1E7D2,
                0xFFB8AA90,
                0xFF504638,
                true
            )
        }
        ReaderPreset.QUIET -> if (dark) {
            palette(
                0xFF17211E,
                0xFF24322D,
                0xFF35453D,
                0xFFE2F1E8,
                0xFFA8BBB0,
                0xFF43584C,
                true
            )
        } else {
            palette(
                0xFFEEF3F1,
                0xFFE1EBE6,
                0xFFD1DED6,
                0xFF20352B,
                0xFF4D6457,
                0xFFBCCDC3,
                false
            )
        }
        ReaderPreset.CLASSIC -> if (dark) {
            palette(
                0xFF241F1C,
                0xFF332A24,
                0xFF44382E,
                0xFFF4E8D8,
                0xFFBDAA98,
                0xFF56483C,
                true
            )
        } else {
            palette(
                0xFFF6F1E8,
                0xFFEEE5D8,
                0xFFE2D6C4,
                0xFF36291D,
                0xFF6A5A4A,
                0xFFD1C1AA,
                false
            )
        }
        ReaderPreset.BOLD -> if (dark) {
            palette(
                0xFF1B1A22,
                0xFF292733,
                0xFF3A3745,
                0xFFF0EDF8,
                0xFFB4AEBD,
                0xFF4B4758,
                true
            )
        } else {
            palette(
                0xFFF4F3F5,
                0xFFE9E7EB,
                0xFFDAD6DE,
                0xFF28252E,
                0xFF605B66,
                0xFFCAC4CF,
                false
            )
        }
        ReaderPreset.SERENE -> if (dark) {
            palette(
                0xFF1B2030,
                0xFF282F42,
                0xFF384158,
                0xFFE7EDFA,
                0xFFA9B5CD,
                0xFF48546A,
                true
            )
        } else {
            palette(
                0xFFEDF0F7,
                0xFFE1E7F3,
                0xFFD3DAE9,
                0xFF273247,
                0xFF515F77,
                0xFFB9C4D6,
                false
            )
        }
    }

    fun resolved(style: com.hadithly.app.core.preferences.ReaderStyle?, legacy: com.hadithly.app.core.preferences.ReaderTheme, systemDark: Boolean, surroundings: ReaderSurroundings): HadithlyColors {
        if (style == null) return resolved(legacy, systemDark)
        val dark = when (style.appearance) {
            com.hadithly.app.core.preferences.ReaderAppearance.LIGHT -> false
            com.hadithly.app.core.preferences.ReaderAppearance.DARK -> true
            com.hadithly.app.core.preferences.ReaderAppearance.DEVICE -> systemDark
            com.hadithly.app.core.preferences.ReaderAppearance.SURROUNDINGS -> surroundings.dark ?: systemDark
        }
        return preset(style.preset, dark)
    }

    /** Resolves the stored preference against the current OS appearance. */
    fun resolved(theme: com.hadithly.app.core.preferences.ReaderTheme, systemDark: Boolean): HadithlyColors =
        when (theme) {
            com.hadithly.app.core.preferences.ReaderTheme.SYSTEM -> if (systemDark) dark else light
            com.hadithly.app.core.preferences.ReaderTheme.LIGHT -> light
            com.hadithly.app.core.preferences.ReaderTheme.PAPER -> paper
            com.hadithly.app.core.preferences.ReaderTheme.DARK -> dark
        }
}

/**
 * The app's vertical rhythm. Auth screens and onboarding standardize on
 * these steps so pages share one consistent spacing scale.
 */
object Spacing {
    val xs = 4.dp
    val sm = 8.dp
    val md = 12.dp
    val lg = 16.dp
    val xl = 24.dp
    val xxl = 32.dp
}

/** Native controls share every surface role with the app/reader palette. */
internal fun nativeColorScheme(colors: HadithlyColors, dark: Boolean): androidx.compose.material3.ColorScheme {
    val base = if (dark) darkColorScheme() else lightColorScheme()
    return base.copy(
        primary = colors.interactive, onPrimary = colors.onInteractive,
        primaryContainer = colors.interactiveSoft, onPrimaryContainer = colors.textPrimary,
        secondary = colors.interactive, onSecondary = colors.onInteractive,
        secondaryContainer = colors.surfaceElevated, onSecondaryContainer = colors.textPrimary,
        tertiary = colors.interactive, onTertiary = colors.onInteractive,
        tertiaryContainer = colors.surfaceElevated, onTertiaryContainer = colors.textPrimary,
        background = colors.background, onBackground = colors.textPrimary,
        surface = colors.surface, onSurface = colors.textPrimary,
        surfaceVariant = colors.surfaceElevated, onSurfaceVariant = colors.textSecondary,
        surfaceDim = colors.surfaceElevated, surfaceBright = colors.background,
        surfaceContainerLowest = colors.background,
        surfaceContainerLow = colors.surface, surfaceContainer = colors.surface,
        surfaceContainerHigh = colors.surfaceElevated, surfaceContainerHighest = colors.surfaceElevated,
        surfaceTint = Color.Transparent,
        inverseSurface = colors.textPrimary, inverseOnSurface = colors.background, inversePrimary = colors.onInteractive,
        outline = colors.divider, outlineVariant = colors.divider,
        error = colors.destructive, onError = colors.background,
        errorContainer = colors.surfaceElevated,
        onErrorContainer = SemanticInk.error.on(colors.surfaceElevated)
    )
}

@Composable
fun HadithlyTheme(
    theme: com.hadithly.app.core.preferences.ReaderTheme = com.hadithly.app.core.preferences.ReaderTheme.SYSTEM,
    content: @Composable () -> Unit,
) {
    val systemDark = isSystemInDarkTheme()
    val locale = LocalConfiguration.current.locales[0]
    val typography = remember(locale) { chromeTypography(locale) }
    val colors = ReaderPalettes.resolved(theme, systemDark)
    val dark = when (theme) {
        com.hadithly.app.core.preferences.ReaderTheme.SYSTEM -> systemDark
        com.hadithly.app.core.preferences.ReaderTheme.DARK -> true
        com.hadithly.app.core.preferences.ReaderTheme.LIGHT,
        com.hadithly.app.core.preferences.ReaderTheme.PAPER -> false
    }
    val view = LocalView.current
    SideEffect {
        val activity = generateSequence(view.context) { context ->
            (context as? android.content.ContextWrapper)?.baseContext
        }.filterIsInstance<ComponentActivity>().firstOrNull() ?: return@SideEffect
        val barStyle = if (dark) {
            SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        } else {
            SystemBarStyle.light(android.graphics.Color.TRANSPARENT, colors.background.toArgb())
        }
        activity.enableEdgeToEdge(statusBarStyle = barStyle, navigationBarStyle = barStyle)
    }
    androidx.compose.runtime.CompositionLocalProvider(LocalHadithlyColors provides colors) {
        MaterialTheme(
            colorScheme = nativeColorScheme(colors, dark),
            typography = typography,
            content = content
        )
    }
}
