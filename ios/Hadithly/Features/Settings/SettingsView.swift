import SwiftUI
import ClerkKit

/// S1 Settings root, native style: grouped list sections with short headers,
/// value-trailing rows, and monochrome symbols. Hierarchy comes from
/// luminance and section breaks, not accent color. Reading controls live in
/// their destinations and reuse the F2 preference contracts; the admin queue
/// no longer ships in the consumer app (E4 owns the secured exception tool).
struct SettingsView: View {
    @Environment(\.locale) private var locale
    @Binding var showSignIn: Bool

    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk
    @Environment(UserLibraryModel.self) private var library
    @Environment(\.readerPalette) private var palette
    @AppStorage("betaFeedback.shake") private var shakeFeedback = true
    @Environment(\.openBetaFeedback) private var openBetaFeedback

    @Environment(ReadingActivity.self) private var guestActivity: ReadingActivity?
    @State private var showingReadingActivity = false
    @State private var plan = SettingsPlan()

    private var canEditGuestActivity: Bool {
        guestActivity?.isBound == true && clerk.isLoaded && clerk.session == nil && clerk.user == nil && !showSignIn
    }
    #if DEBUG
    @AppStorage(DebugPlan.key) private var debugPlan = DebugPlan.account
    #endif

    private func planName(for subscriptionTier: String?) -> String {
        #if DEBUG
        if debugPlan != .account { return "Preview: \(debugPlan.title)" }
        #endif
        return AppLocalization.string(SettingsSubscription.displayName(tier: subscriptionTier), locale: locale)
    }

    var body: some View {
        let session = currentLibrarySession()
        let subscriptionTier = plan.visible(in: session)?.subscriptionTier
        List {
            Group {
            if clerk.session != nil {
                Section {
                    NavigationLink(value: SettingsDestination.profile) {
                            HStack(spacing: Theme.Spacing.md) {
                            profileBadge
                            VStack(alignment: .leading, spacing: 2) {
                                Text(accountName)
                                        .appFont(.headline)
                                    .foregroundStyle(Theme.textPrimary)
                                if let email = clerk.user?.primaryEmailAddress?.emailAddress {
                                    Text(email)
                                            .appFont(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                        }
                    }
                    .accessibilityIdentifier(SettingsDestination.profile.accessibilityID)
                }
            } else {
                Section {
                    Button { showSignIn = true } label: {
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
                        destination: .appearance,
                        value: environment.preferences.preferences.appScenery(systemDark: palette.isDark).sceneName)
                SettingsLinkRow(
                    destination: .appLanguage,
                    value: languageName(for: environment.preferences.preferences.uiLocale)
                )
                SettingsLinkRow(
                    destination: .hadithTranslation,
                    value: languageName(for: environment.preferences.preferences.translationLocale)
                )
                SettingsLinkRow(destination: .readingAndType)
                    if canEditGuestActivity {
                        Button {
                            showingReadingActivity = true
                        } label: {
                            Label {
                                Text("activity", tableName: "ReadingActivity")
                            } icon: {
                                Image(systemName: "calendar")
                            }
                            .foregroundStyle(palette.textPrimary)
                            .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("settings.row.activity")
                    }
                } header: {
                    sectionHeading("Reading")
                }

                Section {
                    SettingsLinkRow(destination: .offlineStorage)
                    SettingsLinkRow(destination: .notifications)
                    SettingsLinkRow(destination: .subscription, value: planName(for: subscriptionTier))
                } header: {
                    sectionHeading("Library")
                }

                Section {
                SettingsLinkRow(destination: .privacyAndData)
                SettingsLinkRow(destination: .helpAndSupport)
                    if let openBetaFeedback {
                        Toggle(isOn: $shakeFeedback) { Text("shake", tableName: "BetaFeedback") }
                            .tint(.blue)
                        Button(action: openBetaFeedback) {
                            Label {
                                Text("send", tableName: "BetaFeedback")
                            } icon: {
                                Image(systemName: "bubble.left")
                            }
                            .foregroundStyle(palette.textPrimary)
                            .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("settings.row.betaFeedback")
                    }
                SettingsLinkRow(destination: .aboutAndLegal)
                } header: {
                    sectionHeading("Support")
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
        .onChange(of: canEditGuestActivity) { _, allowed in
            if !allowed { showingReadingActivity = false }
        }
        .sheet(isPresented: $showingReadingActivity) {
            if let guestActivity, canEditGuestActivity {
                ReadingActivitySheet(
                    activity: guestActivity,
                    canEdit: { canEditGuestActivity },
                    onDismiss: { showingReadingActivity = false }
                )
                .onAppear { guestActivity.checkpoint() }
            }
        }
        // UIKit can retain the hidden list's RTL cell transform after a live switch.
        // Keep the navigation owner stable while replacing that native list.
        .id(LocaleFallback.isRTL(locale.identifier))
        .listStyle(.insetGrouped)
        .scenicSettingsList()
        .navigationDestination(for: SettingsDestination.self) { destination in
            switch destination {
            case .profile: ProfileView()
            case .appearance: AppearanceView()
            case .appLanguage: AppLanguageView()
            case .hadithTranslation: TranslationLanguageView()
            case .readingAndType: ReadingTypeView()
            case .offlineStorage: OfflineStorageView()
            case .notifications: NotificationsView(showSignIn: $showSignIn)
            case .subscription:
                #if DEBUG
                if debugPlan == .account {
                    SubscriptionView()
                } else {
                    DebugSettingsView()
                }
                #else
                SubscriptionView()
                #endif
            case .privacyAndData: PrivacyDataView(showSignIn: $showSignIn)
            case .helpAndSupport: HelpSupportView()
            case .aboutAndLegal: AboutLegalView()
            }
        }
        .appNavigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .toolbar(.visible, for: .navigationBar)
        .task { library.refresh() }
        .modifier(ObserveSettingsPlan(plan: $plan, session: session))
    }

    private func sectionHeading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .foregroundStyle(palette.textPrimary)
            .appFont(.subheadline, weight: .semibold)
    }

    private var accountName: String {
        let full = [clerk.user?.firstName, clerk.user?.lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return full.isEmpty ? AppLocalization.string("Account", locale: locale) : full
    }

    @ViewBuilder
    private var profileBadge: some View {
        if let urlString = clerk.user?.imageUrl, let url = URL(string: urlString) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    Image(systemName: "person.crop.circle.fill")
                        .font(.title)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(Circle())
        } else {
            Image(systemName: "person.crop.circle.fill")
                .font(.title)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 44, height: 44)
        }
    }

    private func languageName(for code: String) -> String? {
        SupportedLanguages.all.first(where: { $0.code == code })?.name
    }
}

/// One native row: monochrome symbol, title, live trailing value, chevron.
private struct SettingsLinkRow: View {
    let destination: SettingsDestination
    var value: String? = nil

    var body: some View {
        NavigationLink(value: destination) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: destination.systemImage)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(destination.title))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if let value {
                    Text(value)
                        .appFont(.subheadline)
                        .foregroundStyle(Theme.textPrimary.opacity(0.84))
                }
            }
            .frame(minHeight: 44)
        }
        .accessibilityIdentifier(destination.accessibilityID)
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
        .appNavigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .toolbar(.visible, for: .navigationBar)
    }

    private func languageName(for code: String) -> String {
        SupportedLanguages.all.first(where: { $0.code == code })?.name ?? code
    }
}
#endif
