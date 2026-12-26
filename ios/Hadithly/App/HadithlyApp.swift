import AppIntents
import ClerkKit
import SwiftUI
import UIKit

#if DEBUG && targetEnvironment(simulator)
import Darwin
#endif
#if DEBUG && HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
import UserNotifications
#endif

#if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
// Local UI iteration; the bundled device injector exists only in the separately signed preview target.
@MainActor
final class LivePreviewObserver: ObservableObject {
    static let shared = LivePreviewObserver()
    @Published private(set) var generation = 0
    private var token: NSObjectProtocol?

    private init() {
        token = NotificationCenter.default.addObserver(
            forName: Notification.Name("INJECTION_BUNDLE_NOTIFICATION"), object: nil, queue: .main
        ) { _ in
            Task { @MainActor in LivePreviewObserver.shared.generation += 1 }
        }
    }

    static func start() {
        if AppMode.isFunctionalLocalPreview {
            #if HADITHLY_ENABLE_LOCAL_INJECTION
            guard ProcessInfo.processInfo.arguments.contains("-EnableDeviceInjection") else { return }
            #else
            return
            #endif
        }
        _ = shared
        // Structural SwiftUI edits must use a fresh build. Keep the fast
        // injection option for intentional method-only design iterations.
        guard !ProcessInfo.processInfo.arguments.contains("-NoLiveInjection") else {
            print("Hadithly live preview: stable build, injection disabled")
            return
        }
        #if targetEnvironment(simulator)
        guard let path = simulatorInjectionBundlePath() else {
            print("Hadithly live preview: injection bundle unavailable")
            return
        }
        #elseif HADITHLY_DEVICE_LIVE_PREVIEW
        guard ProcessInfo.processInfo.arguments.contains("-EnableDeviceInjection"),
            let host = ProcessInfo.processInfo.environment["INJECTION_HOST"], !host.isEmpty,
            let path = Bundle.main.path(forResource: "iOSInjection", ofType: "bundle")
        else {
            print("Hadithly live preview: device injection not requested")
            return
        }
        #endif
        guard let bundle = Bundle(path: path), bundle.load() else {
            print("⚠️ Hadithly live preview: injection bundle unavailable")
            return
        }
        print("Hadithly live preview: InjectionIII loaded")
    }

    #if targetEnvironment(simulator)
    // Simulator's NSHomeDirectory() is the app container, not the host's
    // login home. getpwuid obtains the actual host user without a fixed path.
    private static func simulatorInjectionBundlePath() -> String? {
        let suffix = "InjectionIII.app/Contents/Resources/iOSInjection.bundle"
        let explicit = ProcessInfo.processInfo.environment["HADITHLY_INJECTION_BUNDLE_PATH"]
        let hostHome = getpwuid(getuid()).flatMap { entry in
            entry.pointee.pw_dir.map { String(cString: $0) }
        }
        let paths = [
            explicit,
            hostHome.map {
                URL(fileURLWithPath: $0).appendingPathComponent("Applications").appendingPathComponent(suffix).path
            },
            "/Applications/" + suffix,
        ]
        return paths.compactMap { $0 }.first {
            $0.hasPrefix("/") && URL(fileURLWithPath: $0).lastPathComponent == "iOSInjection.bundle"
                && FileManager.default.fileExists(atPath: $0)
        }
    }
    #endif
}
#endif

@main
struct HadithlyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var environment = AppEnvironment()
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @State private var livePreviewLaunchID = 0
    #endif
    #if FAWAZ_PREVIEW
    @State private var fawazPreview = FawazPreviewSession()
    #endif

    init() {
        AppBarTypography.installInitialFonts(category: UIApplication.shared.preferredContentSizeCategory)
        #if DEBUG && HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
        if AppMode.isFunctionalLocalPreview,
            ProcessInfo.processInfo.arguments.contains("-ResetLocalOnboarding")
        {
            let preferences = UserDefaults.standard
            preferences.set(false, forKey: "onboarding.completed")
            preferences.set(0, forKey: "onboarding.la2.step")
            preferences.set(0, forKey: "onboarding.la2.visited")
            preferences.set(false, forKey: "onboarding.explicitDailyGoal")
            for key in [
                "onboarding.languageRequestSession", "onboarding.localIntentCodes",
                "onboarding.localAcquisition", "onboarding.localSocialSource",
            ] {
                preferences.removeObject(forKey: key)
            }
            print("Local onboarding replay: reset onboarding state")
        } else if AppMode.isFunctionalLocalPreview,
            ProcessInfo.processInfo.arguments.contains("-ShowLocalOnboardingAccount")
        {
            // Replay only the final page. Preserve preferences, goals, saved items and auth.
            let preferences = UserDefaults.standard
            preferences.set(false, forKey: "onboarding.completed")
            preferences.set(OnboardingStep.account.rawValue, forKey: "onboarding.la2.step")
            print("Local onboarding replay: final account page")
        }
        #endif
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        LivePreviewObserver.start()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            LocalizedAppRoot()
                .environment(environment)
                #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
            .id(livePreviewLaunchID)
            .task {
                #if HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
                if ProcessInfo.processInfo.arguments.contains("-SendLocalPreviewNotifications") {
                    await LocalPreviewNotificationPair.send(preferences: environment.preferences.preferences)
                }
                #endif
                guard AutomationContext.allows("-NativeFinishingFixture") else { return }
                let marker = FileManager.default.temporaryDirectory.appendingPathComponent("hadithly-ui-replay")
                while !Task.isCancelled {
                    if let command = try? String(contentsOf: marker, encoding: .utf8) {
                        try? FileManager.default.removeItem(at: marker)
                        switch command.trimmingCharacters(in: .whitespacesAndNewlines) {
                        case "launch": livePreviewLaunchID += 1
                        case "onboarding":
                            NotificationCenter.default.post(name: .init("HadithlyLiveOnboardingReplay"), object: nil)
                        default: break
                        }
                    }
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                }
            }
                #endif
                #if FAWAZ_PREVIEW
            .modifier(PrivatePreviewCover())
            .environment(fawazPreview)
            .environment(\.openURL, OpenURLAction { _ in .discarded })
            #endif
        }
    }
}

