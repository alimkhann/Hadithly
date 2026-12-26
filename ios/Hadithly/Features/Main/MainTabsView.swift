import ClerkKit
import Observation
import SwiftUI
import UIKit

enum OnboardingNotificationPrompt {
    static func shouldRequest(pending: Bool, todayVisible: Bool, routePending: Bool) -> Bool {
        pending && todayVisible && !routePending
    }
}

/// Both switches are suggested ON; only the two explicit buttons commit a
/// choice. Closing or dragging away never silently grants consent.
private struct HomePrivacySharingSheet: View {
    let close: FloatingSheetClose
    let onChoice: (Bool, Bool) -> Void
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var usage = true
    @State private var crash = true
    @State private var committed = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 20) {
                        Image(systemName: "chart.bar.fill")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 88, height: 88)
                            .background(palette.surfaceElevated, in: Circle())
                            .overlay { Circle().strokeBorder(palette.textPrimary.opacity(0.08), lineWidth: 1) }
                            .accessibilityHidden(true)
                        Text("Help improve Hadithly").appFont(.largeTitle, weight: .bold)
                            .foregroundStyle(palette.textPrimary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text(
                            "Optional feature counts and crash details help us fix problems. Reading text, notes and account details are never included."
                        )
                        .appFont(.subheadline).foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                    }
                    VStack(spacing: 0) {
                        category(
                            "Usage statistics", detail: "Anonymous feature counts", symbol: "chart.bar.xaxis",
                            selection: $usage, id: "privacySharing.usage")
                        Divider().overlay(palette.divider).padding(.leading, 52)
                        category(
                            "Crash reports", detail: "Technical error details", symbol: "checkmark.shield",
                            selection: $crash, id: "privacySharing.crash")
                    }
                    .background(palette.surface, in: Theme.Shape.panel)
                }
                .padding(.horizontal, 20)
                .padding(.top, 32)
                .padding(.bottom, 20)
                .floatingSheetHeightContribution()
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 20) {
                Text("Change this any time in Settings.")
                    .appFont(.footnote).foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
                let layout =
                    typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    choiceButton("Share", primary: true, id: "privacySharing.share") { commit(usage, crash) }
                    choiceButton("Don’t share", primary: false, id: "privacySharing.decline") { commit(false, false) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .disabled(committed)
            .floatingSheetHeightContribution()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("privacySharing.sheet")
        .accessibilityAction(.escape) { close() }
    }

    private func category(
        _ title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String,
        selection: Binding<Bool>, id: String
    ) -> some View {
        Toggle(isOn: selection) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).appFont(.body, weight: .medium)
                        .foregroundStyle(palette.textPrimary)
                    Text(detail).appFont(.caption).foregroundStyle(palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(SettingsToggleStyle())
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(detail))
        .accessibilityIdentifier(id)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(minHeight: 76)
    }

    private func choiceButton(_ title: LocalizedStringKey, primary: Bool, id: String, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            Text(title).appFont(.headline, weight: .bold)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(primary ? palette.onInteractive : palette.textPrimary)
                .background(primary ? palette.interactive : palette.surfaceElevated, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func commit(_ usage: Bool, _ crash: Bool) {
        guard !committed else { return }
        committed = true
        onChoice(usage, crash)
        close()
    }
}

#if DEBUG
/// Visual QA renders the genuine prompt over Home, but the callback never
/// touches the analytics or crash-reporting services or stored consent.
struct HomePrivacySharingFixture: View {
    let readerEntry: ReaderEntryPresentation
    @State private var presented = true
    var body: some View {
        TodayView(readerEntry: readerEntry, previewState: "reading-ready")
            .floatingSheet(isPresented: $presented, fraction: 0.72, fitContent: true) { close in
                HomePrivacySharingSheet(close: close) { _, _ in }
            }
    }
}
#endif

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

    static func snapshot(
        for destination: Destination?, locale: String,
        summaries: [String: LibraryModel.ProgressSummary],
        renderedExcerpt: ContinueWidgetExcerptBinding? = nil,
        readingLanguage: String? = nil, showsArabic: Bool = true, showsTranslation: Bool = true
    ) -> WidgetContinueSnapshot? {
        func excerpt(for target: ContinueWidgetExcerptBinding.Target, updatedAt: Double) -> WidgetContinueExcerpt? {
            guard let renderedExcerpt, renderedExcerpt.target == target, renderedExcerpt.updatedAt == updatedAt,
                renderedExcerpt.excerpt.visible(at: .now),
                renderedExcerpt.excerpt.language == "ar"
                    ? showsArabic : showsTranslation && renderedExcerpt.excerpt.language == readingLanguage
            else { return nil }
            return renderedExcerpt.excerpt
        }
        switch destination {
        case .guest(let position):
            return WidgetContinueSnapshot(
                reference: LibraryEditionGroup.collectionDisplayReference(
                    for: position.collection, original: position.collectionName, reference: position.reference),
                progressFraction: nil, progressOrdinal: nil, progressTotal: nil,
                locale: locale, updatedAt: Date(timeIntervalSince1970: position.updatedAt / 1_000),
                excerpt: excerpt(
                    for: .guest(
                        collection: position.collection, canonicalID: position.canonicalID,
                        manifestDigest: position.arabic.manifestDigest), updatedAt: position.updatedAt))
        case .library(let entry, let hadith):
            // Printed numbers are not edition ordinals. Only the exact legacy
            // anchor scheme with a verified count can furnish a progress meter.
            let anchor = entry.position?.anchor
            let progress: ContinueReadingProgress? =
                hadith.collectionSlug == entry.collectionSlug
                    && anchor?.collectionSlug == entry.collectionSlug
                    && anchor?.provider == "sunnah_now"
                ? ContinueReadingProgress(
                    ordinal: anchor?.providerHadithId, total: summaries[entry.collectionSlug]?.totalHadiths)
                : nil
            return WidgetContinueSnapshot(
                reference: LibraryEditionGroup.collectionDisplayReference(
                    for: hadith.collectionSlug, original: hadith.collectionName, reference: hadith.referenceDisplay),
                progressFraction: progress?.fraction, progressOrdinal: progress?.ordinal,
                progressTotal: progress?.total, locale: locale, updatedAt: entry.updatedAt,
                excerpt: entry.position.flatMap {
                    excerpt(for: .library($0.anchor, contentVersion: $0.contentVersion), updatedAt: $0.updatedAt)
                })
        case .unavailable(let target):
            return WidgetContinueSnapshot(
                reference: "", progressFraction: nil, progressOrdinal: nil, progressTotal: nil, locale: locale,
                updatedAt: Date(timeIntervalSince1970: target.position.updatedAt / 1_000), isUnavailable: true)
        case nil:
            return nil
        }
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

enum ProfileReadingRequestGate {
    /// Capture the scope before dismissal begins. A fresh session for the same
    /// person is still a different scope, just as an account/guest switch is.
    static func permits(captured: ReadingActivityScope?, current: ReadingActivityScope) -> Bool {
        captured == nil || captured == current
    }
}

enum ProfileEntrySource: Hashable {
    case avatar
}

struct MainTabsView: View {
    private enum TodayDestination: Hashable {
        case settings
    }

    @Binding var showSignIn: Bool

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.homeHandoffVisible) private var homeHandoffVisible
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @AppStorage("notifications.onboardingPromptPending") private var notificationPromptPending = false
    @AppStorage(PrivacySharingChoices.offeredKey) private var sharingPromptOffered = false
    @State private var notificationPromptInFlight = false
    @State private var sharingPromptVisible = false
    @State private var keyboardVisible = false
    @AppStorage(AppInterfacePreferences.showTabLabelsKey) private var showTabLabels = false

    @Namespace private var readerEntryNamespace
    @State private var readerTarget: ReaderOpenTarget?
    @State private var topicRouteEpoch = UUID()
    @State private var selection = Self.initialSelection
    @State private var tabScenery = TabSceneryTransition(selection: Self.initialSelection)
    @State private var continueRequestPending = false
    @State private var continueRequestScope: ReadingActivityScope?
    @State private var dailyShortcutRequest: UUID?
    @State private var activityWidgetRequest: ReadingWidgetDestination?
    @State private var deferredActivityScope: ReadingActivityScope?
    @Environment(Clerk.self) private var shortcutClerk: Clerk?
    private var shortcutScope: ReadingActivityScope? { currentReadingActivityScope(shortcutClerk) }
    private let shortcutInbox = ReadingShortcutInbox.shared
    @State private var showUnavailableContinue = false
    @State private var todayAppeared = false
    @State private var todayPath = Self.initialTodayPath
    @State private var showingProfile = false
    @State private var profilePresentationActive = false
    @State private var homePlusEntry: ReadingActivityScope?
    @State private var deferredShortcutScope: ReadingActivityScope?
    @State private var deferredContinueScope: ReadingActivityScope?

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

    private var homePlusScope: ReadingActivityScope? {
        HomePlusMotionPolicy.isVisible(
            scope: shortcutScope, confirmedPlus: environment.purchases.hasProEntitlement,
            privatePreview: AppMode.isPrivatePreview) ? shortcutScope : nil
    }

    private var homePlusVisible: Bool {
        selection == 0 && todayAppeared && todayPath.isEmpty && homeHandoffVisible == nil
            && scenePhase == .active && !profilePresentationActive && !showSignIn
            && readerTarget == nil && !readerRoutePending
    }

    @ViewBuilder private var todayTab: some View {
        #if DEBUG
        if isWadiDashboardPreview {
            TodayView(
                readerEntry: readerEntry, openSettings: openSettings, previewState: "wadi",
                homePlusScope: homePlusScope ?? .guest, homePlusVisible: homePlusVisible, openPlus: openHomePlus)
        } else {
            TodayView(
                readerEntry: readerEntry, openSettings: openSettings,
                homePlusScope: homePlusScope, homePlusVisible: homePlusVisible, openPlus: openHomePlus)
        }
        #else
        TodayView(
            readerEntry: readerEntry, openSettings: openSettings,
            homePlusScope: homePlusScope, homePlusVisible: homePlusVisible, openPlus: openHomePlus)
        #endif
    }

    private func openHomePlus(_ requested: ReadingActivityScope) -> Bool {
        #if FAWAZ_PREVIEW
        return false
        #else
        // This is the second fence, after the ripple. An account or route can
        // change during those 300ms; do not deliver the action to another owner.
        guard
            HomePlusMotionPolicy.permits(
                requested: requested, current: currentReadingActivityScope(shortcutClerk),
                confirmedPlus: environment.purchases.hasProEntitlement,
                homeVisible: homePlusVisible), !AppMode.isPrivatePreview
        else { return false }
        topicRouteEpoch = UUID()
        homePlusEntry = requested
        profilePresentationActive = true
        if requested == .guest { showSignIn = true }
        showingProfile = true
        return true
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
            || continueRequestPending || shortcutInbox.pending != nil || environment.links.pendingActivityWidget != nil
    }

    private func openLibraryTopic(_ target: ReaderOpenTarget, issued: UUID) {
        guard target.installedTopicLanding != nil,
            LibraryPublisherTopicRouteGate.permits(
                issued: issued, current: topicRouteEpoch, library: selection == 1,
                active: scenePhase == .active,
                settings: profilePresentationActive || (selection == 0 && !todayPath.isEmpty),
                signIn: showSignIn, readerOpen: readerTarget != nil, routePending: readerRoutePending)
        else { return }
        openReader(target)
    }

    private var notificationPromptReady: Bool {
        let todayVisible =
            homeHandoffVisible == nil && scenePhase == .active && todayAppeared && selection == 0 && !showSignIn
            && !profilePresentationActive && readerTarget == nil
        return OnboardingNotificationPrompt.shouldRequest(
            pending: notificationPromptPending,
            todayVisible: todayVisible,
            routePending: readerRoutePending
        )
    }

    private var sharingPromptReady: Bool {
        let choices = PrivacySharingChoices(
            usage: environment.analytics.recordedChoice,
            crash: CrashReporting.shared.recordedChoice, offered: sharingPromptOffered)
        return choices.shouldOffer && !AppMode.isPrivatePreview && !AutomationContext.isActive
            && homePlusVisible && !showingProfile && !showUnavailableContinue
            && !sharingPromptVisible && !keyboardVisible && !notificationPromptReady && !notificationPromptInFlight
    }

    /// A Home subview can present a sheet independently of the tab's route.
    /// Don't put another cover over it; wait until the actual window is clear.
    private var homeWindowCanPresent: Bool {
        guard
            let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
            let root = scene.windows.first(where: \.isKeyWindow)?.rootViewController
        else { return false }
        func hasPresentation(_ controller: UIViewController) -> Bool {
            if controller.presentedViewController != nil { return true }
            if let navigation = controller as? UINavigationController, let visible = navigation.visibleViewController {
                return hasPresentation(visible)
            }
            if let tabs = controller as? UITabBarController, let selected = tabs.selectedViewController {
                return hasPresentation(selected)
            }
            return controller.children.contains { $0.viewIfLoaded?.window != nil && hasPresentation($0) }
        }
        return !hasPresentation(root)
    }

    private func openSettings() {
        guard todayPath.isEmpty, !profilePresentationActive else { return }
        AppHaptics.impact(.soft)
        topicRouteEpoch = UUID()
        #if FAWAZ_PREVIEW
        todayPath.append(TodayDestination.settings)
        #else
        homePlusEntry = nil
        profilePresentationActive = true
        showingProfile = true
        #endif
    }

    private var todayStack: some View {
        NavigationStack(path: $todayPath) {
            todayTab
                .environment(\.dailyShortcutRequest, $dailyShortcutRequest)
                .environment(\.activityWidgetRequest, $activityWidgetRequest)
                .navigationDestination(for: TodayDestination.self) { destination in
                    switch destination {
                    case .settings: settingsDestination
                    }
                }
                .onAppear { todayAppeared = true }
                .onDisappear { todayAppeared = false }
                .background {
                    if let homeHandoffVisible {
                        HomeTabBarHandoff(visible: homeHandoffVisible, reduced: reducedMotion)
                            .frame(width: 0, height: 0)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
        }
    }

    private var libraryShelfVisible: Bool {
        selection == 1 && scenePhase == .active && readerTarget == nil && !showSignIn && !profilePresentationActive
    }

    private var libraryStack: some View {
        NavigationStack {
            #if DEBUG
            if isWadiDashboardPreview {
                LibraryView(readerEntry: readerEntry, shelfVisible: libraryShelfVisible, previewLoading: false)
            } else {
                LibraryView(readerEntry: readerEntry, shelfVisible: libraryShelfVisible)
            }
            #else
            LibraryView(readerEntry: readerEntry, shelfVisible: libraryShelfVisible)
            #endif
        }
    }

    private var savedStack: some View {
        NavigationStack {
            #if DEBUG
            if isWadiDashboardPreview && ProcessInfo.processInfo.environment["FINISH_SCREEN"] != "wadi-saved-populated"
            {
                SavedView(readerEntry: readerEntry, previewState: .ready, openLibrary: { selectTab(1) })
            } else {
                SavedView(readerEntry: readerEntry, openLibrary: { selectTab(1) })
            }
            #else
            SavedView(readerEntry: readerEntry, openLibrary: { selectTab(1) })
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

    #if !FAWAZ_PREVIEW
    @ViewBuilder private var profileDestination: some View {
        let profile = ProfileHubView(showSignIn: $showSignIn)
        if #available(iOS 18, *), !reducedMotion {
            profile.navigationTransition(.zoom(sourceID: ProfileEntrySource.avatar, in: readerEntryNamespace))
        } else {
            profile
        }
    }
    #endif

    private func selectTab(_ value: Int) {
        tabScenery.select(value)
        selection = value
    }

    private var tabSelection: Binding<Int> {
        Binding(
            get: { selection },
            set: { value in
                guard value != selection else { return }
                AppHaptics.selection()
                selectTab(value)
            })
    }

    @available(iOS 18.0, *)
    private var adaptableTabs: some View {
        TabView(selection: tabSelection) {
            Tab("Home", systemImage: "house", value: 0) { todayStack }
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
            TabView(selection: tabSelection) {
                todayStack.tabItem { Label("Home", systemImage: "house") }.tag(0)
                libraryStack.tabItem { Label("Library", systemImage: "books.vertical") }.tag(1)
                savedStack.tabItem { Label("Saved", systemImage: "bookmark") }.tag(2)
            }
        }
    }

    var body: some View {
        tabs
            .environment(\.compactMainTabBar, true)
            .environment(\.showMainTabLabels, showTabLabels)
            .environment(\.tabSceneryTransition, tabScenery)
            .tint(palette.interactive)
            .onChange(of: selection) { _, value in
                tabScenery.select(value)
                topicRouteEpoch = UUID()
            }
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
        .fullScreenCover(
            isPresented: $showingProfile,
            onDismiss: {
                profilePresentationActive = false
                homePlusEntry = nil
                showSignIn = false
                consumePendingLink()
                consumeContinueWidget()
                resolveContinueWidgetRequest()
                consumeReadingShortcut()
                consumeActivityWidget()
            }
        ) {
            Group {
                switch homePlusEntry {
                case .guest?:
                    SignInView(
                        onAuthenticated: {
                            await environment.completeSignIn()
                            guard showingProfile, homePlusEntry == .guest else { return }
                            showSignIn = false
                            if let current = currentReadingActivityScope(shortcutClerk),
                                case .localAccount = current
                            {
                                homePlusEntry = current
                            } else {
                                showingProfile = false
                            }
                        }, onDismiss: { showingProfile = false })
                case .localAccount(let owner)?:
                    HomePlusEntryDestination(owner: owner)
                case nil:
                    profileDestination
                }
            }
            .modifier(BetaFeedbackHost())
        }
        .transaction(value: showingProfile) { transaction in
            guard homePlusEntry == nil else { return }
            if reducedMotion {
                transaction.disablesAnimations = true
            } else if #unavailable(iOS 18) {
                transaction.disablesAnimations = true
            }
        }
        .task {
            environment.library.refresh()
            writeContinueWidget()
            consumePendingLink()
            consumeContinueWidget()
            consumeReadingShortcut()
            consumeActivityWidget()
        }
        .onChange(of: shortcutInbox.pending) { _, _ in consumeReadingShortcut() }
        .onChange(of: shortcutScope) { _, _ in
            writeContinueWidget()
            resolveContinueWidgetRequest()
            consumeContinueWidget()
            consumeReadingShortcut()
            consumeActivityWidget()
        }
        .onChange(of: scenePhase) { _, _ in
            consumeReadingShortcut()
            consumeActivityWidget()
        }
        .onChange(of: environment.links.pendingActivityWidget) { _, _ in consumeActivityWidget() }
        .onChange(of: environment.links.pendingPlusWidget, initial: true) { _, _ in consumePremiumWidget() }
        .onChange(of: homePlusVisible) { _, _ in consumePremiumWidget() }

        .onChange(of: showSignIn) { _, _ in
            consumeReadingShortcut()
            consumeActivityWidget()
        }
        .task(id: notificationPromptReady) {
            guard notificationPromptReady else { return }
            await Task.yield()
            guard notificationPromptReady else { return }
            notificationPromptInFlight = true
            notificationPromptPending = false
            let subject = currentLibrarySession()?.subject
            Task {
                defer { notificationPromptInFlight = false }
                if await environment.push.requestAuthorizationAndRegister() {
                    await environment.acceptOnboardingNotificationGrant(subject: subject)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
            keyboardVisible = false
        }
        .task(id: sharingPromptReady) {
            guard sharingPromptReady else { return }
            while !Task.isCancelled && sharingPromptReady {
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                guard !Task.isCancelled, sharingPromptReady else { return }
                if homeWindowCanPresent {
                    sharingPromptVisible = true
                    return
                }
            }
        }
        .floatingSheet(isPresented: $sharingPromptVisible, fraction: 0.72, fitContent: true) { close in
            HomePrivacySharingSheet(close: close) { usage, crash in
                environment.analytics.setUserChoice(usage)
                CrashReporting.shared.setConsent(crash)
            }
            .onAppear { sharingPromptOffered = true }
        }
        .onChange(of: homeHandoffVisible) { _, value in
            if value == nil {
                consumePendingLink()
                consumeContinueWidget()
                resolveContinueWidgetRequest()
                consumeReadingShortcut()
                consumeActivityWidget()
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
        .task(id: environment.offline.guestLayeredPositions.map(\.collection)) {
            let store = environment.offline
            guard store.permitsLocalLayeredDiscovery, currentLibrarySession() == nil else { return }
            for receipt in store.guestLayeredPositions {
                guard !Task.isCancelled, currentLibrarySession() == nil else { return }
                await store.updateLayeredInstallStatus(receipt.collection)
            }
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
        .onChange(of: environment.library.positionsComplete) { _, _ in resolveContinueWidgetRequest() }
        .onChange(of: environment.library.positionsLoadState) { _, _ in resolveContinueWidgetRequest() }
        .onChange(of: environment.library.continueWidgetExcerpt) { _, _ in writeContinueWidget() }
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
            selectTab(2)
        }
            #endif
    }

    private func consumePendingLink() {
        guard homeHandoffVisible == nil else { return }
        if profilePresentationActive {
            if environment.links.pendingLink != nil { showingProfile = false }
            return
        }
        guard let link = environment.links.consumePending() else { return }
        openReader(.link(link))
    }

    private func consumePremiumWidget() {
        guard environment.links.pendingPlusWidget != nil, !AppMode.isPrivatePreview,
            homeHandoffVisible == nil, !showSignIn, scenePhase == .active,
            !profilePresentationActive, readerTarget == nil, !readerRoutePending,
            let scope = shortcutScope
        else { return }
        if selection != 0 {
            selectTab(0)
            return
        }
        guard homePlusVisible else { return }
        // Already-verified Plus users may have tapped a stale locked snapshot.
        // Refresh their actual access rather than present an unnecessary offer.
        if environment.purchases.hasProEntitlement {
            environment.links.consumePlusWidget()
            environment.updateReadingWidget(scope: scope)
        } else if openHomePlus(scope) {
            environment.links.consumePlusWidget()
        }
    }

    private func consumeActivityWidget() {
        guard homeHandoffVisible == nil, !showSignIn, scenePhase == .active,
            let scope = shortcutScope, environment.links.pendingActivityWidget != nil
        else { return }
        if profilePresentationActive {
            if deferredActivityScope == nil { deferredActivityScope = scope }
            showingProfile = false
            return
        }
        let captured = deferredActivityScope
        deferredActivityScope = nil
        guard let destination = environment.links.consumeActivityWidget(),
            ProfileReadingRequestGate.permits(captured: captured, current: scope)
        else { return }
        topicRouteEpoch = UUID()
        readerTarget = nil
        todayPath = NavigationPath()
        selectTab(0)
        activityWidgetRequest = destination
    }

    private func consumeReadingShortcut() {
        guard homeHandoffVisible == nil, !showSignIn, scenePhase == .active,
            let scope = shortcutScope, shortcutInbox.pending != nil
        else { return }
        // Do not consume a foreground intent while a cover is still mounted.
        // Its onDismiss will revalidate the current account before resolving.
        if profilePresentationActive {
            if deferredShortcutScope == nil { deferredShortcutScope = scope }
            showingProfile = false
            return
        }
        let captured = deferredShortcutScope
        deferredShortcutScope = nil
        guard let shortcut = shortcutInbox.take(active: scenePhase == .active, verified: shortcutScope != nil),
            ProfileReadingRequestGate.permits(captured: captured, current: scope)
        else { return }
        topicRouteEpoch = UUID()
        readerTarget = nil
        todayPath = NavigationPath()
        selectTab(shortcut.tab)
        continueRequestPending = false
        continueRequestScope = nil
        dailyShortcutRequest = nil
        activityWidgetRequest = nil
        switch shortcut {
        case .daily:
            dailyShortcutRequest = UUID()
        case .resume:
            // Same route as Continue Reading widget; refresh clears old account state before resolution.
            environment.links.requestContinue()
            consumeContinueWidget()
        case .library, .saved:
            break
        case .goal:
            activityWidgetRequest = .goal
        }
    }

    private func consumeContinueWidget() {
        guard homeHandoffVisible == nil else { return }
        if profilePresentationActive {
            if environment.links.pendingContinueRequest != nil {
                if deferredContinueScope == nil { deferredContinueScope = shortcutScope }
                showingProfile = false
            }
            return
        }
        guard let scope = shortcutScope, environment.links.consumeContinueRequest() else { return }
        let captured = deferredContinueScope
        deferredContinueScope = nil
        guard ProfileReadingRequestGate.permits(captured: captured, current: scope) else { return }
        topicRouteEpoch = UUID()
        continueRequestPending = true
        continueRequestScope = scope
        environment.library.refresh()
        resolveContinueWidgetRequest()
    }

    private func resolveContinueWidgetRequest() {
        guard homeHandoffVisible == nil, !profilePresentationActive, continueRequestPending else { return }
        if continueRequestScope != shortcutScope {
            continueRequestPending = false
            continueRequestScope = nil
            return
        }
        guard let destination = continueDestination else {
            // Keep pending while the exact scoped progress is loading; a completed empty
            // snapshot intentionally lands on Home rather than inventing a position.
            if environment.library.positionsComplete || environment.library.positionsLoadState == .failed {
                continueRequestPending = false
                continueRequestScope = nil
                showUnavailableContinue = environment.library.positionsLoadState == .failed
            }
            return
        }
        continueRequestPending = false
        continueRequestScope = nil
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
        let library = environment.library
        guard let scope = shortcutScope, environment.permitsReadingActivity(scope),
            library.isActionCurrent(library.actionScope)
        else {
            WidgetSnapshotStore.saveContinue(nil)
            return
        }
        let destination = ContinueWidgetRoute.destination(
            from: library.progress, guest: scope == .guest ? guestContinue : nil,
            unavailable: library.unavailableTargets)
        let summaries =
            environment.widgetProgress.progressScope == library.actionScope
            ? environment.widgetProgress.progressSummaries : [:]
        WidgetSnapshotStore.saveContinue(
            ContinueWidgetRoute.snapshot(
                for: destination, locale: environment.preferences.preferences.uiLocale,
                summaries: summaries, renderedExcerpt: library.continueWidgetExcerpt,
                readingLanguage: environment.preferences.preferences.translationLocale,
                showsArabic: environment.preferences.preferences.arabicVisible,
                showsTranslation: environment.preferences.preferences.translationVisible))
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

/// The glass system tab bar must keep its safe-area geometry while the
/// preceding Home content appears. A zero-layout UIKit host controls only the
/// public UITabBar's opacity and translation; it never hides/replaces it.
private struct HomeTabBarHandoff: UIViewControllerRepresentable {
    let visible: Bool
    let reduced: Bool

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.configure(visible: visible, reduced: reduced)
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.configure(visible: visible, reduced: reduced)
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.restore()
    }

    final class Controller: UIViewController {
        private var desiredVisible = false
        private var reduced = false
        private var appliedVisible: Bool?
        private weak var managedBar: UITabBar?
        private var originalAlpha: CGFloat = 1
        private var originalTransform = CGAffineTransform.identity
        private var animator: UIViewPropertyAnimator?

        override func loadView() {
            let host = UIView()
            host.backgroundColor = .clear
            host.isUserInteractionEnabled = false
            host.accessibilityElementsHidden = true
            view = host
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent != nil { apply() }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            apply()
        }

        func configure(visible: Bool, reduced: Bool) {
            desiredVisible = visible
            self.reduced = reduced
            apply()
        }

        private func apply() {
            guard let bar = tabBarController?.tabBar, !bar.isHidden else { return }
            if managedBar !== bar {
                restore()
                managedBar = bar
                originalAlpha = bar.alpha
                originalTransform = bar.transform
                // If UIKit attaches after the first SwiftUI update, still start
                // from the hidden geometry rather than jump directly to visible.
                UIView.performWithoutAnimation {
                    bar.alpha = 0
                    if !reduced { bar.transform = originalTransform.translatedBy(x: 0, y: 12) }
                }
            }
            guard appliedVisible != desiredVisible else { return }
            appliedVisible = desiredVisible
            animator?.stopAnimation(true)
            animator = nil
            if !desiredVisible {
                UIView.performWithoutAnimation {
                    bar.alpha = 0
                    if !reduced {
                        bar.transform = originalTransform.translatedBy(x: 0, y: 12)
                    }
                }
            } else {
                // Last Home group, with the same interval as its SwiftUI peers.
                let alpha = originalAlpha
                let transform = originalTransform
                let animator = UIViewPropertyAnimator(
                    duration: reduced ? 0.18 : OnboardingRouteTiming.entryDuration,
                    curve: .easeOut
                ) {
                    bar.alpha = alpha
                    bar.transform = transform
                }
                self.animator = animator
                animator.startAnimation(
                    afterDelay: reduced ? 0 : Double(HomeHandoffBeat.groups - 1) * OnboardingRouteTiming.entryStagger)
            }
        }

        func restore() {
            animator?.stopAnimation(true)
            animator = nil
            if let bar = managedBar {
                UIView.performWithoutAnimation {
                    bar.alpha = originalAlpha
                    bar.transform = originalTransform
                }
            }
            managedBar = nil
            appliedVisible = nil
        }
    }
}

struct DashboardBackdrop: View {
    @Environment(\.readerPalette) private var palette

    var body: some View {
        palette.background.ignoresSafeArea()
    }
}

enum ScenicTab: Int {
    case home, library, saved
}

struct TabSceneryPose: Equatable {
    var fraction: CGFloat
    var visibility: Double
    var offset: CGFloat
    var opacity: Double

    static func settled(_ tab: ScenicTab, offset: CGFloat = 0) -> Self {
        switch tab {
        case .home, .library: .init(fraction: 0.56, visibility: 0.64, offset: offset, opacity: 1)
        case .saved: .init(fraction: 0.56, visibility: 0.64, offset: 0, opacity: 0)
        }
    }
}

/// Retains each tab's own scroll pose but never interpolates between tabs.
/// Changing tabs should not move or resize a landscape.
@MainActor
@Observable
final class TabSceneryTransition {
    private(set) var selected: ScenicTab
    private var offsets: [ScenicTab: CGFloat] = [:]

    init(selection: Int) { selected = ScenicTab(rawValue: selection) ?? .home }

    func pose(for tab: ScenicTab) -> TabSceneryPose {
        .settled(tab, offset: offsets[tab] ?? 0)
    }

    func select(_ selection: Int) {
        guard let tab = ScenicTab(rawValue: selection), selected != tab else { return }
        selected = tab
    }

    func recordOffset(_ offset: CGFloat, tab: ScenicTab) {
        guard tab != .saved, offsets[tab] != offset else { return }
        offsets[tab] = offset
    }
}

private struct TabSceneryTransitionKey: EnvironmentKey {
    static let defaultValue: TabSceneryTransition? = nil
}

extension EnvironmentValues {
    var tabSceneryTransition: TabSceneryTransition? {
        get { self[TabSceneryTransitionKey.self] }
        set { self[TabSceneryTransitionKey.self] = newValue }
    }
}

extension View {
    func scenicHeader(_ tab: ScenicTab = .home) -> some View {
        modifier(ScenicHeader(tab: tab))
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

/// Single landscape mask shared by Home and its first-entry alignment.
func homeSceneryMaskStops(visibility: Double = 0.64, progress: Double = 1) -> [Gradient.Stop] {
    func shade(_ target: Double) -> Color {
        .black.opacity(1 - progress + progress * target)
    }
    return [
        .init(color: shade(visibility), location: 0),
        .init(color: shade(visibility), location: 0.44),
        .init(color: shade(visibility * 0.82), location: 0.64),
        .init(color: shade(visibility * 0.33), location: 0.83),
        .init(color: shade(0), location: 0.99),
        .init(color: shade(0), location: 1),
    ]
}

private struct ScenicHeader: ViewModifier {
    let tab: ScenicTab
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var offset: CGFloat = 0
    @Environment(\.homeHandoffSceneryFrame) private var handoffSceneryFrame
    @Environment(\.tabSceneryTransition) private var transition

    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency || AppMode.isPrivatePreview {
            content.background { DashboardBackdrop() }
        } else if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    min(640, max(-280, geometry.contentOffset.y + geometry.contentInsets.top)).rounded()
                } action: { _, value in
                    offset = value
                    transition?.recordOffset(value, tab: tab)
                }
                .background { landscape }
        } else {
            content.background { landscape }
        }
    }

    private var landscape: some View {
        GeometryReader { frame in
            landscapeImage(
                frame: frame, pose: transition?.pose(for: tab) ?? .settled(tab, offset: offset),
                tracksHomeHandoff: tab == .home && (transition == nil || transition?.selected == .home))
        }
        .background(palette.background)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func landscapeImage(frame: GeometryProxy, pose: TabSceneryPose, tracksHomeHandoff: Bool) -> some View {
        if pose.opacity > 0 || tab != .saved {
            let height = min(640, frame.size.height * pose.fraction)
            let staticScenery = reduceMotion || voiceOver || typeSize.isAccessibilitySize
            let scroll = ScenicScroll(offset: pose.offset, height: height, reduceMotion: staticScenery)
            WadiRumBackdrop(unshaded: true)
                .overlay {
                    if !staticScenery && scroll.opacity > 0 {
                        ScenicAir()
                            .offset(y: scroll.translation * 0.22)
                            .clipped()
                    }
                }
                .frame(width: frame.size.width, height: height)
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .global)
                } action: { bounds in
                    if tracksHomeHandoff, bounds.width > 0, bounds.height > 0,
                        let handoffSceneryFrame, handoffSceneryFrame.wrappedValue != bounds
                    {
                        handoffSceneryFrame.wrappedValue = bounds
                    }
                }
                .compositingGroup()
                .mask {
                    LinearGradient(
                        stops: homeSceneryMaskStops(visibility: pose.visibility),
                        startPoint: .top, endPoint: .bottom)
                }
                .scaleEffect(scroll.scale, anchor: .top)
                .offset(y: scroll.translation)
                .opacity(scroll.opacity * pose.opacity)
        }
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
