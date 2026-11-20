import SwiftUI

enum ReaderPreferencePanel: String, Hashable {
    case arabic = "Arabic type"
    case translation = "Translation"
    case appearance = "Appearance"
    case customization = "Reader settings"
}

struct ReaderQuickSettings: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var store: PreferencesStore { environment.preferences }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 10) {
                    HStack(spacing: 0) {
                        sizeButton(larger: false)
                        Divider().frame(height: 28)
                        sizeButton(larger: true)
                    }
                    .background(palette.surface, in: Capsule())
                    Menu {
                        Picker("Page turn", selection: Binding(
                            get: { environment.readerExperience.pageTransition },
                            set: { environment.readerExperience.pageTransition = $0 }
                        )) {
                            ForEach(ReaderPageTransition.allCases, id: \.self) { mode in
                                Text(LocalizedStringKey(mode.title)).tag(mode)
                            }
                        }
                    } label: {
                        Image(systemName: "book.pages")
                            .frame(width: 64, height: 48)
                            .background(palette.surface, in: Capsule())
                    }
                    .accessibilityLabel(Text("Page turn"))
                    .accessibilityValue(Text(LocalizedStringKey(environment.readerExperience.pageTransition.title)))
                    .accessibilityIdentifier("reader.pageTransition")
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                    ForEach(ReaderTheme.allCases, id: \.self) { theme in
                        let sample = ReaderPalette.resolved(theme, systemDark: colorScheme == .dark)
                        let selected = store.preferences.theme == theme
                        Button {
                            store.setSeparateReaderTheme(true)
                            store.setReaderTheme(theme)
                        } label: {
                            VStack(spacing: 3) {
                                Text("Aa").font(.title2.weight(.medium))
                                Text(LocalizedStringKey(theme.rawValue.capitalized)).font(.caption)
                                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                            }
                            .foregroundStyle(sample.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 70)
                            .padding(.vertical, 4)
                            .background(sample.background, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? palette.interactive : palette.divider, lineWidth: selected ? 3 : 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(LocalizedStringKey(theme.rawValue.capitalized)))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("reader.quickTheme.\(theme.rawValue)")
                    }
                }
                NavigationLink(value: ReaderPreferencePanel.customization) {
                    Label("Reader settings", systemImage: "slider.horizontal.3")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(palette.surface, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("reader.settings.customization")
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(palette.background)
        .foregroundStyle(palette.textPrimary)
    }

    private func sizeButton(larger: Bool) -> some View {
        let preferences = store.preferences
        let canChangeArabic = preferences.arabicVisible && (larger ? preferences.arabicFontSize < ReaderPreferences.maxArabicFontSize : preferences.arabicFontSize > ReaderPreferences.minArabicFontSize)
        let canChangeTranslation = preferences.translationVisible && (larger ? preferences.translationFontSize < 22 : preferences.translationFontSize > 14)
        return Button { store.stepVisibleTextSize(larger: larger) } label: {
            Image(systemName: larger ? "textformat.size.larger" : "textformat.size.smaller")
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canChangeArabic && !canChangeTranslation)
        .accessibilityLabel(Text(LocalizedStringKey(larger ? "Larger type" : "Smaller type")))
        .accessibilityIdentifier("reader.quickSize.\(larger ? "larger" : "smaller")")
    }
}

struct ReaderCustomizationPreview: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette

    var body: some View {
        let preferences = environment.preferences.preferences
        VStack(alignment: .leading, spacing: 8) {
            if preferences.arabicVisible {
                Text(verbatim: PreparedTranslationExample.arabic)
                    .font(Theme.arabic(preferences.arabicFontSize, preferences.arabicFont))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .lineLimit(2)
            }
            if preferences.translationVisible {
                Text(verbatim: LocaleFallback.fallbackChain(for: preferences.translationLocale).lazy.compactMap { PreparedTranslationExample.translations[$0] }.first ?? PreparedTranslationExample.translations["en"]!)
                    .font(Theme.translation(preferences.translationFontSize, preferences.translationFont))
                    .lineLimit(3)
                    .environment(\.layoutDirection, LocaleFallback.isRTL(preferences.translationLocale) ? .rightToLeft : .leftToRight)
            }
        }
        .foregroundStyle(palette.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(palette.background)
        .accessibilityIdentifier("reader.customization.preview")
    }
}

struct ReaderPreferenceSections: View {
    let prefix: String
    var onLanguage: (String) -> Void = { _ in }
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale

