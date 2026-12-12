import SwiftUI
import ClerkKit

enum OnboardingStep: Int, CaseIterable { case welcome, language, demonstration, account }

struct OnboardingFlowView: View {
    let onComplete: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @AppStorage("onboarding.la2.step") private var storedStep = 0
    @AppStorage("onboarding.la2.visited") private var visited = 0
    @State private var completedCreation: Bool?
    @State private var showingSignIn = false
    private var step: OnboardingStep { OnboardingStep(rawValue: storedStep) ?? .welcome }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if step != .welcome {
                    HStack {
                        Button { storedStep = max(0, storedStep - 1) } label: {
                            Label("la2.back", systemImage: "chevron.backward").frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("onboarding.back")
                        Spacer(minLength: Theme.Spacing.lg)
                        HStack(spacing: Theme.Spacing.xs) {
                            ForEach(OnboardingStep.allCases, id: \.self) { item in
                                Capsule()
                                    .fill(item.rawValue <= step.rawValue ? palette.interactive : palette.divider)
                                    .frame(width: 20, height: 4)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                    .font(.subheadline)
                    .padding(.horizontal, Theme.Spacing.xl)
                    .foregroundStyle(palette.textSecondary)
                }

                Group {
                    switch step {
                    case .welcome:
                        WelcomeView()
                    case .language:
                        LanguagePickerView(selection: Binding(
                            get: { environment.preferences.preferences.uiLocale },
                            set: { environment.preferences.applyOnboardingLanguage($0) }
                        ))
                    case .demonstration:
                        OnboardingTranslationView(locale: environment.preferences.preferences.translationLocale, onChooseLanguage: { storedStep = OnboardingStep.language.rawValue })
                    case .account:
                        GeometryReader { bounds in
                            ScrollView {
                                VStack(spacing: Theme.Spacing.lg) {
                                    OpeningBook()
                                        .frame(maxHeight: min(300, bounds.size.height * 0.5))
                                        .padding(.bottom, Theme.Spacing.sm)
                                    Text("la2.account_title")
                                        .font(.largeTitle.bold())
                                        .multilineTextAlignment(.center)
                                    Text("la2.account_body")
                                        .frame(maxWidth: 320)
                                        .font(.body)
                                        .foregroundStyle(palette.textSecondary)
                                        .multilineTextAlignment(.center)
                                }
                                .padding(.horizontal, Theme.Spacing.xl)
                                .frame(maxWidth: .infinity, minHeight: bounds.size.height)
                            }
                            .scrollBounceBehavior(.basedOnSize)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(step)
                .transition(.opacity.combined(with: .offset(x: reducedMotion ? 0 : (layoutDirection == .rightToLeft ? -InterfaceMotion.travel : InterfaceMotion.travel))))

                footer
            }
            .animation(reducedMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: InterfaceMotion.step), value: storedStep)
            .background {
                if step == .account {
                    EntryArtworkBackdrop()
                } else {
                    palette.background.ignoresSafeArea()
                }
            }
            .foregroundStyle(palette.textPrimary)
            .onAppear { recordStep() }
            .onChange(of: storedStep) { _, _ in recordStep() }
            .navigationDestination(isPresented: $showingSignIn) {
                SignInView(onAuthenticated: {
                    await environment.completeSignIn()
                    showingSignIn = false
                    guard Clerk.shared.session != nil else {
                        environment.analytics.record(.onboardingStepAuthFailed)
                        return
                    }
                    finish(completedCreation == true ? .onboardingCompletedAccountNew : completedCreation == false ? .onboardingCompletedAccountExisting : .onboardingCompletedAccountUnknown)
                }, onDismiss: {
                    environment.analytics.record(.onboardingStepAuthCancelled)
                    showingSignIn = false
                }, onCreationResult: { completedCreation = $0 }, onAuthenticationFailure: {
                    environment.analytics.record(.onboardingStepAuthFailed)
                }, embeddedInNavigation: true)
            }
        }
    }

    @ViewBuilder private var footer: some View {
        if step == .account {
            VStack(spacing: Theme.Spacing.md) {
                OnboardingPrimaryButton("la2.guest") { finish(.onboardingCompletedGuest) }
                    .accessibilityIdentifier("onboarding.guest")
                Button {
                    completedCreation = nil
                    environment.analytics.record(.onboardingStepAuthStarted)
                    showingSignIn = true
                } label: {
                    Text("la2.sign_in")
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.textPrimary)
                .accessibilityIdentifier("onboarding.signIn")
            }
            .padding(Theme.Spacing.xl)
        } else {
            let title: LocalizedStringKey = step == .welcome ? "la2.get_started" : "la2.continue"
            OnboardingPrimaryButton(title) {
                if step == .welcome { environment.analytics.startOnboarding() }
                storedStep += 1
            }
            .padding(Theme.Spacing.xl)
                .accessibilityIdentifier(step == .welcome ? "onboarding.getStarted" : "onboarding.continue")
        }
    }

    private func recordStep() {
        let bit = 1 << step.rawValue
        guard visited & bit == 0 else { return }
        visited |= bit
        environment.analytics.record([.onboardingStepWelcomeViewed, .onboardingStepLanguageViewed, .onboardingStepDemoViewed, .onboardingStepEntryViewed][step.rawValue])
        if step != .welcome { environment.analytics.startOnboarding() }
    }

    private func finish(_ metric: AnalyticsMetric) {
        environment.analytics.completeOnboarding(metric)
        storedStep = 0
        visited = 0
        onComplete()
    }
}

struct OnboardingPrimaryButton: View {
    let title: LocalizedStringKey
    let action: () -> Void
    init(_ title: LocalizedStringKey, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title)
        }
        .buttonStyle(PrimaryActionStyle())
    }
}

enum FirstReadingResult: Decodable, Equatable {
    case ready(FirstReadingReady)
    case unavailable

