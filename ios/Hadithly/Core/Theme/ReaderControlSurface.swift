import SwiftUI

private struct ReaderControlSurface<S: Shape>: ViewModifier {
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let shape: S

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(palette.surfaceElevated, in: shape)
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(palette.divider.opacity(0.7), lineWidth: 0.5))
        }
    }
}

extension View {
    func readerControlSurface<S: Shape>(in shape: S) -> some View {
        modifier(ReaderControlSurface(shape: shape))
    }
}

struct ReaderGlassGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @ViewBuilder var body: some View {
        if #available(iOS 26.0, *) { GlassEffectContainer(spacing: 0, content: content) }
        else { content() }
    }
}

enum SheetGlassPolicy {
    static func sceneTintStrength(visible: Bool, dim: Double, dark: Bool) -> Double {
        guard visible, dim.isFinite else { return 0 }
        return (dark ? 0.15 : 0.09) * (1 - min(1, max(0, dim)))
    }
}

struct SheetGlassSurface<Surface: Shape>: View {
    let shape: Surface
    var reader = false
    @Environment(\.readerPalette) private var palette
    @Environment(\.readerLocalAppearance) private var localReaderAppearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @AppStorage("scenery.app.image") private var appImage = true
    @AppStorage("scenery.app.dim") private var appDim = 0.0
    @AppStorage("scenery.reader.image") private var readerImage = true
    @AppStorage("scenery.reader.dim") private var readerDim = 0.0

    private var solid: Color { reader ? palette.background : palette.surface }
    private var opaque: Bool { reduceTransparency || contrast == .increased || AppMode.isPrivatePreview }

    private var sceneTint: Color? {
        guard let preferences = environment?.preferences.preferences else { return nil }
        let separate = preferences.usesSeparateReaderTheme
        let scene = reader
            ? (localReaderAppearance?.preset ?? preferences.readerScenery(systemDark: palette.isDark))
            : preferences.appScenery(systemDark: palette.isDark)
        let visible = reader ? separate && readerImage : appImage
        let dim = reader ? readerDim : appDim
        let strength = SheetGlassPolicy.sceneTintStrength(visible: visible, dim: dim, dark: palette.isDark)
        guard strength > 0 else { return nil }
        return PaywallAccent.pigment(for: scene, dark: palette.isDark).opacity(strength)
    }

    var body: some View {
        Group {
            surface
        }
        .environment(\.colorScheme, palette.isDark ? .dark : .light)
    }

    @ViewBuilder private var surface: some View {
        if opaque {
            shape.fill(solid)
        } else if #available(iOS 26.0, *) {
            if let sceneTint {
                shape.fill(.clear).glassEffect(.regular.tint(sceneTint), in: shape)
            } else {
                shape.fill(.clear).glassEffect(.regular, in: shape)
            }
        } else {
            shape.fill(.regularMaterial)
                .overlay { shape.fill(solid.opacity(palette.isDark ? 0.28 : 0.42)) }
                .overlay { if let sceneTint { shape.fill(sceneTint) } }
        }
    }
}
