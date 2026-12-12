import SwiftUI

/// Resolved reader color palette (R4). The reader honors the F2 `ReaderTheme`
/// preference: System follows the OS appearance, Light, Paper, and Dark are
/// explicit. Accent, bookmark, favorite, and destructive stay shared tokens.
struct ReaderPalette: Equatable {
    let isDark: Bool
    let background: Color
    let surface: Color
    let surfaceElevated: Color
    let textPrimary: Color
    let textSecondary: Color
    let divider: Color
    /// Monochrome interactive tint with guaranteed contrast on this palette's
    /// surfaces: white on dark, near-black on light, umber on paper.
    let interactive: Color
    let interactiveSoft: Color
    /// Text/icons drawn on top of `interactive` fills.
    let onInteractive: Color

    var bookmark: Color { Color(hex: isDark ? "F59E0B" : "B45309") }
    var favorite: Color { Color(hex: isDark ? "F472B6" : "BE185D") }
    var destructive: Color { Color(hex: isDark ? "FCA5A5" : "991B1B") }

    static let dark = ReaderPalette(
        isDark: true,
        background: Color(hex: "0D0D0D"),
        surface: Color(hex: "1A1A1A"),
        surfaceElevated: Color(hex: "2A2A2C"),
        textPrimary: Color(hex: "F2F2F2"),
        textSecondary: Color(hex: "98989E"),
        divider: Color(hex: "2A2A2C"),
        interactive: Color(hex: "FFFFFF"),
        interactiveSoft: Color(hex: "FFFFFF").opacity(0.15),
        onInteractive: Color(hex: "000000")
    )

    static let light = ReaderPalette(
        isDark: false,
        background: Color(hex: "FFFFFF"),
        surface: Color(hex: "F0F1F4"),
        surfaceElevated: Color(hex: "E1E3E9"),
        textPrimary: Color(hex: "1C1C1E"),
        textSecondary: Color(hex: "60636B"),
        divider: Color(hex: "D1D4DC"),
        interactive: Color(hex: "1C1C1E"),
        interactiveSoft: Color(hex: "1C1C1E").opacity(0.08),
        onInteractive: Color(hex: "FFFFFF")
    )

    static let paper = ReaderPalette(
        isDark: false,
        background: Color(hex: "F6EFDF"),
        surface: Color(hex: "EFE6D0"),
        surfaceElevated: Color(hex: "E5DABE"),
        textPrimary: Color(hex: "33301F"),
        textSecondary: Color(hex: "645D44"),
        divider: Color(hex: "D6C9A4"),
        interactive: Color(hex: "33301F"),
        interactiveSoft: Color(hex: "33301F").opacity(0.10),
        onInteractive: Color(hex: "FFFFFF")
    )

    private static func presetPalette(_ background: String, _ surface: String, _ elevated: String,
                                      _ text: String, _ secondary: String, _ divider: String,
                                      dark: Bool) -> ReaderPalette {
        let ink = Color(hex: text)
        return ReaderPalette(
            isDark: dark, background: Color(hex: background), surface: Color(hex: surface),
                             surfaceElevated: Color(hex: elevated), textPrimary: ink,
                             textSecondary: Color(hex: secondary), divider: Color(hex: divider),
                             interactive: ink, interactiveSoft: ink.opacity(dark ? 0.15 : 0.10),
                             onInteractive: Color(hex: dark ? background : "FFFFFF"))
    }

    static func resolved(_ preset: ReaderPreset, dark: Bool) -> ReaderPalette {
        switch (preset, dark) {
        case (.original, false): .light
        case (.original, true): .dark
        case (.paper, false): .paper
        case (.paper, true): presetPalette("211D17", "302A21", "40372A", "F1E7D2", "B8AA90", "504638", dark: true)
        case (.quiet, false): presetPalette("EEF3F1", "E1EBE6", "D1DED6", "20352B", "4D6457", "BCCDC3", dark: false)
        case (.quiet, true): presetPalette("17211E", "24322D", "35453D", "E2F1E8", "A8BBB0", "43584C", dark: true)
        case (.classic, false): presetPalette("F6F1E8", "EEE5D8", "E2D6C4", "36291D", "6A5A4A", "D1C1AA", dark: false)
        case (.classic, true): presetPalette("241F1C", "332A24", "44382E", "F4E8D8", "BDAA98", "56483C", dark: true)
        case (.bold, false): presetPalette("F4F3F5", "E9E7EB", "DAD6DE", "28252E", "605B66", "CAC4CF", dark: false)
        case (.bold, true): presetPalette("1B1A22", "292733", "3A3745", "F0EDF8", "B4AEBD", "4B4758", dark: true)
        case (.serene, false): presetPalette("EDF0F7", "E1E7F3", "D3DAE9", "273247", "515F77", "B9C4D6", dark: false)
        case (.serene, true): presetPalette("1B2030", "282F42", "384158", "E7EDFA", "A9B5CD", "48546A", dark: true)
        }
    }

    static func resolvedApp(_ preferences: ReaderPreferences, systemDark: Bool) -> ReaderPalette {
        let base = resolved(preferences.appTheme, systemDark: systemDark)
        guard let scene = preferences.appScene else { return base }
        return resolved(scene, dark: base.isDark)
    }

    static func resolved(_ preferences: ReaderPreferences, systemDark: Bool) -> ReaderPalette {
        guard let local = preferences.localAppearance else {
            return preferences.usesSeparateReaderTheme
                ? resolved(preferences.theme, systemDark: systemDark)
                : resolvedApp(preferences, systemDark: systemDark)
        }
        return resolved(local.preset, dark: isDark(local.appearance, systemDark: systemDark))
    }

