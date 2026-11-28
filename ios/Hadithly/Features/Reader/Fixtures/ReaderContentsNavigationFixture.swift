#if DEBUG
import ClerkConvex
import ConvexMobile
import SwiftUI

private struct ReaderOfflineFixtureTransport: OfflineDownloadTransport {
    let bytes: Data
    func download(from url: URL, resumingFrom offset: Int64, progress: @Sendable @escaping (Double) -> Void)
        async throws -> Data
    {
        progress(1)
        return bytes
    }
    func cancel() async {}
    func lastStatusCode() async -> Int { 200 }
}

struct ReaderContentsNavigationFixture: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showReader = true
    @State private var model: ReaderModel
    @State private var library: UserLibraryModel
    @State private var release: (() -> Void)?
    @State private var releaseTarget: (() -> Void)?
    @State private var requests = ""
    @State private var readerRevision = 0
    @State private var edgeReady = false
    @State private var offlineReady = false
    @State private var continuePosition: ReadingPosition?
    @State private var continueDiagnostic = "idle"
    @State private var continueStoreURL: URL?
    @State private var edgeStore: ReaderPageContentStore?
    @State private var fixtureOfflineStore: OfflineStore?

    init() {
        let convex = ConvexClientWithAuth(
            deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider())
        let isContinueFixture = ProcessInfo.processInfo.environment["PAGING_CONTINUE"] == "1"
        let storeURL =
            isContinueFixture
            ? FileManager.default.temporaryDirectory.appendingPathComponent(
                "reader-continue-\(UUID().uuidString).sqlite") : nil
        _continueStoreURL = State(initialValue: storeURL)
        let library = UserLibraryModel(guestData: GuestDataStore(inMemory: !isContinueFixture, storeURL: storeURL))
        library.refresh()
        let isEdgeFixture = ProcessInfo.processInfo.environment["PAGING_EDGES"] == "1"
        let isOfflineFixture = ProcessInfo.processInfo.environment["PAGING_OFFLINE"] == "1"
        _fixtureOfflineStore = State(initialValue: isOfflineFixture ? Self.makeOfflineStore() : nil)
        let store: ReaderPageContentStore? =
            isEdgeFixture
            ? ReaderPageContentStore { request in
                Self.edgePage(volume: request.volume, index: request.index)
            } : nil
        _edgeStore = State(initialValue: store)
        let model = ReaderModel(
            convex: convex, collectionSlug: "bukhari", collectionName: "Original %@ مصدر", language: "en",
            isSignedIn: { false }, library: library, pageStore: store)
        _library = State(initialValue: library)
        if isContinueFixture {
            model.seedForUITest(
                volumes: [OutlineVolume(volumeId: "1", title: "Continue volume", hadithCount: 11)],
                selectedVolumeId: "1")
            model.seedPagesForUITest([Self.continuePage()])
        } else if isOfflineFixture {
            model.seedForUITest(
                volumes: [OutlineVolume(volumeId: "2", title: "Offline volume", hadithCount: 11)], selectedVolumeId: "2"
            )
        } else if isEdgeFixture {
            model.seedForUITest(
                volumes: (1...3).map { OutlineVolume(volumeId: String($0), title: "Volume \($0)", hadithCount: 2) },
                selectedVolumeId: "2")
            model.seedPagesForUITest([Self.edgePage(volume: "2", index: 0), Self.edgePage(volume: "2", index: 1)])
            model.pageIndex = 1
        } else {
            model.seedForUITest(
                volumes: [OutlineVolume(volumeId: "1", title: "Original %@ مصدر", hadithCount: 100)],
                selectedVolumeId: "1")
        }
        _model = State(initialValue: model)
        guard !isEdgeFixture, !isOfflineFixture, !isContinueFixture else { return }

        if ProcessInfo.processInfo.environment["PAGING_RECENT"] == "1" {
            let fixturePages = (1...3).map { number in
                let base = ReaderFixturePage.contents(String(number))
                let original = base.items[0]
                let long = ReaderHadith(
                    _id: original.internalId, provider: original.provider,
                    canonicalId: original.canonicalId, providerHadithId: original.providerHadithId,
                    collectionSlug: original.collectionSlug, volumeId: original.volumeId, chapterId: nil,
                    arabicText: String(repeating: "نَصّ الحديث الأصلي ", count: 110),
                    englishText: String(repeating: "Original bilingual reading text. ", count: 90),
                    narrator: nil, referenceDisplay: original.referenceDisplay, collectionName: original.collectionName,
                    chapterName: nil, authenticity: original.authenticity)
                return ReaderPageResult(
                    items: [long], page: number, pageSize: 1, totalPages: 3, hasMore: number < 3,
                    contentVersion: "cv1:paging", paginationVersion: 1, pageKey: "pg1:paging\(number)")
            }
            model.seedPagesForUITest(
                ProcessInfo.processInfo.environment["PAGING_PENDING"] == "1" ? [fixturePages[0]] : fixturePages)
            if ProcessInfo.processInfo.environment["PAGING_TRANSLATION_GROWTH"] == "1" {
                model.seedQ1TranslationForUITest(
                    id: ReaderFixturePage.contents("1").items[0].internalId,
                    state: .loaded(Self.growthTranslation(long: false)), allowance: nil)
            }
        } else if ProcessInfo.processInfo.environment["A5_CONTROLS_ONLY"] == "1" {
            model.seedPagesForUITest([
                ReaderFixturePage.contents("1"), ReaderFixturePage.contents("2"), ReaderFixturePage.contents("57"),
            ])
            model.pageIndex = 2
            model.chromeVisible = true
        } else {
            model.seedPagesForUITest([ReaderFixturePage.contents("1", more: true)])
        }
    }

    static func continuePage() -> ReaderPageResult {
        let tall = ProcessInfo.processInfo.environment["PAGING_CONTINUE_TALL"] == "1"
        let rows = (1...11).map { number in
            let original = ReaderFixturePage.contents(String(number)).items[0]
            return ReaderHadith(
                _id: original.internalId, provider: original.provider, canonicalId: original.canonicalId,
                providerHadithId: original.providerHadithId, collectionSlug: original.collectionSlug, volumeId: "1",
                chapterId: nil,
                arabicText: number == 1 && tall ? String(repeating: "نص عربي طويل ", count: 140) : "نص عربي \(number)",
                englishText: "Continue fixture translation \(number).", narrator: nil,
                referenceDisplay: "Bukhari \(number)",
                collectionName: original.collectionName, chapterName: nil, authenticity: original.authenticity)
        }
        return ReaderPageResult(
            items: rows, page: 1, pageSize: rows.count, totalPages: 1, hasMore: false,
            contentVersion: "cv1:continue", paginationVersion: 1, pageKey: "pg1:continue")
    }

    static func growthTranslation(long: Bool) -> ReaderTranslation {
        ReaderTranslation(
            translationId: "fixture-growth",
            translation: long
                ? String(repeating: "Expanded private translation. ", count: 80) : "Short private translation.",
            confidence: nil, riskFlags: [], glossaryNotes: [], source: "official", sourceLabel: "Official",
            aiModel: nil, groundingUsed: false, citations: [], sourceReferenceUrl: nil, cached: true)
    }

    static func makeOfflineStore() -> OfflineStore {
        let version = String(repeating: "a", count: 64)
        let license = """
            {"sourceKey":"sunnah_now","sourceName":"Sunnah.now","sourceUrl":"https://sunnah.now", \
            "terms":{"kind":"verified","licenseName":"Sunnah.now early-access data grant", \
            "licenseUrl":"https://github.com/sunnah-now/database","permitsDisplay":true, \
            "permitsRedistribution":false,"permitsOfflineDistribution":true,"verifiedAt":1700000000000}}
            """
        let rows = (1...11).map { number in
            """
            {"canonicalId":"sunnah_now:bukhari:\(number)","provider":"sunnah_now","collectionSlug":"bukhari", \
            "providerHadithId":"\(number)","volumeId":"2","arabicText":"نص \(number)", \
            "referenceDisplay":"Sahih al-Bukhari · Hadith \(number)","collectionName":"Sahih al-Bukhari", \
            "authenticity":{"kind":"collection_scope","normalizedGrade":"sahih","claimScope":"collection", \
            "sourceLabel":"Documented Sahih collection","sourceName":"Sunnah.now", \
            "sourceUrl":"https://sunnah.now","verificationMethod":"manual_collection_mapping"}}
            """
        }.joined(separator: ",")
        let bytes = Data(
            """
            {"format":"hadithly-base-dump","schemaVersion":1,"collectionSlug":"bukhari", \
            "collectionName":"Sahih al-Bukhari","contentVersion":"od1:\(version)", \
            "generatedAt":1700000000000,"license":\(license),"hadiths":[\(rows)]}
            """.utf8)
        let manifestData = Data(
            """
            {"format":"hadithly-offline-manifest","schemaVersion":1,"kind":"base","collectionSlug":"bukhari", \
            "contentVersion":"od1:\(version)","byteSize":\(bytes.count), \
            "sha256":"\(OfflineDumpValidation.sha256Hex(bytes))","minAppVersion":"0.1.0", \
            "generatedAt":1700000000000,"license":\(license),"compatiblePacks":[], \
            "downloadUrl":"https://example.invalid/bukhari.json"}
            """.utf8)
        let manifest = try! JSONDecoder().decode(OfflineManifest.self, from: manifestData)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "reader-offline-fixture-\(UUID().uuidString)")
        let store = OfflineStore(
            rootURL: root, transport: ReaderOfflineFixtureTransport(bytes: bytes), appVersion: "0.1.0",
            manifestProvider: { _ in OfflineManifestsResponse(bases: [manifest], packs: []) })
        store.noteManifests(bases: [manifest])
        return store
    }

    static func edgePage(volume: String, index: Int) -> ReaderPageResult {
        let number = "\(volume)0\(index + 1)"
        let source = ReaderFixturePage.contents(number).items[0]
        let hadith = ReaderHadith(
            _id: "edge-" + number, provider: source.provider,
            canonicalId: "sunnah_now:bukhari:" + number, providerHadithId: number,
            collectionSlug: "bukhari", volumeId: volume, chapterId: nil,
            arabicText: String(repeating: "نص تجريبي \(number) ", count: 25),
            englishText: String(repeating: "Controlled page \(number). ", count: 20), narrator: nil,
            referenceDisplay: "Bukhari \(number)", collectionName: source.collectionName,
            chapterName: nil, authenticity: source.authenticity)
        return ReaderPageResult(
            items: [hadith], page: index + 1, pageSize: 1, totalPages: 2,
            hasMore: index == 0, contentVersion: "cv1:edge-\(volume)-\(index)", paginationVersion: 1,
            pageKey: "pg1:edge-\(volume)-\(index)")
    }

    var body: some View {
        if ProcessInfo.processInfo.environment["PAGING_CONTINUE"] == "1" {
            Button("Continue fixture") {
                guard let storeURL = continueStoreURL else { return }
                let reopenedLibrary = UserLibraryModel(guestData: GuestDataStore(storeURL: storeURL))
                reopenedLibrary.refresh()
                if reopenedLibrary.progress(for: "bukhari")?.position == nil {
                    let probe = GuestDataStore(storeURL: storeURL)
                    let drafts = probe.progressDrafts()
                    continueDiagnostic =
                        "no-position disk=\(drafts.count)|\(drafts.first { $0.collectionSlug == "bukhari" }?.position != nil)"
                    return
                }
                guard let position = reopenedLibrary.progress(for: "bukhari")?.position else {
                    continueDiagnostic = "no-position"
                    return
                }
                continueDiagnostic = String(
                    format: "restored %.4f|%@|raw %.1f", position.normalizedOffset,
                    position.anchor.providerHadithId, position.rawPageOffset)
                continuePosition = position
                library = reopenedLibrary
                let convex = ConvexClientWithAuth(
                    deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider())
                let reopened = ReaderModel(
                    convex: convex, collectionSlug: "bukhari", collectionName: "Bukhari",
                    language: "en", isSignedIn: { false }, library: reopenedLibrary, openPosition: position,
                    targetSource: .continueReading)
                reopened.seedForUITest(
                    volumes: [OutlineVolume(volumeId: "1", title: "Continue volume", hadithCount: 11)],
                    selectedVolumeId: "1")
                reopened.pageFetchForUITest = { _, _, _ in Self.continuePage() }
                model = reopened
                readerRevision += 1
                showReader = true
                Task { await reopened.startContinueForUITest() }
            }.accessibilityIdentifier("paging.continue")
            Text(verbatim: continueDiagnostic).accessibilityIdentifier("paging.continueDiagnostics")
                .onChange(of: showReader) { _, shown in
                    guard !shown, continueDiagnostic == "idle", let storeURL = continueStoreURL else { return }
                    let probe = GuestDataStore(storeURL: storeURL)
                    let memory = library.progress(for: "bukhari")?.position
                    let disk = probe.progressDrafts().first { $0.collectionSlug == "bukhari" }
                    continueDiagnostic =
                        "closed mem:\(memory != nil) disk:\(disk?.position != nil)"
                        + (memory.map {
                            String(format: " fraction %.4f raw %.1f", $0.normalizedOffset, $0.rawPageOffset)
                        } ?? "")
                }
                .fullScreenCover(isPresented: $showReader) { reader.interactiveDismissDisabled() }
        } else if ProcessInfo.processInfo.environment["A5_CORE_SAVED"] == "1" {
            ReaderSavedShortcutSheet(
                onOpen: { ref in
                    model.jumpToHadith(volumeId: ref.volumeId, hadithNumber: ref.hadithNumber ?? "57")
                    showReader = true
                }, onEdit: {}
            )
            .environment(library)
            .environment(\.locale, Locale(identifier: "en"))
            .fullScreenCover(isPresented: $showReader) { reader }
        } else if ProcessInfo.processInfo.environment["PAGING_OFFLINE"] == "1" {
            Color.clear.fullScreenCover(isPresented: $showReader) { reader.interactiveDismissDisabled() }
        } else if ProcessInfo.processInfo.environment["A5_RETURN"] == "1" {
            Text("Controlled reader return").accessibilityIdentifier("a5.returned")
                .fullScreenCover(isPresented: $showReader) { reader.interactiveDismissDisabled() }
        } else {
            reader
        }
    }

    private var reader: some View {
        ReaderView.fixture(model: model)
            .id(readerRevision)
            .environment(library)
            .environment(\.locale, Locale(identifier: ProcessInfo.processInfo.environment["A5_LOCALE"] ?? "en"))
            .environment(
                \.layoutDirection,
                LocaleFallback.isRTL(ProcessInfo.processInfo.environment["A5_LOCALE"] ?? "en")
                    ? .rightToLeft : .leftToRight
            )
            .dynamicTypeSize(ProcessInfo.processInfo.environment["A5_LARGE_TEXT"] == "1" ? .accessibility5 : .large)
            .overlay(alignment: .bottomTrailing) {
                VStack {
                    if ProcessInfo.processInfo.environment["PAGING_RECENT"] == "1" {
                        Button("Recreate reader") { readerRevision += 1 }.accessibilityIdentifier("paging.recreate")
                        Button("Larger text") {
                            environment.preferences.setArabicFontSize(40)
                            environment.preferences.setTranslationFontSize(22)
                        }
                        .accessibilityIdentifier("paging.grow")
                        if ProcessInfo.processInfo.environment["PAGING_JUSTIFY_TEST"] == "1" {
                            Button("Justify") {
                                let preferences = environment.preferences.preferences
                                if ProcessInfo.processInfo.environment["PAGING_ARABIC_JUSTIFY"] == "1" {
                                    environment.preferences.setArabicType(
                                        font: preferences.arabicFont, size: preferences.arabicFontSize, justified: true)
                                } else {
                                    environment.preferences.setTranslationType(
                                        font: preferences.translationFont, size: preferences.translationFontSize,
                                        justified: true)
                                }
                            }.accessibilityIdentifier("paging.justify")
                            Button("No justification") {
                                let preferences = environment.preferences.preferences
                                if ProcessInfo.processInfo.environment["PAGING_ARABIC_JUSTIFY"] == "1" {
                                    environment.preferences.setArabicType(
                                        font: preferences.arabicFont, size: preferences.arabicFontSize, justified: false
                                    )
                                } else {
                                    environment.preferences.setTranslationType(
                                        font: preferences.translationFont, size: preferences.translationFontSize,
                                        justified: false)
                                }
                            }.accessibilityIdentifier("paging.resetJustify")
                        }
                        if ProcessInfo.processInfo.environment["PAGING_FONT_TEST"] == "1" {
                            Button("Literata") { environment.preferences.setTranslationFont(.literata) }
                                .accessibilityIdentifier("paging.translationFont")
                            Button("System font") { environment.preferences.setTranslationFont(.system) }
                                .accessibilityIdentifier("paging.systemFont")
                            Button("Translation margins") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(
                                    font: preferences.translationFont, size: preferences.translationFontSize, margin: 24
                                )
                            }.accessibilityIdentifier("paging.translationMargin")
                            Button("No margins") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(
                                    font: preferences.translationFont, size: preferences.translationFontSize, margin: 0)
                            }.accessibilityIdentifier("paging.resetTranslationMargin")
                            Button("Character spacing") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(
                                    font: preferences.translationFont, size: preferences.translationFontSize,
                                    tracking: 10)
                            }.accessibilityIdentifier("paging.translationTracking")
                            Button("No character spacing") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(
                                    font: preferences.translationFont, size: preferences.translationFontSize,
                                    tracking: 0)
                            }.accessibilityIdentifier("paging.resetTranslationTracking")
                            Button("Word spacing") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(
                                    font: preferences.translationFont, size: preferences.translationFontSize,
                                    wordSpacing: 40)
                            }.accessibilityIdentifier("paging.translationWordSpacing")
                            Button("No word spacing") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(
                                    font: preferences.translationFont, size: preferences.translationFontSize,
                                    wordSpacing: 0)
                            }.accessibilityIdentifier("paging.resetTranslationWordSpacing")
                            Button("Arabic margins") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setArabicType(
                                    font: preferences.arabicFont, size: preferences.arabicFontSize, margin: 24)
                            }.accessibilityIdentifier("paging.arabicMargin")
                            Button("No Arabic margins") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setArabicType(
                                    font: preferences.arabicFont, size: preferences.arabicFontSize, margin: 0)
                            }.accessibilityIdentifier("paging.resetArabicMargin")
                        }
                        if ProcessInfo.processInfo.environment["PAGING_TRANSLATION_GROWTH"] == "1" {
                            Button("Expand translation") {
                                model.seedQ1TranslationForUITest(
                                    id: ReaderFixturePage.contents("1").items[0].internalId,
                                    state: .loaded(Self.growthTranslation(long: true)), allowance: nil)
                            }.accessibilityIdentifier("paging.expandTranslation")
                        }
                    }
                    if let position = continuePosition {
                        Text(
                            "\(position.anchor.providerHadithId)|\(position.normalizedOffset)|\(position.rawPageOffset)|\(position.layoutSignature)"
                        )
                        .accessibilityIdentifier("paging.persisted")
                    }
                    Text(String(model.pageIndex)).accessibilityIdentifier("paging.page")
                    if ProcessInfo.processInfo.environment["PAGING_NATIVE_CURL_MISSING"] == "1" {
                        Text(model.renderedNeighbor(.next) == nil ? "missing" : "ready")
                            .accessibilityIdentifier("paging.nativeNext")
                    }
                    Text(
                        (edgeStore == nil || edgeReady) && (fixtureOfflineStore == nil || offlineReady)
                            && model.verticalLanding == nil ? "ready" : "landing"
                    ).accessibilityIdentifier("paging.ready")
                    if edgeStore != nil || fixtureOfflineStore != nil {
                        Text("\(model.selectedVolumeId ?? "-"):\(model.pageIndex)").accessibilityIdentifier(
                            "paging.location")
                        Text(model.chromeVisible ? "visible" : "hidden").accessibilityIdentifier("paging.chromeState")
                    }
                    Text(requests).accessibilityIdentifier("a5.requests")
                    if ProcessInfo.processInfo.environment["A5_CORE_SAVED"] == "1" {
                        Text(
                            verbatim:
                                "b:\(library.bookmarks.count)|f:\(library.favorites.count)|n:\(library.notes.count)|rows:\(library.savedItems.count)|note:\(library.notes.first?.noteContent ?? "")"
                        ).accessibilityIdentifier("a5.savedState")
                    }
                    Text(verbatim: "loading:\(model.isLoadingPage)")
                        .accessibilityIdentifier("a5.loading")
                    if let releaseTarget {
                        Button("Release target") { releaseTarget() }.accessibilityIdentifier("a5.releaseTarget")
                    }
                    if let release {
                        if ProcessInfo.processInfo.environment["PAGING_PENDING"] == "1" {
                            Button("Release page") { release() }.accessibilityIdentifier("paging.release")
                        } else {
                            Button("Release old page") { release() }.accessibilityIdentifier("a5.release")
                        }
                    }
                }.font(.caption2).dynamicTypeSize(.large).padding(.bottom, 160)
            }
            .task {
                if ProcessInfo.processInfo.environment["PAGING_CONTINUE"] == "1" {
                    environment.preferences.setReadingDirection(.ltr)
                    environment.preferences.setTranslationLocale("en")
                    if ProcessInfo.processInfo.environment["PAGING_QUICK_SIZE"] == "1" {
                        environment.preferences.setArabicFontSize(26)
                        environment.preferences.setTranslationFontSize(16)
                        _ = environment.preferences.setVisibility(arabic: true, translation: true)
                    }
                    return
                }
                if let fixtureOfflineStore {
                    environment.preferences.setReadingDirection(.ltr)
                    model.pageFetchForUITest = { _, _, _ in
                        requests += "|live-fetch"
                        throw OfflineFetchTimeout.timedOut
                    }
                    guard fixtureOfflineStore.enqueue(slug: "bukhari", kind: "base", locale: nil) == .started else {
                        return
                    }
                    for _ in 0..<200 where fixtureOfflineStore.registry.record(for: "bukhari").activeBase == nil {
                        try? await Task.sleep(for: .milliseconds(10))
                    }
                    guard
                        let first = fixtureOfflineStore.offlinePage(
                            slug: "bukhari", volumeId: "2", page: 0, locale: nil),
                        first.totalPages == 2
                    else { return }
                    model.offlineStore = fixtureOfflineStore
                    model.seedPagesForUITest([first])
                    offlineReady = true
                    return
                }
                if let edgeStore {
                    if ProcessInfo.processInfo.environment["PAGING_DEVICE_SCHEME"] == "1" {
                        environment.preferences.setTheme(.light)
                        environment.preferences.selectReaderPreset(.paper)
                        environment.preferences.setReaderAppearance(.device)
                    }
                    model.navigationTraceForUITest = { event in
                        requests += "|" + event
                        guard event == "drag-start",
                            ProcessInfo.processInfo.environment["PAGING_EDGES_INTERRUPT"] == "1"
                        else { return }
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(100))
                            model.selectVolume("3")
                            requests += "|interrupt-select"
                        }
                    }
                    let rtl = ProcessInfo.processInfo.environment["PAGING_EDGES_RTL"] == "1"
                    environment.preferences.setReadingDirection(rtl ? .rtl : .ltr)
                    environment.preferences.setTranslationLocale("en")
                    for volume in ["1", "2", "3"] {
                        for index in 0...1 {
                            if volume == "3" && ProcessInfo.processInfo.environment["PAGING_NATIVE_CURL_MISSING"] == "1"
                            {
                                continue
                            }
                            _ = try? await edgeStore.load(.init(collection: "bukhari", volume: volume, index: index))
                        }
                    }
                    model.notifyPreparedPagesForUITest()
                    if ProcessInfo.processInfo.environment["PAGING_JUMP"] == "1" { model.chromeVisible = true }
                    edgeReady = true
                    return
                }
                if ProcessInfo.processInfo.environment["PAGING_RECENT"] == "1" {
                    environment.preferences.setReadingDirection(.ltr)
                    environment.preferences.setTranslationLocale("en")
                    environment.preferences.setArabicFontSize(26)
                    environment.preferences.setTranslationFontSize(16)
                }
                model.navigationTraceForUITest = { requests += "|" + $0 }
                model.pageFetchForUITest = { _, _, target in
                    requests += target ?? "prefetch"
                    if let target {
                        return await withCheckedContinuation { continuation in
                            releaseTarget = {
                                continuation.resume(returning: ReaderFixturePage.contents(target))
                                releaseTarget = nil
                            }
                        }
                    }
                    return await withCheckedContinuation { continuation in
                        release = {
                            let base = ReaderFixturePage.contents("2")
                            let page =
                                ProcessInfo.processInfo.environment["PAGING_PENDING"] == "1"
                                ? ReaderPageResult(
                                    items: base.items, page: 2, pageSize: 1, totalPages: 3, hasMore: true,
                                    contentVersion: "cv1:paging", paginationVersion: 1, pageKey: "pg1:paging2")
                                : base
                            continuation.resume(returning: page)
                            release = nil
                        }
                    }
                }
                model.prefetchForwardIfNeeded()
            }
    }
}
#endif
