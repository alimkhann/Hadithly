import AVFoundation
import SwiftUI
import UIKit
import UserNotifications

enum OnboardingStep: Int, CaseIterable {
    // Never renumber persisted steps. New experimental screens append IDs.
    case welcome = 0
    case language = 1
    case appearance = 4
    case demonstration = 2
    case goal = 6
    case reminder = 5
    case account = 3
    case intent = 7
    case source = 8
    case dailyGoal = 9

    static let originalJourney: [Self] = [
        .welcome, .language, .appearance, .demonstration, .goal, .reminder, .account,
    ]
    static let extendedJourney: [Self] = [
        .welcome, .language, .intent, .source, .appearance, .demonstration,
        .dailyGoal, .goal, .reminder, .account,
    ]
}

struct OnboardingFlowView: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    var firstReadingSource: ((String) -> AsyncThrowingStream<FirstReadingResult, Error>)? = nil
    #if DEBUG
    var replayLanguage: Binding<String>? = nil
    #else
    private var replayLanguage: Binding<String>? { nil }
    #endif
    let onComplete: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var welcomePosition: Int? = WelcomeStrip.middle
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage("onboarding.la2.step") private var storedStep = 0
    @AppStorage("onboarding.la2.visited") private var visited = 0
    @AppStorage("onboarding.languageRequestSession") private var languageRequestSession = ""
    @AppStorage("notifications.onboardingPromptPending") private var notificationPromptPending = false
    @State private var movingBack = false
    @State private var pageVisible = true
    @State private var pageEntering = true
    @State private var welcomeCTAVisible = false
    @State private var welcomeCTAReady = false
    @State private var backButtonShown = false
    @State private var ctaEntering = true
    @State private var ctaProgress = 1.0
    @State private var ctaAvailableVisual = true
    @State private var accountGuestSpace = false
    @State private var footerHeight: CGFloat = 104
    @State private var welcomeFooterHeight: CGFloat = 104
    @State private var welcomeShelfFrame = CGRect.zero
    @State private var themeShelfFrame = CGRect.zero
    @State private var socialSource: OnboardingSocialSource?
    @AppStorage("onboarding.explicitDailyGoal") private var explicitDailyGoal = false
    @State private var goalInputEditing = false
    @State private var goalKeyboardExit = false
    @State private var keyboardVisible = false
    @State private var notificationSettingsReturn = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("onboarding.readingMinutes") private var minutes = 5
    @State private var previewNotificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var previewNotificationAttemptFailed = false
    @State private var previewNotificationRequestID: UUID?
    private var previewNotificationDenied: Bool { previewNotificationStatus == .denied }
    @State private var wordmarkVisible = false
    @State private var backdropVisible = false
    @State private var audioFinished = false
    @State private var welcomeAudioActivated = false
    @State private var completingAccount = false
    @State private var completionTask: Task<Void, Never>?
    @State private var furthestStepIndex = 0
    @ScaledMetric(relativeTo: .title2) private var onboardingWordmarkWidth = 137.0
    @State private var transitionPending = false
    @State private var queuedBack = false
    @State private var pageTransitionTask: Task<Void, Never>?
    @State private var intent: Set<OnboardingIntent> = []
    @AppStorage("onboarding.localIntentCodes") private var localIntentCodes = ""
    @AppStorage("onboarding.localAcquisition") private var localAcquisition = ""
    @AppStorage("onboarding.localSocialSource") private var localSocialSource = ""
    @State private var acquisition: OnboardingAcquisition?
    @State private var hasEnteredOnboarding = false
    @AppStorage("onboarding.readingWeekdays") private var readingWeekdays = 0b1111111
    @AppStorage("onboarding.readingWeekdaysMondayFirst") private var readingWeekdaysMondayFirst = false
    @State private var previewScene: ReaderPreset?
    @State private var completedCreation: Bool?
    @State private var showingSignIn = false
    @State private var reading = FirstReadingPhase.loading
    @State private var retry = 0
    @State private var recordedReading = false
    @State private var seenPreviewAILocales: Set<String> = []
    @State private var askingPermission = false
    @State private var openReading: ReaderOpenTarget?
    @Namespace private var readerEntry
    @Namespace private var authMorph

    private var journey: [OnboardingStep] {
        usesExtendedJourney ? OnboardingStep.extendedJourney : OnboardingStep.originalJourney
    }
    private var isProductOnboarding: Bool {
        !extendedPreview && firstReadingSource == nil && replayLanguage == nil
    }
    private var usesExtendedJourney: Bool { extendedPreview || isProductOnboarding }
    private var step: OnboardingStep {
        // The saved step is cleared on completion, but the retained scenery
        // view must not jump back to Welcome while Home is mounting beneath it.
        if completingAccount { return .account }
        let value = OnboardingStep(rawValue: storedStep) ?? .welcome
        return journey.contains(value) ? value : .welcome
    }
    private var stepIndex: Int { journey.firstIndex(of: step) ?? 0 }
    private var nextStep: OnboardingStep { journey[min(journey.count - 1, stepIndex + 1)] }
    private var previousStep: OnboardingStep { journey[max(0, stepIndex - 1)] }
    private var extendedPreview: Bool {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AppMode.isFunctionalLocalPreview
            || (AutomationContext.allows("-NativeFinishingFixture")
                && [
                    "welcome", "intent", "source", "reading-language", "daily-goal", "weekly-goal", "reading-demo",
                    "onboarding-notifications", "onboarding-account",
                ]
                .contains(AutomationContext.finishingScreen ?? ""))
        #else
        return false
        #endif
    }
    private var preferences: ReaderPreferences { environment.preferences.preferences }
    private var scene: ReaderPreset { previewScene ?? preferences.appScenery(systemDark: systemScheme == .dark) }
    private var currentPalette: ReaderPalette { .resolved(scene, dark: true) }
    private var translationLocale: String {
        replayLanguage?.wrappedValue ?? (preferences.translationVisible ? preferences.translationLocale : "ar")
    }

    private var readingLocale: String? {
        !extendedPreview && (step == .appearance || step == .demonstration) ? translationLocale : nil
    }

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
        NavigationStack {
            GeometryReader { screen in
                let insets = screen.safeAreaInsets
                let midpoint = screen.frame(in: .global).midY + (insets.bottom - insets.top) / 2
                let division = screen.verticalReadingDivision
                let spread = ReadingStage.showsSpread(
                    size: screen.size, regularWidth: widthClass == .regular,
                    accessibility: typeSize.isAccessibilitySize, division: division)
                ZStack(alignment: .top) {
                    if #available(iOS 18.0, *), cinematicJourney {
                        CinematicWelcomeView(
                            scene: scene, returning: hasEnteredOnboarding || step != .welcome,
                            pageActive: step == .welcome && !transitionPending && pageVisible,
                            onWordmarkReady: revealWordmark,
                            onBackdropReady: revealBackdrop,
                            onExplore: { welcomeAudioActivated = true },
                            onActionsReady: { welcomeCTAReady = true },
                            onShelfFrameChanged: { welcomeShelfFrame = $0 }
                        ) { Color.clear.frame(height: welcomeFooterHeight) }
                        .environment(\.onboardingPageProgress, step == .welcome && pageVisible ? 1 : 0)
                        .allowsHitTesting(step == .welcome && !transitionPending)
                        .accessibilityHidden(step != .welcome)
                    }
                    if !cinematicJourney || step != .welcome {
                        if step == .welcome && spread {
                            WideWelcomeView(position: $welcomePosition, division: division) { footer }
                                .transition(stepTransition)
                        } else {
                            VStack(spacing: 0) {
                                if step != .welcome {
                                    header.frame(maxWidth: ReadingStage.column)
                                        .modifier(OnboardingCompletionBeat(leaving: completingAccount, index: 0))
                                        .zIndex(1)
                                }
                                page
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .id(step)
                                    .transition(sequencedJourney ? .identity : stepTransition)
                                    .environment(
                                        \.onboardingPageProgress, sequencedJourney ? (pageVisible ? 1 : 0) : nil
                                    )
                                    .modifier(
                                        OnboardingPageMotion(
                                            visible: !sequencedJourney || pageVisible, reduced: reducedMotion,
                                            sequenced: sequencedJourney)
                                    )
                                    .accessibilityHidden(sequencedJourney && (!pageVisible || transitionPending))
                                    .allowsHitTesting(!transitionPending)
                                if cinematicJourney {
                                    Color.clear.frame(height: step == .account ? max(230, footerHeight) : footerHeight)
                                        .accessibilityHidden(true)
                                } else {
                                    footer
                                        .frame(maxWidth: ReadingStage.column)
                                        .modifier(
                                            OnboardingPageMotion(
                                                visible: !sequencedJourney || pageVisible, reduced: reducedMotion)
                                        )
                                        .allowsHitTesting(!transitionPending)
                                        .zIndex(1)
                                }
                            }
                            .padding(
                                .leading, division.flatMap { $0.lowerBound < $0.upperBound ? $0.upperBound : nil } ?? 0
                            )
                            .environment(\.onboardingMidpoint, midpoint)
                        }
                    }
                    if cinematicJourney {
                        Image("HadithlyWordmark")
                            .resizable()
                            .scaledToFit()
                            .frame(width: min(onboardingWordmarkWidth, screen.size.width * 0.68))
                            .padding(.top, Theme.Spacing.xl)
                            .opacity(wordmarkVisible || step != .welcome ? 1 : 0)
                            .offset(y: wordmarkVisible || step != .welcome || reducedMotion ? 0 : 12)
                            .blur(radius: wordmarkVisible || step != .welcome || reducedMotion ? 0 : 11)
                            .accessibilityLabel(Text(verbatim: "Hadithly"))
                            .accessibilityHidden(!wordmarkVisible && step == .welcome)
                            .allowsHitTesting(false)
                            .modifier(OnboardingCompletionBeat(leaving: completingAccount, index: 0))
                            .zIndex(2)
                    }
                }
                .overlay(alignment: .bottom) {
                    if cinematicJourney {
                        persistentFooter
                            .frame(maxWidth: ReadingStage.column)
                            .onGeometryChange(for: CGFloat.self) {
                                $0.size.height
                            } action: { height in
                                if height > 0 {
                                    footerHeight = height
                                    if step == .welcome { welcomeFooterHeight = height }
                                }
                            }
                            .modifier(
                                OnboardingPageMotion(
                                    visible: step == .welcome ? welcomeCTAVisible : (extendedPreview || pageVisible),
                                    reduced: reducedMotion)
                            )
                            .allowsHitTesting(!transitionPending && (step != .welcome || welcomeCTAReady))
                            .accessibilityHidden(transitionPending || (step == .welcome && !welcomeCTAReady))
                    }
                }
                .coordinateSpace(name: "hadithly.onboarding.navigation")
                .contentShape(Rectangle())
                .simultaneousGesture(edgeNavigation(width: screen.size.width))
            }
            .animation(reducedMotion || sequencedJourney ? nil : .smooth(duration: 0.32), value: storedStep)
            .animation(reducedMotion ? nil : .smooth(duration: 0.42), value: showingSignIn)
            .animation(reducedMotion ? nil : .smooth(duration: 0.32), value: previewNotificationStatus)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                keyboardVisible = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
                keyboardVisible = false
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, notificationSettingsReturn else { return }
                notificationSettingsReturn = false
                guard step == .reminder else { return }
                Task { await requestPreviewNotifications(returning: true) }
            }
            .task(id: step) {
                guard extendedPreview, step == .reminder, replayLanguage == nil else { return }
                let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                guard !Task.isCancelled, step == .reminder, !askingPermission else { return }
                previewNotificationStatus = status
            }
            .background {
                ZStack {
                    if cinematicJourney {
                        Color.black
                        OnboardingAnimatedBackdrop(
                            scene: scene, visible: backdropVisible || step != .welcome,
                            audioEnabled: (welcomeAudioActivated || extendedPreview) && !showingSignIn && !audioFinished
                        )
                        .opacity(backdropVisible || step != .welcome ? 1 : 0)
                        .animation(reducedMotion ? nil : .easeInOut(duration: 1.95), value: backdropVisible)
                    } else {
                        WadiRumBackdrop(theme: .dark, scene: scene)
                            .id(scene)
                            .transition(reducedMotion ? .opacity : .scenicWave)
                    }
                }
                .ignoresSafeArea()
                .animation(reducedMotion || sequencedJourney ? nil : .easeOut(duration: 0.58), value: scene)
            }
            .foregroundStyle(currentPalette.textPrimary)
            .environment(\.readerPalette, currentPalette)
            .environment(\.readerTheme, .dark)
            .environment(\.colorScheme, .dark)
            .modifier(
                FirstReadingSubscription(
                    locale: readingLocale, retry: retry, source: firstReadingSource,
                    phase: $reading)
            )
            .readerEntryCover(item: $openReading, in: readerEntry)
            .onAppear {
                if UUID(uuidString: languageRequestSession) == nil {
                    languageRequestSession = UUID().uuidString.lowercased()
                }
                notificationPromptPending = false
                if isProductOnboarding && !readingWeekdaysMondayFirst {
                    readingWeekdays = ((readingWeekdays & 1) << 6) | ((readingWeekdays & 0b1111111) >> 1)
                    readingWeekdaysMondayFirst = true
                }
                if usesExtendedJourney && replayLanguage == nil {
                    intent = Set(
                        localIntentCodes.split(separator: ",").compactMap { OnboardingIntent(rawValue: String($0)) })
                    acquisition = OnboardingAcquisition(rawValue: localAcquisition)
                    socialSource = OnboardingSocialSource(rawValue: localSocialSource)
                }
                furthestStepIndex = stepIndex
                ctaAvailableVisual = primaryChoiceReady
                accountGuestSpace = step == .account
                if cinematicJourney && step != .welcome {
                    wordmarkVisible = true
                    backdropVisible = true
                    welcomeCTAVisible = true
                    welcomeCTAReady = true
                    backButtonShown = true
                }
                recordStep()
            }
            .onChange(of: intent) { _, value in
                if usesExtendedJourney && replayLanguage == nil {
                    localIntentCodes = value.map(\.rawValue).sorted().joined(separator: ",")
                }
            }
            .onChange(of: acquisition) { _, value in
                if usesExtendedJourney && replayLanguage == nil { localAcquisition = value?.rawValue ?? "" }
            }
            .onChange(of: socialSource) { _, value in
                if usesExtendedJourney && replayLanguage == nil { localSocialSource = value?.rawValue ?? "" }
            }
            .onChange(of: primaryChoiceReady) { _, value in
                withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.28)) {
                    ctaAvailableVisual = value
                }
            }
            .onChange(of: storedStep) { _, _ in
                if step != .reminder {
                    notificationSettingsReturn = false
                    previewNotificationAttemptFailed = false
                    if previewNotificationRequestID != nil {
                        previewNotificationRequestID = nil
                        askingPermission = false
                    }
                }
                furthestStepIndex = max(furthestStepIndex, stepIndex)
                recordStep()
            }
            .onDisappear { pageTransitionTask?.cancel() }
        }
    }

    private var header: some View {
        ZStack {
            HStack {
                OnboardingBackButton(closing: showingSignIn) {
                    navigateBack()
                }
                .disabled(askingPermission && !extendedPreview)
                .allowsHitTesting(!transitionPending || (pageEntering && pageVisible))
                .accessibilityHidden(transitionPending && (!pageEntering || !pageVisible))
                .modifier(OnboardingPageMotion(visible: !cinematicJourney || backButtonShown, reduced: reducedMotion))
                Spacer(minLength: Theme.Spacing.lg)
                if !sequencedJourney {
                    HStack(spacing: Theme.Spacing.xs) {
                        ForEach(journey, id: \.self) { item in
                            Capsule()
                                .fill(
                                    currentPalette.interactive.opacity(
                                        (journey.firstIndex(of: item) ?? 0) <= stepIndex ? 1 : 0.23)
                                )
                                .frame(width: 18, height: 4)
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.top, sequencedJourney ? Theme.Spacing.sm : 0)
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .welcome: WelcomeView(position: $welcomePosition)
        case .intent: OnboardingIntentPage(selection: $intent)
        case .source: OnboardingAcquisitionPage(selection: $acquisition, socialSource: $socialSource)
        case .language:
            LanguagePickerView(
                selection: replayLanguage
                    ?? Binding(
                        get: { extendedPreview ? translationLocale : preferences.uiLocale },
                        set: { code in
                            if usesExtendedJourney {
                                environment.preferences.setUILocale(code)
                                environment.preferences.setTranslationLocale(code)
                                environment.preferences.setReadingTextMode(code == "ar" ? .arabic : .both)
                            } else {
                                environment.preferences.setUILocale(code)
                            }
                        }
                    ),
                title: usesExtendedJourney ? "la2.language" : "App language",
                onboardingRequestID: (extendedPreview || isProductOnboarding) && !languageRequestSession.isEmpty
                    ? languageRequestSession : nil,
                redEarthPresentation: isProductOnboarding
            )
            .padding(.top, Theme.Spacing.lg - Theme.Spacing.md)
        case .appearance:
            OnboardingAppearance(
                selection: Binding(get: { scene }, set: { previewScene = $0 }),
                onShelfFrameChanged: { themeShelfFrame = $0 })
        case .demonstration:
            #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
            if extendedPreview {
                PreviewFirstReadingPage(
                    language: replayLanguage
                        ?? Binding(
                            get: { preferences.translationLocale },
                            set: { environment.preferences.setTranslationLocale($0) }
                        ),
                    mode: Binding(
                        get: { preferences.readingTextMode },
                        set: { environment.preferences.setReadingTextMode($0) }
                    ),
                    seenAI: $seenPreviewAILocales
                )
            } else {
                standardFirstReading
            }
            #else
            standardFirstReading
            #endif
        case .dailyGoal:
            CenteredOnboardingPage(
                title: "Set your daily reading goal", identifier: "onboarding.dailyGoal",
                keyboardCompact: goalInputEditing || goalKeyboardExit
            ) {
                OnboardingMinuteGoalInput(
                    minutes: Binding(
                        get: { minutes },
                        set: {
                            minutes = $0
                            if extendedPreview { explicitDailyGoal = true }
                        }
                    ), keyboardActive: $goalInputEditing)
            }
        case .goal:
            OnboardingWeeklyGoal(
                showsMinutes: !usesExtendedJourney,
                onSelectionChanged: {
                    if extendedPreview { explicitDailyGoal = true }
                })
        case .reminder:
            #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
            if extendedPreview {
                CenteredOnboardingPage(title: "Daily hadith", identifier: "onboarding.notifications") {
                    OnboardingNotificationPreview(
                        hadith: PreviewFirstReadingSample.displayedPreviewText(for: translationLocale),
                        minutes: minutes,
                        source: PreviewFirstReadingSample.reference,
                        scene: scene
                    )
                }
            } else {
                OnboardingReminder()
            }
            #else
            OnboardingReminder()
            #endif
        case .account:
            OnboardingPage(staggerChildren: false) {
                Text("la2.account_title").appFont(.largeTitle, weight: .bold).accessibilityAddTraits(.isHeader)
                    .modifier(OnboardingStagger(index: 0, count: 3))
                    .modifier(OnboardingCompletionBeat(leaving: completingAccount, index: 1))
                Text("la2.account_body").appFont(.body)
                    .modifier(OnboardingStagger(index: 1, count: 3))
                    .modifier(OnboardingCompletionBeat(leaving: completingAccount, index: 2))
                Spacer(minLength: Theme.Spacing.lg)
                AccountShelfArt()
                    .frame(maxWidth: .infinity)
                    .modifier(OnboardingStagger(index: 2, count: 3))
                    .modifier(OnboardingCompletionBeat(leaving: completingAccount, index: 3))
                Spacer(minLength: Theme.Spacing.lg)
            }
        }
    }

    private var standardFirstReading: some View {
        FirstReadingContent(
            store: replayLanguage == nil ? environment.preferences : nil,
            phase: reading.forLocale(translationLocale),
            onRetry: { retry += 1 },
            onChooseLanguage: { move(to: .language) },
            onOpen: replayLanguage == nil
                ? { reading in
                    openReading = .firstReading(reading)
                } : nil,
            onRendered: {
                if replayLanguage == nil && !recordedReading {
                    recordedReading = true
                    environment.analytics.record(.onboardingStepDemoUsed)
                }
            }
        )
    }

    private var cinematicJourney: Bool {
        if #available(iOS 18.0, *) {
            if extendedPreview { return true }
            return !AutomationContext.isActive && !AppMode.isPrivatePreview
                && firstReadingSource == nil && replayLanguage == nil && widthClass != .regular
        }
        return false
    }

    private var sequencedJourney: Bool { extendedPreview || cinematicJourney }

    private func revealWordmark() {
        guard !wordmarkVisible else { return }
        withAnimation(reducedMotion ? nil : .timingCurve(0.25, 0.46, 0.3, 1, duration: 0.70)) {
            wordmarkVisible = true
        }
        withAnimation(reducedMotion ? nil : .timingCurve(0.25, 0.46, 0.3, 1, duration: 0.70).delay(0.70)) {
            welcomeCTAVisible = true
        }
    }

    private func revealBackdrop() { backdropVisible = true }

    private func primaryTitleKey(for step: OnboardingStep) -> String {
        switch step {
        case .welcome: "la2.get_started"
        case .account: replayLanguage == nil ? "la2.sign_in" : "End preview"
        case .reminder: replayLanguage != nil ? "la2.continue" : onboardingNotificationTitle(previewNotificationStatus)
        default: "la2.continue"
        }
    }

    private var persistentPrimaryTitle: LocalizedStringKey { LocalizedStringKey(primaryTitleKey(for: step)) }

    private var primaryChoiceReady: Bool {
        switch step {
        case .intent: !intent.isEmpty
        case .source: acquisition != nil && (acquisition != .social || socialSource != nil)
        default: true
        }
    }

    private var primaryCanActivate: Bool {
        primaryChoiceReady && !transitionPending && !askingPermission
            && (step != .welcome || welcomeCTAReady)
    }

    private func requestPreviewNotifications(returning: Bool = false) async {
        guard step == .reminder, !askingPermission, !transitionPending else { return }
        let requestID = UUID()
        previewNotificationRequestID = requestID
        askingPermission = true
        let fallback = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            guard step == .reminder, previewNotificationRequestID == requestID else { return }
            previewNotificationAttemptFailed = true
        }
        defer {
            fallback.cancel()
            if previewNotificationRequestID == requestID {
                askingPermission = false
                previewNotificationRequestID = nil
            }
        }
        let session = currentLibrarySession()
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        guard step == .reminder, previewNotificationRequestID == requestID, !Task.isCancelled else { return }
        previewNotificationStatus = status

        if status == .denied {
            if !returning, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                notificationSettingsReturn = true
                openURL(url) { accepted in
                    if !accepted { notificationSettingsReturn = false }
                }
            }
            return
        }
        if onboardingNotificationsGranted(status) {
            recordOnboardingNotificationPermission(environment, session: session, refreshRegistration: true)
            move(to: .account)
            return
        }
        guard !returning else { return }
        previewNotificationAttemptFailed = false
        #if DEBUG
        if AppMode.isFunctionalLocalPreview { print("Functional preview: requesting notification permission") }
        #endif
        let granted: Bool
        if AutomationContext.isActive {
            granted =
                (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]))
                ?? false
        } else {
            granted = await environment.push.requestAuthorizationAndRegister()
        }
        guard step == .reminder, previewNotificationRequestID == requestID, !Task.isCancelled else { return }
        previewNotificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        guard step == .reminder, previewNotificationRequestID == requestID, !Task.isCancelled else { return }
        #if DEBUG
        if AppMode.isFunctionalLocalPreview {
            print(
                "Functional preview: notification permission returned granted=\(granted), status=\(previewNotificationStatus.rawValue)"
            )
        }
        #endif
        if onboardingNotificationsGranted(previewNotificationStatus) {
            recordOnboardingNotificationPermission(environment, session: session, refreshRegistration: false)
            move(to: .account)
        } else {
            previewNotificationAttemptFailed = true
        }
    }

    private var persistentPrimaryIdentifier: String {
        step == .welcome
            ? (welcomeCTAReady ? "onboarding.getStarted" : "onboarding.preparingStart")
            : step == .account && replayLanguage == nil ? "onboarding.signIn" : "onboarding.continue"
    }

    private func activatePersistentPrimary() {
        guard primaryCanActivate else { return }
        switch step {
        case .account:
            if replayLanguage != nil {
                onComplete()
            } else {
                completedCreation = nil
                environment.analytics.record(.onboardingStepAuthStarted)
                showingSignIn = true
            }
        case .reminder:
            if replayLanguage != nil { move(to: .account) } else { Task { await requestPreviewNotifications() } }
        default:
            if replayLanguage == nil && step == .welcome { environment.analytics.startOnboarding() }
            if replayLanguage == nil && step == .appearance { environment.preferences.setAppScene(scene, dark: true) }
            move(to: nextStep)
        }
    }

    @ViewBuilder private var persistentFooter: some View {
        Group {
            if !extendedPreview && step != .welcome {
                footer
            } else if step == .account && showingSignIn {
                footer
                    .transition(.opacity.combined(with: .offset(y: reducedMotion ? 0 : 12)))
            } else {
                VStack(spacing: 0) {
                    if step == .reminder && replayLanguage == nil
                        && !onboardingNotificationsGranted(previewNotificationStatus)
                        && (previewNotificationDenied || previewNotificationAttemptFailed)
                    {
                        secondary("Skip") {
                            environment.clearOnboardingNotificationGrant()
                            move(to: nextStep)
                        }
                        .accessibilityIdentifier("onboarding.notNow")
                        .padding(.bottom, Theme.Spacing.sm)
                        .transition(.opacity.combined(with: .offset(y: reducedMotion ? 0 : 8)))
                    }
                    OnboardingPrimaryButton(
                        persistentPrimaryTitle,
                        wave: OnboardingCTAWave(progress: ctaProgress, entering: ctaEntering, reduced: reducedMotion),
                        available: primaryChoiceReady,
                        appearanceAvailable: ctaAvailableVisual,
                        action: activatePersistentPrimary
                    )
                    .modifier(
                        OnboardingAuthPrimaryMorph(namespace: step == .account && !reducedMotion ? authMorph : nil)
                    )
                    .modifier(OnboardingCompletionBeat(leaving: completingAccount, index: 4))
                    .accessibilityIdentifier(persistentPrimaryIdentifier)
                    .allowsHitTesting(primaryCanActivate)
                    .disabled(!primaryChoiceReady)
                    if step == .account && replayLanguage == nil {
                        secondary("la2.guest") { finish(.onboardingCompletedGuest, audience: .guest) }
                            .accessibilityIdentifier("onboarding.guest")
                            .modifier(
                                OnboardingPageMotion(visible: accountGuestSpace && pageVisible, reduced: reducedMotion)
                            )
                            .modifier(OnboardingCompletionBeat(leaving: completingAccount, index: 5))
                            .frame(height: accountGuestSpace ? 44 : 0)
                            .padding(.top, accountGuestSpace ? Theme.Spacing.sm : 0)
                            .accessibilityHidden(!accountGuestSpace)
                            .allowsHitTesting(accountGuestSpace && !transitionPending)
                    }
                }
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.top, Theme.Spacing.xl)
                .padding(.bottom, Theme.Spacing.xl)
            }
        }
        .animation(reducedMotion ? nil : .smooth(duration: 0.38), value: step == .account)
    }

    private func edgeNavigation(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .named("hadithly.onboarding.navigation"))
            .onEnded { gesture in
                guard sequencedJourney, width > 0 else { return }
                let dx = gesture.translation.width
                guard abs(dx) > 52, abs(dx) > abs(gesture.translation.height) * 1.6 else { return }
                if step == .welcome && welcomeShelfFrame.contains(gesture.startLocation) { return }
                if step == .appearance && themeShelfFrame.contains(gesture.startLocation) { return }
                let rtl = layoutDirection == .rightToLeft
                let leading = rtl ? gesture.startLocation.x >= width - 28 : gesture.startLocation.x <= 28
                let trailing = rtl ? gesture.startLocation.x <= 28 : gesture.startLocation.x >= width - 28
                let forwardMotion = rtl ? dx > 0 : dx < 0
                if leading && !forwardMotion && stepIndex > 0 {
                    AppHaptics.impact(.soft)
                    navigateBack()
                } else if !transitionPending && trailing && forwardMotion && stepIndex < furthestStepIndex
                    && !showingSignIn && primaryChoiceReady
                {
                    AppHaptics.impact(.soft)
                    move(to: nextStep)
                }
            }
    }

    @ViewBuilder private var footer: some View {
        Group {
            switch step {
            #if DEBUG
            case .account where replayLanguage != nil:
                OnboardingPrimaryButton("End preview", action: onComplete)
            case .reminder where replayLanguage != nil:
                OnboardingPrimaryButton("la2.continue") { move(to: .account) }
            #endif
            case .account:
                if showingSignIn {
                    SignInView(
                        onAuthenticated: {
                            let captured = currentLibrarySession()
                            if !AppMode.isFunctionalLocalPreview { await environment.completeSignIn() }
                            guard !Task.isCancelled else { return }
                            guard let captured, currentLibrarySession() == captured else {
                                environment.analytics.record(.onboardingStepAuthFailed)
                                return
                            }
                            #if DEBUG
                            if AppMode.isFunctionalLocalPreview {
                                print("Functional preview auth: verified current Clerk session; starting local handoff")
                            }
                            #endif
                            finish(
                                completedCreation == true
                                    ? .onboardingCompletedAccountNew
                                    : completedCreation == false
                                        ? .onboardingCompletedAccountExisting : .onboardingCompletedAccountUnknown,
                                audience: .account(captured))
                        }, onDismiss: cancelSignIn, onCreationResult: { completedCreation = $0 },
                        onAuthenticationFailure: {
                            environment.analytics.record(.onboardingStepAuthFailed)
                        }, embeddedInNavigation: true, providersOnly: true,
                        onboardingMorphNamespace: cinematicJourney && !reducedMotion ? authMorph : nil
                    )
                    .modifier(OnboardingCompletionBeat(leaving: completingAccount, index: 5))
                    .transition(.opacity.combined(with: .offset(y: reducedMotion ? 0 : 16)))
                } else {
                    VStack(spacing: Theme.Spacing.sm) {
                        OnboardingPrimaryButton("la2.sign_in") {
                            completedCreation = nil
                            environment.analytics.record(.onboardingStepAuthStarted)
                            showingSignIn = true
                        }
                        .accessibilityIdentifier("onboarding.signIn")
                        .modifier(OnboardingCompletionBeat(leaving: completingAccount, index: 4))
                        secondary("la2.guest") { finish(.onboardingCompletedGuest, audience: .guest) }
                            .accessibilityIdentifier("onboarding.guest")
                            .modifier(OnboardingCompletionBeat(leaving: completingAccount, index: 5))
                    }
                    .transition(.opacity)
                }
            case .reminder:
                ReminderActions(busy: $askingPermission) { move(to: .account) }
            case .intent, .source:
                VStack(spacing: Theme.Spacing.sm) {
                    OnboardingPrimaryButton("la2.continue") {
                        guard primaryChoiceReady else { return }
                        move(to: nextStep)
                    }
                    .disabled(!primaryChoiceReady)
                    .accessibilityIdentifier("onboarding.continue")
                    if isProductOnboarding {
                        secondary("Not now") {
                            if step == .intent {
                                intent = []
                            } else {
                                acquisition = nil
                                socialSource = nil
                            }
                            move(to: nextStep)
                        }
                        .accessibilityIdentifier("onboarding.skipSurvey")
                    }
                }
            case .dailyGoal where isProductOnboarding:
                VStack(spacing: Theme.Spacing.sm) {
                    OnboardingPrimaryButton("la2.continue") { move(to: nextStep) }
                        .accessibilityIdentifier("onboarding.continue")
                    secondary("Not now") {
                        explicitDailyGoal = false
                        move(to: .reminder)
                    }
                    .accessibilityIdentifier("onboarding.skipGoal")
                }
            case .goal where isProductOnboarding:
                VStack(spacing: Theme.Spacing.sm) {
                    OnboardingPrimaryButton("Save") {
                        guard ReadingGoal(minutes: minutes, weekdays: readingWeekdays).isValid else { return }
                        explicitDailyGoal = true
                        move(to: nextStep)
                    }
                    .disabled(!ReadingGoal(minutes: minutes, weekdays: readingWeekdays).isValid)
                    .accessibilityIdentifier("onboarding.continue")
                    secondary("Not now") {
                        explicitDailyGoal = false
                        move(to: nextStep)
                    }
                    .accessibilityIdentifier("onboarding.skipGoal")
                }
            case .goal where extendedPreview:
                VStack(spacing: Theme.Spacing.sm) {
                    OnboardingPrimaryButton("la2.continue") {
                        move(to: nextStep)
                    }
                    .accessibilityIdentifier("onboarding.continue")
                    secondary("Not now") {
                        readingWeekdays = 0
                        move(to: nextStep)
                    }
                    .accessibilityIdentifier("onboarding.skipGoal")
                }
            default:
                let title: LocalizedStringKey = step == .welcome ? "la2.get_started" : "la2.continue"
                OnboardingPrimaryButton(title) {
                    if replayLanguage == nil && step == .welcome { environment.analytics.startOnboarding() }
                    if replayLanguage == nil && step == .appearance {
                        environment.preferences.setAppScene(scene, dark: true)
                    }
                    move(to: nextStep)
                }
                .accessibilityIdentifier(step == .welcome ? "onboarding.getStarted" : "onboarding.continue")
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.top, Theme.Spacing.xl)
        .padding(.bottom, step == .reminder || step == .account ? Theme.Spacing.sm : Theme.Spacing.xl)
    }

    private func navigateBack() {
        guard !completingAccount else { return }
        if showingSignIn {
            cancelSignIn()
            return
        }
        if transitionPending {
            if pageEntering && pageVisible { queuedBack = true }
            return
        }
        move(to: previousStep)
    }

    private func cancelSignIn() {
        guard !completingAccount else { return }
        environment.analytics.record(.onboardingStepAuthCancelled)
        showingSignIn = false
    }

    private var stepTransition: AnyTransition {
        guard !reducedMotion else { return .opacity }
        let offset: CGFloat = (layoutDirection == .rightToLeft) != movingBack ? -32 : 32
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: offset)),
            removal: .opacity.combined(with: .offset(x: -offset)))
    }

    private func move(to destination: OnboardingStep) {
        guard step != destination, !transitionPending else { return }
        if AppMode.isFunctionalLocalPreview, replayLanguage == nil, step == .goal,
            destination == nextStep, readingWeekdays != 0
        {
            explicitDailyGoal = true
        }
        if step == .reminder, previewNotificationRequestID != nil {
            previewNotificationRequestID = nil
            askingPermission = false
        }
        if sequencedJourney && (keyboardVisible || (step == .dailyGoal && goalInputEditing)) {
            if step == .dailyGoal { goalKeyboardExit = true }
            goalInputEditing = false
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            transitionPending = true
            pageTransitionTask?.cancel()
            pageTransitionTask = Task { @MainActor in
                do { try await Task.sleep(for: .milliseconds(330)) } catch { return }
                keyboardVisible = false
                transitionPending = false
                move(to: destination)
            }
            return
        }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        movingBack = (journey.firstIndex(of: destination) ?? 0) < stepIndex
        if step == .welcome && destination != .welcome { hasEnteredOnboarding = true }
        if !sequencedJourney {
            if replayLanguage == nil { previewScene = nil }
            storedStep = destination.rawValue
            return
        }
        pageTransitionTask?.cancel()
        transitionPending = true
        var reset = Transaction()
        reset.disablesAnimations = true
        let changesTitle = primaryTitleKey(for: step) != primaryTitleKey(for: destination)
        if changesTitle {
            withTransaction(reset) {
                ctaEntering = false
                ctaProgress = 0
            }
        }
        withTransaction(reset) { pageEntering = false }
        let exitDuration =
            reducedMotion ? 0.12 : OnboardingRouteTiming.total(entering: false, groups: routeGroupCount(step))
        let entryDuration =
            reducedMotion ? 0.18 : OnboardingRouteTiming.total(entering: true, groups: routeGroupCount(destination))
        if changesTitle {
            withAnimation(.easeOut(duration: reducedMotion ? 0.12 : 0.24)) { ctaProgress = 1 }
        }
        withAnimation(.linear(duration: exitDuration)) {
            pageVisible = false
            if destination == .welcome { backButtonShown = false }
            if destination != .account { accountGuestSpace = false }
        }
        pageTransitionTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(exitDuration)) } catch { return }
            withTransaction(reset) {
                if !extendedPreview && replayLanguage == nil { previewScene = nil }
                storedStep = destination.rawValue
                pageEntering = true
                goalKeyboardExit = false
                if changesTitle {
                    ctaEntering = true
                    ctaProgress = 0
                }
            }
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            if changesTitle {
                withAnimation(.easeOut(duration: reducedMotion ? 0.18 : 0.28).delay(reducedMotion ? 0 : 0.10)) {
                    ctaProgress = 1
                }
            }
            withAnimation(.linear(duration: entryDuration)) {
                pageVisible = true
                if destination != .welcome { backButtonShown = true }
                if destination == .account { accountGuestSpace = true }
                ctaAvailableVisual = primaryChoiceReady
            }
            do { try await Task.sleep(for: .seconds(entryDuration)) } catch { return }
            transitionPending = false
            if queuedBack {
                queuedBack = false
                navigateBack()
            }
        }
    }

    private func routeGroupCount(_ step: OnboardingStep) -> Int {
        switch step {
        case .welcome, .appearance, .dailyGoal, .goal, .reminder: 2
        case .language, .intent, .source, .demonstration, .account: 3
        }
    }

    private func recordStep() {
        guard replayLanguage == nil else { return }
        let bit = 1 << step.rawValue
        guard visited & bit == 0 else { return }
        visited |= bit
        switch step {
        case .welcome: environment.analytics.record(.onboardingStepWelcomeViewed)
        case .language: environment.analytics.record(.onboardingStepLanguageViewed)
        case .demonstration: environment.analytics.record(.onboardingStepDemoViewed)
        case .account: environment.analytics.record(.onboardingStepEntryViewed)
        case .appearance: environment.analytics.record(.onboardingStepOrderedAppearance)
        case .intent: environment.analytics.record(.onboardingStepOrderedIntent)
        case .source: environment.analytics.record(.onboardingStepOrderedSource)
        case .dailyGoal: environment.analytics.record(.onboardingStepOrderedDailyGoal)
        case .goal: environment.analytics.record(.onboardingStepOrderedWeeklyGoal)
        case .reminder: environment.analytics.record(.onboardingStepOrderedReminder)
        }
        if step != .welcome { environment.analytics.startOnboarding() }
    }

    private func finish(_ metric: AnalyticsMetric, audience: AutomaticTranslationAudience) {
        guard !completingAccount else { return }
        // First make the sequence non-interruptible. Do not change footer heights,
        // selection, scenery or account controls during the reverse reveal.
        pageTransitionTask?.cancel()
        transitionPending = true
        pageEntering = false
        queuedBack = false
        audioFinished = true
        completingAccount = true
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)

        completionTask = Task { @MainActor in
            let exit =
                reducedMotion
                ? 0.12
                : OnboardingRouteTiming.total(
                    entering: false, groups: OnboardingCompletionBeat.groups)
            do { try await Task.sleep(for: .seconds(exit)) } catch { return }

            // The visual delay must not finish a different account after a
            // concurrent sign-out/session change.
            if case .account(let captured) = audience, currentLibrarySession() != captured {
                environment.analytics.record(.onboardingStepAuthFailed)
                completingAccount = false
                transitionPending = false
                audioFinished = false
                completionTask = nil
                return
            }
            // Keep the exact account/guest transaction on the existing completion
            // path. Root retains this already-hidden account view only for scenery.
            if replayLanguage == nil, AppMode.isFunctionalLocalPreview || isProductOnboarding, explicitDailyGoal {
                let goal = ReadingGoal(minutes: minutes, weekdays: readingWeekdays)
                if !goal.isValid || environment.commitOnboardingGoal(goal, audience: audience) {
                    explicitDailyGoal = false
                }
            }
            environment.analytics.completeOnboarding(metric)
            storedStep = 0
            visited = 0
            languageRequestSession = ""
            if isProductOnboarding {
                localIntentCodes = ""
                localAcquisition = ""
                localSocialSource = ""
            }
            completionTask = nil
            onComplete()
            if AppMode.isFunctionalLocalPreview, case .account(let captured) = audience {
                // The verified session owns the device-local reading goal first;
                // only then proceed with the same captured-account backend sync.
                environment.scheduleLocalSignInSync(for: captured)
            }
        }
    }
}