    private var store: PreferencesStore { environment.preferences }

    var body: some View {
        Section("Reader settings") {
            link(.arabic, value: "\(AppLocalization.string(store.preferences.arabicFont.displayName, locale: locale)) · \(localizedReaderTypeSize(store.preferences.arabicFontSize, locale: locale))")
            link(.translation, value: "\(store.preferences.translationLocale.uppercased()) · \(localizedReaderTypeSize(store.preferences.translationFontSize, locale: locale))")
            if prefix != "reader" {
                link(.appearance, value: AppLocalization.string(store.preferences.theme.rawValue.capitalized, locale: locale))
            }
        }
        .listRowBackground(palette.surface)
        Section {
            visibilityToggle("Arabic", arabic: true)
            visibilityToggle("Translation", arabic: false)
        } header: {
            Text("Show on page")
        } footer: {
            Text("At least one text layer stays visible.")
        }
        .listRowBackground(palette.surface)
        Section {
            Toggle("Automatic translation", isOn: Binding(
                get: { environment.readerExperience.automaticallyTranslates },
                set: { environment.readerExperience.automaticallyTranslates = $0 }
            ))
            .accessibilityIdentifier("\(prefix).automaticTranslation")
        } footer: {
            Text("Translate missing text automatically, within your allowance. Turn off to translate on request.")
        }
        .listRowBackground(palette.surface)
    }

    private func link(_ panel: ReaderPreferencePanel, value: String) -> some View {
        Group {
            if prefix == "reader" {
                NavigationLink(value: panel) { row(panel, value: value) }
            } else {
                NavigationLink {
                    ReaderPreferenceDetail(panel: panel, prefix: prefix, onLanguage: onLanguage)
                } label: { row(panel, value: value) }
            }
        }
        .accessibilityIdentifier("\(prefix).settings.\(panel == .arabic ? "arabic" : panel == .appearance ? "appearance" : "translation")")
    }

