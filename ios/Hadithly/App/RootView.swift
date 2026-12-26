import ClerkKit
import SwiftUI
import UIKit

/// Top-level routing for onboarding and the main tabs.
/// Guest mode is a first-class state — reading works without an account.
/// This view owns the sign-in sheet and the post-sign-in sync so every
/// auth method (Apple, Google, email) converges on the same completion path.
struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk: Clerk?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("onboarding.completed") private var onboardingCompleted = false
    @AppStorage("scenery.app.image") private var widgetSceneryEnabled = true
    @AppStorage(GoalReminderPreferences.storageKey) private var goalReminderData = Data()
    @State private var reminderClockRevision = 0

    @State private var showSignIn = false
    @State private var hasSyncedLaunchSession = false
    // Only a live onboarding completion uses this transient handoff; a normal
    // launch directly into Home has no artificial delay or animation.
    @State private var handoffSceneryOpacity = 1.0
    @State private var homeLayoutReady = false
    @State private var handoffScene: ReaderPreset?
    @State private var handoffWindow: UIWindow?
    @State private var homeSceneryFrame: CGRect?
    @StateObject private var sceneryMotion = HomeSceneryMotion()
    @Environment(\.readerPalette) private var appPalette
    @Environment(\.colorScheme) private var systemScheme
    @State private var homeHandoffVisible: Bool?
    @State private var homeHandoffTask: Task<Void, Never>?

    private var guestActivity: ReadingActivity { environment.readingActivity }
    // Returning to a saved onboarding step must not wait for another IP lookup.
    @State private var functionalLocaleReady =
        !AppMode.isFunctionalLocalPreview
        || UserDefaults.standard.bool(forKey: "onboarding.functionalLocaleInitialized")
    @State private var functionalLanguageSuggestions: [String]?
    @AppStorage("onboarding.functionalLocaleInitialized") private var functionalLocaleInitialized = false
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @State private var onboardingReplayID = 0
    #endif

    private var readingActivityScope: ReadingActivityScope? {
        guard onboardingCompleted, !showSignIn, let scope = currentReadingActivityScope(clerk),
            environment.permitsReadingActivity(scope)
        else { return nil }
        return scope
    }
    private var boundReadingActivity: ReadingActivity? {
        guard let scope = readingActivityScope, guestActivity.isBound(to: scope) else { return nil }
        return guestActivity
    }

    private struct ReminderUpdate: Equatable {
        let plan: GoalReminderPlan?
        let phase: ScenePhase
        let clockRevision: Int
    }

    private var reminderUpdate: ReminderUpdate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let readable = boundReadingActivity
        let progress =
            readable?.storageUnavailable == false && readable?.resetPending == false
                && readable?.optOutPending == false ? readable?.progress : nil
        let plan = GoalReminderPlan(
            preferences: GoalReminderPreferences(data: goalReminderData),
            progress: progress, locale: environment.preferences.preferences.uiLocale,
            now: .now, calendar: calendar)
        return .init(plan: plan, phase: scenePhase, clockRevision: reminderClockRevision)
    }

    @ViewBuilder
    var body: some View {
        #if FAWAZ_PREVIEW
        MainTabsView(showSignIn: $showSignIn)
        #else
        if AutomationContext.allows("-NativeCurlProbe") {
#if DEBUG
            NativeCurlProbe()
#endif
        } else if AutomationContext.allows("-A5ReaderTypeFixture") {
#if DEBUG
            ReaderTypeSizingFixture()
            #endif
        } else if AutomationContext.allows("-ReaderEntryJourneyFixture") {
            #if DEBUG
            ReaderEntryJourneyFixture()
#endif
        } else if AutomationContext.allows("-ReaderOpeningFixture") {
#if DEBUG
            ReaderOpeningFixture(failure: ProcessInfo.processInfo.environment["READER_OPENING_FAILURE"] ?? "outline")
#endif
        } else if AutomationContext.allows("-A5ContentsNavigationFixture") {
#if DEBUG
            ReaderContentsNavigationFixture()
#endif
        } else if AutomationContext.allows("-NativeFinishingFixture") {
            #if DEBUG
            NativeFinishingFixtureView()
                #if targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW
            .id(onboardingReplayID)
            .onReceive(NotificationCenter.default.publisher(for: .init("HadithlyLiveOnboardingReplay"))) { _ in
                onboardingReplayID += 1
            }
                #endif
            #endif
        } else if AutomationContext.allows("-NativePolishFixture") {
#if DEBUG
            NativePolishFixtureView()
#endif
        } else if AutomationContext.allows("-ReaderSettingsFixture") {
#if DEBUG
            ReaderSettingsFixtureView()
#endif
        } else if AutomationContext.allows("-E2ProcessingFixture") {
#if DEBUG
            EvidenceProcessingFixture()
#endif
        } else if AutomationContext.allows("-EvidenceSubmissionFixture") {
#if DEBUG
            EvidenceSubmissionFixture()
#endif
        } else if AutomationContext.allows("-R3PagingFixture") {
#if DEBUG
            ReaderPagingFixture()
#endif
        } else if AutomationContext.allows("-R6Round3Fixture") {
#if DEBUG
            ReaderMenuAndSavedFixture()
#endif
        } else if AutomationContext.allows("-R6AReaderFixture") {
#if DEBUG
            ReaderPageRenderingFixture()
#endif
        } else if AutomationContext.allows("-R5ContentsFixture") {
#if DEBUG
            ReaderContentsSheetFixture()
#endif
        } else {
            productionRoot
        }
        #endif
    }

    private var productionRoot: some View {
        routedContent
            .overlay {
                // Fallback if the active scene does not expose a key window.
                // Normal device handoff uses an independent non-key scene cover.
                if handoffWindow == nil, let handoffScene { sceneryBridge(scene: handoffScene) }
            }
            .environment(boundReadingActivity)
            .environment(\.previewLanguageSuggestions, functionalLanguageSuggestions)
            .task { await initializeFunctionalLocale() }
            .onChange(of: readingActivityScope, initial: true) { _, scope in
                updateReadingActivity(scope: scope)
            }
            .onChange(of: guestActivity.progress) { _, _ in environment.updateReadingWidget(scope: readingActivityScope)
            }
            .onChange(of: guestActivity.storageUnavailable) { _, _ in
                environment.updateReadingWidget(scope: readingActivityScope)
            }
            .onChange(of: environment.preferences.preferences.uiLocale) { _, _ in
                environment.updateReadingWidget(scope: readingActivityScope)
            }
            .onChange(of: environment.currentWidgetAppearance, initial: true) { _, _ in environment.updateWidgetStyle()
            }
            .onChange(of: widgetSceneryEnabled) { _, _ in environment.updateWidgetStyle() }
            .onChange(of: environment.purchases.hasProEntitlement) { _, _ in
                environment.updateReadingWidget(scope: readingActivityScope)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    guestActivity.checkpoint()
                    environment.updateReadingWidget(scope: readingActivityScope)
                }
            }
            .task(id: reminderUpdate) {
                guard !AppMode.isPrivatePreview, !AutomationContext.isActive else { return }
                let update = reminderUpdate
                await GoalReminderScheduler.shared.reconcile(update.plan, clockRevision: update.clockRevision)
            }
            .onReceive(NotificationCenter.default.publisher(for: GoalReminderScheduler.permissionChanged)) { _ in
                reminderClockRevision += 1
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) {
                _ in
                guestActivity.checkpoint()
                reminderClockRevision += 1
            }
            .task { await observeAuthEvents() }
            .onOpenURL { url in environment.links.handle(url) }
    }

    @ViewBuilder private var routedContent: some View {
        if onboardingCompleted { tabContent } else { onboardingContent }
    }

    private var tabContent: some View {
        let layoutReady: Binding<Bool>? = homeHandoffVisible == nil ? nil : $homeLayoutReady
        let sceneryFrame: Binding<CGRect?>? = homeHandoffVisible == nil ? nil : $homeSceneryFrame
        return MainTabsView(showSignIn: $showSignIn)
            .environment(\.homeHandoffVisible, homeHandoffVisible)
            .environment(\.homeHandoffLayoutReady, layoutReady)
            .environment(\.homeHandoffSceneryFrame, sceneryFrame)
            .allowsHitTesting(homeHandoffVisible == nil)
            .accessibilityHidden(homeHandoffVisible != nil)
            .transition(.identity)
    }

    private func sceneryBridge(scene: ReaderPreset) -> some View {
        HomeSceneryCover(scene: scene, homePalette: appPalette, motion: sceneryMotion)
            .opacity(handoffSceneryOpacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.identity)
            .zIndex(0.5)
    }

    @ViewBuilder private var onboardingContent: some View {
        if AppMode.isFunctionalLocalPreview && !functionalLocaleReady {
            Color.black.ignoresSafeArea()
        } else {
            OnboardingFlowView(onComplete: completeOnboarding)
                .transition(.identity)
        }
    }

    private func initializeFunctionalLocale() async {
        #if DEBUG
        guard AppMode.isFunctionalLocalPreview else { return }
        if onboardingCompleted || functionalLocaleInitialized {
            functionalLanguageSuggestions = SupportedLanguages.websiteSuggestions()
            functionalLocaleReady = true
        }
        let network = await WebsiteLanguageLookup.recommendation()?.supportedSuggestions() ?? []
        guard !Task.isCancelled else { return }
        let suggestions = network.isEmpty ? SupportedLanguages.websiteSuggestions() : network
        functionalLanguageSuggestions = suggestions
        if !onboardingCompleted, !functionalLocaleInitialized, let code = suggestions.first {
            environment.preferences.setUILocale(code)
            environment.preferences.setTranslationLocale(code)
            environment.preferences.setReadingTextMode(code == "ar" ? .arabic : .both)
            functionalLocaleInitialized = true
        }
        functionalLocaleReady = true
        #endif
    }

    private func updateReadingActivity(scope: ReadingActivityScope?) {
        guard readingActivityScope == scope else { return }
        guard let scope else {
            if guestActivity.isBound { guestActivity.unbind() }
            environment.updateReadingWidget(scope: nil)
            return
        }
        guestActivity.bind(scope: scope)
        environment.updateReadingWidget(scope: scope)
    }

    private func completeOnboarding() {
        guard !onboardingCompleted, homeHandoffTask == nil else { return }
        // Account choices are already persisted. Stage an independent scene
        // cover before changing the native navigation root: attaching a TabView
        // can blank its host while UIKit exchanges controllers.
        let scene = environment.preferences.preferences.appScenery(systemDark: systemScheme == .dark)
        sceneryMotion.reset()
        let window = makeSceneryCover(scene: scene)
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
            handoffScene = scene
            handoffSceneryOpacity = 0
            handoffWindow = window
            homeLayoutReady = false
            homeSceneryFrame = nil
            homeHandoffVisible = false
        }
        homeHandoffTask = Task { @MainActor in
            defer {
                window?.isHidden = true
                window?.rootViewController = nil
                withTransaction(reset) {
                    handoffWindow = nil
                    handoffScene = nil
                    homeHandoffVisible = nil
                    homeHandoffTask = nil
                }
            }
            let coverIn = reduceMotion ? 0.06 : 0.12
            withAnimation(.easeInOut(duration: coverIn)) { handoffSceneryOpacity = 1 }
            if let window {
                UIView.animate(withDuration: coverIn) { window.alpha = 1 }
            }
            // Render the cover fully opaque before replacing the old root.
            do { try await Task.sleep(for: .seconds(coverIn + 0.06)) } catch { return }
            #if DEBUG
            print("Onboarding handoff: scene cover ready; attaching Home")
            #endif
            withTransaction(reset) { onboardingCompleted = true }

            let deadline = ContinuousClock.now.advanced(by: .seconds(4))
            while !homeLayoutReady && ContinuousClock.now < deadline {
                do { try await Task.sleep(for: .milliseconds(25)) } catch { return }
            }
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            #if DEBUG
            print(
                "Onboarding handoff: Home geometry ready=\(homeLayoutReady), scenery frame=\(String(describing: homeSceneryFrame)); aligning scene cover"
            )
            #endif

            // Keep the scene opaque during the camera-like upward crop.
            // Once the still matches the real header, a brief dissolve only
            // removes the cover, without showing two different crops at once.
            if !reduceMotion, let homeSceneryFrame {
                sceneryMotion.targetFrame = homeSceneryFrame
                let alignmentDuration = 0.42
                withAnimation(.timingCurve(0.25, 0.46, 0.3, 1, duration: alignmentDuration)) {
                    sceneryMotion.progress = 1
                }
                do { try await Task.sleep(for: .seconds(alignmentDuration)) } catch { return }
            }
            let dissolveDuration = reduceMotion ? 0.12 : 0.16
            withAnimation(.easeInOut(duration: dissolveDuration)) { handoffSceneryOpacity = 0 }
            if let window {
                UIView.animate(
                    withDuration: dissolveDuration, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]
                ) {
                    window.alpha = 0
                }
            }
            homeHandoffVisible = true
            do { try await Task.sleep(for: .seconds(dissolveDuration)) } catch { return }
            window?.isHidden = true
            withTransaction(reset) { handoffScene = nil }
            let entry =
                reduceMotion ? 0.18 : OnboardingRouteTiming.total(entering: true, groups: HomeHandoffBeat.groups)
            do { try await Task.sleep(for: .seconds(max(0, entry - dissolveDuration))) } catch { return }
            #if DEBUG
            print("Onboarding handoff: Home reveal complete")
            #endif
        }
    }

    private func makeSceneryCover(scene: ReaderPreset) -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard
            let windowScene = scenes.first(where: {
                $0.activationState == .foregroundActive && $0.windows.contains(where: \.isKeyWindow)
            })
        else { return nil }
        let cover = UIWindow(windowScene: windowScene)
        let scenery = HomeSceneryCover(scene: scene, homePalette: appPalette, motion: sceneryMotion)
            .environment(environment)
            .ignoresSafeArea()
        let controller = UIHostingController(rootView: scenery)
        controller.view.backgroundColor = .clear
        controller.view.accessibilityElementsHidden = true
        cover.rootViewController = controller
        cover.backgroundColor = .clear
        cover.windowLevel = .normal + 1
        cover.isUserInteractionEnabled = false
        cover.accessibilityElementsHidden = true
        cover.alpha = 0
        // Never make the cover key: status bar, keyboard, and auth stay with
        // the user's existing window. It exists only for this visual handoff.
        cover.isHidden = false
        controller.view.layoutIfNeeded()
        return cover
    }

    private func observeAuthEvents() async {
        // Local fixture/unit hosts do not start account writes automatically.
        // Explicit live tests call completeSignIn after their own authorization.
        guard !AutomationContext.isActive, let clerk else { return }
        // Clerk restores its client asynchronously; wait for it before
        // reading the session or a restored sign-in is missed.
        for _ in 0..<100 {
            if clerk.isLoaded { break }
            try? await Task.sleep(for: .milliseconds(100))
        }

        // A session restored from a previous launch still needs its sync.
        if clerk.session != nil, !hasSyncedLaunchSession {
            hasSyncedLaunchSession = true
            Task { await environment.completeSignIn() }
        }

        for await event in clerk.auth.events {
            switch event {
            case .sessionChanged(let old, let new):
                guard old?.id != new?.id || old?.user?.id != new?.user?.id || old?.status != new?.status else { continue }
                environment.accountSessionChanged(from: old?.user?.id, to: new?.user?.id)
                if new != nil { Task { await environment.completeSignIn() } }
                else { showSignIn = false; environment.handleSignOut() }
            case .signedOut(let ended):
                if let current = currentLibrarySession(), current.id != ended.id { continue }
                showSignIn = false
                environment.handleSignOut()
            case .accountDeleted:
                showSignIn = false
                if let current = currentLibrarySession() {
                    environment.accountSessionChanged(from: nil, to: current.subject)
                    Task { await environment.completeSignIn() }
                } else {
                    environment.handleSignOut()
                }
            default: break
            }
        }
    }
}