    static func isDark(_ appearance: ReaderAppearance, systemDark: Bool) -> Bool {
        switch appearance {
        case .light: false
        case .dark: true
        case .device: systemDark
        }
    }

    static func preferredColorScheme(for preferences: ReaderPreferences, systemDark: Bool? = nil) -> ColorScheme? {
        preferredColorScheme(for: preferences.theme, localAppearance: preferences.localAppearance, systemDark: systemDark)
    }

    static func preferredColorScheme(for theme: ReaderTheme, localAppearance: ReaderLocalAppearance?, systemDark: Bool? = nil) -> ColorScheme? {
        guard let local = localAppearance else { return preferredColorScheme(for: theme) }
        return switch local.appearance {
        case .light: .light
        case .dark: .dark
        case .device: systemDark.map { $0 ? .dark : .light }
        }
    }

    static func isDark(_ preferences: ReaderPreferences, systemScheme: ColorScheme) -> Bool {
        guard let local = preferences.localAppearance else { return isDark(preferences.theme, systemScheme: systemScheme) }
        return isDark(local.appearance, systemDark: systemScheme == .dark)
    }

    /// Resolves the stored preference against the current OS appearance.
    static func resolved(_ theme: ReaderTheme, systemDark: Bool) -> ReaderPalette {
        switch theme {
        case .system: systemDark ? .dark : .light
        case .light: .light
        case .paper: .paper
        case .dark: .dark
        }
    }

    /// The color scheme the reader should force for system chrome (status
    /// bar, sheets): System and Dark render dark chrome, Light and Paper
    /// render light chrome.
    static func preferredColorScheme(for theme: ReaderTheme) -> ColorScheme? {
        switch theme {
        case .system: nil
        case .light, .paper: .light
        case .dark: .dark
        }
    }

    static func isDark(_ theme: ReaderTheme, systemScheme: ColorScheme) -> Bool {
        switch theme {
        case .system: systemScheme == .dark
        case .dark: true
        case .light, .paper: false
        }
    }
}

private struct ReaderPaletteKey: EnvironmentKey {
    static let defaultValue: ReaderPalette = .dark
}

private struct ReaderThemeKey: EnvironmentKey {
    static let defaultValue: ReaderTheme = .dark
}

private struct ReaderLocalAppearanceKey: EnvironmentKey {
    static let defaultValue: ReaderLocalAppearance? = nil
}

private struct ReaderSystemDarkKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    var readerPalette: ReaderPalette {
        get { self[ReaderPaletteKey.self] }
        set { self[ReaderPaletteKey.self] = newValue }
    }

    /// The stored theme preference, so reader sheets can resolve their own
    /// color scheme. Defaults to dark, matching the pre-R4 reader chrome.
    var readerTheme: ReaderTheme {
        get { self[ReaderThemeKey.self] }
        set { self[ReaderThemeKey.self] = newValue }
    }

    var readerLocalAppearance: ReaderLocalAppearance? {
        get { self[ReaderLocalAppearanceKey.self] }
        set { self[ReaderLocalAppearanceKey.self] = newValue }
    }

    var readerSystemDark: Bool? {
        get { self[ReaderSystemDarkKey.self] }
        set { self[ReaderSystemDarkKey.self] = newValue }
    }
}

/// The Arabic type size ladder behind the A−/A+ stepper. Six accessible steps
/// spanning the F2 clamp (18–40 pt).
enum ArabicTypeSize {
    static let steps: [Double] = [18, 22, 26, 30, 34, 40]

    static func nearest(_ size: Double) -> Double {
        steps.min(by: { abs($0 - size) < abs($1 - size) }) ?? ReaderPreferences.defaultArabicFontSize
    }

    static func stepUp(from size: Double) -> Double {
        steps.first(where: { $0 > size + 0.5 }) ?? ReaderPreferences.maxArabicFontSize
    }

    static func stepDown(from size: Double) -> Double {
        steps.last(where: { $0 < size - 0.5 }) ?? ReaderPreferences.minArabicFontSize
    }
}

extension ReaderPreferences {
    static let defaultArabicFontSize: Double = 26

    /// The layout-affecting projection used to recompute the layout signature
    /// and re-anchor the semantic position when reading preferences change.
    var layoutProjection: String {
        var parts = [
            translationLocale,
            arabicVisible ? "1" : "0",
            translationVisible ? "1" : "0",
            arabicFont.rawValue,
            String(Int(arabicFontSize * 1000)),
            String(Int(translationFontSize * 1000)),
            translationFont.rawValue,
        ]
        let typography = localTypography
        if typography.arabicSpacing != 0 { parts.append("arabicSpacing=\(typography.arabicSpacing)") }
        if typography.arabicMargin != 0 { parts.append("arabicMargin=\(typography.arabicMargin)") }
        if typography.arabicJustified { parts.append("arabicJustified=1") }
        if typography.arabicWordSpacing != 0 { parts.append("arabicWordSpacing=\(typography.arabicWordSpacing)") }
        if typography.translationBold { parts.append("translationBold=1") }
        if typography.translationSpacing != 0 { parts.append("translationSpacing=\(typography.translationSpacing)") }
        if typography.translationWordSpacing != 0 { parts.append("translationWordSpacing=\(typography.translationWordSpacing)") }
        if typography.translationTracking != 0 { parts.append("translationTracking=\(typography.translationTracking)") }
        if typography.translationMargin != 0 { parts.append("translationMargin=\(typography.translationMargin)") }
        if typography.translationJustified { parts.append("translationJustified=1") }
        return parts.joined(separator: "|")
    }
}
