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
    @State private var selection = AppMode.isPrivatePreview ? 1 : 0
    @State private var continueRequestPending = false
    @State private var todayAppeared = false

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

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack {
                TodayView(readerEntry: readerEntry)
                    .onAppear { todayAppeared = true }
                    .onDisappear { todayAppeared = false }
            }
            .tabItem { Label("Today", systemImage: "sun.max") }
            .tag(0)

            NavigationStack {
                LibraryView(readerEntry: readerEntry)
            }
            .tabItem { Label("Library", systemImage: "books.vertical") }
            .tag(1)

            NavigationStack {
                SavedView(readerEntry: readerEntry)
            }
            .tabItem { Label("Saved", systemImage: "bookmark") }
            .tag(2)

            NavigationStack {
                #if FAWAZ_PREVIEW
                FawazPreviewSettingsView()
                #else
                SettingsView(showSignIn: $showSignIn)
                    .navigationDestination(isPresented: $showSignIn) {
                        SignInView(onAuthenticated: {
                            await environment.completeSignIn()
                            showSignIn = false
                        }, onDismiss: { showSignIn = false }, embeddedInNavigation: true)
                    }
                #endif
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
            .tag(3)
        }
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

#Preview {
    MainTabsView(showSignIn: .constant(false))
        .preferredColorScheme(.dark)
}
