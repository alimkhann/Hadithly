import SwiftUI

struct PublishedReadingSettings: View {
    let reader: ReaderModel
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.changeReaderReference) private var changeReference
    @State private var pending: LibraryEditionGroup.Edition?
    @State private var landing: ReviewedReferenceLanding?
    @State private var lookingUp = false

    private func language(_ code: String) -> String {
        SupportedLanguages.language(for: code).name
    }

    private func label(_ row: LayeredLocalePage.Coverage) -> String {
        "\(row.publisher) · \(row.editionId) · \(row.revision)"
    }

    private var choices: [LayeredLocalePage.Coverage] { reader.publishedChoices }
    private var primaryChoices: [LayeredLocalePage.Coverage] { choices.filter { $0.locale == reader.language } }

    private var defaultChoice: LayeredLocalePage.Coverage? {
        primaryChoices.first { $0.isDefault == true }
            ?? (primaryChoices.count == 1 && primaryChoices.first?.isDefault == nil ? primaryChoices.first : nil)
    }

    var body: some View {
        let editions = Dictionary(grouping: choices, by: \.locale)
        let languages = SupportedLanguages.ordered(available: Array(editions.keys) + ["ar", reader.language])
        List {
            Section {
                Picker(
                    "Language",
                    selection: Binding(
                        get: { reader.language },
                        set: { code in
                            reader.selectPublishedLanguage(code)
                        })
                ) {
                    ForEach(languages) { language in
                        Text(verbatim: language.name)
                            .tag(language.code)
                            .accessibilityIdentifier("reader.language.\(language.code)")
                    }
                }
                .accessibilityIdentifier("reader.translationLanguages")
                if reader.language != "ar" {
                    PublishedSourceMenu(reader: reader)
                    Toggle(
                        "Allow another edition for missing passages",
                        isOn: Binding(
                            get: { reader.publishedProfile.allowFallback }, set: reader.allowPublishedFallback))
                }
            } header: {
                Text("Preferred translation")
            } footer: {
                Text(
                    "A fallback is used only for a verified gap, in the same language. A connection or access error never changes your source."
                )
            }
            .listRowBackground(ReaderSheetRow())
            Section("Compare") {
                Menu {
                    Button("Off") { reader.comparePublished(nil) }
                    ForEach(languages.flatMap { editions[$0.code] ?? [] }) { row in
                        if row.locale != reader.language
                            || (reader.publishedProfile.preferred[reader.language]
                                .map { $0 != PublishedLayerChoice(row) } ?? (row.id != defaultChoice?.id))
                        {
                            Button("\(language(row.locale)) · \(label(row))") { reader.comparePublished(.init(row)) }
                                .accessibilityIdentifier("reader.comparison.\(row.locale).\(row.editionId)")
                        }
                    }
                } label: {
                    LabeledContent(
                        "Second translation",
                        value: reader.publishedProfile.comparison
                            .map { "\(language($0.locale)) · \($0.editionId)" } ?? "Off")
                }
                .accessibilityIdentifier("reader.comparison")
                let arabic = reader.publishedProfile.arabicVisible ?? environment.preferences.preferences.arabicVisible
                let translation =
                    reader.publishedProfile.translationVisible ?? environment.preferences.preferences.translationVisible
                Toggle(
                    "Show Arabic",
                    isOn: Binding(
                        get: { reader.language == "ar" || arabic },
                        set: { value in
                            reader.setPublishedVisibility(arabic: value, translation: translation)
                        })
                ).disabled(reader.language == "ar")
                Toggle(
                    "Show translation",
                    isOn: Binding(
                        get: { translation },
                        set: { value in
                            reader.setPublishedVisibility(arabic: arabic, translation: value)
                        }))
            }
            .listRowBackground(ReaderSheetRow())
            Section {
                DownloadReadingLayer(
                    reader: reader, locale: reader.language, choice: reader.publishedProfile.preferred[reader.language],
                    title: reader.language == "ar" ? "Download Arabic" : "Download main text"
                )
                .id("main:\(reader.language):\(reader.publishedProfile.preferred[reader.language]?.digest ?? "")")
                if let second = reader.publishedProfile.comparison {
                    DownloadReadingLayer(
                        reader: reader, locale: second.locale, choice: second, title: "Download comparison"
                    )
                    .id(second.digest ?? second.editionId)
                }
            } header: {
                Text("Downloads")
            } footer: {
                Text("Includes the exact Arabic reference. Other languages are not downloaded.")
            }
            .listRowBackground(ReaderSheetRow())
            DisclosureGroup("Reference edition") {
                ForEach(reader.referenceEditions) { edition in
                    if edition.slug == reader.collectionSlug {
                        Label(edition.displayName, systemImage: "checkmark").accessibilityValue("Current edition")
                    } else if changeReference != nil {
                        Button(edition.displayName) {
                            lookingUp = true
                            Task {
                                landing = await reader.reviewedLanding(in: edition)
                                pending = edition
                                lookingUp = false
                            }
                        }.disabled(lookingUp)
                    }
                }
                if reader.referenceEditions.isEmpty { Text(verbatim: reader.collectionSlug) }
            }
            .listRowBackground(ReaderSheetRow())
            NavigationLink("Translation typography") {
                ReaderPreferenceDetail(typographyOnly: true, panel: .translation, prefix: "reader")
            }
            .listRowBackground(ReaderSheetRow())
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Text and translations")
        .alert(
            "Open a different edition?",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending
        ) { next in
            Button(landing == nil ? "Open at the beginning" : "Open the matching passage") {
                UserDefaults.standard.set(
                    next.slug,
                    forKey: LibraryEditionGroup.referencePreference(
                        LibraryEditionGroup.workID(for: next.slug), subject: currentLibrarySession()?.subject))
                reader.saveCurrentProgress()
                changeReference?(next, landing)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            if landing == nil {
                Text(
                    "No verified link is available from this passage. Your existing position stays with its original edition."
                )
            } else {
                Text(
                    "A reviewed link identifies the matching passage in this edition. Your existing position is preserved."
                )
            }
        }
    }
}

private struct DownloadReadingLayer: View {
    let reader: ReaderModel
    let locale: String
    let choice: PublishedLayerChoice?
    let title: String
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading) {
            Button {
                guard !busy else { return }
                busy = true
                Task {
                    defer { busy = false }
                    do {
                        try await reader.downloadPublished(locale: locale, choice: choice)
                        message = "Downloaded"
                    } catch OfflineDownloadError.changedRevision {
                        message = "A different edition is installed. Your existing download was kept."
                    } catch LayeredInstallation.Failure.busy {
                        message = "Another download is running."
                    } catch { message = PublishedReadingFailure(error).label }
                }
            } label: {
                Label(LocalizedStringKey(title), systemImage: "arrow.down.circle")
            }.disabled(busy)
            if busy { ProgressView().accessibilityLabel("Downloading") }
            if let message { Text(LocalizedStringKey(message)).font(.caption) }
        }
    }
}