enum OnboardingRouteTiming {
    static let exitDuration = 0.28
    static let exitStagger = 0.065
    static let entryDuration = 0.36
    static let entryStagger = 0.085

    static func total(entering: Bool, groups: Int) -> Double {
        let interval = entering ? entryStagger : exitStagger
        return (entering ? entryDuration : exitDuration) + Double(max(0, groups - 1)) * interval
    }

    static func animation(entering: Bool, index: Int, count: Int) -> Animation {
        let order = entering ? index : count - 1 - index
        let interval = entering ? entryStagger : exitStagger
        return .timingCurve(0.25, 0.46, 0.3, 1, duration: entering ? entryDuration : exitDuration)
            .delay(Double(max(0, order)) * interval)
    }
}

private struct OnboardingCompletionBeat: ViewModifier {
    static let groups = 6
    let leaving: Bool
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        content
            .opacity(leaving ? 0 : 1)
            .offset(y: leaving && !reduced ? 12 : 0)
            .blur(radius: leaving && !reduced ? 5 : 0)
            .animation(
                reduced
                    ? .easeOut(duration: 0.12)
                    : OnboardingRouteTiming.animation(
                        entering: !leaving, index: index, count: Self.groups), value: leaving
            )
            .allowsHitTesting(!leaving)
            .accessibilityHidden(leaving)
    }
}

