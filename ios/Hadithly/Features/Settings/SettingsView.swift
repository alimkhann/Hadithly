import ClerkKit
import Observation
import PhotosUI
import StoreKit
import SwiftUI
import UIKit

/// S1 Settings root, native style: grouped list sections with short headers,
/// value-trailing rows, and monochrome symbols. Hierarchy comes from
/// luminance and section breaks, not accent color. Reading controls live in
/// their destinations and reuse the F2 preference contracts; the admin queue
/// no longer ships in the consumer app (E4 owns the secured exception tool).
struct SettingsView: View {
    @Environment(\.locale) private var locale
    @Binding var showSignIn: Bool
    var embeddedInProfile = false
    var embeddedPlan: SettingsPlan? = nil

    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk
    @Environment(UserLibraryModel.self) private var library
    @Environment(\.readerPalette) private var palette

    @Environment(ReadingActivity.self) private var guestActivity: ReadingActivity?
    @State private var showingReadingActivity = false
    @State private var plan = SettingsPlan()
    @AppStorage(AppInterfacePreferences.showTabLabelsKey) private var showTabLabels = false
    @AppStorage(AppInterfacePreferences.hapticsKey) private var hapticsEnabled = true
    @State private var signOutOwner: LibrarySyncSession?
    @State private var signingOut = false
    @State private var signOutFailed = false
    @AppStorage("notifications.dailyEnabled") private var dailyNotificationEnabled = false
    @AppStorage(GoalReminderPreferences.storageKey) private var goalReminderData = Data()

    private var notificationSummary: String? {
        let goal = GoalReminderPreferences(data: goalReminderData)
        if goal.enabled { return goal.smart ? AppLocalization.string("Smart", locale: locale) : goal.time }
        return currentLibrarySession() == nil
            ? nil : AppLocalization.string(dailyNotificationEnabled ? "On" : "Off", locale: locale)
    }

    private var activityRevision: Int? {
        guard !showSignIn, let scope = currentReadingActivityScope(clerk),
            let activity = guestActivity, activity.isBound(to: scope)
        else { return nil }
        return activity.bindingRevision
    }
    private var supportsTrackingSheetFit: Bool {
        if #available(iOS 18, *) { return true }
        return false
    }
    private var canEditGuestActivity: Bool { activityRevision != nil }
    #if DEBUG
    @AppStorage(DebugPlan.key) private var debugPlan = DebugPlan.account
    #endif

    private func planName(for subscriptionTier: String?) -> String? {
        #if DEBUG
        if debugPlan != .account { return "Preview: \(debugPlan.title)" }
        #endif
        guard let subscriptionTier else { return nil }
        return AppLocalization.string(SettingsSubscription.displayName(tier: subscriptionTier), locale: locale)
    }