@MainActor
private final class HomeSceneryMotion: ObservableObject {
    @Published var progress = 0.0
    @Published var targetFrame: CGRect?

    func reset() {
        progress = 0
        targetFrame = nil
    }
}

/// The same still is rendered once throughout the handoff. Changing its
/// aspect-fill viewport crops the landscape upward into the real Home header.
private struct HomeSceneryCover: View {
    let scene: ReaderPreset
    let homePalette: ReaderPalette
    @ObservedObject var motion: HomeSceneryMotion
    @AppStorage("scenery.app.image") private var imageEnabled = true
    @AppStorage("scenery.app.dim") private var dim = 0.0
    @Environment(\.accessibilityReduceTransparency) private var reducedTransparency

    var body: some View {
        GeometryReader { geometry in
            HomeSceneryInterpolation(
                scene: scene, homeBackground: homePalette.background,
                viewport: geometry.frame(in: .global), target: motion.targetFrame,
                progress: motion.progress,
                imageEnabled: imageEnabled && !reducedTransparency && !AppMode.isPrivatePreview,
                dim: min(1, max(0, dim)))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct HomeSceneryInterpolation: View, Animatable {
    let scene: ReaderPreset
    let homeBackground: Color
    let viewport: CGRect
    let target: CGRect?
    nonisolated var progress: Double
    let imageEnabled: Bool
    let dim: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private var sourceBackground: Color { ReaderPalette.resolved(scene, dark: true).background }
    private var p: Double { min(1, max(0, progress)) }

    var body: some View {
        let destination = target ?? viewport
        let width = mix(viewport.width, destination.width)
        let height = mix(viewport.height, destination.height)
        let centerX = mix(viewport.midX, destination.midX) - viewport.minX
        let centerY = mix(viewport.midY, destination.midY) - viewport.minY

        ZStack(alignment: .topLeading) {
            sourceBackground
            homeBackground.opacity(p)
            if imageEnabled {
                Image(scene.sceneAsset)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .overlay {
                        sourceBackground.opacity(dim * (1 - p))
                        homeBackground.opacity(dim * p)
                        LinearGradient(
                            stops: [
                                .init(color: sourceBackground.opacity(0.40 * (1 - p)), location: 0),
                                .init(color: sourceBackground.opacity(0.14 * (1 - p)), location: 0.44),
                                .init(color: sourceBackground.opacity(0.90 * (1 - p)), location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                    }
                    .mask {
                        LinearGradient(stops: homeSceneryMaskStops(progress: p), startPoint: .top, endPoint: .bottom)
                    }
                    .position(x: centerX, y: centerY)
            }
        }
        .frame(width: viewport.width, height: viewport.height)
        .clipped()
    }

    private func mix(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
        from + (to - from) * CGFloat(p)
    }
}

private struct HomeHandoffSceneryFrameKey: EnvironmentKey {
    static let defaultValue: Binding<CGRect?>? = nil
}

private struct HomeHandoffLayoutReadyKey: EnvironmentKey {
    static let defaultValue: Binding<Bool>? = nil
}

private struct HomeHandoffVisibleKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    var homeHandoffSceneryFrame: Binding<CGRect?>? {
        get { self[HomeHandoffSceneryFrameKey.self] }
        set { self[HomeHandoffSceneryFrameKey.self] = newValue }
    }

    var homeHandoffLayoutReady: Binding<Bool>? {
        get { self[HomeHandoffLayoutReadyKey.self] }
        set { self[HomeHandoffLayoutReadyKey.self] = newValue }
    }

    var homeHandoffVisible: Bool? {
        get { self[HomeHandoffVisibleKey.self] }
        set { self[HomeHandoffVisibleKey.self] = newValue }
    }
}

struct HomeHandoffBeat: ViewModifier {
    static let groups = 5
    let index: Int
    @Environment(\.homeHandoffVisible) private var handoffVisible
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        let visible = handoffVisible ?? true
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible || reduced ? 0 : 12)
            .blur(radius: visible || reduced ? 0 : 5)
            .animation(
                handoffVisible == nil
                    ? nil
                    : (reduced
                        ? .easeOut(duration: 0.18)
                        : OnboardingRouteTiming.animation(entering: true, index: index, count: Self.groups)),
                value: visible)
    }
}
