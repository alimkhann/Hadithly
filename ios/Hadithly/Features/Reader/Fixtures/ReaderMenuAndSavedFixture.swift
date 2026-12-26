#if DEBUG
import SwiftUI

struct ReaderMenuAndSavedFixture: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @State private var openedReference: String?
    private let screen: String
    private let searchStub: String
    private let menuBookmarked: Bool
    private let library: UserLibraryModel

    init(screen: String? = nil) {
        let environment = ProcessInfo.processInfo.environment
        self.screen = screen ?? environment["R6_SCREEN"] ?? "menu"
        searchStub = environment["R6_SEARCH_STUB"] ?? "empty"
        menuBookmarked = environment["R6_MENU_BOOKMARKED"] == "true"
        let store = GuestDataStore(inMemory: true)
        let twoMonthsAgo = Calendar.current.date(byAdding: .month, value: -2, to: .now) ?? .now
        store.addBookmark(
            draft: GuestBookmarkDraft(
                hadithId: "saved-57",
                createdAt: twoMonthsAgo,
                collectionName: "Sahih al-Bukhari",
                referenceDisplay: "Sahih al-Bukhari · Hadith 57",
                volumeId: "2",
                hadithNumber: "57"
            ))
        store.saveNote(
            hadithId: "saved-59",
            content: "Fixture note",
            collectionName: "Sahih al-Bukhari",
            referenceDisplay: "Sahih al-Bukhari · Hadith 59",
            volumeId: "2",
            hadithNumber: "59"
        )
        let library = UserLibraryModel(guestData: store)
        library.refresh()
        self.library = library
    }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            VStack {
                switch screen {
                case "search":
                    ReaderSearchSheet(
                        collectionSlug: "bukhari",
                        collectionName: "Sahih al-Bukhari",
                        search: searchStubResults,
                        onOpen: { openedReference = $0.referenceDisplay }
                    )
                case "saved":
                    ReaderSavedShortcutSheet(
                        onOpen: { openedReference = $0.referenceDisplay },
                        onEdit: { openedReference = "EDIT_SAVED" }
                    )
                case "placement":
                    placementScreen
                default:
                    menuScreen
                }
                if let openedReference {
                    Text(openedReference)
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("r6.opened")
                }
            }
        }
        .environment(\.readerPalette, palette)
        .environment(library)
        .environment(\.locale, fixtureLocale)
        .environment(\.layoutDirection, LocaleFallback.isRTL(fixtureLocale.identifier) ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("r6.screen")
    }

    private var menuScreen: some View {
        VStack(spacing: 8) {
            ReaderMenuStack(
                bookmarked: menuBookmarked,
                positionedReference: "Sahih al-Bukhari · Hadith 57",
                palette: palette, readingLanguage: SupportedLanguages.language(for: "ru").name,
                onContents: { openedReference = "CONTENTS" },
                onSaved: { openedReference = "SAVED" },
                onSettings: { openedReference = "SETTINGS" },
                onBookmark: { openedReference = "BOOKMARK" },
                onSearch: { openedReference = "SEARCH" }
            )
            .padding(.horizontal, 20)
            ReaderBottomCircles(
                menuOpen: true,
                palette: palette,
                onClose: { openedReference = "CLOSE" },
                onMenu: { openedReference = "MENU" }
            )
            .padding(.horizontal, 24)
        }
    }

    private var placementScreen: some View {
        ReaderBookmarkPlacementDialog(
            pageFirst: nil,
            positioned: ReaderSavedFixtureHadith.hadith57,
            onChoose: { openedReference = $0.referenceDisplay },
            onCancel: { openedReference = "CANCEL" }
        )
    }

    private var fixtureLocale: Locale {
        ProcessInfo.processInfo.environment["R6_LOCALE"].map { Locale(identifier: $0) } ?? locale
    }

    private func searchStubResults(_ text: String) async -> [EnglishSearchResult] {
        guard searchStub == "results" else { return [] }
        return [
            EnglishSearchResult(
                hadithId: "row-57",
                canonicalId: "sunnah_now:bukhari:57",
                collectionSlug: "bukhari",
                providerHadithId: "57",
                referenceDisplay: "Sahih al-Bukhari · Hadith 57",
                snippet: "Prepared English search example: \(text)."
            ),
            EnglishSearchResult(
                hadithId: "row-58",
                canonicalId: "sunnah_now:bukhari:58",
                collectionSlug: "bukhari",
                providerHadithId: "58",
                referenceDisplay: "Sahih al-Bukhari · Hadith 58",
                snippet: "Another prepared English search example: \(text)."
            ),
        ]
    }
}

enum ReaderSavedFixtureHadith {
    static var hadith57: ReaderHadith {
        ReaderHadith(
            _id: "fixture-57",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:57",
            providerHadithId: "57",
            collectionSlug: "bukhari",
            volumeId: "2",
            chapterId: nil,
            arabicText: "نَصّ الحديث الأول",
            englishText: "Deeds are judged by intentions.",
            narrator: "Narrated by Umar ibn al-Khattab",
            narratorAr: "عن عمر بن الخطاب رضي الله عنه",
            referenceDisplay: "Sahih al-Bukhari · Hadith 57",
            collectionName: "Sahih al-Bukhari",
            chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "collection_scope",
                normalizedGrade: "sahih",
                claimScope: "collection",
                sourceLabel: "Documented Sahih collection",
                sourceName: "Sunnah.now",
                sourceUrl: "https://sunnah.now",
                verificationMethod: "manual_collection_mapping"
            )
        )
    }
}
#endif
