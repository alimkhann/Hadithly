import OSLog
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

private struct WelcomeShelf: View {
    @Binding var position: Int?
    var body: some View {
        GeometryReader { viewport in
            if #available(iOS 18.0, *) {
                LoopingWelcomeShelf(viewport: viewport.size, centered: $position)
            } else {
                LegacyWelcomeShelf(viewport: viewport.size)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hadith collection covers")
        .accessibilityIdentifier("onboarding.shelf")
    }
}

@available(iOS 18.0, *)
private struct LoopingWelcomeShelf: View {
    private let volumes = [6, 5, 2, 1, 3, 4, 7]
    private let replicas = 9
    private let clock = ContinuousClock()
    let viewport: CGSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Binding var centered: Int?
    @State private var isTouchScrolling = false
    @State private var scrollInFlight = false
    @State private var resumeAfter = ContinuousClock.now

    private var canAdvance: Bool { scenePhase == .active && !reduceMotion && !voiceOver }

    var body: some View {
        let width = min(viewport.width * 0.43, viewport.height * 0.65)
        ScrollView(.horizontal) {
            LazyHStack(spacing: Theme.Spacing.md) {
                ForEach(0..<(volumes.count * replicas), id: \.self) { index in
                    let position = volumes[index % volumes.count]
                    Group {
                        if centered == index && !reduceMotion && !voiceOver {
                            WelcomeFrontBook(position: position)
                                .transition(.identity)
                        } else {
                            WadiShelfBook(position: position)
                                .transition(.identity)
                        }
                    }
                    .transaction { $0.animation = nil }
                    .frame(width: width, height: viewport.height)
                    .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .defaultScrollAnchor(.center, for: .initialOffset)
        .scrollPosition(id: $centered, anchor: .center)
        .contentMargins(.horizontal, (viewport.width - width) / 2, for: .scrollContent)
        .modifier(WelcomeShelfSnap())
        .scrollIndicators(.hidden)
        .onScrollPhaseChange { _, phase in
            scrollInFlight = phase != .idle
            if phase == .interacting || phase == .tracking || phase == .decelerating {
                isTouchScrolling = true
                resumeAfter = clock.now.advanced(by: .seconds(3.5))
            } else if phase == .idle {
                if isTouchScrolling { resumeAfter = clock.now.advanced(by: .seconds(3.5)) }
                isTouchScrolling = false
                recenterIfNeeded()
            }
        }
        .task(id: canAdvance) {
            guard canAdvance else { return }
            do { try await clock.sleep(for: .milliseconds(300)) } catch { return }
            if centered == nil {
                centered = (replicas / 2) * volumes.count + volumes.count / 2
            }
            resumeAfter = clock.now.advanced(by: .seconds(2.6))
            while !Task.isCancelled {
                do { try await clock.sleep(for: .milliseconds(220)) } catch { return }
                guard !isTouchScrolling, !scrollInFlight, clock.now >= resumeAfter else { continue }
                guard let centered else {
                    self.centered = (replicas / 2) * volumes.count + volumes.count / 2
                    continue
                }
                recenterIfNeeded()
                withAnimation(.easeInOut(duration: 1.0)) { self.centered = (self.centered ?? centered) + 1 }
                resumeAfter = clock.now.advanced(by: .seconds(3.2))
            }
        }
        .modifier(WelcomeShelfEdges(height: viewport.height))
    }

    private func recenterIfNeeded() {
        guard let centered else { return }
        let cycle = centered / volumes.count
        guard cycle < 2 || cycle >= replicas - 2 else { return }
        let matching = (replicas / 2) * volumes.count + centered % volumes.count
        withTransaction(Transaction(animation: nil)) { self.centered = matching }
    }
}

private struct WelcomeShelfSnap: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollTargetBehavior(.viewAligned(limitBehavior: .always, anchor: .center))
        } else {
            content.scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        }
    }
}

@available(iOS 18.0, *)
private struct WelcomeFrontBook: View {
    let position: Int
    @State private var loadFailed = false

    private static let names = ["bukhari", "muslim", "sunan_nasai", "abu_dawood", "tirmidhi", "ibn_majah", "mishkat"]

    private var url: URL? {
        guard Self.names.indices.contains(position - 1) else { return nil }
        return Bundle.main.url(
            forResource: "front_" + Self.names[position - 1],
            withExtension: "usdz", subdirectory: "WadiBooks")
    }

    var body: some View {
        if let url, !loadFailed {
            RealityView { content in
                content.camera = .virtual
                do {
                    let book = try await WelcomeBookModels.entity(at: url)
                    book.scale *= 0.78
                    book.position -= book.visualBounds(relativeTo: nil).center
                    content.add(book)
                    #if DEBUG
                    Logger(subsystem: "com.hadithly.app", category: "WelcomeShelf")
                        .notice("Loaded front-up book model: \(url.lastPathComponent, privacy: .public)")
                    #endif
                } catch {
                    if !Task.isCancelled { loadFailed = true }
                }
            } placeholder: {
                WadiShelfBook(position: position)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            WadiShelfBook(position: position)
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

private struct LegacyWelcomeShelf: View {
    let viewport: CGSize

    var body: some View {
        let width = min(viewport.width * 0.43, viewport.height * 0.65)
        ScrollViewReader { shelf in
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Spacing.md) {
                    ForEach([6, 5, 2, 1, 3, 4, 7], id: \.self) { position in
                        WadiShelfBook(position: position)
                            .frame(width: width, height: viewport.height)
                            .id(position)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, (viewport.width - width) / 2, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
            .scrollIndicators(.hidden)
            .onAppear { shelf.scrollTo(1, anchor: .center) }
        }
        .modifier(WelcomeShelfEdges(height: viewport.height))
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
