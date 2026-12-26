import SwiftUI

enum AppLocalization {
    static func format(_ key: String, locale: Locale, _ arguments: CVarArg...) -> String {
        for code in LocaleFallback.fallbackChain(for: locale.identifier) {
            guard let path = Bundle.main.path(forResource: code, ofType: "lproj"),
                  let bundle = Bundle(path: path) else { continue }
            let template = bundle.localizedString(forKey: key, value: nil, table: nil)
            if template != key {
                return String(format: template, locale: locale, arguments: arguments)
            }
        }
        return String(format: key, locale: locale, arguments: arguments)
    }

    static func authenticity(scope: String, grade: String?, sourceName: String, locale: Locale) -> String {
        guard (scope == "hadith" || scope == "collection"), let grade else {
            return format("Authenticity not verified · %@", locale: locale, sourceName)
        }
        let label = ["sahih", "hasan", "daif"].contains(grade) ? string(grade.capitalized, locale: locale) : grade.capitalized
        return format(scope == "hadith" ? "%1$@ hadith · %2$@" : "%1$@ collection scope · %2$@", locale: locale, label, sourceName)
    }

    static func string(_ key: String, locale: Locale) -> String {
        for code in LocaleFallback.fallbackChain(for: locale.identifier) {
            guard let path = Bundle.main.path(forResource: code, ofType: "lproj"),
                  let bundle = Bundle(path: path) else { continue }
            let value = bundle.localizedString(forKey: key, value: nil, table: nil)
            if value != key { return value }
        }
        return key
    }
}

private struct AppNavigationTitle: ViewModifier {
    @Environment(\.locale) private var locale
    let key: String
    let tabs: Bool

    func body(content: Content) -> some View {
        content.navigationTitle(AppLocalization.string(key, locale: locale))
            .appBarTypography(tabs: tabs)
    }
}

/// The title is regular scrolling content, not a navigation-bar principal
/// view. Native back/close affordances keep their own safe-area position.
struct SettingsContentHeading: View {
    private let title: Text
    @ScaledMetric(relativeTo: .largeTitle) private var headingSize: CGFloat = 42
    @Environment(\.readerPalette) private var palette

    init(key: String, verbatim: Bool = false) {
        title = verbatim ? Text(verbatim: key) : Text(LocalizedStringKey(key))
    }

    init(title: LocalizedStringKey) {
        self.title = Text(title)
    }

    var body: some View {
        title
            .appFont(.largeTitle, scaledSize: headingSize, weight: .bold)
            .foregroundStyle(palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
            .accessibilityIdentifier("settings.scrollTitle")
    }
}

struct SettingsHeadingRow: View {
    let title: String

    var body: some View {
        SettingsContentHeading(key: title)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }
}

private struct SettingsNavigationChrome: ViewModifier {
    @Environment(\.readerPalette) private var palette

    func body(content: Content) -> some View {
        content
            .foregroundStyle(palette.textPrimary)
            .tint(palette.interactive)
            .settingsSoftTopScrollEdge()
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
    }
}

extension View {
    /// The iOS 26 navigation scroll-edge treatment is separate from toolbar
    /// background visibility. Keep actual scenery, Reader and bottom effects.
    @ViewBuilder func settingsNoTopScrollCurtain(enabled: Bool = true) -> some View {
        if #available(iOS 26.0, *), enabled {
            scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
    }

    @ViewBuilder func settingsSoftTopScrollEdge(enabled: Bool = true) -> some View {
        if #available(iOS 26.0, *), enabled {
            scrollEdgeEffectStyle(.soft, for: .top)
                .scrollEdgeEffectHidden(false, for: .top)
        } else {
            self
        }
    }

    func settingsNavigationChrome() -> some View {
        modifier(SettingsNavigationChrome())
    }

    func appNavigationTitle(_ key: String) -> some View {
        modifier(AppNavigationTitle(key: key, tabs: false))
    }

    func appTabTitle(_ key: String) -> some View {
        modifier(AppNavigationTitle(key: key, tabs: true))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
    }
}

