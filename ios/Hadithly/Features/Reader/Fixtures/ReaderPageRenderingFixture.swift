#if DEBUG
import ClerkConvex
import ConvexMobile
import SwiftUI

struct ReaderPageRenderingFixture: View {
    @State private var model: ReaderModel
    @State private var selectedVolumeId: String
    @State private var pageIndex: Int
    @State private var loadingVolumeId: String?
    @State private var visitedVolumes: Set<String>
    @State private var productionFixtureReady = false
    @State private var showQuotaPaywallFixture = false

    private let preferences: ReaderPreferences
    private let palette: ReaderPalette
    private let policy: ReaderPagingPolicy
    private let fullyCached: Bool
    private let volumeDelay: Double

    private var inkFixture: String? { ProcessInfo.processInfo.environment["INK_FIXTURE"] }

    private var volumes: [OutlineVolume] {
        [
            OutlineVolume(volumeId: "1", title: "Volume 1", hadithCount: 1),
            OutlineVolume(
                volumeId: "2",
                title: "Volume 2",
                hadithCount: 3,
                chapters: [
                    OutlineChapter(
                        chapterId: "42",
                        title: "Belief",
                        arabicTitle: "كتاب الإيمان",
                        hadithCount: 2,
                        firstProviderHadithId: "58"
                    )
                ]
            ),
            OutlineVolume(volumeId: "3", title: "Volume 3", hadithCount: 1),
        ]
    }

    private var selectedVolume: OutlineVolume {
        volumes.first { $0.volumeId == selectedVolumeId } ?? volumes[1]
    }

    private var volumeHadiths: [String: [[ReaderHadith]]] {
        if let inkFixture {
            let primary = inkFixture == "long" ? Self.inkHadith(long: true) : Self.inkHadith(long: false)
            if ProcessInfo.processInfo.environment["SPEECH_FIXTURE"] == "group" {
                return ["2": [[hadith58, primary]]]
            }
            return [
                "2": inkFixture == "feedback"
                    ? [[primary], [Self.inkHadith(long: true)]] : [[primary, hadith58, hadith59]]
            ]
        }
        return [
            "1": [[hadith55]],
            "2": [[hadith57, hadith58], [hadith59]],
            "3": [[hadith61]],
        ]
    }

    private var pageCount: Int {
        volumeHadiths[selectedVolumeId]?.count ?? 1
    }

    private var currentHadiths: [ReaderHadith] {
        guard let pages = volumeHadiths[selectedVolumeId],
            pages.indices.contains(pageIndex)
        else { return [] }
        return pages[pageIndex]
    }

    private var pillState: ReaderPagePills.State {
        ReaderPagePills.state(
            pageIndex: pageIndex,
            hasPreviousPage: pageIndex > 0,
            hasNextPage: pageIndex < pageCount - 1,
            atLoadedPage: loadingVolumeId == nil,
            volumes: volumes,
            selectedVolumeId: selectedVolumeId
        )
    }