    var body: some View {
        let session = currentLibrarySession()
        let subscriptionTier = (embeddedInProfile ? embeddedPlan : plan)?.visible(in: session)?.subscriptionTier
        List {
            SettingsHeadingRow(title: "Settings")
            Group {
                if !embeddedInProfile, let session, let user = clerk.session?.user,
                    clerk.session?.status == .active, clerk.session?.id == session.id, user.id == session.subject
                {
                    Section {
                        ProfileIdentityHeader(account: user, owner: session, confirmedGuest: false, onSignIn: {})
                            .id(session.id)
                            .listRowBackground(Color.clear)
                    }
                } else if !embeddedInProfile {
                    Section {
                        Button {
                            showSignIn = true
                        } label: {
                            HStack(spacing: Theme.Spacing.md) {
                                Image(systemName: "person.crop.circle")
                                    .font(.system(size: 32, weight: .light))
                                    .foregroundStyle(palette.textSecondary)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                    Text("Sign in").appFont(.headline).foregroundStyle(palette.textPrimary)
                                    Text("Sync bookmarks and notes across devices.")
                                        .appFont(.subheadline)
                                        .foregroundStyle(palette.textPrimary.opacity(0.84))
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.forward")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.textSecondary)
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, Theme.Spacing.sm)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settings.signin")
                    }
                }

                Section {
                    SettingsLinkRow(
                        destination: .appLanguage,
                        value: languageName(for: environment.preferences.preferences.uiLocale))
                    SettingsLinkRow(
                        destination: .hadithTranslation,
                        value: languageName(for: environment.preferences.preferences.translationLocale))
                    SettingsLinkRow(destination: .readingAndType)
                    SettingsLinkRow(destination: .offlineStorage)
                    SettingsLinkRow(
                        destination: .notifications,
                        value: notificationSummary)
                    if canEditGuestActivity {
                        Button {
                            var transaction = Transaction(animation: nil)
                            transaction.disablesAnimations = true
                            withTransaction(transaction) { showingReadingActivity = true }
                        } label: {
                            Label {
                                Text("track", tableName: "ReadingActivity")
                            } icon: {
                                Image(systemName: "clock")
                            }
                            .foregroundStyle(palette.textPrimary).frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("settings.row.readingTracking")
                    }
                } header: {
                    sectionHeading("Reading")
                }

                Section {
                    if !embeddedInProfile {
                        SettingsLinkRow(
                            destination: .appearance,
                            value: environment.preferences.preferences.appScenery(systemDark: palette.isDark).sceneName)
                    }
                    Toggle(isOn: $hapticsEnabled) { Label("Haptic feedback", systemImage: "waveform.path") }
                        .accessibilityIdentifier("settings.appearance.haptics")
                    Toggle(isOn: $showTabLabels) {
                        Label("Show tab labels", systemImage: "rectangle.bottomthird.inset.filled")
                    }
                    .accessibilityIdentifier("settings.appearance.showTabLabels")
                    NavigationLink {
                        ProfileSystemAccessibilityView()
                    } label: {
                        Label("Accessibility", systemImage: "accessibility").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("settings.row.accessibility")
                    NavigationLink {
                        ReadingShortcutsSettingsView()
                    } label: {
                        Label("Siri & Shortcuts", systemImage: "square.on.square").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("settings.row.shortcuts")
                } header: {
                    sectionHeading("App")
                }

                if !AppMode.isPrivatePreview {
                    Section {
                        Toggle(
                            isOn: Binding(
                                get: { environment.savedSafety.confirmsRemoval },
                                set: { environment.savedSafety.confirmsRemoval = $0 }
                            )
                        ) {
                            Label("Confirm before removing", systemImage: "bookmark")
                        }
                        .accessibilityIdentifier("settings.confirmSavedRemoval")
                    } header: {
                        sectionHeading("Saved")
                    }
                }

                Section {
                    SettingsLinkRow(destination: .subscription, value: planName(for: subscriptionTier))
                    SettingsLinkRow(destination: .privacyAndData)
                    SettingsLinkRow(destination: .aboutAndLegal)
                    SettingsLinkRow(destination: .helpAndSupport)
                } header: {
                    sectionHeading("Account")
                }

                if let session {
                    Section {
                        Button(role: .destructive) {
                            if currentLibrarySession() == session {
                                var transaction = Transaction(animation: nil)
                                transaction.disablesAnimations = true
                                withTransaction(transaction) { signOutOwner = session }
                            }
                        } label: {
                            if signingOut {
                                ProgressView().frame(maxWidth: .infinity)
                            } else {
                                Label {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Sign out").foregroundStyle(palette.textPrimary)
                                        if clerk.session?.id == session.id,
                                            let user = clerk.session?.user, user.id == session.subject,
                                            let email = user.primaryEmailAddress?.emailAddress
                                        {
                                            Text(email).appFont(.caption).foregroundStyle(palette.textSecondary)
                                                .lineLimit(2).truncationMode(.middle)
                                        }
                                    }
                                } icon: {
                                    Image(systemName: "rectangle.portrait.and.arrow.right")
                                }
                                .frame(minHeight: 44)
                            }
                        }
                        .accessibilityIdentifier("settings.signout")
                        .disabled(signingOut)
                    }
                }
                #if DEBUG
                Section {
                    NavigationLink {
                        DebugSettingsView()
                    } label: {
                        Label("Debug", systemImage: "ladybug")
                            .foregroundStyle(palette.textPrimary)
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("settings.row.debug")
                }
                #endif

            }
            .scenicSettingsRows()

        }
        .onChange(of: activityRevision) { _, _ in
            showingReadingActivity = false
        }
        .floatingSheet(isPresented: $showingReadingActivity, fraction: 0.58, fitContent: supportsTrackingSheetFit) {
            close in
            if let guestActivity, let revision = activityRevision {
                ReadingActivitySheet(
                    activity: guestActivity,
                    canEdit: { activityRevision == revision },
                    onDismiss: { close() }, mode: .tracking, floatingClose: close
                )
                .onAppear { guestActivity.checkpoint() }
            }
        }
        // UIKit can retain the hidden list's RTL cell transform after a live switch.
        // Keep the navigation owner stable while replacing that native list.
        .id(LocaleFallback.isRTL(locale.identifier))
        .listStyle(.insetGrouped)
        .toggleStyle(SettingsToggleStyle())
        .scenicSettingsList()
        .navigationDestination(for: SettingsDestination.self) { destination in
            switch destination {
            case .appearance: AppearanceView()
            case .appLanguage: AppLanguageView()
            case .hadithTranslation: TranslationLanguageView()
            case .readingAndType: ReadingTypeView()
            case .offlineStorage: OfflineStorageView()
            case .notifications: NotificationsView(showSignIn: $showSignIn)
            case .subscription:
                #if DEBUG
                if debugPlan == .pro || debugPlan == .trial {
                    SubscriptionView(previewMembership: true)
                } else if debugPlan == .account {
                    SubscriptionView(initialPlan: embeddedPlan ?? plan)
                } else {
                    DebugSettingsView()
                }
                #else
                SubscriptionView(initialPlan: embeddedPlan ?? plan)
                #endif
            case .privacyAndData: PrivacyDataView(showSignIn: $showSignIn)
            case .helpAndSupport: HelpSupportView()
            case .aboutAndLegal: AboutLegalView()
            }
        }
        .settingsNavigationChrome()
        .toolbar(.visible, for: .navigationBar)
        .task { library.refresh() }
        .modifier(ObserveSettingsPlan(plan: $plan, session: embeddedInProfile ? nil : session))
        .onChange(of: session) { _, _ in
            signOutOwner = nil
            signOutFailed = false
        }
        .floatingSheet(
            isPresented: Binding(get: { signOutOwner != nil }, set: { if !$0 { signOutOwner = nil } }), fraction: 0.33,
            fitContent: true
        ) { close in
            SettingsConfirmationSheet(
                title: "Sign out", message: nil, symbol: "rectangle.portrait.and.arrow.right",
                actionTitle: "Sign out", destructive: false, confirmIdentifier: "settings.confirmSignOut", close: close
            ) {
                guard let captured = signOutOwner, captured == currentLibrarySession() else { return }
                signingOut = true
                close.finish {
                    Task {
                        defer { signingOut = false }
                        guard currentLibrarySession() == captured else { return }
                        do {
                            try await clerk.auth.signOut(sessionId: captured.id)
                            if clerk.session == nil { environment.handleSignOut() }
                        } catch {
                            if currentLibrarySession() == captured { signOutFailed = true }
                        }
                    }
                }
            }
        }
        .alert("Sign out", isPresented: $signOutFailed) {
            Button("OK") {}
        } message: {
            Text("Please try again.")
        }
    }

    private func sectionHeading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .foregroundStyle(palette.textSecondary)
            .appFont(.caption, weight: .medium)
            .textCase(nil)
    }

    private func languageName(for code: String) -> String? {
        SettingsLanguageDisplay.name(for: code)
    }
}

/// One native row: monochrome symbol, title, live trailing value, chevron.
private struct SettingsLinkRow: View {
    let destination: SettingsDestination
    var value: String? = nil
    @Environment(\.readerPalette) private var palette

    var body: some View {
        NavigationLink(value: destination) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: destination.systemImage)
                    .font(.body)
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(destination.title))
                    .appFont(.body)
                    .foregroundStyle(palette.textPrimary)
                    .layoutPriority(1)
                Spacer(minLength: 6)
                if let value {
                    Text(value)
                        .appFont(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            .frame(minHeight: 44)
        }
        .accessibilityIdentifier(destination.accessibilityID)
    }
}

/// Same verified general-offer policy as the Profile card. The existing
/// subscription-status observer starts only when someone taps the Home button;
/// nothing is fetched or polled from the idle header.
struct HomePlusEntryDestination: View {
    let owner: LibrarySyncSession
    var onUnlocked: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(Clerk.self) private var clerk
    @State private var plan = SettingsPlan()
    private enum Destination { case offer, manage }
    @State private var destination: Destination?

    private var current: LibrarySyncSession? {
        guard clerk.session?.id == owner.id, clerk.user?.id == owner.subject else { return nil }
        return currentLibrarySession()
    }
    private var checked: Bool { plan.session == owner && (plan.status != nil || plan.failed) }
    private var mayOffer: Bool {
        SettingsSubscription.canOpenOffer(
            plan: plan, session: current,
            hasStoreEntitlement: environment.purchases.hasProEntitlement)
    }

    var body: some View {
        Group {
            if current != owner {
                Color.clear.task { dismiss() }
            } else if let destination {
                if destination == .offer {
                    QuotaPaywallView(isReaderSheet: false, onUnlocked: onUnlocked)
                } else {
                    NavigationStack {
                        SubscriptionView(initialPlan: plan)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("la2.close") { dismiss() }
                                }
                            }
                    }
                }
            } else {
                ZStack(alignment: .topTrailing) {
                    palette.background.ignoresSafeArea()
                    ProgressView()
                        .tint(palette.interactive)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark").font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .foregroundStyle(palette.textPrimary)
                            .readerControlSurface(in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(16)
                    .accessibilityLabel(Text("Close"))
                }
            }
        }
        .modifier(ObserveSettingsPlan(plan: $plan, session: current == owner && destination == nil ? owner : nil))
        .task(id: checked || environment.purchases.hasProEntitlement) {
            if checked || environment.purchases.hasProEntitlement, destination == nil, current == owner {
                // Latch the initial authorization decision. A successful
                // purchase is handled by the paywall's own completion logic.
                destination = mayOffer ? .offer : .manage
            }
        }
        .onChange(of: current) { _, next in if next != owner { dismiss() } }
    }
}

// MARK: - Profile hub

/// Navigation remains separate from the Settings stack; the Home tab and its
/// scroll position stay mounted while the profile is presented.
private struct ProfileWidgetPresentation: Identifiable {
    let id = UUID()
    let scope: ReadingActivityScope?
}

private struct ProfileOfferPresentation: Identifiable {
    let id = UUID()
    let owner: LibrarySyncSession
}

private struct ProfileAIUsagePresentation: Identifiable {
    let id = UUID()
    let scope: ReadingActivityScope
}
private struct ProfileAIUsageSummary {
    let scope: ReadingActivityScope
    let allowance: ProfileAIAllowance
    let preview: Bool
}
private enum ProfileAIUsageAction {
    case signIn(ReadingActivityScope)
    case seePlans(ReadingActivityScope)
}

struct ProfileHubView: View {
    @Binding var showSignIn: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(\.requestReview) private var requestReview
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk
    @State private var plan = SettingsPlan()
    @State private var planRetry = 0
    @State private var offerPresentation: ProfileOfferPresentation?
    @State private var pendingGuestOffer: UUID?
    @State private var widgetPresentation: ProfileWidgetPresentation?
    @State private var queuedWidgetOfferScope: ReadingActivityScope?
    @State private var aiUsagePresentation: ProfileAIUsagePresentation?
    @State private var aiUsageSummary: ProfileAIUsageSummary?
    @State private var queuedAIUsageAction: ProfileAIUsageAction?
    @State private var sceneryScroll = ProfileSceneryScroll()
    #if DEBUG
    @AppStorage(DebugPlan.key) private var aiDebugPlan = DebugPlan.account
    #endif

