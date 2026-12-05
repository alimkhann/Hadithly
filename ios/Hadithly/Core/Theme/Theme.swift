import SwiftUI
import Observation

enum Theme {
    @Observable
    final class PaletteState {
        var palette = ReaderPalette.dark
    }

    private static let state = PaletteState()

    static func install(_ palette: ReaderPalette) {
        state.palette = palette
    }
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    static var background: Color { state.palette.background }
    static var surface: Color { state.palette.surface }
    static var surfaceElevated: Color { state.palette.surfaceElevated }

    static var textPrimary: Color { state.palette.textPrimary }
    static var textSecondary: Color { state.palette.textSecondary }

    static var accent: Color { state.palette.interactive }
    static var onInteractive: Color { state.palette.onInteractive }
    static var accentSoft: Color { state.palette.interactiveSoft }

    static let brand = Color(hex: "10B981")

    static let bookmark = Color(hex: "F59E0B")
    static let favorite = Color(hex: "EC4899")
    static let destructive = Color(hex: "EF4444")

    /// Arabic reading face. `font` is a licensed id (docs/FONT_LICENSES.md);
    static func arabic(_ size: CGFloat, _ font: ArabicFont = .system) -> Font {
        switch font {
        case .system:
            .system(size: size, weight: .medium)
        case .amiri:
            .custom("Amiri-Regular", size: size)
        case .scheherazadeNew:
            .custom("ScheherazadeNew-Regular", size: size)
        case .notoNaskhArabic:
            .custom("NotoNaskhArabic-Regular", size: size)
        }
    }

    static func translation(_ size: CGFloat, _ font: TranslationFont = .system) -> Font {
        switch font {
        case .system: .system(size: size)
        case .literata: .custom("Literata-Regular", fixedSize: size)
        case .notoSans: .custom("NotoSans-Regular", fixedSize: size)
        case .systemSerif: .system(size: size, design: .serif)
        case .monospace: .system(size: size, design: .monospaced)
        }
    }
}

struct TabHeading: View {
    static let topInset = Theme.Spacing.lg
    static let contentGap = Theme.Spacing.lg

    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.largeTitle.bold())
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

extension Color {
    init(hex: String) {
        var value: UInt64 = 0
        var hex = hex
        if hex.hasPrefix("#") { hex.removeFirst() }
        Scanner(string: hex).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }
}