enum RuntimeCopy {
    static let keys: [String] = [
        "Could not read that photo.",
        "Profile photo updated.",
        "Could not update your photo. Please try again.",
        "Export is unavailable right now.",
        "Export cancelled: device check did not pass.",
        "Export failed. Please try again.",
        "Export saved. Saved items: %lld. Reading positions: %lld.",
        "Use your original Hadithly account to finish or restore this purchase.",
        "Sign in to your Hadithly account before purchasing or restoring.",
        "Plans could not be loaded. Try again.",
        "No subscription plans are available right now.",
        "Purchase could not be completed. Try again.",
        "Restore failed. Use the original Hadithly account and store account, then try again.",
        "No active Hadithly+ purchase was found for this Hadithly account. Use the account that purchased Hadithly+.",
        "Your subscription could not be checked. Try Restore purchases again shortly.",
        "Purchase state could not be read. Contact support; reading remains available.",
        "Subscriptions are not configured for this build.",
        "Notifications are not allowed in system settings.",
        "Registering this device…",
        "This device is registered.",
        "Could not save notification settings.",
        "Could not register this device. Check your connection and try again.",
        "Choose no more than three evidence items.",
        "Each file must be 10 MB or smaller.",
        "Choose a JPEG, PNG, WebP, or PDF.",
        "Select this file again to retry the upload.",
        "Evidence could not be submitted. Please retry.",
        "Upload paused. Retry when you are ready.",
        "Enter an HTTPS source link without a username or password.",
        "This draft could not be loaded. Retry after the connection returns.",
        "Evidence status is unavailable. Try again when connected.",
        "Evidence could not be retried right now.",
        "Could not withdraw this suggestion.",
        "Could not delete this draft.",
        "Sign in again to upload evidence.",
        "Upload endpoint is unavailable.",
        "Could not add this file.",
        "Delete download",
        "Preparing…",
        "Restoring…",
        "Deleting…",
        "Sending…",
        "Export my data",
        "Submit with evidence",
        "Retry evidence upload",
        "Send private report",
        "View profile, picture, and name",
        "On",
        "Off",
        "Show less",
        "Read more",
        "Free",
        "Hadithly+ trial",
        "Account",
        "Confirm it is you before exporting your data.",
        "Notifications are not configured for this build."
    ]
    static let bindingKeys: [String] = ["This action could not be completed. Please try again.", "Check your connection and try again.", "Done", "Cancel", "Show Library list", "Show Library grid", "Remove bookmark", "Remove favorite", "Add to favorites", "Add note", "Edit note"]
    static let aliases: [String: String] = [
        "A store operation is pending for another Hadithly account. Sign in to the account that started it, then restore.": "Use your original Hadithly account to finish or restore this purchase.",
        "Sign in to your original Hadithly account to use this purchase.": "Use your original Hadithly account to finish or restore this purchase.",
        "Finish or restore the pending purchase with your original Hadithly account first.": "Use your original Hadithly account to finish or restore this purchase.",
        "Sign in to your original Hadithly account before restoring.": "Use your original Hadithly account to finish or restore this purchase.",
        "Could not save notification settings. Please try again.": "Could not save notification settings.",
        "Enter an HTTPS source link without credentials.": "Enter an HTTPS source link without a username or password.",
        "Draft status is unavailable. Retry when connected.": "This draft could not be loaded. Retry after the connection returns.",
        "Draft status is unavailable": "This draft could not be loaded. Retry after the connection returns.",
        "Select this file again to retry.": "Select this file again to retry the upload.",
        "Could not open the selected file.": "Could not add this file.",
        "Sign-in is reconnecting. Retry in a moment.": "Sign in again to upload evidence.",
        "Add Firebase configuration to enable FCM in this build.": "Notifications are not configured for this build.",
        "Restore purchases": "la2.restore"
    ]
    static func text(_ source: String, locale: Locale, fallback: String = "This action could not be completed. Please try again.") -> String {
        if source == "e4.appeal_error" { return AppLocalization.string(source, locale: locale) }
        if let alias = aliases[source] { return AppLocalization.string(alias, locale: locale) }
        if keys.contains(source), !source.contains("%lld") { return AppLocalization.string(source, locale: locale) }
        let pattern = #"^Export saved: ([0-9]+) saved items, ([0-9]+) reading positions\.$"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
           let first = Range(match.range(at: 1), in: source), let second = Range(match.range(at: 2), in: source),
           let saved = Int(source[first]), let positions = Int(source[second]) {
            return AppLocalization.format("Export saved. Saved items: %lld. Reading positions: %lld.", locale: locale, saved, positions)
        }
        return AppLocalization.string(fallback, locale: locale)
    }
}

struct RuntimeStatusNotice: View {
    @Environment(\.locale) private var locale
    let source: String
    var fallback = "This action could not be completed. Please try again."
    var body: some View { Text(RuntimeCopy.text(source, locale: locale, fallback: fallback)).accessibilityIdentifier("runtimeAudit.notice") }
}

