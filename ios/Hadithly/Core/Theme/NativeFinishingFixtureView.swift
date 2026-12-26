#if DEBUG
import SwiftUI

struct NativeFinishingFixtureView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var configured = false
    @State private var languageSuggestions: [String]?
    @State private var finished = false
    @State private var showingSignIn = false
    @State private var savedPreview: UserLibraryModel?
    private let values = ProcessInfo.processInfo.environment
    private var screen: String { AutomationContext.finishingScreen ?? "install" }
    @Environment(\.colorScheme) private var colorScheme
    private var walkthrough: Bool {
        [
            "welcome", "intent", "source", "reading-language", "daily-goal", "weekly-goal", "reading-demo",
            "onboarding-notifications", "onboarding-account",
        ].contains(screen)
    }

    private var locale: String {
        if screen == "fresh-install" { return PreferencesStore.suggestedLanguage(Locale.preferredLanguages) }
        if let explicit = values["FINISH_LOCALE"] {
            return walkthrough ? SupportedLanguages.websitePreferredCode([explicit]) ?? explicit : explicit
        }
        return walkthrough ? (languageSuggestions ?? SupportedLanguages.websiteSuggestions()).first ?? "en" : "en"
    }

    private var initialReadingLocale: String {
        if let explicit = values["FINISH_TRANSLATION_LOCALE"] {
            return walkthrough ? SupportedLanguages.websitePreferredCode([explicit]) ?? explicit : explicit
        }
        return (walkthrough || screen == "fresh-install") ? locale : "en"
    }
    private var theme: ReaderTheme {
        screen == "fresh-install" ? .system : ReaderTheme(rawValue: values["FINISH_THEME"] ?? "dark") ?? .dark
    }
    private var palette: ReaderPalette { ReaderPalette.resolved(theme, systemDark: colorScheme == .dark) }

    private var wadiReadingSource: ((String) -> AsyncThrowingStream<FirstReadingResult, Error>)? {
        guard AutomationContext.allows("-WadiFirstReadingDelay") else { return nil }
        return { locale in
            AsyncThrowingStream { continuation in
                let extended = [
                    "welcome", "intent", "source", "reading-language", "daily-goal", "weekly-goal", "reading-demo",
                    "onboarding-notifications", "onboarding-account",
                ].contains(screen)
                // The design walkthrough must not pass off synthetic test
                // placeholders as real hadiths or a real translation.
                if extended && locale != "en" {
                    continuation.yield(.unavailable)
                    continuation.finish()
                    return
                }
                let name = locale == "en" ? "wadi-en" : "starter-ru"
                if case .result(let result) = FirstReadingFixtureView.load(name) {
                    continuation.yield(result)
                } else {
                    continuation.yield(.unavailable)
                }
                continuation.finish()
            }
        }
    }

    static var readerScreen: String? {
        guard AutomationContext.allows("-NativeFinishingFixture"),
            let screen = AutomationContext.finishingScreen,
            screen == "wadi-reader" || screen.hasPrefix("reader-")
        else { return nil }
        return screen
    }

    static var wadiDaily: DailyHadith {
        guard case .result(.ready(let ready)) = FirstReadingFixtureView.load("wadi-en") else {
            return NativePolishFixtureView.dailyExample
        }
        let item = ready.reading
        return DailyHadith(
            _id: item.id, provider: item.provider, canonicalId: item.canonicalId,
            providerHadithId: item.providerHadithId, collectionSlug: item.collectionSlug,
            collectionName: item.collectionName, volumeId: item.volumeId,
            arabicText: item.arabicText, englishText: nil,
            translation: DailyTranslation(
                text: item.text.text, language: item.text.language,
                source: item.provider, sourceLabel: item.text.sourceLabel, isAI: false),
            referenceDisplay: item.referenceDisplay, authenticity: item.authenticity)
    }

    var body: some View {
        Group {
            if configured {
                if screen.hasPrefix("auth-") {
                    SignInView.preview(String(screen.dropFirst(5)))
                } else if screen.hasPrefix("first-reading-") {
                    FirstReadingFixtureView(name: String(screen.dropFirst("first-reading-".count)))
                } else {
                    switch screen {
                    case "fresh-install", "install", "welcome", "language", "demo", "account", "appearance", "reminder",
                        "goal", "intent", "source", "reading-language", "daily-goal", "weekly-goal", "reading-demo",
                        "onboarding-notifications", "onboarding-account":
                        if finished {
                            Text("Reading is ready").accessibilityIdentifier("finishing.complete")
                        } else {
                            OnboardingFlowView(firstReadingSource: wadiReadingSource) { finished = true }
                        }
                    case "paywall-opening":
                        FinishingPaywallOpeningPreview()
                    case "paywall", "paywall-total", "paywall-middle", "paywall-bottom", "paywall-details",
                        "paywall-switch", "paywall-checkout-preview":
                        FinishingPaywallOptions(
                            scrollAnchor: screen == "paywall-bottom"
                                ? .bottom : ["paywall-middle", "paywall-details"].contains(screen) ? .center : .top,
                            showDetails: screen == "paywall-details", autoSwitch: screen == "paywall-switch",
                            checkoutPreview: screen == "paywall-checkout-preview")
                    case "wadi-saved-populated":
                        if let savedPreview {
                            MainTabsView(showSignIn: $showingSignIn).environment(savedPreview)
                        }
                    case "settings-auth", "wadi-today", "wadi-library", "wadi-library-list", "wadi-saved",
                        "wadi-settings":
                        MainTabsView(showSignIn: $showingSignIn)
                    case "contents":
                        FinishingSheet { ReaderContentsSheetFixture() }
                    case "search", "saved":
                        FinishingSheet { ReaderMenuAndSavedFixture(screen: screen) }
                    case "saved-main": FinishingSavedTabs()
                    case "saved-preview": FinishingSavedPreview()
                    case "bookmark": ReaderMenuAndSavedFixture(screen: "placement")
                    default: ReaderPageRenderingFixture()
                    }
                }
            } else { palette.background }
        }
        .environment(\.readerPalette, palette)
        .environment(\.readerTheme, theme)
        .environment(\.previewLanguageSuggestions, languageSuggestions)
        .environment(\.locale, Locale(identifier: environment.preferences.preferences.uiLocale))
        .environment(
            \.layoutDirection,
            LocaleFallback.isRTL(environment.preferences.preferences.uiLocale) ? .rightToLeft : .leftToRight
        )
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: theme))
        .task {
            if walkthrough, values["FINISH_LOCALE"] == nil {
                let network = await WebsiteLanguageLookup.recommendation()?.supportedSuggestions() ?? []
                guard !Task.isCancelled else { return }
                languageSuggestions = network.isEmpty ? SupportedLanguages.websiteSuggestions() : network
            }
            environment.preferences.setTheme(theme)
            environment.preferences.setSeparateReaderTheme(false)
            environment.preferences.setUILocale(locale)
            environment.preferences.setTranslationLocale(initialReadingLocale)
            if walkthrough {
                environment.preferences.setReadingTextMode(initialReadingLocale == "ar" ? .arabic : .both)
            }
            environment.preferences.setReadingDirection(.ltr)
            UserDefaults.standard.set(
                [
                    "language": 1, "reading-language": 1, "demo": 2, "account": 3, "appearance": 4,
                    "reminder": 5, "goal": 6, "weekly-goal": 6, "intent": 7, "source": 8, "daily-goal": 9,
                    "reading-demo": 2, "onboarding-notifications": 5, "onboarding-account": 3,
                ][screen] ?? 0,
                forKey: "onboarding.la2.step")
            if screen == "wadi-saved-populated" { savedPreview = Self.previewLibrary() }
            configured = true
        }
    }

    private static func previewLibrary() -> UserLibraryModel {
        let store = GuestDataStore(inMemory: true)
        let study = store.createSavedFolder(name: "To revisit")
        let daily = store.createSavedFolder(name: "Daily practice")
        let now = Date.now
        let first = "sunnah_now:bukhari:1"
        store.saveNote(
            hadithId: first, content: "What was my intention when I started today?",
            collectionName: "Sahih al-Bukhari", referenceDisplay: "Sahih al-Bukhari · 1",
            volumeId: "1", hadithNumber: "1")
        store.assignSavedFolder(hadithId: first, folderLocalId: daily?.localId)
        for (index, number) in ["57", "13", "59"].enumerated() {
            let id = "sunnah_now:bukhari:\(number)"
            store.addBookmark(
                draft: .init(
                    hadithId: id, createdAt: now.addingTimeInterval(-3600 * Double(index + 2)),
                    collectionName: "Sahih al-Bukhari", referenceDisplay: "Sahih al-Bukhari · \(number)",
                    hadithNumber: number))
            if index != 1 { store.assignSavedFolder(hadithId: id, folderLocalId: study?.localId) }
        }
        store.addFavorite(
            draft: .init(
                hadithId: "sunnah_now:muslim:55", createdAt: now.addingTimeInterval(-1800),
                collectionName: "Sahih Muslim", referenceDisplay: "Sahih Muslim · 55",
                hadithNumber: "55"))
        let library = UserLibraryModel(guestData: store)
        library.refresh()
        return library
    }
}

