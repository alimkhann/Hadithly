#if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
import SwiftUI
import UIKit
import CryptoKit

// Classical public-domain matn: open-hadith-data 0.1.0, bukhari:69.
// The structure is CC BY 4.0. Bundled translations are independently
// prepared from that matn, for isolated owner preview only.
enum PreviewFirstReadingSample {
    static let original = "يسروا ولا تعسروا، وبشروا ولا تنفروا."
    static let reference = "Sahih al-Bukhari 69"
    static let narrator = "Anas ibn Malik"
    static let referenceURL = URL(string: "https://sunnah.com/bukhari:69")!
    static let fawazReferenceURL = URL(
        string:
            "https://raw.githubusercontent.com/fawazahmed0/hadith-api/df57907be35291c91ad6a6691180e22ca9920784/editions/ara-bukhari/69.min.json"
    )!
    static let originalSourceURL = URL(string: "https://github.com/samt-qa/open-hadith-data")!
    static let structureLicenseURL = URL(string: "https://creativecommons.org/licenses/by/4.0/")!

    static let aiTranslations: [String: String] = [
        "en": "Make things easy and do not make them difficult. Give good news and do not drive people away.",
        "bn": "সহজ করো, কঠিন করো না। সুসংবাদ দাও, মানুষকে বিমুখ করো না।",
        "de": "Erleichtert es und erschwert es nicht. Verkündet frohe Botschaft und schreckt die Menschen nicht ab.",
        "es": "Facilitad las cosas y no las dificultéis. Dad buenas noticias y no alejéis a la gente.",
        "es-419": "Faciliten las cosas y no las dificulten. Den buenas noticias y no alejen a la gente.",
        "fr":
            "Facilitez les choses et ne les rendez pas difficiles. Annoncez de bonnes nouvelles et ne repoussez pas les gens.",
        "hi": "आसानी पैदा करो, कठिनाई मत पैदा करो। खुशखबरी दो, लोगों को दूर मत करो।",
        "id": "Permudahlah dan jangan mempersulit. Sampaikan kabar gembira dan jangan membuat orang menjauh.",
        "it": "Rendete le cose facili e non difficili. Date buone notizie e non allontanate le persone.",
        "ja": "物事を容易にし、難しくしてはならない。良い知らせを伝え、人々を遠ざけてはならない。",
        "kk": "Жеңілдетіңдер, қиындатпаңдар. Сүйінші хабар жеткізіңдер, адамдарды бездірмеңдер.",
        "ko": "쉽게 하고 어렵게 하지 말라. 기쁜 소식을 전하고 사람들을 멀어지게 하지 말라.",
        "ky": "Жеңилдеткиле, кыйындатпагыла. Сүйүнчүлөгүлө, адамдарды алыстатпагыла.",
        "ms": "Permudahkanlah dan jangan menyusahkan. Sampaikan berita gembira dan jangan menjauhkan orang.",
        "nl": "Maak het gemakkelijk en niet moeilijk. Breng goed nieuws en stoot mensen niet af.",
        "pt-BR": "Facilitem as coisas e não as dificultem. Deem boas notícias e não afastem as pessoas.",
        "pt-PT": "Facilitem as coisas e não as tornem difíceis. Anunciem boas notícias e não afastem as pessoas.",
        "ru": "Облегчайте, а не затрудняйте. Радостно возвещайте, а не отталкивайте людей.",
        "sw": "Rahisisheni mambo wala msiyafanye magumu. Toeni habari njema wala msiwafukuze watu.",
        "tg": "Осон кунед ва душвор насозед. Мужда диҳед ва мардумро дур насозед.",
        "tk": "Ýeňilleşdiriň, kynlaşdyrmaň. Hoş habar beriň, adamlary daşlaşdyrmaň.",
        "tr": "Kolaylaştırın, zorlaştırmayın. Müjdeleyin, insanları uzaklaştırmayın.",
        "uk": "Полегшуйте, а не ускладнюйте. Звіщайте радісні новини й не відштовхуйте людей.",
        "ur": "آسانی پیدا کرو، دشواری نہ پیدا کرو۔ خوشخبری دو اور لوگوں کو دور نہ کرو۔",
        "uz": "Osonlashtiring, qiyinlashtirmang. Xushxabar bering, odamlarni uzoqlashtirmang.",
        "yue-Hant": "要令人容易，唔好令人為難。要報喜訊，唔好趕走人。",
        "zh-Hans": "让事情变得容易，不要使其困难。传报喜讯，不要使人疏远。",
    ]