#if DEBUG
struct RuntimeNoticeCopyAuditFixture: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var index = 0
    @State private var callbacks = 0
    private let opaque = "Original %lld %@ اسم"
    private var sources: [String] { RuntimeCopy.keys + RuntimeCopy.bindingKeys + ["Synthetic private diagnostic %@"] }
    private var step: Int { textSize.isAccessibilitySize ? 1 : 3 }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(opaque).accessibilityIdentifier("runtimeAudit.opaque")
                ForEach(index..<min(index + step, sources.count), id: \.self) { item in
                    Group {
                        if item < RuntimeCopy.keys.count || item == sources.count - 1 {
                            RuntimeStatusNotice(source: item == 6 ? "Export saved: 2 saved items, 3 reading positions." : sources[item])
                        } else {
                            Text(LocalizedStringKey(sources[item]))
                        }
                    }.accessibilityIdentifier("runtimeAudit.notice." + String(item))
                }
                Button("Next fixture notice") { index = (index + step) % sources.count }.accessibilityIdentifier("runtimeAudit.next")
                Button("Local callback") { callbacks += 1 }.accessibilityIdentifier("runtimeAudit.callback")
                Text(String(callbacks)).accessibilityIdentifier("runtimeAudit.callbacks")
            }.padding(24)
        }
    }
}
#endif

#if DEBUG
struct EdgeCopyAuditFixture: View {
    @Environment(\.locale) private var locale
    @State private var index = 0
    @State private var callbacks = 0
    let opaque = "Original %lld %@ اسم"
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            Text(opaque).accessibilityIdentifier("edgeAudit.opaque")
            Group {
                switch index {
                case 0: Text("Enter the code we sent to \("name%lld+%@person@example.test").")
                case 1: Text(savedFolderFilterTitle(nil, locale: locale))
                case 2: Text(CopyAttribution.line(collection: opaque, id: "57", source: "Source %@ %lld", isAI: true, locale: locale))
                default: Text(LocalizedStringKey(["Add bookmark", "Remove bookmark", "Add to favorites", "Remove favorite", "Add note", "Edit note", "Copy", "Share", "Suggest a translation", "Report translation", "Open in reader"][index - 3]))
                }
            }.accessibilityIdentifier("edgeAudit.notice")
            Button("Next fixture notice") { index = (index + 1) % 14 }.accessibilityIdentifier("edgeAudit.next")
            Button("Local callback") { callbacks += 1 }.accessibilityIdentifier("edgeAudit.callback")
            Text(String(callbacks)).accessibilityIdentifier("edgeAudit.callbacks")
        }.padding(24) }
    }
}
#endif

#if DEBUG
struct FinalWrapperCopyAuditFixture: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var index = 0
    private let keys: [String] = [
        "Not bookmarked", "Bookmark %@", "Bookmark current hadith", "Bookmark positioned hadith",
        "Remove bookmark for positioned hadith", "Expand chapters in %@", "Collapse chapters in %@",
        "Volumes and chapters", "Your private saved reading", "Type, appearance, and text", "This page",
        "Positioned hadith", "Close reader", "Close reader menu", "Open reader menu", "Sahih", "Hasan", "Daif",
        "Reading", "Library", "Support", "Account", "Saved items could not load", "Free", "Hadithly+ trial", "Off",
        "Contents", "Bookmarks & Notes", "Settings", "Search", "Back", "Show Library list", "Show Library grid",
        "Bookmarked", "Favorited", "Has note", "Unverified",
    ]
    private var step: Int { textSize.isAccessibilitySize ? 1 : 3 }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            ForEach(index..<min(index + step, keys.count), id: \.self) { item in
                Text(keys[item].contains("%@") ? AppLocalization.format(keys[item], locale: locale, "Original %lld %@ اسم") : AppLocalization.string(keys[item], locale: locale))
                    .accessibilityIdentifier("finalAudit.notice." + String(item))
            }
            Button("Next fixture notice") { index = (index + step) % keys.count }.accessibilityIdentifier("finalAudit.next")
        }.padding(24) }
    }
}
#endif

#if DEBUG
struct AuthenticityCopyAuditFixture: View {
    @Environment(\.locale) private var locale
    @State private var index = 0
    private let grades: [String?] = ["sahih", "hasan", nil, "custom", "sahih", nil]
    private let scopes = ["hadith", "collection", "unknown", "hadith", "unknown", "hadith"]
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 20) {
            Text(AppLocalization.authenticity(scope: scopes[index], grade: grades[index], sourceName: "Original %lld %@ اسم", locale: locale))
                .accessibilityIdentifier("authenticityAudit.notice")
            Button("Next fixture notice") { index = (index + 1) % scopes.count }.accessibilityIdentifier("authenticityAudit.next")
        }.padding(24) }
    }
}
#endif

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
        case "pt-PT": "🇵🇹"
        case "sw": "🇰🇪"
        case "hi": "🇮🇳"
        case "bn": "🇧🇩"
        case "de": "🇩🇪"
        case "es": "🇪🇸"
        case "it": "🇮🇹"
        case "ja": "🇯🇵"
        case "ko": "🇰🇷"
        case "ms": "🇲🇾"
        case "nl": "🇳🇱"
        case "uk": "🇺🇦"
        case "yue-Hant": "🇭🇰"
        case "zh-Hans": "🇨🇳"
        case "tg": "🇹🇯"
        case "tk": "🇹🇲"
        default: "🌐"
        }
    }
}

