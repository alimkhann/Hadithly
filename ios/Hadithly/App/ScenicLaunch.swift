import ClerkKit
import SwiftUI
import UIKit

private struct WelcomeLaunchCovered: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var welcomeLaunchCovered: Bool {
        get { self[WelcomeLaunchCovered.self] }
        set { self[WelcomeLaunchCovered.self] = newValue }
    }
}

/// The app never waits for authentication, sync or content downloads to show Home.
/// A full wordmark sequence belongs to the first Welcome or an explicit developer
/// replay; a normal cold launch is merely a bridge until the first local layout.
enum WordmarkLaunchPolicy {
    enum Mode: Equatable { case none, responsive, firstWelcome }
    static let responsiveLimit: TimeInterval = 0.70
    static let welcomeHold: TimeInterval = 1.78
    static let welcomeExit: TimeInterval = 0.68
    static let cinematicDeadline: TimeInterval = 6

    static func isFirstWelcome(completed: Bool, step: Int, visited: Int) -> Bool {
        !completed && step == OnboardingStep.welcome.rawValue && visited == 0
    }

    static func mode(
        enabled: Bool, coldProcess: Bool, explicitReplay: Bool,
        firstWelcome: Bool, accessibility: Bool
    ) -> Mode {
        guard enabled, coldProcess || explicitReplay else { return .none }
        return (firstWelcome || explicitReplay) && !accessibility ? .firstWelcome : .responsive
    }

    static func mayExit(
        _ mode: Mode, elapsed: TimeInterval, layoutReady: Bool,
        waitsForCinematic: Bool, cinematicReady: Bool
    ) -> Bool {
        switch mode {
        case .none: true
        case .responsive: layoutReady || elapsed >= responsiveLimit
        case .firstWelcome:
            elapsed >= welcomeHold && (!waitsForCinematic || cinematicReady || elapsed >= cinematicDeadline)
        }
    }
}

@MainActor private enum WordmarkLaunchProcess {
    private static var claimed = false
    static func claim() -> Bool {
        guard !claimed else { return false }
        claimed = true
        return true
    }
}

struct WordmarkLaunch: ViewModifier {
    var explicitReplay = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    @AppStorage("onboarding.completed") private var onboardingCompleted = false
    @AppStorage("onboarding.la2.step") private var storedStep = 0
    // Snapshot before the child records its first appearance. SwiftUI may
    // invoke the welcome's onAppear before this modifier's onAppear.
    @State private var firstWelcomeAtMount = WordmarkLaunchPolicy.isFirstWelcome(
        completed: UserDefaults.standard.bool(forKey: "onboarding.completed"),
        step: UserDefaults.standard.integer(forKey: "onboarding.la2.step"),
        visited: UserDefaults.standard.integer(forKey: "onboarding.la2.visited")
    )

    @State private var visible = enabled
    @State private var configured = false
    @State private var launchMode: WordmarkLaunchPolicy.Mode = .none
    @State private var layoutReady = false
    @State private var started: Date?
    @State private var cinematicReady = false
    @State private var exiting = false

    private static let enabled = !AutomationContext.isActive || AutomationContext.allows("-WadiLaunchSplash")
    private static let still = argument("-WadiSplashFrame").flatMap(Double.init).map { min(1, max(0, $0)) }

