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
    @State private var userScrolling = false
    @State private var settledLanguage: String?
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
    @ScaledMetric(relativeTo: .headline) private var rowHeight: CGFloat = 58
    @ScaledMetric(relativeTo: .body) private var searchHeight: CGFloat = 44

    init(
        selection: Binding<String>, available: [String]? = nil,
        title: LocalizedStringKey? = "la2.language", identifierPrefix: String = "onboarding.language",
        onboardingRequestID: String? = nil, redEarthPresentation: Bool = false, settingsList: Bool = false
    ) {
        _selection = selection
        _initialLanguage = State(initialValue: selection.wrappedValue)
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW || HADITHLY_FUNCTIONAL_LOCAL_PREVIEW)
        let website = AutomationContext.allows("-NativeFinishingFixture") || AppMode.isFunctionalLocalPreview
        #else
        let website = false
        #endif
        websitePreview = website
        self.redEarthPresentation = redEarthPresentation || website
        self.available = available
        self.onboardingRequestID = onboardingRequestID
        _onboardingRequestCompleted = State(initialValue: onboardingRequestID.map { LanguageRequestReceipt.onboardingCompleted($0) } ?? false)
        if website {
            let options = SupportedLanguages.websiteOrdered(available: available)
            let first = options.first { $0.code == selection.wrappedValue } ?? options.first
            _dialCenter = State(initialValue: first.map { "\(Self.dialCycles / 2):\($0.code)" })
        }
        self.title = title
        self.identifierPrefix = identifierPrefix
        self.settingsList = settingsList
    }

    private var languages: [ReadingLanguage] {
        if websitePreview {
            SupportedLanguages.websiteOrdered(available: available, resolvedSuggestions: languageSuggestions)
        } else {
            SupportedLanguages.ordered(available: available)
        }
    }

    private struct DialEntry: Identifiable {
        let language: ReadingLanguage
        let cycle: Int?
        var id: String { cycle.map { "\($0):\(language.code)" } ?? language.code }
    }

    private var dialEntries: [DialEntry] {
        guard !languages.isEmpty else { return [] }
        if websitePreview {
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
        guard let id else { return nil }
        return websitePreview ? id.split(separator: ":").last.map(String.init) : id
    }

    private func middleDialID(for code: String) -> String {
        websitePreview ? "\(Self.dialCycles / 2):\(code)" : code
    }

    private func closestDialID(for code: String) -> String {
        let rows = dialEntries
        let center = rows.firstIndex { $0.id == dialCenter } ?? rows.count / 2
        return rows.enumerated().filter { $0.element.language.code == code }
            .min { abs($0.offset - center) < abs($1.offset - center) }?.element.id ?? middleDialID(for: code)
    }

    private func choose(_ code: String, scroll: Bool, dialID: String? = nil) {
        if (websitePreview || settingsList), selection != code { AppHaptics.selection() }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.32)) {
            if scroll { dialCenter = dialID ?? closestDialID(for: code) }
            if selection != code { selection = code }
        }
    }

    private func rebaseDial(_ id: String) {
        guard websitePreview,
              let code = dialCode(for: id), id != middleDialID(for: code) else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { dialCenter = middleDialID(for: code) }
    }

    private func chooseSearchResult(_ code: String) {
        searchFocused = false
        query = ""
        initialLanguage = code
        settledLanguage = nil
        userScrolling = false
        dialCenter = websitePreview ? middleDialID(for: code) : nil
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
        guard available == nil, !onboardingRequestCompleted, websitePreview || onboardingRequestID != nil else { return false }
        // The existing visual UI-test fixture can open its non-submitting sheet.
        if websitePreview && AutomationContext.allows("-NativeFinishingFixture") { return true }
        if LanguageRequestTransport.endpoint(configured: environment?.config.convexURL) != nil { return true }
        guard let config = environment?.config else { return false }
        return LanguageRequestTransport.hostedAvailable(configured: config.convexURL, enabled: config.languageRequestsEnabled)
    }
    private var revealRequest: Bool { requestAvailable && (lingered || (filtering && matchingLanguages.isEmpty)) }
    private var showClear: Bool {
        websitePreview ? !query.isEmpty && (query.count >= 2 || matchingLanguages.isEmpty) : !query.isEmpty
    }

    private var usesDial: Bool {
        if settingsList { return false }
        if #available(iOS 26.0, *) { return !voiceOver && !reduceMotion && !typeSize.isAccessibilitySize }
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
                Text(title)
                    .appFont(.largeTitle, weight: .bold)
                    .contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Theme.Spacing.xl)
                    .modifier(OnboardingStagger(index: 0, count: 3))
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
                        searchBar.modifier(OnboardingStagger(index: 1, count: 3))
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
                            VStack(spacing: 0) {
                                Color.clear.frame(height: searchHeight + Theme.Spacing.sm)
                                palette.background.opacity(0.16)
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
        .onChange(of: onboardingRequestID) { _, session in
            onboardingRequestCompleted = session.map { LanguageRequestReceipt.onboardingCompleted($0) } ?? false
        }
        .onChange(of: selection) { _, code in
            guard websitePreview, !settingsList, !userScrolling, !filtering, dialCode(for: dialCenter) != code else { return }
            dialCenter = closestDialID(for: code)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: revealRequest)
        .task(id: revealRequest) {
            guard revealRequest else { requestTextVisible = false; return }
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(110)) }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { requestTextVisible = true }
        }
        .task {
            guard requestAvailable, !lingered else { return }
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            lingered = true
        }
        .sheet(isPresented: $showingRequest) {
            LanguageRequestView(query: query, onboardingRequestID: onboardingRequestID) {
                if onboardingRequestID != nil { onboardingRequestCompleted = true }
            }
        }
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
                        if websitePreview, results.count == 1 { chooseSearchResult(results[0].code) }
                        else { searchFocused = false }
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
                userScrolling = false
                settledLanguage = nil
            }
        }
    }

    @ViewBuilder private var searchResults: some View {
        let results = matchingLanguages
        if results.isEmpty {
            if websitePreview {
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
            .scrollClipDisabled()
            .modifier(LanguageListEdgeFade(enabled: redEarthPresentation && !settingsList))
        }
    }

    @available(iOS 26.0, *)
    private var dial: some View {
        GeometryReader { viewport in
            let height = viewport.size.height
            let inset = max(0, (height - rowHeight) / 2)
            ScrollView(.vertical) {
                LazyVStack(spacing: Theme.Spacing.xs) {
                    ForEach(dialEntries) { entry in
                        languageRow(entry.language, selected: (dialCenter ?? middleDialID(for: selection)) == entry.id) {
                            userScrolling = false
                            settledLanguage = nil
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
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned(anchor: .center))
            .defaultScrollAnchor(
                UnitPoint(x: 0.5, y: CGFloat(dialEntries.firstIndex { $0.id == dialCenter } ?? dialEntries.count / 2)
                    / CGFloat(max(1, dialEntries.count - 1))),
                for: .initialOffset
            )
            .scrollPosition(id: $dialCenter, anchor: .center)
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting {
                    userScrolling = true
                    settledLanguage = nil
                } else if phase == .idle {
                    if userScrolling {
                        userScrolling = false
                        if websitePreview {
                            let rows = dialEntries
                            let center = (context.geometry.visibleRect.midY - inset - rowHeight / 2)
                                / (rowHeight + Theme.Spacing.xs)
                            if center.isFinite, !rows.isEmpty {
                                let index = Int(max(0, min(CGFloat(rows.count - 1), center.rounded())))
                                let entry = rows[index]
                                choose(entry.language.code, scroll: false)
                                var transaction = Transaction()
                                transaction.disablesAnimations = true
                                withTransaction(transaction) { dialCenter = middleDialID(for: entry.language.code) }
                            } else if let id = dialCenter, let code = dialCode(for: id) {
                                choose(code, scroll: false)
                                rebaseDial(id)
                            }
                        } else {
                            settledLanguage = dialCenter
                        }
                    } else if let id = dialCenter, dialCode(for: id) == selection {
                        rebaseDial(id)
                    }
                }
            }
            .task(id: settledLanguage) {
                guard settledLanguage != nil else { return }
                await Task.yield()
                guard !Task.isCancelled, !userScrolling, !filtering,
                      let id = dialCenter, let code = dialCode(for: id) else { return }
                choose(code, scroll: false)
                rebaseDial(id)
            }
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: min(0.32, max(44, searchHeight) / max(1, height))),
                        .init(
                            color: .black, location: min(0.48, max(0.21, (searchHeight + rowHeight) / max(1, height)))),
                        .init(color: .black, location: 0.79),
                        .init(color: .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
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
            .scrollClipDisabled()
            .modifier(LanguageListEdgeFade(enabled: redEarthPresentation && !settingsList))
            .onAppear { scroll.scrollTo(selection, anchor: .center) }
        }
    }

    /// A settings list is a deliberate tap, not a scroll-to-select dial. Keep
    /// the same supported catalogue, recommendations and search behavior.
    private func settingsRows(_ options: [ReadingLanguage], search: Bool) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(options) { language in
                Button {
                    if search { chooseSearchResult(language.code) }
                    else { choose(language.code, scroll: false) }
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(language.name).appFont(.body)
                            if let localized = locale.localizedString(forIdentifier: language.code),
                               localized.compare(language.name, options: [.caseInsensitive, .diacriticInsensitive], locale: locale) != .orderedSame {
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
                Text(websitePreview && language.code == "sw" ? "🇹🇿" : language.flag).appFont(.title2).frame(width: 32, alignment: .leading).accessibilityHidden(true)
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
    @ViewBuilder func body(content: Content) -> some View {
        if enabled && !reduceTransparency {
            content.mask {
                GeometryReader { geometry in
                    let edge = min(0.16, 24 / max(1, geometry.size.height))
                    LinearGradient(stops: [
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
