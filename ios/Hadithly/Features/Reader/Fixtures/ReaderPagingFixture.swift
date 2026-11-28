#if DEBUG
import SwiftUI

struct ReaderPagingFixture: View {
    @State private var pageIndex: Int
    private let preferences: ReaderPreferences
    private let longContent: Bool
    private let pageCount = 3
    private let palette: ReaderPalette
    private let showChrome: Bool

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        var preferences = ReaderPreferences()
        preferences.translationLocale = environment["R3_TRANSLATION_LOCALE"] ?? "en"
        preferences.arabicVisible = environment["R3_ARABIC_VISIBLE"] != "false"
        preferences.translationVisible = environment["R3_TRANSLATION_VISIBLE"] != "false"
        preferences.readingDirection =
            ReadingDirection(
                rawValue: environment["R3_READING_DIRECTION"] ?? "auto"
            ) ?? .auto
        let fixtureTheme = ReaderTheme(rawValue: environment["R4_THEME"] ?? "") ?? .dark
        preferences.appTheme = fixtureTheme
        preferences.readerTheme = fixtureTheme
        preferences.arabicFont = ArabicFont(decoding: environment["R4_FONT"])
        if let size = Double(environment["R4_SIZE"] ?? "") {
            preferences.arabicFontSize = size
        }
        self.preferences = preferences
        longContent = environment["R3_LONG_CONTENT"] == "true"
        showChrome = environment["R4_CHROME"] == "true"
        palette = ReaderPalette.resolved(
            preferences.theme,
            systemDark: environment["R4_SYSTEM_DARK"] != "light"
        )
        _pageIndex = State(initialValue: Int(environment["R3_INITIAL_PAGE"] ?? "1") ?? 1)
    }

    private var policy: ReaderPagingPolicy {
        ReaderPagingPolicy(preferences: preferences)
    }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 24) {
                    if showChrome {
                        Text("Page \(pageIndex + 1) of \(pageCount)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(palette.surface.opacity(0.96))
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(palette.divider, lineWidth: 1))
                            .accessibilityIdentifier("r4.progressPill")
                    } else if let fraction = compactProgress {
                        ReaderFocusedProgressBar(fraction: fraction, palette: palette)
                            .accessibilityIdentifier("r4.compactProgress")
                    }

                    Text("Page \(pageIndex + 1)")
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                        .accessibilityIdentifier("r3.page")

                    ReaderChapterHeader(
                        title: "Kitab al-Iman",
                        arabicTitle: nil,
                        arabicVisible: preferences.arabicVisible,
                        palette: palette
                    )
                    .accessibilityIdentifier("r4.chapterHeader")

                    if preferences.arabicVisible {
                        Text("إنما الأعمال بالنيات")
                            .font(Theme.arabic(preferences.arabicFontSize, preferences.arabicFont))
                            .lineSpacing(preferences.arabicFontSize * 0.75)
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .environment(\.layoutDirection, .rightToLeft)
                            .accessibilityIdentifier("r3.arabic")
                    }

                    if preferences.translationVisible {
                        Text(
                            LocaleFallback.isRTL(preferences.translationLocale)
                                ? "اعمال کا دار و مدار نیتوں پر ہے"
                                : "Actions are judged by intentions."
                        )
                        .font(.body)
                        .foregroundStyle(palette.textPrimary)
                        .environment(
                            \.layoutDirection,
                            LocaleFallback.isRTL(preferences.translationLocale) ? .rightToLeft : .leftToRight
                        )
                        .accessibilityIdentifier("r3.translation")
                    }

                    if longContent {
                        ForEach(0..<80, id: \.self) { line in
                            Text("Long page line \(line)")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(palette.textPrimary)
                                .accessibilityIdentifier("r3.long.\(line)")
                        }
                    }

                    Text("End of page")
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("r3.end")

                    ReaderVolumePills(
                        policy: policy,
                        state: ReaderPagePills.state(
                            pageIndex: pageIndex,
                            hasPreviousPage: pageIndex > 0,
                            hasNextPage: pageIndex < pageCount - 1,
                            atLoadedPage: true,
                            volumes: [],
                            selectedVolumeId: nil
                        ),
                        palette: palette,
                        onFollow: { turnPage($0.turn) }
                    )
                }
                .padding(22)
            }
            .id(pageIndex)
            .accessibilityIdentifier("r3.scroll")
        }
        .environment(\.readerPalette, palette)
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: preferences.theme))
        .overlay {
            WindowSwipeRecognizer(
                pageDirection: policy.pageDirection,
                isEnabled: { true },
                onTurn: turnPage
            )
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .accessibilityAction(named: "Previous page") { turnPage(.previous) }
        .accessibilityAction(named: "Next page") { turnPage(.next) }
        .accessibilityIdentifier("r3.surface")
    }

    private var compactProgress: Double? {
        Double(pageIndex + 1) / Double(pageCount)
    }

    private func turnPage(_ turn: ReaderPageTurn) {
        guard
            let destination = policy.destination(
                from: pageIndex,
                pageCount: pageCount,
                turn: turn
            )
        else { return }
        pageIndex = destination
    }
}
#endif
