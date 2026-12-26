import AVFoundation
import QuartzCore
import RealityKit
import SwiftUI
import UIKit

struct WideWelcomeView<Actions: View>: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    @Binding var position: Int?
    let division: ClosedRange<CGFloat>?
    @ViewBuilder let actions: () -> Actions
    @Environment(\.readerPalette) private var palette
    @ScaledMetric(relativeTo: .title2) private var wordmarkWidth = 163.0

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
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
                            .appFont(.largeTitle, weight: .bold)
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
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    @Binding var position: Int?
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    @ScaledMetric(relativeTo: .title2) private var wordmarkWidth = 137.0
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 44

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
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
                        .appFont(.largeTitle, scaledSize: regular ? heroSize : nil, weight: .bold)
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
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    @Binding var position: Int?
    var clearEdges = false
    var active = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
        GeometryReader { viewport in
            let width = min(viewport.size.width * 0.43, viewport.size.height * 0.65)
            let viewportCenter = viewport.frame(in: .global).midX
            let stride = width + Theme.Spacing.md
            let reduced = reduceMotion || voiceOver
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Spacing.md) {
                    ForEach(0..<WelcomeStrip.count, id: \.self) { index in
                        WadiShelfBook(position: WelcomeStrip.volumes[index % WelcomeStrip.volumes.count])
                            .frame(width: width, height: viewport.size.height)
                            .visualEffect { cover, frame in
                                let offset = frame.frame(in: .global).midX - viewportCenter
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
            .modifier(WelcomeSnap(enabled: clearEdges))
            .modifier(WelcomeDemo(position: $position, reduced: reduced, enabled: active, resumeAfterTouch: clearEdges))
            .modifier(WelcomeShelfEdges(height: viewport.size.height, clear: clearEdges))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hadith collection covers")
        .accessibilityIdentifier("onboarding.shelf")
    }
}

struct WelcomeSnap: ViewModifier {
    let enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            if #available(iOS 26.0, *) {
                content.scrollTargetBehavior(.viewAligned(limitBehavior: .never, anchor: .center))
            } else {
                content.scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            }
        } else {
            content
        }
    }
}

private struct WelcomeDemo: ViewModifier {
    @Binding var position: Int?
    let reduced: Bool
    var enabled = true
    var resumeAfterTouch = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var strip = WelcomeStrip()
    @State private var touching = false

    private var canAdvance: Bool {
        enabled && (resumeAfterTouch ? !touching : !strip.touched) && !reduced && scenePhase == .active
    }

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollPhaseChange { _, phase in
                    if phase == .tracking || phase == .interacting || phase == .decelerating {
                        strip.takeControl()
                        if resumeAfterTouch { touching = true }
                    } else if phase == .idle && resumeAfterTouch {
                        touching = false
                    }
                }
                .task(id: canAdvance) {
                    guard canAdvance else { return }
                    var first = true
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(first && resumeAfterTouch ? 2.8 : 3.2)) } catch {
                            return
                        }
                        guard canAdvance, !Task.isCancelled else { return }
                        let next = resumeAfterTouch ? position.map { $0 + 1 } : strip.nextDemoSlot(after: position)
                        guard let next, next < WelcomeStrip.count else { return }
                        withAnimation(.easeInOut(duration: 1)) { position = next }
                        first = false
                    }
                }
        } else {
            content
        }
    }
}

private struct WelcomeShelfEdges: ViewModifier {
    let height: CGFloat
    var clear = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if clear {
            content
        } else {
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
}

struct WadiShelfBook: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    let position: Int

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
        CollectionCover(position: position)
    }
}

struct WadiRumBackdrop: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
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
    @AppStorage("scenery.reader.dim") private var readerDim = ReaderSceneryMotion.defaultDim

    private var preferences: ReaderPreferences? { environment?.preferences.preferences }
    private var useReader: Bool { isReader && preferences?.usesSeparateReaderTheme == true }
    private var showsImage: Bool { useReader ? readerImage : appImage }
    private var dim: Double {
        ReaderSceneryMotion.displayDim(isReader: isReader, appDim: appDim, readerDim: readerDim)
    }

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
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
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

/// The first-run story for supported compact devices. The native still and
/// wide welcome remain available as accessibility and capability fallbacks.
@available(iOS 18.0, *)
struct CinematicWelcomeView<Actions: View>: View {
    let scene: ReaderPreset
    var returning = false
    var pageActive = true
    var onWordmarkReady: () -> Void = {}
    var onBackdropReady: () -> Void = {}
    var onExplore: () -> Void = {}
    var onActionsReady: () -> Void = {}
    var onShelfFrameChanged: (CGRect) -> Void = { _ in }
    @ViewBuilder let actions: () -> Actions
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    @StateObject private var motion = WelcomeOrbitMotion()
    @State private var flightPosition: Int? = WelcomeStrip.middle
    @State private var settledEntry = false
    @Environment(\.welcomeLaunchCovered) private var covered
    @Environment(\.layoutDirection) private var direction
    @GestureState private var touchingBooks = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var wordmarkWidth = 137.0

