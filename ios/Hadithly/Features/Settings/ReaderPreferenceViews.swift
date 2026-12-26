import SwiftUI

private let readerArabicTypePreview = "اقرأ النص الأصلي، وافهم معناه بلغتك، وتابع القراءة بالخط الذي يناسبك."

enum ReaderPreferencePanel: String, Hashable {
    case arabic = "Arabic type"
    case translation = "Translation"
    case appearance = "Appearance"
}

struct ReaderLanguagePicker: View {
    let languages: [ReadingLanguage]
    let selection: Binding<String>

    var body: some View {
        Picker("Language", selection: selection) {
            ForEach(languages) { language in
                Text(verbatim: language.name)
                    .tag(language.code)
                    .accessibilityIdentifier("reader.language.\(language.code)")
            }
        }
    }
}

struct ReaderQuickSettings: View {
    let unifiedReading: Bool
    @Binding var language: String
    let publishedLocales: [String]?
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.readerSystemDark) private var readerSystemDark
    @Environment(\.readerBrightnessSession) private var brightness
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.locale) private var locale
    @State private var showsSizeFeedback = false
    @State private var sizeFeedbackRevision = 0

    private var store: PreferencesStore { environment.preferences }

    private var readingLanguage: some View {
        let current = SupportedLanguages.language(for: language)
        let available = unifiedReading ? (publishedLocales ?? []) + ["ar", language] : publishedLocales
        return Menu {
            ReaderLanguagePicker(languages: SupportedLanguages.ordered(available: available), selection: $language)
                .pickerStyle(.inline)
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                LabeledContent("Reading language") {
                    Text(verbatim: current.name).foregroundStyle(palette.textSecondary)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
            }
            .foregroundStyle(palette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, Theme.Spacing.lg)
            .background(.thinMaterial, in: Theme.Shape.control)
        }
        .accessibilityLabel("Reading language")
        .accessibilityValue(Text(verbatim: current.name))
        .accessibilityIdentifier("reader.translationLanguages")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                readingLanguage
                HStack(spacing: Theme.Spacing.sm) {
                    HStack(spacing: 0) {
                        sizeButton(larger: false)
                        Divider().frame(height: 28)
                        sizeButton(larger: true)
                    }
                    .background(.thinMaterial, in: Capsule())
                    .overlay(alignment: .bottom) {
                        if showsSizeFeedback { sizeFeedback.offset(y: 10) }
                    }
                    Menu {
                        Picker("Page turn", selection: Binding(
                            get: { environment.readerExperience.pageTransition },
                            set: { environment.readerExperience.pageTransition = $0 }
                        )) {
                            ForEach(ReaderPageTransition.allCases, id: \.self) { mode in
                                Label(LocalizedStringKey(mode.title), systemImage: mode.symbol).tag(mode)
                            }
                        }
                    } label: {
                        Image(systemName: "book.pages")
                            .frame(width: 64, height: 48)
                            .background(.thinMaterial, in: Capsule())
                    }
                    .accessibilityLabel(Text("Page turn"))
                    .accessibilityValue(Text(LocalizedStringKey(environment.readerExperience.pageTransition.title)))
                    .accessibilityIdentifier("reader.pageTransition")
                }
                if let brightness {
                    HStack(spacing: Theme.Spacing.md) {
                        Image(systemName: "sun.min.fill").font(.caption)
                        Slider(value: Binding(get: { brightness.value }, set: { brightness.set($0) }), in: 0.05...1)
                            .accessibilityLabel("Brightness")
                            .accessibilityValue(Text(brightness.value.formatted(.percent.precision(.fractionLength(0)))))
                            .accessibilityIdentifier("reader.brightness")
                        Image(systemName: "sun.max.fill").font(.body)
                    }
                    .foregroundStyle(palette.textSecondary)
                    .tint(palette.interactive)
                    .padding(.horizontal, Theme.Spacing.xs)
                }
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: Theme.Spacing.sm),
                        count: dynamicTypeSize.isAccessibilitySize ? 2 : 3), spacing: Theme.Spacing.sm
                ) {
                    ForEach(ReaderPreset.allCases, id: \.self) { preset in
                        let sample = ReaderPalette.resolved(preset, dark: true)
                        let selected = selectedPreset == preset
                        Button {
                            store.selectReaderPreset(preset)
                            if store.preferences.localAppearance?.appearance != .dark {
                                store.setReaderAppearance(.dark)
                            }
                        } label: {
                            VStack(spacing: Theme.Spacing.xs) {
                                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                                    Text("Aa").font(Theme.translation(21, preset.fonts.translation))
                                    Text("ع").font(Theme.arabic(21, preset.fonts.arabic))
                                }
                                .accessibilityHidden(true)
                                Text(preset.sceneName).appFont(.caption)
                                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                            }
                            .foregroundStyle(sample.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 70)
                            .padding(.vertical, Theme.Spacing.xs)
                            .background {
                                GeometryReader { proxy in
                                    if reduceTransparency {
                                        sample.background
                                    } else {
                                        Image(preset.sceneAsset)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: proxy.size.width, height: proxy.size.height)
                                            .overlay(sample.background.opacity(0.58))
                                    }
                                }
                                .clipShape(Theme.Shape.control)
                            }
                            .overlay(
                                Theme.Shape.control.stroke(
                                    selected ? palette.interactive : palette.divider, lineWidth: selected ? 3 : 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(preset.sceneName))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("reader.quickTheme.\(preset.rawValue)")
                    }
                }
                ReaderPreferenceSections(
                    prefix: "reader", inQuickSettings: true, unifiedReading: unifiedReading, readingLocale: language)
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.sm)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .foregroundStyle(palette.textPrimary)
        .task(id: sizeFeedbackRevision) {
            guard sizeFeedbackRevision > 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { showsSizeFeedback = false }
        }
    }

    private var selectedPreset: ReaderPreset {
        store.preferences.readerScenery(systemDark: readerSystemDark ?? (colorScheme == .dark))
    }

    private var sizeFeedback: some View {
        let preferences = store.preferences
        let steps = preferences.arabicVisible ? ArabicTypeSize.steps : [14.0, 16, 18, 20, 22]
        let size = preferences.arabicVisible ? preferences.arabicFontSize : preferences.translationFontSize
        let selected = steps.indices.min(by: { abs(steps[$0] - size) < abs(steps[$1] - size) }) ?? 0
        return HStack(spacing: Theme.Spacing.xs) {
            ForEach(steps.indices, id: \.self) { index in
                Circle().fill(palette.interactive.opacity(index <= selected ? 0.8 : 0.2)).frame(width: 4, height: 4)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func sizeButton(larger: Bool) -> some View {
        let preferences = store.preferences
        let canChangeArabic = preferences.arabicVisible && (larger ? preferences.arabicFontSize < ReaderPreferences.maxArabicFontSize : preferences.arabicFontSize > ReaderPreferences.minArabicFontSize)
        let canChangeTranslation = preferences.translationVisible && (larger ? preferences.translationFontSize < 22 : preferences.translationFontSize > 14)
        let arabicSize = localizedReaderTypeSize(preferences.arabicFontSize, locale: locale)
        let translationSize = localizedReaderTypeSize(preferences.translationFontSize, locale: locale)
        let sizeValue = preferences.arabicVisible && preferences.translationVisible
            ? "\(AppLocalization.string("Arabic type", locale: locale)): \(arabicSize), \(AppLocalization.string("Translation", locale: locale)): \(translationSize)"
            : preferences.arabicVisible ? arabicSize : translationSize
        return Button {
            store.stepVisibleTextSize(larger: larger)
            showsSizeFeedback = true
            sizeFeedbackRevision += 1
        } label: {
            Image(systemName: larger ? "textformat.size.larger" : "textformat.size.smaller")
                .fontWeight(.bold)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canChangeArabic && !canChangeTranslation)
        .accessibilityLabel(Text(LocalizedStringKey(larger ? "Larger type" : "Smaller type")))
        .accessibilityValue(Text(verbatim: sizeValue))
        .accessibilityIdentifier("reader.quickSize.\(larger ? "larger" : "smaller")")
    }
}

struct ReadingTextPicker: View {
    let store: PreferencesStore
    let prefix: String
    @Environment(\.locale) private var locale

    var body: some View {
        LabeledContent("Show on page") {
            Picker(
                "Show on page",
                selection: Binding(
                    get: { store.preferences.readingTextMode },
                    set: { store.setReadingTextMode($0) }
                )
            ) {
                Text("Arabic").tag(ReadingTextMode.arabic)
                Text("Translation").tag(ReadingTextMode.translation)
                Text(
                    verbatim: AppLocalization.string("Arabic", locale: locale) + " + "
                        + AppLocalization.string("Translation", locale: locale)
                ).tag(ReadingTextMode.both)
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
        .frame(minHeight: 44)
        .accessibilityIdentifier("\(prefix).readingText")
    }
}

struct AutomaticTranslationControl: View {
    let store: PreferencesStore
    let prefix: String
    var draft: Binding<Bool>? = nil
    var compact = false
    @Environment(\.readerPalette) private var palette

    var body: some View {
        let audience = store.translationAudience()
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Toggle(
                "Automatic translation",
                isOn: draft
                    ?? Binding(
                        get: { store.readerSnapshot.automaticTranslationChoice == true },
                        set: { value in
                            if let audience { store.setAutomaticTranslation(value, for: audience) }
                        }
                    )
            )
            .disabled(audience == nil)
            .accessibilityIdentifier("\(prefix).automaticTranslation")
            if compact {
                Text("AI translations may contain errors.")
                    .appFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                SettingsDisclosure("About AI translations", identifier: "\(prefix).automaticTranslation.details") {
                    Text(
                        "Translate missing text automatically, within your allowance. Turn off to translate on request."
                    )
                    Text("AI translations are labeled and may contain errors. Source details appear when available.")
                }
            } else {
                Text("Translate missing text automatically, within your allowance. Turn off to translate on request.")
                    .appFont(.footnote)
                Text("AI translations are labeled and may contain errors. Source details appear when available.")
                    .appFont(.footnote)
            }
        }
    }
}

struct ReaderPreferenceSections: View {
    let prefix: String
    var inQuickSettings = false
    var unifiedReading = false
    var readingLocale: String?
    var onLanguage: (String) -> Void = { _ in }
    var publishedLocales: [String]?
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale

    private var store: PreferencesStore { environment.preferences }

    var body: some View {
        if inQuickSettings {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                VStack(spacing: 0) {
                    link(.arabic, value: "\(AppLocalization.string(store.preferences.arabicFont.displayName, locale: locale)) · \(localizedReaderTypeSize(store.preferences.arabicFontSize, locale: locale))")
                    .padding(Theme.Spacing.lg)
                    Divider().padding(.leading, Theme.Spacing.lg)
                    let language = readingLocale ?? store.preferences.translationLocale
                    let size = localizedReaderTypeSize(store.preferences.translationFontSize, locale: locale)
                    link(.translation, value: "\(language.uppercased()) · \(size)")
                    .padding(Theme.Spacing.lg)
                    Divider().padding(.leading, Theme.Spacing.lg)
                    link(.appearance, value: store.preferences.readerScenery(systemDark: palette.isDark).sceneName)
                        .padding(Theme.Spacing.lg)
                }
                .background(.thinMaterial, in: Theme.Shape.control)
                AutomaticTranslationControl(store: store, prefix: prefix)
                    .padding(Theme.Spacing.lg)
                    .background(.thinMaterial, in: Theme.Shape.control)
                publisherExplanationToggle
                    .padding(Theme.Spacing.lg)
                    .background(.thinMaterial, in: Theme.Shape.control)
                if !unifiedReading {
                    Text("Show on page").appFont(.subheadline).foregroundStyle(palette.textSecondary).padding(
                        .top, Theme.Spacing.sm)
                VStack(spacing: 0) {
                        visibilityToggle("Arabic", arabic: true).padding(Theme.Spacing.lg)
                        Divider().padding(.leading, Theme.Spacing.lg)
                        visibilityToggle("Translation", arabic: false).padding(Theme.Spacing.lg)
                }
                    .background(.thinMaterial, in: Theme.Shape.control)
                    Text("At least one text layer stays visible.").appFont(.caption).foregroundStyle(
                        palette.textSecondary)
                }
            }
        } else {
            Section("Reader settings") {
                link(.arabic, value: "\(AppLocalization.string(store.preferences.arabicFont.displayName, locale: locale)) · \(localizedReaderTypeSize(store.preferences.arabicFontSize, locale: locale))")
                link(.translation, value: "\(store.preferences.translationLocale.uppercased()) · \(localizedReaderTypeSize(store.preferences.translationFontSize, locale: locale))")
                if prefix != "reader" {
                    link(.appearance, value: store.preferences.readerScenery(systemDark: palette.isDark).sceneName)
                }
            }
            if prefix == "settings" {
                Section {
                    AutomaticTranslationControl(store: store, prefix: prefix, compact: true)
                }
            }
            Section {
                visibilityToggle("Arabic", arabic: true)
                visibilityToggle("Translation", arabic: false)
                publisherExplanationToggle
            } header: {
                Text("Show on page")
            } footer: {
                Text("At least one text layer stays visible.")
            }
        }
    }

    private var publisherExplanationToggle: some View {
        Toggle(
            "Show publisher explanations",
            isOn: Binding(
                get: { store.preferences.showsPublisherExplanation },
                set: { store.setShowsPublisherExplanation($0) }
            )
        )
        .accessibilityIdentifier("\(prefix).publisherExplanation")
    }

    private func link(_ panel: ReaderPreferencePanel, value: String) -> some View {
        Group {
            if prefix == "reader" {
                NavigationLink(value: panel) { row(panel, value: value) }
            } else {
                NavigationLink {
                    ReaderPreferenceDetail(
                        panel: panel, prefix: prefix, onLanguage: onLanguage, publishedLocales: publishedLocales)
                } label: { row(panel, value: value) }
            }
        }
        .accessibilityIdentifier("\(prefix).settings.\(panel == .arabic ? "arabic" : panel == .appearance ? "appearance" : "translation")")
    }

    private func row(_ panel: ReaderPreferencePanel, value: String) -> some View {
        HStack {
            Text(LocalizedStringKey(unifiedReading && panel == .translation ? "Text and translations" : panel.rawValue))
            Spacer()
            Text(value).appFont(.subheadline).foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.trailing)
            if inQuickSettings {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold)).foregroundStyle(palette.textSecondary)
            }
        }
        .foregroundStyle(palette.textPrimary)
    }

    private func visibilityToggle(_ title: String, arabic: Bool) -> some View {
        Toggle(LocalizedStringKey(title), isOn: Binding(
            get: { arabic ? store.preferences.arabicVisible : store.preferences.translationVisible },
            set: { value in
                if !store.setVisibility(arabic: arabic ? value : nil, translation: arabic ? nil : value) {
                    ReaderHapticDispatcher.trigger(.layersRejected)
                }
            }
        ))
        .foregroundStyle(palette.textPrimary)
        .accessibilityIdentifier("\(prefix).visibility.\(arabic ? "arabic" : "translation")")
    }
}

