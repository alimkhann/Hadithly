import SwiftUI
import ClerkKit

/// Top-level routing for onboarding and the main tabs.
/// Guest mode is a first-class state — reading works without an account.
/// This view owns the sign-in sheet and the post-sign-in sync so every
/// auth method (Apple, Google, email) converges on the same completion path.
struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk: Clerk?
    @AppStorage("onboarding.completed") private var onboardingCompleted = false

    @State private var showSignIn = false
    @State private var hasSyncedLaunchSession = false
    @State private var guestActivity = ReadingActivity()

    private var readingActivityAllowed: Bool {
        guard let clerk, clerk.isLoaded, !AppMode.isPrivatePreview else { return false }
        return onboardingCompleted && !showSignIn && clerk.session == nil && clerk.user == nil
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
        Group {
            if onboardingCompleted {
                MainTabsView(showSignIn: $showSignIn)
            } else {
                OnboardingFlowView {
                    guard !onboardingCompleted else { return }
                    onboardingCompleted = true
                }
            }
        }
        .environment(readingActivityAllowed && guestActivity.isBound ? guestActivity : nil)
        .onChange(of: readingActivityAllowed, initial: true) { _, allowed in
            if allowed {
                guestActivity.bind(account: nil)
            } else if guestActivity.isBound {
                guestActivity.unbind()
            }
        }
        .task {
            await observeAuthEvents()
        }
        .onOpenURL { url in
            environment.links.handle(url)
        }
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