    @State private var powerSaving = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var still: Bool { reduced || voiceOver || typeSize.isAccessibilitySize || powerSaving }

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    private var livePreviewContent: some View {
        GeometryReader { viewport in
            VStack(spacing: 0) {
                VStack(spacing: Theme.Spacing.lg) {
                    Image("HadithlyWordmark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: min(wordmarkWidth, viewport.size.width * 0.68))
                        .accessibilityLabel(Text(verbatim: "Hadithly"))
                        .padding(.top, Theme.Spacing.xl)
                        .opacity(0)
                        .accessibilityHidden(true)
                    Spacer(minLength: Theme.Spacing.md)
                    if still || motion.failed {
                        CollectionCover(position: 1)
                            .frame(height: min(220, viewport.size.height * 0.3))
                            .modifier(OnboardingStagger(index: 0, count: 2))
                            .accessibilityHidden(true)
                    } else {
                        let stageWidth = viewport.size.width
                        ZStack {
                            if !motion.fullScreenFalling && !motion.sceneRetired {
                                WelcomeRealityStage(scene: scene, motion: motion)
                                    .equatable()
                                    .opacity(motion.shelfVisible ? 0 : 1)
                                    .animation(.easeInOut(duration: 0.55), value: motion.shelfVisible)
                                    .allowsHitTesting(false)
                            }
                            WelcomeStellarLight(active: motion.stellarGlow)
                                .blendMode(.screen)
                            if motion.flightMode && !motion.fullScreenFalling {
                                WelcomeShelf(position: $flightPosition, clearEdges: true, active: motion.shelfVisible)
                                    .opacity(motion.shelfVisible ? 1 : 0)
                                    .blur(radius: motion.shelfVisible ? 0 : 5)
                                    .animation(.easeInOut(duration: 0.55), value: motion.shelfVisible)
                                    .allowsHitTesting(motion.shelfVisible)
                                    .accessibilityHidden(!motion.shelfVisible)
                            }
                        }
                        .modifier(OnboardingStagger(index: 0, count: 2))
                        .frame(height: min(410, viewport.size.height * 0.56))
                        .frame(maxWidth: .infinity)
                        .overlay {
                            if !motion.flightMode || (motion.fullScreenFalling && motion.shelfVisible) {
                                Color.clear
                                    .contentShape(Rectangle())
                                    .gesture(
                                        DragGesture(minimumDistance: 0)
                                            .updating($touchingBooks) { _, state, _ in state = true }
                                            .onChanged { value in
                                                guard motion.revealed else { return }
                                                let sign = direction == .rightToLeft ? -1.0 : 1.0
                                                motion.drag(
                                                    by: -sign
                                                        * Double(value.translation.width / max(90, stageWidth * 0.48)),
                                                    startLocation: value.startLocation,
                                                    translation: value.translation)
                                            }
                                            .onEnded { value in
                                                let sign = direction == .rightToLeft ? -1.0 : 1.0
                                                let step = max(90, stageWidth * 0.48)
                                                let tap =
                                                    abs(value.translation.width) < 6
                                                    && abs(value.translation.height) < 6
                                                let offset: Double =
                                                    tap && abs(value.location.x - stageWidth / 2) > stageWidth * 0.27
                                                    ? sign * (value.location.x > stageWidth / 2 ? 1 : -1) : 0
                                                motion.release(
                                                    projected: -sign
                                                        * Double(
                                                            (value.predictedEndTranslation.width
                                                                - value.translation.width) / step),
                                                    tap: offset, isTap: tap,
                                                    measuredVelocity: -sign * Double(value.velocity.width / step))
                                            }
                                    )
                                    .onChange(of: touchingBooks) { _, active in
                                        if !active { motion.cancelDragIfNeeded() }
                                    }
                            }
                        }
                        .onGeometryChange(for: CGRect.self) {
                            $0.frame(in: .named("hadithly.cinematic.layout"))
                        } action: {
                            motion.setShelfFrame($0)
                        }
                        .onGeometryChange(for: CGRect.self) {
                            $0.frame(in: .named("hadithly.onboarding.navigation"))
                        } action: {
                            onShelfFrameChanged($0)
                        }
                        .accessibilityHidden(!motion.shelfVisible)
                    }
                    Spacer(minLength: Theme.Spacing.md)
                    Text("la2.welcome")
                        .appFont(.largeTitle, weight: .bold)
                        .tracking(-0.8)
                        .lineSpacing(1)
                        .accessibilityAddTraits(.isHeader)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 310, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Spacing.xl)
                        .frame(maxWidth: ReadingStage.column)
                        .padding(.bottom, Theme.Spacing.md)
                        .modifier(
                            WelcomeEntrance(
                                shown: motion.revealed, delay: motion.fullScreenFalling ? 0.36 : 0.215,
                                still: still || settledEntry, duration: motion.fullScreenFalling ? 0.70 : 0.68)
                        )
                        .modifier(OnboardingStagger(index: 1, count: 2))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                actions()
                    .frame(maxWidth: ReadingStage.column)
                    .modifier(
                        WelcomeEntrance(
                            shown: motion.revealed, delay: motion.fullScreenFalling ? 0.70 : 0.305,
                            still: still || settledEntry, duration: motion.fullScreenFalling ? 0.70 : 0.68)
                    )
                    .allowsHitTesting(
                        still || settledEntry || (motion.revealed && (!motion.fullScreenFalling || motion.actionsReady))
                    )
                    .disabled(
                        !still && !settledEntry
                            && !(motion.revealed && (!motion.fullScreenFalling || motion.actionsReady))
                    )
                    .accessibilityHidden(!still && !settledEntry && motion.fullScreenFalling && !motion.actionsReady)
            }
        }
        .background {
            if motion.fullScreenFalling && !still && !motion.failed {
                GeometryReader { surface in
                    ZStack {
                        WelcomeRealityStage(scene: scene, motion: motion, fixedStudio: true)
                            .equatable()
                            .frame(width: surface.size.width, height: surface.size.height)
                            .blur(radius: motion.landingBlur)
                            .modifier(OnboardingStagger(index: 0, count: 2))
                        if !motion.fallingLightStarted && !returning {
                            Color.black.modifier(OnboardingStagger(index: 0, count: 2))
                        }
                    }
                    .frame(width: surface.size.width, height: surface.size.height)
                }
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named("hadithly.cinematic.layout"))
                } action: {
                    motion.setStageFrame($0)
                }
                .ignoresSafeArea(.container, edges: .all)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .coordinateSpace(name: "hadithly.cinematic.layout")
        .overlay {
            ZStack {
                // Do not mount an empty Button while the light is revealing:
                // accessibility must never expose an action before it exists.
                if motion.waitingForFlight && !still {
                    Button {
                        guard motion.waitingForFlight, !still else { return }
                        AppHaptics.impact(.soft)
                        onExplore()
                        motion.startFlight()
                    } label: {
                        VStack {
                            Spacer()
                            WelcomeTapShimmer()
                                .padding(.bottom, Theme.Spacing.xxl)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("onboarding.flight")
                    .transition(
                        .modifier(
                            active: WelcomeShimmerEntrance(visible: false),
                            identity: WelcomeShimmerEntrance(visible: true)))
                }
            }
            .animation(
                motion.waitingForFlight
                    ? .timingCurve(0.25, 0.46, 0.3, 1, duration: 0.65)
                    : .easeIn(duration: 0.22),
                value: motion.waitingForFlight)
        }
        .onAppear {
            settledEntry = returning
            motion.prepare(scene: scene, still: still, returning: returning)
            if still || returning {
                onWordmarkReady()
                onBackdropReady()
                onActionsReady()
            }
            motion.setActive(pageActive && phase == .active && !covered, still: still)
        }
        .task(id: covered) {
            guard !covered, !still else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            motion.checkReadiness()
        }
        .onChange(of: covered) { _, value in motion.setActive(pageActive && phase == .active && !value, still: still) }
        .onChange(of: phase) { _, value in motion.setActive(pageActive && value == .active && !covered, still: still) }
        .onChange(of: pageActive) { _, value in
            motion.setPageActive(value)
            motion.setActive(value && phase == .active && !covered, still: still)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            if ProcessInfo.processInfo.isLowPowerModeEnabled { powerSaving = true }
        }
        .onChange(of: still) { _, value in
            if value {
                onWordmarkReady()
                onBackdropReady()
                onActionsReady()
            }
            motion.setActive(pageActive && phase == .active && !covered, still: value)
        }
        .onChange(of: motion.revealed) { _, visible in if visible { onWordmarkReady() } }
        .onChange(of: motion.mediaVisible) { _, visible in if visible { onBackdropReady() } }
        .onChange(of: motion.actionsReady) { _, ready in if ready { onActionsReady() } }
        .onDisappear { motion.stop() }
    }

}

/// Keep the RealityKit surface's identity stable while SwiftUI animates the
/// title, star and background around it.
@available(iOS 18.0, *)
private struct WelcomeRealityStage: View, Equatable {
    let scene: ReaderPreset
    let motion: WelcomeOrbitMotion
    var fixedStudio = false

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.motion === rhs.motion && lhs.fixedStudio == rhs.fixedStudio && (lhs.fixedStudio || lhs.scene == rhs.scene)
    }

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            let camera = Entity()
            camera.components.set(
                PerspectiveCameraComponent(
                    near: 0.02, far: 20, fieldOfViewInDegrees: 37, fieldOfViewOrientation: .vertical))
            camera.look(at: .zero, from: [0, 0.75, 5.10], relativeTo: nil)
            content.add(camera)
            let flight = motion.flightMode || motion.fullScreenFalling
            let studio: WelcomeFlightStudio?
            if flight {
                let rig = await WelcomeFlightStudio.make(castsBookShadows: !motion.fullScreenFalling)
                studio = rig
                content.add(rig.root)
                motion.installStudio(rig)
            } else {
                studio = nil
                let lights = Entity()
                lights.name = ShelfLights.name
                lights.addChild(ShelfLights.emitter(from: ShelfLights.keyPosition, toward: [0.18, -0.12, 0.08]))
                lights.addChild(ShelfLights.emitter(from: [0.2, 1.35, 3.4], toward: .zero))
                ShelfLights.apply(to: lights, scenery: scene, dark: true)
                content.add(lights)
            }

            let models = ["bukhari", "muslim", "sunan_nasai", "abu_dawood", "tirmidhi", "ibn_majah", "mishkat"]
            var books: [Entity] = []
            do {
                let loads = WelcomeStrip.volumes.map { index in
                    Task { @MainActor in
                        try await ShelfBookModels.book(
                            ShelfBook(
                                position: index, name: models[index - 1],
                                title: ReaderModels.collections[index - 1].name),
                            lit: flight)
                    }
                }
                defer { for load in loads { load.cancel() } }
                for load in loads {
                    try Task.checkCancellation()
                    let book = try await load.value
                    studio?.attach(to: book)
                    book.isEnabled = false
                    books.append(book)
                }
                try Task.checkCancellation()
                for book in books { content.add(book) }
                let landing = motion.fullScreenFalling ? books.map { $0.clone(recursive: true) } : []
                for book in landing {
                    studio?.attachLanding(to: book)
                    book.isEnabled = false
                    content.add(book)
                }
                motion.install(books, landing: landing, camera: camera)
                motion.observe(
                    content.subscribe(to: SceneEvents.Update.self) { [weak motion = motion] event in
                        let interval = event.deltaTime
                        if Thread.isMainThread {
                            MainActor.assumeIsolated { motion?.sceneFrame(interval) }
                        } else {
                            Task { @MainActor in motion?.sceneFrame(interval) }
                        }
                    })
            } catch {
                if !Task.isCancelled { motion.fail() }
            }
        }
    }
}

private struct WelcomeStellarLight: View {
    let active: Bool

    var body: some View {
        GeometryReader { viewport in
            let size = min(viewport.size.width, viewport.size.height)
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: .white.opacity(0.74), location: 0),
                                .init(color: .white.opacity(0.32), location: 0.25),
                                .init(color: .white.opacity(0.07), location: 0.56),
                                .init(color: .clear, location: 1),
                            ],
                            center: .center, startRadius: 0, endRadius: size * 0.58)
                    )
                    .frame(width: size * 1.16, height: size * 1.16)
                ForEach([0.0, 90.0, 45.0, 135.0], id: \.self) { angle in
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.clear, .white.opacity(angle == 0 || angle == 90 ? 0.7 : 0.24), .clear],
                                startPoint: .leading, endPoint: .trailing)
                        )
                        .frame(width: size * (angle == 0 ? 0.94 : 0.62), height: 2)
                        .rotationEffect(.degrees(angle))
                        .blur(radius: 3)
                }
            }
            .position(x: viewport.size.width / 2, y: viewport.size.height / 2)
            .scaleEffect(active ? 1 : 0.86)
            .opacity(active ? 1 : 0)
            .animation(active ? .easeOut(duration: 0.19) : .easeOut(duration: 0.68), value: active)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct WelcomeShimmerEntrance: ViewModifier {
    let visible: Bool

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .blur(radius: visible ? 0 : 11)
            .offset(y: visible ? 0 : 12)
    }
}

private struct WelcomeEntrance: ViewModifier {
    let shown: Bool
    let delay: Double
    let still: Bool
    var duration: Double = 0.68

    func body(content: Content) -> some View {
        content
            .opacity(shown || still ? 1 : 0)
            .offset(y: shown || still ? 0 : 12)
            .blur(radius: shown || still ? 0 : 11)
            .animation(still ? nil : .timingCurve(0.25, 0.46, 0.3, 1, duration: duration).delay(delay), value: shown)
            .accessibilityHidden(!shown && !still)
    }
}

/// Simulator audio services can take seconds to initialize; never let them
/// block the camera, gesture handling, or the first video frame.
final class WelcomeAmbientAudio: @unchecked Sendable {
    private let queue = DispatchQueue(label: "hadithly.welcome.ambient", qos: .userInitiated)
    // Only the serial queue accesses the player.
    private var player: AVAudioPlayer?
    private var fadeGeneration = 0

    func prepare(url: URL) {
        queue.async { [self] in
            if let sound = try? AVAudioPlayer(contentsOf: url) {
                sound.numberOfLoops = -1
                sound.volume = 0
                sound.prepareToPlay()
                player = sound
            }
        }
    }

    func play(fadeDuration: TimeInterval = 1.4) {
        queue.async { [self] in
            guard let player else { return }
            fadeGeneration += 1
            if !player.isPlaying {
                try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
                _ = player.play()
            }
            player.setVolume(0.8, fadeDuration: fadeDuration)
            NSLog("Hadithly cinematic: ambient playing: %d", player.isPlaying ? 1 : 0)
        }
    }

