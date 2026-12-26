#if DEBUG
import SwiftUI

struct NativePolishFixtureView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var configured = false
    @State private var onboardingDone = false
    private let values = ProcessInfo.processInfo.environment
    private var screen: String { values["POLISH_SCREEN"] ?? "today-loading" }
    private var theme: ReaderTheme { ReaderTheme(rawValue: values["POLISH_THEME"] ?? "light") ?? .light }
    private var palette: ReaderPalette { ReaderPalette.resolved(theme, systemDark: true) }

    var body: some View {
        ReaderEntryPreview { readerEntry in
            if configured {
                NavigationStack {
                    switch screen {
                    case "today-loading": TodayView(readerEntry: readerEntry, previewState: "loading")
                    case "today-ready": TodayView(readerEntry: readerEntry, previewState: "ready")
                    case "privacy-sharing": HomePrivacySharingFixture(readerEntry: readerEntry)
                    case "today-reading-loading": TodayView(readerEntry: readerEntry, previewState: "reading-loading")
                    case "today-reading-ready": TodayView(readerEntry: readerEntry, previewState: "reading-ready")
                    case "today-empty": TodayView(readerEntry: readerEntry, previewState: "empty")
                    case "today-failure": TodayView(readerEntry: readerEntry, previewState: "failure")
                    case "library-loading": LibraryView(readerEntry: readerEntry, previewLoading: true)
                    case "library-ready": LibraryView(readerEntry: readerEntry, previewLoading: false)
                    case "library-progress":
                        LibraryView(readerEntry: readerEntry, previewLoading: false, progressExamples: true)
                    case "help-audit": HelpSupportView()
                    case "auth-audit": AuthCopyAuditFixture()
                    case "auth-failure-audit": AuthFailureCopyAuditFixture()
                    case "auth-provider-audit": AuthProviderBadgeAuditFixture()
                    case "reading-activity-audit": ReadingActivityAuditFixture()
                    case "authenticity-copy-audit": AuthenticityCopyAuditFixture()
                    case "final-wrapper-audit": FinalWrapperCopyAuditFixture()
                    case "chrome-copy-audit": ReaderChromeAccessibilityFixture()
                    case "edge-copy-audit": EdgeCopyAuditFixture()
                    case "runtime-notice-audit": RuntimeNoticeCopyAuditFixture()
                    case "offline-notice-audit": OfflineNoticeCopyAuditFixture()
                    case "profile-notice-audit": ProfileNoticeCopyAuditFixture()
                    case "saved-audit": SavedCopyAuditFixture()
                    case "saved-filters-audit": SavedFiltersCopyAuditFixture()
                    case "reader-translation-settings": ReaderPreferenceDetail(panel: .translation, prefix: "settings")
                    case "app-appearance": AppearanceView()
                    case "app-language": AppLanguageView()
                    case "privacy": PrivacyDataView(showSignIn: .constant(false))
                    case "deletion-audit": AccountDeletionCopyAuditFixture()
                    case "evidence-copy-audit": EvidenceItemCopyAuditFixture()
                    case "evidence-intake-audit": EvidenceIntakeCopyAuditFixture()
                    case "saved-undo":
                        VStack {
                            SavedUndoBanner(notice: SavedUndoNotice(message: "Bookmark removed", undo: {}, deadline: .distantFuture))
                            SavedUndoBanner(notice: SavedUndoNotice(message: "Folder \("My folder") deleted", undo: {}, deadline: .distantFuture))
                        }
                    case "saved-loading": SavedView(readerEntry: readerEntry, previewState: .loading)
                    case "saved-failure": SavedView(readerEntry: readerEntry, previewState: .failed)
                    case "saved-ready": SavedView(readerEntry: readerEntry, previewState: .ready)
                    case "settings": SettingsView(showSignIn: .constant(false))
                    case "onboarding":
                        if onboardingDone { Text("Reading is ready").accessibilityIdentifier("polish.onboardingDone") }
                        else { OnboardingFlowView { onboardingDone = true } }
                    case "reader", "reader-loading": ReaderPageRenderingFixture()
                    default: OnboardingTranslationView(locale: "en")
                    }
                }
            } else { Color.clear }
        }
        .background(palette.background.ignoresSafeArea())
        .environment(\.readerPalette, palette)
        .environment(\.readerTheme, theme)
        .environment(\.locale, Locale(identifier: values["POLISH_LOCALE"] ?? "en"))
        .environment(\.layoutDirection, LocaleFallback.isRTL(values["POLISH_LOCALE"] ?? "en") ? .rightToLeft : .leftToRight)
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: theme))
        .task {
            if values["POLISH_RESET_HINT"] == "1" { environment.readerExperience.resetHintForUITest() }
            environment.preferences.setTheme(theme)
            environment.preferences.setSeparateReaderTheme(false)
            if let raw = values["POLISH_READER_THEME"], let readerTheme = ReaderTheme(rawValue: raw) {
                environment.preferences.setReaderTheme(readerTheme)
                environment.preferences.setSeparateReaderTheme(true)
            }
            environment.preferences.setUILocale(values["POLISH_LOCALE"] ?? "en")
            environment.preferences.setTranslationLocale(values["POLISH_TRANSLATION_LOCALE"] ?? "en")
            if let mode = values["POLISH_TEXT_MODE"] {
                environment.preferences.setVisibility(arabic: mode != "translation", translation: mode != "arabic")
            }
            if screen == "reader-translation-settings" { environment.preferences.setTranslationFontSize(16) }
            environment.preferences.setReadingDirection(ReadingDirection(rawValue: values["POLISH_DIRECTION"] ?? "auto") ?? .auto)
            UserDefaults.standard.set(0, forKey: "onboarding.la2.step")
            UserDefaults.standard.set(0, forKey: "onboarding.la2.visited")
            configured = true
        }
    }

    static var dailyExample: DailyHadith {
        DailyHadith(_id: "visual-preview", provider: "fixture", canonicalId: "fixture:preview:1", providerHadithId: "1",
            collectionSlug: "fixture", collectionName: "Prepared interface preview", volumeId: nil,
            arabicText: PreparedTranslationExample.arabic, englishText: nil,
            translation: DailyTranslation(text: Array(repeating: PreparedTranslationExample.translations["en"]!, count: 12).joined(separator: " "), language: "en", source: "fixture", sourceLabel: "Prepared example", isAI: false),
            referenceDisplay: "Prepared interface preview", authenticity: ReaderAuthenticity(kind: "unknown", normalizedGrade: nil, claimScope: "unknown", sourceLabel: "Prepared example", sourceName: "Interface preview", sourceUrl: "", verificationMethod: "unverified"))
    }
}