    private enum Route: Hashable { case appearance, settings, support }

    private var current: LibrarySyncSession? { currentLibrarySession() }
    private var account: ClerkKit.User? {
        guard let current, let session = clerk.session, session.id == current.id,
            session.status == .active, session.user?.id == current.subject
        else { return nil }
        return session.user
    }
    private var verifiedGuest: Bool {
        (clerk.isLoaded || AutomationContext.allows("-NativeFinishingFixture"))
            && clerk.session == nil && clerk.user == nil
    }
    private var canOffer: Bool {
        SettingsSubscription.canOpenOffer(
            plan: plan, session: current, hasStoreEntitlement: environment.purchases.hasProEntitlement)
    }
    @State private var path = NavigationPath()
    @State private var iconStudioVisible = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 20) {
                    ProfileIdentityHeader(
                        account: account, owner: current, confirmedGuest: verifiedGuest, onSignIn: { showSignIn = true }
                    )
                    .id(current?.id)
                    if let scope = currentReadingActivityScope(clerk) {
                        Button {
                            var transaction = Transaction(animation: nil)
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                aiUsagePresentation = ProfileAIUsagePresentation(scope: scope)
                            }
                        } label: {
                            ProfileHubRow(
                                title: "AI usage", symbol: "character.book.closed",
                                value: aiUsageRowValue(scope: scope))
                        }
                        .buttonStyle(ProfilePressStyle())
                        .background(palette.surface, in: Theme.Shape.panel)
                        .accessibilityIdentifier("profile.aiUsage")
                    }
                    plusCard
                    VStack(spacing: 0) {
                        NavigationLink(value: Route.appearance) {
                            ProfileHubRow(
                                title: "Appearance", symbol: "photo.on.rectangle.angled",
                                value: environment.preferences.preferences.appScenery(systemDark: palette.isDark)
                                    .sceneName)
                        }.buttonStyle(ProfilePressStyle()).accessibilityIdentifier(
                            SettingsDestination.appearance.accessibilityID)
                        separator
                        if UIApplication.shared.supportsAlternateIcons && !AppMode.isPrivatePreview {
                            ScenicIconPicker(
                                compactRow: true, canOffer: canOffer || verifiedGuest,
                                verifiedPlanExpiry: plan.verifiedCosmeticDeadline(in: current), onSeePlus: openPlus,
                                onStudioVisibilityChanged: { iconStudioVisible = $0 })
                            separator
                        }
                        Button {
                            var transaction = Transaction(animation: nil)
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                widgetPresentation = ProfileWidgetPresentation(
                                    scope: currentReadingActivityScope(clerk))
                            }
                        } label: {
                            ProfileHubRow(title: "Widgets", symbol: "rectangle.3.group")
                        }.buttonStyle(ProfilePressStyle()).accessibilityIdentifier("profile.widgets")
                        separator
                        NavigationLink(value: Route.settings) {
                            ProfileHubRow(title: "Settings", symbol: "gearshape")
                        }.buttonStyle(ProfilePressStyle()).accessibilityIdentifier("profile.settings")
                    }
                    .background(palette.surface, in: Theme.Shape.panel)
                    VStack(alignment: .leading, spacing: 8) {
                        ProfileSectionCaption("Support")
                        NavigationLink(value: Route.support) {
                            ProfileHubRow(title: "Contact support", symbol: "bubble.left")
                        }
                        .buttonStyle(ProfilePressStyle())
                        .background(palette.surface, in: Theme.Shape.panel)
                        .accessibilityIdentifier("profile.support")
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(spacing: 0) {
                            ShareLink(item: SettingsLinks.shareMessage(locale: locale)) {
                                ProfileHubRow(
                                    title: "Share with friends", symbol: "square.and.arrow.up", external: true)
                            }.buttonStyle(ProfilePressStyle()).accessibilityIdentifier("profile.share")
                            // The StoreKit review request is real; Apple does not show
                            // its review prompt for TestFlight builds.
                            if !environment.config.isExternalTestFlight && !AppMode.isPrivatePreview {
                                separator
                                Button {
                                    requestReview()
                                } label: {
                                    ProfileHubRow(title: "Rate Hadithly", symbol: "star", external: true)
                                }.buttonStyle(ProfilePressStyle()).accessibilityIdentifier("profile.rate")
                            }
                        }
                        .background(palette.surface, in: Theme.Shape.panel)
                    }
                    HStack {
                        Image("HadithlyWordmark").renderingMode(.template).resizable().scaledToFit()
                            .frame(width: 91).accessibilityLabel("Hadithly")
                        Spacer()
                        Text(SettingsLinks.appVersion).appFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.horizontal, 4)
                    HStack(spacing: 5) {
                        Text("Made in Kazakhstan")
                        Text(verbatim: "🇰🇿").accessibilityHidden(true)
                    }
                    .appFont(.footnote).foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: 520)
                .padding(.horizontal, 20)
                .padding(.bottom, Theme.Spacing.xl)
                .frame(maxWidth: .infinity)
                // The backdrop is outside scroll clipping, so it reaches
                // behind the status/navigation area. Only its own pose
                // changes while the profile content scrolls.
                .onGeometryChange(for: CGFloat.self) { proxy in
                    let top = proxy.frame(in: .scrollView(axis: .vertical)).minY
                    return max(-450, min(0, (top / 2).rounded() * 2))
                } action: {
                    sceneryScroll.offset = $0
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .settingsNoTopScrollCurtain()
            .background { ProfileSceneryBackdrop(scroll: sceneryScroll) }
            .foregroundStyle(palette.textPrimary)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark").font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Close").accessibilityIdentifier("profile.close")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .tint(palette.interactive)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .appearance: AppearanceView()
                case .settings:
                    SettingsView(
                        showSignIn: $showSignIn, embeddedInProfile: true,
                        embeddedPlan: plan)
                case .support: HelpSupportView()
                }
            }
            .navigationDestination(isPresented: $showSignIn) {
                SignInView(
                    onAuthenticated: {
                        let request = pendingGuestOffer
                        let authenticated = currentLibrarySession()
                        await environment.completeSignIn()
                        let next = ProfilePlusEntryPolicy.authenticatedOwner(
                            requested: request, pending: pendingGuestOffer,
                            captured: authenticated, current: currentReadingActivityScope(clerk),
                            signInVisible: showSignIn)
                        pendingGuestOffer = nil
                        showSignIn = false
                        if let next { offerPresentation = ProfileOfferPresentation(owner: next) }
                    },
                    onDismiss: {
                        pendingGuestOffer = nil
                        showSignIn = false
                    }, embeddedInNavigation: true
                )
            }
        }
        // The zoom cover itself may dismiss on a vertical drag. Pushed
        // destinations own their own back/dismiss gesture, not Profile.
        .interactiveDismissDisabled(!path.isEmpty || iconStudioVisible || showSignIn)
        .modifier(ObserveSettingsPlan(plan: $plan, session: current, retry: planRetry))
        .floatingSheet(
            item: $widgetPresentation, fraction: 0.65, fitContent: true,
            onDismiss: {
                guard let captured = queuedWidgetOfferScope else { return }
                queuedWidgetOfferScope = nil
                guard captured == currentReadingActivityScope(clerk) else { return }
                openPlus()
            }, animateContentHeight: true
        ) { ticket, close in
            ProfileWidgetGallery(
                owner: ticket.scope, canOffer: canOffer || verifiedGuest,
                verifiedPlanExpiry: plan.verifiedCosmeticDeadline(in: current), close: close
            ) {
                guard let captured = ticket.scope, captured == currentReadingActivityScope(clerk) else { return }
                queuedWidgetOfferScope = captured
                close()
            }
        }
        .floatingSheet(
            item: $aiUsagePresentation, fraction: aiUsageSheetFraction, fitContent: true,
            onDismiss: {
                guard let action = queuedAIUsageAction else { return }
                queuedAIUsageAction = nil
                switch action {
                case .signIn(let captured):
                    guard captured == currentReadingActivityScope(clerk), captured == .guest else { return }
                    showSignIn = true
                case .seePlans(let captured):
                    guard captured == currentReadingActivityScope(clerk), canOffer else { return }
                    openPlus()
                }
            }
        ) { ticket, close in
            ProfileAIUsageSheet(
                scope: ticket.scope, close: close, canUpgrade: canOffer,
                onSummary: { summary in
                    guard summary.scope == currentReadingActivityScope(clerk) else { return }
                    aiUsageSummary = summary
                },
                onSignIn: {
                    guard ticket.scope == currentReadingActivityScope(clerk), ticket.scope == .guest else { return }
                    queuedAIUsageAction = .signIn(ticket.scope)
                    close()
                },
                onUpgrade: {
                    guard ticket.scope == currentReadingActivityScope(clerk), canOffer else { return }
                    queuedAIUsageAction = .seePlans(ticket.scope)
                    close()
                })
        }
        .fullScreenCover(item: $offerPresentation) { ticket in
            HomePlusEntryDestination(
                owner: ticket.owner,
                onUnlocked: {
                    if ticket.owner == currentLibrarySession() { planRetry += 1 }
                })
        }
        .onChange(of: current) { _, next in
            if offerPresentation?.owner != next { offerPresentation = nil }
            queuedWidgetOfferScope = nil
            queuedAIUsageAction = nil
            aiUsagePresentation = nil
            aiUsageSummary = nil
            widgetPresentation = nil
        }
        .onChange(of: showSignIn) { _, visible in
            if !visible { pendingGuestOffer = nil }
        }
    }

    private var separator: some View {
        Rectangle().fill(palette.textPrimary.opacity(0.055)).frame(height: 0.5).padding(.leading, 52)
            .accessibilityHidden(true)
    }

    private var aiUsageSheetFraction: CGFloat {
        #if DEBUG
        if AppMode.isFunctionalLocalPreview, aiDebugPlan != .account { return 0.53 }
        #endif
        return verifiedGuest ? 0.33 : 0.65
    }

    private func aiUsageRowValue(scope: ReadingActivityScope) -> String? {
        #if DEBUG
        if AppMode.isFunctionalLocalPreview, aiDebugPlan != .account {
            return AppLocalization.string("Preview", locale: locale)
        }
        #endif
        guard let summary = aiUsageSummary, summary.scope == scope,
            !summary.preview, summary.allowance.isValid
        else { return nil }
        return
            "\(Int(summary.allowance.remaining).formatted(.number.locale(locale))) / \(Int(summary.allowance.limit).formatted(.number.locale(locale)))"
    }

    private func openPlus() {
        guard let owner = current, owner == currentLibrarySession() else {
            if verifiedGuest {
                pendingGuestOffer = currentReadingActivityScope(clerk) == .guest ? UUID() : nil
                showSignIn = true
            }
            return
        }
        // Reuse the same owner-checked offer/management decision as the
        // Home entry. A loading or stale profile status is not a free plan.
        offerPresentation = ProfileOfferPresentation(owner: owner)
    }

    private var plusCard: some View {
        let scene = environment.preferences.preferences.appScenery(systemDark: palette.isDark)
        let subscribed = SettingsSubscription.showsMember(
            plan: plan, session: current, hasStoreEntitlement: environment.purchases.hasProEntitlement)
        return Button(action: openPlus) {
            if subscribed {
                HStack(spacing: Theme.Spacing.sm) {
                    Image("HadithlyWordmark").renderingMode(.template).resizable().scaledToFit()
                        .frame(width: 100)
                    Image(systemName: "plus").font(.body.weight(.bold))
                    Spacer(minLength: 4)
                    Text("Manage subscription").appFont(.subheadline)
                        .foregroundStyle(palette.textSecondary).multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textSecondary).accessibilityHidden(true)
                }
                .foregroundStyle(PaywallAccent.pigment(for: scene, dark: palette.isDark))
                .padding(Theme.Spacing.lg)
                .frame(minHeight: 56)
                .background(palette.surface, in: Theme.Shape.panel)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text("Hadithly+ is active"))
                .accessibilityHint(Text("Manage subscription"))
            } else {
                ProfilePlusBanner(scene: scene, subscribed: false)
            }
        }
        .buttonStyle(ProfilePressStyle())
        .disabled(current == nil && !verifiedGuest)
        .accessibilityIdentifier("profile.hadithlyPlus")
    }

}

