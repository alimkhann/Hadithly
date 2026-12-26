import SwiftUI
import UIKit

struct LanguagePickerView: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.previewLanguageSuggestions) private var languageSuggestions
    @Environment(\.layoutDirection) private var direction
    @FocusState private var searchFocused: Bool
    @State private var query = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Binding var selection: String
    @State private var dialCenter: String?
    @State private var initialLanguage: String
    @State private var pickerSuggestions: [String]?
    @State private var release = LanguageDialRelease()
    @State private var measuredSearchHeight: CGFloat = 44
    @State private var lingered = false
    @State private var showingRequest = false
    @State private var requestTextVisible = false
    @State private var onboardingRequestCompleted = false
    private let onboardingRequestID: String?
    private let available: [String]?
    private let websitePreview: Bool
    private let redEarthPresentation: Bool
    private static let dialCycles = 5
    private let title: LocalizedStringKey?
    private let identifierPrefix: String
    private let settingsList: Bool
    private let settingsContext: Bool
    @ScaledMetric(relativeTo: .headline) private var rowHeight: CGFloat = 58
    @ScaledMetric(relativeTo: .body) private var searchHeight: CGFloat = 44

    init(
        selection: Binding<String>, available: [String]? = nil,
        title: LocalizedStringKey? = "la2.language", identifierPrefix: String = "onboarding.language",
        onboardingRequestID: String? = nil, redEarthPresentation: Bool = false, settingsList: Bool = false,
        settingsContext: Bool = false
    ) {
        _selection = selection
        _initialLanguage = State(initialValue: selection.wrappedValue)
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW || HADITHLY_FUNCTIONAL_LOCAL_PREVIEW)
        let website = AutomationContext.allows("-NativeFinishingFixture") || AppMode.isFunctionalLocalPreview
        #else
        let website = false
        #endif
        websitePreview = website
        self.redEarthPresentation = redEarthPresentation || website || settingsContext
        self.available = available
        self.onboardingRequestID = onboardingRequestID
        _onboardingRequestCompleted = State(
            initialValue: onboardingRequestID.map { LanguageRequestReceipt.onboardingCompleted($0) } ?? false)
        if website || settingsContext {
            let options = SupportedLanguages.pickerLanguages(available: available, websitePreview: website)
            let first = options.first { $0.code == selection.wrappedValue } ?? options.first
            _dialCenter = State(initialValue: first.map { "\(Self.dialCycles / 2):\($0.code)" })
        }
        self.title = title
        self.identifierPrefix = identifierPrefix
        self.settingsList = settingsList
        self.settingsContext = settingsContext || settingsList
    }

    private var languages: [ReadingLanguage] {
        SupportedLanguages.pickerLanguages(
            available: available, websitePreview: websitePreview,
            resolvedSuggestions: pickerSuggestions ?? languageSuggestions)
    }

    private var selectionAvailable: Bool { languages.contains { $0.code == selection } }

    private var highlightedDialID: String? {
        if !release.acceptsTap { return dialCenter }
        guard selectionAvailable else { return nil }
        return dialCode(for: dialCenter) == selection ? dialCenter : closestDialID(for: selection)
    }

    private var loopsDial: Bool { websitePreview || settingsContext }

    private struct DialEntry: Identifiable {
        let language: ReadingLanguage
        let cycle: Int?
        var id: String { cycle.map { "\($0):\(language.code)" } ?? language.code }
    }

    private var dialEntries: [DialEntry] {
        guard !languages.isEmpty else { return [] }
        if loopsDial {
            return (0..<Self.dialCycles).flatMap { cycle in
                languages.map { DialEntry(language: $0, cycle: cycle) }
            }
        }
        let selected = languages.firstIndex { $0.code == initialLanguage } ?? 0
        let start = (selected - languages.count / 2 + languages.count) % languages.count
        let order = Array(languages[start...]) + Array(languages[..<start])
        return order.map { DialEntry(language: $0, cycle: nil) }
    }

    private func dialCode(for id: String?) -> String? {
        LanguageDialRelease.code(
            for: id, looping: loopsDial,
            available: Set(languages.map(\.code)), cycles: Self.dialCycles)
    }

    private func middleDialID(for code: String) -> String {
        loopsDial ? "\(Self.dialCycles / 2):\(code)" : code
    }

    private func closestDialID(for code: String) -> String {
        let rows = dialEntries
        let center = rows.firstIndex { $0.id == dialCenter } ?? rows.count / 2
        return rows.enumerated().filter { $0.element.language.code == code }
            .min { abs($0.offset - center) < abs($1.offset - center) }?.element.id ?? middleDialID(for: code)
    }

    private func choose(_ code: String, scroll: Bool, dialID: String? = nil) {
        guard languages.contains(where: { $0.code == code }) else { return }
        if websitePreview || settingsContext, selection != code { AppHaptics.selection() }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.32)) {
            if scroll { dialCenter = dialID ?? closestDialID(for: code) }
            if selection != code { selection = code }
        }
    }

    private func rebaseDial(_ id: String) {
        guard loopsDial,
            let code = dialCode(for: id), id != middleDialID(for: code)
        else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { dialCenter = middleDialID(for: code) }
    }

    private func chooseSearchResult(_ code: String) {
        searchFocused = false
        query = ""
        initialLanguage = code
        release.cancel()
        dialCenter = loopsDial ? middleDialID(for: code) : nil
        choose(code, scroll: false)
    }

    private var filtering: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var matchingLanguages: [ReadingLanguage] {
        websitePreview
            ? SupportedLanguages.websiteMatching(query, in: languages, locale: locale)
            : SupportedLanguages.matching(query, in: languages, locale: locale)
    }

    private var requestAvailable: Bool {
        guard
            LanguageRequestTransport.pickerPermits(
                unrestricted: available == nil, completed: onboardingRequestCompleted,
                websitePreview: websitePreview, onboarding: onboardingRequestID != nil, settings: settingsContext
            )
        else { return false }
        // The existing visual UI-test fixture can open its non-submitting sheet.
        if websitePreview && AutomationContext.allows("-NativeFinishingFixture") { return true }
        if LanguageRequestTransport.endpoint(configured: environment?.config.convexURL) != nil { return true }
        guard let environment, environment.hasConfiguredBackend else { return false }
        let config = environment.config
        return LanguageRequestTransport.hostedAvailable(
            configured: config.convexURL, enabled: config.languageRequestsEnabled)
    }
    private var revealRequest: Bool { requestAvailable && (lingered || (filtering && matchingLanguages.isEmpty)) }
    private var showClear: Bool {
        websitePreview ? !query.isEmpty && (query.count >= 2 || matchingLanguages.isEmpty) : !query.isEmpty
    }

    private var usesDial: Bool {
        if settingsList { return false }
        if #available(iOS 26.0, *) {
            return !voiceOver && !reduceMotion && !reduceTransparency && !typeSize.isAccessibilitySize
        }
        return false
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
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            if let title, websitePreview || (!searchFocused && !filtering) {
                if settingsContext {
                    SettingsContentHeading(title: title)
                        .padding(.horizontal, Theme.Spacing.lg)
                } else {
                    Text(title)
                        .appFont(.largeTitle, weight: .bold)
                        .contentTransition(.opacity)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, Theme.Spacing.xl)
                        .modifier(OnboardingStagger(index: 0, count: 3))
                }
            }
            if settingsContext && !selectionAvailable {
                unavailableSelection
            }
            if languages.isEmpty {
                if websitePreview {
                    Text("No results").appFont(.body).foregroundStyle(palette.textSecondary)
                } else {
                    ContentUnavailableView("Unavailable", systemImage: "character.bubble")
                }
            } else {
                ZStack(alignment: .top) {
                    if #available(iOS 26.0, *), usesDial, !filtering {
                        dial.modifier(OnboardingStagger(index: 2, count: 3))
                    }
                    VStack(spacing: Theme.Spacing.sm) {
                        searchBar
                            .onGeometryChange(for: CGFloat.self) {
                                $0.size.height
                            } action: {
                                measuredSearchHeight = $0
                            }
                            .modifier(OnboardingStagger(index: 1, count: 3))
                        if filtering {
                            searchResults.modifier(OnboardingStagger(index: 2, count: 3))
                        } else if !usesDial {
                            linearPicker.modifier(OnboardingStagger(index: 2, count: 3))
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    if revealRequest {
                        ZStack(alignment: .bottom) {
                            GeometryReader { viewport in
                                let fade = LanguageDialFade(
                                    height: viewport.size.height,
                                    searchHeight: measuredSearchHeight, rowHeight: rowHeight)
                                LinearGradient(
                                    stops: fade.requestStops.map {
                                        .init(
                                            color: palette.background.opacity(0.16 * $0.opacity), location: $0.location)
                                    }, startPoint: .top, endPoint: .bottom)
                            }
                            .allowsHitTesting(false)
                            requestPrompt
                                .allowsHitTesting(requestTextVisible)
                                .accessibilityHidden(!requestTextVisible)
                        }
                        .transition(.opacity)
                    }
                }
            }
        }
        .padding(.top, Theme.Spacing.md)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity, alignment: .top)
        .foregroundStyle(palette.textPrimary)
        .onAppear {
            if pickerSuggestions == nil {
                pickerSuggestions = languageSuggestions ?? SupportedLanguages.websiteSuggestions()
            }
        }
        .onChange(of: onboardingRequestID) { _, session in
            onboardingRequestCompleted = session.map { LanguageRequestReceipt.onboardingCompleted($0) } ?? false
        }
        .onChange(of: selection) { _, code in
            guard !settingsList, release.acceptsTap, !filtering, selectionAvailable,
                dialCode(for: dialCenter) != code
            else { return }
            let id = closestDialID(for: code)
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { dialCenter = id }
        }
        .onChange(of: filtering) { _, filtering in
            if filtering { release.cancel() }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: revealRequest)
        .task(id: revealRequest) {
            guard revealRequest else {
                requestTextVisible = false
                return
            }
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(110)) }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { requestTextVisible = true }
        }
        .task(id: requestAvailable) {
            guard requestAvailable, !lingered else { return }
            do { try await Task.sleep(for: .seconds(12)) } catch { return }
            guard !Task.isCancelled, requestAvailable else { return }
            lingered = true
        }
        .sheet(isPresented: $showingRequest) {
            LanguageRequestView(query: query, onboardingRequestID: onboardingRequestID) {
                if onboardingRequestID != nil { onboardingRequestCompleted = true }
            }
        }
    }

    private var unavailableSelection: some View {
        let language =
            SupportedLanguages.websiteAll.first { $0.code == selection }
            ?? SupportedLanguages.language(for: selection)
        return HStack(spacing: Theme.Spacing.sm) {
            Text(language.flag).accessibilityHidden(true)
            Text(language.name).appFont(.headline)
            Spacer(minLength: 8)
            Text("Unavailable").appFont(.caption).foregroundStyle(palette.textSecondary)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isSelected)
        .accessibilityIdentifier("\(identifierPrefix).unavailableSelection")
    }

    private var requestPrompt: some View {
        Button {
            searchFocused = false
            showingRequest = true
        } label: {
            Text("Request a language")
                .appFont(.subheadline)
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .opacity(requestTextVisible ? 1 : 0)
                .offset(y: requestTextVisible || reduceMotion ? 0 : 9)
                .blur(radius: requestTextVisible || reduceMotion ? 0 : 5)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("\(identifierPrefix).request")
        .padding(.top, 22)
    }

    private var searchBar: some View {
        HStack(spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.sm) {
                if !websitePreview || settingsList {
                    Image(systemName: "magnifyingglass")
                        .accessibilityHidden(true)
                }
                TextField("Search", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit {
                        let results = matchingLanguages
                        if websitePreview, results.count == 1 {
                            chooseSearchResult(results[0].code)
                        } else {
                            searchFocused = false
                        }
                    }
                    .accessibilityIdentifier("\(identifierPrefix).search")
                if websitePreview || showClear {
                    Button {
                        query = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .scaleEffect(showClear ? 1 : 0.75)
                            .opacity(showClear ? 1 : 0)
                            .frame(width: 44, height: 44)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                    .accessibilityIdentifier("\(identifierPrefix).clear")
                    .allowsHitTesting(showClear)
                    .accessibilityHidden(!showClear)
                    .transition(.scale(scale: 0.82).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: showClear)
            .padding(.leading, Theme.Spacing.lg)
            .padding(.trailing, websitePreview || showClear ? 0 : Theme.Spacing.lg)
            .frame(minHeight: max(44, searchHeight))
            .background {
                if settingsList { Theme.Shape.control.fill(palette.surface) }
            }
            .modifier(SettingsLanguageSearchSurface(enabled: !settingsList, website: redEarthPresentation))
            if searchFocused && (!websitePreview || settingsList) {
                Button("Cancel") {
                    query = ""
                    searchFocused = false
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("\(identifierPrefix).cancel")
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .onChange(of: searchFocused) { _, focused in
            if focused {
                release.cancel()
            }
        }
    }

    @ViewBuilder private var searchResults: some View {
        let results = matchingLanguages
        if results.isEmpty {
            if websitePreview || settingsList {
                Text("No results")
                    .appFont(.body)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("\(identifierPrefix).empty")
            } else {
                ContentUnavailableView.search(text: query)
                    .accessibilityIdentifier("\(identifierPrefix).empty")
            }
        } else {
            ScrollView {
                if settingsList {
                    settingsRows(results, search: true)
                } else {
                    LazyVStack(spacing: Theme.Spacing.sm) {
                        ForEach(results) { language in
                            languageRow(language, selected: selection == language.code) {
                                chooseSearchResult(language.code)
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.xl)
                    .padding(.vertical, Theme.Spacing.sm)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .settingsSoftTopScrollEdge(enabled: settingsContext)
            .scrollClipDisabled(!settingsList)
            .modifier(
                LanguageListEdgeFade(
                    enabled: redEarthPresentation && !settingsList, edgePoints: settingsContext ? 36 : 24))
        }
    }

    @available(iOS 26.0, *)
    private var dial: some View {
        let highlighted = highlightedDialID
        return GeometryReader { viewport in
            let height = viewport.size.height
            let inset = max(0, (height - rowHeight) / 2)
            ScrollViewReader { scroll in
                ScrollView(.vertical) {
                    LazyVStack(spacing: Theme.Spacing.xs) {
                        ForEach(dialEntries) { entry in
                            languageRow(entry.language, selected: highlighted == entry.id) {
                                guard release.acceptsTap else { return }
                                release.cancel()
                                choose(entry.language.code, scroll: true, dialID: entry.id)
                            }
                            .frame(height: rowHeight)
                            .visualEffect { [rowHeight] row, frame in
                                let y = frame.frame(in: .scrollView(axis: .vertical)).midY
                                let units = abs(y - height / 2) / max(rowHeight, 1)
                                let horizon = min(1, units / 4.5)
                                let scale = 1 - min(0.31, units * 0.075)
                                return row.scaleEffect(scale, anchor: .leading)
                                    .opacity(1 - 0.43 * horizon)
                                    .blur(radius: max(0, horizon - 0.58) * 7)
                            }
                            .id(entry.id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, Theme.Spacing.xl)
                    .padding(.vertical, inset)
                }
                .scrollDismissesKeyboard(.interactively)
                .settingsSoftTopScrollEdge(enabled: settingsContext)
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned(anchor: .center))
                .scrollPosition(id: $dialCenter, anchor: .center)
                .onAppear {
                    let code = selectionAvailable ? selection : languages.first?.code
                    guard let code else { return }
                    let id = middleDialID(for: code)
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        dialCenter = id
                        scroll.scrollTo(id, anchor: .center)
                    }
                }
                .onScrollPhaseChange { _, phase in
                    if phase == .tracking {
                        release.track()
                    } else if phase == .interacting {
                        release.interact()
                    } else if phase == .idle {
                        if !release.settle(), let id = dialCenter, dialCode(for: id) == selection {
                            rebaseDial(id)
                        }
                    }
                }
                .onChange(of: dialCenter) { _, _ in
                    release.centerChangedWhileSettling()
                }
                .task(id: release.pending) {
                    guard let ticket = release.pending else { return }
                    // Wait for the binding to catch up to the native snap, not a
                    // separately rounded row inferred from scroll geometry.
                    do { try await Task.sleep(for: .milliseconds(34)) } catch { return }
                    guard !Task.isCancelled, release.canCommit(ticket) else { return }
                    release.cancel()
                    guard !filtering, !searchFocused else { return }
                    guard let id = dialCenter, let code = dialCode(for: id) else {
                        if selectionAvailable { dialCenter = closestDialID(for: selection) }
                        return
                    }
                    choose(code, scroll: false)
                    rebaseDial(id)
                }
            }
            .mask {
                let mask = LanguageDialFade(height: height, searchHeight: measuredSearchHeight, rowHeight: rowHeight)
                LinearGradient(
                    stops: mask.stops.map { .init(color: .black.opacity($0.opacity), location: $0.location) },
                    startPoint: .top, endPoint: .bottom)
            }
        }
    }

    private var linearPicker: some View {
        ScrollViewReader { scroll in
            ScrollView {
                if settingsList {
                    settingsRows(languages, search: false)
                } else {
                    VStack(spacing: Theme.Spacing.sm) {
                        ForEach(languages) { language in
                            languageRow(language, selected: selection == language.code) {
                                choose(language.code, scroll: true)
                            }
                            .id(language.code)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.xl)
                    .padding(.vertical, Theme.Spacing.sm)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .settingsSoftTopScrollEdge(enabled: settingsContext)
            .scrollClipDisabled(!settingsList)
            .modifier(
                LanguageListEdgeFade(
                    enabled: redEarthPresentation && !settingsList, edgePoints: settingsContext ? 36 : 24)
            )
            .task(id: LanguageListCenter(code: selection, options: languages.map(\.code))) {
                guard selectionAvailable else { return }
                // Wait until the lazy rows exist; a source catalog can arrive after navigation.
                await Task.yield()
                guard !Task.isCancelled else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { scroll.scrollTo(selection, anchor: .center) }
            }
        }
    }

    private struct LanguageListCenter: Equatable {
        let code: String
        let options: [String]
    }

    /// A settings list is a deliberate tap, not a scroll-to-select dial. Keep
    /// the same supported catalogue, recommendations and search behavior.
    private func settingsRows(_ options: [ReadingLanguage], search: Bool) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(options) { language in
                Button {
                    if search { chooseSearchResult(language.code) } else { choose(language.code, scroll: false) }
                } label: {
                    HStack(spacing: 12) {
                        Text(language.flag).appFont(.title2)
                            .frame(width: 32, alignment: .leading)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: language.name).appFont(.body)
                                .multilineTextAlignment(.leading)
                            if let localized = locale.localizedString(forIdentifier: language.code),
                                localized.compare(
                                    language.name, options: [.caseInsensitive, .diacriticInsensitive], locale: locale)
                                    != .orderedSame
                            {
                                Text(localized).appFont(.caption).foregroundStyle(palette.textSecondary)
                            }
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "checkmark")
                            .font(.body.weight(.semibold))
                            .opacity(selection == language.code ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(palette.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(minHeight: 54)
                    .contentShape(Rectangle())
                }
                .buttonStyle(LanguagePickerPressStyle())
                .accessibilityAddTraits(selection == language.code ? .isSelected : [])
                .accessibilityIdentifier("\(identifierPrefix).\(language.code)")
                .overlay(alignment: .bottom) {
                    if language != options.last {
                        Rectangle().fill(palette.textPrimary.opacity(0.06)).frame(height: 0.5)
                            .padding(.leading, 14).accessibilityHidden(true).allowsHitTesting(false)
                    }
                }
                .id(language.code)
            }
        }
        .background(palette.surface, in: Theme.Shape.panel)
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
    }

    @ViewBuilder
    private func languageRow(_ language: ReadingLanguage, selected: Bool, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            HStack(spacing: Theme.Spacing.md) {
                Text(websitePreview && language.code == "sw" ? "🇹🇿" : language.flag).appFont(.title2).frame(
                    width: 32, alignment: .leading
                ).accessibilityHidden(true)
                Text(language.name)
                    .appFont(.headline)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.76)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            }
            .environment(\.layoutDirection, direction)
            .frame(
                maxWidth: .infinity, minHeight: rowHeight,
                alignment: direction == .rightToLeft ? .trailing : .leading
            )
            .environment(\.layoutDirection, .leftToRight)
            .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: direction)
            .padding(.horizontal, Theme.Spacing.lg)
            .foregroundStyle(selected ? palette.onInteractive : palette.textPrimary)
            .modifier(LanguagePickerGlassSurface(website: redEarthPresentation, selected: selected, row: true))
            .contentShape(.capsule)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("\(identifierPrefix).\(language.code)")
        if #available(iOS 26.0, *), redEarthPresentation, !reduceTransparency {
            button.buttonStyle(.plain)
        } else if redEarthPresentation {
            button.buttonStyle(LanguagePickerPressStyle())
        } else {
            button.buttonStyle(QuietPressStyle())
        }
    }
}

/// Native scroll-position is the single highlighted-row identity. Only a real
/// user scroll that reaches idle can commit it; programmatic snaps and new
/// touches invalidate the previous pending commit.
struct LanguageDialRelease {
    private(set) var pending: UUID?
    private var interacting = false
    var acceptsTap: Bool { !interacting && pending == nil }

    mutating func track() { pending = nil }
    mutating func interact() {
        interacting = true
        pending = nil
    }
    mutating func settle() -> Bool {
        guard interacting else { return false }
        interacting = false
        pending = UUID()
        return true
    }
    mutating func centerChangedWhileSettling() {
        if pending != nil { pending = UUID() }
    }
    func canCommit(_ ticket: UUID) -> Bool { !interacting && pending == ticket }
    mutating func cancel() {
        interacting = false
        pending = nil
    }

    static func code(for id: String?, looping: Bool, available: Set<String>, cycles: Int) -> String? {
        guard let id else { return nil }
        if !looping { return available.contains(id) ? id : nil }
        let parts = id.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let cycle = Int(parts[0]), String(cycle) == parts[0],
            (0..<cycles).contains(cycle), available.contains(String(parts[1]))
        else { return nil }
        return String(parts[1])
    }
}

struct LanguageDialFade {
    struct Stop {
        let location: CGFloat
        let opacity: Double
    }
    let stops: [Stop]
    var requestStops: [Stop] { Array(stops.prefix(6)) + [.init(location: 1, opacity: 1)] }

    init(height: CGFloat, searchHeight: CGFloat, rowHeight: CGFloat) {
        let available = max(1, height)
        // Keep the top fully transparent underneath the actual measured search
        // field, then ease in over nearly a full row. Never overlap bottom fade.
        let start = min(0.42, max(0, searchHeight / available))
        let end = max(start, min(0.53, max(0.21, (searchHeight + max(32, rowHeight)) / available)))
        func top(_ t: CGFloat, _ alpha: Double) -> Stop {
            .init(location: start + (end - start) * t, opacity: alpha)
        }
        stops = [
            .init(location: 0, opacity: 0), top(0, 0), top(0.25, 0.12), top(0.5, 0.5),
            top(0.75, 0.88), top(1, 1), .init(location: 0.78, opacity: 1),
            .init(location: 0.89, opacity: 0.5), .init(location: 1, opacity: 0),
        ]
    }
}

private struct SettingsLanguageSearchSurface: ViewModifier {
    let enabled: Bool
    let website: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content.modifier(LanguagePickerGlassSurface(website: website, selected: false, row: false))
        } else {
            content
        }
    }
}

struct LanguageListEdgeFade: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let enabled: Bool
    var edgePoints: CGFloat = 24
    @ViewBuilder func body(content: Content) -> some View {
        if enabled && !reduceTransparency {
            content.mask {
                GeometryReader { geometry in
                    let edge = min(0.16, edgePoints / max(1, geometry.size.height))
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: edge),
                            .init(color: .black, location: 1 - edge),
                            .init(color: .clear, location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                }
            }
        } else {
            content
        }
    }
}

struct LanguagePickerPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reducedMotion ? 0.96 : 1)
            .animation(reducedMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

private struct LanguagePickerGlassSurface: ViewModifier {
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let website: Bool
    let selected: Bool
    let row: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if website {
            if !selected {
                content.readerControlSurface(in: Capsule())
            } else if reduceTransparency {
                content.background(palette.interactive, in: Capsule())
            } else if #available(iOS 26.0, *) {
                content.glassEffect(.regular.tint(palette.interactive.opacity(0.91)).interactive(), in: .capsule)
            } else {
                content.background(palette.interactive, in: Capsule())
            }
        } else {
            content.background {
                if reduceTransparency {
                    Capsule().fill(selected ? palette.interactive : palette.surface)
                } else if #available(iOS 26.0, *) {
                    if row {
                        Capsule().fill(.clear).glassEffect(
                            .regular.tint(selected ? palette.interactive.opacity(0.91) : palette.surface.opacity(0.20))
                                .interactive(), in: .capsule)
                    } else {
                        Capsule().fill(.clear).glassEffect(.regular, in: .capsule)
                    }
                } else if selected {
                    Capsule().fill(palette.interactive)
                } else {
                    Capsule().fill(.regularMaterial)
                }
            }
        }
    }
}

#Preview {
    LanguagePickerView(selection: .constant("en"))
}
