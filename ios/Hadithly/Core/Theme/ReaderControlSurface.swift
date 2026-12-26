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
    static let readerBackdropOpacity = 0.92

    static func requiresOpaque(reduceTransparency: Bool, increasedContrast: Bool, privatePreview: Bool) -> Bool {
        reduceTransparency || increasedContrast || privatePreview
    }
}

struct SheetGlassSurface<Surface: Shape>: View {
    let shape: Surface
    var reader = false
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var solid: Color { reader ? palette.background : palette.surface }

    var body: some View {
        if SheetGlassPolicy.requiresOpaque(
            reduceTransparency: reduceTransparency,
            increasedContrast: contrast == .increased,
            privatePreview: AppMode.isPrivatePreview)
        {
            shape.fill(solid)
        } else if reader {
            shape.fill(.regularMaterial)
                .overlay { shape.fill(solid.opacity(SheetGlassPolicy.readerBackdropOpacity)) }
        } else if #available(iOS 26.0, *) {
            // Same native regular glass as Reader controls, passive for the
            // sheet itself. Let the actual background and system light win.
            shape.fill(.clear).glassEffect(.regular, in: shape)
        } else {
            shape.fill(.regularMaterial)
        }
    }
}

/// The panel itself owns the interactive glass, just as a Reader control
/// does. Decorating a detached background shape cannot receive native touch.
private struct InteractiveSheetGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func body(content: Content) -> some View {
        if SheetGlassPolicy.requiresOpaque(
            reduceTransparency: reduceTransparency,
            increasedContrast: contrast == .increased, privatePreview: AppMode.isPrivatePreview)
        {
            content.background(palette.surface, in: shape)
                .overlay {
                    shape.strokeBorder(palette.textPrimary.opacity(0.08), lineWidth: 1).allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
                .overlay {
                    shape.strokeBorder(palette.textPrimary.opacity(0.08), lineWidth: 1).allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        }
    }
}

extension View {
    func interactiveSheetGlass<S: InsettableShape>(in shape: S) -> some View {
        modifier(InteractiveSheetGlass(shape: shape))
    }
}