struct FirstReadingFixtureView: View {
    let name: String
    @State private var feed = FirstReadingFixtureFeed()
    @State private var observedLocale = "ru"
    @State private var phase: FirstReadingPhase
    @State private var chosenLanguage = false
    @State private var openedTarget: String?
    init(name: String) {
        self.name = name
        _phase = State(initialValue: name == "failed" ? .failed : Self.load(name))
    }
    static func load(_ name: String) -> FirstReadingPhase {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        do {
            let data = try Data(contentsOf: root.appendingPathComponent("testdata/first-reading/\(name).json"))
            return .result(try JSONDecoder().decode(FirstReadingResult.self, from: data))
        } catch { return .failed }
    }
    var body: some View {
        if name.hasPrefix("stream-") {
            VStack {
                OnboardingTranslationView(locale: observedLocale, source: { feed.stream($0, expiring: name == "stream-expiry") })
                Button("Withdraw fixture") { feed.withdraw("ru") }.accessibilityIdentifier("firstReading.fixture.withdraw")
                Button("Change fixture language") { observedLocale = "en" }.accessibilityIdentifier("firstReading.fixture.switch")
                Text(feed.stopped ?? "active").accessibilityIdentifier("firstReading.fixture.stopped")
            }
        }
        else if chosenLanguage { Text("Choose language").accessibilityIdentifier("firstReading.fixture.language") }
        else if let openedTarget { Text(openedTarget).accessibilityIdentifier("firstReading.fixture.target") }
        else {
            FirstReadingContent(phase: phase, onRetry: { phase = Self.load("starter-ru") },
                onChooseLanguage: { chosenLanguage = true }, onOpen: { openedTarget = $0.canonicalId })
        }
    }
}