private struct OnboardingPageProgressKey: EnvironmentKey {
    static let defaultValue: Double? = nil
}

extension EnvironmentValues {
    var onboardingPageProgress: Double? {
        get { self[OnboardingPageProgressKey.self] }
        set { self[OnboardingPageProgressKey.self] = newValue }
    }
}

struct OnboardingStagger: ViewModifier {
    let index: Int
    let count: Int
    @Environment(\.onboardingPageProgress) private var progress
    @Environment(\.accessibilityReduceMotion) private var reduced

    @ViewBuilder func body(content: Content) -> some View {
        if let progress {
            let visible = progress > 0.5
            content
                .opacity(visible ? 1 : 0)
                .offset(y: visible || reduced ? 0 : 12)
                .blur(radius: visible || reduced ? 0 : 5)
                .animation(
                    reduced
                        ? .easeOut(duration: visible ? 0.18 : 0.12)
                        : OnboardingRouteTiming.animation(entering: visible, index: index, count: count),
                    value: visible)
        } else {
            content
        }
    }
}

private struct OnboardingElementReveal: AnimatableModifier {
    var progress: Double
    let reduced: Bool
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let local = min(1, max(0, progress))
        let eased = reduced ? local : 1 - pow(1 - local, 2.1)
        return
            content
            .opacity(eased)
            .offset(y: reduced ? 0 : 12 * (1 - eased))
            .blur(radius: reduced ? 0 : 5 * (1 - eased))
    }
}