    func fadeOut(duration: TimeInterval = 0.85) {
        queue.async { [self] in
            fadeGeneration += 1
            let generation = fadeGeneration
            player?.setVolume(0, fadeDuration: duration)
            queue.asyncAfter(deadline: .now() + duration) { [self] in
                guard fadeGeneration == generation else { return }
                player?.pause()
            }
        }
    }

    func pause() {
        queue.async { [self] in
            fadeGeneration += 1
            player?.pause()
        }
    }
}

private enum WelcomeCinematicTiming {
    static let lightRise: Double = 8.5 / 1.5
    static var canyonLightDuration: Double { lightRise }

    static func lightProgress(at elapsed: Double) -> Double {
        let t = min(1, max(0, elapsed / lightRise))
        return t * t
    }

    static let heroSettle: Double = 2.18
    static let backdropFade: Double = 1.95
}

@MainActor
@available(iOS 18.0, *)
private final class WelcomeOrbitMotion: NSObject, ObservableObject {
    @Published private(set) var revealed = false
    @Published private(set) var actionsReady = false
    @Published private(set) var mediaVisible = false
    @Published private(set) var failed = false
    @Published private(set) var stellarGlow = false
    @Published private(set) var flightMode = false
    @Published private(set) var waitingForFlight = false
    @Published private(set) var shelfVisible = false
    @Published private(set) var sceneRetired = false
    @Published private(set) var landingBlur: CGFloat = 0
    @Published private(set) var fallingLightStarted = false

    private var books: [Entity] = []
    private var landingBooks: [Entity] = []
    private var stageFrame: CGRect = .zero
    private var shelfFrame: CGRect = .zero
    private var displayedShelfFrame: CGRect = .zero
    private var camera: Entity?
    private var lastFlightProgress: Double?
    private var flightStudio: WelcomeFlightStudio?
    private var link: CADisplayLink?
    private var sceneSubscription: EventSubscription?
    private var warmFrames = 0
    private var previous: CFTimeInterval?
    private var elapsed: Double = 0
    private var active = false
    private var pageResumeHold: Double = 0
    private var skipNextFrame = false
    private var still = false
    private var prepared = false
    private var returning = false
    private var mediaStarted = false
    private var mediaCueTask: Task<Void, Never>?

    private enum Sequence: String { case gallery, tunnel, stellar, overhead, flight, falling, fallingClassic }
    private var sequence: Sequence = .falling
    var fullScreenFalling: Bool { sequence == .falling }
    func setStageFrame(_ frame: CGRect) {
        guard frame.width > 0, frame.height > 0 else { return }
        if abs(stageFrame.width - frame.width) > 0.5 || abs(stageFrame.height - frame.height) > 0.5 {
            NSLog(
                "Hadithly gallery: render surface %.1fx%.1f, origin %.1f, %.1f",
                frame.width, frame.height, frame.minX, frame.minY)
        }
        stageFrame = frame
    }
    func setShelfFrame(_ frame: CGRect) {
        guard frame.width > 0, frame.height > 0 else { return }
        shelfFrame = frame
        if !revealed || displayedShelfFrame.isEmpty { displayedShelfFrame = frame }
    }

    @discardableResult
    private func advanceShelfLayout(_ dt: Double) -> Bool {
        guard !shelfFrame.isEmpty, displayedShelfFrame != shelfFrame else { return false }
        let amount = CGFloat(1 - exp(-14 * dt))
        func advance(_ current: CGFloat, to target: CGFloat) -> CGFloat {
            abs(current - target) <= 0.10 ? target : current + (target - current) * amount
        }
        displayedShelfFrame = CGRect(
            x: advance(displayedShelfFrame.minX, to: shelfFrame.minX),
            y: advance(displayedShelfFrame.minY, to: shelfFrame.minY),
            width: advance(displayedShelfFrame.width, to: shelfFrame.width),
            height: advance(displayedShelfFrame.height, to: shelfFrame.height))
        return true
    }
    private var flightStart: Double?
    private var flightTime: Double { flightStart.map { max(0, elapsed - $0) } ?? 0 }
    private var cursor = 3.0
    private var dragStart: Double?
    private var pressedBook: Int?
    private var pressedBookPosition: Double?
    private var pressAmounts: [Int: Double] = [:]
    private var pendingTapPulses: Set<Int> = []
    private var dragRecoveryTask: Task<Void, Never>?
    private var target: Double?
    private var coastVelocity: Double?
    private var idleDriven = false
    private var velocity = 0.0
    private var idleAfter = 4.0
    private var idleAnnounced = false
    private var settleTime: Double {
        switch sequence {
        case .stellar: 3.16
        case .overhead: 3.05
        case .flight: 2.40
        case .falling: 2.53
        case .fallingClassic: 1.85
        case .gallery, .tunnel: 2.65
        }
    }
    private var mediaTime: Double { fullScreenFalling ? WelcomeCinematicTiming.heroSettle : settleTime + 1.0 }
    var mediaFadeDuration: Double { fullScreenFalling ? WelcomeCinematicTiming.backdropFade : 0.9 }
    private var sequenceTime: Double { flightMode ? flightTime : elapsed }
    private var shelfHandoffTime: Double {
        sequence == .falling ? WelcomeCinematicTiming.heroSettle : sequence == .fallingClassic ? 1.12 : 1.68
    }

