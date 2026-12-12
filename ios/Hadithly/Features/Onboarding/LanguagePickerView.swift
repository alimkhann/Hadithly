import SwiftUI

struct ReadingLanguage: Identifiable, Hashable {
    let code: String
    let name: String

    var id: String { code }
    var flag: String {
        switch code {
        case "en": "🇬🇧"
        case "ar": "🇸🇦"
        case "ru": "🇷🇺"
        case "kk": "🇰🇿"
        case "ky": "🇰🇬"
        case "uz": "🇺🇿"
        case "tr": "🇹🇷"
        case "id": "🇮🇩"
        case "ur": "🇵🇰"
        case "fr": "🇫🇷"
        case "es-419": "🌎"
        case "pt-BR": "🇧🇷"
        case "sw": "🇰🇪"
        case "hi": "🇮🇳"
        case "bn": "🇧🇩"
        default: "🌐"
        }
    }
}

/// Languages the app actively supports for translations. English is the
/// default source language; the rest map to PRD phase-one priorities.
enum SupportedLanguages {
    static let all: [ReadingLanguage] = [
        ReadingLanguage(code: "en", name: "English"),
        ReadingLanguage(code: "ar", name: "العربية"),
        ReadingLanguage(code: "ru", name: "Русский"),
        ReadingLanguage(code: "kk", name: "Қазақша"),
        ReadingLanguage(code: "ky", name: "Кыргызча"),
        ReadingLanguage(code: "uz", name: "Oʻzbekcha"),
        ReadingLanguage(code: "tr", name: "Türkçe"),
        ReadingLanguage(code: "id", name: "Bahasa Indonesia"),
        ReadingLanguage(code: "ur", name: "اردو"),
        ReadingLanguage(code: "fr", name: "Français"),
        ReadingLanguage(code: "es-419", name: "Español (Latinoamérica)"),
        ReadingLanguage(code: "pt-BR", name: "Português (Brasil)"),
        ReadingLanguage(code: "sw", name: "Kiswahili"),
        ReadingLanguage(code: "hi", name: "हिन्दी"),
        ReadingLanguage(code: "bn", name: "বাংলা"),
    ]
}

struct LanguagePickerView: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.layoutDirection) private var direction
    @Environment(\.dynamicTypeSize) private var size
    @Binding var selection: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                Text("la2.language")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                if let preview = PreparedTranslationExample.translations[selection] {
                    Text(preview)
                        .font(.title3.weight(.medium))
                        .lineSpacing(3)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                        .environment(\.layoutDirection, LocaleFallback.isRTL(selection) ? .rightToLeft : .leftToRight)
                        .id(selection)
                        .transition(.opacity)
                        .accessibilityIdentifier("onboarding.languagePreview")
                }
                LazyVGrid(
                    columns: [
                        GridItem(.adaptive(minimum: size.isAccessibilitySize ? 300 : 146), spacing: Theme.Spacing.md)
                    ],
                    spacing: Theme.Spacing.md
                ) {
                    ForEach(SupportedLanguages.all) { language in
                        languageRow(language)
                    }
                }
                Text("la2.suggested").font(.footnote).foregroundStyle(palette.textSecondary)
            }
            .padding(Theme.Spacing.xl)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(palette.textPrimary)
        .id(direction)
    }

    private func languageRow(_ language: ReadingLanguage) -> some View {
        let selected = selection == language.code
        return Button {
            selection = language.code
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack {
                    Text(language.flag).font(.title2)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.body.weight(.medium))
                        .foregroundStyle(selected ? palette.interactive : palette.textSecondary)
                }
                .accessibilityHidden(true)
                Text(language.name).font(.body.weight(.medium))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
            .padding(Theme.Spacing.lg)
            .insetPanel(palette, selected: selected)
            .contentShape(Theme.Shape.panel)
        }
        .buttonStyle(QuietPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("onboarding.language.\(language.code)")
    }
}

#Preview {
    LanguagePickerView(selection: .constant("en"))
}