    init() {
        let environment = ProcessInfo.processInfo.environment
        var preferences = ReaderPreferences()
        let theme = ReaderTheme(rawValue: environment["POLISH_THEME"] ?? environment["FINISH_THEME"] ?? "dark") ?? .dark
        preferences.appTheme = theme
        preferences.readerTheme = theme
        self.palette = ReaderPalette.resolved(theme, systemDark: true)
        preferences.arabicVisible = environment["R6A_ARABIC_VISIBLE"] != "false"
        preferences.translationVisible = environment["R6A_TRANSLATION_VISIBLE"] != "false"
        preferences.uiLocale = environment["Q1_UI_LOCALE"] ?? environment["FINISH_LOCALE"] ?? "en"
        self.preferences = preferences
        fullyCached = environment["R6A_FULL_CACHE"] != "false"
        volumeDelay = Double(environment["R6A_VOLUME_DELAY"] ?? "") ?? 0.6
        policy = ReaderPagingPolicy(
            pageDirection: environment["R6A_PAGE_DIRECTION"] == "rtl" ? .rtl : .ltr
        )
        let startVolume = environment["R6A_START_VOLUME"] ?? "2"
        _selectedVolumeId = State(initialValue: ["1", "2", "3"].contains(startVolume) ? startVolume : "2")
        _pageIndex = State(initialValue: max(0, Int(environment["R6A_INITIAL_PAGE"] ?? "0") ?? 0))
        _loadingVolumeId = State(
            initialValue: environment["R6A_LOADING_FIXTURE"] == "true" ? startVolume : nil
        )
        _visitedVolumes = State(initialValue: [startVolume])
        let provider = ClerkConvexAuthProvider()
        let convex = ConvexClientWithAuth(
            deploymentUrl: "https://example.invalid",
            authProvider: provider
        )
        let fixtureLibrary: UserLibraryModel?
        if environment["READER_UNDO_PROBE"] == "1" {
            let fixtureStore = GuestDataStore(inMemory: true)
            fixtureStore.addBookmark(
                draft: .init(
                    hadithId: "fixture-57", createdAt: .now, collectionName: "Sahih al-Bukhari",
                    referenceDisplay: "Bukhari – 57", volumeId: "2", hadithNumber: "57"))
            let library = UserLibraryModel(guestData: fixtureStore)
            library.refresh()
            fixtureLibrary = library
        } else {
            fixtureLibrary = nil
        }
        let seeded = ReaderModel(
            convex: convex,
            collectionSlug: "bukhari",
            collectionName: "Sahih al-Bukhari",
            language: environment["Q1_LANGUAGE"] ?? "en",
            isSignedIn: { false }, library: fixtureLibrary
        )
        if fixtureLibrary == nil {
            seeded.seedSavedStateForUITest(
                bookmarkedIds: ["fixture-57"],
                favoritedIds: ["fixture-59"]
            )
            seeded.seedNotesForUITest(notedIds: ["fixture-59"])
        }
        switch environment["Q1_STATE"] {
        case "loading", "feedback":
            seeded.seedQ1TranslationForUITest(id: "sunnah_now:bukhari:57", state: .loading, allowance: nil)
        case "quota-unknown":
            seeded.seedQ1TranslationForUITest(
                id: "sunnah_now:bukhari:57", state: .failed(.quotaExceeded), allowance: nil)
        case "quota":
            seeded.seedQ1TranslationForUITest(
                id: "sunnah_now:bukhari:57", state: .failed(.quotaExceeded),
                allowance: TranslationAllowance(
                    limit: 5, remaining: 0, retryAt: Date().timeIntervalSince1970 * 1000 + 60_000))
        case "rate":
            seeded.seedQ1TranslationForUITest(
                id: "sunnah_now:bukhari:57", state: .failed(.failed("AI_RATE_LIMITED")), allowance: nil)
        case "cooldown":
            let retryAt = Int(Date().timeIntervalSince1970 * 1000 + 60_000)
            seeded.seedQ1TranslationForUITest(
                id: "sunnah_now:bukhari:57", state: .failed(.failed("AI_GENERATION_BUSY retryAt: \(retryAt)")),
                allowance: TranslationAllowance(limit: 5, remaining: 3, retryAt: nil))
        case "paid-quota":
            seeded.seedQ1TranslationForUITest(
                id: "sunnah_now:bukhari:57", state: .failed(.quotaExceeded),
                allowance: TranslationAllowance(
                    limit: 100, remaining: 0, retryAt: Date().timeIntervalSince1970 * 1000 + 60_000))
        case "quota-ready":
            seeded.seedQ1TranslationForUITest(
                id: "sunnah_now:bukhari:57", state: .failed(.quotaExceeded),
                allowance: TranslationAllowance(
                    limit: 5, remaining: 0, retryAt: Date().timeIntervalSince1970 * 1000 - 60_000))
        case "sources":
            seeded.seedQ1TranslationForUITest(
                id: "sunnah_now:bukhari:57",
                state: .loaded(
                    ReaderTranslation(
                        translationId: "fixture-sources", translation: "Prepared sourced translation", confidence: nil,
                        riskFlags: [], glossaryNotes: [],
                        source: "gemini_ai", sourceLabel: "AI translation", aiModel: "Prepared model",
                        groundingUsed: true,
                        citations: [
                            ReaderCitation(
                                url: "https://example.org/reference", title: "Prepared reference", domain: "example.org"
                            )
                        ], sourceReferenceUrl: nil, cached: true)), allowance: nil)
        case "cached":
            seeded.seedQ1TranslationForUITest(
                id: "sunnah_now:bukhari:57",
                state: .loaded(
                    ReaderTranslation(
                        translationId: "fixture-cache", translation: "Cached exact-locale text", confidence: nil,
                        riskFlags: [], glossaryNotes: [],
                        source: "official", sourceLabel: "Official", aiModel: nil, groundingUsed: false, citations: [],
                        sourceReferenceUrl: nil, cached: true)),
                allowance: TranslationAllowance(limit: 5, remaining: 3, retryAt: nil))
        default: break
        }

        if let mode = environment["INK_FIXTURE"] {
            var attempts: [String: Int] = [:]
            seeded.translationFixture = { hadith in
                let attempt = attempts[hadith.internalId, default: 0] + 1
                attempts[hadith.internalId] = attempt
                try await Task.sleep(for: .milliseconds(1_100))
                if mode == "feedback", hadith.providerHadithId == "3" {
                    switch attempt {
                    case 1: return (.failed(.failed("Fixture failure")), nil)
                    case 2:
                        let retryAt = Int(Date().timeIntervalSince1970 * 1000 + 14_000)
                        return (.failed(.failed("AI_RATE_LIMITED retryAt: \(retryAt)")), nil)
                    default:
                        return (
                            .failed(.quotaExceeded),
                            .init(limit: 5, remaining: 0, retryAt: Date().timeIntervalSince1970 * 1000 + 86_400_000)
                        )
                    }
                }
                let text = hadith.providerHadithId == "3" ? Self.revelation : Self.intentions
                return (
                    .loaded(
                        .init(
                            translationId: "ink-" + hadith.providerHadithId,
                            translation: text, confidence: nil, riskFlags: [], glossaryNotes: [], source: "gemini_ai",
                            sourceLabel: "Fixture", aiModel: nil, groundingUsed: false, citations: [],
                            sourceReferenceUrl: nil, cached: false)), nil
                )
            }
        }

        seeded.seedForUITest(
            volumes: [
                OutlineVolume(
                    volumeId: "2",
                    title: "Volume 2",
                    hadithCount: 3,
                    chapters: [
                        OutlineChapter(
                            chapterId: "42",
                            title: "Belief",
                            arabicTitle: "كتاب الإيمان",
                            hadithCount: 2,
                            firstProviderHadithId: "58"
                        )
                    ]
                )
            ],
            selectedVolumeId: "2"
        )
        if NativeFinishingFixtureView.readerScreen != nil {
            let sample = Self.inkHadith(long: false)
            let item = ReaderHadith(
                _id: sample.id, provider: sample.provider, canonicalId: sample.canonicalId,
                providerHadithId: sample.providerHadithId, collectionSlug: sample.collectionSlug,
                volumeId: "1", chapterId: nil, arabicText: sample.arabicText,
                englishText: Self.intentions, narrator: sample.narrator, referenceDisplay: sample.referenceDisplay,
                collectionName: sample.collectionName, chapterName: nil, authenticity: sample.authenticity
            )
            let outline =
                NativeFinishingFixtureView.readerScreen == "reader-contents"
                ? ReaderContentsSheetFixture.volumes
                : [OutlineVolume(volumeId: "1", title: "Revelation", hadithCount: 1)]
            seeded.seedForUITest(volumes: outline, selectedVolumeId: "1")
            seeded.seedPagesForUITest([
                ReaderPageResult(
                    items: [item], page: 1, pageSize: 1, totalPages: 1, hasMore: false,
                    contentVersion: nil, paginationVersion: nil, pageKey: nil)
            ])
        }
        _model = State(initialValue: seeded)
    }