struct WebsiteLanguageRecommendation: Decodable, Sendable {
    let language: String?
    let suggestions: [String]
    let countryFirst: Bool
    let country: String?

    init(language: String?, suggestions: [String], countryFirst: Bool, country: String? = nil) {
        self.language = language
        self.suggestions = suggestions
        self.countryFirst = countryFirst
        self.country = country
    }

    func supportedSuggestions(
        preferredLanguages: [String] = Locale.preferredLanguages,
        available: [ReadingLanguage] = SupportedLanguages.websiteAll,
        regionFallback: String? = Locale.current.region?.identifier
    ) -> [String] {
        if let country, SupportedLanguages.isCountryCode(country) {
            return SupportedLanguages.websiteSuggestions(
                in: available, preferredLanguages: preferredLanguages, region: country)
        }
        guard let language else { return [] }
        if countryFirst, language == "ru", let regionFallback,
            ["KG", "UZ", "TJ", "TM"].contains(regionFallback.uppercased())
        {
            return SupportedLanguages.websiteSuggestions(
                in: available, preferredLanguages: preferredLanguages, region: regionFallback)
        }
        let preferred = SupportedLanguages.websitePreferredCode(preferredLanguages, in: available)
        let automatic = countryFirst ? language : preferred ?? language
        let candidates = [automatic] + suggestions + [preferred, language, "en"].compactMap { $0 }
        var result: [String] = []
        for tag in candidates {
            guard let code = SupportedLanguages.websitePreferredCode([tag], in: available),
                !result.contains(code)
            else { continue }
            result.append(code)
            if result.count == 3 { break }
        }
        return result
    }
}

private struct PreviewLanguageSuggestionsKey: EnvironmentKey {
    static let defaultValue: [String]? = nil
}

extension EnvironmentValues {
    var previewLanguageSuggestions: [String]? {
        get { self[PreviewLanguageSuggestionsKey.self] }
        set { self[PreviewLanguageSuggestionsKey.self] = newValue }
    }
}

#if DEBUG
private final class WebsiteLanguageSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

enum WebsiteLanguageLookup {
    static func country(fromTrace trace: String) -> String? {
        trace.split(whereSeparator: \.isNewline)
            .first { $0.hasPrefix("loc=") }
            .map { String($0.dropFirst(4)) }
            .flatMap { SupportedLanguages.isCountryCode($0) ? $0 : nil }
    }

    static func recommendation(
        preferredLanguages: [String] = Locale.preferredLanguages
    ) async -> WebsiteLanguageRecommendation? {
        let deadline = Duration.milliseconds(1600)
        return await withTaskGroup(of: WebsiteLanguageRecommendation?.self) { tasks in
            tasks.addTask {
                let configuration = URLSessionConfiguration.ephemeral
                configuration.timeoutIntervalForRequest = 1.6
                configuration.timeoutIntervalForResource = 1.6
                configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
                configuration.httpShouldSetCookies = false
                configuration.urlCredentialStorage = nil
                let session = URLSession(
                    configuration: configuration, delegate: WebsiteLanguageSessionDelegate(), delegateQueue: nil)
                defer { session.invalidateAndCancel() }
                if let traceURL = URL(string: "https://assets.hadithly.app/cdn-cgi/trace") {
                    var traceRequest = URLRequest(url: traceURL, timeoutInterval: 0.9)
                    traceRequest.setValue("text/plain", forHTTPHeaderField: "Accept")
                    if let (data, response) = try? await session.data(for: traceRequest),
                        (response as? HTTPURLResponse)?.statusCode == 200,
                        data.count <= 4096, let trace = String(data: data, encoding: .utf8),
                        let country = country(fromTrace: trace)
                    {
                        let hints = SupportedLanguages.websiteSuggestions(
                            preferredLanguages: preferredLanguages, region: country)
                        return WebsiteLanguageRecommendation(
                            language: hints.first, suggestions: hints,
                            countryFirst: SupportedLanguages.websiteCountryFirst.contains(country), country: country
                        )
                    }
                }
                guard !Task.isCancelled, let url = URL(string: "https://hadithly.app/api/site-language") else {
                    return nil
                }
                var request = URLRequest(url: url)
                let languages = preferredLanguages.compactMap(LocaleFallback.canonicalizeLocaleTag)
                let header = languages.prefix(5).enumerated().map { index, tag in
                    index == 0 ? tag : "\(tag);q=0.\(10 - index)"
                }.joined(separator: ",")
                request.setValue(header, forHTTPHeaderField: "Accept-Language")
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                guard let (data, response) = try? await session.data(for: request),
                    (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 4096,
                    let decoded = try? JSONDecoder().decode(WebsiteLanguageRecommendation.self, from: data),
                    decoded.language != nil
                else { return nil }
                return decoded
            }
            tasks.addTask {
                try? await Task.sleep(for: deadline)
                return nil
            }
            let first = await tasks.next() ?? nil
            tasks.cancelAll()
            return first
        }
    }
}
#endif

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

