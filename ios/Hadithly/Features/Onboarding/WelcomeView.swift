import SwiftUI

struct WelcomeView: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    @ViewBuilder private var artwork: some View {
        #if DEBUG
        if AutomationContext.allows("-WelcomeFan") {
            WelcomeFan()
        } else {
            WelcomeShelf()
        }
        #else
        WelcomeShelf()
        #endif
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    Label("Hadithly", systemImage: "book.fill")
                        .font(.headline)
                        .padding(.top, Theme.Spacing.xl)
                    Spacer(minLength: Theme.Spacing.sm)
                    artwork
                        .frame(
                            height: min(
                                420, max(192, viewport.size.height * (typeSize.isAccessibilitySize ? 0.3 : 0.55))))
                    Spacer(minLength: Theme.Spacing.sm)
                    Text("la2.welcome")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                        .frame(maxWidth: 330)
                        .padding(.horizontal, Theme.Spacing.xl)
                    Text("la2.reading_free")
                        .font(.body)
                        .foregroundStyle(palette.textSecondary)
                        .padding(.horizontal, Theme.Spacing.xl)
                        .padding(.bottom, Theme.Spacing.lg)
                }
                .multilineTextAlignment(.center)
                .frame(minHeight: viewport.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(palette.textPrimary)
        .background(palette.background)
    }
}

private struct WelcomeShelf: View {
    private let volumes = [6, 5, 2, 1, 3, 4, 7]
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.readerPalette) private var palette
    @State private var appeared = false

    var body: some View {
        GeometryReader { viewport in
            let center = viewport.size.width / 2
            let tilt: CGFloat = reduced ? 0 : 1
            let width = min(viewport.size.width * 0.47, viewport.size.height * 0.49)
            let inset = (viewport.size.width - width) / 2
            ZStack {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [palette.textPrimary.opacity(0.16), .clear],
                            center: .center, startRadius: 0, endRadius: width)
                    )
                    .frame(width: width * 2.5, height: width * 2.5)
                    .accessibilityHidden(true)
                ScrollViewReader { shelf in
                    ScrollView(.horizontal) {
                        HStack(spacing: Theme.Spacing.sm) {
                            ForEach(volumes, id: \.self) { position in
                                CollectionCover(position: position)
                                    .frame(width: width, height: width / 0.66)
                                    .visualEffect { content, proxy in
                                        let x = proxy.frame(in: .named("welcome.shelf")).midX
                                        let delta = min(1, max(-1, (x - center) / (width + Theme.Spacing.sm)))
                                        return
                                            content
                                            .scaleEffect(1 - abs(delta) * 0.17)
                                            .rotation3DEffect(
                                                .degrees(-delta * tilt * 32), axis: (x: 0, y: 1, z: 0), perspective: 0.5
                                            )
                                            .rotationEffect(.degrees(delta * tilt * 7))
                                            .offset(x: -delta * width * 0.095, y: abs(delta) * tilt * width * 0.08)
                                            .opacity(1 - abs(delta) * 0.43)
                                    }
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .coordinateSpace(name: "welcome.shelf")
                    .contentMargins(.horizontal, inset, for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                    .scrollIndicators(.hidden)
                    .frame(width: viewport.size.width, height: viewport.size.height)
                    .accessibilityHidden(true)
                    .scaleEffect(appeared || reduced ? 1 : 0.91)
                    .opacity(appeared || reduced ? 1 : 0)
                    .onAppear {
                        shelf.scrollTo(1, anchor: .center)
                        withAnimation(reduced ? nil : .smooth(duration: 0.5)) { appeared = true }
                    }
                }
            }
            .frame(width: viewport.size.width, height: viewport.size.height)
            .clipped()
        }
    }
}

#if DEBUG
private struct WelcomeFan: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var spread = false

    var body: some View {
        GeometryReader { bounds in
            let width = min(bounds.size.width * 0.41, bounds.size.height * 0.4)
            ZStack {
                ForEach([-1, 1, 0], id: \.self) { side in
                    let distance = CGFloat(side) * (spread || reduced ? 1 : 0)
                    CollectionCover(position: side == 0 ? 1 : side < 0 ? 2 : 3)
                        .frame(width: width, height: width / 0.66)
                        .scaleEffect(side == 0 ? 1 : 0.86)
                        .rotationEffect(.degrees(distance * 15))
                        .offset(x: distance * width * 0.57, y: abs(distance) * width * 0.17)
                }
            }
            .frame(width: bounds.size.width, height: bounds.size.height)
            .onAppear {
                withAnimation(reduced ? nil : .spring(duration: 0.68, bounce: 0.14)) {
                    spread = true
                }
            }
        }
        .accessibilityHidden(true)
    }
}
#endif
