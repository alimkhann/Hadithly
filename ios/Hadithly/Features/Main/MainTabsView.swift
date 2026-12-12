import SwiftUI
import ClerkKit

enum OnboardingNotificationPrompt {
    static func shouldRequest(pending: Bool, todayVisible: Bool, routePending: Bool) -> Bool {
        pending && todayVisible && !routePending
    }
}

enum ContinueWidgetRoute {
    static func target(from entries: [ProgressEntry]) -> ReaderOpenTarget? {
        guard let entry = entries
            .filter({ $0.hadith != nil && $0.position != nil })
            .max(by: { $0.updatedAt < $1.updatedAt }),
            let hadith = entry.hadith
        else { return nil }
        return .resume(entry, hadith: hadith)
    }
}

struct MainTabsView: View {
    @Binding var showSignIn: Bool

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("notifications.onboardingPromptPending") private var notificationPromptPending = false

    @Namespace private var readerEntryNamespace
    @State private var readerTarget: ReaderOpenTarget?
    @State private var selection = Self.initialSelection
    @State private var continueRequestPending = false
    @State private var todayAppeared = false

    private static var initialSelection: Int {
        if AutomationContext.allows("-NativeFinishingFixture") {
            switch ProcessInfo.processInfo.environment["FINISH_SCREEN"] {
            case "wadi-library", "wadi-library-list": return 1
            case "wadi-saved", "wadi-saved-populated": return 2
            case "wadi-settings": return 3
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
            TodayView(readerEntry: readerEntry, previewState: "wadi")
        } else {
            TodayView(readerEntry: readerEntry)
        }
        #else
        TodayView(readerEntry: readerEntry)
        #endif
    }

    private var readerEntry: ReaderEntryPresentation {
        ReaderEntryPresentation(namespace: readerEntryNamespace, open: { readerTarget = $0 })
    }

    private var notificationPromptReady: Bool {
        let todayVisible =
            scenePhase == .active && todayAppeared && selection == 0 && !showSignIn && readerTarget == nil
        let routePending =
            environment.links.pendingLink != nil || environment.links.pendingContinueRequest != nil
            || continueRequestPending
        return OnboardingNotificationPrompt.shouldRequest(
            pending: notificationPromptPending,
            todayVisible: todayVisible,
            routePending: routePending
        )
    }

    private var todayStack: some View {
        NavigationStack {
            todayTab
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

    private var settingsStack: some View {
        NavigationStack {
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
    }

    @available(iOS 18.0, *)
    private var adaptableTabs: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: "sun.max", value: 0) { todayStack }
            Tab("Library", systemImage: "books.vertical", value: 1) { libraryStack }
            Tab("Saved", systemImage: "bookmark", value: 2) { savedStack }
            Tab("Settings", systemImage: "gearshape", value: 3) { settingsStack }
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
                todayStack.tabItem { Label("Today", systemImage: "sun.max") }.tag(0)
                libraryStack.tabItem { Label("Library", systemImage: "books.vertical") }.tag(1)
                savedStack.tabItem { Label("Saved", systemImage: "bookmark") }.tag(2)
                settingsStack.tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
            }
        }
    }

    var body: some View {
        tabs
        .tint(palette.interactive)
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
        readerTarget = .link(link)
    }

    private func consumeContinueWidget() {
        guard environment.links.consumeContinueRequest() else { return }
        continueRequestPending = true
        environment.library.refresh()
        resolveContinueWidgetRequest()
    }

    private func resolveContinueWidgetRequest() {
        guard continueRequestPending,
              let target = ContinueWidgetRoute.target(from: environment.library.progress)
        else { return }
        readerTarget = target
        continueRequestPending = false
    }

    private func writeContinueWidget() {
        guard let entry = environment.library.continueReading, let hadith = entry.hadith else {
            WidgetSnapshotStore.saveContinue(nil)
            return
        }
        let preferences = environment.preferences.preferences
        let summary = environment.widgetProgress.progressSummaries[entry.collectionSlug]
        let ordinal = Double(hadith.hadithNumber ?? "")
        let total = summary?.totalHadiths
        let fraction = ordinal.flatMap { read in total.map { max(0, min(1, read / $0)) } }
        WidgetSnapshotStore.saveContinue(WidgetContinueSnapshot(
            reference: hadith.referenceDisplay,
            progressFraction: fraction,
            progressOrdinal: ordinal.map(Int.init),
            progressTotal: total.map(Int.init),
            locale: preferences.uiLocale,
            updatedAt: entry.updatedAt
        ))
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
    var library = false
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            palette.background
            if !reduceTransparency && !AppMode.isPrivatePreview {
                WadiRumBackdrop(unshaded: true)
                LinearGradient(
                    stops: [
                        .init(color: palette.background.opacity(0.40), location: 0),
                        .init(color: palette.background.opacity(palette.isDark ? 0.10 : 0.16), location: 0.18),
                        .init(color: palette.background.opacity(library ? 0.19 : 0.07), location: 0.38),
                        .init(color: palette.background.opacity(library ? 0.54 : 0.23), location: 0.53),
                        .init(color: palette.background.opacity(library ? 0.82 : 0.64), location: 0.71),
                        .init(color: palette.background.opacity(0.91), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                GeometryReader { geometry in
                    Rectangle().fill(.thinMaterial)
                        .frame(height: min(geometry.size.height * 0.18, 148))
                        .mask {
                            LinearGradient(
                                colors: [.black, .black.opacity(0.6), .clear],
                                startPoint: .top, endPoint: .bottom)
                        }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
