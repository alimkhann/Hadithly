#if DEBUG
import SwiftUI

enum DebugPlan: String, CaseIterable {
    case account, free, trial, pro

    static let key = "debug.simulatedPlan"

    var title: String {
        self == .account ? "Account" : SettingsSubscription.displayName(tier: rawValue)
    }

    var limit: Int {
        switch self {
        case .account: 0
        case .free: 5
        case .trial, .pro: 100
        }
    }
}

struct DebugSettingsView: View {
    @AppStorage(DebugPlan.key) private var plan = DebugPlan.account
    @AppStorage("debug.simulatedTranslations") private var used = 0
    @State private var replay: DebugReplay?
    @Environment(AppEnvironment.self) private var environment

    private var remaining: Int { max(0, plan.limit - used) }

    var body: some View {
        SettingsList("Debug") {
            Section {
                Picker("Plan", selection: $plan) {
                    ForEach(DebugPlan.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }
                .accessibilityIdentifier("debug.plan")
                if plan != .account {
                    LabeledContent("Translations left", value: "\(remaining) / \(plan.limit)")
                        .monospacedDigit()
                        .accessibilityIdentifier("debug.remaining")
                    ProgressView(value: Double(min(used, plan.limit)), total: Double(plan.limit))
                        .accessibilityLabel("Simulated usage")
                    Button("Use one translation") { used += 1 }
                        .disabled(remaining == 0)
                    Button("Reach limit") { used = plan.limit }
                        .disabled(remaining == 0)
                    if remaining == 0 {
                        Text("Existing translations are still available.")
                            .appFont(.footnote)
                        if plan == .free {
                            NavigationLink("Preview paywall") {
                                VStack(spacing: Theme.Spacing.lg) {
                                    SettingsContentHeading(key: "Sample prices").padding(.horizontal, Theme.Spacing.lg)
                                    FinishingPaywallOptions()
                                }
                                .settingsNavigationChrome()
                            }
                            .accessibilityIdentifier("debug.paywall")
                        }
                    }
                    if plan == .pro || plan == .trial {
                        NavigationLink("Manage subscription") {
                            SubscriptionView(previewMembership: true)
                        }
                        .accessibilityIdentifier("debug.subscriptionPreview")
                    }
                    Button("Reset usage") { used = 0 }
                        .disabled(used == 0)
                        .accessibilityIdentifier("debug.resetUsage")
                }
            } header: {
                Text("Subscription preview")
            } footer: {
                Text("Free → Reach limit previews the paywall. No changes to billing or usage.")
            }

            Section {
                Button {
                    replay = DebugReplay()
                } label: {
                    Label("Replay onboarding", systemImage: "arrow.counterclockwise")
                }
                .accessibilityIdentifier("debug.replay")
            } footer: {
                Text("No changes, sign-in or notification requests. Sample text is in Arabic and English.")
            }

            Section("This build") {
                LabeledContent("Version", value: Self.version)
                LabeledContent("App language", value: environment.preferences.preferences.uiLocale)
                LabeledContent("Translation", value: environment.preferences.preferences.translationLocale)
            }
        }
        .fullScreenCover(item: $replay) { session in
            DebugOnboardingView(session: session)
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

private struct DebugReplay: Identifiable {
    let id = UUID()
    let defaults: UserDefaults

    init?() {
        let suite = "com.hadithly.app.debug.onboarding"
        guard let store = UserDefaults(suiteName: suite) else { return nil }
        store.removePersistentDomain(forName: suite)
        defaults = store
    }
}

private struct DebugOnboardingView: View {
    let session: DebugReplay
    @State private var language = "en"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        OnboardingFlowView(firstReadingSource: Self.sample, replayLanguage: $language) { dismiss() }
            .defaultAppStorage(session.defaults)
            .environment(\.locale, Locale(identifier: language))
            .environment(\.layoutDirection, LocaleFallback.isRTL(language) ? .rightToLeft : .leftToRight)
            .overlay(alignment: .top) {
                Button("Close preview", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("debug.closePreview")
            }
            .modifier(WordmarkLaunch(explicitReplay: true))
    }

    private static func sample(_ locale: String) -> AsyncThrowingStream<FirstReadingResult, Error> {
        AsyncThrowingStream { continuation in
            if locale == "en" || locale == "ar" {
                continuation.yield(.ready(FirstReadingReady(debugLocale: locale)))
            } else {
                continuation.yield(.unavailable)
            }
            continuation.finish()
        }
    }
}

extension FirstReadingReady {
    fileprivate init(debugLocale: String) {
        let arabic = "إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ"
        let name = "Sahih al-Bukhari"
        let url = "https://sunnah.com/bukhari:1"
        locale = debugLocale
        origin = .starter
        daily = nil
        validUntil = nil
        reading = FirstReadingDocument(
            canonicalId: "sunnah_now:bukhari:1", provider: "sunnah_now", collectionSlug: "bukhari",
            providerHadithId: "1", collectionName: name, volumeId: "1", referenceDisplay: "\(name) · 1",
            referenceUrl: url,
            authenticity: ReaderAuthenticity(
                kind: "collection_scope", normalizedGrade: "sahih", claimScope: "collection",
                sourceLabel: name, sourceName: name, sourceUrl: url, verificationMethod: "manual_collection_mapping"),
            arabicText: arabic,
            text: .init(
                kind: debugLocale == "ar" ? .original : .translation,
                text: debugLocale == "ar" ? arabic : "The reward of deeds depends upon the intentions.",
                language: debugLocale, sourceLabel: "Sunnah.com · excerpt", sourceUrl: url, isAI: false, credits: [])
        )
    }
}
#endif
