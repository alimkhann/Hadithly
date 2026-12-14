import RealityKit
import SwiftUI

struct WideWelcomeView<Actions: View>: View {
    @Binding var position: Int?
    let division: ClosedRange<CGFloat>?
    @ViewBuilder let actions: () -> Actions
    @Environment(\.readerPalette) private var palette
    @ScaledMetric(relativeTo: .title2) private var wordmarkWidth = 136.0

    var body: some View {
        GeometryReader { viewport in
            let width = viewport.size.width
            let shelfWidth = division?.lowerBound ?? width / 2
            let gap = (division?.upperBound ?? shelfWidth) - shelfWidth
            let shelfHeight = min(396, viewport.size.height * 0.54, shelfWidth * 0.43 / 0.65)
            HStack(spacing: gap) {
                WelcomeShelf(position: $position)
                    .frame(width: shelfWidth, height: shelfHeight)
                    .frame(height: shelfHeight * 1.58)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.75),
                                .init(color: .clear, location: 1),
                            ],
                            startPoint: .leading, endPoint: .trailing)
                    }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Image("HadithlyWordmark")
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: wordmarkWidth)
                            .accessibilityLabel(Text(verbatim: "Hadithly"))
                            .padding(.horizontal, Theme.Spacing.xl)
                            .padding(.bottom, Theme.Spacing.xxl)
                        Text("la2.welcome")
                            .font(.largeTitle.bold())
                            .tracking(-0.8)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.horizontal, Theme.Spacing.xl)
                        actions()
                    }
                    .padding(.top, Theme.Spacing.xl)
                    .frame(maxWidth: 428, minHeight: viewport.size.height, alignment: .center)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .foregroundStyle(palette.textPrimary)
    }
}

struct WelcomeView: View {
    @Binding var position: Int?
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    @ScaledMetric(relativeTo: .title2) private var wordmarkWidth = 103.0
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 44

    var body: some View {
        GeometryReader { viewport in
            let regular = widthClass == .regular && !typeSize.isAccessibilitySize
            let shelfHeight = ReadingStage.welcomeShelfHeight(
                in: viewport.size, regularWidth: regular,
                accessibility: typeSize.isAccessibilitySize)
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    Image("HadithlyWordmark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: min(regular ? wordmarkWidth * 1.32 : wordmarkWidth, viewport.size.width * 0.68))
                        .accessibilityLabel(Text(verbatim: "Hadithly"))
                        .padding(.top, Theme.Spacing.xl)
                    Spacer(minLength: Theme.Spacing.xl)
                    WelcomeShelf(position: $position)
                        .frame(height: shelfHeight)
                    Spacer(minLength: Theme.Spacing.md)
                    Text("la2.welcome")
                        .font(regular ? .system(size: heroSize, weight: .bold) : .largeTitle.bold())
                        .tracking(-0.8)
                        .lineSpacing(1)
                        .accessibilityAddTraits(.isHeader)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: regular ? 408 : 310, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Spacing.xl)
                        .frame(maxWidth: ReadingStage.column)
                        .padding(.bottom, Theme.Spacing.md)
                }
                .frame(minHeight: viewport.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(palette.textPrimary)
    }
}

struct WelcomeStrip {
    static let volumes = [6, 5, 2, 1, 3, 4, 7]
    static let count = volumes.count * 127
    static let middle = count / 2

    private(set) var touched = false

    mutating func takeControl() { touched = true }

    func nextDemoSlot(after current: Int?) -> Int? {
        guard !touched, let current, current + 1 < Self.count else { return nil }
        return current + 1
    }

    static func scale(offset: CGFloat, stride: CGFloat, reduced: Bool) -> CGFloat {
        guard !reduced, stride > 0 else { return 1 }
        let distance = min(abs(offset) / stride, 1)
        return 1 - 0.12 * distance * distance * (3 - 2 * distance)
    }
}

private struct WelcomeShelf: View {
    @Binding var position: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        GeometryReader { viewport in
            let width = min(viewport.size.width * 0.43, viewport.size.height * 0.65)
            let middle = viewport.size.width / 2
            let stride = width + Theme.Spacing.md
            let reduced = reduceMotion || voiceOver
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Spacing.md) {
                    ForEach(0..<WelcomeStrip.count, id: \.self) { index in
                        WadiShelfBook(position: WelcomeStrip.volumes[index % WelcomeStrip.volumes.count])
                            .frame(width: width, height: viewport.size.height)
                            .visualEffect { cover, frame in
                                let offset = frame.frame(in: .scrollView(axis: .horizontal)).midX - middle
                                return cover.scaleEffect(
                                    WelcomeStrip.scale(offset: offset, stride: stride, reduced: reduced))
                            }
                            .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .defaultScrollAnchor(.center)
            .scrollPosition(id: $position, anchor: .center)
            .contentMargins(.horizontal, (viewport.size.width - width) / 2, for: .scrollContent)
            .scrollIndicators(.hidden)
            .modifier(WelcomeDemo(position: $position, reduced: reduced))
            .modifier(WelcomeShelfEdges(height: viewport.size.height))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hadith collection covers")
        .accessibilityIdentifier("onboarding.shelf")
    }
}

private struct WelcomeDemo: ViewModifier {
    @Binding var position: Int?
    let reduced: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var strip = WelcomeStrip()