@MainActor @Observable private final class FirstReadingFixtureFeed {
    var stopped: String?
    private var continuations: [String: AsyncThrowingStream<FirstReadingResult, Error>.Continuation] = [:]
    func stream(_ locale: String, expiring: Bool) -> AsyncThrowingStream<FirstReadingResult, Error> {
        AsyncThrowingStream { continuation in
            continuations[locale] = continuation
            continuation.onTermination = { [weak self] _ in Task { @MainActor in self?.stopped = locale } }
            if expiring {
                let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                do {
                    let data = try Data(contentsOf: root.appendingPathComponent("testdata/first-reading/starter-ru.json"))
                    var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
                    object["validUntil"] = Date().timeIntervalSince1970 * 1000 + 5_000
                    continuation.yield(try JSONDecoder().decode(FirstReadingResult.self, from: JSONSerialization.data(withJSONObject: object)))
                } catch { continuation.finish(throwing: error) }
            } else if case .result(let result) = FirstReadingFixtureView.load(locale == "en" ? "starter-en" : "starter-ru") {
                continuation.yield(result)
            }
        }
    }
    func withdraw(_ locale: String) { continuations[locale]?.yield(.unavailable) }
}

private struct FinishingSheet<Content: View>: View {
    @State private var presented = false
    @ViewBuilder var content: () -> Content
    @Environment(\.readerPalette) private var palette
    @Environment(\.readerTheme) private var theme
    var body: some View {
        ReaderPageRenderingFixture()
            .sheet(isPresented: $presented) {
                content().environment(\.readerPalette, palette).environment(\.readerTheme, theme)
                    .preferredColorScheme(ReaderPalette.preferredColorScheme(for: theme))
                    .presentationDetents([.large])
                    .presentationBackground { ReaderSheetMaterial().environment(\.readerPalette, palette) }
            }
            .task { presented = true }
    }
}
#endif

#if DEBUG
private struct FinishingSavedPreview: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var library: UserLibraryModel?

    var body: some View {
        ReaderEntryPreview { readerEntry in
            if let library {
                NavigationStack { SavedView(readerEntry: readerEntry) }.environment(library)
            } else {
                Color.clear
            }
        }
        .task {
            let url = FileManager.default.temporaryDirectory.appending(path: "saved-preview-\(UUID()).store")
            let seed = GuestDataStore(storeURL: url)
            let savedCount = ProcessInfo.processInfo.environment["FINISH_SAVED_SCROLL"] == "1" ? 12 : 1
            let multipleCollections = ProcessInfo.processInfo.environment["FINISH_SAVED_COLLECTIONS"] == "1"
            let now = Date.now
            for number in 7..<(7 + savedCount) {
                seed.addBookmark(
                    draft: .init(
                        hadithId: "sunnah_now:bukhari:\(number)",
                        createdAt: multipleCollections ? now.addingTimeInterval(-3600) : .now,
                        collectionName: "Sahih al-Bukhari", referenceDisplay: "Sahih al-Bukhari \(number)",
                        volumeId: "1", hadithNumber: "\(number)"
                    ))
            }
            if multipleCollections {
                seed.addBookmark(
                    draft: .init(
                        hadithId: "sunnah_now:muslim:55", createdAt: now,
                        collectionName: "Sahih Muslim", referenceDisplay: "Sahih Muslim 55",
                        volumeId: "1", hadithNumber: "55"
                    ))
            }
            let preferences = environment.preferences
            preferences.setSeparateReaderTheme(true)
            preferences.setReaderTheme(.dark)
            preferences.setArabicFont(.amiri)
            preferences.setArabicFontSize(34)
            if let rawMargin = ProcessInfo.processInfo.environment["FINISH_ARABIC_MARGIN"], let margin = Int(rawMargin) {
                preferences.setArabicType(font: .amiri, size: 34, margin: margin)
            }
            preferences.setTranslationFontSize(22)
            if ProcessInfo.processInfo.environment["FINISH_SAVED_PRESET"] == "paper-dark" {
                preferences.selectReaderPreset(.paper)
                preferences.setReaderAppearance(.dark)
            }
            let current = preferences.preferences
            preferences.setTranslationType(font: current.translationFont, size: current.translationFontSize, justified: ProcessInfo.processInfo.environment["FINISH_JUSTIFY"] == "1")
            preferences.setArabicType(font: current.arabicFont, size: current.arabicFontSize, justified: ProcessInfo.processInfo.environment["FINISH_ARABIC_JUSTIFY"] == "1")
            let mode = ProcessInfo.processInfo.environment["FINISH_SAVED_MODE"]
            _ = preferences.setVisibility(arabic: mode != "translation", translation: mode != "arabic")
            library = UserLibraryModel(guestData: GuestDataStore(storeURL: url))
        }
    }
}

