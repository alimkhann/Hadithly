import SwiftUI
import UserNotifications

enum OnboardingStep: Int, CaseIterable {
    // Never renumber persisted steps. Declaration order is the actual journey.
    case welcome = 0
    case language = 1
    case appearance = 4
    case demonstration = 2
    case goal = 6
    case reminder = 5
    case account = 3

    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    var next: OnboardingStep { Self.allCases[min(Self.allCases.count - 1, index + 1)] }
    var previous: OnboardingStep { Self.allCases[max(0, index - 1)] }
}

struct OnboardingFlowView: View {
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
    @AppStorage("notifications.onboardingPromptPending") private var notificationPromptPending = false
    @State private var movingBack = false
    @State private var previewScene: ReaderPreset?
    @State private var completedCreation: Bool?
    @State private var translationDraft: TranslationDisclosure?
    @State private var showingSignIn = false
    @State private var reading = FirstReadingPhase.loading
    @State private var retry = 0
    @State private var recordedReading = false
    @State private var askingPermission = false
    @State private var openReading: ReaderOpenTarget?
    @Namespace private var readerEntry

    private var step: OnboardingStep { OnboardingStep(rawValue: storedStep) ?? .welcome }
    private var preferences: ReaderPreferences { environment.preferences.preferences }
    private var scene: ReaderPreset { previewScene ?? preferences.appScenery(systemDark: systemScheme == .dark) }
    private var currentPalette: ReaderPalette { .resolved(scene, dark: true) }
    private var translationLocale: String {
        replayLanguage?.wrappedValue ?? (preferences.translationVisible ? preferences.translationLocale : "ar")
    }

    private var readingLocale: String? {
        step == .appearance || step == .demonstration ? translationLocale : nil
    }

    var body: some View {
        NavigationStack {
            GeometryReader { screen in
                let insets = screen.safeAreaInsets
                let midpoint = screen.frame(in: .global).midY + (insets.bottom - insets.top) / 2
                let division = screen.verticalReadingDivision
                let spread = ReadingStage.showsSpread(
                    size: screen.size, regularWidth: widthClass == .regular,
                    accessibility: typeSize.isAccessibilitySize, division: division)
                if step == .welcome && spread {
                    WideWelcomeView(position: $welcomePosition, division: division) { footer }
                        .transition(stepTransition)
                } else {
                    VStack(spacing: 0) {
                        if step != .welcome { header.frame(maxWidth: ReadingStage.column).zIndex(1) }
                        page
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .id(step)
                            .transition(stepTransition)
                        footer.frame(maxWidth: ReadingStage.column).zIndex(1)
                    }
                    .padding(.leading, division.flatMap { $0.lowerBound < $0.upperBound ? $0.upperBound : nil } ?? 0)
                    .environment(\.onboardingMidpoint, midpoint)
                }
            }
            .animation(reducedMotion ? nil : .smooth(duration: 0.32), value: storedStep)
            .animation(reducedMotion ? nil : .snappy(duration: 0.36), value: showingSignIn)
            .background {
                ZStack {
                    WadiRumBackdrop(theme: .dark, scene: scene)
                        .id(scene)
                        .transition(reducedMotion ? .opacity : .scenicWave)
                }
                .ignoresSafeArea()
                .animation(reducedMotion ? nil : .easeOut(duration: 0.58), value: scene)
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
                notificationPromptPending = false
                recordStep()
            }
            .onChange(of: storedStep) { _, _ in recordStep() }
        }
    }

