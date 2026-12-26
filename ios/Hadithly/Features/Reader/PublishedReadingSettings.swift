import SwiftUI

struct PublishedReadingSettings: View {
    let reader: ReaderModel
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.changeReaderReference) private var changeReference
    @State private var pending: LibraryEditionGroup.Edition?
    @State private var landing: ReviewedReferenceLanding?
    @State private var lookingUp = false

    private var choices: [LayeredLocalePage.Coverage] { reader.publishedChoices }
    var body: some View {
        let editions = Dictionary(grouping: choices, by: \.locale)
        let languages = SupportedLanguages.ordered(
            available: Array(editions.keys) + LayeredPrivateTranslation.locales + ["ar", reader.language])
        List {
            Section {
                ReaderLanguagePicker(
                    languages: languages,
                    selection: Binding(get: { reader.language }, set: reader.selectPublishedLanguage)
                )
                .accessibilityIdentifier("reader.translationLanguages")
                ReadingTextPicker(store: environment.preferences, prefix: "reader")
                AutomaticTranslationControl(store: environment.preferences, prefix: "reader")
            } header: {
                Text("Reading")
            }
            .listRowBackground(ReaderSheetRow())
            if reader.language != "ar" {
                DisclosureGroup("Advanced") {
                    PublishedSourceMenu(reader: reader)
                    Toggle(
                        "Allow another edition for missing passages",
                        isOn: Binding(
                            get: { reader.publishedProfile.allowFallback }, set: reader.allowPublishedFallback))
                    Text(
                        "A fallback is used only for a verified gap, in the same language. A connection or access error never changes your source."
                    )
                    .appFont(.footnote)
                    .foregroundStyle(.secondary)
                    if reader.publishedProfile.comparison != nil {
                        Button("Stop comparison") { reader.comparePublished(nil) }
                    }
                }
                .accessibilityIdentifier("reader.advancedTranslation")
                .listRowBackground(ReaderSheetRow())
            }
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
        .nativeSheetTopEdgeBlur()
        .navigationTitle("Text and translations")
        .appBarTypography()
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
            if let message { Text(LocalizedStringKey(message)).appFont(.caption) }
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
                                    Text(verbatim: localName).appFont(.caption).foregroundStyle(palette.textSecondary)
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
            .nativeSheetTopEdgeBlur()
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
            .appBarTypography()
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
        reader.selectPublishedLanguage(code)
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