private struct ProfileAIUsageSheet: View {
    let scope: ReadingActivityScope
    let close: FloatingSheetClose
    let canUpgrade: Bool
    let onSummary: (ProfileAIUsageSummary) -> Void
    let onSignIn: () -> Void
    let onUpgrade: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk: Clerk?
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @AppStorage(DebugPlan.key) private var debugPlan = DebugPlan.account
    @AppStorage("debug.simulatedTranslations") private var debugUsed = 0
    #endif
    @State private var allowance: ProfileAIAllowance?
    @State private var failed = false
    @State private var refresh = 0
    @State private var isPreview = false

    private var current: ReadingActivityScope? { currentReadingActivityScope(clerk) }
    private var preview: ProfileAIAllowance? {
        #if DEBUG
        if AppMode.isFunctionalLocalPreview { return ProfileAIAllowance.preview(plan: debugPlan, consumed: debugUsed) }
        #endif
        return nil
    }
    private var usageRequest: String {
        #if DEBUG
        return "\(refresh)|\(debugPlan.rawValue)|\(debugUsed)|\(environment.purchases.operationRevision)"
        #else
        return "\(refresh)|\(environment.purchases.operationRevision)"
        #endif
    }

    var body: some View {
        VStack(spacing: 0) {
            FloatingSheetHeader(title: Text("AI usage"), close: close, closeID: "profile.aiUsage.close")
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if current != scope {
                        Color.clear.task { close() }
                    } else if let value = allowance {
                        overview(value)
                        info(value)
                    } else if scope == .guest && preview == nil {
                        Text("Sign in to view your AI usage.")
                            .appFont(.body).foregroundStyle(palette.textSecondary)
                    } else if failed {
                        Text("AI usage could not load.").foregroundStyle(palette.textSecondary)
                        Button("Try again") { refresh += 1 }.buttonStyle(.bordered)
                    } else {
                        ContentSkeleton(kind: .compact, label: "Loading AI usage")
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .floatingSheetHeightContribution()
            }
            .scrollBounceBehavior(.basedOnSize)
            .sheetTopEdgeBlur()
            if current == scope {
                if scope == .guest && preview == nil {
                    primary("Sign in", action: onSignIn)
                } else if !isPreview, !failed, canUpgrade, allowance?.limit == 5 {
                    primary("See plans", action: onUpgrade)
                }
            }
        }
        .foregroundStyle(palette.textPrimary)
        .task(id: usageRequest) { await load() }
        .task(id: allowance?.nextDate) {
            guard !isPreview, let next = allowance?.nextDate, next > Date() else { return }
            do { try await Task.sleep(for: .seconds(next.timeIntervalSinceNow + 0.5)) } catch { return }
            guard !Task.isCancelled, current == scope else { return }
            refresh += 1
        }
        .onChange(of: scenePhase) { _, value in if value == .active, current == scope { refresh += 1 } }
        .onChange(of: current) { _, next in
            if next != scope {
                allowance = nil
                close()
            }
        }
    }

