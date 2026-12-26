import SwiftUI

enum InterfaceMotion {
    static let quick: Double = 0.15
    static let reveal: Double = 0.4
    static let step: Double = 0.25
    static let shimmerPeriod: Double = 2
    static let travel: CGFloat = 8
}

struct QuietPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reducedMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(reducedMotion ? nil : .easeOut(duration: InterfaceMotion.quick), value: configuration.isPressed)
    }
}

private struct ShimmerSweep: ViewModifier {
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.scenePhase) private var scenePhase
    var animated = true
    var intensity: Double = 0.12

    func body(content: Content) -> some View {
        content.overlay {
            if animated && !reducedMotion && scenePhase == .active {
                TimelineView(.animation(minimumInterval: 1 / 30)) { time in
                    GeometryReader { geometry in
                        let width = geometry.size.width
                        let progress = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: InterfaceMotion.shimmerPeriod) / InterfaceMotion.shimmerPeriod
                        LinearGradient(colors: [.clear, palette.interactive.opacity(intensity), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: width * 0.5)
                            .offset(x: -width * 0.5 + width * 2 * progress)
                    }
                }
                .mask(content)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            }
        }
    }
}

enum SkeletonKind { case paragraph, article, daily, rows, compact, homeReading, savedRows, progressLine }

struct ContentSkeleton: View {
    var kind: SkeletonKind = .paragraph
    var animated = true
    var label: LocalizedStringKey = "Loading…"
    var arabicVisible = true
    var translationVisible = true
    var translationRTL = false
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        shapes
            .foregroundStyle(palette.surfaceElevated)
            .modifier(ShimmerSweep(animated: animated))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityIdentifier("loading.skeleton")
    }

    @ViewBuilder private var shapes: some View {
        switch kind {
        case .progressLine:
            Capsule().frame(width: 190, height: 4)
        case .compact:
            lines(widths: [0.78, 0.48], height: 7, spacing: 7)
        case .paragraph:
            lines(widths: [0.96, 0.88, 0.63], height: 11, spacing: 10)
        case .article:
            VStack(alignment: .leading, spacing: 28) {
                lines(widths: [0.44, 0.68], height: 12, spacing: 10)
                lines(widths: [0.95, 0.89, 0.97, 0.61], height: 20, spacing: 22)
                lines(widths: [0.96, 0.91, 0.7], height: 11, spacing: 12)
            }
        case .daily:
            VStack(alignment: .leading, spacing: 22) {
                lines(widths: [0.48], height: 10, spacing: 0).frame(height: 44, alignment: .center)
                if arabicVisible {
                    lines(widths: [0.94, 0.86, 0.58], height: 18, spacing: 18)
                        .environment(\.layoutDirection, .rightToLeft)
                }
                if translationVisible {
                    lines(widths: [0.96, 0.84, 0.64], height: 11, spacing: 10)
                        .environment(\.layoutDirection, translationRTL ? .rightToLeft : .leftToRight)
                }
            }
        case .homeReading:
            VStack(spacing: Theme.Spacing.sm) {
                GeometryReader { geometry in
                    let width = min(geometry.size.width * 0.43, geometry.size.height * 0.65)
                    HStack(spacing: Theme.Spacing.md) {
                        RoundedRectangle(cornerRadius: 7).frame(width: width, height: geometry.size.height - 12)
                            .scaleEffect(0.82)
                        RoundedRectangle(cornerRadius: 7).frame(width: width, height: geometry.size.height - 12)
                        RoundedRectangle(cornerRadius: 7).frame(width: width, height: geometry.size.height - 12)
                            .scaleEffect(0.82)
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                }
                .frame(height: typeSize.isAccessibilitySize ? 240 : 222)
                .padding(.horizontal, -Theme.Spacing.lg)
                Capsule().frame(width: 190, height: 4)
                Capsule().frame(width: 126, height: 12)
                Capsule().frame(width: 96, height: 9)
            }
        case .savedRows:
            VStack(spacing: Theme.Spacing.md) {
                ForEach(0..<3) { _ in
                    HStack(spacing: Theme.Spacing.sm) {
                        lines(widths: [0.76, 0.28], height: 10, spacing: 8)
                        Circle().frame(width: 22, height: 22).padding(.horizontal, 11)
                        Circle().frame(width: 20, height: 20).padding(.horizontal, 12)
                    }
                    .frame(minHeight: 44)
                    .padding(Theme.Spacing.lg)
                    .background { DashboardGlass() }
                }
            }
        case .rows:
            VStack(spacing: 20) {
                ForEach(0..<3) { _ in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10).frame(width: 46, height: 60)
                        lines(widths: [0.92, 0.62, 0.42], height: 10, spacing: 9)
                    }
                }
            }
        }
    }

    private func lines(widths: [CGFloat], height: CGFloat, spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(widths.enumerated()), id: \.offset) { _, width in
                GeometryReader { geometry in
                    RoundedRectangle(cornerRadius: height / 2)
                        .frame(width: geometry.size.width * width)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: height)
            }
        }
    }
}

struct ArticleLoadingView: View {
    let title: LocalizedStringKey
    @Environment(\.readerPalette) private var palette
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text(title).appFont(.subheadline).foregroundStyle(palette.textSecondary)
            ContentSkeleton(kind: .article, label: title)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 96)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

struct PrimaryActionStyle: ButtonStyle {
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        return configuration.label
            .appFont(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(enabled ? palette.onInteractive : palette.textSecondary)
            .background {
                Theme.Shape.control
                    .fill(enabled ? palette.interactive : palette.surfaceElevated)
                    .overlay {
                        if enabled {
                            Theme.Shape.control.fill(
                                LinearGradient(
                                    colors: [.white.opacity(0.12), .clear, .black.opacity(down ? 0.04 : 0.12)],
                                    startPoint: .top, endPoint: .bottom
                                )
                            )
                            Theme.Shape.control.strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.42), .black.opacity(0.12)], startPoint: .top,
                                    endPoint: .bottom),
                                lineWidth: 1
                            )
                        }
                    }
                    .shadow(color: .black.opacity(enabled ? 0.15 : 0), radius: down ? 1 : 3, y: down ? 1 : 3)
            }
            .contentShape(Theme.Shape.control)
            .scaleEffect(down && !reduced ? 0.984 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.14), value: down)
    }
}

extension View {
    func insetPanel(_ palette: ReaderPalette, selected: Bool = false) -> some View {
        background {
            Theme.Shape.panel
                .fill(selected ? palette.surfaceElevated : palette.surface)
                .overlay {
                    Theme.Shape.panel.strokeBorder(
                        LinearGradient(
                            colors: [
                                palette.textPrimary.opacity(selected ? 0.6 : 0.14),
                                palette.textPrimary.opacity(selected ? 0.35 : 0.04),
                            ],
                            startPoint: .top, endPoint: .bottom
                        ), lineWidth: 1
                    )
                }
        }
    }
}