    private static func argument(_ option: String) -> String? {
        guard AutomationContext.allows(option) else { return nil }
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: option), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    private var automationReplay: Bool {
        AutomationContext.allows("-NativeFinishingFixture")
            && AutomationContext.finishingScreen == "welcome"
            && AutomationContext.allows("-WadiLaunchSplash")
    }
    private var accessibility: Bool { reduceMotion || voiceOver || typeSize.isAccessibilitySize }
    private var waitsForCinematic: Bool {
        if #available(iOS 18.0, *) {
            return widthClass != .regular && !accessibility && !ProcessInfo.processInfo.isLowPowerModeEnabled
                && (automationReplay
                    || (!AutomationContext.isActive && !onboardingCompleted
                        && storedStep == OnboardingStep.welcome.rawValue))
        }
        return false
    }
    private var activeMode: WordmarkLaunchPolicy.Mode {
        visible && phase == .active ? launchMode : .none
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool.self) { geometry in
                geometry.size.width > 0 && geometry.size.height > 0
            } action: { ready in
                if ready { layoutReady = true }
            }
            .allowsHitTesting(!visible)
            .accessibilityHidden(visible)
            .environment(\.welcomeLaunchCovered, visible)
            .overlay {
                if visible {
                    GeometryReader { geometry in
                        TimelineView(
                            .animation(
                                minimumInterval: 1 / 60,
                                paused: started == nil || accessibility || Self.still != nil)
                        ) { clock in
                            let elapsed = max(0, started.map { clock.date.timeIntervalSince($0) } ?? 0)
                            let time =
                                launchMode == .responsive
                                ? elapsed * 2.65 / WordmarkLaunchPolicy.responsiveLimit
                                : min(elapsed, WordmarkLaunchPolicy.welcomeHold)
                            WebsiteWordmarkPreloader(
                                progress: Self.still ?? min(1, time / 2.65),
                                reduceMotion: accessibility,
                                size: geometry.size,
                                explicitExit: Self.still == nil ? exiting : nil
                            )
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { dismiss() }
                    .accessibilityHidden(true)
                    .transition(.opacity)
                }
            }
            .onAppear {
                guard !configured else { return }
                configured = true
                launchMode = WordmarkLaunchPolicy.mode(
                    enabled: Self.enabled, coldProcess: WordmarkLaunchProcess.claim(),
                    explicitReplay: explicitReplay || automationReplay,
                    firstWelcome: firstWelcomeAtMount, accessibility: accessibility
                )
                if launchMode == .none { visible = false }
            }
            .onChange(of: phase) { _, next in
                // The app is already running on foreground return. Never replay
                // a full-screen cover over an existing reader, tab or modal.
                if next == .background { visible = false }
            }
            .onChange(of: accessibility) { _, enabled in
                if enabled && visible { dismiss() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .init("HadithlyWelcomeSceneReady"))) { _ in
                cinematicReady = true
            }
            .task(id: activeMode) {
                guard activeMode != .none, Self.still == nil else { return }
                let mode = activeMode
                let start = started ?? Date.now
                started = start
                do {
                    while !WordmarkLaunchPolicy.mayExit(
                        mode, elapsed: Date.now.timeIntervalSince(start),
                        layoutReady: layoutReady, waitsForCinematic: waitsForCinematic,
                        cinematicReady: cinematicReady
                    ) {
                        try await Task.sleep(for: .milliseconds(mode == .firstWelcome ? 50 : 16))
                    }
                    guard !Task.isCancelled else { return }
                    if mode == .firstWelcome {
                        exiting = true
                        try await Task.sleep(for: .seconds(WordmarkLaunchPolicy.welcomeExit))
                        guard !Task.isCancelled else { return }
                        visible = false
                    } else {
                        // A fast cold start never waits for its logo animation.
                        if Date.now.timeIntervalSince(start) < 0.10 || accessibility {
                            visible = false
                        } else {
                            dismiss()
                        }
                    }
                } catch { return }
            }
    }

    private func dismiss() {
        withAnimation(accessibility ? nil : .easeOut(duration: 0.14)) { visible = false }
    }
}

