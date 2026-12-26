import SwiftUI

struct PrivateTranslationSheet: View {
    let model: ReaderModel
    let hadith: ReaderHadith
    let initialLocale: String?

    @Environment(\.dismiss) private var dismiss
    @State private var targetLocale: String?
    @State private var explanation = false

    private var translation: LayeredPrivateTranslation { model.privateTranslation }

    private var sharedTitle: LocalizedStringKey? {
        guard case .result(let result) = translation.displayedState, let shared = result.shared else { return nil }
        return shared.kind == "community" ? "Community" : "AI translation"
    }

    private var choices: [ReadingLanguage] {
        SupportedLanguages.ordered(available: LayeredPrivateTranslation.locales + [initialLocale].compactMap { $0 })
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(
                        "Translation language",
                        selection: Binding(
                            get: { targetLocale ?? "" }, set: select
                        )
                    ) {
                        Text("Choose a language").tag("")
                        ForEach(choices) { language in
                            Text(verbatim: language.name).tag(language.code)
                        }
                    }
                    .accessibilityIdentifier("reader.privateAI.language")
                    if let edition = hadith.layeredArabicEdition,
                        let body = hadith.layeredPublisherDetails?.explanation,
                        !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    {
                        Toggle(
                            "Translate publisher explanation",
                            isOn: Binding(
                                get: { explanation },
                                set: {
                                    explanation = $0
                                    select(targetLocale ?? "")
                                })
                        )
                        .accessibilityIdentifier("reader.privateAI.explanation")
                        if explanation {
                            Text(verbatim: "\(edition.publisher) · \(edition.revision)")
                                .foregroundStyle(.secondary)
                        }
                    }
                    stateContent
                } footer: {
                    if sharedTitle == nil {
                        Text("AI text is private, may be inaccurate, and is not a published translation or a grade.")
                    }
                }
                .listRowBackground(ReaderSheetRow())
            }
            .scrollContentBackground(.hidden)
            .sheetTopEdgeBlur()
            .navigationTitle(sharedTitle ?? "Private AI translation")
            .appBarTypography()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationBackground { ReaderSheetMaterial() }
        .onAppear {
            if let initialLocale, targetLocale == nil, translation.displayedState == .chooseLanguage {
                select(initialLocale)
            }
        }
        .onChange(of: translation.displayedState) { _, state in
            if state == .closed { dismiss() }
        }
    }

    @ViewBuilder
    private var stateContent: some View {
        switch translation.displayedState {
        case .closed, .chooseLanguage:
            EmptyView()
        case .checking:
            ProgressView("Checking translation options")
        case .publisher:
            Text("A publisher translation is available in this language.")
                .accessibilityIdentifier("reader.privateAI.publisher")
        case .eligible:
            Button("Generate private translation") {
                if let targetLocale {
                    model.generatePrivateTranslation(for: hadith, locale: targetLocale, explanation: explanation)
                }
            }
            .accessibilityIdentifier("reader.privateAI.generate")
        case .starting:
            ProgressView("Starting translation")
        case .checkingJob:
            ProgressView("Checking translation status")
        case .pending:
            ProgressView("Translating")
            Button("Cancel translation", role: .destructive, action: translation.cancel)
                .accessibilityIdentifier("reader.privateAI.cancel")
        case .cancelling:
            ProgressView("Cancelling translation")
        case .cancelUnconfirmed:
            Text("Cancellation couldn't be confirmed.")
            checkAgain()
        case .signInRequired:
            Text("Sign in to use private AI translation.")
        case .unavailable:
            Text("Private AI translation is unavailable for this passage.")
        case .processingDenied:
            Text("This passage isn't approved for private AI translation.")
        case .quota(let retryAt):
            Text("You've reached your translation limit.")
            retryTime(retryAt)
        case .held(let retryAt):
            Text("This translation is on hold.")
            retryTime(retryAt)
            checkAgain()
        case .failed(let retryAt):
            Text("The translation check couldn't finish. Try again later.")
            retryTime(retryAt)
            checkAgain()
        case .cancelled:
            Text("Translation cancelled.")
            checkAgain()
        case .result(let result):
            if let targetLocale {
                if result.shared?.kind != "community" {
                    Text(verbatim: "Hadithly AI").font(.headline)
                }
                Text(verbatim: result.content)
                    .privacySensitive()
                    .environment(\.layoutDirection, LocaleFallback.isRTL(targetLocale) ? .rightToLeft : .leftToRight)
                    .accessibilityIdentifier("reader.privateAI.result")
            }
        }
    }

    private func select(_ code: String) {
        targetLocale = code.isEmpty ? nil : code
        if let targetLocale {
            model.inspectPrivateTranslation(for: hadith, locale: targetLocale, explanation: explanation)
        } else {
            translation.open()
        }
    }

    @ViewBuilder
    private func retryTime(_ timestamp: Double?) -> some View {
        if let timestamp, timestamp.isFinite {
            Text(Date(timeIntervalSince1970: timestamp / 1000), style: .relative)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func checkAgain() -> some View {
        if let targetLocale {
            Button("Check again") {
                model.inspectPrivateTranslation(for: hadith, locale: targetLocale, explanation: explanation)
            }
        }
    }
}