    private static func inkHadith(long: Bool) -> ReaderHadith {
        let number = long ? "3" : "1"
        return ReaderHadith(
            _id: "ink-" + number, provider: "sunnah_now", canonicalId: "sunnah_now:bukhari:" + number,
            providerHadithId: number, collectionSlug: "bukhari", volumeId: "2", chapterId: nil,
            arabicText: long
                ? "أَوَّلُ مَا بُدِئَ بِهِ رَسُولُ اللَّهِ ﷺ مِنَ الْوَحْيِ الرُّؤْيَا الصَّالِحَةُ فِي النَّوْمِ، فَكَانَ لاَ يَرَى رُؤْيَا إِلاَّ جَاءَتْ مِثْلَ فَلَقِ الصُّبْحِ."
                : "سَمِعْتُ رَسُولَ اللَّهِ ﷺ يَقُولُ: إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ، وَإِنَّمَا لِكُلِّ امْرِئٍ مَا نَوَى، فَمَنْ كَانَتْ هِجْرَتُهُ إِلَى دُنْيَا يُصِيبُهَا، أَوْ إِلَى امْرَأَةٍ يَنْكِحُهَا، فَهِجْرَتُهُ إِلَى مَا هَاجَرَ إِلَيْهِ.",
            englishText: ProcessInfo.processInfo.environment["SPEECH_FIXTURE"] == "group"
                ? "The beginning of revelation was in the form of true dreams." : nil,
            narrator: long ? "Narrated by Aisha" : "Narrated by Umar ibn al-Khattab",
            referenceDisplay: "Sahih al-Bukhari · Hadith " + number, collectionName: "Sahih al-Bukhari",
            chapterName: nil,
            authenticity: .init(
                kind: "collection_scope", normalizedGrade: "sahih", claimScope: "collection",
                sourceLabel: "Reader fixture", sourceName: "Sahih al-Bukhari", sourceUrl: "",
                verificationMethod: "fixture"))
    }