/// One wordmark, one black canvas, no progress bar. All cold-launch modes
/// share the same left-to-right, fade/blur/move-up choreography.
struct WebsiteWordmarkPreloader: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    let progress: Double
    let reduceMotion: Bool
    let size: CGSize
    var explicitExit: Bool? = nil

    var body: some View {
        let enter = reduceMotion ? 1 : ramp(0, 0.64)
        let sweep = reduceMotion ? 1 : ramp(0, 1.28)
        let exit = reduceMotion ? 0 : explicitExit.map { $0 ? 1.0 : 0.0 } ?? ramp(1.84, 2.42)
        let edge = 1.18 * sweep
        let softness = max(0, 1 - enter + exit)
        ZStack {
            Color.black
                .opacity(explicitExit == true ? 0 : 1)
                .animation(
                    explicitExit == nil ? nil : .timingCurve(0.24, 0.58, 0.40, 1, duration: 0.64), value: explicitExit)
            Image("HadithlyWordmark")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.white)
                .frame(width: min(size.width * 0.52, 225))
                .mask {
                    LinearGradient(
                        colors: [.white, .clear],
                        startPoint: UnitPoint(x: edge - 0.18, y: 0.5),
                        endPoint: UnitPoint(x: edge, y: 0.5))
                }
                .opacity(enter * (1 - exit))
                .blur(radius: 9 * softness)
                .offset(y: 5 * softness)
                .animation(
                    explicitExit == nil ? nil : .timingCurve(0.21, 0.70, 0.32, 1, duration: 0.49), value: explicitExit)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .compositingGroup()
        .opacity(reduceMotion || explicitExit != nil ? 1 : 1 - ramp(2.16, 2.65))
    }

    func ramp(_ start: Double, _ end: Double) -> Double {
        let t = min(1, max(0, (progress * 2.65 - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }
}

extension ReaderPreset {
    fileprivate var alternateIcon: String? { self == .original ? nil : "Hadithly" + sceneAsset }
    fileprivate var iconPreview: String { (alternateIcon ?? "HadithlyIcon") + "Preview" }
}

struct ScenicIconPicker: View {
    var compactRow = false
    var canOffer = false
    var verifiedPlanExpiry: Double? = nil
    var onSeePlus: () -> Void = {}
    var onStudioVisibilityChanged: (Bool) -> Void = { _ in }
    @Environment(Clerk.self) private var clerk
    @Environment(\.readerPalette) private var palette
    @State private var navigation = IconStudioNavigationState()
    @Environment(\.scenePhase) private var phase
    @State private var current = ReaderPreset.installedIcon
    @State private var presented = false

    var body: some View {
        if UIApplication.shared.supportsAlternateIcons {
            Button {
                guard !presented else { return }
                current = .installedIcon
                navigation.start(scope: currentReadingActivityScope(clerk), verifiedPlanExpiry: verifiedPlanExpiry)
                onStudioVisibilityChanged(true)
                presented = true
            } label: {
                HStack(spacing: 12) {
                    if compactRow {
                        Image(systemName: "app.badge").font(.system(size: 17, weight: .semibold))
                            .frame(width: 24).accessibilityHidden(true)
                    } else {
                        iconImage(current, width: 44)
                    }
                    Text("App icon").appFont(compactRow ? .callout : .body)
                    Spacer(minLength: 8)
                    Text(LocalizedStringKey(current.sceneName)).appFont(.subheadline).foregroundStyle(
                        palette.textSecondary)
                    Image(systemName: "chevron.forward")
                        .font(.caption.bold()).foregroundStyle(palette.textSecondary)
                }
                .padding(.horizontal, compactRow ? 16 : Theme.Spacing.lg)
                .padding(.vertical, compactRow ? 13 : Theme.Spacing.lg)
                .frame(minHeight: compactRow ? 60 : 54)
                .contentShape(Rectangle())
                .foregroundStyle(palette.textPrimary)
                .background {
                    if !compactRow { DashboardGlass() }
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, compactRow ? 0 : Theme.Spacing.xl)
            .accessibilityIdentifier("settings.appearance.icon")
            .onChange(of: phase) { _, next in
                if next == .active { current = .installedIcon }
            }
            .navigationDestination(isPresented: $presented) {
                if let route = navigation.route {
                    IconStudio(
                        current: $current, scope: route.scope, canOffer: canOffer,
                        verifiedPlanExpiry: verifiedPlanExpiry == route.verifiedPlanExpiry
                            ? route.verifiedPlanExpiry : nil
                    ) {
                        guard presented else { return }
                        navigation.queueOffer(
                            for: route.id, scope: currentReadingActivityScope(clerk), canOffer: canOffer)
                    }
                    .background {
                        IconStudioPopObserver {
                            Task { @MainActor in
                                navigation.markPopped(route.id)
                                finishPop()
                            }
                        }
                        .frame(width: 0, height: 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }
            .onChange(of: presented) { _, visible in
                onStudioVisibilityChanged(visible)
                if !visible { finishPop() }
            }
        }
    }

    private func finishPop() {
        if navigation.finishPop(visible: presented, scope: currentReadingActivityScope(clerk), canOffer: canOffer) {
            onSeePlus()
        }
    }
}

struct IconStudioNavigationState {
    struct Route {
        let id = UUID()
        let scope: ReadingActivityScope?
        let verifiedPlanExpiry: Double?
    }

    private(set) var route: Route?
    private var queuedOffer: UUID?
    private var completedPop: UUID?

    mutating func start(scope: ReadingActivityScope?, verifiedPlanExpiry: Double?) {
        route = Route(scope: scope, verifiedPlanExpiry: verifiedPlanExpiry)
        queuedOffer = nil
        completedPop = nil
    }

    mutating func queueOffer(for id: UUID, scope: ReadingActivityScope?, canOffer: Bool) {
        guard let route, route.id == id, queuedOffer == nil, canOffer,
            let owner = route.scope, owner == scope
        else { return }
        queuedOffer = id
    }

    mutating func markPopped(_ id: UUID) {
        if route?.id == id { completedPop = id }
    }

    mutating func finishPop(visible: Bool, scope: ReadingActivityScope?, canOffer: Bool) -> Bool {
        guard !visible, let route, completedPop == route.id else { return false }
        let request = queuedOffer
        self.route = nil
        completedPop = nil
        queuedOffer = nil
        guard request == route.id, canOffer, let owner = route.scope else { return false }
        return owner == scope
    }
}

private struct IconStudioPopObserver: UIViewControllerRepresentable {
    let onPop: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller(onPop: onPop) }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.onPop = onPop }

    final class Controller: UIViewController {
        var onPop: () -> Void
        private weak var navigationHost: UIViewController?
        private weak var hostNavigation: UINavigationController?
        private var notified = false

        init(onPop: @escaping () -> Void) {
            self.onPop = onPop
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { nil }

        override func loadView() {
            view = UIView(frame: .zero)
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let navigationController else { return }
            var host: UIViewController = self
            while let parent = host.parent, parent !== navigationController { host = parent }
            guard host.parent === navigationController else { return }
            navigationHost = host
            hostNavigation = navigationController
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard let navigation = hostNavigation, let host = navigationHost,
                let transition = navigation.transitionCoordinator,
                transition.viewController(forKey: .from) === host
            else { return }
            transition.animate(alongsideTransition: nil) { context in
                guard !context.isCancelled else { return }
                self.notifyIfPopped(host: host, navigation: navigation)
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            guard let navigation = hostNavigation, let host = navigationHost else { return }
            notifyIfPopped(host: host, navigation: navigation)
        }

        private func notifyIfPopped(host: UIViewController, navigation: UINavigationController) {
            guard !notified, navigation.viewIfLoaded?.window != nil,
                !navigation.viewControllers.contains(where: { $0 === host })
            else { return }
            notified = true
            onPop()
        }
    }
}

extension ReaderPreset {
    @MainActor fileprivate static var installedIcon: Self {
        let name = UIApplication.shared.alternateIconName
        return allCases.first { $0.alternateIcon == name } ?? .original
    }
}

private func iconImage(_ scene: ReaderPreset, width: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: width * 0.225, style: .continuous)
    return Image(scene.iconPreview)
        .resizable()
        .frame(width: width, height: width)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.75) }
        .accessibilityHidden(true)
}

/// iOS 26 adds a full-content pop recognizer separate from the native edge
/// recognizer. A scene shelf owns horizontal content swipes, not navigation.
private struct ScenicShelfEdgePop: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) { controller.restore() }

    final class Controller: UIViewController {
        private weak var contentPop: UIGestureRecognizer?
        private var wasEnabled: Bool?

        override func loadView() {
            view = UIView(frame: .zero)
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard #available(iOS 26.0, *), wasEnabled == nil,
                let navigationController,
                let gesture = navigationController.interactiveContentPopGestureRecognizer,
                gesture !== navigationController.interactivePopGestureRecognizer
            else { return }
            var host: UIViewController = self
            while let parent = host.parent, parent !== navigationController { host = parent }
            guard navigationController.topViewController === host else { return }
            contentPop = gesture
            wasEnabled = gesture.isEnabled
            gesture.isEnabled = false
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            restore()
        }

        func restore() {
            if let wasEnabled { contentPop?.isEnabled = wasEnabled }
            contentPop = nil
            wasEnabled = nil
        }
    }
}

extension View {
    func scenicShelfEdgeBackOnly() -> some View {
        background {
            ScenicShelfEdgePop()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Only the passive handset area uses this release-based page action; the
/// actual picker retains its native horizontal scroll and inertial snapping.
enum ScenicPreviewSwipe {
    static func next(
        _ selected: ReaderPreset, width: CGFloat, startX: CGFloat, delta: CGSize,
        rtl: Bool
    ) -> ReaderPreset? {
        guard width > 56, startX >= 0, startX <= width,
            rtl ? startX < width - 28 : startX > 28,
            abs(delta.width) > 44, abs(delta.width) > abs(delta.height) * 1.6,
            let index = ReaderPreset.allCases.firstIndex(of: selected)
        else { return nil }
        let forwards = rtl ? delta.width > 0 : delta.width < 0
        let next = index + (forwards ? 1 : -1)
        guard ReaderPreset.allCases.indices.contains(next) else { return nil }
        return ReaderPreset.allCases[next]
    }
}

/// A smooth alpha ramp removes the cropped handset edge rather than painting
/// an opaque rectangle over it.
struct SettingsHandsetBottomFade: ViewModifier {
    let height: CGFloat
    var rightFadeWidth: CGFloat = 0

    private var fadeHeight: CGFloat { min(58, height * 0.22) }

    func body(content: Content) -> some View {
        content.mask {
            VStack(spacing: 0) {
                Rectangle().fill(.white)
                LinearGradient(
                    stops: [
                        .init(color: .white, location: 0),
                        .init(color: .white.opacity(0.96), location: 0.18),
                        .init(color: .white.opacity(0.64), location: 0.48),
                        .init(color: .white.opacity(0.17), location: 0.80),
                        .init(color: .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom
                )
                .frame(height: min(height, fadeHeight))
            }
        }
        .mask {
            // Only the baked 3D asset has a physically cropped right edge.
            // Leave the real left metal rail and front handset edges intact.
            HStack(spacing: 0) {
                Rectangle().fill(.white)
                LinearGradient(
                    stops: [
                        .init(color: .white, location: 0),
                        .init(color: .white.opacity(0.87), location: 0.33),
                        .init(color: .white.opacity(0.35), location: 0.72),
                        .init(color: .clear, location: 1),
                    ], startPoint: .leading, endPoint: .trailing
                )
                .frame(width: rightFadeWidth)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}

enum IconStudioDragClose {
    static func acceptsStart(_ point: CGPoint, bounds: CGRect, rtl: Bool, atTop: Bool, changing: Bool) -> Bool {
        guard atTop, !changing, bounds.width > 56, bounds.contains(point) else { return false }
        return rtl ? point.x < bounds.maxX - 28 : point.x > bounds.minX + 28
    }

    static func acceptsDirection(_ delta: CGSize) -> Bool {
        delta.height > 0 && delta.height > abs(delta.width) * 1.8
    }

    static func shouldPop(beganAtTop: Bool, changing: Bool, delta: CGSize) -> Bool {
        beganAtTop && !changing && delta.height > 90 && acceptsDirection(delta)
    }
}

private struct IconStudioDownwardPop: UIViewControllerRepresentable {
    var atTop: Bool
    var changing: Bool

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.atTop = atTop
        controller.changing = changing
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.detach()
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var atTop = true
        var changing = false
        private var eligible = false
        private weak var host: UIViewController?
        private weak var hostNavigation: UINavigationController?
        private lazy var pan: UIPanGestureRecognizer = {
            let gesture = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            gesture.delegate = self
            gesture.maximumNumberOfTouches = 1
            gesture.cancelsTouchesInView = false
            return gesture
        }()

        override func loadView() {
            view = UIView(frame: .zero)
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let navigationController else { return }
            var child: UIViewController = self
            while let parent = child.parent, parent !== navigationController { child = parent }
            guard child.parent === navigationController,
                navigationController.topViewController === child,
                navigationController.viewControllers.count > 1
            else { return }
            host = child
            hostNavigation = navigationController
            child.view.addGestureRecognizer(pan)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            detach()
        }

        func detach() {
            pan.view?.removeGestureRecognizer(pan)
            eligible = false
            host = nil
            hostNavigation = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let host, hostNavigation?.topViewController === host, view.window != nil else { return false }
            eligible = IconStudioDragClose.acceptsStart(
                touch.location(in: view), bounds: view.bounds,
                rtl: view.effectiveUserInterfaceLayoutDirection == .rightToLeft, atTop: atTop, changing: changing)
            return eligible
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            let speed = pan.velocity(in: host?.view)
            let delta = CGSize(width: speed.x, height: speed.y)
            return eligible && !changing && IconStudioDragClose.acceptsDirection(delta)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            (otherGestureRecognizer.view as? UIScrollView)?.panGestureRecognizer === otherGestureRecognizer
        }

        @objc private func handle(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .ended:
                defer { eligible = false }
                guard let host, let navigation = hostNavigation, navigation.topViewController === host,
                    navigation.viewControllers.count > 1,
                    navigation.transitionCoordinator == nil
                else { return }
                let motion = gesture.translation(in: host.view)
                guard
                    IconStudioDragClose.shouldPop(
                        beganAtTop: eligible, changing: changing, delta: CGSize(width: motion.x, height: motion.y))
                else { return }
                AppHaptics.selection()
                navigation.popViewController(animated: true)
            case .cancelled, .failed:
                eligible = false
            default:
                break
            }
        }
    }
}

private struct IconStudio: View {
    @Binding var current: ReaderPreset
    let scope: ReadingActivityScope?
    let canOffer: Bool
    let verifiedPlanExpiry: Double?
    let onSeePlus: () -> Void
    @Environment(Clerk.self) private var clerk
    @Environment(AppEnvironment.self) private var environment
    @State private var centered: ReaderPreset?
    @State private var hapticSelection: SettledHapticSelection<ReaderPreset>
    @State private var changing = false
    @State private var failed = false
    @State private var arrived = false
    @State private var routeVisible = false
    @State private var stageAtTop = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.readerPalette) private var palette

    init(
        current: Binding<ReaderPreset>, scope: ReadingActivityScope?,
        canOffer: Bool, verifiedPlanExpiry: Double?, onSeePlus: @escaping () -> Void
    ) {
        _current = current
        self.scope = scope
        self.canOffer = canOffer
        self.verifiedPlanExpiry = verifiedPlanExpiry
        self.onSeePlus = onSeePlus
        _centered = State(initialValue: current.wrappedValue)
        _hapticSelection = State(initialValue: SettledHapticSelection(current.wrappedValue))
    }

    private var candidate: ReaderPreset { centered ?? current }
    private var handsetPalette: ReaderPalette {
        let scene = environment.preferences.preferences.appScenery(systemDark: palette.isDark)
        return .resolved(scene, dark: true)
    }
    private var sameOwner: Bool { scope != nil && scope == currentReadingActivityScope(clerk) }
    private var verifiedPlus: Bool {
        sameOwner && environment.canCustomizeReadingWidgets
            && (verifiedPlanExpiry.map { $0.isFinite && $0 > Date.now.timeIntervalSince1970 * 1000 } ?? false)
    }
    private var canApply: Bool { candidate.canApplyIcon(verifiedPlus: verifiedPlus) }

    var body: some View {
        GeometryReader { viewport in
            let stageWidth = min(viewport.size.width, 480)
            let stageHeight = max(210, min(stageWidth * 1.38, viewport.size.height * 0.69))
            let fullHeight = viewport.size.height + viewport.safeAreaInsets.top + viewport.safeAreaInsets.bottom
            let iconCenterY = fullHeight * 0.3425 - viewport.safeAreaInsets.top
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    stage(width: stageWidth, height: stageHeight, iconCenterY: iconCenterY)
                        .onGeometryChange(for: Bool.self) {
                            $0.frame(in: .scrollView(axis: .vertical)).minY >= -3
                        } action: {
                            stageAtTop = $0
                        }
                        .background {
                            IconStudioDownwardPop(atTop: stageAtTop, changing: changing)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    VStack(spacing: Theme.Spacing.md) {
                        pageIndicator
                        Text(LocalizedStringKey(candidate.sceneName))
                            .appFont(.largeTitle, weight: .bold)
                            .foregroundStyle(palette.textPrimary)
                            .contentTransition(.opacity)
                            .animation(reducedMotion ? nil : .easeOut(duration: 0.16), value: candidate)
                            .accessibilityAddTraits(.isHeader)
                        Text("Current icon")
                            .appFont(.caption, weight: .semibold)
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, Theme.Spacing.md)
                            .padding(.vertical, Theme.Spacing.xs)
                            .background(palette.surface, in: Capsule())
                            .opacity(candidate == current ? 1 : 0)
                            .accessibilityHidden(candidate != current)
                    }
                }
                .padding(.bottom, Theme.Spacing.lg)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .settingsNoTopScrollCurtain()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                OnboardingPrimaryButton(canApply ? "Apply" : "See Hadithly+") {
                    if canApply {
                        apply()
                    } else if sameOwner && canOffer {
                        onSeePlus()
                        dismiss()
                    }
                }
                .disabled(
                    candidate == current || centered == nil || changing || (!canApply && (!sameOwner || !canOffer))
                )
                .opacity(candidate == current ? 0 : 1)
                .accessibilityHidden(candidate == current)
                .accessibilityIdentifier(
                    canApply ? "settings.appearance.icon.apply" : "settings.appearance.icon.upgrade"
                )
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.vertical, Theme.Spacing.md)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
                .background(palette.background)
            }
        }
        .foregroundStyle(palette.textPrimary)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .tint(palette.interactive)
        .navigationBarBackButtonHidden(changing)
        .scenicShelfEdgeBackOnly()
        .onAppear {
            arrived = true
            routeVisible = true
        }
        .onDisappear { routeVisible = false }
        .alert("Couldn’t change the app icon", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }

    private var pageIndicator: some View {
        HStack(spacing: 6) {
            ForEach(ReaderPreset.allCases, id: \.self) { scene in
                Capsule()
                    .fill(palette.textPrimary)
                    .frame(width: candidate == scene ? 15 : 6, height: 6)
                    .opacity(candidate == scene ? 1 : 0.28)
            }
        }
        .frame(height: 28)
        .animation(reducedMotion ? nil : .snappy(duration: 0.24), value: candidate)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("App icon")
        .accessibilityValue(Text(LocalizedStringKey(candidate.sceneName)))
        .accessibilityAdjustableAction { direction in
            guard !changing, let index = ReaderPreset.allCases.firstIndex(of: candidate) else { return }
            let next: Int
            switch direction {
            case .increment: next = min(ReaderPreset.allCases.count - 1, index + 1)
            case .decrement: next = max(0, index - 1)
            @unknown default: return
            }
            selectIcon(ReaderPreset.allCases[next])
        }
    }

    private func stage(width: CGFloat, height: CGFloat, iconCenterY: CGFloat) -> some View {
        let iconWidth = min(104, width * 0.235)
        let carouselHeight = iconWidth + 48
        let carouselCenterY = min(height - carouselHeight / 2, max(carouselHeight / 2, iconCenterY + 12))
        return ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                Image("IconStudioPhone")
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height, alignment: .top)
                    .clipped()
                    .offset(x: width * 0.035, y: -height * 0.04)
                    .accessibilityHidden(true)
                ZStack {
                    carousel(
                        viewportWidth: width, width: iconWidth, stageHeight: height,
                        rowHeight: carouselHeight, rowCenterY: carouselCenterY
                    )
                    .frame(width: width, height: height)
                    .transformEffect(iconDisplayTransform(width: width, centerY: carouselCenterY))
                    .contentShape(Rectangle())
                }
                .frame(width: width, height: height)
                .mask {
                    Image("IconStudioDisplayMask")
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: height, alignment: .top)
                        .clipped()
                        .offset(x: width * 0.035, y: -height * 0.04)
                }
            }
            .frame(width: width, height: height)
            .scaleEffect(reducedMotion || arrived ? 1 : 0.87, anchor: .bottomTrailing)
            .offset(
                x: reducedMotion || arrived ? 0 : width * 0.17,
                y: reducedMotion || arrived ? 0 : height * 0.38
            )
            .blur(radius: reducedMotion || arrived ? 0 : 10)
            .opacity(reducedMotion || arrived ? 1 : 0)
            .allowsHitTesting(reducedMotion || arrived)
            .animation(
                reducedMotion ? nil : .timingCurve(0.20, 0.76, 0.24, 1, duration: 0.52).delay(0.22), value: arrived)

        }
        .frame(width: width, height: height)
        .clipped()
        .modifier(SettingsHandsetBottomFade(height: height, rightFadeWidth: min(42, width * 0.11)))
    }

    // Local Jacobian of the rendered display plane at the icon row.
    // Apply to the entire row about its center, not each icon in isolation.
    // The left rail remains vertical while the screen's horizontal axis
    // descends by ~7.7° here (the upper casing edge is ~9.1°).
    private func iconDisplayTransform(width: CGFloat, centerY: CGFloat) -> CGAffineTransform {
        let centerX = width / 2
        let a: CGFloat = 1
        let b: CGFloat = 0.135
        let c: CGFloat = 0.025
        let d: CGFloat = 0.927
        return CGAffineTransform(
            a: a, b: b, c: c, d: d,
            tx: centerX - a * centerX - c * centerY,
            ty: centerY - b * centerX - d * centerY)
    }

    private func selectIcon(_ scene: ReaderPreset) {
        if hapticSelection.commit(scene) { AppHaptics.selection() }
        withAnimation(reducedMotion ? nil : .snappy(duration: 0.28)) { centered = scene }
    }

    @ViewBuilder private func carousel(
        viewportWidth: CGFloat, width: CGFloat, stageHeight: CGFloat,
        rowHeight: CGFloat, rowCenterY: CGFloat
    ) -> some View {
        let shelf = ScrollView(.horizontal) {
            HStack(spacing: viewportWidth * 0.10) {
                ForEach(ReaderPreset.allCases, id: \.self) { scene in
                    Button {
                        selectIcon(scene)
                    } label: {
                        VStack(spacing: Theme.Spacing.sm) {
                            iconImage(scene, width: width)
                                .shadow(color: .black.opacity(0.14), radius: 2, y: 1)
                            Text(verbatim: "Hadithly")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(
                                    candidate == scene ? handsetPalette.textPrimary : handsetPalette.textSecondary)
                        }
                        .frame(width: width)
                    }
                    .id(scene)
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(LocalizedStringKey(scene.sceneName)))
                    .accessibilityAddTraits(candidate == scene ? .isSelected : [])
                    .accessibilityIdentifier("settings.appearance.icon." + scene.rawValue)
                    .visualEffect { [reducedMotion] view, proxy in
                        let center = proxy.frame(in: .named("iconStudioViewport")).midX
                        let offset = max(-1, min(1, (center - viewportWidth / 2) / (width + viewportWidth * 0.10)))
                        let distance = abs(offset)
                        let scale: CGFloat = reducedMotion ? 1 : 1 - distance * 0.12
                        let blur: CGFloat = reducedMotion ? 0 : distance * 5.5
                        return view.scaleEffect(scale)
                            .blur(radius: blur)
                            .opacity(reducedMotion ? 1 : 1 - Double(distance) * 0.22)
                    }
                }
            }
            .scrollTargetLayout()
            .frame(height: rowHeight)
            .padding(.top, rowCenterY - rowHeight / 2)
            .padding(.bottom, stageHeight - rowCenterY - rowHeight / 2)
            .contentShape(Rectangle())
        }
        .contentMargins(.horizontal, (viewportWidth - width) / 2, for: .scrollContent)
        .coordinateSpace(name: "iconStudioViewport")
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollPosition(id: $centered, anchor: .center)
        .disabled(changing)
        if #available(iOS 18, *) {
            shelf.onScrollPhaseChange { _, phase in
                if phase == .interacting { hapticSelection.beginScroll() }
                if phase == .idle, hapticSelection.settle(centered) { AppHaptics.selection() }
            }
        } else {
            shelf
        }
    }

    private func apply() {
        guard let centered, centered != current, !changing,
            centered.canApplyIcon(verifiedPlus: verifiedPlus)
        else { return }
        changing = true
        Task { @MainActor in
            defer { changing = false }
            guard centered.canApplyIcon(verifiedPlus: verifiedPlus) else { return }
            do {
                try await UIApplication.shared.setAlternateIconName(centered.alternateIcon)
                current = .installedIcon
                if routeVisible {
                    if current == centered { dismiss() } else { failed = true }
                }
            } catch {
                current = .installedIcon
                if routeVisible { failed = true }
            }
        }
    }
}