    private func row(_ panel: ReaderPreferencePanel, value: String) -> some View {
        HStack {
            Text(LocalizedStringKey(panel.rawValue))
            Spacer()
            Text(value).font(.subheadline).foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.trailing)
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
    let panel: ReaderPreferencePanel
    let prefix: String
    var onLanguage: (String) -> Void = { _ in }
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var fontChoiceSize: CGFloat = 17

    private var store: PreferencesStore { environment.preferences }
    private var preferences: ReaderPreferences { store.preferences }
    private var pinsPreview: Bool { prefix == "reader" && panel != .appearance && !dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        SettingsList(panel.rawValue) {
            switch panel {
            case .appearance:
                Section("Reader appearance") {
                    ForEach(ReaderTheme.allCases, id: \.self) { theme in
                        choice(theme.rawValue.capitalized, selected: preferences.theme == theme,
                               identifier: "\(prefix).theme.\(theme.rawValue)") {
                            store.setSeparateReaderTheme(true)
                            store.setReaderTheme(theme)
                        }
                    }
                }
                .listRowBackground(palette.surface)
            case .arabic:
                Section {
                    if !pinsPreview { typePreview }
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
                .listRowBackground(palette.surface)
                Section("Arabic font") {
                    ForEach(ArabicFont.allCases, id: \.self) { font in
                        choice(font.displayName, selected: preferences.arabicFont == font,
                               identifier: "\(prefix).font.\(font.rawValue)") { store.setArabicFont(font) }
                    }
                }
                .listRowBackground(palette.surface)
            case .translation:
                Section {
                    if !pinsPreview { typePreview }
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
                .listRowBackground(palette.surface)
                Section("Translation") {
                    ForEach(TranslationFont.allCases, id: \.self) { font in
                        choice(font.displayName, selected: preferences.translationFont == font,
                               font: Theme.translation(fontChoiceSize, font),
                               identifier: "\(prefix).translationFont.\(font.rawValue)") { store.setTranslationFont(font) }
                    }
                }
                .listRowBackground(palette.surface)
                Section {
                    ForEach(SupportedLanguages.all) { language in
                        choice(language.name, flag: language.flag, selected: preferences.translationLocale == language.code,
                               identifier: "\(prefix).language.\(language.code)") {
                            store.setTranslationLocale(language.code)
                            onLanguage(language.code)
                        }
                    }
                } header: {
                    Text("Language")
                } footer: {
                    Text("AI translations are labeled and may contain errors. Source details appear when available.")
                }
                .listRowBackground(palette.surface)
            case .customization:
                EmptyView()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if pinsPreview {
                typePreview
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(palette.background)
            }
        }
        .foregroundStyle(palette.textPrimary)
        .tint(palette.interactive)
    }

    @ViewBuilder
    private var typePreview: some View {
        switch panel {
        case .arabic:
            Text(verbatim: PreparedTranslationExample.arabic)
                .font(Theme.arabic(preferences.arabicFontSize, preferences.arabicFont))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .lineLimit(pinsPreview ? 3 : nil)
                .padding(.vertical, pinsPreview ? 0 : 12)
                .accessibilityLabel("Arabic type preview")
                .accessibilityIdentifier("\(prefix).typePreview")
        case .translation:
            Text(verbatim: LocaleFallback.fallbackChain(for: preferences.translationLocale).lazy.compactMap { PreparedTranslationExample.translations[$0] }.first ?? PreparedTranslationExample.translations["en"]!)
                .accessibilityIdentifier("\(prefix).translationPreview")
                .font(Theme.translation(preferences.translationFontSize, preferences.translationFont))
                .lineLimit(pinsPreview ? 3 : nil)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, pinsPreview ? 0 : 8)
                .environment(\.layoutDirection, LocaleFallback.isRTL(preferences.translationLocale) ? .rightToLeft : .leftToRight)
        case .appearance:
            EmptyView()
        case .customization:
            EmptyView()
        }
    }

    private func sizeLabel(_ size: Double) -> some View {
        HStack {
            Text("Text size")
            Text(verbatim: localizedReaderTypeSize(size, locale: locale)).foregroundStyle(palette.textSecondary)
        }
    }

    private func choice(_ title: String, flag: String? = nil, selected: Bool, font: Font? = nil, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let flag {
                    Text(flag).accessibilityHidden(true)
                }
                Text(LocalizedStringKey(title)).font(font).foregroundStyle(palette.textPrimary)
                Spacer()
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
            let theme = environment.preferences.preferences.theme
            let palette = ReaderPalette.resolved(theme, systemDark: systemScheme == .dark)
            ReaderSettingsSheet(onLanguage: { _ in })
                .environment(\.readerTheme, theme)
                .environment(\.readerPalette, palette)
                .preferredColorScheme(ReaderPalette.preferredColorScheme(for: theme))
                .presentationBackground(palette.background)
        }
        .task {
            let values = ProcessInfo.processInfo.environment
            let theme = ReaderTheme(rawValue: values["READER_SETTINGS_THEME"] ?? "dark") ?? .dark
            environment.preferences.setTheme(theme)
            environment.preferences.setSeparateReaderTheme(false)
            environment.preferences.setUILocale(values["READER_SETTINGS_LOCALE"] ?? "en")
            environment.preferences.setTranslationLocale("en")
            environment.preferences.setArabicFont(.system)
            environment.preferences.setArabicFontSize(26)
            environment.preferences.setTranslationFontSize(16)
            environment.preferences.setTranslationFont(.system)
            _ = environment.preferences.setVisibility(arabic: true, translation: true)
            showingSettings = context != "global" && context != "disabled"
        }
    }
}
#endif