private struct OnboardingPageMotion: ViewModifier {
    let visible: Bool
    let reduced: Bool
    var sequenced = false

    @ViewBuilder func body(content: Content) -> some View {
        if sequenced {
            content
        } else {
            content.modifier(
                OnboardingElementReveal(
                    progress: visible ? 1 : 0, reduced: reduced))
        }
    }
}

private struct OnboardingBackButton: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    let closing: Bool
    let action: () -> Void

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
        Group {
            if #available(iOS 26.0, *) {
                button.buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
            } else {
                button.buttonStyle(.bordered).buttonBorderShape(.circle).controlSize(.large)
            }
        }
        .accessibilityLabel(closing ? LocalizedStringKey("Close") : "la2.back")
        .accessibilityIdentifier(closing ? "signin.close" : "onboarding.back")
    }

    private var button: some View {
        Button {
            AppHaptics.impact(.soft)
            action()
        } label: {
            Image(systemName: closing ? "xmark" : "chevron.backward")
                .font(.body.weight(.semibold))
                .frame(width: 20, height: 20)
        }
    }
}

@MainActor private func secondary(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
    Button {
        AppHaptics.impact(.soft)
        action()
    } label: {
        Text(title)
            .appFont(.body, weight: .medium)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
}

struct OnboardingCTAWave: AnimatableModifier {
    var progress: Double
    let entering: Bool
    let reduced: Bool

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let hidden = entering ? 1 - progress : progress
        let feather = 0.15
        let edge = progress * (1 + 2 * feather) - feather
        let a = min(1, max(0, edge - feather))
        let b = min(1, max(0, edge + feather))
        return
            content
            .padding(10)
            .opacity(reduced ? 1 - hidden : (hidden >= 1 ? 0 : 1))
            .offset(y: reduced ? 0 : 6 * hidden)
            .blur(radius: reduced ? 0 : 3.5 * hidden)
            .mask {
                if reduced {
                    Color.white
                } else {
                    LinearGradient(
                        stops: [
                            .init(color: entering ? .white : .clear, location: 0),
                            .init(color: entering ? .white : .clear, location: a),
                            .init(color: entering ? .clear : .white, location: b),
                            .init(color: entering ? .clear : .white, location: 1),
                        ], startPoint: UnitPoint(x: 0, y: 0.5), endPoint: UnitPoint(x: 1, y: 0.5))
                }
            }
            .padding(-10)
    }
}

private struct OnboardingAuthPrimaryMorph: ViewModifier {
    let namespace: Namespace.ID?
    @ViewBuilder func body(content: Content) -> some View {
        if let namespace {
            content.matchedGeometryEffect(id: "onboarding.auth.primary", in: namespace)
        } else {
            content
        }
    }
}