    func prepare(scene: ReaderPreset, still: Bool, returning: Bool) {
        guard !prepared else { return }
        prepared = true
        self.still = still
        self.returning = returning
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        let variant = FileManager.default.temporaryDirectory.appendingPathComponent("hadithly-ui-intro-variant")
        if let raw = try? String(contentsOf: variant, encoding: .utf8),
            let selected = Sequence(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines))
        {
            sequence = selected
        }
        #endif
        if returning { sequence = .falling }
        flightMode = sequence == .flight || sequence == .falling || sequence == .fallingClassic
        idleAfter = settleTime + 1.35
        if returning && !still {
            // A Back action enters the same interactive destination, not
            // the introductory fall. Restore all clocks to their settled state.
            let start = WelcomeCinematicTiming.canyonLightDuration
            flightStart = start
            elapsed = start + max(mediaTime + mediaFadeDuration, settleTime + 1.4)
            idleAfter = elapsed + 2.8
            shelfVisible = true
            revealed = true
            fallingLightStarted = true
            actionsReady = true
            mediaVisible = true
        }
        NSLog("Hadithly gallery intro: %@", sequence.rawValue)
        guard !still else {
            revealed = true
            actionsReady = true
            return
        }
    }

    func installStudio(_ studio: WelcomeFlightStudio) { flightStudio = studio }

    func install(_ models: [Entity], landing: [Entity], camera: Entity) {
        books = models
        landingBooks = landing
        self.camera = camera
        // Full-screen falling uses real illumination even during warm-up,
        // so the geometry remains opaque. Other historical variants retain
        // their legacy opacity envelopes.
        draw()
        if !fullScreenFalling {
            for book in books {
                book.isEnabled = true
                book.components.set(OpacityComponent(opacity: 0.001))
            }
        }
    }

    func observe(_ subscription: EventSubscription) {
        sceneSubscription?.cancel()
        sceneSubscription = subscription
    }

    func sceneFrame(_ deltaTime: Double) {
        guard !failed, !shelfVisible || fullScreenFalling else { return }
        if warmFrames < 3 {
            warmFrames += 1
            if warmFrames == 3 {
                NSLog("Hadithly gallery: scene ready")
                NotificationCenter.default.post(name: .init("HadithlyWelcomeSceneReady"), object: nil)
            }
            return
        }
        guard active, !still else { return }
        frame(min(0.12, max(0, deltaTime)))
    }

    func checkReadiness() {
        if active && !failed && (returning || (!revealed && !waitingForFlight)) && (books.isEmpty || warmFrames < 3) {
            NSLog("Hadithly gallery: scene warm-up timed out; showing native fallback")
            fail()
        }
    }

    func fail() {
        failed = true
        NotificationCenter.default.post(name: .init("HadithlyWelcomeSceneReady"), object: nil)
        resumeIfReady()
    }

    func setPageActive(_ value: Bool) {
        guard fullScreenFalling, revealed, value else { return }
        // Preserve the exact saved row while the returning page fades in.
        // A real touch can take over immediately.
        pageResumeHold = 0.43
    }

    func setActive(_ active: Bool, still: Bool) {
        if active && !self.active { skipNextFrame = true }
        if !active || still {
            dragRecoveryTask?.cancel()
            dragRecoveryTask = nil
            dragStart = nil
            pressedBook = nil
            pressedBookPosition = nil
            pendingTapPulses.removeAll()
        }
        self.active = active
        self.still = still
        if still {
            revealed = true
            actionsReady = true
            pause()
            return
        }
        if active { resumeIfReady() } else { pause() }
    }

    private func resumeIfReady() {
        guard active, !still, !books.isEmpty || failed || sceneRetired else { return }
        if (failed || (shelfVisible && !fullScreenFalling) || sceneRetired) && link == nil {
            let display = CADisplayLink(target: self, selector: #selector(tick(_:)))
            display.add(to: .main, forMode: .common)
            link = display
        }
        if returning && !mediaStarted { cueMediaIfNeeded() }
    }

    private func pause() {
        link?.invalidate()
        link = nil
        previous = nil
    }

    func stop() {
        active = false
        mediaCueTask?.cancel()
        mediaCueTask = nil
        dragRecoveryTask?.cancel()
        dragRecoveryTask = nil
        pause()
        sceneSubscription?.cancel()
        sceneSubscription = nil
    }

    @objc private func tick(_ display: CADisplayLink) {
        let dt = previous.map { max(0, min(0.05, display.timestamp - $0)) } ?? 0
        previous = display.timestamp
        frame(dt)
    }

    func startFlight() {
        guard flightMode, waitingForFlight, flightStart == nil else { return }
        waitingForFlight = false
        flightStart = elapsed
        NSLog("Hadithly gallery: flight started")
    }

    private func frame(_ dt: Double) {
        guard active, !still else { return }
        if skipNextFrame {
            skipNextFrame = false
            return
        }
        if pageResumeHold > 0 {
            pageResumeHold = max(0, pageResumeHold - dt)
            if fullScreenFalling && revealed && advanceShelfLayout(dt) { drawFlight() }
            return
        }
        elapsed += dt
        if flightMode, !failed, flightStart == nil {
            if fullScreenFalling && !fallingLightStarted {
                fallingLightStarted = true
            }
            let readyAt = fullScreenFalling ? WelcomeCinematicTiming.canyonLightDuration : 1.60
            if !waitingForFlight && elapsed >= readyAt {
                waitingForFlight = true
                if fullScreenFalling { NSLog("Hadithly gallery: canyon-like light sweep settled") }
            }
            #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
            let autoAt = fullScreenFalling ? readyAt + 1.25 : sequence == .fallingClassic ? 6.5 : 3.65
            if waitingForFlight && elapsed >= autoAt && ProcessInfo.processInfo.arguments.contains("-AutoWelcomeFlight")
            {
                startFlight()
            }
            #endif
            drawFlight()
            return
        }
        // Missing geometry must not strand the user in an invisible waiting state.
        if flightMode && failed && flightStart == nil { flightStart = elapsed }
        let t = sequenceTime
        if !flightMode {
            advanceGallery(dt)
            let glow = sequence == .stellar && elapsed >= 0.96 && elapsed < 1.28
            if stellarGlow != glow { stellarGlow = glow }
            draw()
        } else if !sceneRetired && !failed {
            if fullScreenFalling && revealed {
                advanceShelfLayout(dt)
                advanceGallery(dt)
                advanceBookPress(dt)
            }
            drawFlight()
        }
        // The flying books leave the camera, and the *actual* native shelf
        // resolves in its final position. No approximation of a second shelf.
        if flightMode && !failed && !shelfVisible && t >= shelfHandoffTime {
            shelfVisible = true
            // Continue on the display clock when the RealityView becomes
            // transparent; its render callbacks may pause while deallocating.
            // The outgoing geometry keeps moving until the crossfade ends.
            if !fullScreenFalling {
                sceneSubscription?.cancel()
                sceneSubscription = nil
                resumeIfReady()
            }
            idleAfter = elapsed + (fullScreenFalling ? max(2.8, mediaTime - t + 0.9) : 3.2)
            if !fullScreenFalling { scheduleMediaCue(after: max(0, mediaTime - t)) }
            NSLog("Hadithly gallery: native welcome shelf handed off")
        }
        if !revealed && t >= settleTime { revealed = true }
        if !actionsReady && t >= settleTime + (fullScreenFalling ? 1.40 : 0) { actionsReady = true }
        if flightMode && shelfVisible && !fullScreenFalling && !sceneRetired && t >= settleTime + 0.10 {
            sceneRetired = true
            sceneSubscription?.cancel()
            sceneSubscription = nil
            books.removeAll()
            camera = nil
            flightStudio = nil
            resumeIfReady()
        }
        if t >= mediaTime { cueMediaIfNeeded() }
        // Native shelf owns its own idle scrolling. The flight's final clock
        // has no purpose after the scenic media has been started.
        if flightMode && shelfVisible && !fullScreenFalling && mediaStarted {
            link?.invalidate()
            link = nil
            previous = nil
        }
    }

    private func scheduleMediaCue(after delay: Double) {
        mediaCueTask?.cancel()
        mediaCueTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.cueMediaIfNeeded()
        }
    }

    private func cueMediaIfNeeded() {
        guard active, !mediaStarted else { return }
        mediaStarted = true
        mediaVisible = true
        // The static landscape fades in at the exact cue, even if the
        // decoder is slow. Video fades over it when its first frame arrives.
        NSLog("Hadithly cinematic: background cue")
    }

    // Touch holds the actual current position, including while a fling or idle
    // advance is in flight. No SwiftUI state is published for individual frames.
    func drag(by offset: Double, startLocation: CGPoint, translation: CGSize) {
        guard active, revealed, !still else { return }
        pageResumeHold = 0
        if let recovery = dragRecoveryTask {
            recovery.cancel()
            dragRecoveryTask = nil
            dragStart = nil
        }
        if dragStart == nil {
            dragStart = cursor
            target = nil
            coastVelocity = nil
            idleDriven = false
            velocity = 0
            idleAnnounced = false
            if fullScreenFalling, let hit = bookHit(at: startLocation) {
                pressedBook = hit
                pendingTapPulses.remove(hit)
                let count = Double(landingBooks.count)
                pressedBookPosition = Double(hit) + ((cursor - Double(hit)) / count).rounded() * count
                pressAmounts[hit] = max(pressAmounts[hit] ?? 0, 0.05)
            }
            NSLog("Hadithly gallery: drag began")
        }
        if hypot(translation.width, translation.height) > 8 {
            pressedBook = nil
            pressedBookPosition = nil
        }
        cursor = (dragStart ?? cursor) + offset
        idleAfter = elapsed + (fullScreenFalling ? 1.25 : 2.8)
        draw()
    }

    func release(projected: Double, tap: Double, isTap: Bool = false, measuredVelocity: Double = 0) {
        dragRecoveryTask?.cancel()
        dragRecoveryTask = nil
        guard active, dragStart != nil else { return }
        dragStart = nil
        let tappedBook = isTap ? pressedBookPosition : nil
        if let index = isTap ? pressedBook : nil, (pressAmounts[index] ?? 0) < 0.42 {
            pendingTapPulses.insert(index)
        }
        pressedBook = nil
        pressedBookPosition = nil
        if fullScreenFalling {
            idleDriven = false
            let estimated = abs(measuredVelocity) > 0.35 ? measuredVelocity : projected / 0.25
            let speed = estimated.isFinite ? min(28, max(-28, estimated)) : 0
            if isTap {
                // A tap selects the actual hit book, even while the carousel
                // is moving. It applies no fling velocity.
                coastVelocity = nil
                target = tappedBook ?? (cursor + tap).rounded()
                velocity = 0
                if tappedBook != nil { AppHaptics.impact(.soft, intensity: 0.55) }
            } else if abs(speed) > 0.80 {
                coastVelocity = speed
                target = nil
                velocity = speed
            } else {
                coastVelocity = nil
                target = cursor.rounded()
                velocity = speed
            }
            idleAfter = elapsed + 1.25
            NSLog("Hadithly gallery: released at %.2f books/s", speed)
        } else {
            let throwDistance = min(1.4, max(-1.4, projected * 0.55))
            target = (cursor + throwDistance + tap).rounded()
            velocity = min(5.5, max(-5.5, projected / 0.25))
            idleAfter = elapsed + 2.8
        }
    }

    func cancelDragIfNeeded() {
        guard active, dragStart != nil else { return }
        // GestureState can reset before onEnded is delivered by SwiftUI.
        // Recover a cancelled gesture only after the real release has had
        // a chance to deliver its velocity; a new touch cancels recovery.
        dragRecoveryTask?.cancel()
        dragRecoveryTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(75)) } catch { return }
            guard let self else { return }
            self.dragRecoveryTask = nil
            self.release(projected: 0, tap: 0)
        }
    }

    // Project the same rendered book transforms used by drawFullScreenFalling,
    // so empty space is not treated as a pressed book and narrow side covers
    // can still receive taps. The overlay's local point is translated into
    // the fixed scene coordinate space.
    private func bookHit(at point: CGPoint) -> Int? {
        guard !landingBooks.isEmpty, stageFrame.height > 0, shelfFrame.width > 0 else { return nil }
        let location = CGPoint(x: shelfFrame.minX + point.x, y: shelfFrame.minY + point.y)
        let tangent = tan(37.0 * Double.pi / 360)
        var closest: (index: Int, depth: Double)?
        for (index, book) in landingBooks.enumerated() where book.isEnabled {
            let position = book.position
            let depth = -4.35 - Double(position.z)
            guard depth > 0.04 else { continue }
            let pixels = Double(stageFrame.height) / (2 * depth * tangent)
            let x = Double(stageFrame.midX) + Double(position.x) * pixels
            let y = Double(stageFrame.midY) - (Double(position.y) - 0.06) * pixels
            let halfWidth = 0.34 * Double(book.scale.x) * pixels
            let halfHeight = 0.50 * Double(book.scale.y) * pixels
            guard abs(Double(location.x) - x) <= halfWidth + 4,
                abs(Double(location.y) - y) <= halfHeight + 4
            else { continue }
            if closest.map({ depth < $0.depth }) ?? true { closest = (index, depth) }
        }
        return closest?.index
    }

    private func advanceBookPress(_ dt: Double) {
        // Each book owns its own release envelope. Rapid taps on a neighbor
        // do not snap the previous book back to its unpressed transform.
        for index in Array(pressAmounts.keys) {
            let pulse = pendingTapPulses.contains(index)
            let goal = index == pressedBook || pulse ? 1.0 : 0.0
            let previous = pressAmounts[index] ?? 0
            let rate = goal > previous ? 19.0 : 13.0
            let amount = goal + (previous - goal) * exp(-rate * dt)
            if pulse && amount >= 0.42 { pendingTapPulses.remove(index) }
            if goal == 0, amount < 0.001 {
                pressAmounts.removeValue(forKey: index)
            } else {
                pressAmounts[index] = abs(goal - amount) < 0.001 ? goal : amount
            }
        }
    }

    private func advanceGallery(_ dt: Double) {
        if !revealed {
            if sequence == .stellar {
                let t = min(1, max(0, (elapsed - 1.18) / 1.91))
                let opening = 1 - pow(1 - t, 3)
                cursor = 3 + 3 * opening
            } else if sequence == .overhead {
                cursor = 3  // Keep the central Bukhari book anchored throughout the camera move.
            } else {
                let travel = Self.smooth((elapsed - 0.40) / 2.18)
                let start = sequence == .gallery ? 1.0 : 6.0
                cursor = start + (3 - start) * travel
            }
            return
        }
        guard dragStart == nil else { return }
        if fullScreenFalling, let coast = coastVelocity {
            // Exponential friction integrates actual displacement; a quick
            // flick is not truncated to one or two items. Snap only when
            // the remaining velocity is small, preserving it into the spring.
            let friction = 4.3
            let decay = exp(-friction * dt)
            cursor += coast * (1 - decay) / friction
            let next = coast * decay
            velocity = next
            if abs(next) < 0.52 {
                coastVelocity = nil
                target = (cursor + next / friction).rounded()
            } else {
                coastVelocity = next
            }
            return
        }
        if let target {
            // Stable, critically damped release. Catching it again preserves
            // its current displayed position, rather than jumping to a snap.
            let omega = fullScreenFalling ? (idleDriven ? 4.8 : 8.3) : 12.0
            let displacement = cursor - target
            let term = velocity + omega * displacement
            let decay = exp(-omega * dt)
            cursor = target + (displacement + term * dt) * decay
            velocity = (velocity - omega * term * dt) * decay
            if abs(cursor - target) < 0.001 && abs(velocity) < 0.01 {
                cursor = target
                self.target = nil
                velocity = 0
                if fullScreenFalling && !idleDriven {
                    idleAfter = elapsed + 1.25
                    NSLog("Hadithly gallery: flick settled at %.2f", cursor)
                }
            }
        } else if elapsed >= idleAfter {
            if fullScreenFalling {
                idleDriven = true
                target = cursor.rounded() + 1
                velocity = 0
                idleAfter = elapsed + 3.65
                return
            }
            if !idleAnnounced {
                NSLog("Hadithly gallery: idle resumed")
                idleAnnounced = true
            }
            let speed = 1.0 / 3.2
            velocity = speed * Self.smooth((elapsed - idleAfter) / 0.85)
            cursor += velocity * dt
        }
    }

    private func draw() {
        if flightMode {
            drawFlight()
            return
        }
        // A close-up, not a distant revolving ring: only the centered book and
        // its immediate neighbors are in the light. The invisible rear lane
        // wraps continuously, making both drag and idle scroll unlimited.
        let arrival = Self.smooth(elapsed / 0.59)
        let revealNeighbors = Self.smooth((elapsed - 0.48) / 1.25)
        let dolly = Self.smooth(elapsed / (settleTime - 0.07))
        let intro = 1 - dolly
        let cameraDistance: Double
        let elevation: Double
        switch sequence {
        case .gallery:
            cameraDistance = 4.16 + 0.55 * intro
            elevation = 0.58 + 0.14 * intro
        case .tunnel:
            cameraDistance = 4.16 - 0.77 * intro
            elevation = 0.58 + 1.00 * intro
        case .stellar:
            cameraDistance = 4.16 + 0.66 * (1 - Self.smooth(elapsed / 1.05))
            elevation = 0.58
        case .flight, .falling, .fallingClassic:
            cameraDistance = 4.16
            elevation = 0.58
        case .overhead:
            // Camera on a single, constant-orientation arc around the scene.
            // Start well short of the vertical look-at singularity and finish
            // exactly on the established interactive gallery camera.
            let travel = Self.smoother((elapsed - 0.32) / 2.60)
            let endAngle = atan2(0.58 - 0.04, 4.16)
            let startAngle = 74.0 * Double.pi / 180
            let angle = startAngle + (endAngle - startAngle) * travel
            let radius = 5.45 + (hypot(4.16, 0.58 - 0.04) - 5.45) * travel
            cameraDistance = radius * cos(angle)
            elevation = 0.04 + radius * sin(angle)
        }
        camera?.look(at: [0, 0.04, 0], from: [0, Float(elevation), Float(cameraDistance)], relativeTo: nil)

        let count = Double(books.count)
        guard count > 0 else { return }
        for (index, book) in books.enumerated() {
            var offset = (Double(index) - cursor + count / 2).truncatingRemainder(dividingBy: count)
            if offset < 0 { offset += count }
            offset -= count / 2
            let rank = abs(offset)
            let side = offset.sign == .minus ? -1.0 : 1.0
            let focus = exp(-rank * rank * 0.86)
            let edge = 1 - Self.smooth((rank - 1.85) / 0.65)
            let neighbor = focus + (1 - focus) * revealNeighbors
            var opacity = arrival * edge * neighbor
            let spread = sequence == .gallery ? 0.94 + 0.06 * dolly : 1.12 - 0.12 * dolly
            var x = offset * (0.90 + 0.075 * rank) * spread
            var y =
                0.02 + 0.18 * min(2, rank) - 0.27 * (1 - arrival)
                + (sequence == .tunnel ? 0.28 * intro * side * min(rank, 1.5) : 0)
            var z = 0.78 * focus - 0.46 * min(rank, 2.5) + (sequence == .tunnel ? 0.15 * intro * focus : 0)
            var yaw = -side * min(1.12, 0.74 * rank) - 0.91 * (1 - arrival) * focus
            var roll = -side * min(0.13, 0.060 * rank) + (sequence == .tunnel ? 0.19 * intro : 0)
            var scale = 1.64 - 0.26 * min(rank, 2) + 0.08 * intro * focus
            var pitch = 0.0

            if sequence == .stellar && elapsed < settleTime {
                // All seven volumes are pulled into one readable central stack.
                // The flash releases the stack into a curved gallery with a
                // fast initial expansion and a long, gentle ease-out.
                let lane = Double(index - 3)
                let ring = abs(lane)
                let theta = Double(index) * 2 * Double.pi / count + 0.4
                let delay = 0.027 * Double((index + 4) % books.count)
                let collect = Self.smooth((elapsed - 0.12 - delay) / 0.68)
                let visibility = Self.smooth((elapsed - delay) / 0.20)
                let t = min(1, max(0, (elapsed - 1.12 - ring * 0.022) / 1.98))
                let form = 1 - pow(1 - t, 3)
                let curve = sin(form * .pi)
                let stackX = lane * 0.062
                let stackY = lane * 0.039
                let stackZ = 0.81 - 0.22 * ring - (lane > 0 ? 0.09 : 0)
                // Start visibly inside the shot, in a spiral of individual
                // covers; curl into the stack instead of teleporting there.
                let curl = theta + 0.95 * collect
                let incomingX = sin(curl) * 1.57
                let incomingY = cos(curl) * 1.09
                let gatheredX = incomingX * (1 - collect) + stackX * collect
                let gatheredY = incomingY * (1 - collect) + stackY * collect
                let gatheredZ = (-0.60 + 0.13 * ring) * (1 - collect) + stackZ * collect
                x = gatheredX * (1 - form) + x * form
                y = gatheredY * (1 - form) + y * form + 0.22 * curve * sin(theta)
                z = gatheredZ * (1 - form) + z * form + 0.25 * curve
                yaw = (sin(theta) * 0.91 * (1 - collect) - lane * 0.035 * collect) * (1 - form) + yaw * form
                roll = (cos(theta) * 0.50 * (1 - collect) - lane * 0.034 * collect) * (1 - form) + roll * form
                pitch = sin(theta) * 0.26 * (1 - collect) * (1 - form)
                scale = (0.74 + 0.45 * collect) * (1 - form) + scale * form
                opacity = visibility * (1 - form) + opacity * form
            }

            var orientation =
                simd_quatf(angle: Float(yaw), axis: [0, 1, 0]) * simd_quatf(angle: Float(pitch), axis: [1, 0, 0])
                * simd_quatf(angle: Float(roll), axis: [0, 0, 1])

            if sequence == .overhead && elapsed < settleTime {
                // Editorial overhead composition: actual books resting in
                // space, all readable, no independent spinning. Preserve
                // left/right lanes while the camera descends.
                let starts: [(Double, Double, Double, Double, Double)] = [
                    (-0.78, 0.06, -1.02, -0.19, 0.08),
                    (-1.04, 0.10, -0.03, 0.14, -0.05),
                    (-0.82, -0.03, 1.02, -0.12, 0.10),
                    (0.00, 0.15, 0.00, 0.02, -0.04),
                    (0.80, 0.03, 1.02, 0.18, 0.06),
                    (1.04, 0.09, 0.02, -0.13, -0.07),
                    (0.81, -0.02, -1.02, 0.17, 0.09),
                ]
                let start = starts[index]
                let align = Self.smoother((elapsed - 0.34) / 2.57)
                let appear = Self.smooth(elapsed / 0.36)
                // Interpolate positions in world space; no crossing paths, no
                // changes of pivot. The central book stays visually anchored.
                x = start.0 * (1 - align) + x * align
                y = start.1 * (1 - align) + y * align
                z = start.2 * (1 - align) + z * align
                scale = 0.80 * (1 - align) + scale * align
                opacity = appear * (1 - align) + opacity * align
                let flat =
                    simd_quatf(angle: Float(start.3), axis: [0, 1, 0])
                    * simd_quatf(angle: Float(-1.40 + start.4), axis: [1, 0, 0])
                orientation = simd_slerp(flat, orientation, Float(align))
            }

            book.isEnabled = opacity > 0.001
            book.components.set(OpacityComponent(opacity: Float(opacity)))
            book.position = [Float(x), Float(y), Float(z)]
            book.scale = SIMD3(repeating: Float(scale))
            book.orientation = orientation
        }
    }

    private func drawFlight() {
        guard !books.isEmpty else { return }
        if sequence == .falling {
            drawFullScreenFalling()
            return
        }
        if sequence == .fallingClassic {
            drawFallingBooks()
            return
        }
        let time = flightTime
        let inFlight = flightStart != nil
        let progress = inFlight ? Self.smoother(time / 2.48) : 0
        let cameraZ = 7.15 - 10.50 * progress
        let cameraY = 0.75 - 0.37 * sin(progress * .pi) - 0.17 * progress
        let cameraX = 0.14 * sin(progress * 2 * .pi)
        flightStudio?.update(time: elapsed, progress: progress)
        // Keep a stable render surface; only the actual camera moves.
        if lastFlightProgress != progress {
            lastFlightProgress = progress
            camera?.look(
                at: [Float(cameraX * 0.25), 0.04, Float(cameraZ - 4.0)],
                from: [Float(cameraX), Float(cameraY), Float(cameraZ)], relativeTo: nil)
            if let camera {
                let fov = Float(37 + 8 * sin(progress * .pi))
                camera.components.set(
                    PerspectiveCameraComponent(
                        near: 0.02, far: 25, fieldOfViewInDegrees: fov, fieldOfViewOrientation: .vertical))
            }
        }

        // Loose, asymmetric suspended composition with a clear central passage.
        // The spatial arrangement, camera and final shelf share one set of
        // real assets. Their passing trajectories exit horizontally before they
        // can intersect the internal top or bottom of the render surface.
        let positions: [(Double, Double, Double, Double, Double, Double)] = [
            (-0.88, 0.59, 2.10, -0.35, -0.16, 0.12),
            (1.02, -0.55, 1.05, 0.31, 0.23, -0.14),
            (-0.94, -0.57, 0.15, -0.22, 0.11, 0.07),
            (0.47, 0.18, -2.44, 0.10, -0.16, -0.06),
            (1.11, 0.72, -0.26, 0.33, -0.23, 0.13),
            (-0.12, 1.22, -1.38, -0.32, 0.18, -0.10),
            (0.24, -1.08, -1.69, 0.25, 0.17, 0.09),
        ]
        let floatClock = flightStart.map { $0 + 0.46 * (1 - exp(-time / 0.46)) } ?? elapsed
        let appear = Self.smooth((elapsed - 0.12) / 0.67)
        for (index, book) in books.enumerated() {
            let p = positions[index]
            let phase = Double(index) * 1.12
            let drift = sin(floatClock * 0.95 + phase)
            let ox = p.0 + 0.035 * sin(floatClock * 0.72 + phase)
            let oy = p.1 + 0.065 * drift
            let oz = p.2 + 0.045 * cos(floatClock * 0.67 + phase)
            let oldOrientation =
                simd_quatf(angle: Float(p.3 + 0.035 * drift), axis: [0, 1, 0])
                * simd_quatf(angle: Float(p.4), axis: [1, 0, 0])
                * simd_quatf(angle: Float(p.5), axis: [0, 0, 1])
            let distance = cameraZ - oz
            let threshold = max(4.9, abs(oy) * 3.4 + 2.1)
            let pass = inFlight ? Self.smoother((threshold - distance) / 2.5) : 0
            let side = p.0 < 0 ? -1.0 : 1.0
            let x = ox + side * 2.8 * pass
            let y = oy * (1 - 0.58 * pass)
            let departure = 1 - Self.smooth((-distance + 0.58) / 0.77)
            book.position = [Float(x), Float(y), Float(oz)]
            book.orientation = oldOrientation
            let scale = Float(0.98 + 0.045 * Double(index % 3))
            if book.scale.x != scale { book.scale = SIMD3(repeating: scale) }
            let opacity = Float(appear * departure)
            if book.components[OpacityComponent.self]?.opacity != opacity {
                book.components.set(OpacityComponent(opacity: opacity))
            }
            if book.isEnabled != (opacity > 0.001) { book.isEnabled = opacity > 0.001 }
        }
    }

    /// One uninterrupted, full-bleed perspective view. Falling books occupy
    /// different depth planes; the camera physically moves between them.
    /// The destination is a separate world-space row, not a screen cut.
    private func drawFullScreenFalling() {
        let t = flightTime
        let flying = flightStart != nil
        let travel = flying ? Self.smoother(t / WelcomeCinematicTiming.heroSettle) : 0
        let startZ = 7.20
        let endZ = -4.35
        let rowZ = -9.35
        let field = 37.0
        let tangent = tan(field * .pi / 360)
        let cameraZ = startZ + (endZ - startZ) * travel
        // Straight optical axis; only Z changes, with a smooth stop.
        let cameraX = 0.0
        let cameraY = 0.06
        if lastFlightProgress != travel {
            lastFlightProgress = travel
            camera?.components.set(
                PerspectiveCameraComponent(
                    near: 0.035, far: 35, fieldOfViewInDegrees: Float(field), fieldOfViewOrientation: .vertical))
            camera?.look(
                at: [Float(cameraX), Float(cameraY), Float(cameraZ - 4)],
                from: [Float(cameraX), Float(cameraY), Float(cameraZ)], relativeTo: nil)
        }
        let height = stageFrame.height > 0 ? Double(stageFrame.height) : 900
        let width = stageFrame.width > 0 ? Double(stageFrame.width) : 420
        let aspect = width / height
        let rowDistance = endZ - rowZ
        let unit = 2 * rowDistance * tangent / height
        let desiredY =
            displayedShelfFrame.height > 0 && stageFrame.height > 0
            ? Double(stageFrame.midY - displayedShelfFrame.midY) : 36
        let rowY = 0.06 + desiredY * unit
        let rowWidth = displayedShelfFrame.width > 0 ? Double(displayedShelfFrame.width) : width
        let rowHeight = displayedShelfFrame.height > 0 ? Double(displayedShelfFrame.height) : 410
        let coverWidth = min(rowWidth * 0.43, rowHeight * 0.65)
        let stride = (coverWidth + Double(Theme.Spacing.md)) * unit
        let coverScale = coverWidth * unit / 0.68
        flightStudio?.update(time: elapsed, progress: travel, landing: true, rowY: Float(rowY), rowZ: Float(rowZ))

        // Projected-size strata and alternating phase slots keep each side
        // balanced across the whole loop. One intentional foreground book,
        // midground companions, quieter distant books; the optical axis is
        // mostly empty. Irregular, bounded drift rather than random clumps.
        let lanes: [(x: Double, z: Double, phase: Double, yaw: Double, spin: Double, coverage: Double)] = [
            (-0.86, 1.15, 0.78, 1.38, 1, 0.27),  // Ibn Majah: left foreground
            (0.76, -0.55, 0.45, 2.66, -1, 0.22),  // Tirmidhi: mid-right
            (-0.58, 0.35, 0.43, -2.93, 1, 0.23),  // Muslim: mid-left
            (0.57, 2.00, 0.20, -2.00, 1, 0.34),  // Bukhari: leading book
            (0.83, -2.25, 0.70, 5.13, -1, 0.17),  // Nasa'i: distant right
            (-0.73, -1.15, 0.09, 0.49, -1, 0.18),  // Abu Dawud: distant left
            (1.04, -2.95, 0.95, 0.61, 1, 0.14),  // Mishkat: edge accent
        ]
        let period = 7.9
        for (i, book) in books.enumerated() {
            if shelfVisible {
                if book.isEnabled { book.isEnabled = false }
                continue
            }
            let lane = lanes[i]
            let clock = flightStart ?? elapsed
            let initial = (clock / period + lane.phase).truncatingRemainder(dividingBy: 1)
            let phase = initial + (flying ? t / period : 0)
            let spin = lane.yaw + phase * 2 * .pi * lane.spin
            let halfHeight = (startZ - lane.z) * tangent
            let halfWidth = halfHeight * aspect
            let scale = Float(2 * halfHeight * lane.coverage)
            let y = halfHeight * (1.51 - phase * 3.02)
            let depth = cameraZ - lane.z
            let pass = flying ? Self.smoother((2.25 - depth) / 2.5) : 0
            let side = lane.x >= 0 ? 1.0 : -1.0
            // Similar slow drift gives the groups a common downward flow.
            let x =
                halfWidth * (lane.x + 0.085 * sin(phase * 2 * .pi + 0.7 * side))
                + 0.62 * side * pass
            let drawable = depth > 0.04 && phase < 1
            book.position = [Float(x), Float(y), Float(lane.z)]
            book.orientation =
                simd_quatf(angle: Float(spin), axis: [0, 1, 0])
                * simd_quatf(angle: Float(0.12 + 0.26 * sin(spin + Double(i))), axis: [1, 0, 0])
                * simd_quatf(angle: Float(0.16 * cos(spin * 0.5 + Double(i)) - 0.11 * side), axis: [0, 0, 1])
            if book.scale.x != scale { book.scale = SIMD3(repeating: scale) }
            if book.components[OpacityComponent.self] != nil { book.components.remove(OpacityComponent.self) }
            if book.isEnabled != drawable { book.isEnabled = drawable }
        }
        // The same frontal row and proportions as the native 2-D welcome
        // carousel, with depth, surface highlights and a stationary center light.
        // The hero stays at its actual final depth. The camera clears the
        // last falling books, then the independently lit destination is
        // revealed at a useful size. Neighbors enter after the dolly stops.
        let heroArrival = flying ? Self.smooth((t - 1.32) / 0.86) : 0
        let neighborArrival = flying ? Self.smooth((t - 2.14) / 0.72) : 0
        let blurEnvelope =
            flying
            ? 8 * Self.smooth((t - 1.24) / 0.22) * (1 - Self.smooth((t - 1.48) / 1.38))
            : 0
        let blur = CGFloat((blurEnvelope * 10).rounded() / 10)
        if landingBlur != blur { landingBlur = blur }
        let count = Double(landingBooks.count)
        guard count > 0 else { return }
        let litBook = pressedBook ?? pressAmounts.max(by: { $0.value < $1.value })?.key
        var pressLightTarget: SIMD3<Float>?
        var pressLightAmount = 0.0
        for (index, book) in landingBooks.enumerated() {
            var offset = (Double(index) - cursor + count / 2).truncatingRemainder(dividingBy: count)
            if offset < 0 { offset += count }
            offset -= count / 2
            let rank = abs(offset)
            let focus = 1 - Self.smooth(rank)
            let press = pressAmounts[index] ?? 0
            let scale = Float(coverScale * (0.88 + 0.12 * focus) * (1 - 0.034 * press))
            let entrance = index == 3 ? heroArrival : neighborArrival
            let lift = 16 * unit * (1 - entrance)
            let z = rowZ - 0.12 * min(rank, 2) - 0.025 * press
            let drawable = flying && entrance > 0.001 && rank < 3.05
            book.position = [Float(offset * stride), Float(rowY - lift), Float(z)]
            book.scale = SIMD3(repeating: scale)
            book.orientation =
                simd_quatf(angle: Float(-0.08 * max(-1, min(1, offset))), axis: [0, 1, 0])
                * simd_quatf(angle: Float(0.025 * press), axis: [1, 0, 0])
            if index == litBook, drawable, press > 0.001 {
                pressLightTarget = book.position
                pressLightAmount = press
            }
            let opacity = Float(entrance)
            if opacity < 0.999 {
                if book.components[OpacityComponent.self]?.opacity != opacity {
                    book.components.set(OpacityComponent(opacity: opacity))
                }
            } else if book.components[OpacityComponent.self] != nil {
                book.components.remove(OpacityComponent.self)
            }
            if book.isEnabled != drawable { book.isEnabled = drawable }
        }
        flightStudio?.updateBookPress(at: pressLightTarget, amount: pressLightAmount)
    }

    /// A continuous, widely staggered fall under an anchored camera. On tap
    /// each book continues from its actual position and accelerates out; the
    /// real welcome shelf fades up in that same frame, rather than jumping.
    private func drawFallingBooks() {
        let t = flightTime
        let exiting = flightStart != nil
        if lastFlightProgress == nil {
            lastFlightProgress = 0
            camera?.look(at: [0, 0, 0], from: [0, 0.15, 7.15], relativeTo: nil)
            camera?.components.set(
                PerspectiveCameraComponent(
                    near: 0.02, far: 25, fieldOfViewInDegrees: 37, fieldOfViewOrientation: .vertical))
        }
        flightStudio?.update(time: elapsed, progress: 0)
        let lanes: [(Double, Double, Double, Double, Double)] = [
            (-0.92, 0.95, 0.12, 0.30, 1),
            (1.04, -0.35, 0.39, -0.54, -1),
            (-0.68, 0.25, 0.67, 1.18, -1),
            (0.91, 0.80, 0.86, -0.86, 1),
            (0.12, -1.32, 0.02, -0.21, 1),
            (-1.20, -0.70, 0.52, 0.49, 1),
            (0.78, -1.05, 0.25, 0.90, -1),
        ]
        let period = 7.8
        let onset = Self.smooth((elapsed - 0.24) / 1.15)
        let departure = exiting ? 1 - Self.smooth((t - 0.82) / 0.78) : 1
        for (i, book) in books.enumerated() {
            let lane = lanes[i]
            let clock = flightStart ?? elapsed
            let initial = (clock / period + lane.2).truncatingRemainder(dividingBy: 1)
            let phase = initial + (exiting ? t / period + 0.34 * t * t : 0)
            let spin = lane.3 + phase * (.pi * 2) * lane.4
            let halfHeight = (7.15 - lane.1) * tan(37 * .pi / 360)
            let y = halfHeight * (0.95 - phase * 1.9)
            let drift = 0.12 * sin(phase * 2 * .pi + Double(i))
            book.position = [Float(lane.0 + drift), Float(y), Float(lane.1)]
            book.orientation =
                simd_quatf(angle: Float(spin), axis: [0, 1, 0])
                * simd_quatf(angle: Float(0.22 + 0.29 * sin(spin + Double(i))), axis: [1, 0, 0])
                * simd_quatf(angle: Float(0.21 * cos(spin * 0.5 + Double(i))), axis: [0, 0, 1])
            book.scale = SIMD3(repeating: Float(0.94 + 0.045 * Double(i % 3)))
            // Invisible at a loop seam, with no respawn or rectangular clipping.
            let envelope = Self.smooth(phase / 0.17) * (1 - Self.smooth((phase - 0.82) / 0.18))
            let opacity = Float(onset * envelope * departure)
            if book.components[OpacityComponent.self]?.opacity != opacity {
                book.components.set(OpacityComponent(opacity: opacity))
            }
            if book.isEnabled != (opacity > 0.001) { book.isEnabled = opacity > 0.001 }
        }
    }

    private static func smooth(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    private static func smoother(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * t * (t * (t * 6 - 15) + 10)
    }

}