    static let websiteAll: [ReadingLanguage] = [
        ReadingLanguage(code: "en", name: "English"),
        ReadingLanguage(code: "ar", name: "العربية"),
        ReadingLanguage(code: "bn", name: "বাংলা"),
        ReadingLanguage(code: "de", name: "Deutsch"),
        ReadingLanguage(code: "es", name: "Español"),
        ReadingLanguage(code: "es-419", name: "Español (Latinoamérica)"),
        ReadingLanguage(code: "fr", name: "Français"),
        ReadingLanguage(code: "hi", name: "हिन्दी"),
        ReadingLanguage(code: "id", name: "Bahasa Indonesia"),
        ReadingLanguage(code: "it", name: "Italiano"),
        ReadingLanguage(code: "ja", name: "日本語"),
        ReadingLanguage(code: "kk", name: "Қазақша"),
        ReadingLanguage(code: "ko", name: "한국어"),
        ReadingLanguage(code: "ky", name: "Кыргызча"),
        ReadingLanguage(code: "ms", name: "Bahasa Melayu"),
        ReadingLanguage(code: "nl", name: "Nederlands"),
        ReadingLanguage(code: "pt-PT", name: "Português"),
        ReadingLanguage(code: "pt-BR", name: "Português (Brasil)"),
        ReadingLanguage(code: "ru", name: "Русский"),
        ReadingLanguage(code: "sw", name: "Kiswahili"),
        ReadingLanguage(code: "tg", name: "Тоҷикӣ"),
        ReadingLanguage(code: "tk", name: "Türkmençe"),
        ReadingLanguage(code: "tr", name: "Türkçe"),
        ReadingLanguage(code: "uk", name: "Українська"),
        ReadingLanguage(code: "ur", name: "اردو"),
        ReadingLanguage(code: "uz", name: "O‘zbekcha"),
        ReadingLanguage(code: "yue-Hant", name: "廣東話（繁體）"),
        ReadingLanguage(code: "zh-Hans", name: "简体中文"),
    ]

    static func websitePreferredCode(
        _ preferences: [String], in languages: [ReadingLanguage] = websiteAll
    ) -> String? {
        let supported = Set(languages.map(\.code))
        for preference in preferences {
            guard let canonical = LocaleFallback.canonicalizeLocaleTag(preference) else { continue }
            let tag = canonical.lowercased()
            let base = LocaleFallback.baseLanguage(of: canonical)
            let code: String
            if base == "yue" || tag.range(of: #"^zh-(hant-)?(hk|mo)(-|$)"#, options: .regularExpression) != nil {
                code = "yue-Hant"
            } else if tag == "es" || tag == "es-es" {
                code = "es"
            } else if base == "es" {
                code = "es-419"
            } else if base == "pt" {
                code = tag == "pt-br" || tag.hasPrefix("pt-br-") ? "pt-BR" : "pt-PT"
            } else if tag.range(of: #"^zh($|-(hans|cn|sg)(-|$))"#, options: .regularExpression) != nil {
                code = "zh-Hans"
            } else {
                code = base
            }
            if supported.contains(code) { return code }
        }
        return nil
    }

    static func websiteMatching(_ query: String, in languages: [ReadingLanguage], locale: Locale) -> [ReadingLanguage] {
        let term = searchKey(query)
        guard !term.isEmpty else { return languages }
        return languages.filter { language in
            var terms = [language.name, language.code]
            for namingLocale in [locale, Locale(identifier: "en")] {
                if let name = namingLocale.localizedString(forIdentifier: language.code) { terms.append(name) }
            }
            if language.code == "yue-Hant" { terms += ["Cantonese", "粵語", "香港", "澳門"] }
            return terms.contains { searchKey($0).contains(term) }
        }
    }

    private static let regionalLanguages: [String: Set<String>] = {
        var result = [String: Set<String>]()
        for identifier in Locale.availableIdentifiers {
            let components = Locale.Language.Components(identifier: identifier)
            if let region = components.region?.identifier, let language = components.languageCode?.identifier {
                result[region, default: []].insert(language)
            }
        }
        return result
    }()

    static func preferredCode(_ preferences: [String], in languages: [ReadingLanguage] = all) -> String? {
        for preference in preferences {
            guard let canonical = LocaleFallback.canonicalizeLocaleTag(preference) else { continue }
            let base = LocaleFallback.baseLanguage(of: canonical)
            if let match = languages.first(where: { $0.code == canonical })
                ?? languages.first(where: { $0.code == base })
                ?? languages.first(where: { $0.code.hasPrefix(base + "-") })
            {
                return match.code
            }
        }
        return nil
    }