struct OnboardingPrimaryButton: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    @Environment(\.readerPalette) private var palette
    let title: LocalizedStringKey
    var wave: OnboardingCTAWave?
    var available: Bool
    var appearanceAvailable: Bool?
    var busy: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    init(
        _ title: LocalizedStringKey, wave: OnboardingCTAWave? = nil, available: Bool = true,
        appearanceAvailable: Bool? = nil, busy: Bool = false, action: @escaping () -> Void
    ) {
        self.title = title
        self.wave = wave
        self.available = available
        self.appearanceAvailable = appearanceAvailable
        self.busy = busy
        self.action = action
    }

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    private func activate() {
        guard available, !busy else { return }
        AppHaptics.impact(.soft)
        action()
    }

    @ViewBuilder
    var livePreviewContent: some View {
        if #available(iOS 26.0, *) {
            Button(action: activate) {
                ZStack {
                    Text(title).appFont(.headline)
                        .modifier(wave ?? OnboardingCTAWave(progress: 1, entering: true, reduced: true))
                        .opacity(busy ? 0 : 1)
                    if busy { ProgressView().tint(palette.onInteractive) }
                }
                .frame(maxWidth: .infinity, minHeight: 39)
                .padding(.vertical, 9)
                .foregroundStyle((appearanceAvailable ?? available) ? palette.onInteractive : palette.textSecondary)
                .background {
                    Capsule().fill(palette.interactive.opacity(0.22))
                    Capsule().fill(palette.interactive.opacity(0.94))
                        .opacity((appearanceAvailable ?? available) ? 1 : 0)
                }
                .glassEffect(.regular.interactive(), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .animation(reducedMotion ? nil : .easeInOut(duration: 0.28), value: appearanceAvailable ?? available)
            .accessibilityLabel(Text(title))
            .disabled(!available || busy)
        } else {
            Button(action: activate) {
                ZStack {
                    Text(title).appFont(.headline)
                        .modifier(wave ?? OnboardingCTAWave(progress: 1, entering: true, reduced: true))
                        .opacity(busy ? 0 : 1)
                    if busy { ProgressView().tint(palette.onInteractive) }
                }
                .frame(maxWidth: .infinity, minHeight: 39)
                .padding(.vertical, 9)
                .foregroundStyle((appearanceAvailable ?? available) ? palette.onInteractive : palette.textSecondary)
                .background {
                    Capsule().fill(palette.interactive.opacity(0.22))
                    Capsule().fill(palette.interactive.opacity(0.94))
                        .opacity((appearanceAvailable ?? available) ? 1 : 0)
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!available || busy)
            .animation(reducedMotion ? nil : .easeInOut(duration: 0.28), value: appearanceAvailable ?? available)
            .accessibilityLabel(Text(title))
        }
    }
}

// The scroll surface extends under both controls, but the resting content
// stays clear of them. Fading only the scrolling layer keeps glass interactive.
private struct FeatheredScroll<Content: View>: View {
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        GeometryReader { viewport in
            let overlap = min(40, viewport.size.height / 5)
            ScrollView {
                content(viewport.size.height)
                    .padding(.vertical, overlap)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .frame(height: viewport.size.height + overlap * 2)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: overlap + 12)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: overlap + 12)
                }
            }
            .offset(y: -overlap)
        }
    }
}

private struct OnboardingPage<Content: View>: View {
    var staggerChildren = true
    @ViewBuilder let content: () -> Content

    var body: some View {
        FeatheredScroll { viewport in
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                if #available(iOS 18.0, *), staggerChildren {
                    Group(subviews: content()) { subviews in
                        ForEach(Array(subviews.enumerated()), id: \.element.id) { index, subview in
                            subview.modifier(OnboardingStagger(index: index, count: subviews.count))
                        }
                    }
                } else {
                    content()
                }
            }
            .padding(.vertical, Theme.Spacing.lg)
            .frame(maxWidth: .infinity, minHeight: viewport, alignment: .topLeading)
            .padding(.horizontal, Theme.Spacing.xl)
            .frame(maxWidth: ReadingStage.column)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct OnboardingMidpoint: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    fileprivate var onboardingMidpoint: CGFloat? {
        get { self[OnboardingMidpoint.self] }
        set { self[OnboardingMidpoint.self] = newValue }
    }
}

// The title can wrap, and the footer can have one or two actions. Neither
// moves a short card off the physical viewport's midpoint.
private struct CenteredOnboardingPage<Card: View>: View {
    let title: LocalizedStringKey
    let identifier: String
    var keyboardCompact = false
    @ViewBuilder let card: () -> Card
    @Environment(\.onboardingMidpoint) private var midpoint
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { page in
            let target = midpoint.map { $0 - page.frame(in: .global).minY } ?? page.size.height / 2
            FeatheredScroll { height in
                CenteredCardLayout(midpoint: target, viewport: height, keyboardCompact: keyboardCompact) {
                    Text(title)
                        .appFont(.largeTitle, weight: .bold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier(identifier + ".title")
                        .modifier(OnboardingStagger(index: 0, count: 2))
                    card()
                        .environment(\.onboardingIllustrationHeight, height - 82)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("onboarding.centerPanel")
                        .modifier(OnboardingStagger(index: 1, count: 2))
                }
                .padding(.horizontal, Theme.Spacing.xl)
                .frame(maxWidth: ReadingStage.column)
                .frame(maxWidth: .infinity)
            }
            // Keep the compact card stationary above the keyboard. Large text or
            // an unusually short viewport can still scroll to reach its controls.
            .scrollDisabled(keyboardCompact && !typeSize.isAccessibilitySize && page.size.height > 246)
            .animation(reducedMotion ? nil : .easeOut(duration: 0.24), value: keyboardCompact)
            .scrollDismissesKeyboard(keyboardCompact ? .never : .automatic)
        }
    }
}

private struct CenteredCardLayout: Layout {
    let midpoint: CGFloat
    let viewport: CGFloat
    var keyboardCompact = false

    private func position(width: CGFloat, subviews: Subviews) -> (top: CGFloat, height: CGFloat) {
        let proposal = ProposedViewSize(width: width, height: nil)
        let heading = subviews[0].sizeThatFits(proposal).height
        let card = subviews[1].sizeThatFits(proposal).height
        // Long readings and large text become normal scroll content below the title.
        let minimumTop = heading + Theme.Spacing.lg + (keyboardCompact ? Theme.Spacing.md : Theme.Spacing.xl)
        let top = keyboardCompact ? minimumTop : max(minimumTop, midpoint - card / 2)
        return (top, max(viewport, top + card + Theme.Spacing.lg))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGSize(width: width, height: position(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let top = position(width: bounds.width, subviews: subviews).top
        let size = ProposedViewSize(width: bounds.width, height: nil)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY + Theme.Spacing.lg), proposal: size)
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + top), proposal: size)
    }
}

struct AccountShelfArt: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
        ZStack {
            ForEach([2, 3, 1], id: \.self) { position in
                let side: CGFloat = position == 1 ? 0 : (position == 2 ? -1 : 1)
                CollectionCover(position: position)
                    .frame(width: 114, height: 173)
                    .scaleEffect(side == 0 ? 1 : 0.87)
                    .offset(x: side * (expanded && !reducedMotion ? 64 : 82), y: side == 0 ? -4 : 8)
            }
        }
        .frame(maxWidth: 300, minHeight: 196, maxHeight: 196)
        .accessibilityHidden(true)
    }
}

private struct OnboardingAppearance: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    @Binding var selection: ReaderPreset
    var onShelfFrameChanged: (CGRect) -> Void = { _ in }

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
        CenteredOnboardingPage(title: "Choose a theme", identifier: "onboarding.appearance") {
            ScenicThemePicker(selection: $selection)
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named("hadithly.onboarding.navigation"))
                } action: {
                    onShelfFrameChanged($0)
                }
                .padding(.horizontal, -Theme.Spacing.xl)
        }
    }
}

struct ScenicThemePicker: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    @Binding var selection: ReaderPreset
    @State private var centered: ReaderPreset?
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.readerPalette) private var palette
    @ScaledMetric(relativeTo: .headline) private var labelHeight: CGFloat = 44

    private let identifierPrefix: String
    private let compact: Bool

    init(selection: Binding<ReaderPreset>, identifierPrefix: String = "onboarding.theme", compact: Bool = false) {
        self.identifierPrefix = identifierPrefix
        self.compact = compact
        _selection = selection
        _centered = State(initialValue: selection.wrappedValue)
    }

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
        GeometryReader { viewport in
            let width = compact ? min(100, viewport.size.width * 0.27) : min(166, viewport.size.width * 0.44)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(ReaderPreset.allCases, id: \.self) { preset in
                            Button {
                                withAnimation(reducedMotion ? nil : .smooth(duration: 0.36)) {
                                    centered = preset
                                }
                                selection = preset
                            } label: {
                                preview(preset, width: width)
                            }
                            .buttonStyle(.plain)
                            .id(preset)
                            .accessibilityLabel(Text(LocalizedStringKey(preset.sceneName)))
                            .accessibilityAddTraits(preset == selection ? .isSelected : [])
                            .accessibilityIdentifier("\(identifierPrefix).\(preset.rawValue)")
                            .scrollTransition(.interactive, axis: .horizontal) { [reducedMotion] content, phase in
                                content
                                    .scaleEffect(reducedMotion || phase.isIdentity ? 1 : 0.83)
                                    .opacity(phase.isIdentity ? 1 : 0.77)
                            }
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, max(0, (viewport.size.width - width) / 2), for: .scrollContent)
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                .scrollPosition(id: $centered, anchor: .center)
                .modifier(ScenicSelection(selection: $selection, centered: $centered))
                .onAppear {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        centered = selection
                        proxy.scrollTo(selection, anchor: .center)
                    }
                }
                .onChange(of: selection) { _, next in
                    if next != centered { centered = next }
                }
                .appSelectionFeedback(trigger: selection)
            }
        }
        .frame(height: (compact ? 82 : 212) + labelHeight)
    }

    private func preview(_ preset: ReaderPreset, width: CGFloat) -> some View {
        let selected = preset == selection
        let shape = RoundedRectangle(cornerRadius: compact ? 19 : 27, style: .continuous)
        return VStack(spacing: 8) {
            Image(preset.sceneAsset)
                .resizable().scaledToFill()
                .frame(width: width - 10, height: compact ? 64 : 194)
                .clipShape(RoundedRectangle(cornerRadius: compact ? 14 : 22, style: .continuous))
                .padding(5)
                .modifier(OnboardingInteractiveGlass(shape: shape, selected: selected))
                .overlay {
                    shape.strokeBorder(palette.interactive.opacity(selected ? 0.68 : 0), lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
                .animation(reducedMotion ? nil : .easeOut(duration: 0.22), value: selected)
            Text(LocalizedStringKey(preset.sceneName))
                .appFont(compact ? .caption : .headline)
                .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                .animation(reducedMotion ? nil : .easeOut(duration: 0.22), value: selected)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(width: width, height: labelHeight)
        }
        .contentShape(Rectangle())
    }
}

private struct ScenicSelection: ViewModifier {
    @Binding var selection: ReaderPreset
    @Binding var centered: ReaderPreset?
    @State private var userScrolling = false

    func body(content: Content) -> some View {
        let scenes = ReaderPreset.allCases
        let index = scenes.firstIndex(of: selection) ?? 0
        let anchor = UnitPoint(x: CGFloat(index) / CGFloat(max(1, scenes.count - 1)), y: 0.5)
        if #available(iOS 18.0, *) {
            content
                .defaultScrollAnchor(anchor, for: .initialOffset)
                .onScrollPhaseChange { _, phase in
                    if phase == .interacting {
                        userScrolling = true
                    } else if phase == .idle, userScrolling {
                        userScrolling = false
                        if let centered, centered != selection { selection = centered }
                    }
                }
        } else {
            content
                .defaultScrollAnchor(anchor)
                .onChange(of: centered) { _, next in
                    if let next, next != selection { selection = next }
                }
        }
    }
}

