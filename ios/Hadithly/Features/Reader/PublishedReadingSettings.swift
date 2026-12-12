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
                    let preferred = reader.publishedProfile.preferred[reader.language]
                    Menu {
                        Button("Use the published default") { reader.preferPublished(nil) }
                        ForEach(primaryChoices) { row in
                            Button(label(row)) { reader.preferPublished(.init(row)) }
                        }
                    } label: {
                        LabeledContent(
                            "Source", value: preferred?.editionId ?? defaultChoice?.publisher ?? "Unavailable")
                    }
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