#if DEBUG && HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
@MainActor
private enum LocalPreviewNotificationPair {
    private static var sent = false

    static func send(preferences: ReaderPreferences) async {
        guard !sent else { return }
        sent = true
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            print("Local notification test: NOT AUTHORIZED (\(status.rawValue))")
            return
        }
        let locale = Locale(identifier: preferences.uiLocale)
        let minutes = min(1440, max(1, UserDefaults.standard.integer(forKey: "onboarding.readingMinutes")))
        let selectedMinutes = UserDefaults.standard.object(forKey: "onboarding.readingMinutes") == nil ? 5 : minutes
        let duration = Duration.seconds(Int64(selectedMinutes) * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .narrow, zeroValueUnits: .hide).locale(locale))
        let goal = UNMutableNotificationContent()
        goal.title = String(localized: "Reading goal", locale: locale)
        goal.body = String(localized: "Time to read", locale: locale) + "\n" + duration
        goal.sound = .default
        let daily = UNMutableNotificationContent()
        daily.title = String(localized: "Daily hadith", locale: locale)
        let code = preferences.translationVisible ? preferences.translationLocale : "ar"
        let passage = PreviewFirstReadingSample.previewText(for: code) ?? PreviewFirstReadingSample.original
        daily.body = passage + "\n" + PreviewFirstReadingSample.reference
        daily.sound = .default
        let batch = "hadithly-local-test-" + UUID().uuidString
        let goalID = batch + "-goal"
        let dailyID = batch + "-hadith"
        do {
            try await center.add(
                UNNotificationRequest(
                    identifier: goalID, content: goal,
                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: 6, repeats: false)))
            try await center.add(
                UNNotificationRequest(
                    identifier: dailyID, content: daily,
                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: 12, repeats: false)))
            let pending = await center.pendingNotificationRequests()
            let ids = Set(pending.map(\.identifier))
            print("Local notification test: scheduled goal=\(ids.contains(goalID)) daily=\(ids.contains(dailyID))")
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            let delivered = Set(await center.deliveredNotifications().map { $0.request.identifier })
            print(
                "Local notification test: delivered goal=\(delivered.contains(goalID)) daily=\(delivered.contains(dailyID))"
            )
        } catch {
            print("Local notification test: scheduling failure \(error.localizedDescription)")
        }
    }
}
#endif

/// Reads locale and direction inside the observable view tree. Keeping these
/// environment values here makes a live RTL-to-LTR switch update the existing
/// window instead of relying on the App scene body to be reevaluated.
private struct LocalizedAppRoot: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let preferences = environment.preferences.preferences
        let uiLocale = preferences.uiLocale

        AppPaletteRoot(preferences: preferences) {
            RootView()
                #if !FAWAZ_PREVIEW
            .modifier(WordmarkLaunch())
            .modifier(BetaFeedbackHost())
                #endif
        }
        .environment(environment.guestData)
        .environment(environment.library)
        .environment(environment.push)
        #if !FAWAZ_PREVIEW
        .environment(Clerk.shared)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { environment.analytics.flush() }
        }
        #endif
        .appFont(.body)
        .environment(\.locale, Locale(identifier: uiLocale))
        .environment(
            \.layoutDirection,
            LocaleFallback.isRTL(uiLocale) ? .rightToLeft : .leftToRight
        )
    }
}

/// One palette owner for all app content, presented sheets, tabs, and bars.
/// Updating the preference only invalidates this environment; it never changes
/// a view identity, so NavigationStack and Reader state remain in place.
private struct AppPaletteRoot<Content: View>: View {
    @Environment(\.colorScheme) private var systemScheme
    let preferences: ReaderPreferences
    let content: Content
    private var theme: ReaderTheme { preferences.appTheme }

    init(preferences: ReaderPreferences, @ViewBuilder content: () -> Content) {
        self.preferences = preferences
        self.content = content()
    }

    private var palette: ReaderPalette {
        ReaderPalette.resolvedApp(preferences, systemDark: systemScheme == .dark)
    }

    private var themedContent: Content {
        Theme.install(palette)
        return content
    }

