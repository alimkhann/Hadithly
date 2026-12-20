import SwiftUI
import ClerkKit

enum OnboardingNotificationPrompt {
    static func shouldRequest(pending: Bool, todayVisible: Bool, routePending: Bool) -> Bool {
        pending && todayVisible && !routePending
    }
}

enum ContinueWidgetRoute {
    enum Destination {
        case guest(GuestLayeredReadingPosition)
        case library(ProgressEntry, HadithRef)
        case unavailable(SyncPositionsSnapshotUnavailableTargetsItem)

        var target: ReaderOpenTarget? {
            switch self {
            case .guest(let position): return .resumeGuest(position)
            case .library(let entry, let hadith): return .resume(entry, hadith: hadith)
            case .unavailable: return nil
            }
        }
    }

    static func exactLibraryEntries(from entries: [ProgressEntry]) -> [ProgressEntry] {
        entries.filter { entry in
            entry.hadith?.collectionSlug == entry.collectionSlug
                && entry.position?.anchor.collectionSlug == entry.collectionSlug
        }
    }

    static func destination(
        from entries: [ProgressEntry], guest: GuestLayeredReadingPosition?,
        unavailable: [SyncPositionsSnapshotUnavailableTargetsItem] = []
    ) -> Destination? {
        let newest = exactLibraryEntries(from: entries).max { $0.updatedAt < $1.updatedAt }
        let newestTime = newest?.updatedAt.millisecondsSinceEpoch ?? 0
        if let blocked = unavailable.max(by: { $0.position.updatedAt < $1.position.updatedAt }),
            blocked.position.updatedAt >= max(newestTime, guest?.updatedAt ?? 0)
        {
            return .unavailable(blocked)
        }
        if let guest, guest.updatedAt > newestTime {
            return .guest(guest)
        }
        guard let entry = newest, let hadith = entry.hadith else { return nil }
        return .library(entry, hadith)
    }

    static func target(
        from entries: [ProgressEntry], guest: GuestLayeredReadingPosition? = nil,
        unavailable: [SyncPositionsSnapshotUnavailableTargetsItem] = []
    ) -> ReaderOpenTarget? {
        destination(from: entries, guest: guest, unavailable: unavailable)?.target
    }
}

enum LibraryPublisherTopicRouteGate {
    static func permits(
        issued: UUID, current: UUID, library: Bool, active: Bool,
        settings: Bool, signIn: Bool, readerOpen: Bool, routePending: Bool
    ) -> Bool {
        issued == current && library && active && !settings && !signIn && !readerOpen && !routePending
    }
}

struct MainTabsView: View {
    private enum TodayDestination: Hashable {
        case settings
    }

    @Binding var showSignIn: Bool

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("notifications.onboardingPromptPending") private var notificationPromptPending = false

    @Namespace private var readerEntryNamespace
    @State private var readerTarget: ReaderOpenTarget?
    @State private var topicRouteEpoch = UUID()
    @State private var selection = Self.initialSelection
    @State private var continueRequestPending = false
    @State private var continueRequestSubject: String?
    @State private var showUnavailableContinue = false
    @State private var todayAppeared = false
    @State private var todayPath = Self.initialTodayPath

    private static var initialTodayPath: NavigationPath {
        var path = NavigationPath()
        if AutomationContext.allows("-NativeFinishingFixture")
            && ProcessInfo.processInfo.environment["FINISH_SCREEN"] == "wadi-settings"
        {
            path.append(TodayDestination.settings)
        }
        return path
    }

    private static var initialSelection: Int {
        if AutomationContext.allows("-NativeFinishingFixture") {
            switch ProcessInfo.processInfo.environment["FINISH_SCREEN"] {
            case "wadi-library", "wadi-library-list": return 1
            case "wadi-saved", "wadi-saved-populated": return 2
            default: break
            }
        }
        return AppMode.isPrivatePreview ? 1 : 0
    }

    private var isWadiDashboardPreview: Bool {
        AutomationContext.allows("-NativeFinishingFixture")
            && ProcessInfo.processInfo.environment["FINISH_SCREEN"]?.hasPrefix("wadi-") == true
    }