    private static let intentions = """
        I heard the Messenger of God say that actions are judged by intentions, and every person will have what they intended. If someone set out to gain something of this world, or to marry a woman, then their journey was for the purpose for which they set out.
        """

    private static let revelation = """
        Aisha related that revelation first came to the Messenger of God as true dreams. Each dream came to pass as clearly as daybreak. He grew fond of solitude and would spend several nights at a time in worship in the cave of Hira. He took provisions with him and returned to Khadija for more.

        The truth came to him while he was in the cave. The angel told him to read. He answered that he could not read. The angel held him tightly until he could bear no more, then released him and told him to read again. This happened three times. The angel then told him to read in the name of his Lord who created, who created the human being from a clinging form, and whose generosity is beyond measure.

        He returned to Khadija trembling and asked her to cover him. They covered him until his fear subsided. He told her what had happened and said he feared for himself. She reassured him that God would never disgrace him. He kept ties with his relatives, helped those who were burdened, cared for guests, and stood with people in hardship.

        Khadija took him to her cousin Waraqa ibn Nawfal, who had become a Christian and had grown old and blind. Waraqa listened to what had happened and said that this was the same messenger God had sent to Moses. He wished he were young and could be alive when the Messenger's people drove him out. The Messenger asked whether they really would drive him out. Waraqa said that anyone who had brought a message like his had faced hostility. If he lived to see that day, he would give him his full support. Waraqa died soon afterward, and revelation paused for a time.
        """