    var body: some View {
        themedContent
            .nativeAppearanceBoundary()
            .environment(\.readerPalette, palette)
            .environment(\.readerTheme, theme)
            .environment(
                \.readerSystemDark,
                UIScreen.main.traitCollection.userInterfaceStyle == .unspecified
                    ? (systemScheme == .dark) : UIScreen.main.traitCollection.userInterfaceStyle == .dark
            )
            .tint(palette.interactive)
            .preferredColorScheme(ReaderPalette.preferredColorScheme(for: theme))
    }
}

@available(iOS 27, *)
final class ReaderOrientationSceneDelegate: NSObject, UIWindowSceneDelegate {
    func supportedInterfaceOrientations(for scene: UIWindowScene) -> UIInterfaceOrientationMask {
        ReaderOrientation.supportedOrientations(in: scene)
    }
}

@MainActor
@Observable
final class ReaderOrientation {
    private static let readers = NSMapTable<UIWindowScene, ReaderOrientation>.weakToWeakObjects()

    private weak var scene: UIWindowScene?
    private var observation: NSKeyValueObservation?
    private var lockedMask: UIInterfaceOrientationMask?
    private(set) var interfaceOrientation: UIInterfaceOrientation = .unknown
    fileprivate(set) var isResizing = false

    var isLocked: Bool { lockedMask != nil }
    var windowScene: UIWindowScene? { scene }
    var windowSafeInsets: UIEdgeInsets? { scene?.keyWindow?.safeAreaInsets }
    fileprivate var currentOrientation: UIInterfaceOrientation? { scene?.effectiveGeometry.interfaceOrientation }

    static func supportedOrientations(in scene: UIWindowScene?) -> UIInterfaceOrientationMask {
        guard let scene else { return .portrait }
        if let reader = readers.object(forKey: scene) {
            return reader.lockedMask ?? (scene.traitCollection.userInterfaceIdiom == .pad ? .all : .allButUpsideDown)
        }
        return appOrientations(in: scene.traitCollection)
    }

    private static func appOrientations(in traits: UITraitCollection) -> UIInterfaceOrientationMask {
        if traits.userInterfaceIdiom == .pad { return .all }
        if traits.horizontalSizeClass == .regular && traits.verticalSizeClass == .regular {
            return .allButUpsideDown
        }
        return .portrait
    }

    func toggleLock() {
        guard let scene else { return }
        let orientation = scene.effectiveGeometry.interfaceOrientation
        if isLocked {
            lockedMask = nil
        } else {
            guard orientation != .unknown else { return }
            lockedMask = UIInterfaceOrientationMask(rawValue: 1 << orientation.rawValue)
        }
        Self.refresh(scene)
    }

    fileprivate func attach(to newScene: UIWindowScene?) {
        guard scene !== newScene else { return }
        observation = nil
        if let scene, Self.readers.object(forKey: scene) === self {
            Self.readers.removeObject(forKey: scene)
            Self.refresh(scene)
            if Self.appOrientations(in: scene.traitCollection) == .portrait,
                !scene.effectiveGeometry.interfaceOrientation.isPortrait
            {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
            }
        }
        scene = newScene
        guard let newScene else { return }
        Self.readers.setObject(self, forKey: newScene)
        observation = newScene.observe(\.effectiveGeometry, options: [.initial, .new]) { [weak self] scene, _ in
            Task { @MainActor in
                guard let self, self.scene === scene else { return }
                let orientation = scene.effectiveGeometry.interfaceOrientation
                if self.interfaceOrientation != orientation {
                    self.interfaceOrientation = orientation
                }
            }
        }
        Self.refresh(newScene)
    }

    private static func refresh(_ scene: UIWindowScene) {
        var controller = scene.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
    }
}

struct ReaderOrientationBoundary: UIViewControllerRepresentable {
    let orientation: ReaderOrientation
    let onResize: () -> Void

    func makeUIViewController(context: Context) -> WindowObserver {
        let observer = WindowObserver()
        observer.orientation = orientation
        observer.onResize = onResize
        return observer
    }

    func updateUIViewController(_ observer: WindowObserver, context: Context) {
        observer.onResize = onResize
    }

    static func dismantleUIViewController(_ observer: WindowObserver, coordinator: ()) {
        observer.orientation?.attach(to: nil)
        observer.orientation = nil
    }

    final class WindowObserver: UIViewController {
        weak var orientation: ReaderOrientation?
        var onResize: (() -> Void)?

        override func loadView() {
            let observer = SceneView()
            observer.isUserInteractionEnabled = false
            observer.onMove = { [weak self] scene in self?.orientation?.attach(to: scene) }
            view = observer
        }

        override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            let previousOrientation = orientation?.currentOrientation
            orientation?.isResizing = true
            let registered = coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                guard let self, let orientation, orientation.isResizing else { return }
                if orientation.currentOrientation != previousOrientation { onResize?() }
                orientation.isResizing = false
            }
            if !registered { orientation?.isResizing = false }
        }
    }

    final class SceneView: UIView {
        var onMove: ((UIWindowScene?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onMove?(window?.windowScene)
        }
    }
}