private struct FinishingSavedTabs: View {
    @Environment(\.readerPalette) private var palette
    var body: some View {
        ReaderEntryPreview { readerEntry in
            TabView(selection: .constant(2)) {
                Color.clear.tabItem { Label("Home", systemImage: "sun.max") }.tag(0)
                Color.clear.tabItem { Label("Library", systemImage: "books.vertical") }.tag(1)
                NavigationStack { SavedView(readerEntry: readerEntry, previewState: .ready) }
                    .tabItem { Label("Saved", systemImage: "bookmark") }.tag(2)
                Color.clear.tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
            }
            .tint(palette.interactive)
            .toolbarBackground(palette.surface, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
        }
    }
}
// Delay this debug-only fixture until the cold-launch cover is gone, so
// screen recordings show the real Paywall entrance instead of its settled state.
private struct FinishingPaywallOpeningPreview: View {
    @State private var visible = false

    var body: some View {
        Group {
            if visible { FinishingPaywallOptions(autoSwitch: true) } else { Color.black.ignoresSafeArea() }
        }
        .task {
            do { try await Task.sleep(for: .seconds(11)) } catch { return }
            visible = true
        }
    }
}

struct FinishingPaywallOptions: View {
    @State private var annual = true
    var scrollAnchor: UnitPoint = .top
    var showDetails = false
    var autoSwitch = false
    var checkoutPreview = false
    @State private var checkoutStage: PaywallCheckoutStage = .plans
    @State private var previewComplete = false

    var body: some View {
        if previewComplete {
            Text("Preview complete").accessibilityIdentifier("paywall.previewCompleted")
        } else {
            PlusPaywallLayout(
                onClose: {}, initialScrollAnchor: scrollAnchor,
                checkoutStage: checkoutStage,
                onPreviewSuccess: { checkoutStage = .previewWelcome },
                onPreviewCancel: { checkoutStage = .plans }, onPreviewContinue: { previewComplete = true }
            ) {
                PaywallHeading()
            } content: {
                PaywallPlanSelectionGroup(selectedID: annual ? "annual" : "monthly") {
                    PaywallPlanOption(
                        annual: true, isSelected: annual, price: "$2.08", savingsPercent: 30,
                        annualTotal: "$24.99"
                    ) { annual = true }
                    PaywallPlanOption(annual: false, isSelected: !annual, price: "$2.99", savingsPercent: nil) {
                        annual = false
                    }
                }
                PaywallFeatures(initiallyExpanded: showDetails)
                PaywallRenewalNotice()
                PaywallLegalActions(
                    terms: URL(string: "https://hadithly.app/terms"),
                    privacy: URL(string: "https://hadithly.app/privacy"), restore: {})
            } footer: {
                PlusPaywallCTA(
                    title: checkoutPreview
                        ? "Preview purchase" : (annual ? "la2.subscribe_annual" : "la2.subscribe_monthly"),
                    action: {
                        if checkoutPreview { checkoutStage = .previewStore }
                    }
                )
                .disabled(!checkoutPreview)
                .accessibilityIdentifier("paywall.subscribe")
                Label("paywall.app_store_billing", systemImage: "checkmark.shield.fill")
                    .appFont(.caption)
                    .foregroundStyle(ReaderPalette.dark.textSecondary)
            }
            .task(id: autoSwitch) {
                guard autoSwitch else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
                    annual.toggle()
                }
            }
        }
    }
}

#endif