    private func overview(_ value: ProfileAIAllowance) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(value.limit > 5 ? "Hadithly+" : "Free").appFont(.subheadline, weight: .medium)
                Spacer()
                if isPreview { Text("Preview").appFont(.caption).foregroundStyle(palette.textSecondary) }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Int(value.remaining), format: .number.locale(locale))
                        .appFont(.largeTitle, scaledSize: 48, weight: .semibold, monospacedDigits: true)
                    Text("/ \(Int(value.limit).formatted(.number.locale(locale)))")
                        .appFont(.title3).foregroundStyle(palette.textSecondary)
                }
                Text("Translations remaining").appFont(.subheadline).foregroundStyle(palette.textSecondary)
            }
            GeometryReader { proxy in
                Capsule().fill(palette.interactiveSoft)
                    .overlay(alignment: .leading) {
                        Capsule().fill(palette.interactive)
                            .frame(width: proxy.size.width * CGFloat(value.remainingFraction))
                    }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { DashboardGlass() }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("profile.aiUsage.remaining")
    }

    private func info(_ value: ProfileAIAllowance) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            if let used = value.used {
                LabeledContent("Used", value: Int(used).formatted(.number.locale(locale)))
            }
            if let reserved = value.reserved, reserved > 0 {
                LabeledContent("In progress", value: Int(reserved).formatted(.number.locale(locale)))
            }
            if let next = value.nextDate {
                LabeledContent(value.remaining == 0 ? "Next availability" : "Next credit returns") {
                    Text(next, format: .dateTime.month(.abbreviated).day().hour().minute().locale(locale))
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityIdentifier("profile.aiUsage.nextDate")
            } else if !isPreview {
                if value.used == 0 && (value.reserved ?? 0) == 0 {
                    Text("No upcoming credit return").foregroundStyle(palette.textSecondary)
                } else {
                    Text("Next date unavailable").foregroundStyle(palette.textSecondary)
                }
            }
            if isPreview {
                Text("Local preview only. Not your actual usage.")
                    .appFont(.footnote).foregroundStyle(palette.textSecondary)
            }
            Divider()
            Text("Each completed AI translation counts for 7 days. Existing translations are free to read.")
                .appFont(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
        .appFont(.subheadline)
    }

    private func primary(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).appFont(.headline)
                .foregroundStyle(palette.onInteractive)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(palette.interactive, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .accessibilityIdentifier("profile.aiUsage.action")
        .floatingSheetHeightContribution()
    }

    @MainActor private func load() async {
        guard current == scope else { return }
        failed = false
        if let preview {
            isPreview = true
            allowance = preview
            onSummary(.init(scope: scope, allowance: preview, preview: true))
            return
        }
        if isPreview { allowance = nil }
        isPreview = false
        guard case .localAccount(let owner) = scope, currentLibrarySession() == owner else {
            allowance = nil
            return
        }
        do {
            let value: ProfileAIAllowance = try await environment.convex.mutation(
                "quotas:readTranslationAllowance", with: ["expectedAccountId": owner.subject])
            guard !Task.isCancelled, current == scope, currentLibrarySession() == owner else { return }
            guard value.isValid else {
                allowance = nil
                failed = true
                return
            }
            allowance = value
            onSummary(.init(scope: scope, allowance: value, preview: false))
        } catch {
            guard !Task.isCancelled, current == scope, currentLibrarySession() == owner else { return }
            allowance = nil
            failed = true
        }
    }
}