struct ReaderTranslationChoices: View {
    let reader: ReaderModel
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""

    private var languages: [ReadingLanguage] {
        let available = reader.publishedTranslationLocales
        let ordered = SupportedLanguages.ordered(available: available)
        return SupportedLanguages.matching(query, in: ordered, locale: locale)
    }

    var body: some View {
        NavigationStack {
            List {
                let matches = languages
                if matches.isEmpty {
                    Text("No results").foregroundStyle(palette.textSecondary)
                        .listRowBackground(ReaderSheetRow())
                }
                ForEach(matches) { language in
                    Button {
                        select(language.code)
                    } label: {
                        HStack(spacing: Theme.Spacing.md) {
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                Text(verbatim: language.name)
                                    .foregroundStyle(palette.textPrimary)
                                if let localName = locale.localizedString(forIdentifier: language.code),
                                    localName.localizedCaseInsensitiveCompare(language.name) != .orderedSame
                                {
                                    Text(verbatim: localName).font(.caption).foregroundStyle(palette.textSecondary)
                                }
                            }
                            Spacer()
                            Image(systemName: reader.language == language.code ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(
                                    reader.language == language.code ? palette.interactive : palette.textSecondary
                                )
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(reader.language == language.code ? .isSelected : [])
                    .accessibilityIdentifier("reader.language.\(language.code)")
                }
                .listRowBackground(ReaderSheetRow())
            }
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if reader.isLayeredReading, reader.language != "ar", query.isEmpty {
                    PublishedSourceMenu(reader: reader)
                        .padding(.horizontal, Theme.Spacing.lg)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background { ReaderSheetMaterial() }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
            .navigationTitle("Translation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("reader.settings.close")
                }
            }
        }
        .tint(palette.interactive)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func select(_ code: String) {
        if reader.isLayeredReading {
            reader.selectPublishedLanguage(code)
            let preferences = environment.preferences.preferences
            if code != "ar", !(reader.publishedProfile.translationVisible ?? preferences.translationVisible) {
                reader.setPublishedVisibility(
                    arabic: reader.publishedProfile.arabicVisible ?? preferences.arabicVisible, translation: true)
            }
        } else {
            environment.preferences.setTranslationLocale(code)
            reader.setLanguage(code)
            _ = environment.preferences.setVisibility(
                arabic: code == "ar" ? true : nil, translation: code == "ar" ? nil : true)
        }
        query = ""
        if !reader.isLayeredReading || reader.publishedChoices.filter({ $0.locale == code }).count <= 1 {
            dismiss()
        }
    }
}

private struct PublishedSourceMenu: View {
    let reader: ReaderModel

    var body: some View {
        let rows = reader.publishedChoices.filter { $0.locale == reader.language }
        let preferred = reader.publishedProfile.preferred[reader.language]
        let selected = rows.first { PublishedLayerChoice($0) == preferred }
        let fallback =
            rows.first { $0.isDefault == true }
            ?? (rows.count == 1 && rows.first?.isDefault == nil ? rows.first : nil)
        let publisher = preferred == nil ? fallback?.publisher : selected?.publisher
        Menu {
            Button("Use the published default") { reader.preferPublished(nil) }
            ForEach(rows) { row in
                Button {
                    reader.preferPublished(.init(row))
                } label: {
                    let label = "\(row.publisher) · \(row.editionId) · \(row.revision)"
                    if selected?.id == row.id {
                        Label(label, systemImage: "checkmark")
                    } else {
                        Text(verbatim: label)
                    }
                }
            }
        } label: {
            LabeledContent("Source", value: publisher ?? preferred?.editionId ?? "Unavailable")
        }
        .accessibilityIdentifier("reader.publishedSource")
    }
}