    private enum Keys: String, CodingKey { case kind }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        switch try values.decode(String.self, forKey: .kind) {
        case "ready": self = .ready(try FirstReadingReady(from: decoder))
        case "unavailable": self = .unavailable
        default: throw DecodingError.dataCorruptedError(forKey: .kind, in: values, debugDescription: "Unknown first-reading outcome")
        }
    }
}

struct FirstReadingReady: Decodable, Equatable {
    enum Origin: String, Decodable { case daily, starter }
    let locale: String
    let origin: Origin
    let reading: FirstReadingDocument
    let validUntil: Double?
    let daily: FirstReadingDailySummary?

    private enum Keys: String, CodingKey { case locale, origin, reading, validUntil, daily }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        locale = try values.decode(String.self, forKey: .locale)
        origin = try values.decode(Origin.self, forKey: .origin)
        reading = try values.decode(FirstReadingDocument.self, forKey: .reading)
        validUntil = try values.decodeIfPresent(Double.self, forKey: .validUntil)
        daily = try values.decodeIfPresent(FirstReadingDailySummary.self, forKey: .daily)
        guard validUntil.map({ $0.isFinite && $0 >= 0 }) ?? true,
              reading.text.language == locale, !reading.text.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              reading.provider == "sunnah_now", ReaderModels.collections.contains(where: { $0.slug == reading.collectionSlug }),
              reading.canonicalId == "\(reading.provider):\(reading.collectionSlug):\(reading.providerHadithId)",
              origin != .daily || (daily?.canonicalId == reading.canonicalId && daily?.hasExactText == true),
              reading.text.kind != .original || (locale == "ar" && !reading.text.isAI && reading.text.text == reading.arabicText) else {
            throw DecodingError.dataCorruptedError(forKey: .reading, in: values, debugDescription: "Invalid exact-language reading")
        }
    }
}
struct FirstReadingDailySummary: Decodable, Equatable {
    let canonicalId: String
    let referenceDisplay: String
    let hasExactText: Bool
}
struct FirstReadingDocument: Decodable, Equatable, Identifiable {
    var id: String { canonicalId }
    let canonicalId: String
    let provider: String
    let collectionSlug: String
    let providerHadithId: String
    let collectionName: String
    let volumeId: String?
    let referenceDisplay: String
    let referenceUrl: String?
    let authenticity: ReaderAuthenticity
    let arabicText: String
    let text: ReadingText
    struct ReadingText: Decodable, Equatable {
        enum Kind: String, Decodable { case original, translation }
        let kind: Kind
        let text: String
        let language: String
        let sourceLabel: String
        let sourceUrl: String?
        let isAI: Bool
        let credits: [Credit]
        struct Credit: Decodable, Equatable {
            enum Scope: String, Decodable { case original, translation }
            let scope: Scope
            let attribution: String
            let licenseName: String
            let url: String?
        }
    }
}
enum FirstReadingPhase: Equatable {
    case loading, failed
    case result(FirstReadingResult)
    var ready: FirstReadingReady? {
        guard case .result(.ready(let ready)) = self else { return nil }
        return ready
    }
}