    @ViewBuilder private var todayTab: some View {
        #if DEBUG
        if isWadiDashboardPreview {
            TodayView(readerEntry: readerEntry, openSettings: openSettings, previewState: "wadi")
        } else {
            TodayView(readerEntry: readerEntry, openSettings: openSettings)
        }
        #else
        TodayView(readerEntry: readerEntry, openSettings: openSettings)
        #endif
    }

    private var readerEntry: ReaderEntryPresentation {
        ReaderEntryPresentation(
            namespace: readerEntryNamespace, open: openReader,
            libraryTopics: .init(epoch: topicRouteEpoch, open: openLibraryTopic))
    }

    private func openReader(_ target: ReaderOpenTarget) {
        topicRouteEpoch = UUID()
        readerTarget = target
    }

    private var readerRoutePending: Bool {
        environment.links.pendingLink != nil || environment.links.pendingContinueRequest != nil
            || continueRequestPending
    }

    private func openLibraryTopic(_ target: ReaderOpenTarget, issued: UUID) {
        guard target.installedTopicLanding != nil,
            LibraryPublisherTopicRouteGate.permits(
                issued: issued, current: topicRouteEpoch, library: selection == 1,
                active: scenePhase == .active, settings: selection == 0 && !todayPath.isEmpty,
                signIn: showSignIn, readerOpen: readerTarget != nil, routePending: readerRoutePending)
        else { return }
        openReader(target)
    }

    private var notificationPromptReady: Bool {
        let todayVisible =
            scenePhase == .active && todayAppeared && selection == 0 && !showSignIn && readerTarget == nil
        return OnboardingNotificationPrompt.shouldRequest(
            pending: notificationPromptPending,
            todayVisible: todayVisible,
            routePending: readerRoutePending
        )
    }

    private func openSettings() {
        guard todayPath.isEmpty else { return }
        topicRouteEpoch = UUID()
        todayPath.append(TodayDestination.settings)
    }

    private var todayStack: some View {
        NavigationStack(path: $todayPath) {
            todayTab
                .navigationDestination(for: TodayDestination.self) { destination in
                    switch destination {
                    case .settings: settingsDestination
                    }
                }
                .onAppear { todayAppeared = true }
                .onDisappear { todayAppeared = false }
        }
    }

    private var libraryStack: some View {
        NavigationStack {
            #if DEBUG
            if isWadiDashboardPreview {
                LibraryView(readerEntry: readerEntry, previewLoading: false)
            } else {
                LibraryView(readerEntry: readerEntry)
            }
            #else
            LibraryView(readerEntry: readerEntry)
            #endif
        }
    }

    private var savedStack: some View {
        NavigationStack {
            #if DEBUG
            if isWadiDashboardPreview && ProcessInfo.processInfo.environment["FINISH_SCREEN"] != "wadi-saved-populated"
            {
                SavedView(readerEntry: readerEntry, previewState: .ready, openLibrary: { selection = 1 })
            } else {
                SavedView(readerEntry: readerEntry, openLibrary: { selection = 1 })
            }
            #else
            SavedView(readerEntry: readerEntry, openLibrary: { selection = 1 })
            #endif
        }
    }

    @ViewBuilder private var settingsDestination: some View {
        #if FAWAZ_PREVIEW
        FawazPreviewSettingsView()
        #else
        SettingsView(showSignIn: $showSignIn)
            .navigationDestination(isPresented: $showSignIn) {
                SignInView(
                    onAuthenticated: {
                        await environment.completeSignIn()
                        showSignIn = false
                    }, onDismiss: { showSignIn = false }, embeddedInNavigation: true)
            }
        #endif
    }