    static var available: [String] {
        SupportedLanguages.websiteAll.map(\.code).filter { $0 == "ar" || aiTranslations[$0] != nil }
    }

    static func translation(for code: String) -> String? {
        aiTranslations[code]
    }

    static func previewText(for code: String) -> String? {
        code == "ar" ? original : translation(for: code)
    }

    struct PublisherEdition: Sendable {
        let code: String
        let translator: String?
        let sha256: String
        var publisherSourceURL: URL? = nil

        var url: URL {
            URL(
                string:
                    "https://raw.githubusercontent.com/fawazahmed0/hadith-api/df57907be35291c91ad6a6691180e22ca9920784/editions/\(code)-bukhari/69.min.json"
            )!
        }
    }

    struct PublisherRecord: Sendable {
        let edition: PublisherEdition
        let text: String
    }

    struct PublisherPair: Sendable {
        var arabic: PublisherRecord? = nil
        var translation: PublisherRecord? = nil
    }

    private struct PinnedResponse: Decodable {
        let hadiths: [Passage]
        struct Passage: Decodable {
            let hadithnumber: Int
            let arabicnumber: Int
            let text: String
            let reference: Reference
        }
        struct Reference: Decodable {
            let book: Int
            let hadith: Int
        }
    }

    // Native owner-local reading only. These pinned hashes assert upstream
    // record identity; they are not release rights or translation grants.
    private static let ownerEditions: [String: PublisherEdition] = [
        "ar": .init(
            code: "ara", translator: nil, sha256: "906f3e25696371cd0b4d8b0fc80e7f305b1e7113063685d66a4483dc45941e2e"),
        "bn": .init(
            code: "ben", translator: nil, sha256: "7da8d6d08543724f6805e91e08d7bc15ebb158e2da5cfd0937dc7fdcac5cde6b"),
        "en": .init(
            code: "eng", translator: "Muhsin Khan",
            sha256: "6bb0d07a5943696e62c98b76ba1f837071781ab708f3713b56077fdc087d4777"),
        "fr": .init(
            code: "fra", translator: nil, sha256: "54d1ef0880b3d33a7463fe839cee3c6abdc7e8e697ae5693d33d6ba039933e3b"),
        "id": .init(
            code: "ind", translator: nil, sha256: "c0393f8501ad4cd19d86b3d766e8e93add0ad7d55a815979aadda1f96744777c"),
        "ru": .init(
            code: "rus", translator: "Abdullah Nirsha And Editors Of Daura.com",
            sha256: "1b0b5c981e9eb2243cbe9390541ce4dddab953472a77872c47b2eb609852bdf6",
            publisherSourceURL: URL(string: "https://isnad.link/book/sahih-al-buhari")),
        "tr": .init(
            code: "tur", translator: nil, sha256: "ce989bb571b4858c61759f218d0e83d38329ee3bafeebbbc84c27ecb81190f76"),
        "ur": .init(
            code: "urd", translator: nil, sha256: "46ff9461f2250a4c7b6603415d273c2ebe37b1e5d76e85d2c045285900913d21"),
    ]

    @MainActor private static var ownerCache: [String: PublisherRecord] = [:]
    @MainActor private static var displayedPublisherText: [String: String] = [:]