    static func language(for code: String) -> ReadingLanguage {
        all.first { $0.code == code }
            ?? ReadingLanguage(
                code: code, name: Locale(identifier: code).localizedString(forIdentifier: code) ?? code
            )
    }

    private static let ignoredSearchCharacters = CharacterSet.nonBaseCharacters
        .union(.controlCharacters)
        .union(CharacterSet(charactersIn: "ـʻʼ‘’'"))

    private static func searchKey(_ text: String) -> String {
        text.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        .components(separatedBy: ignoredSearchCharacters).joined()
        .replacingOccurrences(of: "_", with: "-")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func matching(_ query: String, in languages: [ReadingLanguage], locale: Locale) -> [ReadingLanguage] {
        let term = searchKey(query)
        guard !term.isEmpty else { return languages }
        let locales = Set([locale, .current, Locale(identifier: "en")])
        var results = [ReadingLanguage]()
        for language in languages {
            let code = searchKey(language.code)
            if code == term {
                results.insert(language, at: 0)
            } else if code.hasPrefix(term) || searchKey(language.name).contains(term)
                || locales.contains(where: {
                    guard let name = $0.localizedString(forIdentifier: language.code) else { return false }
                    return searchKey(name).contains(term)
                })
            {
                results.append(language)
            }
        }
        return results
    }

    private static let websiteFixedSuggestions: [String: [String]] = [
        "KZ": ["kk", "ru", "en"], "KG": ["ky", "ru", "en"], "UZ": ["uz", "ru", "en"],
        "TJ": ["tg", "ru", "en"], "TM": ["tk", "ru", "en"],
    ]
    static let websiteCountryFirst = Set(websiteFixedSuggestions.keys)

    static func isCountryCode(_ code: String) -> Bool {
        code != "XX" && code.range(of: #"^[A-Z]{2}$"#, options: .regularExpression) != nil
    }
    private static let websiteRegionalLanguages: [String: String] = {
        let groups = [
            ("ar", "AE BH DZ EG IQ JO KW LB LY MA MR OM PS QA SA SD SO SY TN YE"),
            ("bn", "BD"), ("de", "AT DE LI"), ("es", "ES"),
            ("es-419", "AR BO CL CO CR CU DO EC GT HN MX NI PA PE PR PY SV UY VE"),
            ("fr", "BJ BF CD CF CG CI FR GA GN MC ML NE SN TG"), ("hi", "IN"), ("id", "ID"),
            ("it", "IT SM"), ("ja", "JP"), ("kk", "KZ"), ("ko", "KR"), ("ms", "BN MY"),
            ("nl", "NL"), ("pt-BR", "BR"), ("pt-PT", "PT AO CV GW MZ ST TL"), ("ru", "RU"), ("ky", "KG"), ("uz", "UZ"),
            ("tg", "TJ"), ("tk", "TM"), ("uk", "UA"),
            ("sw", "KE TZ"), ("tr", "TR"), ("ur", "PK"), ("yue-Hant", "HK MO"), ("zh-Hans", "CN"),
        ]
        return Dictionary(
            uniqueKeysWithValues: groups.flatMap { language, countries in
                countries.split(separator: " ").map { (String($0), language) }
            })
    }()

    private static let websiteRegionalCandidates: [String: [String]] = [
        "BE": ["nl", "fr", "de", "en"], "CA": ["en", "fr"], "CH": ["de", "fr", "en"],
        "IN": ["hi", "bn", "ur", "en"], "KE": ["sw", "en"], "LU": ["fr", "de", "en"],
        "MY": ["ms", "en", "zh-Hans"], "PK": ["ur", "en"], "SG": ["en", "ms", "zh-Hans"],
        "TZ": ["sw", "en"], "US": ["en", "es-419"],
    ]

    private static let websiteSupplementalLanguages: [String: [String]] = {
        let groups = [
            ("AM AZ BY GE RU", "ru en"),
            ("MD", "ru uk en"), ("UA", "uk ru en"),
            ("HK", "yue-Hant en zh-Hans"), ("MO", "yue-Hant zh-Hans en"), ("CN", "zh-Hans en yue-Hant"),
            ("MY SG BN", "ms en zh-Hans"), ("IN", "hi en bn ur"), ("BD", "bn en"),
            ("PK", "ur en hi"), ("ID", "id en ms"), ("DZ MA TN", "ar fr en"),
            ("AE BH KW OM QA SA", "ar en ur"), ("LB", "ar fr en"), ("BE", "nl fr de en"),
            ("CH", "de fr it en"), ("LU", "fr de en"), ("CA", "en fr"), ("US", "en es-419"),
            ("MC", "fr it en"), ("BR", "pt-BR es-419 en"), ("PT AO CV GW MZ ST TL", "pt-PT en"), ("ES", "es en fr"),
            ("KE TZ", "sw en"),
        ]
        return Dictionary(
            uniqueKeysWithValues: groups.flatMap { countries, languages in
                let tags = languages.split(separator: " ").map(String.init)
                return countries.split(separator: " ").map { (String($0), tags) }
            })
    }()

    static func websiteSuggestions(
        in languages: [ReadingLanguage] = websiteAll,
        preferredLanguages: [String] = Locale.preferredLanguages,
        region: String? = Locale.current.region?.identifier
    ) -> [String] {
        let country = region?.uppercased() ?? ""
        let primary = websitePreferredCode(preferredLanguages, in: languages)
        let regional =
            websiteRegionalCandidates[country]?.first
            ?? websiteRegionalLanguages[country]
            ?? "en"
        let candidates =
            websiteFixedSuggestions[country]
            ?? ([primary, regional].compactMap { $0 } + (websiteSupplementalLanguages[country] ?? []) + ["en"])
        var result: [String] = []
        for tag in candidates {
            guard let code = websitePreferredCode([tag], in: languages), !result.contains(code) else { continue }
            result.append(code)
            if result.count == 3 { break }
        }
        return result
    }

    static func pickerLanguages(
        available: [String]? = nil, websitePreview: Bool,
        preferredLanguages: [String] = Locale.preferredLanguages,
        region: String? = Locale.current.region?.identifier,
        resolvedSuggestions: [String]? = nil
    ) -> [ReadingLanguage] {
        let suggestions =
            resolvedSuggestions
            ?? websiteSuggestions(
                preferredLanguages: preferredLanguages, region: region)
        return websiteOrdered(
            available: available ?? (websitePreview ? nil : all.map(\.code)),
            preferredLanguages: preferredLanguages, region: region, resolvedSuggestions: suggestions)
    }

    static func websiteOrdered(
        available: [String]? = nil,
        preferredLanguages: [String] = Locale.preferredLanguages,
        region: String? = Locale.current.region?.identifier,
        resolvedSuggestions: [String]? = nil
    ) -> [ReadingLanguage] {
        let options =
            available.map { codes in
                Set(codes).map { code in websiteAll.first { $0.code == code } ?? language(for: code) }
            } ?? websiteAll
        let suggestions =
            resolvedSuggestions.map { hints in
                hints.compactMap { websitePreferredCode([$0], in: options) }.reduce(into: [String]()) {
                    if !$0.contains($1) { $0.append($1) }
                }
            } ?? websiteSuggestions(in: options, preferredLanguages: preferredLanguages, region: region)
        let collationCode = suggestions.first ?? "en"
        let collation = Locale(identifier: collationCode == "yue-Hant" ? "en" : collationCode)
        let pinned = suggestions.compactMap { code in options.first { $0.code == code } }
        let tail = options.filter { !suggestions.contains($0.code) }.sorted {
            let result = $0.name.compare(
                $1.name, options: [.caseInsensitive, .diacriticInsensitive], locale: collation)
            return result == .orderedSame ? $0.code < $1.code : result == .orderedAscending
        }
        return pinned + tail
    }

    static func ordered(
        available: [String]? = nil,
        preferredLanguages: [String] = Locale.preferredLanguages,
        region: String? = Locale.current.region?.identifier,
        locale: Locale = .current
    ) -> [ReadingLanguage] {
        let options = available.map { Set($0).map(language(for:)) } ?? all
        let alphabetic = options.sorted { lhs, rhs in
            let order = lhs.name.compare(rhs.name, options: .caseInsensitive, locale: locale)
            return order == .orderedSame ? lhs.code < rhs.code : order == .orderedAscending
        }
        var suggestions: [String] = []
        func suggest(_ tag: String) {
            if let code = preferredCode([tag], in: alphabetic), !suggestions.contains(code) {
                suggestions.append(code)
            }
        }
        suggest(preferredCode(preferredLanguages, in: alphabetic) ?? "en")
        if let region = region?.uppercased(), let local = regionalLanguages[region] {
            let likely = Locale.Language(identifier: "und-\(region)").maximalIdentifier
            suggest(LocaleFallback.baseLanguage(of: likely))
            for language in alphabetic where suggestions.count < 3 {
                let base = language.code.prefix { $0 != "-" }
                if base != "en", local.contains(String(base)) { suggest(String(base)) }
            }
        }
        suggest("en")
        return suggestions.compactMap { code in alphabetic.first { $0.code == code } }
            + alphabetic.filter { !suggestions.contains($0.code) }
    }
}

struct LanguageRequestOption: Identifiable, Hashable {
    let code: String
    let name: String
    let englishName: String
    var id: String { code }
}

enum LanguageRequestCatalog {
    private static let canonicalCodes = """
        aa ab ace ach ada ady ae aeb af afh agq ain ak akk akz ale aln alt am an ang anp ar arc
        arn aro arp arq ars arw ary arz as asa ase ast av avk awa ay az ba bal ban bar bas bax bbc
        bbj be bej bem bew bez bfd bfq bg bgc bgn bho bi bik bin bjn bkm bla blo bm bn bo bpy bqi
        br bra brh brx bs bss bua bug bum byn byv ca cad car cay cch ccp ce ceb cgg ch chb chg chk
        chm chn cho chp chr chy cic ckb co cop cps cr crh crj crk crl crm cs csb csw cu cv cy da
        dak dar dav de del den dgr din dje doi dsb dtp dua dum dv dyo dyu dz dzg ebu ee efi egl egy
        eka el elx en enm eo es esu et eu ewo ext fa fan ff fi fil fit fj fo fon fr frc frm
        fro frp frr frs fur fy ga gaa gag gan gay gba gbz gd gez gil gl glk gmh gn goh gon gor got
        grb grc gsw gu guc gur guz gv gwi ha hai hak haw he hi hif hil hit hmn ho hr hsb hsn ht
        hu hup hy hz ia iba ibb id ie ig ii ik ilo inh io is it iu izh ja jam jbo jgo jmc
        jpr jrb jut jv ka kaa kab kac kaj kam kaw kbd kbl kcg kde kea ken kfo kg kgp kha kho khq khw
        ki kiu kj kk kkj kl kln km kmb kn ko koi kok kos kpe kr krc kri krj krl kru ks ksb ksf
        ksh ku kum kut kv kw kxv ky la lad lag lah lam lb lez lfn lg li lij liv lkt lmo ln lo
        lol loz lrc lt ltg lu lua lui lun luo lus luy lv lzh lzz mad maf mag mai mak man mas mde mdf
        mdr men mer mfe mg mga mgh mgo mh mi mic min mk ml mn mnc mni moh mos mr mrj ms mt mua
        mus mwl mwr mwv my mye myv mzn na nan nap naq nb nd nds ne new ng nia niu njo nl nmg nn
        nnh no nog non nov nqo nr nso nus nv nwc ny nym nyn nyo nzi oc oj om or os osa ota pa
        pag pal pam pap pau pcd pcm pdc pdt peo pfl phn pi pl pms pnt pon pqm prg pro ps pt qu quc
        qug raj rap rar rgn rhg rif rm rn ro rof rom rtm ru rue rug rup rw rwk sa sad sah sam saq
        sas sat saz sba sbp sc scn sco sd sdc sdh se see seh sei sel ses sg sga sgs shi shn shu si
        sid sk sl sli sly sm sma smj smn sms sn snk so sog sq sr srn srr ss ssy st stq su suk
        sus sux sv sw swb syc syr szl ta tcy te tem teo ter tet tg th ti tig tiv tk tkl tkr tlh
        tli tly tmh tn to tog tok tpi tr tru trv ts tsd tsi tt ttt tum tvl tw twq ty tyv tzm udm
        ug uga uk umb ur uz vai ve vec vep vi vls vmf vmw vo vot vro vun wa wae wal war was wbp
        wo wuu xal xh xmf xnr xog yao yap yav ybb yi yo yrl yue za zap zbl zea zen zgh zh zu zun
        zza
        """

    static let codes = Set(canonicalCodes.split(whereSeparator: \.isWhitespace).map(String.init))

    static let options: [LanguageRequestOption] = {
        let excluded = Set(SupportedLanguages.websiteAll.map { LocaleFallback.baseLanguage(of: $0.code) })
        let english = Locale(identifier: "en")
        return codes.sorted().compactMap { code in
            guard !excluded.contains(code),
                let englishName = english.localizedString(forIdentifier: code),
                englishName != code
            else { return nil }
            let native = Locale(identifier: code).localizedString(forIdentifier: code)
            return LanguageRequestOption(
                code: code, name: native == code ? englishName : native ?? englishName, englishName: englishName)
        }
    }()

    static func matching(_ query: String, locale: Locale) -> [LanguageRequestOption] {
        func key(_ value: String) -> String {
            value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let term = key(query)
        let candidates = options.compactMap { language -> (LanguageRequestOption, String)? in
            let localName = locale.localizedString(forIdentifier: language.code) ?? language.englishName
            guard
                term.isEmpty
                    || [language.code, language.name, language.englishName, localName]
                        .contains(where: { key($0).contains(term) })
            else { return nil }
            return (language, localName)
        }
        return candidates.sorted { lhs, rhs in
            if !term.isEmpty, (lhs.0.code == term) != (rhs.0.code == term) { return lhs.0.code == term }
            let ordered = lhs.1.compare(rhs.1, options: [.caseInsensitive, .diacriticInsensitive], locale: locale)
            return ordered == .orderedSame ? lhs.0.code < rhs.0.code : ordered == .orderedAscending
        }.map(\.0)
    }
}