    @available(iOS 18.0, *)
    private var adaptableTabs: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "sun.max", value: 0) { todayStack }
            Tab("Library", systemImage: "books.vertical", value: 1) { libraryStack }
            Tab("Saved", systemImage: "bookmark", value: 2) { savedStack }
        }
        .tabViewStyle(.sidebarAdaptable)
    }

    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 27.0, *) {
            adaptableTabs.defaultTabBarPlacement(.sidebar)
        } else if #available(iOS 18.0, *) {
            adaptableTabs
        } else {
            TabView(selection: $selection) {
                todayStack.tabItem { Label("Home", systemImage: "sun.max") }.tag(0)
                libraryStack.tabItem { Label("Library", systemImage: "books.vertical") }.tag(1)
                savedStack.tabItem { Label("Saved", systemImage: "bookmark") }.tag(2)
            }
        }
    }

    var body: some View {
        tabs
            .tint(palette.interactive)
            .onChange(of: selection) { _, _ in topicRouteEpoch = UUID() }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { topicRouteEpoch = UUID() }
            }
            .onChange(of: showSignIn) { _, visible in
                if visible { topicRouteEpoch = UUID() }
            }
            #if FAWAZ_PREVIEW
        .readerEntryCover(item: $readerTarget, in: readerEntryNamespace) { FawazReaderEntry(target: $0) }
        #else
        .readerEntryCover(item: $readerTarget, in: readerEntryNamespace)
        .task {
            environment.library.refresh()
            writeContinueWidget()
            consumePendingLink()
            consumeContinueWidget()
        }
        .task(id: notificationPromptReady) {
            guard notificationPromptReady else { return }
            await Task.yield()
            guard notificationPromptReady else { return }
            notificationPromptPending = false
            let subject = currentLibrarySession()?.subject
            Task {
                if await environment.push.requestAuthorizationAndRegister() {
                    await environment.acceptOnboardingNotificationGrant(subject: subject)
                }
            }
        }
        .onChange(of: environment.links.pendingLink) { _, newValue in
            guard newValue != nil else { return }
            consumePendingLink()
        }
        .onChange(of: environment.links.pendingContinueRequest) { _, newValue in
            guard newValue != nil else { return }
            consumeContinueWidget()
        }
        .task(id: environment.offline.guestLayeredPosition?.collection) {
            let store = environment.offline
            guard store.permitsLocalLayeredDiscovery, currentLibrarySession() == nil,
                let receipt = store.guestLayeredPosition
            else { return }
            await store.updateLayeredInstallStatus(receipt.collection)
        }
        .onChange(of: guestContinue) { _, _ in
            writeContinueWidget()
            resolveContinueWidgetRequest()
        }
        .onChange(of: environment.library.unavailableTargets) { _, _ in
            writeContinueWidget()
            resolveContinueWidgetRequest()
        }
        .alert("Continue reading", isPresented: $showUnavailableContinue) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(WidgetContinueSnapshot.unavailableMessage(locale: environment.preferences.preferences.uiLocale))
        }
        .onChange(of: environment.library.progress) { _, _ in
            writeContinueWidget()
            resolveContinueWidgetRequest()
        }
        .onChange(of: environment.widgetProgress.progressSummaries) { _, _ in
            writeContinueWidget()
        }
        .onChange(of: environment.preferences.preferences) { _, _ in
            writeContinueWidget()
        }
        // The reader shortcut sheet's EDIT affordance dismisses the reader
        // and lands here on the Saved tab.
        .onReceive(NotificationCenter.default.publisher(for: .hadithlyOpenSavedTab)) { _ in
            selection = 2
        }
        #endif
    }

    private func consumePendingLink() {
        guard let link = environment.links.consumePending() else { return }
        openReader(.link(link))
    }

    private func consumeContinueWidget() {
        guard environment.links.consumeContinueRequest() else { return }
        topicRouteEpoch = UUID()
        continueRequestPending = true
        continueRequestSubject = currentLibrarySession()?.subject
        environment.library.refresh()
        resolveContinueWidgetRequest()
    }

    private func resolveContinueWidgetRequest() {
        guard continueRequestPending else { return }
        if let subject = continueRequestSubject, subject != currentLibrarySession()?.subject {
            continueRequestPending = false
            continueRequestSubject = nil
            return
        }
        guard let destination = continueDestination else { return }
        continueRequestPending = false
        continueRequestSubject = nil
        if case .unavailable = destination {
            showUnavailableContinue = true
        } else if let target = destination.target {
            openReader(target)
        }
    }

    private var guestContinue: GuestLayeredReadingPosition? {
        GuestReaderEntry.position(in: environment)
    }

    private var continueDestination: ContinueWidgetRoute.Destination? {
        ContinueWidgetRoute.destination(
            from: environment.library.progress, guest: guestContinue,
            unavailable: environment.library.unavailableTargets)
    }

    private func writeContinueWidget() {
        let locale = environment.preferences.preferences.uiLocale
        switch continueDestination {
        case .guest(let position):
            WidgetSnapshotStore.saveContinue(
                WidgetContinueSnapshot(
                    reference: position.reference, progressFraction: nil, progressOrdinal: nil, progressTotal: nil,
                    locale: locale, updatedAt: Date(timeIntervalSince1970: position.updatedAt / 1_000)))
        case .library(let entry, let hadith):
            let summary = environment.widgetProgress.progressSummaries[entry.collectionSlug]
            let ordinal = Double(hadith.hadithNumber ?? "")
            let total = summary?.totalHadiths
            let fraction = ordinal.flatMap { read in total.map { max(0, min(1, read / $0)) } }
            WidgetSnapshotStore.saveContinue(
                WidgetContinueSnapshot(
                    reference: hadith.referenceDisplay, progressFraction: fraction,
                    progressOrdinal: ordinal.map(Int.init),
                    progressTotal: total.map(Int.init), locale: locale, updatedAt: entry.updatedAt))
        case .unavailable(let target):
            WidgetSnapshotStore.saveContinue(
                WidgetContinueSnapshot(
                    reference: "", progressFraction: nil, progressOrdinal: nil, progressTotal: nil, locale: locale,
                    updatedAt: Date(timeIntervalSince1970: target.position.updatedAt / 1_000), isUnavailable: true))
        case nil:
            WidgetSnapshotStore.saveContinue(nil)
        }
    }

}