/// The reference ribbon is a continuous moving strip; neither text nor
/// geometry of the actual card moves. A soft reflection breathes under it.
private struct ProfilePlusBanner: View {
    let scene: ReaderPreset
    let subscribed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @Environment(\.layoutDirection) private var direction
    @State private var visible = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private let gold = Theme.ProfilePlusBanner.gold
    private let ink = Theme.ProfilePlusBanner.ink
    private var animated: Bool { visible && phase == .active && !reduced && !lowPower }

    var body: some View {
        let shape = Theme.Shape.panel
        ZStack(alignment: .leading) {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animated)) { timeline in
                let t = animated ? timeline.date.timeIntervalSinceReferenceDate : 0
                let breath = (sin(t * .pi / 2.8) + 1) / 2
                GeometryReader { proxy in
                    let w = proxy.size.width
                    let h = proxy.size.height
                    ZStack {
                        shape.fill(
                            LinearGradient(
                                colors: [Theme.ProfilePlusBanner.highlight, gold, Theme.ProfilePlusBanner.shadow],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                        if #available(iOS 26, *), !opaque {
                            Color.clear.glassEffect(.regular.tint(gold.opacity(0.72)).interactive(), in: shape)
                        }
                        if !opaque {
                            shape.fill(
                                RadialGradient(
                                    colors: [.white.opacity(0.20 + 0.20 * breath), .clear],
                                    center: UnitPoint(x: 0.32 + 0.21 * breath, y: 0.3),
                                    startRadius: 0, endRadius: max(w, h) * 0.68))
                        }
                        shape.strokeBorder(.white.opacity(0.40), lineWidth: 1)
                        if !typeSize.isAccessibilitySize && w >= 250 {
                            ribbon(time: t, width: w * 0.72 + 28)
                                .rotationEffect(.degrees(direction == .rightToLeft ? -29 : 29))
                                .position(x: w * (direction == .rightToLeft ? 0.18 : 0.82), y: h * 0.48)
                        }
                    }
                    .clipShape(shape)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 3) {
                    Image("HadithlyWordmark").renderingMode(.template).resizable().scaledToFit()
                        .frame(width: 114)
                    Image(systemName: "plus").font(.system(size: 15, weight: .heavy))
                }
                .foregroundStyle(ink)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "Hadithly+"))
                if subscribed {
                    Text("Manage subscription").appFont(.subheadline, weight: .medium)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("la2.more_translations")
                        Text("paywall.custom_appearance")
                    }.appFont(.caption, weight: .medium)
                }
            }
            .foregroundStyle(ink)
            .padding(.leading, 19)
            .padding(.trailing, typeSize.isAccessibilitySize ? 48 : 126)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack {
                HStack {
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(gold)
                        .frame(width: 28, height: 28)
                        .background(ink, in: Circle())
                }
                Spacer()
            }
            .padding(11)
            .accessibilityHidden(true)
        }
        .frame(minHeight: 104)
        .clipShape(shape)
        .contentShape(shape)
        .onGeometryChange(for: Bool.self) { geometry in
            let frame = geometry.frame(in: .scrollView(axis: .vertical))
            return frame.maxY > 0 && frame.minY < UIScreen.main.bounds.height
        } action: {
            visible = $0
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private func ribbon(time: TimeInterval, width: CGFloat) -> some View {
        let tint = PaywallAccent.color(for: scene)
        return Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(
                Path(rect),
                with: .linearGradient(
                    Gradient(colors: [tint, tint.opacity(0.86), tint]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let text = context.resolve(
                Text(verbatim: "Hadithly+")
                    .font(.system(size: 10, weight: .bold)).foregroundColor(.white))
            let textWidth = text.measure(in: CGSize(width: 200, height: size.height)).width
            let stride = max(1, textWidth + 15)
            let travel = (time * 32).truncatingRemainder(dividingBy: stride)
            let rtl = direction == .rightToLeft
            let offset = rtl ? travel - stride : -travel
            var x = offset
            while x <= size.width {
                context.draw(text, at: CGPoint(x: x, y: size.height / 2), anchor: .leading)
                x += stride
            }
            context.stroke(
                Path(CGRect(x: 0, y: 0.5, width: size.width, height: size.height - 1)),
                with: .color(.white.opacity(0.18)), lineWidth: 1)
        }
        .frame(width: width, height: 23)
        .clipped()
        .accessibilityHidden(true)
    }
}

@Observable private final class ProfileSceneryScroll {
    var offset: CGFloat = 0
}

private struct ProfileSceneryBackdrop: View {
    let scroll: ProfileSceneryScroll
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        ZStack(alignment: .top) {
            palette.background
            if !opaque {
                let height: CGFloat = 350
                WadiRumBackdrop(unshaded: true)
                    .frame(height: height)
                    .overlay {
                        LinearGradient(
                            stops: [
                                .init(color: palette.background.opacity(0.38), location: 0),
                                .init(color: palette.background.opacity(0.52), location: 0.32),
                                .init(color: palette.background.opacity(0.90), location: 0.76),
                                .init(color: palette.background, location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                    }
                    .clipped()
                    .offset(y: reducedMotion ? 0 : scroll.offset)
                    .opacity(reducedMotion ? max(0, 1 + Double(scroll.offset / height)) : 1)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ProfileHubRow: View {
    let title: LocalizedStringKey
    let symbol: String
    var value: String? = nil
    var tableName: String? = nil
    var external = false
    @Environment(\.readerPalette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .frame(width: 24).accessibilityHidden(true)
            Text(title, tableName: tableName).appFont(.callout)
            Spacer(minLength: 8)
            if let value {
                Text(value).appFont(.subheadline).foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.trailing)
            }
            Image(systemName: external ? "arrow.up.right" : "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.textSecondary).accessibilityHidden(true)
        }
        .foregroundStyle(palette.textPrimary)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
    }
}

private struct ProfileSectionCaption: View {
    let title: LocalizedStringKey
    @Environment(\.readerPalette) private var palette
    init(_ title: LocalizedStringKey) { self.title = title }
    var body: some View {
        Text(title).appFont(.caption, weight: .medium)
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, 3)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct ProfilePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reducedMotion ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(reducedMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct ProfileSystemAccessibilityView: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.legibilityWeight) private var legibility
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    private func status(_ value: Bool) -> String { AppLocalization.string(value ? "On" : "Off", locale: locale) }

    var body: some View {
        SettingsList("Accessibility") {
            Section {
                LabeledContent {
                    Text(
                        LocalizedStringKey(
                            textSize == .large ? "Default" : textSize.isAccessibilitySize ? "Accessibility" : "Custom"))
                } label: {
                    Text("Text size")
                }.frame(minHeight: 44)
                LabeledContent {
                    Text(status(legibility == .bold))
                } label: {
                    Text("Bold text")
                }.frame(minHeight: 44)
                LabeledContent {
                    Text(status(reduceMotion))
                } label: {
                    Text("Reduce motion")
                }.frame(minHeight: 44)
                LabeledContent {
                    Text(status(reduceTransparency))
                } label: {
                    Text("Reduce transparency")
                }.frame(minHeight: 44)
                LabeledContent {
                    Text(status(contrast == .increased))
                } label: {
                    Text("Increase contrast")
                }.frame(minHeight: 44)
            } footer: {
                Text("Accessibility settings follow your device preferences.")
            }
            Section {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text("Open iPhone Settings")
                }
            }
        }
    }
}

#if FAWAZ_PREVIEW
struct FawazPreviewSettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(FawazPreviewSession.self) private var preview
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale

    var body: some View {
        List {
            SettingsHeadingRow(title: "Settings")
            Section("Reading") {
                SettingsLinkRow(destination: .appearance)
                SettingsLinkRow(
                    destination: .appLanguage, value: languageName(for: environment.preferences.preferences.uiLocale))
                SettingsLinkRow(
                    destination: .hadithTranslation,
                    value: languageName(for: environment.preferences.preferences.translationLocale))
                SettingsLinkRow(destination: .readingAndType)
            }
            .listRowBackground(palette.surface)
            Section("Private Fawaz catalog") { FawazCatalogControls() }
                .listRowBackground(palette.surface)
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .toolbarBackground(palette.background, for: .navigationBar)
        .id(LocaleFallback.isRTL(locale.identifier))
        .navigationDestination(for: SettingsDestination.self) { destination in
            switch destination {
            case .appearance: AppearanceView()
            case .appLanguage: AppLanguageView()
            case .hadithTranslation: TranslationLanguageView(availableLocales: preview.availableLocales)
            case .readingAndType: ReadingTypeView(availableTranslationLocales: preview.availableLocales)
            default: EmptyView()
            }
        }
        .settingsNavigationChrome()
        .toolbar(.visible, for: .navigationBar)
    }

    private func languageName(for code: String) -> String {
        SupportedLanguages.all.first(where: { $0.code == code })?.name ?? code
    }
}
#endif