struct OnboardingTranslationView: View {
    let locale: String
    var onChooseLanguage: () -> Void = {}
    var source: ((String) -> AsyncThrowingStream<FirstReadingResult, Error>)?
    @Environment(AppEnvironment.self) private var environment
    @State private var phase = FirstReadingPhase.loading
    @State private var retry = 0
    @Namespace private var readerEntry
    @State private var openReading: ReaderOpenTarget?
    @State private var recordedReading = false

    var body: some View {
        FirstReadingContent(phase: phase.ready?.locale == locale || phase.ready == nil ? phase : .loading,
                            onRetry: { retry += 1 }, onChooseLanguage: onChooseLanguage,
                            onOpen: { reading in
            openReading = ReaderOpenTarget(
                slug: reading.collectionSlug, name: reading.collectionName, volumeId: reading.volumeId,
                hadithNumber: reading.providerHadithId, source: .canonicalLink, entrySource: .onboarding
            )
        }, readerEntry: readerEntry, onRendered: {
            if !recordedReading { recordedReading = true; environment.analytics.record(.onboardingStepDemoUsed) }
        })
        .task(id: "\(locale)|\(retry)") {
            phase = .loading
            recordedReading = false
            do {
                if let source {
                    for try await result in source(locale) {
                        guard !Task.isCancelled else { return }
                        receive(result)
                    }
                }
                else {
                    for try await result in environment.convex.subscribe(to: "firstReading:get", with: [
                        "timezone": TimeZone.current.identifier, "translationLocale": locale,
                    ], yielding: FirstReadingResult.self).values {
                        guard !Task.isCancelled else { return }
                        receive(result)
                    }
                }
            } catch {
                if !Task.isCancelled { phase = .failed }
            }
        }
        .task(id: phase.ready?.validUntil) {
            guard let expiry = phase.ready?.validUntil else { return }
            do {
                try await Task.sleep(for: .milliseconds(max(0, expiry - Date().timeIntervalSince1970 * 1000)))
                guard !Task.isCancelled, phase.ready?.validUntil == expiry else { return }
                phase = .result(.unavailable)
            } catch { }
        }
        .readerEntryCover(item: $openReading, in: readerEntry)
    }

    @MainActor private func receive(_ result: FirstReadingResult) {
        if case .ready(let ready) = result {
            guard ready.locale == locale else { phase = .failed; return }
            if let expiry = ready.validUntil, expiry <= Date().timeIntervalSince1970 * 1000 { phase = .result(.unavailable); return }
        }
        phase = .result(result)
    }
}