    private var canAdvance: Bool { !strip.touched && !reduced && scenePhase == .active }

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollPhaseChange { _, phase in
                    if phase == .tracking || phase == .interacting || phase == .decelerating {
                        strip.takeControl()
                    }
                }
                .task(id: canAdvance) {
                    guard canAdvance else { return }
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(3.2)) } catch { return }
                        guard canAdvance, !Task.isCancelled, let next = strip.nextDemoSlot(after: position) else {
                            return
                        }
                        withAnimation(.easeInOut(duration: 1)) { position = next }
                    }
                }
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
@MainActor
enum WelcomeBookModels {
    private static let cache = NSCache<NSURL, Entity>()

    static func entity(at url: URL) async throws -> Entity {
        if let entity = cache.object(forKey: url as NSURL) { return entity.clone(recursive: true) }
        let entity = try await Entity(contentsOf: url)
        makeJacketColorsIndependentOfLighting(in: entity)
        cache.setObject(entity, forKey: url as NSURL)
        return entity.clone(recursive: true)
    }

    private static func makeJacketColorsIndependentOfLighting(in entity: Entity) {
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { material -> any RealityKit.Material in
                guard let source = material as? PhysicallyBasedMaterial else { return material }
                var print = UnlitMaterial()
                print.color = .init(tint: source.baseColor.tint, texture: source.baseColor.texture)
                return print
            }
            entity.components.set(model)
        }
        for child in entity.children { makeJacketColorsIndependentOfLighting(in: child) }
    }
}

private struct WelcomeShelfEdges: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        content
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.16), location: 0),
                        .init(color: .black, location: 0.185),
                        .init(color: .black, location: 0.815),
                        .init(color: .black.opacity(0.16), location: 1),
                    ],
                    startPoint: .leading, endPoint: .trailing)
            }
            .background {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.37), .black.opacity(0.42), .clear],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: height * 1.58)
                .allowsHitTesting(false)
            }
    }
}

struct WadiShelfBook: View {
    let position: Int

    var body: some View {
        CollectionCover(position: position)
    }
}

struct WadiRumBackdrop: View {
    var theme: ReaderTheme? = nil
    var unshaded = false
    var scene: ReaderPreset? = nil
    var isReader = false

    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @Environment(\.readerPalette) private var inheritedPalette
    @Environment(\.readerTheme) private var inheritedTheme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("scenery.app.image") private var appImage = true
    @AppStorage("scenery.app.dim") private var appDim = 0.0
    @AppStorage("scenery.reader.image") private var readerImage = true
    @AppStorage("scenery.reader.dim") private var readerDim = 0.0

    private var preferences: ReaderPreferences? { environment?.preferences.preferences }
    private var useReader: Bool { isReader && preferences?.usesSeparateReaderTheme == true }
    private var showsImage: Bool { useReader ? readerImage : appImage }
    private var dim: Double { min(1, max(0, useReader ? readerDim : appDim)) }

    private var palette: ReaderPalette {
        guard let theme else { return inheritedPalette }
        let base = ReaderPalette.resolved(theme, systemDark: colorScheme == .dark)
        return scene.map { ReaderPalette.resolved($0, dark: base.isDark) } ?? base
    }

    private var landscape: ReaderPreset {
        if let scene { return scene }
        if isReader, let preferences { return preferences.readerScenery(systemDark: palette.isDark) }
        if let preferences, (theme ?? inheritedTheme) == preferences.appTheme, let scene = preferences.appScene {
            return scene
        }
        return .scene(for: theme ?? inheritedTheme, systemDark: palette.isDark)
    }

    var body: some View {
        GeometryReader { frame in
            if reduceTransparency || !showsImage || AppMode.isPrivatePreview {
                palette.background
            } else {
                Image(landscape.sceneAsset)
                    .resizable()
                    .scaledToFill()
                    .frame(width: frame.size.width, height: frame.size.height)
                    .clipped()
                    .id(landscape)
                    .transition(.opacity)
                    .overlay(palette.background.opacity(dim))
                    .overlay {
                        if !unshaded {
                            LinearGradient(
                                stops: [
                                    .init(color: palette.background.opacity(0.40), location: 0),
                                    .init(color: palette.background.opacity(0.14), location: 0.44),
                                    .init(color: palette.background.opacity(0.90), location: 1),
                                ], startPoint: .top, endPoint: .bottom)
                        }
                    }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.32), value: landscape)
        .background(palette.background)
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