    static func hasOwnerPublisher(_ code: String) -> Bool {
        #if HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
        AppMode.isFunctionalLocalPreview && ownerEditions[code] != nil
        #else
        false
        #endif
    }

    @MainActor
    private static func ownerRecord(for code: String) async -> PublisherRecord? {
        #if HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
        guard hasOwnerPublisher(code), let edition = ownerEditions[code] else { return nil }
        if let cached = ownerCache[code] { return cached }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 3
        configuration.timeoutIntervalForResource = 4
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(from: edition.url),
            !Task.isCancelled,
            let http = response as? HTTPURLResponse, http.statusCode == 200,
            data.count < 8_192,
            SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == edition.sha256,
            let body = try? JSONDecoder().decode(PinnedResponse.self, from: data),
            body.hadiths.count == 1,
            let row = body.hadiths.first,
            row.hadithnumber == 69, row.arabicnumber == 69,
            row.reference.book == 3, row.reference.hadith == 11,
            !row.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        let record = PublisherRecord(edition: edition, text: row.text)
        ownerCache[code] = record
        return record
        #else
        return nil
        #endif
    }

    @MainActor
    static func ownerPair(for code: String, wantsTranslation: Bool) async -> PublisherPair {
        guard hasOwnerPublisher(code) else { return .init() }
        if !wantsTranslation || code == "ar" {
            return .init(arabic: await ownerRecord(for: "ar"))
        }
        async let arabic = ownerRecord(for: "ar")
        async let translation = ownerRecord(for: code)
        guard let original = await arabic, let translated = await translation else { return .init() }
        return .init(arabic: original, translation: translated)
    }

    @MainActor
    static func rememberDisplayedPublisher(
        _ pair: PublisherPair, for code: String,
        wantsArabic: Bool, wantsTranslation: Bool
    ) {
        if wantsTranslation {
            displayedPublisherText[code] = pair.translation?.text
        }
        if wantsArabic {
            displayedPublisherText["ar"] = pair.arabic?.text
        }
    }

    @MainActor
    static func displayedPreviewText(for code: String) -> String? {
        displayedPublisherText[code] ?? previewText(for: code)
    }
}