    private var hadith57: ReaderHadith {
        ReaderHadith(
            _id: "fixture-57",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:57",
            providerHadithId: "57",
            collectionSlug: "bukhari",
            volumeId: "2",
            chapterId: nil,
            arabicText: ProcessInfo.processInfo.environment["READER_PERFORMANCE_PROBE"] == "1"
                ? String(repeating: "نَصّ الحديث الأول ", count: 180) : "نَصّ الحديث الأول",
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
                sourceUrl: "https://sunnah.now/bukhari/about",
                verificationMethod: "manual_collection_mapping"
            ),
            sourceEditions: speechFixture
        )
    }

    private var speechFixture: [String: [PublisherEdition]]? {
        guard ProcessInfo.processInfo.environment["SPEECH_FIXTURE"] == "ky" else { return nil }
        let edition = PublisherEdition(
            text: "Сыноо үчүн текст.",
            source: .init(
                publisher: "Fixture", edition: "ky", version: "1", collection: "bukhari", number: "57",
                url: "https://example.invalid", snapshotUrl: "https://example.invalid",
                snapshotSHA256: String(repeating: "a", count: 64)),
            rights: .init(id: "test", display: true, offline: true, freeAccess: true, terms: "", policy: ""),
            grades: [])
        return ["ky": [edition]]
    }

    private var hadith58: ReaderHadith {
        ReaderHadith(
            _id: "fixture-58",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:58",
            providerHadithId: "58",
            collectionSlug: "bukhari",
            volumeId: "2",
            chapterId: "42",
            arabicText: "نَصّ الحديث الثاني",
            englishText: "None of you truly believes until he loves for his brother what he loves for himself.",
            narrator: nil,
            referenceDisplay: "Sahih al-Bukhari · Hadith 58",
            collectionName: "Sahih al-Bukhari",
            chapterName: "Belief",
            authenticity: ReaderAuthenticity(
                kind: "hadith_grade",
                normalizedGrade: "daif",
                claimScope: "hadith",
                sourceLabel: "Source-provided grade",
                sourceName: "Sunnah.now",
                sourceUrl: "",
                verificationMethod: "source_provided"
            )
        )
    }

    private var hadith59: ReaderHadith {
        ReaderHadith(
            _id: "fixture-59",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:59",
            providerHadithId: "59",
            collectionSlug: "bukhari",
            volumeId: "2",
            chapterId: "42",
            arabicText: "نَصّ الحديث الثالث",
            englishText: "Purity is half of faith.",
            narrator: "Narrated by Anas",
            referenceDisplay: "Sahih al-Bukhari · Hadith 59",
            collectionName: "Sahih al-Bukhari",
            chapterName: "Belief",
            authenticity: ReaderAuthenticity(
                kind: "hadith_grade",
                normalizedGrade: "hasan",
                claimScope: "hadith",
                sourceLabel: "Source-provided grade",
                sourceName: "Sunnah.now",
                sourceUrl: "https://sunnah.now/bukhari/59",
                verificationMethod: "source_provided"
            )
        )
    }

    private var hadith55: ReaderHadith {
        ReaderHadith(
            _id: "fixture-55",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:55",
            providerHadithId: "55",
            collectionSlug: "bukhari",
            volumeId: "1",
            chapterId: nil,
            arabicText: "نَصّ الحديث في المجلد الأول",
            englishText: "The reward of deeds depends upon the intentions.",
            narrator: "Narrated by Aisha",
            referenceDisplay: "Sahih al-Bukhari · Hadith 55",
            collectionName: "Sahih al-Bukhari",
            chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "collection_scope",
                normalizedGrade: "sahih",
                claimScope: "collection",
                sourceLabel: "Documented Sahih collection",
                sourceName: "Sunnah.now",
                sourceUrl: "https://sunnah.now/bukhari/about",
                verificationMethod: "manual_collection_mapping"
            )
        )
    }

    private var hadith61: ReaderHadith {
        ReaderHadith(
            _id: "fixture-61",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:61",
            providerHadithId: "61",
            collectionSlug: "bukhari",
            volumeId: "3",
            chapterId: nil,
            arabicText: "نَصّ الحديث في المجلد الثالث",
            englishText: "Make things easy and do not make them difficult.",
            narrator: "Narrated by Anas bin Malik",
            referenceDisplay: "Sahih al-Bukhari · Hadith 61",
            collectionName: "Sahih al-Bukhari",
            chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "collection_scope",
                normalizedGrade: "hasan",
                claimScope: "collection",
                sourceLabel: "Documented Sahih collection",
                sourceName: "Sunnah.now",
                sourceUrl: "https://sunnah.now/bukhari/about",
                verificationMethod: "manual_collection_mapping"
            )
        )
    }

    private func cachedPages(for volumeId: String) -> [ReaderPageResult] {
        let groups = volumeHadiths[volumeId] ?? []
        return groups.enumerated().map { index, hadiths in
            let isLast = index == groups.count - 1
            return ReaderPageResult(
                items: hadiths, page: index + 1, pageSize: 10,
                totalPages: groups.count, hasMore: isLast ? !fullyCached : true,
                contentVersion: nil, paginationVersion: nil, pageKey: nil
            )
        }
    }

    private func follow(_ pill: ReaderPagePills.Pill) {
        switch pill.target {
        case .page(let index):
            guard volumeHadiths[selectedVolumeId]?.indices.contains(index) == true else { return }
            pageIndex = index
        case .volumeFirst(let volumeId):
            goToVolume(volumeId, edge: .first)
        case .volumeLast(let volumeId):
            goToVolume(volumeId, edge: .last)
        }
    }

    private func goToVolume(_ volumeId: String, edge: ReaderModel.VolumeEdge) {
        guard volumeId != selectedVolumeId else { return }
        guard visitedVolumes.contains(volumeId) else {
            loadingVolumeId = volumeId
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(volumeDelay))
                visitedVolumes.insert(volumeId)
                loadingVolumeId = nil
                selectedVolumeId = volumeId
                let count = volumeHadiths[volumeId]?.count ?? 1
                pageIndex = edge == .first ? 0 : max(0, count - 1)
            }
            return
        }
        selectedVolumeId = volumeId
        let count = volumeHadiths[volumeId]?.count ?? 1
        pageIndex = edge == .first ? 0 : max(0, count - 1)
    }

    private func turnPage(_ turn: ReaderPageTurn) {
        guard loadingVolumeId == nil else { return }
        let pill = turn == .previous ? pillState.previous : pillState.next
        guard let pill else { return }
        follow(pill)
    }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            if NativeFinishingFixtureView.readerScreen != nil {
                ReaderView.fixture(model: model)
            } else if inkFixture != nil || ProcessInfo.processInfo.environment["SPEECH_FIXTURE"] != nil
                || ProcessInfo.processInfo.environment["PAGING_RENDER"] == "interactive"
            {
                if productionFixtureReady {
                    ReaderView.fixture(
                        model: model,
                        preferences: inkFixture == nil && ProcessInfo.processInfo.environment["SPEECH_FIXTURE"] == nil
                            ? nil : preferences,
                        speechLanguages: ProcessInfo.processInfo.environment["SPEECH_FIXTURE"] == "ky" ? ["ar"] : nil)
                } else {
                    Color.clear.task {
                        model.seedPagesForUITest(cachedPages(for: selectedVolumeId))
                        productionFixtureReady = true
                    }
                }
            } else if ProcessInfo.processInfo.environment["PAGING_RENDER"] != nil {
                ReaderPageView(
                    model: model,
                    context: .init(
                        volume: selectedVolume,
                        volumeNumber: volumes.firstIndex(where: { $0.volumeId == selectedVolumeId }).map { $0 + 1 },
                        index: 0,
                        payload: ReaderPageResult(
                            items: currentHadiths, page: 1, pageSize: currentHadiths.count, totalPages: 2,
                            hasMore: true, contentVersion: nil, paginationVersion: nil, pageKey: nil),
                        range: nil, landing: nil, generation: model.pageGeneration, storeGeneration: 0),
                    arabicFontSize: 26, preferences: preferences,
                    topContentInset: 74,
                    palette: palette, onTurn: { _ in }, onTap: {}, onShowPaywall: {})
            } else if loadingVolumeId != nil {
                ArticleLoadingView(title: "Loading page")
                    .accessibilityIdentifier("reader.pageLoading")
            } else {
                ScrollView {
                    VStack(spacing: 28) {
                        if pageIndex == 0 {
                            ReaderVolumeHeaderView(
                                volume: selectedVolume,
                                palette: palette,
                                arabicVisible: preferences.arabicVisible,
                                translationVisible: preferences.translationVisible,
                                volumeNumber: volumes.firstIndex(where: { $0.volumeId == selectedVolume.volumeId }).map
                                { $0 + 1 }
                            )
                        } else {
                            ReaderVolumeCornerLabel(
                                text: ReaderVolumeRange.cornerText(
                                    volumeTitle: selectedVolume.title,
                                    pages: cachedPages(for: selectedVolumeId)
                                ),
                                palette: palette
                            )
                        }
                        ForEach(currentHadiths, id: \.internalId) { hadith in
                            if let chapterName = hadith.chapterName, !chapterName.isEmpty {
                                VStack(spacing: 12) {
                                    ReaderChapterHeader(
                                        title: chapterName,
                                        arabicTitle: ReaderChapterLine.arabicTitle(
                                            forChapterId: hadith.chapterId,
                                            in: volumes,
                                            volumeId: selectedVolumeId
                                        ),
                                        arabicVisible: preferences.arabicVisible,
                                        palette: palette
                                    )
                                    block(hadith)
                                }
                                .padding(.top, 12)
                            } else {
                                block(hadith)
                            }
                        }
                        ReaderVolumePills(
                            policy: policy,
                            state: pillState,
                            palette: palette,
                            onFollow: follow,
                            arabicVisible: preferences.arabicVisible,
                            translationVisible: preferences.translationVisible
                        )
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 20)
                    .padding(.bottom, 80)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("r6a.page")
        .nativeAppearanceBoundary()
        .environment(\.readerPalette, palette)
        .environment(\.readerTheme, preferences.theme)
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: preferences.theme))
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                guard ProcessInfo.processInfo.environment["POLISH_INTERACTIVE"] == "1" else { return }
                model.seedQ1TranslationForUITest(
                    id: "sunnah_now:bukhari:57",
                    state: .loaded(
                        ReaderTranslation(
                            translationId: "visual-preview", translation: "Prepared translation preview.",
                            confidence: nil,
                            riskFlags: [], glossaryNotes: [], source: "ai", sourceLabel: "AI translation", aiModel: nil,
                            groundingUsed: false, citations: [], sourceReferenceUrl: nil, cached: false)),
                    allowance: nil)
            }
        )
        .overlay {
            WindowSwipeRecognizer(
                pageDirection: policy.pageDirection,
                isEnabled: {
                    NativeFinishingFixtureView.readerScreen == nil
                        && ProcessInfo.processInfo.environment["PAGING_RENDER"] != "interactive"
                        && loadingVolumeId == nil
                        && !showQuotaPaywallFixture
                },
                onTurn: turnPage
            )
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) {
            if ProcessInfo.processInfo.environment["READER_SCROLL_REANCHOR"] == "1" {
                Button("Reanchor") { model.reanchorAfterLayoutChange() }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("reader.test.reanchor")
            }
        }
        .task {
            let environment = ProcessInfo.processInfo.environment
            guard environment["Q1_STATE"] == "feedback" else { return }
            let id = "sunnah_now:bukhari:57"
            let duration: Duration = .seconds(4)
            do {
                try await Task.sleep(for: duration)
                model.seedQ1TranslationForUITest(
                    id: id,
                    state: .loaded(
                        ReaderTranslation(
                            translationId: "fixture-feedback",
                            translation:
                                "Actions are judged by intentions, and each person will have what they intended.",
                            confidence: nil, riskFlags: [], glossaryNotes: [], source: "official",
                            sourceLabel: "Fixture",
                            aiModel: nil, groundingUsed: false, citations: [], sourceReferenceUrl: nil, cached: true
                        )), allowance: nil)
                try await Task.sleep(for: duration)
                model.seedQ1TranslationForUITest(id: id, state: .failed(.failed("Fixture failure")), allowance: nil)
                try await Task.sleep(for: duration)
                let retryAt = Int(Date().timeIntervalSince1970 * 1000 + 60_000)
                model.seedQ1TranslationForUITest(
                    id: id, state: .failed(.failed("AI_RATE_LIMITED retryAt: \(retryAt)")), allowance: nil)
                try await Task.sleep(for: duration)
                model.seedQ1TranslationForUITest(
                    id: id, state: .failed(.quotaExceeded),
                    allowance: TranslationAllowance(limit: 5, remaining: 0, retryAt: Double(retryAt) + 86_400_000))
            } catch { return }
        }
        .sheet(isPresented: $showQuotaPaywallFixture) {
            QuotaPaywallView(isReaderSheet: true) {}
                .environment(\.readerPalette, palette)
                .presentationBackground { ReaderSheetMaterial().environment(\.readerPalette, palette) }
        }
        .transformEnvironment(\.locale) { locale in
            if let code = ProcessInfo.processInfo.environment["Q1_UI_LOCALE"] { locale = Locale(identifier: code) }
        }
        .accessibilityAction(named: "Previous page") { turnPage(.previous) }
        .accessibilityAction(named: "Next page") { turnPage(.next) }
    }

    private func block(_ hadith: ReaderHadith) -> some View {
        HadithBlock(
            model: model,
            hadith: hadith,
            translationState: model.translations[hadith.internalId],
            language: model.language,
            arabicFontSize: 26,
            preferences: preferences,
            palette: palette,
            onRetry: { model.retryTranslation(for: hadith) },
            onShowPaywall: { showQuotaPaywallFixture = true }
        )
    }
}
#endif