private struct AuthCopyAuditFixture: View {
    @State private var mode = "methods"
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(["methods", "password", "signup", "email", "code", "forgot", "reset"], id: \.self) { value in
                    Button(value) { mode = value }.font(.caption2).accessibilityIdentifier("fixture.auth." + value)
                }
            }.buttonStyle(.plain).padding(.vertical, 6)
            SignInView.preview(mode).id(mode)
        }
    }
}

private struct SavedFiltersCopyAuditFixture: View {
    @Environment(\.dynamicTypeSize) private var size
    @State private var filter: SavedContentFilter = .all
    @State private var folder = false
    var body: some View {
        VStack {
            if !size.isAccessibilitySize {
                Button("Folder fixture") { folder.toggle() }.accessibilityIdentifier("savedAudit.folder")
            }
            SavedEmptyState(filter: filter, isFolder: folder)
            if !size.isAccessibilitySize {
                Text("You can undo this action for five seconds from the message at the bottom.")
                    .accessibilityIdentifier("savedAudit.removalMessage")
            }
            SavedFilterBar(selection: $filter)
        }.padding(16)
    }
}

private struct SavedCopyAuditFixture: View {
    private let ref = HadithRef(hadithId: "audit-saved", collectionSlug: "fixture", collectionName: "Source collection", volumeId: "1", hadithNumber: "1", arabicText: PreparedTranslationExample.arabic, englishText: PreparedTranslationExample.translations["en"], referenceDisplay: "Source reference")
    var body: some View {
        SharedSavedItemRow(
            item: SavedItemEntry(
                hadithId: ref.hadithId, createdAt: .now, updatedAt: .now, bookmarkCreatedAt: .now,
                favoriteCreatedAt: .now, noteContent: "Private note", folderId: nil, hadith: ref), folders: [],
            folderName: nil, showsFolder: false,
            onOpen: { _ in }, onRemove: { _ in }, onMove: { _ in }
        ).padding()
    }
}

#endif