enum ReadingStage {
    static let column: CGFloat = 620

    static func showsSpread(
        size: CGSize, regularWidth: Bool, accessibility: Bool,
        division: ClosedRange<CGFloat>?
    ) -> Bool {
        guard regularWidth, !accessibility else { return false }
        let hasFold = division.map { $0.upperBound > $0.lowerBound } ?? false
        return hasFold || size.width > size.height
    }

    static func welcomeShelfHeight(in size: CGSize, regularWidth: Bool, accessibility: Bool) -> CGFloat {
        let maximum: CGFloat = regularWidth ? 396 : 272
        let ideal = size.height * (accessibility ? 0.36 : 0.41)
        return min(maximum, max(150, ideal), size.width * 0.43 / 0.65)
    }
}

extension GeometryProxy {
    var verticalReadingDivision: ClosedRange<CGFloat>? {
        guard #available(iOS 27.1, *),
            let fold = reservedRegions(kind: .division, options: .includeInactive)
                .first(where: { $0.frame.height > $0.frame.width })
        else { return nil }
        let rect = fold.frame
        guard rect.midX > 0, rect.midX < size.width else { return nil }
        guard fold.isActive else { return rect.midX...rect.midX }
        let start = max(0, rect.minX - fold.margins.leading)
        let end = min(size.width, rect.maxX + fold.margins.trailing)
        return start...max(start, end)
    }
}

struct DashboardBackdrop: View {
    @Environment(\.readerPalette) private var palette

    var body: some View {
        palette.background.ignoresSafeArea()
    }
}

extension View {
    func scenicHeader(library: Bool = false) -> some View {
        modifier(ScenicHeader(library: library))
    }
}

struct ScenicScroll {
    let translation: CGFloat
    let scale: CGFloat
    let opacity: Double

    init(offset: CGFloat, height: CGFloat, reduceMotion: Bool) {
        let extent = max(1, height)
        let progress = min(1, max(0, offset / extent))
        translation = reduceMotion ? 0 : -extent * 0.48 * progress
        scale = reduceMotion ? 1 : 1 + min(0.18, max(0, -offset / extent) * 0.4)
        opacity = 1 - Double(progress * progress * (3 - 2 * progress))
    }
}