struct ReaderPreferenceDetail: View {
    var typographyOnly = false
    let panel: ReaderPreferencePanel
    let prefix: String
    var onLanguage: (String) -> Void = { _ in }
    var publishedLocales: [String]?
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ScaledMetric(relativeTo: .body) private var fontChoiceSize: CGFloat = 17
    @State private var showingCustomization = false
    @State private var fontsExpanded = false
    @State private var languagesExpanded = false

    private var store: PreferencesStore { environment.preferences }
    private var preferences: ReaderPreferences { store.preferences }
    private var usesRTLLabels: Bool { LocaleFallback.isRTL(locale.identifier) }
    private var pinsPreview: Bool {
        prefix == "reader" && panel != .appearance &&
        !dynamicTypeSize.isAccessibilitySize && verticalSizeClass != .compact &&
        (panel != .arabic || preferences.arabicFontSize <= 34)
    }

    var body: some View {
        if panel == .appearance {
            AppearanceView(readerOnly: true)
        } else {
            typeSettings
        }
    }

    private var typeSettings: some View {
        SettingsList(panel.rawValue, usesReaderSeparators: prefix == "reader") {
            switch panel {
            case .appearance: EmptyView()
            case .arabic:
                customizeButton
                Section {
                    if !pinsPreview { previewWithEdge }
                    Stepper(onIncrement: preferences.arabicFontSize < ReaderPreferences.maxArabicFontSize ? {
                        store.setArabicFontSize(ArabicTypeSize.stepUp(from: preferences.arabicFontSize))
                    } : nil, onDecrement: preferences.arabicFontSize > ReaderPreferences.minArabicFontSize ? {
                        store.setArabicFontSize(ArabicTypeSize.stepDown(from: preferences.arabicFontSize))
                    } : nil) {
                        sizeLabel(preferences.arabicFontSize)
                    }
                    .accessibilityLabel("Arabic type size")
                    .accessibilityIdentifier("\(prefix).arabicSize")
                } header: {
                    if !pinsPreview { Text("Preview") }
                }
                Section {
                    pickerHeader("Arabic font", value: preferences.arabicFont.displayName,
                                 expanded: $fontsExpanded, identifier: "\(prefix).fonts")
                    if fontsExpanded {
                        ForEach(ArabicFont.allCases, id: \.self) { font in
                            choice(font.displayName, selected: preferences.arabicFont == font,
                                   font: Theme.arabic(fontChoiceSize, font), sample: "الحديث",
                                   sampleFont: Theme.arabic(fontChoiceSize * 1.3, font),
                                   identifier: "\(prefix).font.\(font.rawValue)") { store.setArabicFont(font) }
                        }
                    }
                }
            case .translation:
                customizeButton
                Section {
                    if !pinsPreview { previewWithEdge }
                    Stepper(value: Binding(
                        get: { preferences.translationFontSize },
                        set: { store.setTranslationFontSize($0) }
                    ), in: 14...22, step: 2) {
                        sizeLabel(preferences.translationFontSize)
                    }
                    .accessibilityLabel("Translation type size")
                    .accessibilityIdentifier("\(prefix).translationSize")
                } header: {
                    if !pinsPreview { Text("Preview") }
                }
                Section {
                    pickerHeader("Translation Font", value: preferences.translationFont.displayName,
                                 expanded: $fontsExpanded, identifier: "\(prefix).translationFonts")
                    if fontsExpanded {
                        ForEach(TranslationFont.allCases, id: \.self) { font in
                            choice(font.displayName, selected: preferences.translationFont == font,
                                   font: usesRTLLabels ? nil : Theme.translation(fontChoiceSize, font),
                                   identifier: "\(prefix).translationFont.\(font.rawValue)") { store.setTranslationFont(font) }
                        }
                    }
                }
                if !typographyOnly {
                Section {
                        let languages = SupportedLanguages.ordered(available: publishedLocales)
                    let currentLanguage = languages.first { $0.code == preferences.translationLocale }
                    pickerHeader(
                        "Translation Language", value: currentLanguage?.name ?? preferences.translationLocale,
                        expanded: $languagesExpanded, identifier: "\(prefix).translationLanguages")
                    if languagesExpanded {
                        ForEach(languages) { language in
                            choice(
                                language.name, flag: language.flag,
                                selected: preferences.translationLocale == language.code,
                                identifier: "\(prefix).language.\(language.code)"
                            ) {
                                store.setTranslationLocale(language.code)
                                onLanguage(language.code)
                            }
                        }
                    }
                } footer: {
                    if publishedLocales == nil {
                        Text(
                            "AI translations are labeled and may contain errors. Source details appear when available.")
                    }
                }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if pinsPreview {
                previewWithEdge
            }
        }
        .foregroundStyle(palette.textPrimary)
        .tint(palette.interactive)
        .environment(\.layoutDirection, usesRTLLabels ? .rightToLeft : .leftToRight)
        .sheet(isPresented: $showingCustomization) {
            ReaderTypeCustomizationSheet(panel: panel, preferences: preferences)
                .presentationBackground { ReaderSheetMaterial().environment(\.readerPalette, palette) }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var previewWithEdge: some View {
        ReaderTypePreviewFrame(pinned: pinsPreview) {
            typePreview
        }
    }

    private func pickerHeader(_ title: LocalizedStringKey, value: String, expanded: Binding<Bool>, identifier: String) -> some View {
        Button { expanded.wrappedValue.toggle() } label: {
            HStack(spacing: Theme.Spacing.md) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(title).appFont(.body, weight: .medium).foregroundStyle(palette.textPrimary)
                    Text(LocalizedStringKey(value)).appFont(.subheadline).foregroundStyle(palette.textSecondary)
                }
                Spacer(minLength: 8)
                Image(systemName: expanded.wrappedValue ? "chevron.up" : "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityValue(Text(LocalizedStringKey(expanded.wrappedValue ? "Expanded" : "Collapsed")))
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private var customizeButton: some View {
        if prefix == "reader" {
            Section {
                Button { showingCustomization = true } label: {
                    Label("Customize", systemImage: "slider.horizontal.3")
                        .appFont(.body, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .readerControlSurface(in: Capsule())
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .accessibilityIdentifier("reader.type.customize")
            }
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private var typePreview: some View {
        switch panel {
        case .arabic:
            Group {
                if preferences.localTypography.arabicJustified {
                    ReaderJustifiedText(text: readerArabicTypePreview, font: .arabic(preferences.arabicFont), size: preferences.arabicFontSize, bold: false, lineSpacing: preferences.arabicFontSize * 0.75 * (1 + Double(preferences.localTypography.arabicSpacing) / 100), tracking: 0, wordSpacing: preferences.localTypography.arabicWordSpacing, color: palette.textPrimary, rightToLeft: true, maxLines: 0)
                } else {
                    readerWordSpacedText(readerArabicTypePreview, tracking: 0, wordSpacing: preferences.localTypography.arabicWordSpacing)
                }
            }
                .font(Theme.arabic(preferences.arabicFontSize, preferences.arabicFont))
                .lineSpacing(preferences.arabicFontSize * 0.75 * (1 + Double(preferences.localTypography.arabicSpacing) / 100))
                .padding(.horizontal, CGFloat(preferences.localTypography.arabicMargin))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .rightToLeft)
                .accessibilityLabel("Arabic type preview")
                .accessibilityValue(Text(verbatim: readerArabicTypePreview))
                .accessibilityIdentifier("\(prefix).typePreview")
        case .translation:
            let sample = LocaleFallback.fallbackChain(for: preferences.translationLocale).lazy.compactMap { PreparedTranslationExample.translations[$0] }.first ?? PreparedTranslationExample.translations["en"]!
            let font = preferences.translationFont.shapingFont(for: sample)
            let face = Theme.translation(preferences.translationFontSize, font)
            Group {
                if preferences.localTypography.translationJustified {
                    ReaderJustifiedText(text: sample, font: .translation(font), size: preferences.translationFontSize, bold: preferences.localTypography.translationBold, lineSpacing: 7 * (1 + Double(preferences.localTypography.translationSpacing) / 100), tracking: preferences.localTypography.translationTracking, wordSpacing: preferences.localTypography.translationWordSpacing, color: palette.textPrimary, rightToLeft: LocaleFallback.isRTL(preferences.translationLocale), maxLines: 0)
                } else {
                    readerWordSpacedText(sample, tracking: preferences.localTypography.translationTracking, wordSpacing: preferences.localTypography.translationWordSpacing)
                }
            }
                .accessibilityIdentifier("\(prefix).translationPreview")
                .font(preferences.localTypography.translationBold ? face.bold() : face)
                .lineSpacing(7 * (1 + Double(preferences.localTypography.translationSpacing) / 100))
                .tracking(Double(preferences.localTypography.translationTracking) / 10)
                .padding(.horizontal, CGFloat(preferences.localTypography.translationMargin))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, LocaleFallback.isRTL(preferences.translationLocale) ? .rightToLeft : .leftToRight)
        case .appearance:
            EmptyView()
        }
    }

    private func sizeLabel(_ size: Double) -> some View {
        HStack {
            Text("Text size")
            Text(verbatim: localizedReaderTypeSize(size, locale: locale)).foregroundStyle(palette.textSecondary)
        }
    }

    private func choice(_ title: String, flag: String? = nil, selected: Bool, font: Font? = nil, sample: String? = nil, sampleFont: Font? = nil, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.md) {
                if let flag {
                    Text(flag).accessibilityHidden(true)
                }
                Text(LocalizedStringKey(title)).font(font).foregroundStyle(palette.textPrimary)
                Spacer(minLength: 8)
                if let sample {
                    Text(verbatim: sample).font(sampleFont).foregroundStyle(palette.textSecondary)
                        .lineLimit(1).accessibilityHidden(true)
                }
                if selected {
                    Image(systemName: "checkmark").font(.body.weight(.semibold))
                        .foregroundStyle(palette.interactive)
                }
            }
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

private struct ReaderTypePreviewFrame<Content: View>: View {
    @Environment(\.readerPalette) private var palette
    let pinned: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .foregroundStyle(palette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, pinned ? Theme.Spacing.md : 0)
            .padding(.vertical, Theme.Spacing.md)
            .background {
                if pinned {
                    DashboardGlass()
                        .overlay { Theme.Shape.panel.fill(palette.surface.opacity(0.48)) }
                }
            }
            .padding(.horizontal, pinned ? Theme.Spacing.lg : 0)
            .padding(.top, pinned ? Theme.Spacing.sm : 0)
    }
}

private struct ReaderTypeCustomizationSheet: View {
    let panel: ReaderPreferencePanel
    let translationLocale: String
    let preset: ReaderPreset
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ScaledMetric(relativeTo: .body) private var fontChoiceSize: CGFloat = 17
    @State private var size: Double
    @State private var arabicFont: ArabicFont
    @State private var translationFont: TranslationFont
    @State private var bold: Bool
    @State private var spacing: Int
    @State private var margin: Int
    @State private var tracking: Int
    @State private var wordSpacing: Int
    @State private var justified: Bool
    @State private var fontsExpanded = false

    init(panel: ReaderPreferencePanel, preferences: ReaderPreferences) {
        self.panel = panel
        self.translationLocale = preferences.translationLocale
        self.preset = preferences.localAppearance?.preset ?? .original
        _size = State(initialValue: panel == .arabic ? preferences.arabicFontSize : preferences.translationFontSize)
        _arabicFont = State(initialValue: preferences.arabicFont)
        _translationFont = State(initialValue: preferences.translationFont)
        _bold = State(initialValue: panel == .translation && preferences.localTypography.translationBold)
        _spacing = State(initialValue: panel == .arabic ? preferences.localTypography.arabicSpacing : preferences.localTypography.translationSpacing)
        _wordSpacing = State(initialValue: panel == .arabic ? preferences.localTypography.arabicWordSpacing : preferences.localTypography.translationWordSpacing)
        _justified = State(initialValue: panel == .arabic ? preferences.localTypography.arabicJustified : preferences.localTypography.translationJustified)
        _tracking = State(initialValue: preferences.localTypography.translationTracking)
        _margin = State(initialValue: panel == .arabic ? preferences.localTypography.arabicMargin : preferences.localTypography.translationMargin)
    }

    private var isArabic: Bool { panel == .arabic }
    private var pinsPreview: Bool {
        !dynamicTypeSize.isAccessibilitySize && verticalSizeClass != .compact && (!isArabic || size <= 34)
    }
    private var defaults: ReaderPreferences { ReaderPreferences() }
    private var isDefault: Bool {
        isArabic
            ? size == defaults.arabicFontSize && arabicFont == preset.fonts.arabic && !bold && spacing == 0 && margin == 0 && !justified && wordSpacing == 0
            : size == defaults.translationFontSize && translationFont == preset.fonts.translation && !bold && spacing == 0 && margin == 0 && tracking == 0 && wordSpacing == 0 && !justified
    }

    var body: some View {
        NavigationStack {
            SettingsList("Customize", usesReaderSeparators: true) {
                if !pinsPreview {
                    Section { ReaderTypePreviewFrame(pinned: false) { preview } }
                }
                Section("Text") {
                    Stepper(onIncrement: size < (isArabic ? ReaderPreferences.maxArabicFontSize : 22) ? increaseSize : nil,
                            onDecrement: size > (isArabic ? ReaderPreferences.minArabicFontSize : 14) ? decreaseSize : nil) {
                        HStack {
                            Text("Text size")
                            Spacer()
                            Text(verbatim: localizedReaderTypeSize(size, locale: locale))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .accessibilityIdentifier("reader.customize.size")
                    Button { fontsExpanded.toggle() } label: {
                        HStack {
                            Text("Font")
                            Spacer()
                            Text(LocalizedStringKey(isArabic ? arabicFont.displayName : translationFont.displayName))
                                .foregroundStyle(palette.textSecondary)
                            Image(systemName: fontsExpanded ? "chevron.up" : "chevron.down")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(palette.textSecondary)
                        }
                        .foregroundStyle(palette.textPrimary)
                        .contentShape(Rectangle())
                    }
                    .accessibilityValue(Text(LocalizedStringKey(fontsExpanded ? "Expanded" : "Collapsed")))
                    .accessibilityIdentifier("reader.customize.fonts")
                    if fontsExpanded {
                        if isArabic {
                            ForEach(ArabicFont.allCases, id: \.self) { font in
                                fontChoice(font.displayName, selected: arabicFont == font,
                                           font: Theme.arabic(fontChoiceSize, font), sample: "الحديث",
                                           sampleFont: Theme.arabic(fontChoiceSize * 1.3, font), identifier: font.rawValue) {
                                    arabicFont = font
                                }
                            }
                        } else {
                            ForEach(TranslationFont.allCases, id: \.self) { font in
                                fontChoice(font.displayName, selected: translationFont == font,
                                           font: Theme.translation(fontChoiceSize, font), sample: "Aa",
                                           sampleFont: Theme.translation(fontChoiceSize * 1.3, font), identifier: font.rawValue) {
                                    translationFont = font
                                }
                            }
                        }
                    }
                    if !isArabic {
                        Toggle("Bold Text", isOn: $bold)
                            .accessibilityIdentifier("reader.customize.bold")
                    }
                }
                Section("Layout") {
                    if !isArabic {
                        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                            HStack {
                                Text("Character spacing")
                                Spacer()
                                Text(verbatim: (Double(tracking) / 10).formatted(.number.precision(.fractionLength(1)).locale(locale)))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Slider(value: Binding(get: { Double(tracking) }, set: { tracking = Int($0) }), in: 0...10, step: 1)
                                .accessibilityLabel("Character spacing")
                                .accessibilityValue(Text(verbatim: (Double(tracking) / 10).formatted(.number.precision(.fractionLength(1)).locale(locale))))
                                .accessibilityIdentifier("reader.customize.tracking")
                        }
                    }
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        HStack {
                            Text("Word spacing")
                            Spacer()
                            Text(verbatim: (Double(wordSpacing) / 10).formatted(.number.precision(.fractionLength(1)).locale(locale)))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Slider(value: Binding(get: { Double(wordSpacing) }, set: { wordSpacing = Int($0) }), in: 0...40, step: 4)
                            .accessibilityLabel("Word spacing")
                            .accessibilityValue(Text(verbatim: (Double(wordSpacing) / 10).formatted(.number.precision(.fractionLength(1)).locale(locale))))
                            .accessibilityIdentifier("reader.customize.wordSpacing")
                    }
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        HStack {
                            Text("Line spacing")
                            Spacer()
                            Text(verbatim: (Double(spacing) / 100).formatted(.percent.locale(locale)))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Slider(value: Binding(get: { Double(spacing) }, set: { spacing = Int($0) }), in: -20...40, step: 10)
                            .accessibilityLabel("Line spacing")
                            .accessibilityValue(Text(verbatim: (Double(spacing) / 100).formatted(.percent.locale(locale))))
                            .accessibilityIdentifier("reader.customize.spacing")
                    }
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        HStack {
                            Text("Text margins")
                            Spacer()
                            Text(verbatim: localizedReaderTypeSize(Double(margin), locale: locale))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Slider(value: Binding(get: { Double(margin) }, set: { margin = Int($0) }), in: 0...24, step: 4)
                            .accessibilityLabel("Text margins")
                            .accessibilityValue(Text(verbatim: localizedReaderTypeSize(Double(margin), locale: locale)))
                            .accessibilityIdentifier("reader.customize.margin")
                    }
                    Toggle("Justify text", isOn: $justified)
                        .accessibilityIdentifier("reader.customize.justify")
                }
                Section {
                    Button(action: reset) {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                            .appFont(.body, weight: .medium)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(isDefault)
                    .accessibilityIdentifier("reader.customize.reset")
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if pinsPreview {
                    ReaderTypePreviewFrame(pinned: true) { preview }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("reader.customize.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { apply(); dismiss() }.accessibilityIdentifier("reader.customize.done")
                }
            }
            .foregroundStyle(palette.textPrimary)
            .tint(palette.interactive)
        }
    }

    private var preview: some View {
        Group {
            if isArabic {
                Group {
                    if justified {
                        ReaderJustifiedText(text: readerArabicTypePreview, font: .arabic(arabicFont), size: size, bold: false, lineSpacing: size * 0.75 * (1 + Double(spacing) / 100), tracking: 0, wordSpacing: wordSpacing, color: palette.textPrimary, rightToLeft: true)
                    } else {
                        readerWordSpacedText(readerArabicTypePreview, tracking: 0, wordSpacing: wordSpacing)
                    }
                }
                    .font(Theme.arabic(size, arabicFont))
                    .lineSpacing(size * 0.75 * (1 + Double(spacing) / 100))
                    .padding(.horizontal, CGFloat(margin))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .rightToLeft)
                    .accessibilityLabel("Arabic type preview")
                    .accessibilityValue(Text(verbatim: readerArabicTypePreview))
            } else {
                let sample = LocaleFallback.fallbackChain(for: translationLocale).lazy.compactMap { PreparedTranslationExample.translations[$0] }.first ?? PreparedTranslationExample.translations["en"]!
                let font = translationFont.shapingFont(for: sample)
                let face = Theme.translation(size, font)
                Group {
                    if justified {
                        ReaderJustifiedText(text: sample, font: .translation(font), size: size, bold: bold, lineSpacing: 7 * (1 + Double(spacing) / 100), tracking: tracking, wordSpacing: wordSpacing, color: palette.textPrimary, rightToLeft: LocaleFallback.isRTL(translationLocale))
                    } else {
                        readerWordSpacedText(sample, tracking: tracking, wordSpacing: wordSpacing)
                    }
                }
                    .font(bold ? face.bold() : face)
                    .lineSpacing(7 * (1 + Double(spacing) / 100))
                    .tracking(Double(tracking) / 10)
                    .padding(.horizontal, CGFloat(margin))
                    .multilineTextAlignment(.leading)
                    .environment(\.layoutDirection, LocaleFallback.isRTL(translationLocale) ? .rightToLeft : .leftToRight)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("reader.customize.preview")
    }

    private func fontChoice(_ name: String, selected: Bool, font: Font, sample: String, sampleFont: Font, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(LocalizedStringKey(name)).font(font)
                Spacer(minLength: 8)
                Text(verbatim: sample).font(sampleFont).foregroundStyle(palette.textSecondary)
                    .lineLimit(1).accessibilityHidden(true)
                if selected { Image(systemName: "checkmark").foregroundStyle(palette.interactive) }
            }
            .foregroundStyle(palette.textPrimary)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("reader.customize.font.\(identifier)")
    }

    private func increaseSize() {
        size = isArabic ? ArabicTypeSize.stepUp(from: size) : min(22, size + 2)
    }

    private func decreaseSize() {
        size = isArabic ? ArabicTypeSize.stepDown(from: size) : max(14, size - 2)
    }

    private func reset() {
        size = isArabic ? defaults.arabicFontSize : defaults.translationFontSize
        bold = false
        spacing = 0
        tracking = 0
        wordSpacing = 0
        justified = false
        margin = 0
        if isArabic { arabicFont = preset.fonts.arabic } else { translationFont = preset.fonts.translation }
    }

    private func apply() {
        let store = environment.preferences
        if isArabic {
            store.setArabicType(font: arabicFont, size: size, bold: bold, spacing: spacing, margin: margin, justified: justified, wordSpacing: wordSpacing)
        } else {
            store.setTranslationType(font: translationFont, size: size, bold: bold, spacing: spacing, margin: margin, tracking: tracking, wordSpacing: wordSpacing, justified: justified)
        }
    }
}

private func localizedReaderTypeSize(_ size: Double, locale: Locale) -> String {
    String(format: AppLocalization.string("%@ pt", locale: locale), locale: locale, Int(size).formatted(.number.locale(locale)))
}

#if DEBUG
struct ReaderSettingsFixtureView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.colorScheme) private var systemScheme
    @State private var showingSettings = false

    private var context: String? { ProcessInfo.processInfo.environment["READER_SETTINGS_CONTEXT"] }

    var body: some View {
        NavigationStack {
            if context == "disabled" {
                ReadingTypeView().disabled(true)
            } else if context == "global" {
                SettingsView(showSignIn: .constant(false))
            } else {
                Color.clear
                    .toolbar {
                        Button("Open reader settings") { showingSettings = true }
                    }
            }
        }
        .sheet(isPresented: $showingSettings) {
            let preferences = environment.preferences.preferences
            let theme = preferences.theme
            let palette = ReaderPalette.resolved(preferences, systemDark: systemScheme == .dark)
            ReaderSettingsSheet(onLanguage: { _ in })
                .environment(\.readerTheme, theme)
                .environment(\.readerLocalAppearance, preferences.localAppearance)
                .environment(\.readerSystemDark, systemScheme == .dark)
                .environment(\.readerPalette, palette)
                .preferredColorScheme(ReaderPalette.preferredColorScheme(for: preferences))
                .presentationBackground { ReaderSheetMaterial().environment(\.readerPalette, palette) }
        }
        .task {
            let values = ProcessInfo.processInfo.environment
            let theme = ReaderTheme(rawValue: values["READER_SETTINGS_THEME"] ?? "dark") ?? .dark
            environment.preferences.resetLocalReaderAppearanceForUITest()
            environment.preferences.setTheme(theme)
            environment.preferences.setSeparateReaderTheme(false)
            environment.preferences.setUILocale(values["READER_SETTINGS_LOCALE"] ?? "en")
            environment.preferences.setTranslationLocale("en")
            environment.preferences.setArabicType(font: .system, size: 26, bold: false, spacing: 0, margin: 0, justified: false)
            environment.preferences.setTranslationType(font: .system, size: 16, bold: false, spacing: 0, margin: 0, justified: false)
            _ = environment.preferences.setVisibility(arabic: context != "translationOnly", translation: true)
            showingSettings = context != "global" && context != "disabled"
        }
        .readerBrightnessScope()
    }
}
#endif