struct FirstReadingContent: View {
    @Environment(\.locale) private var locale
    let phase: FirstReadingPhase
    let onRetry: () -> Void
    let onChooseLanguage: () -> Void
    let onOpen: (FirstReadingDocument) -> Void
    var readerEntry: Namespace.ID? = nil
    var onRendered: () -> Void = {}
    @Environment(\.readerPalette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {

                switch phase {
                case .loading:
                    Text("la2.demo_title").font(.largeTitle.bold())
                    ContentSkeleton(kind: .daily, label: "Loading…").accessibilityIdentifier("onboarding.dailyLoading")
                case .failed:
                    Text("la2.demo_title").font(.largeTitle.bold())
                    Text("Reading could not load").foregroundStyle(palette.textSecondary)
                    Button("Try again", action: onRetry).frame(minHeight: 44).accessibilityIdentifier("onboarding.dailyRetry")
                case .result(.unavailable):
                    Text("la2.demo_title").font(.largeTitle.bold())
                    Text("No reading in this language is available yet.").foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("onboarding.readingUnavailable")
                    Button("Choose another language", action: onChooseLanguage).frame(minHeight: 44)
                        .accessibilityIdentifier("onboarding.chooseReadingLanguage")
                case .result(.ready(let ready)):
                    let item = ready.reading
                    Text(
                        ready.origin == .daily
                            ? LocalizedStringKey("Today's hadith") : LocalizedStringKey("A first reading")
                    )
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("onboarding.readingOrigin")
                    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                        Button {
                            onOpen(item)
                        } label: {
                            HStack(spacing: Theme.Spacing.sm) {
                                Image(systemName: "book").accessibilityHidden(true)
                                Text(item.referenceDisplay).font(.headline)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.forward").accessibilityHidden(true)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .readerEntrySource(.onboarding, in: readerEntry)
                        .accessibilityIdentifier("onboarding.openReading")
                        Divider()
                        HStack(spacing: Theme.Spacing.sm) {
                            if item.text.isAI {
                                Label("AI translation", systemImage: "character.bubble")
                            } else {
                                Text(item.text.sourceLabel)
                            }
                            if let language = SupportedLanguages.all.first(where: { $0.code == item.text.language }) {
                                Text(verbatim: "·")
                                Text(language.name)
                            }
                            if let raw = item.text.sourceUrl, let url = URL(string: raw) {
                                Link(destination: url) {
                                    Image(systemName: "arrow.up.right").frame(width: 44, height: 44)
                                }
                                .accessibilityLabel("Translation source")
                            }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("onboarding.translationSource")
                        HadithReadingText(
                            arabicText: item.arabicText,
                            translation: item.text.kind == .translation ? item.text.text : nil,
                            translationLanguage: item.text.language,
                            arabicVisible: item.text.kind == .original,
                            textColor: palette.textPrimary,
                            translationStyle: .title3
                        )
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("onboarding.dailyText")
                        .onAppear(perform: onRendered)
                        .padding(.bottom, Theme.Spacing.sm)
                        if item.text.kind == .translation {
                            Divider()
                            DisclosureGroup {
                                HadithReadingText(
                                    arabicText: item.arabicText, translation: nil, translationLanguage: "ar",
                                    textColor: palette.textPrimary
                                )
                                .accessibilityElement(children: .contain)
                            } label: {
                                Text("Arabic").font(.body.weight(.medium)).frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("onboarding.readingArabic")
                        }
                    }
                    .padding(Theme.Spacing.lg)
                    .insetPanel(palette)
                    .id(item.canonicalId)
                    .tint(palette.interactive)
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text(
                            AppLocalization.authenticity(
                                scope: item.authenticity.claimScope, grade: item.authenticity.normalizedGrade,
                                sourceName: item.authenticity.sourceName, locale: locale)
                        )
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                        DisclosureGroup {
                            if let raw = item.referenceUrl, raw != item.text.sourceUrl, let url = URL(string: raw) {
                                Link("Original source", destination: url).frame(minHeight: 44)
                            }
                            ForEach(Array(item.text.credits.enumerated()), id: \.offset) { _, credit in
                                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                    Text(
                                        credit.scope == .original
                                            ? LocalizedStringKey("Original source")
                                            : LocalizedStringKey("Translation source")
                                    )
                                    .font(.caption).foregroundStyle(palette.textSecondary)
                                    Text(credit.attribution).font(.footnote)
                                    if let raw = credit.url, let url = URL(string: raw) {
                                        Link(credit.licenseName, destination: url).font(.footnote).frame(minHeight: 44)
                                    } else {
                                        Text(credit.licenseName).font(.footnote)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } label: {
                            Text("Sources").font(.body.weight(.medium)).frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("onboarding.readingCredits")
                    }
                    .tint(palette.interactive)
                }
            }
            .padding(Theme.Spacing.xl)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }
}