extension AnyTransition {
    fileprivate static var scenicWave: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: ScenicWave(progress: 0), identity: ScenicWave(progress: 1)),
            removal: .opacity.animation(.linear(duration: 0.12).delay(0.45))
        )
    }
}

private struct ScenicWave: AnimatableModifier {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(1 + 0.026 * sin(progress * .pi * 3) * (1 - progress))
            .mask {
                GeometryReader { frame in
                    let edge = hypot(frame.size.width, frame.size.height) * 0.53
                    let front = progress * (edge + 150)
                    RadialGradient(
                        colors: [.black, .black.opacity(0.95), .clear],
                        center: .center, startRadius: max(0, front - 150), endRadius: max(1, front)
                    )
                    .opacity(min(1, progress * 16))
                }
            }
    }
}

private enum OnboardingIntent: String, CaseIterable {
    case habit, understanding, collections, search

    var title: LocalizedStringKey {
        switch self {
        case .habit: "Read every day"
        case .understanding: "Learn the Sunnah"
        case .collections: "Study a collection"
        case .search: "Find a specific hadith"
        }
    }

    var symbol: String {
        switch self {
        case .habit: "calendar"
        case .understanding: "book.pages"
        case .collections: "books.vertical"
        case .search: "magnifyingglass"
        }
    }
}

private enum OnboardingAcquisition: String, CaseIterable {
    case store, social, search, ai, recommendation, other

    var title: LocalizedStringKey {
        switch self {
        case .store: "App Store"
        case .social: "Social media"
        case .search: "Web search"
        case .ai: "AI recommendation"
        case .recommendation: "Friends"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .store: "ReferralAppStore"
        case .social: "person.2.crop.square.stack.fill"
        case .search: "globe"
        case .ai: "brain.head.profile"
        case .recommendation: "person.2.fill"
        case .other: "ellipsis"
        }
    }
}

private struct OnboardingIntentPage: View {
    @Binding var selection: Set<OnboardingIntent>
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        OnboardingPage(staggerChildren: false) {
            Text("How do you want to use Hadithly?")
                .appFont(.largeTitle, weight: .bold)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("onboarding.intent.title")
                .modifier(OnboardingStagger(index: 0, count: 3))
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: Theme.Spacing.md),
                    count: typeSize.isAccessibilitySize ? 1 : 2
                ), spacing: Theme.Spacing.md
            ) {
                ForEach(Array(OnboardingIntent.allCases.enumerated()), id: \.element) { index, option in
                    let selected = selection.contains(option)
                    OnboardingChoice(title: option.title, symbol: option.symbol, selected: selected, square: true) {
                        if selected { selection.remove(option) } else { selection.insert(option) }
                    }
                    .accessibilityIdentifier("onboarding.intent.\(option.rawValue)")
                    .modifier(OnboardingStagger(index: index < 2 ? 1 : 2, count: 3))
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private enum OnboardingSocialSource: String, CaseIterable {
    case tiktok, instagram, x, threads, youtube, facebook, other

    var title: LocalizedStringKey {
        switch self {
        case .tiktok: "TikTok"
        case .instagram: "Instagram"
        case .x: "X"
        case .threads: "Threads"
        case .youtube: "YouTube"
        case .facebook: "Facebook"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .tiktok: "ReferralTiktok"
        case .instagram: "ReferralInstagram"
        case .x: "ReferralX"
        case .threads: "ReferralThreads"
        case .youtube: "ReferralYoutube"
        case .facebook: "ReferralFacebook"
        case .other: "ellipsis"
        }
    }
}

private struct OnboardingAcquisitionPage: View {
    @Binding var selection: OnboardingAcquisition?
    @Binding var socialSource: OnboardingSocialSource?
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var displayedSocial = false
    @State private var reservedSocialSpace = false
    @State private var backVisible = false
    @State private var contentsVisible = true
    @State private var switching = false
    @State private var initialized = false
    @State private var panelTask: Task<Void, Never>?

    private var rowCount: Int {
        reservedSocialSpace ? OnboardingSocialSource.allCases.count : OnboardingAcquisition.allCases.count
    }

    var body: some View {
        OnboardingPage(staggerChildren: false) {
            Text(displayedSocial ? "Which social media?" : "Where did you discover Hadithly?")
                .appFont(.largeTitle, weight: .bold)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("onboarding.source.title")
                .modifier(OnboardingElementReveal(progress: contentsVisible ? 1 : 0, reduced: reducedMotion))
                .modifier(OnboardingStagger(index: 0, count: 3))
                .padding(.bottom, Theme.Spacing.md)
            VStack(spacing: Theme.Spacing.md) {
                HStack {
                    Button {
                        showSocial(false)
                    } label: {
                        Label("Social media", systemImage: "chevron.backward")
                            .appFont(.subheadline, weight: .medium)
                            .padding(.horizontal, Theme.Spacing.md)
                            .frame(minHeight: 44)
                            .modifier(OnboardingInteractiveGlass(shape: Capsule(), selected: false))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(OnboardingChoicePressStyle())
                    .modifier(OnboardingElementReveal(progress: backVisible ? 1 : 0, reduced: reducedMotion))
                    .allowsHitTesting(backVisible && !switching)
                    .accessibilityHidden(!backVisible)
                    .accessibilityIdentifier("onboarding.social.back")
                    Spacer()
                }
                .frame(height: reservedSocialSpace ? 44 : 0)
                .padding(.bottom, reservedSocialSpace ? 0 : -Theme.Spacing.md)
                .allowsHitTesting(reservedSocialSpace)
                .modifier(OnboardingStagger(index: 1, count: 3))
                ForEach(0..<rowCount, id: \.self) { index in
                    referralRow(at: index)
                        .modifier(OnboardingStagger(index: index < (rowCount + 1) / 2 ? 1 : 2, count: 3))
                }
            }
            .allowsHitTesting(!switching)
            .accessibilityHidden(switching)
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            displayedSocial = selection == .social
            reservedSocialSpace = displayedSocial
            backVisible = displayedSocial
        }
        .onDisappear { panelTask?.cancel() }
    }

    private func referralRow(at index: Int) -> some View {
        let social = displayedSocial ? OnboardingSocialSource.allCases[index] : nil
        let source =
            !displayedSocial && index < OnboardingAcquisition.allCases.count
            ? OnboardingAcquisition.allCases[index] : nil
        let active = social != nil || source != nil
        return OnboardingChoice(
            title: social?.title ?? source?.title ?? "",
            symbol: social?.symbol ?? source?.symbol ?? "ellipsis",
            selected: social.map { socialSource == $0 } ?? source.map { selection == $0 } ?? false,
            brand: (social != nil && social != .other) || source == .store,
            contentsVisible: contentsVisible && active
        ) {
            if let social {
                socialSource = social
            } else if let source {
                if source == .social {
                    showSocial(true)
                } else {
                    selection = source
                    socialSource = nil
                }
            }
        }
        .accessibilityIdentifier(
            social.map { "onboarding.social.\($0.rawValue)" }
                ?? source.map { "onboarding.source.\($0.rawValue)" } ?? "onboarding.source.placeholder"
        )
        .accessibilityHidden(!active)
    }

    private func showSocial(_ show: Bool) {
        guard !switching, displayedSocial != show else { return }
        AppHaptics.impact(.soft)
        selection = show ? .social : nil
        socialSource = nil
        if reducedMotion {
            displayedSocial = show
            reservedSocialSpace = show
            backVisible = show
            return
        }
        switching = true
        panelTask?.cancel()
        panelTask = Task { @MainActor in
            do {
                if show {
                    withAnimation(.smooth(duration: 0.25)) { reservedSocialSpace = true }
                    try await Task.sleep(for: .milliseconds(230))
                } else {
                    withAnimation(.easeOut(duration: 0.16)) { backVisible = false }
                    try await Task.sleep(for: .milliseconds(135))
                }
                withAnimation(.easeIn(duration: 0.17)) { contentsVisible = false }
                try await Task.sleep(for: .milliseconds(170))
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    displayedSocial = show
                }
                if !show {
                    withAnimation(.smooth(duration: 0.25)) { reservedSocialSpace = false }
                }
                withAnimation(.easeOut(duration: 0.24)) { contentsVisible = true }
                try await Task.sleep(for: .milliseconds(190))
                if show { withAnimation(.easeOut(duration: 0.22)) { backVisible = true } }
                switching = false
            } catch {
                switching = false
            }
        }
    }
}

private struct OnboardingChoice: View {
    let title: LocalizedStringKey
    let symbol: String
    let selected: Bool
    var square = false
    var brand = false
    var contentsVisible = true
    let action: () -> Void
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var tile: Bool { square && !typeSize.isAccessibilitySize }

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24), action)
        } label: {
            Group {
                if tile {
                    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                        Spacer(minLength: 0)
                        titleLabel
                            .appFont(.headline, weight: .semibold)
                    }
                    .padding(Theme.Spacing.lg)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .aspectRatio(1, contentMode: .fit)
                } else {
                    HStack(spacing: Theme.Spacing.md) {
                        titleLabel.appFont(.headline, weight: .medium)
                        Spacer(minLength: Theme.Spacing.xs)
                    }
                    .padding(Theme.Spacing.lg)
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                }
            }
            .foregroundStyle(palette.textPrimary)
            .background {
                GeometryReader { geometry in
                    engraving
                        .opacity(contentsVisible ? 1 : 0)
                        .frame(
                            width: geometry.size.width, height: geometry.size.height,
                            alignment: tile ? .topTrailing : .trailing
                        )
                        .clipShape(Theme.Shape.panel)
                }
            }
            .modifier(OnboardingInteractiveGlass(shape: Theme.Shape.panel, selected: selected))
            .contentShape(Theme.Shape.panel)
        }
        .buttonStyle(OnboardingChoicePressStyle())
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .appSelectionFeedback(trigger: selected)
    }

    private var titleLabel: some View {
        Text(title)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(OnboardingElementReveal(progress: contentsVisible ? 1 : 0, reduced: reduceMotion))
    }

    private var engraving: some View {
        let size: CGFloat = tile ? 114 : brand ? 58 : 76
        let icon = brand ? Image(symbol).renderingMode(.template) : Image(systemName: symbol)
        return
            icon
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size, alignment: .center)
            .foregroundStyle(palette.textPrimary.opacity(selected ? 0.46 : 0.19))
            .shadow(color: palette.textPrimary.opacity(selected ? 0.19 : 0.07), radius: 0.3, x: 0, y: -1)
            .shadow(color: palette.background.opacity(0.40), radius: 1.5, x: 1, y: 1)
            .offset(x: tile ? 18 : 13, y: tile ? -16 : 0)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: selected)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct OnboardingInteractiveGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let selected: Bool
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content.background(shape.fill(selected ? palette.interactiveSoft : palette.surfaceElevated))
                .overlay(
                    shape.strokeBorder(
                        selected ? palette.interactive : palette.divider, lineWidth: selected ? 1.5 : 0.5))
        } else if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.tint(palette.surface.opacity(selected ? 0.20 : 0.12)).interactive(), in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(
                        selected ? palette.interactive : palette.divider, lineWidth: selected ? 1.5 : 0.5))
        }
    }
}