/// The sun is effectively infinitely distant: one directional
/// source lights the books from the right/front. A restrained neutral fill
/// preserves their readable shadow detail without creating a second highlight.
@MainActor
@available(iOS 18.0, *)
private final class WelcomeFlightStudio {
    let root = Entity()
    private let key = Entity()
    private let fill = Entity()
    private let rim = Entity()
    private let spotlight = Entity()
    private let revealLight = Entity()
    private let pressSpot = Entity()
    private let shelfFill = Entity()
    private let shelfRim = Entity()
    private let environment = Entity()
    private let shelfEnvironment = Entity()
    @available(iOS 27.0, *)
    private static var shelfLayer: RenderLayer { RenderLayer("hadithly.welcome.shelf") }
    private var lastLightProgress: Double?
    private var lastLandingProgress: Double?
    private var lastRowY: Float?
    private var lastPressPosition: SIMD3<Float>?
    private var lastPressAmount = 0.0
    private static var cachedEnvironment: EnvironmentResource?

    private let sunlight = Theme.WelcomeFlightLighting.sunlight

    static func make(castsBookShadows: Bool) async -> WelcomeFlightStudio {
        let studio = WelcomeFlightStudio()
        studio.root.name = "Welcome directional sunlight"
        for light in [
            studio.key, studio.fill, studio.rim, studio.spotlight, studio.revealLight, studio.pressSpot,
            studio.shelfFill, studio.shelfRim, studio.environment, studio.shelfEnvironment,
        ] { studio.root.addChild(light) }
        if cachedEnvironment == nil {
            if let image = studio.hdrEnvironmentImage() {
                cachedEnvironment = try? await EnvironmentResource(
                    equirectangular: image, withName: "HadithlyWelcomeStudioHDR")
                NSLog("Hadithly gallery: HDR reflection probe %@", cachedEnvironment == nil ? "unavailable" : "ready")
            }
            if cachedEnvironment == nil, let image = studio.environmentImage() {
                cachedEnvironment = try? await EnvironmentResource(
                    equirectangular: image, withName: "HadithlyWelcomeStudioSDR")
            }
        }
        if let resource = cachedEnvironment {
            studio.environment.components.set(
                ImageBasedLightComponent(
                    source: .single(resource), intensityExponent: -14.0))
            studio.shelfEnvironment.components.set(
                ImageBasedLightComponent(
                    source: .single(resource), intensityExponent: -14.0))
        }
        studio.shelfFill.isEnabled = false
        studio.shelfRim.isEnabled = false
        var pressLight = SpotLightComponent(
            color: studio.sunlight, intensity: 0,
            innerAngleInDegrees: 15, outerAngleInDegrees: 28, attenuationRadius: 3.5)
        if #available(iOS 27.0, *) { pressLight.layers = [Self.shelfLayer] }
        studio.pressSpot.components.set(pressLight)
        studio.pressSpot.isEnabled = false
        studio.key.look(at: [0, 0, -0.3], from: [4.4, 2.1, 5.2], relativeTo: nil)
        if castsBookShadows { studio.key.components.set(DirectionalLightComponent.Shadow()) }
        studio.fill.look(at: .zero, from: [-2.8, 0.9, 5.0], relativeTo: nil)
        studio.rim.look(at: .zero, from: [-4.0, 2.4, -2.7], relativeTo: nil)
        studio.update(time: 0, progress: 0)
        return studio
    }