private struct ScenicHeader: ViewModifier {
    let library: Bool
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var offset: CGFloat = 0

    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency || AppMode.isPrivatePreview {
            content.background { DashboardBackdrop() }
        } else if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    min(640, max(-280, geometry.contentOffset.y + geometry.contentInsets.top)).rounded()
                } action: { _, value in
                    offset = value
                }
                .background { landscape }
        } else {
            content.background { landscape }
        }
    }

    private var landscape: some View {
        GeometryReader { frame in
            let height = min(640, frame.size.height * (library ? 0.50 : 0.56))
            let scroll = ScenicScroll(offset: offset, height: height, reduceMotion: reduceMotion)
            WadiRumBackdrop(unshaded: true)
                .overlay {
                    if !reduceMotion && scroll.opacity > 0 {
                        ScenicAir()
                            .offset(y: scroll.translation * 0.22)
                            .clipped()
                    }
                }
                .frame(width: frame.size.width, height: height)
                .compositingGroup()
                .mask {
                    let visibility = library ? 0.56 : 0.64
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(visibility), location: 0),
                            .init(color: .black.opacity(visibility), location: 0.44),
                            .init(color: .black.opacity(visibility * 0.82), location: 0.64),
                            .init(color: .black.opacity(visibility * 0.33), location: 0.83),
                            .init(color: .clear, location: 0.99),
                            .init(color: .clear, location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                }
                .scaleEffect(scroll.scale, anchor: .top)
                .offset(y: scroll.translation)
                .opacity(scroll.opacity)
        }
        .background(palette.background)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ScenicAir: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.readerPalette) private var palette
    @AppStorage("scenery.app.image") private var imageEnabled = true
    @AppStorage("scenery.app.dim") private var dim = 0.0
    @State private var visible = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var drifting = false

    var body: some View {
        GeometryReader { frame in
            if visible && imageEnabled && dim < 1 && phase == .active && !lowPower {
                let size = frame.size
                ZStack {
                    EllipticalGradient(colors: [palette.textPrimary.opacity(0.13), .clear])
                        .frame(width: size.width * 1.15, height: size.height * 0.50)
                        .offset(x: size.width * (drifting ? 0.19 : -0.30), y: -size.height * 0.16)
                        .animation(.easeInOut(duration: 17).repeatForever(), value: drifting)
                    EllipticalGradient(colors: [palette.background.opacity(0.19), .clear])
                        .frame(width: size.width * 1.28, height: size.height * 0.32)
                        .offset(x: size.width * (drifting ? -0.24 : 0.32), y: size.height * 0.07)
                        .animation(.easeInOut(duration: 23).repeatForever(), value: drifting)
                }
                .frame(width: size.width, height: size.height)
                .opacity(min(1, 1 - dim))
                .onAppear { drifting = true }
                .onDisappear { drifting = false }
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

struct DashboardGlass: View {
    var groupedRow = false
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Group {
            if groupedRow {
                pane(Rectangle())
                    .padding(.vertical, -Theme.Spacing.sm)
                    .clipped()
            } else {
                pane(Theme.Shape.panel)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func pane<Surface: InsettableShape>(_ shape: Surface) -> some View {
        if reduceTransparency || contrast == .increased || AppMode.isPrivatePreview {
            shape.fill(palette.surface)
        } else if #available(iOS 26.0, *) {
            shape.fill(.clear)
                .glassEffect(.regular.tint(palette.surface.opacity(palette.isDark ? 0.20 : 0.35)), in: shape)
                .overlay { shape.strokeBorder(palette.textPrimary.opacity(0.09)) }
        } else {
            shape.fill(.regularMaterial)
                .overlay { shape.fill(palette.surface.opacity(0.22)) }
        }
    }
}

#Preview {
    MainTabsView(showSignIn: .constant(false))
        .preferredColorScheme(.dark)
}