struct OnboardingGoalGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let selected: Bool
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(shape.fill(selected ? .white : palette.surfaceElevated))
        } else if #available(iOS 26.0, *) {
            content
                .background { shape.fill(.white).opacity(selected ? 0.96 : 0) }
                .glassEffect(
                    .regular.tint(selected ? .white.opacity(0.14) : palette.surface.opacity(0.12)).interactive(),
                    in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .background { shape.fill(.white).opacity(selected ? 1 : 0) }
                .overlay(shape.strokeBorder(palette.divider, lineWidth: 0.5))
        }
    }
}

private struct OnboardingChoicePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26.0, *) {
            configuration.label
        } else {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
                .opacity(configuration.isPressed ? 0.88 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: configuration.isPressed)
        }
    }
}

/// One player for the whole post-welcome journey. A new queue is only made
/// when the landscape changes; the static backdrop stays available until
/// the video layer has decoded its first frame.
private struct OnboardingAnimatedBackdrop: View {
    let scene: ReaderPreset
    let visible: Bool
    let audioEnabled: Bool
    @StateObject private var playback = OnboardingMovie()
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var interrupted = false
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.accessibilityReduceTransparency) private var reducedTransparency
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("scenery.app.image") private var showsImage = true
    @AppStorage("scenery.app.dim") private var dim = 0.0

    private struct PlaybackKey: Equatable {
        let scene: ReaderPreset
        let enabled: Bool
    }

    private var enabled: Bool {
        !reducedMotion && !reducedTransparency && !lowPower && showsImage && !AppMode.isPrivatePreview
    }
    private var active: Bool { enabled && visible && scenePhase == .active && !interrupted }

    var body: some View {
        ZStack {
            WadiRumBackdrop(theme: .dark, scene: scene)
            if enabled {
                ForEach(playback.layers) { layer in
                    let layerPalette = ReaderPalette.resolved(layer.scene, dark: true)
                    OnboardingMovieSurface(player: layer.player) { ready in
                        playback.setReady(ready, for: layer.player)
                    }
                    .overlay {
                        layerPalette.background.opacity(min(1, max(0, dim)))
                        LinearGradient(
                            stops: [
                                .init(color: layerPalette.background.opacity(0.40), location: 0),
                                .init(color: layerPalette.background.opacity(0.14), location: 0.44),
                                .init(color: layerPalette.background.opacity(0.90), location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                    }
                    .opacity(layer.player === playback.player ? (playback.ready ? 1 : 0) : 1)
                    .animation(reducedMotion ? nil : .easeInOut(duration: 0.48), value: playback.ready)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: PlaybackKey(scene: scene, enabled: enabled)) {
            if enabled {
                playback.configure(scene)
                playback.setActive(active, sound: audioEnabled)
            } else {
                playback.setActive(false, sound: false)
            }
        }
        .onChange(of: active) { _, value in
            playback.setActive(value, sound: audioEnabled)
        }
        .onChange(of: audioEnabled) { _, value in
            playback.setActive(active, sound: value)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                let kind = AVAudioSession.InterruptionType(rawValue: raw)
            else { return }
            switch kind {
            case .began: interrupted = true
            case .ended:
                let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                if AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) { interrupted = false }
            @unknown default: break
            }
        }
        .onDisappear { playback.end() }
    }
}

/// Bundle-only in distributed builds. The owner's staged media can override
/// packaged assets only in explicitly compiled local preview builds.
enum OnboardingMediaResource {
    static func movieName(for scene: ReaderPreset) -> String {
        switch scene {
        case .original: "WadiRum"
        case .paper: "ErgChebbi"
        case .quiet: "AlAhsa"
        case .classic: "Petra"
        case .bold: "Sinai"
        case .serene: "Musandam"
        }
    }

    static func url(name: String, extension ext: String, subdirectory: String? = nil) -> URL? {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        if AppMode.isFunctionalLocalPreview || AutomationContext.isActive,
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        {
            let override = documents.appendingPathComponent("LivePreviewMedia", isDirectory: true)
                .appendingPathComponent(name).appendingPathExtension(ext)
            if FileManager.default.fileExists(atPath: override.path) { return override }
        }
        #endif
        return Bundle.main.url(forResource: name, withExtension: ext, subdirectory: subdirectory)
    }
}

@MainActor
private final class OnboardingMovie: ObservableObject {
    struct MovieLayer: Identifiable {
        let player: AVQueuePlayer
        let scene: ReaderPreset
        var id: ObjectIdentifier { ObjectIdentifier(player) }
    }

    @Published private(set) var player: AVQueuePlayer?
    @Published private(set) var previous: MovieLayer?
    @Published private(set) var ready = false
    private var looper: AVPlayerLooper?
    private var previousLooper: AVPlayerLooper?
    private var landscape: ReaderPreset?
    private var retirement: Task<Void, Never>?
    var layers: [MovieLayer] {
        var result = previous.map { [$0] } ?? []
        if let player, let landscape { result.append(MovieLayer(player: player, scene: landscape)) }
        return result
    }
    private let audio = WelcomeAmbientAudio()
    private var preparedAudio = false

    func configure(_ scene: ReaderPreset) {
        guard landscape != scene || player == nil else { return }
        let name = OnboardingMediaResource.movieName(for: scene)
        if !preparedAudio {
            preparedAudio = true
            if let url = OnboardingMediaResource.url(name: "hadithly-ambiment", extension: "m4a") {
                audio.prepare(url: url)
            }
        }
        guard let url = OnboardingMediaResource.url(name: name, extension: "mp4", subdirectory: "onboarding-media")
        else {
            player?.pause()
            looper?.disableLooping()
            player = nil
            previous = nil
            looper = nil
            previousLooper = nil
            landscape = scene
            ready = false
            return
        }
        retirement?.cancel()
        if ready, let player, let landscape {
            previousLooper?.disableLooping()
            previous?.player.pause()
            previous = MovieLayer(player: player, scene: landscape)
            previousLooper = looper
        } else {
            player?.pause()
            looper?.disableLooping()
        }
        looper = nil
        ready = false
        let queue = AVQueuePlayer()
        queue.isMuted = true
        looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
        landscape = scene
        player = queue
        NSLog("Hadithly onboarding movie: configured %@", name)
    }

    func setActive(_ active: Bool, sound: Bool) {
        if active {
            player?.play()
            if sound { audio.play(fadeDuration: 1.95) } else { audio.fadeOut() }
        } else {
            player?.pause()
            previous?.player.pause()
            audio.pause()
        }
    }

    func end() {
        player?.pause()
        previous?.player.pause()
        audio.fadeOut()
    }

    func setReady(_ value: Bool, for source: AVQueuePlayer) {
        guard player === source, ready != value else { return }
        ready = value
        if value {
            NSLog("Hadithly onboarding movie: first frame ready")
            retirement?.cancel()
            retirement = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(530)) } catch { return }
                guard let self, self.player === source, self.ready else { return }
                self.previous?.player.pause()
                self.previousLooper?.disableLooping()
                self.previous = nil
                self.previousLooper = nil
            }
        }
    }
}

private struct OnboardingMovieSurface: UIViewRepresentable {
    let player: AVQueuePlayer
    let onReady: (Bool) -> Void

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var video: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    final class Coordinator {
        var observation: NSKeyValueObservation?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.backgroundColor = .clear
        view.video.videoGravity = .resizeAspectFill
        view.video.player = player
        let callback = onReady
        context.coordinator.observation = view.video.observe(\.isReadyForDisplay, options: [.initial, .new]) {
            layer, _ in
            let ready = layer.isReadyForDisplay
            DispatchQueue.main.async { callback(ready) }
        }
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {
        if view.video.player !== player { view.video.player = player }
    }

    static func dismantleUIView(_ view: Surface, coordinator: Coordinator) {
        coordinator.observation?.invalidate()
        view.video.player = nil
    }
}

private struct OnboardingWeeklyGoal: View {
    var showsMinutes = true
    var onSelectionChanged: () -> Void = {}
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    // A private device-side choice only. It doesn't schedule extra notifications.
    @AppStorage("onboarding.readingWeekdays") private var weekdays = 0b1111111
    @AppStorage("onboarding.readingMinutes") private var minutes = 5
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    private var localizedCalendar: Calendar {
        var result = calendar
        result.locale = locale
        return result
    }
    private var orderedDays: [Int] {
        (0..<7).map { (localizedCalendar.firstWeekday - 1 + $0) % 7 }
    }

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
        CenteredOnboardingPage(title: "Choose your reading days", identifier: "onboarding.goal") {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                if showsMinutes {
                    Stepper(value: $minutes, in: 1...60) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text("Minutes per day").appFont(.headline)
                            Text(minutes, format: .number)
                                .appFont(.largeTitle, weight: .semibold)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                        }
                    }
                    .accessibilityIdentifier("onboarding.readingMinutes")
                    Divider()
                }
                HStack {
                    Text("Reading days").appFont(.headline)
                    Spacer()
                    Text("\(weekdays.nonzeroBitCount) / 7")
                        .appFont(.headline)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .accessibilityIdentifier("onboarding.weeklyGoal")
                }
                let columns = typeSize.isAccessibilitySize ? 3 : 7
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: columns), spacing: 4) {
                    ForEach(orderedDays, id: \.self) { day in
                        dayButton(day)
                    }
                }
            }
            .padding(Theme.Spacing.md)
            .background { DashboardGlass() }
        }
    }

    private func dayButton(_ day: Int) -> some View {
        let flag = 1 << (showsMinutes ? day : (day + 6) % 7)
        let active = weekdays & flag != 0
        return Button {
            // Zero is a valid preference: no goal.
            weekdays ^= flag
            onSelectionChanged()
        } label: {
            Text(localizedCalendar.veryShortStandaloneWeekdaySymbols[day])
                .appFont(.headline)
                .foregroundStyle(active ? .black : palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .modifier(OnboardingGoalGlass(shape: Circle(), selected: active))
                .contentShape(Circle())
                .animation(reducedMotion ? nil : .easeOut(duration: 0.16), value: active)
        }
        .buttonStyle(OnboardingChoicePressStyle())
        .accessibilityLabel(Text(localizedCalendar.standaloneWeekdaySymbols[day]))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("onboarding.day.\(day)")
        .appSelectionFeedback(trigger: active)
    }
}

private struct OnboardingReminder: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
        CenteredOnboardingPage(title: "Daily hadith", identifier: "onboarding.notifications") {
            DailyReminderCard(signedIn: false)
        }
    }
}

private func onboardingNotificationsGranted(_ status: UNAuthorizationStatus) -> Bool {
    status == .authorized || status == .provisional || status == .ephemeral
}

private func onboardingNotificationTitle(_ status: UNAuthorizationStatus) -> String {
    if onboardingNotificationsGranted(status) { return "la2.continue" }
    return status == .denied ? "Open Settings" : "Allow notifications"
}

@MainActor
private func recordOnboardingNotificationPermission(
    _ environment: AppEnvironment, session: LibrarySyncSession?, refreshRegistration: Bool
) {
    guard !AutomationContext.isActive, currentLibrarySession() == session else { return }
    OnboardingNotificationGrant.record(subject: session?.subject)
    Task { @MainActor in
        guard currentLibrarySession() == session else { return }
        if refreshRegistration {
            _ = await environment.push.requestAuthorizationAndRegister()
        }
        guard session != nil, currentLibrarySession() == session else { return }
        await environment.completeSignIn()
    }
}