    func attach(to entity: Entity, paper: Bool = false) {
        let paper = paper || entity.name.lowercased().contains("book_block") || entity.name == "Cube_002"
        if var model = entity.components[ModelComponent.self] {
            // Only the printed jackets receive a satin varnish. Page edges,
            // bindings and any untextured cloth keep their original matte finish.
            model.materials = model.materials.map { original in
                guard var jacket = original as? PhysicallyBasedMaterial else { return original }
                if paper && jacket.baseColor.texture == nil {
                    // Warm uncoated paper, not bright white reflective metal.
                    jacket.baseColor = .init(tint: Theme.WelcomeFlightLighting.uncoatedPaper)
                    jacket.roughness = .init(floatLiteral: 1)
                    jacket.specular = .init(floatLiteral: 0.03)
                    jacket.clearcoat = .init(floatLiteral: 0)
                } else if jacket.baseColor.texture != nil {
                    jacket.metallic = .init(floatLiteral: 0)
                    jacket.roughness = .init(floatLiteral: 0.39)
                    jacket.specular = .init(floatLiteral: 0.38)
                    jacket.clearcoat = .init(floatLiteral: 0.57)
                    jacket.clearcoatRoughness = .init(floatLiteral: 0.16)
                } else if !paper {
                    // Covers on the reverse side are dyed cloth, not bare
                    // metal. A softer reflection reveals the board profile.
                    jacket.metallic = .init(floatLiteral: 0)
                    jacket.roughness = .init(floatLiteral: 0.57)
                    jacket.specular = .init(floatLiteral: 0.27)
                    jacket.clearcoat = .init(floatLiteral: 0.16)
                    jacket.clearcoatRoughness = .init(floatLiteral: 0.33)
                }
                return jacket
            }
            entity.components.set(model)
            if environment.components[ImageBasedLightComponent.self] != nil {
                entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: environment))
            }
        }
        for child in entity.children { attach(to: child, paper: paper) }
    }

    func attachLanding(to entity: Entity) {
        if #available(iOS 27.0, *) {
            if entity.components[ModelComponent.self] != nil {
                entity.components.set(RenderLayerComponent(layer: Self.shelfLayer))
                if shelfEnvironment.components[ImageBasedLightComponent.self] != nil {
                    entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: shelfEnvironment))
                }
            }
            for child in entity.children { attachLanding(to: child) }
        }
    }

    func update(time: Double, progress: Double, landing: Bool = false, rowY: Float = 0, rowZ: Float = -9.35) {
        let t = landing ? WelcomeCinematicTiming.lightProgress(at: time) : min(1, max(0, (time - 0.16) / 1.50))
        let landingProgress = landing ? min(1, max(0, (progress - 0.69) / 0.28)) : 0
        guard t != lastLightProgress || landingProgress != lastLandingProgress || rowY != lastRowY else { return }
        lastLightProgress = t
        lastLandingProgress = landingProgress
        lastRowY = rowY
        let sweep = t * t * (3 - 2 * t)
        if landing {
            // Like the canyon, direct sun first catches the upper-right
            // surfaces. Its footprint travels diagonally and broadens;
            // slowly accumulating skylight then preserves the lit region.
            let along = Self.easedUnit((t - 0.04) / 0.78)
            let spread = Self.easedUnit((t - 0.13) / 0.56)
            let scanGain = Float(Self.easedUnit(t / 0.20) * (1 - Self.easedUnit((t - 0.58) / 0.42)))
            revealLight.look(
                at: [Float(1.45 - 2.25 * along), Float(2.55 - 4.05 * along), Float(1.1 - 1.7 * along)],
                from: [3.0, 4.0, 5.4], relativeTo: nil)
            let warmSunlight = Theme.WelcomeFlightLighting.warmReveal
            revealLight.components.set(
                SpotLightComponent(
                    color: warmSunlight, intensity: 20_000 * scanGain,
                    innerAngleInDegrees: Float(7 + 29 * spread), outerAngleInDegrees: Float(16 + 38 * spread),
                    attenuationRadius: 15))
            revealLight.isEnabled = scanGain > 0.001
        } else {
            revealLight.isEnabled = false
        }
        // The first rays graze spines and page edges from the right; then
        // the directional sun arcs toward the printed faces and settles.
        let azimuth = -0.42 + 1.28 * sweep
        key.look(
            at: [0, 0, -0.3],
            from: [
                Float(6.8 * cos(azimuth)), Float(1.2 + 1.2 * sweep),
                Float(6.8 * sin(azimuth)),
            ], relativeTo: nil)
        // The environment and fill lag the traveling sunlight; otherwise
        // all the white page edges would appear simultaneously.
        let sunProgress = landing ? Self.easedUnit((t - 0.08) / 0.84) : sweep
        let fillProgress = landing ? Self.easedUnit((t - 0.32) / 0.68) : pow(sweep, 1.7)
        if let resource = Self.cachedEnvironment {
            environment.components.set(
                ImageBasedLightComponent(
                    source: .single(resource),
                    intensityExponent: Float(
                        landing
                            ? -14 + 12.5 * fillProgress + 0.75 * landingProgress
                            : -8 + 6.5 * sweep + 0.75 * landingProgress)))
        }
        let gain = Float(sunProgress)
        let fillGain = Float(fillProgress)
        let arrival = Float(landingProgress * landingProgress * (3 - 2 * landingProgress))
        key.components.set(DirectionalLightComponent(color: sunlight, intensity: 2550 * gain * (1 - 0.10 * arrival)))
        fill.components.set(DirectionalLightComponent(color: .white, intensity: 550 * fillGain + 900 * arrival))
        rim.components.set(
            DirectionalLightComponent(
                color: Theme.WelcomeFlightLighting.rim, intensity: 1050 * gain * (1 - 0.30 * arrival)
            ))
        if landing {
            spotlight.look(
                at: [0.16 + 0.52 * (1 - arrival), rowY + 0.23 + 0.44 * (1 - arrival), rowZ],
                from: [0.64 + 0.64 * (1 - arrival), rowY + 1.04 + 0.42 * (1 - arrival), rowZ + 2.05], relativeTo: nil)
            var spot = SpotLightComponent(
                color: sunlight, intensity: 7900 * arrival,
                innerAngleInDegrees: 12, outerAngleInDegrees: 23, attenuationRadius: 5)
            if #available(iOS 27.0, *) {
                spot.layers = [Self.shelfLayer]
                shelfFill.look(at: [0, rowY, rowZ], from: [-2.1, rowY + 1.1, rowZ + 4.5], relativeTo: nil)
                var fillLight = DirectionalLightComponent(color: .white, intensity: 2450 * arrival)
                fillLight.layers = [Self.shelfLayer]
                shelfFill.components.set(fillLight)
                shelfRim.look(at: [0, rowY, rowZ], from: [2.5, rowY + 2.2, rowZ - 2.1], relativeTo: nil)
                var rimLight = DirectionalLightComponent(color: sunlight, intensity: 800 * arrival)
                rimLight.layers = [Self.shelfLayer]
                shelfRim.components.set(rimLight)
                shelfFill.isEnabled = arrival > 0.001
                shelfRim.isEnabled = arrival > 0.001
                if let resource = Self.cachedEnvironment {
                    shelfEnvironment.components.set(
                        ImageBasedLightComponent(
                            source: .single(resource), intensityExponent: -14 + 13.25 * arrival))
                }
            }
            spotlight.components.set(spot)
        }
    }

    func updateBookPress(at position: SIMD3<Float>?, amount: Double) {
        guard let position, amount > 0.001 else {
            if pressSpot.isEnabled { pressSpot.isEnabled = false }
            lastPressPosition = nil
            lastPressAmount = 0
            return
        }
        guard position != lastPressPosition || amount != lastPressAmount else { return }
        lastPressPosition = position
        lastPressAmount = amount
        let target = position + SIMD3<Float>(0.06, 0.10, 0)
        let emitter = target + SIMD3<Float>(0.17, 0.26, 1.65)
        pressSpot.look(at: target, from: emitter, relativeTo: nil)
        var light = SpotLightComponent(
            color: sunlight, intensity: Float(950 * amount),
            innerAngleInDegrees: 15, outerAngleInDegrees: 28, attenuationRadius: 3.5)
        if #available(iOS 27.0, *) { light.layers = [Self.shelfLayer] }
        pressSpot.components.set(light)
        pressSpot.isEnabled = true
    }

    private static func easedUnit(_ value: Double) -> Double {
        let u = min(1, max(0, value))
        return u * u * (3 - 2 * u)
    }

    /// A linear floating-point studio probe. Reflection panels extend well
    /// beyond display white; raising diffuse exposure cannot reproduce this.
    private func hdrEnvironmentImage() -> CGImage? {
        let width = 512
        let height = 256
        let panels: [(Float, Float, Float, Float, Float)] = [
            (0.34, 0.38, 0.033, 0.28, 7.5),  // narrow, tall key
            (0.73, 0.31, 0.12, 0.18, 2.0),  // broad fill card
            (0.085, 0.52, 0.037, 0.23, 3.3),  // rear strip
        ]
        var pixels = [Float](repeating: 1, count: width * height * 4)
        for y in 0..<height {
            let v = Float(y) / Float(height)
            for x in 0..<width {
                let u = Float(x) / Float(width)
                var value: Float = 0.055
                for panel in panels {
                    let dx = min(abs(u - panel.0), 1 - abs(u - panel.0)) / panel.2
                    let dy = abs(v - panel.1) / panel.3
                    value += panel.4 * exp(-4 * (dx * dx + dy * dy))
                }
                let i = (y * width + x) * 4
                pixels[i] = value
                pixels[i + 1] = value
                pixels[i + 2] = value
            }
        }
        let bytes = pixels.withUnsafeBytes { Data($0) }
        guard let color = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
            let provider = CGDataProvider(data: bytes as CFData)
        else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 32, bitsPerPixel: 128,
            bytesPerRow: width * 16, space: color,
            bitmapInfo: [
                .byteOrder32Little, .floatComponents, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            ],
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private func environmentImage() -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 512, height: 256), format: format).image { result in
            UIColor(white: 0.095, alpha: 1).setFill()
            result.fill(CGRect(x: 0, y: 0, width: 512, height: 256))
            let context = result.cgContext
            // Two separate reflection cards: tall bright key strip and broad,
            // dimmer softbox. The dark interval creates a readable glint.
            func panel(x: CGFloat, y: CGFloat, radius: CGFloat, aspect: CGFloat, peak: CGFloat) {
                let colors =
                    [
                        UIColor(white: peak, alpha: 1).cgColor,
                        UIColor(white: peak * 0.62, alpha: 1).cgColor,
                        UIColor(white: 0.095, alpha: 1).cgColor,
                    ] as CFArray
                guard
                    let gradient = CGGradient(
                        colorsSpace: CGColorSpaceCreateDeviceRGB(),
                        colors: colors, locations: [0, 0.24, 1])
                else { return }
                context.saveGState()
                context.translateBy(x: x, y: y)
                context.scaleBy(x: aspect, y: 1)
                context.drawRadialGradient(
                    gradient, startCenter: .zero, startRadius: 3,
                    endCenter: .zero, endRadius: radius, options: [])
                context.restoreGState()
            }
            panel(x: 171, y: 96, radius: 92, aspect: 0.27, peak: 1)
            panel(x: 370, y: 80, radius: 80, aspect: 0.75, peak: 0.61)
            panel(x: 44, y: 132, radius: 74, aspect: 0.33, peak: 0.48)
        }.cgImage
    }
}