    private var header: some View {
        HStack {
            OnboardingBackButton(closing: showingSignIn) {
                if showingSignIn { cancelSignIn() } else { move(to: step.previous) }
            }
            .disabled(askingPermission)
            Spacer(minLength: Theme.Spacing.lg)
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(OnboardingStep.allCases, id: \.self) { item in
                    Capsule()
                        .fill(currentPalette.interactive.opacity(item.index <= step.index ? 1 : 0.23))
                        .frame(width: 18, height: 4)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Spacing.xl)
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .welcome: WelcomeView(position: $welcomePosition)
        case .language:
            LanguagePickerView(
                selection: replayLanguage
                    ?? Binding(
                        get: { preferences.uiLocale },
                        set: { environment.preferences.setUILocale($0) }
                    ),
                title: "App language"
            )
            .padding(.top, Theme.Spacing.lg - Theme.Spacing.md)
        case .appearance:
            OnboardingAppearance(selection: Binding(get: { scene }, set: { previewScene = $0 }))
        case .demonstration:
            FirstReadingContent(
                store: replayLanguage == nil ? environment.preferences : nil,
                phase: reading.forLocale(translationLocale),
                onRetry: { retry += 1 },
                onChooseLanguage: { move(to: .language) },
                onOpen: replayLanguage == nil
                    ? { reading in
                        openReading = ReaderOpenTarget(
                            slug: reading.collectionSlug, name: reading.collectionName, volumeId: reading.volumeId,
                            hadithNumber: reading.providerHadithId, source: .canonicalLink, entrySource: .onboarding
                        )
                    } : nil,
                onRendered: {
                    if replayLanguage == nil && !recordedReading {
                        recordedReading = true
                        environment.analytics.record(.onboardingStepDemoUsed)
                    }
                }
            )
        case .goal: OnboardingWeeklyGoal()
        case .reminder: OnboardingReminder()
        case .account:
            OnboardingPage {
                Text("la2.account_title").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text("la2.account_body").font(.body)
                if replayLanguage == nil, !showingSignIn, let choice = environment.preferences.translationDisclosure() {
                    AutomaticTranslationControl(
                        store: environment.preferences, prefix: "onboarding",
                        draft: Binding(
                            get: { translationDraft?.enabled ?? choice.enabled },
                            set: { translationDraft?.enabled = $0 }
                        )
                    )
                    .onAppear {
                        if translationDraft == nil { translationDraft = choice }
                    }
                }
                Spacer(minLength: Theme.Spacing.lg)
                AccountShelfArt(expanded: showingSignIn)
                    .frame(maxWidth: .infinity)
                Spacer(minLength: Theme.Spacing.lg)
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
                            await environment.completeSignIn()
                            guard let captured, currentLibrarySession() == captured else {
                                environment.analytics.record(.onboardingStepAuthFailed)
                                return
                            }
                            finish(
                                completedCreation == true
                                    ? .onboardingCompletedAccountNew
                                    : completedCreation == false
                                        ? .onboardingCompletedAccountExisting : .onboardingCompletedAccountUnknown,
                                audience: .account(captured))
                        }, onDismiss: cancelSignIn, onCreationResult: { completedCreation = $0 },
                        onAuthenticationFailure: {
                            environment.analytics.record(.onboardingStepAuthFailed)
                        }, embeddedInNavigation: true, providersOnly: true
                    )
                    .transition(.opacity.combined(with: .offset(y: reducedMotion ? 0 : 16)))
                } else {
                    VStack(spacing: Theme.Spacing.sm) {
                        OnboardingPrimaryButton("la2.sign_in") {
                            completedCreation = nil
                            environment.analytics.record(.onboardingStepAuthStarted)
                            showingSignIn = true
                        }
                        .accessibilityIdentifier("onboarding.signIn")
                        secondary("la2.guest") { finish(.onboardingCompletedGuest, audience: .guest) }
                            .accessibilityIdentifier("onboarding.guest")
                    }
                    .transition(.opacity)
                }
            case .reminder:
                ReminderActions(busy: $askingPermission) { move(to: .account) }
            default:
                let title: LocalizedStringKey = step == .welcome ? "la2.get_started" : "la2.continue"
                OnboardingPrimaryButton(title) {
                    if replayLanguage == nil && step == .welcome { environment.analytics.startOnboarding() }
                    if replayLanguage == nil && step == .appearance {
                        environment.preferences.setAppScene(scene, dark: true)
                    }
                    move(to: step.next)
                }
                .accessibilityIdentifier(step == .welcome ? "onboarding.getStarted" : "onboarding.continue")
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.top, Theme.Spacing.xl)
        .padding(.bottom, step == .reminder || step == .account ? Theme.Spacing.sm : Theme.Spacing.xl)
    }

    private func cancelSignIn() {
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
        movingBack = destination.index < step.index
        if replayLanguage == nil { previewScene = nil }
        storedStep = destination.rawValue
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
        case .appearance, .goal, .reminder: break
        }
        if step != .welcome { environment.analytics.startOnboarding() }
    }

    private func finish(_ metric: AnalyticsMetric, audience: AutomaticTranslationAudience) {
        if let translationDraft {
            environment.preferences.acceptTranslationDisclosure(translationDraft, for: audience)
        }
        environment.analytics.completeOnboarding(metric)
        storedStep = 0
        visited = 0
        onComplete()
    }
}