private struct ReminderActions: View {
    @Binding var busy: Bool
    let advance: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @State private var returningFromSettings = false

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            OnboardingPrimaryButton(LocalizedStringKey(onboardingNotificationTitle(authorizationStatus))) {
                guard !busy else { return }
                busy = true
                Task { await request() }
            }
            .accessibilityIdentifier("onboarding.continue")
            secondary("Not now") {
                environment.clearOnboardingNotificationGrant()
                advance()
            }
            .accessibilityIdentifier("onboarding.notNow")
        }
        .disabled(busy)
        .task {
            guard !AutomationContext.isActive else { return }
            authorizationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, returningFromSettings, !busy else { return }
            returningFromSettings = false
            busy = true
            Task { await request(returning: true) }
        }
    }

    private func request(returning: Bool = false) async {
        defer { busy = false }
        guard !AutomationContext.isActive else {
            authorizationStatus = .denied
            return
        }
        let session = currentLibrarySession()
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        guard !Task.isCancelled else { return }
        authorizationStatus = status
        if status == .denied {
            if !returning, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                returningFromSettings = true
                openURL(url) { accepted in
                    if !accepted { returningFromSettings = false }
                }
            }
            return
        }
        if onboardingNotificationsGranted(status) {
            recordOnboardingNotificationPermission(environment, session: session, refreshRegistration: true)
            advance()
            return
        }
        guard !returning else { return }
        let granted = await environment.push.requestAuthorizationAndRegister()
        guard !Task.isCancelled else { return }
        authorizationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        if granted, onboardingNotificationsGranted(authorizationStatus), !Task.isCancelled {
            recordOnboardingNotificationPermission(environment, session: session, refreshRegistration: false)
            advance()
        }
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
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: values, debugDescription: "Unknown first-reading outcome")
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
            reading.provider == "sunnah_now",
            ReaderModels.collections.contains(where: { $0.slug == reading.collectionSlug }),
            reading.canonicalId == "\(reading.provider):\(reading.collectionSlug):\(reading.providerHadithId)",
            origin != .daily || (daily?.canonicalId == reading.canonicalId && daily?.hasExactText == true),
            reading.text.kind != .original
                || (locale == "ar" && !reading.text.isAI && reading.text.text == reading.arabicText)
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .reading, in: values, debugDescription: "Invalid exact-language reading")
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

extension FirstReadingPhase {
    fileprivate func forLocale(_ locale: String) -> Self {
        guard let ready else { return self }
        return ready.locale == locale ? self : .loading
    }
}

private struct FirstReadingSubscription: ViewModifier {
    let locale: String?
    let retry: Int
    let source: ((String) -> AsyncThrowingStream<FirstReadingResult, Error>)?
    @Binding var phase: FirstReadingPhase
    @Environment(AppEnvironment.self) private var environment

    func body(content: Content) -> some View {
        content
            .task(id: "\(locale ?? "")|\(retry)") {
                phase = .loading
                guard let locale else { return }
                do {
                    if let source {
                        for try await result in source(locale) {
                            guard !Task.isCancelled else { return }
                            receive(result)
                        }
                    } else {
                        for try await result in environment.convex.subscribe(
                            to: "firstReading:get",
                            with: [
                                "timezone": TimeZone.current.identifier, "translationLocale": locale,
                            ], yielding: FirstReadingResult.self
                        ).values {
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
                } catch {}
            }
    }

    private func receive(_ result: FirstReadingResult) {
        if case .ready(let ready) = result {
            guard ready.locale == locale else {
                phase = .failed
                return
            }
            if let expiry = ready.validUntil, expiry <= Date().timeIntervalSince1970 * 1000 {
                phase = .result(.unavailable)
                return
            }
        }
        phase = .result(result)
    }
}

struct OnboardingTranslationView: View {
    let locale: String
    var onChooseLanguage: () -> Void = {}
    var source: ((String) -> AsyncThrowingStream<FirstReadingResult, Error>)?
    @State private var phase = FirstReadingPhase.loading
    @State private var retry = 0

    var body: some View {
        FirstReadingContent(
            phase: phase.forLocale(locale),
            onRetry: { retry += 1 }, onChooseLanguage: onChooseLanguage
        )
        .modifier(FirstReadingSubscription(locale: locale, retry: retry, source: source, phase: $phase))
    }
}

struct FirstReadingContent: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    @Environment(\.locale) private var locale
    var store: PreferencesStore? = nil
    let phase: FirstReadingPhase
    let onRetry: () -> Void
    let onChooseLanguage: () -> Void
    var onOpen: ((FirstReadingDocument) -> Void)? = nil
    var onRendered: () -> Void = {}
    @Environment(\.readerPalette) private var palette
    @State private var detailsVisible = false

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
        CenteredOnboardingPage(title: "First reading", identifier: "onboarding.firstReading") {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                if let store {
                    LabeledContent("Reading language") {
                        Picker(
                            "Reading language",
                            selection: Binding(
                                get: { store.preferences.translationLocale },
                                set: { store.setTranslationLocale($0) }
                            )
                        ) {
                            ForEach(SupportedLanguages.ordered()) { language in
                                Text(verbatim: language.name).tag(language.code)
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("onboarding.readingLanguage")
                        .labelsHidden()
                    }
                    .frame(minHeight: 44)
                    if store.preferences.translationLocale != "ar" {
                        ReadingTextPicker(store: store, prefix: "onboarding")
                    }
                    Divider()
                }
                switch phase {
                case .loading:
                    ContentSkeleton(kind: .daily, label: "Loading…")
                        .accessibilityIdentifier("onboarding.dailyLoading")
                case .failed:
                    Text("Reading could not load").appFont(.headline)
                    Button("Try again", action: onRetry).frame(minHeight: 44)
                        .accessibilityIdentifier("onboarding.dailyRetry")
                case .result(.unavailable):
                    Text("No reading in this language is available yet.").appFont(.headline)
                        .accessibilityIdentifier("onboarding.readingUnavailable")
                    if store == nil {
                        Button("Choose another language", action: onChooseLanguage).frame(minHeight: 44)
                            .accessibilityIdentifier("onboarding.chooseReadingLanguage")
                    }
                case .result(.ready(let ready)):
                    reading(ready.reading)
                        .onAppear(perform: onRendered)
                        .id(ready.reading.canonicalId + "|" + ready.locale)
                }
            }
            .padding(Theme.Spacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { DashboardGlass() }
        }
    }

    private func reading(_ item: FirstReadingDocument) -> some View {
        let kind = ReaderGradeKind(normalizedGrade: item.authenticity.normalizedGrade)
        let shortName = ReaderSourceLabel.shortName(
            collectionSlug: item.collectionSlug, collectionName: item.collectionName)
        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                Circle().fill(ReaderGradeDot.color(for: kind, palette: palette))
                    .frame(width: 8, height: 8)
                Text("\(shortName) – \(item.providerHadithId)").appFont(.subheadline, weight: .semibold)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isHeader)
            .accessibilityLabel("\(item.referenceDisplay), \(kind.accessibilityName)")
            .accessibilityIdentifier("onboarding.reference")
            if item.text.kind == .original || store?.preferences.arabicVisible != false {
                HadithReadingText(
                    arabicText: item.arabicText, translation: nil, translationLanguage: "ar",
                    textColor: palette.textPrimary
                )
            }
            if item.text.kind == .translation, store?.preferences.translationVisible != false {
                FirstReadingTranslation(item: item)
            }
            if !item.text.credits.isEmpty {
                Button("Sources") { detailsVisible.toggle() }
                    .appFont(.footnote)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("onboarding.readingCredits")
            }
            if detailsVisible {
                Divider()
                credits(item)
                if let onOpen {
                    Button("Read in collection") { onOpen(item) }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("onboarding.openReading")
                }
            }
        }
        .contextMenu {
            Button("Sources", systemImage: "text.book.closed") { detailsVisible.toggle() }
        }
        .accessibilityAction(named: "Sources") { detailsVisible.toggle() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding.dailyText")
    }

    @ViewBuilder private func credits(_ item: FirstReadingDocument) -> some View {
        Text(
            AppLocalization.authenticity(
                scope: item.authenticity.claimScope,
                grade: item.authenticity.normalizedGrade,
                sourceName: item.authenticity.sourceName, locale: locale)
        )
        .appFont(.footnote)
        if let raw = item.referenceUrl, let url = URL(string: raw) {
            Link(item.referenceDisplay, destination: url).frame(minHeight: 44)
        }
        if item.text.kind == .translation {
            Group {
                if let raw = item.text.sourceUrl, let url = URL(string: raw) {
                    Link(item.text.sourceLabel, destination: url).frame(minHeight: 44)
                } else {
                    Text(item.text.sourceLabel)
                }
            }
            .accessibilityIdentifier("onboarding.translationSource")
        }
        ForEach(Array(item.text.credits.enumerated()), id: \.offset) { _, credit in
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(
                    credit.scope == .original
                        ? LocalizedStringKey("Original source") : LocalizedStringKey("Translation source")
                )
                .appFont(.caption)
                Text(credit.attribution).appFont(.footnote)
                if let raw = credit.url, let url = URL(string: raw) {
                    Link(credit.licenseName, destination: url).frame(minHeight: 44)
                } else {
                    Text(credit.licenseName).appFont(.footnote)
                }
            }
        }
    }
}

private struct FirstReadingTranslation: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    let item: FirstReadingDocument
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started: Date?
    @State private var finished = false

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(livePreviewContent)
        #else
        return livePreviewContent
        #endif
    }

    @ViewBuilder
    var livePreviewContent: some View {
        Group {
            if reduceMotion || finished {
                passage
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60)) { tick in
                    let elapsed = max(0, tick.date.timeIntervalSince(started ?? tick.date))
                    loading(elapsed)
                }
                .accessibilityHidden(true)
            }
        }
        .font(Theme.translation(20))
        .lineSpacing(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, LocaleFallback.isRTL(item.text.language) ? .rightToLeft : .leftToRight)
        .foregroundStyle(palette.textPrimary)
        .accessibilityIdentifier("hadith.text.translation")
        .task(id: item.id + "|" + item.text.language + "|" + String(reduceMotion)) {
            finished = false
            guard !reduceMotion else { return }
            started = .now
            do {
                try await Task.sleep(for: .milliseconds(2250))
                if !Task.isCancelled { finished = true }
            } catch {}
        }
    }

    private var passage: some View {
        Text(verbatim: item.text.text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Identical text layout on both sides of the moving seam, including
    // Dynamic Type, ligatures and short final lines. No guessed line count.
    private func loading(_ time: Double) -> some View {
        let lastPass = time > 1.08
        let advance = lastPass ? (time - 1.08) / 1.14 : time.truncatingRemainder(dividingBy: 0.54) / 0.54
        let edge = CGFloat(advance) * 1.52 - 0.26
        let ink = lastPass ? edge - 0.055 : -0.25
        let textMask = LinearGradient(
            colors: [.black, .clear],
            startPoint: .init(x: ink - 0.09, y: 0.5),
            endPoint: .init(x: ink + 0.09, y: 0.5))
        return
            passage
            .mask(textMask)
            .overlay {
                passage
                    .redacted(reason: .placeholder)
                    .overlay {
                        LinearGradient(
                            colors: [.clear, palette.textPrimary.opacity(0.45), .clear],
                            startPoint: .init(x: edge - 0.19, y: 0.53),
                            endPoint: .init(x: edge + 0.19, y: 0.47)
                        )
                        .mask(passage.redacted(reason: .placeholder))
                    }
                    .mask {
                        LinearGradient(
                            colors: [.clear, .black],
                            startPoint: .init(x: ink - 0.09, y: 0.5),
                            endPoint: .init(x: ink + 0.09, y: 0.5))
                    }
                    .accessibilityHidden(true)
            }
    }
}