struct PreviewFirstReadingPage: View {
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    @Binding var language: String
    @Binding var mode: ReadingTextMode

    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.onboardingPageProgress) private var pageProgress
    @State private var showingLanguages = false
    @State private var showingSources = false
    @State private var presentingArabic = false
    @State private var presentingTranslation = false
    @State private var arabicVisible = false
    @State private var translationVisible = false
    @State private var presentedLanguage = ""
    @State private var presentedPublisher = PreviewFirstReadingSample.PublisherPair()
    @State private var waitingForPublisher = false
    @Binding var seenAI: Set<String>
    @State private var inkLanguage: String?
    @State private var cardHeight: CGFloat = 0
    @State private var firstPresentation = true
    @ScaledMetric(relativeTo: .caption) private var narratorSize = 12.0

    private var hasTranslation: Bool {
        PreviewFirstReadingSample.translation(for: language) != nil
    }

    private var actualMode: ReadingTextMode {
        hasTranslation ? mode : .arabic
    }

    private var revealID: String { "\(language)|\(actualMode)" }

    var body: some View { AnyView(content) }

    private var content: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack(spacing: Theme.Spacing.sm) {
                    Text("First reading")
                        .appFont(.largeTitle, weight: .bold)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("onboarding.firstReading.title")
                    Spacer(minLength: 0)
                    languageButton(menuWidth: min(328, max(224, geometry.size.width - 44)))
                }
                .modifier(OnboardingStagger(index: 0, count: 3))

                GeometryReader { cardViewport in
                    let needsScroll = cardHeight + 24 > cardViewport.size.height
                    ScrollView {
                        VStack(spacing: 0) {
                            Spacer(minLength: 12)
                            readingCard
                                .fixedSize(horizontal: false, vertical: true)
                                .onGeometryChange(for: CGFloat.self) {
                                    $0.size.height
                                } action: {
                                    cardHeight = $0
                                }
                            Spacer(minLength: 12)
                        }
                        .frame(minHeight: cardViewport.size.height)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDisabled(!needsScroll)
                    .mask {
                        if needsScroll {
                            VStack(spacing: 0) {
                                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 12)
                                Color.black
                                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 12)
                            }
                        } else {
                            Color.black
                        }
                    }
                }
                .modifier(OnboardingStagger(index: 1, count: 3))

                modeOptions
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("onboarding.readingText")
                    .modifier(OnboardingStagger(index: 2, count: 3))
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.top, Theme.Spacing.lg)
            .frame(maxWidth: ReadingStage.column)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(palette.textPrimary)
        .task(id: revealID) { await transitionReading() }
        .onChange(of: language) { oldValue, newValue in
            if newValue == "ar" { mode = .arabic } else if oldValue == "ar" { mode = .both }
        }
        .sheet(isPresented: $showingSources) { sourceSheet }
    }

    @MainActor
    private func transitionReading() async {
        let wantsArabic = actualMode != .translation
        let wantsTranslation = actualMode != .arabic
        let targetLanguage = language
        let animate = !reduceMotion && !voiceOver
        waitingForPublisher = presentedLanguage.isEmpty && PreviewFirstReadingSample.hasOwnerPublisher(targetLanguage)
        async let resolved = PreviewFirstReadingSample.ownerPair(
            for: targetLanguage, wantsTranslation: wantsTranslation)
        if firstPresentation, animate, pageProgress == 0 {
            do { try await Task.sleep(for: .milliseconds(480)) } catch { return }
        }
        let publisher = await resolved
        guard !Task.isCancelled else { return }
        waitingForPublisher = false
        firstPresentation = false
        let replacingArabic = presentedPublisher.arabic?.edition.code != publisher.arabic?.edition.code
        let replacing =
            presentedLanguage != targetLanguage
            || presentedPublisher.translation?.edition.code != publisher.translation?.edition.code
        let removingArabic = presentingArabic && (!wantsArabic || replacingArabic)
        let removingTranslation = presentingTranslation && (!wantsTranslation || replacing)
        if removingArabic || removingTranslation {
            withAnimation(animate ? .easeIn(duration: 0.22) : nil) {
                if removingArabic { arabicVisible = false }
                if removingTranslation { translationVisible = false }
            }
            if animate {
                do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
            }
        }
        guard !Task.isCancelled else { return }
        let addingArabic = wantsArabic && !arabicVisible
        let addingTranslation = wantsTranslation && (!translationVisible || replacing)
        let changingSize =
            presentingArabic != wantsArabic || presentingTranslation != wantsTranslation || replacing || replacingArabic
        withAnimation(animate ? .smooth(duration: 0.34) : nil) {
            presentingArabic = wantsArabic
            presentingTranslation = wantsTranslation
            presentedLanguage = targetLanguage
            presentedPublisher = publisher
            if !wantsArabic { arabicVisible = false }
            if !wantsTranslation { translationVisible = false }
            if addingTranslation { inkLanguage = nil }
        }
        if animate && changingSize && (addingArabic || addingTranslation) {
            do { try await Task.sleep(for: .milliseconds(185)) } catch { return }
        }
        guard !Task.isCancelled else { return }
        if addingTranslation {
            if publisher.translation != nil {
                inkLanguage = nil
            } else if animate, !seenAI.contains(targetLanguage) {
                inkLanguage = targetLanguage
            } else {
                inkLanguage = nil
                seenAI.insert(targetLanguage)
            }
        }
        PreviewFirstReadingSample.rememberDisplayedPublisher(
            publisher, for: targetLanguage,
            wantsArabic: wantsArabic, wantsTranslation: wantsTranslation)
        withAnimation(animate ? .timingCurve(0.25, 0.46, 0.3, 1, duration: 0.44) : nil) {
            if addingArabic { arabicVisible = true }
            if addingTranslation { translationVisible = true }
        }
    }

    private var readingCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    sourceButton
                    sourceBadge
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                    sourceButton
                    sourceBadge
                }
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                if waitingForPublisher {
                    ProgressView()
                        .accessibilityLabel(Text("Loading…"))
                        .frame(maxWidth: .infinity, minHeight: 72)
                }
                if presentingArabic {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        if presentedPublisher.arabic == nil { narratorLine(arabic: true) }
                        HadithReadingText(
                            arabicText: presentedPublisher.arabic?.text ?? PreviewFirstReadingSample.original,
                            translation: nil,
                            translationLanguage: "ar", arabicVisible: true, translationVisible: false,
                            arabicFontSize: 29, textColor: palette.textPrimary
                        )
                    }
                    .modifier(ReadingTextReveal(visible: arabicVisible, geometric: !reduceMotion))
                }
                if presentingTranslation,
                    let translation = presentedPublisher.translation?.text
                        ?? PreviewFirstReadingSample.translation(for: presentedLanguage)
                {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        if presentedPublisher.translation == nil { narratorLine(arabic: false) }
                        translationText(translation, for: presentedLanguage)
                            .appFont(.title3)
                            .lineSpacing(5)
                            .environment(
                                \.layoutDirection, LocaleFallback.isRTL(presentedLanguage) ? .rightToLeft : .leftToRight
                            )
                    }
                    .modifier(ReadingTextReveal(visible: translationVisible, geometric: !reduceMotion))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("onboarding.dailyText")
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.top, Theme.Spacing.sm)
        .padding(.bottom, Theme.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { DashboardGlass() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding.centerPanel")
    }

    @ViewBuilder
    private func translationText(_ text: String, for code: String) -> some View {
        if inkLanguage == code && translationVisible {
            ReaderInkText(
                text: text,
                request: .init(requested: true, active: true, consume: { _ = seenAI.insert(code) })
            )
            .id(code)
        } else {
            Text(verbatim: text)
        }
    }

    private func narratorLine(arabic: Bool) -> some View {
        Text(verbatim: arabic ? "عن أنس بن مالك رضي الله عنه" : PreviewFirstReadingSample.narrator)
            .font(.system(size: narratorSize))
            .foregroundStyle(palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(
                \.layoutDirection, arabic || LocaleFallback.isRTL(presentedLanguage) ? .rightToLeft : .leftToRight)
    }

    private var sourceButton: some View {
        Button {
            AppHaptics.impact(.soft)
            showingSources = true
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Circle()
                    .fill(ReaderGradeDot.color(for: .sahih, palette: palette))
                    .frame(width: 8, height: 8)
                Text(
                    verbatim: ReaderSourceLabel.shortName(collectionSlug: "bukhari", collectionName: "Sahih al-Bukhari")
                        + " – 69"
                )
                .appFont(.caption, weight: .semibold)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .foregroundStyle(palette.textPrimary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Sources"))
        .accessibilityValue(Text(verbatim: PreviewFirstReadingSample.reference))
        .accessibilityIdentifier("onboarding.reference")
    }

    @ViewBuilder private var sourceBadge: some View {
        if presentedPublisher.translation != nil || (!presentingTranslation && presentedPublisher.arabic != nil) {
            Text(verbatim: "F")
                .appFont(.caption, weight: .medium)
                .foregroundStyle(palette.textSecondary)
                .accessibilityLabel(Text(verbatim: "Fawaz Hadith API"))
                .accessibilityIdentifier("onboarding.fawazSourceLabel")
        } else if presentingTranslation {
            aiBadge
        }
    }

    private var aiBadge: some View {
        Text(verbatim: "AI")
            .appFont(.caption, weight: .medium)
            .foregroundStyle(palette.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(Text("AI translation"))
            .accessibilityIdentifier("onboarding.aiTranslationLabel")
    }

    private func languageButton(menuWidth: CGFloat) -> some View {
        Button {
            AppHaptics.impact(.soft)
            showingLanguages = true
        } label: {
            Image(systemName: "globe")
                .font(.system(size: 19, weight: .medium))
                .frame(width: 44, height: 44)
                .readerControlSurface(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PreviewReadingPressStyle())
        .foregroundStyle(palette.textPrimary)
        .accessibilityLabel(Text("Reading language"))
        .accessibilityValue(
            Text(verbatim: SupportedLanguages.websiteAll.first { $0.code == language }?.name ?? language)
        )
        .accessibilityIdentifier("onboarding.readingLanguage")
        .popover(isPresented: $showingLanguages, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            languagePopover(width: menuWidth)
        }
    }

    @ViewBuilder private var modeOptions: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: Theme.Spacing.sm) {
                modeOption(.both, "Arabic and translation", symbol: "character.bubble", identifier: "both")
                modeOption(.translation, "Translation only", symbol: "textformat", identifier: "translation")
                modeOption(.arabic, "Arabic only", symbol: nil, identifier: "arabic")
            }
        } else {
            HStack(spacing: Theme.Spacing.sm) {
                modeOption(.both, "Arabic and translation", symbol: "character.bubble", identifier: "both")
                modeOption(.translation, "Translation only", symbol: "textformat", identifier: "translation")
                modeOption(.arabic, "Arabic only", symbol: nil, identifier: "arabic")
            }
        }
    }

    private func modeOption(_ option: ReadingTextMode, _ title: LocalizedStringKey, symbol: String?, identifier: String)
        -> some View
    {
        let selected = actualMode == option
        let disabled = option != .arabic && !hasTranslation
        return Button {
            guard !disabled, actualMode != option else { return }
            AppHaptics.selection()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.26)) {
                mode = option
            }
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if !typeSize.isAccessibilitySize {
                    Spacer(minLength: Theme.Spacing.xl)
                }
                Text(title)
                    .appFont(.footnote, weight: .medium)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? nil : 40, alignment: .leading)
            }
            .padding(Theme.Spacing.sm + Theme.Spacing.xs)
            .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? 58 : 108, alignment: .bottomLeading)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(palette.textPrimary)
            .background {
                if !typeSize.isAccessibilitySize && !reduceTransparency {
                    GeometryReader { geometry in
                        modeEngraving(symbol: symbol, selected: selected)
                            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topTrailing)
                            .clipShape(Theme.Shape.panel)
                    }
                }
            }
            .modifier(OnboardingInteractiveGlass(shape: Theme.Shape.panel, selected: selected))
            .contentShape(Theme.Shape.panel)
        }
        .buttonStyle(PreviewReadingPressStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.48 : 1)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("onboarding.readingText.\(identifier)")
    }

    private func modeEngraving(symbol: String?, selected: Bool) -> some View {
        Group {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 74, weight: .regular))
                    .symbolRenderingMode(.hierarchical)
            } else {
                Text(verbatim: "ع")
                    .font(Theme.arabic(108, .amiri))
            }
        }
        .foregroundStyle(
            LinearGradient(
                colors: [
                    palette.textPrimary.opacity(0.62),
                    palette.textPrimary.opacity(0.22),
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .opacity(selected ? 0.72 : 0.42)
        .shadow(color: palette.textPrimary.opacity(0.12), radius: 0.3, x: 0, y: -1)
        .shadow(color: palette.background.opacity(0.40), radius: 1.5, x: 1, y: 1)
        .offset(x: symbol == nil ? 16 : 22, y: symbol == nil ? -72 : -14)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func languagePopover(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                Text("Reading language")
                    .appFont(.headline, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.sm)
                Button {
                    AppHaptics.impact(.soft)
                    showingLanguages = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .readerControlSurface(in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(PreviewReadingPressStyle())
                .accessibilityLabel(Text("Close"))
            }
            .padding(.horizontal, Theme.Spacing.lg)
            LanguagePickerView(
                selection: $language, available: PreviewFirstReadingSample.available,
                title: nil, identifierPrefix: "onboarding.readingLanguage")
        }
        .padding(.vertical, Theme.Spacing.sm)
        .frame(width: width, height: 420)
        .foregroundStyle(palette.textPrimary)
        .presentationCompactAdaptation(.popover)
    }

    private func publisherLink(_ record: PreviewFirstReadingSample.PublisherRecord) -> some View {
        Link(destination: record.edition.url) {
            Text(verbatim: "Fawaz Hadith API · \(record.edition.code)-bukhari 69")
        }
        .appFont(.body, weight: .medium)
        .frame(minHeight: 44, alignment: .leading)
    }

    private var sourceSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    Text(verbatim: PreviewFirstReadingSample.reference)
                        .appFont(.title2, weight: .bold)
                    if presentedPublisher.arabic == nil {
                        Text(verbatim: PreviewFirstReadingSample.narrator)
                            .appFont(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                    }
                    HadithReadingText(
                        arabicText: presentedPublisher.arabic?.text ?? PreviewFirstReadingSample.original,
                        translation: nil, translationLanguage: "ar", textColor: palette.textPrimary)

                    Divider()
                    Text("Original source").appFont(.headline)
                    if let original = presentedPublisher.arabic {
                        publisherLink(original)
                    } else {
                        Link(destination: PreviewFirstReadingSample.referenceURL) {
                            Text(verbatim: PreviewFirstReadingSample.reference)
                        }
                        .frame(minHeight: 44, alignment: .leading)
                        Link(destination: PreviewFirstReadingSample.fawazReferenceURL) {
                            Text(verbatim: "Fawaz Hadith API · Bukhari 69")
                        }
                        .appFont(.footnote)
                        .foregroundStyle(palette.textSecondary)
                        Link(destination: PreviewFirstReadingSample.originalSourceURL) {
                            Text(verbatim: "open-hadith-data by samt-qa (v0.1.0)")
                        }
                        .appFont(.footnote)
                        .foregroundStyle(palette.textSecondary)
                        Link("CC BY 4.0 (data structure)", destination: PreviewFirstReadingSample.structureLicenseURL)
                            .appFont(.footnote)
                            .frame(minHeight: 44, alignment: .leading)
                    }

                    if presentingTranslation {
                        Divider()
                        Text("Translation source").appFont(.headline)
                        if let translation = presentedPublisher.translation {
                            publisherLink(translation)
                            if let translator = translation.edition.translator {
                                Text(verbatim: translator).appFont(.footnote)
                            } else {
                                Text("Unknown translator").appFont(.footnote)
                            }
                            if let source = translation.edition.publisherSourceURL {
                                Link(destination: source) { Text(verbatim: source.host ?? source.absoluteString) }
                                    .appFont(.footnote)
                            }
                        } else {
                            Text("Hadithly AI translation").appFont(.body, weight: .medium)
                            Text("Prepared AI translation. It may contain errors.")
                                .appFont(.footnote)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }
                .padding(Theme.Spacing.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(Text("Sources"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingSources = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }
}

private struct ReadingTextReveal: ViewModifier {
    let visible: Bool
    let geometric: Bool
    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .blur(radius: visible || !geometric ? 0 : 6)
            .offset(y: visible || !geometric ? 0 : 6)
            .accessibilityHidden(!visible)
    }
}

private struct PreviewReadingPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26.0, *) {
            configuration.label
        } else {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.976 : 1)
                .opacity(configuration.isPressed ? 0.86 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: configuration.isPressed)
        }
    }
}
#endif
