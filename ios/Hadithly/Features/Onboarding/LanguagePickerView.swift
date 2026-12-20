import SwiftUI

struct LanguagePickerView: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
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
    private let languages: [ReadingLanguage]
    private let title: LocalizedStringKey?
    private let identifierPrefix: String
    @ScaledMetric(relativeTo: .headline) private var rowHeight: CGFloat = 58
    @ScaledMetric(relativeTo: .body) private var searchHeight: CGFloat = 44

    init(
        selection: Binding<String>, available: [String]? = nil,
        title: LocalizedStringKey? = "la2.language", identifierPrefix: String = "onboarding.language"
    ) {
        _selection = selection
        _initialLanguage = State(initialValue: selection.wrappedValue)
        languages = SupportedLanguages.ordered(available: available)
        self.title = title
        self.identifierPrefix = identifierPrefix
    }

    private var dialLanguages: [ReadingLanguage] {
        guard !languages.isEmpty else { return [] }
        let selected = languages.firstIndex { $0.code == initialLanguage } ?? 0
        let start = (selected - languages.count / 2 + languages.count) % languages.count
        return Array(languages[start...]) + Array(languages[..<start])
    }

    private func choose(_ code: String, scroll: Bool) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.32)) {
            if scroll { dialCenter = code }
            if selection != code { selection = code }
        }
    }

    private var filtering: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var usesDial: Bool {
        if #available(iOS 26.0, *) { return !voiceOver && !reduceMotion && !typeSize.isAccessibilitySize }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            if let title, !searchFocused && !filtering {
                Text(title)
                    .appFont(.largeTitle, weight: .bold)
                    .contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Theme.Spacing.xl)
            }
            if languages.isEmpty {
                ContentUnavailableView("Unavailable", systemImage: "character.bubble")
            } else {
                ZStack(alignment: .top) {
                    if #available(iOS 26.0, *), usesDial, !filtering {
                        dial
                    }
                    VStack(spacing: Theme.Spacing.sm) {
                        searchBar
                        if filtering {
                            searchResults
                        } else if !usesDial {
                            linearPicker
                        }
                    }
                }
            }
        }
        .padding(.top, Theme.Spacing.md)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity, alignment: .top)
        .foregroundStyle(palette.textPrimary)
    }

    private var searchBar: some View {
        HStack(spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "magnifyingglass")
                    .accessibilityHidden(true)
                TextField("Search", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { searchFocused = false }
                    .accessibilityIdentifier("\(identifierPrefix).search")
                if !query.isEmpty {
                    Button {
                        query = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 44, height: 44)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                    .accessibilityIdentifier("\(identifierPrefix).clear")
                }
            }
            .padding(.leading, Theme.Spacing.lg)
            .padding(.trailing, query.isEmpty ? Theme.Spacing.lg : 0)
            .frame(minHeight: max(44, searchHeight))
            .background {
                if reduceTransparency {
                    Capsule().fill(palette.surface)
                } else if #available(iOS 26.0, *) {
                    Capsule().fill(.clear).glassEffect(.regular, in: .capsule)
                } else {
                    Capsule().fill(.regularMaterial)
                }
            }
            if searchFocused {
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
        let results = SupportedLanguages.matching(query, in: languages, locale: locale)
        if results.isEmpty {
            ContentUnavailableView.search(text: query)
                .accessibilityIdentifier("\(identifierPrefix).empty")
        } else {
            ScrollView {
                LazyVStack(spacing: Theme.Spacing.sm) {
                    ForEach(results) { language in
                        languageRow(language, selected: selection == language.code) {
                            searchFocused = false
                            query = ""
                            initialLanguage = language.code
                            dialCenter = nil
                            choose(language.code, scroll: false)
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.vertical, Theme.Spacing.sm)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    @available(iOS 26.0, *)
    private var dial: some View {
        GeometryReader { viewport in
            let height = viewport.size.height
            let inset = max(0, (height - rowHeight) / 2)
            ScrollView(.vertical) {
                VStack(spacing: Theme.Spacing.xs) {
                    ForEach(dialLanguages) { language in
                        languageRow(language, selected: (dialCenter ?? selection) == language.code) {
                            userScrolling = false
                            settledLanguage = nil
                            choose(language.code, scroll: true)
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
                        .id(language.code)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.vertical, inset)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned(anchor: .center))
            .defaultScrollAnchor(
                UnitPoint(x: 0.5, y: CGFloat(languages.count / 2) / CGFloat(max(1, languages.count - 1))),
                for: .initialOffset
            )
            .scrollPosition(id: $dialCenter, anchor: .center)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting {
                    userScrolling = true
                    settledLanguage = nil
                } else if phase == .idle, userScrolling {
                    userScrolling = false
                    settledLanguage = dialCenter
                }
            }
            .task(id: settledLanguage) {
                guard let code = settledLanguage, selection != code else { return }
                await Task.yield()
                guard !Task.isCancelled, dialCenter == code, !userScrolling else { return }
                choose(code, scroll: false)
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
            .scrollDismissesKeyboard(.interactively)
            .onAppear { scroll.scrollTo(selection, anchor: .center) }
        }
    }

    private func languageRow(_ language: ReadingLanguage, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.md) {
                Text(language.flag).appFont(.title2).frame(width: 32, alignment: .leading).accessibilityHidden(true)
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
            .background {
                if reduceTransparency {
                    Capsule().fill(selected ? palette.interactive : palette.surface)
                } else if #available(iOS 26.0, *) {
                    Capsule().fill(.clear)
                        .glassEffect(
                            .regular.tint(selected ? palette.interactive.opacity(0.91) : palette.surface.opacity(0.20))
                                .interactive(), in: .capsule)
                } else if selected {
                    Capsule().fill(palette.interactive)
                } else {
                    Capsule().fill(.regularMaterial)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(QuietPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("\(identifierPrefix).\(language.code)")
    }
}

#Preview {
    LanguagePickerView(selection: .constant("en"))
}