private struct OnboardingBackButton: View {
    let closing: Bool
    let action: () -> Void

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                button.buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
            } else {
                button.buttonStyle(.bordered).buttonBorderShape(.circle).controlSize(.large)
            }
        }
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel(closing ? LocalizedStringKey("Close") : "la2.back")
        .accessibilityIdentifier(closing ? "signin.close" : "onboarding.back")
    }

    private var button: some View {
        Button(action: action) {
            Image(systemName: closing ? "xmark" : "chevron.backward")
                .font(.body.weight(.semibold))
                .frame(width: 20, height: 20)
        }
    }
}

@MainActor private func secondary(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title)
            .font(.body.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
}

struct OnboardingPrimaryButton: View {
    @Environment(\.readerPalette) private var palette
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) { self.title = title; self.action = action }

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(action: action) {
                Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 39)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .tint(palette.interactive.opacity(0.85))
            .foregroundStyle(palette.onInteractive)
        } else {
            Button(action: action) { Text(title) }
                .buttonStyle(PrimaryActionStyle())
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
    @ViewBuilder let content: () -> Content

    var body: some View {
        FeatheredScroll { viewport in
            VStack(alignment: .leading, spacing: Theme.Spacing.md, content: content)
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
    @ViewBuilder let card: () -> Card
    @Environment(\.onboardingMidpoint) private var midpoint

    var body: some View {
        GeometryReader { page in
            let target = midpoint.map { $0 - page.frame(in: .global).minY } ?? page.size.height / 2
            FeatheredScroll { height in
                CenteredCardLayout(midpoint: target, viewport: height) {
                    Text(title)
                        .font(.largeTitle.bold())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier(identifier + ".title")
                    card()
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("onboarding.centerPanel")
                }
                .padding(.horizontal, Theme.Spacing.xl)
                .frame(maxWidth: ReadingStage.column)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct CenteredCardLayout: Layout {
    let midpoint: CGFloat
    let viewport: CGFloat

    private func position(width: CGFloat, subviews: Subviews) -> (top: CGFloat, height: CGFloat) {
        let proposal = ProposedViewSize(width: width, height: nil)
        let heading = subviews[0].sizeThatFits(proposal).height
        let card = subviews[1].sizeThatFits(proposal).height
        // Long readings and large text become normal scroll content below the title.
        let top = max(heading + Theme.Spacing.lg + Theme.Spacing.xl, midpoint - card / 2)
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
    var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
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
    @Binding var selection: ReaderPreset

    var body: some View {
        OnboardingPage {
            Text("Choose a theme").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Spacing.lg)
            ScenicThemePicker(selection: $selection)
                .padding(.horizontal, -Theme.Spacing.xl)
            Spacer(minLength: Theme.Spacing.lg)
        }
    }
}

struct ScenicThemePicker: View {
    @Binding var selection: ReaderPreset
    @State private var centered: ReaderPreset?
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.readerPalette) private var palette
    @ScaledMetric(relativeTo: .headline) private var labelHeight: CGFloat = 44

    private let identifierPrefix: String

    init(selection: Binding<ReaderPreset>, identifierPrefix: String = "onboarding.theme") {
        self.identifierPrefix = identifierPrefix
        _selection = selection
        _centered = State(initialValue: selection.wrappedValue)
    }

    var body: some View {
        GeometryReader { viewport in
            let width = min(166, viewport.size.width * 0.44)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(ReaderPreset.allCases, id: \.self) { preset in
                        Button {
                            withAnimation(reducedMotion ? nil : .snappy(duration: 0.32)) {
                                centered = preset
                                selection = preset
                            }
                        } label: {
                            preview(preset, width: width)
                        }
                        .buttonStyle(.plain)
                        .id(preset)
                        .accessibilityLabel(Text(preset.sceneName))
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
            .onChange(of: selection) { _, next in
                if next != centered { centered = next }
            }
            .sensoryFeedback(.selection, trigger: selection)
        }
        .frame(height: 212 + labelHeight)
    }

    private func preview(_ preset: ReaderPreset, width: CGFloat) -> some View {
        let selected = preset == selection
        let shape = RoundedRectangle(cornerRadius: 27, style: .continuous)
        return VStack(spacing: 8) {
            Image(preset.sceneAsset)
                .resizable().scaledToFill()
                .frame(width: width - 10, height: 194)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(5)
                .background(.thinMaterial, in: shape)
                .overlay {
                    shape.strokeBorder(palette.textPrimary.opacity(selected ? 0.94 : 0.19), lineWidth: selected ? 2 : 1)
                }
            Text(preset.sceneName)
                .font(.headline)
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

private struct OnboardingWeeklyGoal: View {
    // A private device-side choice only. It doesn't schedule extra notifications.
    @AppStorage("onboarding.readingWeekdays") private var weekdays = 0b1111111
    @AppStorage("onboarding.readingMinutes") private var minutes = 5
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    private var localizedCalendar: Calendar {
        var result = calendar
        result.locale = locale
        return result
    }
    private var orderedDays: [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 }
    }

    var body: some View {
        CenteredOnboardingPage(title: "Choose your reading days", identifier: "onboarding.goal") {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                Stepper(value: $minutes, in: 1...60) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text("Minutes per day").font(.headline)
                        Text(minutes, format: .number)
                            .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }
                .accessibilityIdentifier("onboarding.readingMinutes")
                Divider()
                HStack {
                    Text("Reading days").font(.headline)
                    Spacer()
                    Text("\(weekdays.nonzeroBitCount) / 7")
                        .font(.headline)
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
        let flag = 1 << day
        let active = weekdays & flag != 0
        return Button {
            // Zero is a valid preference: no goal.
            weekdays ^= flag
        } label: {
            Text(localizedCalendar.veryShortStandaloneWeekdaySymbols[day])
                .font(.headline)
                .foregroundStyle(active ? palette.onInteractive : palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    Circle().fill(active ? palette.interactive : palette.interactiveSoft)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(localizedCalendar.standaloneWeekdaySymbols[day]))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("onboarding.day.\(day)")
        .sensoryFeedback(.selection, trigger: active)
    }
}

private struct OnboardingReminder: View {
    var body: some View {
        CenteredOnboardingPage(title: "Daily hadith", identifier: "onboarding.notifications") {
            DailyReminderCard(signedIn: false)
        }
    }
}

private struct ReminderActions: View {
    @Binding var busy: Bool
    let advance: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var denied = false
    @State private var returningFromSettings = false

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            OnboardingPrimaryButton(denied ? "Open Settings" : "Allow notifications") {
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
            denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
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
            denied = true
            return
        }
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        if status == .denied {
            denied = true
            if !returning, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                returningFromSettings = true
                openURL(url)
            }
            return
        }
        let subject = currentLibrarySession()?.subject
        if await environment.push.requestAuthorizationAndRegister() {
            await environment.acceptOnboardingNotificationGrant(subject: subject)
            advance()
        } else {
            denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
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
                    Text("Reading could not load").font(.headline)
                    Button("Try again", action: onRetry).frame(minHeight: 44)
                        .accessibilityIdentifier("onboarding.dailyRetry")
                case .result(.unavailable):
                    Text("No reading in this language is available yet.").font(.headline)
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
                Text("\(shortName) – \(item.providerHadithId)").font(.subheadline.weight(.semibold))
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
                    .font(.footnote)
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
        .font(.footnote)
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
                .font(.caption)
                Text(credit.attribution).font(.footnote)
                if let raw = credit.url, let url = URL(string: raw) {
                    Link(credit.licenseName, destination: url).frame(minHeight: 44)
                } else {
                    Text(credit.licenseName).font(.footnote)
                }
            }
        }
    }
}

private struct FirstReadingTranslation: View {
    let item: FirstReadingDocument
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started: Date?
    @State private var finished = false

    var body: some View {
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
