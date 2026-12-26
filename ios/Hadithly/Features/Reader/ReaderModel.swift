import ClerkKit
import ConvexMobile
import Foundation
import Network
import Observation
import os

enum ReaderScrollProfile {
    static let enabled = ProcessInfo.processInfo.environment["HADITHLY_READER_PROFILE"] == "1"
    private static let log = OSLog(subsystem: "com.hadithly.app.reader", category: .pointsOfInterest)

    static func begin(_ name: StaticString) -> OSSignpostID? {
        guard enabled else { return nil }
        let id = OSSignpostID(log: log)
        os_signpost(.begin, log: log, name: name, signpostID: id)
        return id
    }

    static func beginAnimation(_ name: StaticString) -> OSSignpostID? {
        guard enabled else { return nil }
        let id = OSSignpostID(log: log)
        os_signpost(.animationBegin, log: log, name: name, signpostID: id)
        return id
    }

    static func end(_ name: StaticString, _ id: OSSignpostID?) {
        guard let id else { return }
        os_signpost(.end, log: log, name: name, signpostID: id)
    }
}

struct ReaderPassageWindow {
    struct TurnHistory {
        struct Scope: Equatable {
            let account: Int
            let revision: Int
            let layout: String
            let profile: PublishedReadingProfile
        }

        struct Start: Equatable {
            let index: Int
            let pageKey: String
            let anchor: String
            let digest: String
            let volume: String
            let collection: String
            let edition: String
            let revision: String
            let snapshot: String
            let version: String
            let count: Int

            init?(_ page: ReaderPageResult) {
                guard page.paginationVersion == 3, page.page > 0, page.page <= page.totalPages,
                    let key = page.pageKey, let content = page.contentVersion,
                    page.items.count == 1, let row = page.items.first, row.provider == "layered",
                    let book = row.volumeId, let source = row.layeredArabicEdition,
                    let hash = row.layeredArabicIndexSHA256
                else { return nil }
                index = page.page - 1
                pageKey = key
                anchor = row.internalId
                digest = hash
                volume = book
                collection = row.collectionSlug
                edition = source.editionId
                revision = source.revision
                snapshot = source.snapshotSHA256
                version = content
                count = page.totalPages
            }
        }

        struct RetainedGroup {
            let window: ReaderPassageWindow
            let accessReceipt: Int
            let main: [String: PublishedReadingOutcome]
            let comparison: [String: PublishedReadingOutcome]
            let fallback: Set<String>
        }

        private var scope: Scope?
        private var starts: [Start] = []
        private var admittedStarts: [Start] = []
        private var retained: [RetainedGroup] = []
        private var cursor = 0
        private static let capacity = 16
        private static let retainedCapacity = 4

        private func matches(_ window: ReaderPassageWindow, _ current: Scope) -> Bool {
            scope == current && starts.indices.contains(cursor) && starts[cursor] == Start(window.pages[0])
        }

        func previous(from window: ReaderPassageWindow, in current: Scope) -> Start? {
            guard cursor > 0, matches(window, current) else { return nil }
            return starts[cursor - 1]
        }

        func following(from window: ReaderPassageWindow, in current: Scope) -> Start? {
            guard starts.indices.contains(cursor + 1), matches(window, current) else { return nil }
            return starts[cursor + 1]
        }

        func continuationIndex(
            from window: ReaderPassageWindow, in current: Scope, layout: Layout
        ) -> Int? {
            guard let index = window.nextIndex(in: layout) else { return nil }
            guard matches(window, current), starts.indices.contains(cursor + 1) else { return index }
            let origin = starts[cursor]
            let following = starts[(cursor + 1)...]
            let boundary =
                admittedStarts.contains(origin)
                ? following.first : following.first(where: { admittedStarts.contains($0) })
            if let boundary, index >= boundary.index { return nil }
            return index
        }

        func returning(
            to page: ReaderPageResult, in current: Scope, accessReceipt: Int?
        ) -> RetainedGroup? {
            guard scope == current, let accessReceipt else { return nil }
            return retained.last {
                $0.accessReceipt == accessReceipt && $0.window.starts(at: page)
            }
        }

        mutating func commit(
            from window: ReaderPassageWindow, to page: ReaderPageResult, in current: Scope,
            keeping group: RetainedGroup? = nil
        ) {
            guard let origin = Start(window.pages[0]), let destination = Start(page) else {
                self = Self()
                return
            }
            if !matches(window, current) {
                self = Self()
                scope = current
                starts = [origin]
            }
            if window.rows.count > 1, !admittedStarts.contains(origin) { admittedStarts.append(origin) }
            if let group, group.window.starts(at: window.pages[0]) {
                retained.removeAll { $0.window.starts(at: window.pages[0]) }
                retained.append(group)
                if retained.count > Self.retainedCapacity { retained.removeFirst() }
            }
            if starts.indices.contains(cursor + 1) {
                let after = cursor + 1
                let end = starts[after...].firstIndex(where: { $0.index > window.lastIndex }) ?? starts.endIndex
                starts.removeSubrange(after..<end)
            }
            if previous(from: window, in: current) == destination {
                cursor -= 1
            } else if cursor == 0, ReaderPassageWindow(page)?.acceptsNextIdentity(window.pages[0]) == true {
                starts.insert(destination, at: 0)
                if starts.count > Self.capacity { starts.removeLast() }
            } else if window.acceptsNextIdentity(page) {
                if following(from: window, in: current) != destination {
                    starts.removeSubrange((cursor + 1)...)
                    starts.append(destination)
                }
                if starts.count > Self.capacity {
                    starts.removeFirst()
                } else {
                    cursor += 1
                }
            } else {
                self = Self()
                return
            }
            let kept = starts
            admittedStarts.removeAll { !kept.contains($0) }
            retained.removeAll { group in
                guard let start = Start(group.window.pages[0]) else { return true }
                return !kept.contains(start)
            }
        }

    }

    struct AccessReview {
        private var revision = 0
        private var checking = false
        var receipt: Int? { checking ? nil : revision }

        mutating func begin() -> Int {
            revision += 1
            checking = true
            return revision
        }

        mutating func finish(_ ticket: Int) {
            if ticket == revision { checking = false }
        }
    }

    struct Channels: Equatable {
        let arabic: Bool
        let translation: Bool

        func readsPrimary(language: String, exactSearchHit: Bool) -> Bool {
            language != "ar" && (translation || exactSearchHit)
        }

        func canContinue(
            language: String, main: PublishedReadingOutcome?, comparison: PublishedReadingOutcome?,
            arabicFallbackAvailable: Bool = false
        ) -> Bool {
            guard translation else { return arabic }
            let now = Date.now.timeIntervalSince1970 * 1000
            func eligible(_ outcome: PublishedReadingOutcome?, allowsGap: Bool) -> Bool {
                switch outcome {
                case .available(let block): block.expiresAt > now
                case .unavailable(.missingText): allowsGap
                default: false
                }
            }
            let mainReady: Bool
            switch main {
            case .unavailable(.unavailable): mainReady = arabicFallbackAvailable
            default: mainReady = eligible(main, allowsGap: arabic || arabicFallbackAvailable)
            }
            return (language == "ar" || mainReady)
                && (comparison == nil || eligible(comparison, allowsGap: true))
        }
    }

    struct Demand: Equatable {
        let access: Int
        let generation: Int
        let account: Int
        let revision: Int
        let epoch: Int
        let index: Int
        let origin: String
        let channels: Channels
    }

    struct Layout: Equatable {
        let originRowHeight: Double
        let contentHeight: Double
        let viewportHeight: Double
        let width: Double
        let revision: String
    }

    struct Probe: Identifiable {
        let id = UUID()
        let demand: Demand
        let layout: Layout
        fileprivate let page: ReaderPageResult

        func measured(width: Double, height: Double) -> Measurement {
            Measurement(probeID: id, width: width, height: height)
        }
    }

    struct Measurement {
        fileprivate let probeID: UUID
        fileprivate let width: Double
        fileprivate let height: Double
    }

    private static let maximumViewports = 6.0
    private static let maximumResidentPages = 20
    private var pages: [ReaderPageResult]
    private var admittedRevision: String?

    func needsReflow(for revision: String) -> Bool {
        guard let admittedRevision else { return false }
        return admittedRevision != revision
    }

    struct Reflow: Equatable {
        let revision: String
        let identity: Demand
    }

    init?(_ first: ReaderPageResult) {
        guard first.items.count == 1, let row = first.items.first, row.provider == "layered",
            row.volumeId != nil, row.layeredArabicEdition != nil, row.layeredArabicIndexSHA256 != nil,
            first.paginationVersion == 3, first.contentVersion != nil, first.pageKey != nil, first.page > 0
        else { return nil }
        pages = [first]
    }

    var rows: [ReaderHadith] { pages.flatMap(\.items) }

    func starts(at page: ReaderPageResult) -> Bool {
        pages[0].pageKey == page.pageKey && pages[0].page == page.page
            && pages[0].contentVersion == page.contentVersion && pages[0].items == page.items
    }

    func page(for row: ReaderHadith) -> ReaderPageResult? {
        pages.first { $0.items.first == row }
    }

    private func activePage(leading row: ReaderHadith?) -> ReaderPageResult {
        row.flatMap { page(for: $0) } ?? pages[0]
    }

    func activeIndex(leading row: ReaderHadith?) -> Int {
        activePage(leading: row).page - 1
    }

    func compactPageID(leading row: ReaderHadith?) -> String? {
        pages.count > 1 ? activePage(leading: row).items.first?.internalId : nil
    }

    var firstIndex: Int { pages[0].page - 1 }
    var lastIndex: Int { pages[pages.count - 1].page - 1 }

    func nextIndex(in layout: Layout) -> Int? {
        guard !needsReflow(for: layout.revision), layout.width.isFinite, layout.width > 0,
            layout.viewportHeight.isFinite, layout.viewportHeight > 0,
            layout.originRowHeight.isFinite, layout.originRowHeight > 0,
            layout.contentHeight.isFinite, layout.contentHeight >= layout.originRowHeight,
            layout.contentHeight < Self.maximumViewports * layout.viewportHeight,
            pages.count < Self.maximumResidentPages, let last = pages.last, last.hasMore,
            last.page < last.totalPages
        else { return nil }
        return last.page
    }

    func accepts(_ page: ReaderPageResult) -> Bool {
        pages.count < Self.maximumResidentPages && acceptsNextIdentity(page)
    }

    private func acceptsNextIdentity(_ page: ReaderPageResult) -> Bool {
        guard let last = pages.last, last.hasMore,
            page.page == last.page + 1, page.totalPages == last.totalPages, page.page <= page.totalPages,
            page.contentVersion == last.contentVersion, page.paginationVersion == last.paginationVersion,
            let key = page.pageKey, page.items.count == 1, let row = page.items.first,
            let origin = last.items.first, row.provider == "layered",
            row.collectionSlug == origin.collectionSlug, row.volumeId == origin.volumeId,
            row.layeredArabicEdition == origin.layeredArabicEdition, row.layeredArabicIndexSHA256 != nil,
            !row.arabicText.isEmpty
        else { return false }
        return !pages.contains { $0.pageKey == key || $0.items.first?.internalId == row.internalId }
    }

    func probe(_ page: ReaderPageResult, for demand: Demand, layout: Layout) -> Probe? {
        guard nextIndex(in: layout) == demand.index, accepts(page) else { return nil }
        return Probe(demand: demand, layout: layout, page: page)
    }

    mutating func append(_ probe: Probe, measured: Measurement?, current: Demand?, layout: Layout?) -> Bool {
        guard current == probe.demand, let layout, layout == probe.layout,
            let measured, measured.probeID == probe.id, measured.width == layout.width,
            measured.height.isFinite, measured.height > 0,
            layout.contentHeight + measured.height <= Self.maximumViewports * layout.viewportHeight,
            nextIndex(in: layout) == probe.demand.index,
            accepts(probe.page)
        else { return false }
        admittedRevision = layout.revision
        pages.append(probe.page)
        return true
    }
}

/// Drives the reader: loads the collection outline, pages hadiths by content
/// size through `actions/hadithData:getReaderPage`, prefetches forward, and
/// pulls AI translations for the chosen language through
/// `actions/ai:translateHadith` with graceful quota/sign-in handling.
/// Also owns the reader's personal-data side effects: bookmark/favorite/note
/// toggles and private reading-progress saves (Convex when signed in,
/// SwiftData for guests).
@MainActor
@Observable
final class ReaderModel {
    enum OpeningFailure: Equatable {
        case connection, outline, page, emptyOutline, emptyPage

        func resolving(_ error: Error) -> Self {
            switch (error as? URLError)?.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost: .connection
            default: self
            }
        }
    }

    enum Phase: Equatable {
        case loadingOutline
        case reading
        case failed(OpeningFailure)
    }

    enum TranslationState {
        case loading
        case loaded(ReaderTranslation)
        case failed(TranslationFailure)
    }

    // Configuration
    let collectionSlug: String
    let collectionName: String
    private let convex: ConvexClientWithAuth<String>
    private let isSignedIn: () -> Bool
    private let library: UserLibraryModel?
    /// Volume to open first (continue-reading / saved-item deep links).
    private let entryVolumeId: String?
    /// Hadith number to land on within that volume.
    private let entryHadithNumber: String?
    private let entryPosition: ReadingPosition?
    private let targetSource: ReaderTargetSource
    private let setReadingLanguage: (String) -> Void
    private let currentPreferences: () -> ReaderPreferences
    private let widthClass: ReadingWidthClass
    private var pageStore: ReaderPageContentStore
    private var readerSnapshot: OfflineStore.ReaderSnapshot?
    var isReadingPartialEdition: Bool { readerSnapshot != nil }
    private let localContent: LocalReaderContent?
    var isLocalPreview: Bool { localContent != nil }

    var usesNumericSections: Bool {
        #if DEBUG
        if numericSectionsForUITest { return true }
        #endif
        return layeredSession?.usesNumericSections == true
    }

    var usesSourceBookLabels: Bool { isLocalPreview || usesNumericSections }

    var sourceDivisionKey: String { usesNumericSections ? "Volume" : "Book" }

    var currentSourceBookLabel: String? {
        guard usesSourceBookLabels, let volume = volumes.first(where: { $0.volumeId == selectedVolumeId }) else {
            return nil
        }
        return sourceBookLabel(volume)
    }

    func sourceSectionNumber(_ volume: OutlineVolume) -> Int? {
        guard usesNumericSections, volume.volumeId.hasPrefix("volume-"),
            let number = Int(volume.volumeId.dropFirst("volume-".count)), number > 0
        else { return nil }
        return number
    }

    func sourceBookLabel(_ volume: OutlineVolume) -> String {
        if let number = sourceSectionNumber(volume) { return String(number) }
        return volume.title == "Introduction" ? volume.title : volume.volumeId
    }
    private(set) var localTranslationSources: [String: String] = [:]
#if DEBUG
    var numericSectionsForUITest = false
    var navigationTraceForUITest: ((String) -> Void)?
    var searchForUITest: ((String) -> [EnglishSearchResult])?
    var outlineFetchForUITest: (() async throws -> CollectionOutlineResult)?
    var pageFetchForUITest: ((Int, String, String?) async throws -> ReaderPageResult)?
#endif
    var offlineStore: OfflineStore?
    private var isCuratedCollection: Bool {
        collectionSlug == DevelopmentContent.slug || developmentManifest != nil
            || offlineStore?.isPublishedCollection(collectionSlug) == true
    }
    private var developmentManifest: OfflineManifest?
    private var layeredSession: LayeredReaderSession?
    var reviewedLanding: ReviewedReferenceLanding?
    var installedTopicLanding: InstalledPublisherTopics.Landing?
    var guestPosition: GuestLayeredReadingPosition?
    var dailyTarget: DailyReaderTarget?
    var firstReadingAnchor: ReadingPositionAnchor?
    var savedHadithId: String?
    var savedReferenceProvider: String?
    private var guestPrimaryPinned = true
    private var firstLayeredTarget: LayeredPassageLocation?
    private var layeredLocales = ["ar"]

    private(set) var publishedChoices: [LayeredLocalePage.Coverage] = []
    private(set) var publishedProfile = PublishedReadingProfile()
    private(set) var mainOutcomes: [String: PublishedReadingOutcome] = [:]
    private(set) var comparisonOutcomes: [String: PublishedReadingOutcome] = [:]
    private(set) var fallbackPassages: Set<String> = []
    private var profileKey: String?
    @ObservationIgnored lazy var privateTranslation = LayeredPrivateTranslation(transport: .convex(convex))
    private var matchedSearchSource: (canonical: String, digest: String)?
    private(set) var arabicSearchPassage: String?

    private var readingBinding: LibrarySyncSession?
    private(set) var readingBindingGeneration = 0

    private var readingBindingInitialized = false
    private var hasReboundReadingAccount = false

    private var canResumeEntry: Bool {
        !hasReboundReadingAccount
            || (installedTopicLanding == nil && targetSource != .saved && targetSource != .continueReading)
    }

    private var openPosition: ReadingPosition? { hasReboundReadingAccount ? nil : entryPosition }
    private var openHadithNumber: String? { canResumeEntry ? entryHadithNumber : nil }
    private var openVolumeId: String? {
        canResumeEntry && !(hasReboundReadingAccount && entryPosition != nil) ? entryVolumeId : nil
    }
    private var activeReviewedLanding: ReviewedReferenceLanding? { canResumeEntry ? reviewedLanding : nil }

    func updateReadingBinding(_ binding: LibrarySyncSession?) {
        defer { readingBindingInitialized = true }
        guard binding != readingBinding else {
            configurePublishedProfile(subject: binding?.subject)
            return
        }
        if readingBindingInitialized { hasReboundReadingAccount = true }
        readingBinding = binding
        readingBindingGeneration += 1
        if case .page = pendingTurn?.target { cancelPendingTurn() }
        turnHistory = .init()
        translationGeneration += 1
        translationTask?.cancel()
        publicationDeadlineTask?.cancel()
        clearPublishedBlocks()
        cancelScrollProgress()
        if layeredSession != nil { closeCuratedReading() }
        configurePublishedProfile(subject: binding?.subject)
    }

    func configurePublishedProfile(subject: String?) {
        let key = PublishedReadingProfile.key(
            reference: LibraryEditionGroup.workID(for: collectionSlug), subject: subject)
        if key == profileKey { return }
        profileKey = key
        publishedProfile = .restored(key: key, referenceEdition: collectionSlug)
    }

    private func savePublishedProfile(resetSource: Bool = false, reload: Bool = true) {
        if let key = profileKey, let data = try? JSONEncoder().encode(publishedProfile) {
            UserDefaults.standard.set(data, forKey: key)
        }
        if resetSource {
            matchedSearchSource = nil
            arabicSearchPassage = nil
            layeredSearchRevision += 1
        }
        if reload { scheduleTranslationsForCurrentPage() }
    }

    var publishedComparisonChoices: [LayeredLocalePage.Coverage] {
        let primary = publishedChoices.filter { $0.locale == language }
        let defaultChoice =
            primary.first { $0.isDefault == true }
            ?? (primary.count == 1 && primary.first?.isDefault == nil ? primary.first : nil)
        let preferred = publishedProfile.preferred[language] ?? defaultChoice.map(PublishedLayerChoice.init)
        return publishedChoices.filter { row in
            row.locale != "ar" && (row.locale != language || preferred != PublishedLayerChoice(row))
        }
    }

    func selectPublishedLanguage(_ code: String) {
        if code != language { guestPrimaryPinned = false }
        setReadingLanguage(code)
        setLanguage(code)
    }

    func showsSearchTranslation(_ canonical: String) -> Bool { matchedSearchSource?.canonical == canonical }

    func downloadPublished(locale: String, choice: PublishedLayerChoice?) async throws {
        guard let layeredSession, let offlineStore else { throw PublishedReadingFailure.unavailable }
        let selection = try await layeredSession.downloadSelection(locale: locale, choice: choice)
        try Task.checkCancellation()
        guard self.layeredSession === layeredSession else { throw PublishedReadingFailure.accessUnavailable }
        try await offlineStore.downloadFromReader(selection)
    }

    func preferPublished(_ choice: PublishedLayerChoice?) {
        guestPrimaryPinned = false
        publishedProfile.preferred[language] = choice
        if choice != nil { publishedProfile.allowFallback = false }
        if choice != nil && choice == publishedProfile.comparison { publishedProfile.comparison = nil }
        savePublishedProfile(resetSource: true)
    }

    func comparePublished(_ choice: PublishedLayerChoice?) {
        publishedProfile.comparison = choice
        savePublishedProfile()
    }

    func allowPublishedFallback(_ allowed: Bool) {
        if allowed { guestPrimaryPinned = false }
        publishedProfile.allowFallback = allowed
        savePublishedProfile()
    }

    func reviewedLanding(in destination: LibraryEditionGroup.Edition) async -> ReviewedReferenceLanding? {
        guard let current = layeredSession, let source = positionedHadith(),
            let edition = source.layeredArabicEdition, let record = source.layeredSourceRecordID,
            let store = offlineStore, store.isLayeredCollection(destination.slug),
            referenceEditions.contains(destination)
        else { return nil }
        let address = [
            "kind": "edition", "collectionId": collectionSlug, "editionId": edition.editionId,
            "sourceRecordId": record, "snapshotSHA256": edition.snapshotSHA256,
        ]
        guard let other = try? await store.openLayeredReader(destination.slug, locale: "ar"),
            let target = try? await other.location(target: address),
            layeredSession === current, positionedHadith()?.canonicalId == source.canonicalId,
            !Task.isCancelled
        else { return nil }
        return ReviewedReferenceLanding(
            manifestDigest: await other.referenceDigest, sourceAddress: address,
            canonicalID: target.canonicalId)
    }

    var referenceEditions: [LibraryEditionGroup.Edition] {
        let groups = LibraryEditionGroup.visible(ReaderModels.collections + (offlineStore?.curatedCollections ?? []))
        return groups.first { $0.routeSlugs.contains(collectionSlug) }?.editions ?? []
    }

    @ObservationIgnored private lazy var inlineTranslation = LayeredPrivateTranslation(
        transport: .convex(convex, automatic: true))
    private var settledPassage: ReaderHadith?
    private var openedChoice: Bool?
    @ObservationIgnored private var settleTask: Task<Void, Never>?

    private func observeOpenedPassage(_ row: ReaderHadith?) {
        guard layeredSession != nil else { return }
        guard let row, verticalLanding == nil, currentPageHadiths.contains(row) else {
            clearOpenedTranslation()
            return
        }
        if settledPassage == row {
            resolveSettledPassage()
            return
        }
        clearOpenedTranslation()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self, self.verticalLanding == nil,
                self.currentPageHadiths.contains(row)
            else { return }
            self.settledPassage = row
            self.resolveSettledPassage()
        }
    }

    func openedTranslation(for hadith: ReaderHadith) -> LayeredPrivateTranslation.State {
        guard settledPassage == hadith else { return .closed }
        return inlineTranslation.displayedState
    }

    private func clearOpenedTranslation() {
        settleTask?.cancel()
        settleTask = nil
        settledPassage = nil
        inlineTranslation.close()
    }

    @ObservationIgnored private var openedTranslationVisible = false

    func setOpenedTranslationVisible(_ visible: Bool) {
        openedTranslationVisible = visible
        if visible {
            resolveSettledPassage()
        } else {
            inlineTranslation.close()
        }
    }

    private func resolveSettledPassage() {
        guard installedTopicLanding == nil, openedTranslationVisible, let row = settledPassage,
            let session = layeredSession, translationsSettled,
            currentPageHadiths.contains(row), readingChannels.translation,
            !showsSearchTranslation(row.canonicalId), offersPrivateTranslation(for: row),
            !language.isEmpty, language != "ar", publishedProfile.allowsResolution(for: language),
            !renderedPublisher(for: row.internalId, locale: language),
            case .unavailable(let reason)? = mainOutcomes[row.internalId],
            reason == .missingText || reason == .unavailable,
            currentLibrarySession() == readingBinding
        else { return }
        let locale = language
        let choice = currentPreferences().automaticTranslationChoice
        if inlineTranslation.displayedState != .closed && openedChoice == choice { return }
        openedChoice = choice
        let binding = readingBinding
        let generation = translationGeneration
        let account = readingBindingGeneration
        inlineTranslation.open()
        inlineTranslation.inspect(
            automatic: choice == true,
            readPublisher: { [weak self] digest in
                let block = try await session.readPublished(
                    row, locale: locale, choice: nil, expectedDigest: digest, role: .fallback)
                guard let self, !Task.isCancelled, self.layeredSession === session,
                    self.translationGeneration == generation, self.readingBindingGeneration == account,
                    currentLibrarySession() == binding, self.settledPassage == row,
                    self.language == locale, self.readingChannels.translation,
                    self.currentPageHadiths.contains(row), block.digest == digest,
                    block.expiresAt > Date.now.timeIntervalSince1970 * 1000
                else { return }
                self.applyPublication(
                    .init(main: .available(block), comparison: self.comparisonOutcomes[row.internalId], fallback: true),
                    to: row)
            },
            isCurrent: { [weak self] in
                guard let self else { return false }
                return self.layeredSession === session && self.translationGeneration == generation
                    && self.readingBindingGeneration == account && currentLibrarySession() == binding
                    && self.openedTranslationVisible && self.settledPassage == row
                    && self.currentPageHadiths.contains(row)
                    && self.language == locale && self.readingChannels.translation
                    && self.currentPreferences().automaticTranslationChoice == choice
                    && !self.renderedPublisher(for: row.internalId, locale: locale)
            },
            resolve: {
                guard !(await Self.networkIsOffline()) else { throw PublishedReadingFailure.offline }
                let source = try await session.privateTranslationSource(for: row, locale: locale)
                return .init(
                    source: source, subject: binding?.subject, publisherIsRendered: false,
                    selectedPublisherDigest: nil)
            })
    }

    func offersPrivateTranslation(for hadith: ReaderHadith) -> Bool {
        installedTopicLanding == nil && layeredSession != nil && hadith.provider == "layered"
            && !hadith.arabicText.isEmpty
    }

    func defaultPrivateTranslationLocale() -> String? {
        language == "ar" || language.isEmpty ? nil : language
    }

    func inspectPrivateTranslation(for hadith: ReaderHadith, locale: String, explanation: Bool = false) {
        guard offersPrivateTranslation(for: hadith),
            LayeredPrivateTranslation.locales.contains(locale) || locale == defaultPrivateTranslationLocale(),
            currentPageHadiths.contains(hadith), let session = layeredSession
        else {
            privateTranslation.close()
            return
        }
        let binding = readingBinding
        guard currentLibrarySession() == binding else {
            privateTranslation.requiresSignIn()
            return
        }
        let generation = translationGeneration
        let readingGeneration = readingBindingGeneration
        let key = hadith.internalId
        let publisherDigest = matchedSearchSource.flatMap { $0.canonical == hadith.canonicalId ? $0.digest : nil }
        let comparison = publishedProfile.comparison
        let selectedDigest =
            (locale == language ? publisherDigest : nil) ?? publishedProfile.preferred[locale]?.digest
            ?? (locale != language && comparison?.locale == locale ? comparison?.digest : nil)
        privateTranslation.inspect(
            isCurrent: { [weak self] in
                guard let self else { return false }
                return self.layeredSession === session && self.translationGeneration == generation
                    && self.readingBindingGeneration == readingGeneration && currentLibrarySession() == binding
                    && self.currentPageHadiths.contains(hadith)
            },
            resolve: { [weak self] in
                let source = try await session.privateTranslationSource(
                    for: hadith, locale: locale, explanation: explanation)
                return .init(
                    source: source, subject: binding?.subject,
                    publisherIsRendered: self?.renderedPublisher(for: key, locale: locale, explanation: explanation)
                        == true,
                    selectedPublisherDigest: selectedDigest)
            })
    }

    func generatePrivateTranslation(for hadith: ReaderHadith, locale: String, explanation: Bool = false) {
        if renderedPublisher(for: hadith.internalId, locale: locale, explanation: explanation) {
            inspectPrivateTranslation(for: hadith, locale: locale, explanation: explanation)
        } else {
            privateTranslation.generate()
        }
    }

    private func renderedPublisher(for key: String, locale: String, explanation: Bool = false) -> Bool {
        let now = Date().timeIntervalSince1970 * 1000
        return [mainOutcomes[key], comparisonOutcomes[key]].contains { outcome in
            guard case .available(let block)? = outcome else { return false }
            if explanation { return block.publisherExplanation(for: block.text, locale: locale, now: now) != nil }
            return block.locale == locale && block.expiresAt > now
        }
    }

    func loadLayeredLocales() async {
        guard let session = layeredSession else { return }
        let choices = await session.availableChoices()
        guard !Task.isCancelled, layeredSession === session else { return }
        publishedChoices = choices
        layeredLocales = Array(Set(choices.map(\.locale)).union(["ar"])).sorted()
    }
    var isLayeredReading: Bool { layeredSession != nil }
    private(set) var layeredSearchRevision = 0
    private var publicationReview = ReaderPassageWindow.AccessReview()

    func refreshLayeredAuthorization() {
        guard let session = layeredSession else { return }
        if let scope = installedTopicLanding?.scope {
            if offlineStore?.publisherTopicScope(
                scope.collection, locale: scope.locale, preferredDigest: scope.topicDigest
            ) != scope {
                closeCuratedReading()
            }
            return
        }
        curatedAccessTask?.cancel()
        let ticket = publicationReview.begin()
        let locale = language
        curatedAccessTask = Task { [weak self] in
            defer {
                self?.publicationReview.finish(ticket)
                self?.warmAdjacentVolumes()
            }
            do {
                try await session.refreshAccess(locale: locale) { [weak self] denial in
                    guard let self, !Task.isCancelled, layeredSession === session else { return }
                    if denial == .arabic || denial == .translation, let date = session.recentCaptureDate {
                        offlineStore?.discardRecentLayeredWindow(capturedAt: date)
                    }
                    if denial == .arabic {
                        closeCuratedReading()
                    } else if language == locale {
                        layeredSearchRevision += 1
                    }
                }
                guard let self, !Task.isCancelled, layeredSession === session else { return }
                let displayed = (Array(mainOutcomes.values) + Array(comparisonOutcomes.values)).compactMap {
                    outcome -> PublishedReadingBlock? in
                    if case .available(let block) = outcome { block } else { nil }
                }
                var checked = Set<String>()
                for block in displayed where checked.insert(block.digest).inserted {
                    do { try await session.checkDisplayed(block) } catch
                        where Task.isCancelled || isLayeredNetworkUnavailable(error)
                    { return } catch LayeredContentError.expired {
                        guard !Task.isCancelled, layeredSession === session else { return }
                        if let date = session.recentCaptureDate {
                            offlineStore?.discardRecentLayeredWindow(capturedAt: date)
                        }
                        closeCuratedReading()
                        return
                    } catch {
                        guard !Task.isCancelled, layeredSession === session else { return }
                        if let date = session.recentCaptureDate,
                            error as? PublishedReadingFailure == .accessUnavailable
                        {
                            offlineStore?.discardRecentLayeredWindow(capturedAt: date)
                        }
                        for (key, outcome) in mainOutcomes {
                            if case .available(let current) = outcome, current.digest == block.digest {
                                mainOutcomes[key] = .unavailable(.init(error))
                                fallbackPassages.remove(key)
                                translations[key] = nil
                            }
                        }
                        for (key, outcome) in comparisonOutcomes {
                            if case .available(let current) = outcome, current.digest == block.digest {
                                comparisonOutcomes[key] = .unavailable(.init(error))
                            }
                        }
                    }
                }
            } catch  where Task.isCancelled || isLayeredNetworkUnavailable(error) {
                return
            } catch {
                guard let self, layeredSession === session else { return }
                closeCuratedReading()
            }
        }
    }

    func loadLayeredVolumeTitle(_ volumeId: String, cachedOnly: Bool = false) async {
        guard let session = layeredSession,
            volumes.first(where: { $0.volumeId == volumeId })?.title == "",
            let title = try? await session.volumeTitle(volumeId, cachedOnly: cachedOnly),
            !Task.isCancelled, layeredSession === session,
            let index = volumes.firstIndex(where: { $0.volumeId == volumeId })
        else { return }
        let volume = volumes[index]
        volumes[index] = OutlineVolume(
            volumeId: volumeId, title: title, hadithCount: volume.hadithCount, chapters: volume.chapters)
    }

    func displayedTranslation(for row: ReaderHadith?) -> PublishedReadingBlock? {
        guard let row, case .available(let block)? = mainOutcomes[row.internalId],
            block.locale == language, block.expiresAt > Date.now.timeIntervalSince1970 * 1000
        else { return nil }
        return block
    }

    func chapterTitles(volume: String, digest: String) async -> [String: String] {
        guard let session = layeredSession else { return [:] }
        let titles = await session.chapterTitles(volume: volume, digest: digest)
        return session === layeredSession ? titles : [:]
    }

    func loadLayeredContents(_ volumeId: String) async {
        guard let session = layeredSession, let volume = volumes.first(where: { $0.volumeId == volumeId }),
            volume.chapters == nil
        else { return }
        do {
            let chapters = try await session.contents(volume: volumeId)
            guard !Task.isCancelled, layeredSession === session,
                let index = volumes.firstIndex(where: { $0.volumeId == volumeId })
            else { return }
            volumes[index] = OutlineVolume(
                volumeId: volume.volumeId, title: volumes[index].title, hadithCount: volume.hadithCount,
                chapters: chapters
            )
        } catch {
            // The volume can still open at its first passage when section loading fails.
        }
    }
    var publishedTranslationLocales: [String]? {
        if let localContent { return localContent.translationLocales }
        if layeredSession != nil { return Array(Set(layeredLocales + LayeredPrivateTranslation.locales)).sorted() }
        guard developmentManifest?.offlineAccessUntil == nil else { return nil }
        return developmentManifest?.locales?.map(\.locale)
    }
    var analytics: UsageStatistics?
    private var measurement = ReaderMeasurement()
    private var usedOfflineForEntry = false
    func beginMeasurement() {
        emitMeasurement(measurement.begin(guest: !isSignedIn(), restoration: openPosition != nil, notification: targetSource == .notification))
    }
    private func emitMeasurement(_ facts: [AnalyticsMetric]) { for fact in facts { analytics?.record(fact) } }
    private func readable(_ hadith: ReaderHadith) -> Bool {
        let channels = readingChannels
        if channels.arabic, !hadith.arabicText.isEmpty { return true }
        guard channels.translation else { return false }
        if case .loaded(let translation) = translations[hadith.internalId], !translation.translation.isEmpty {
            return true
        }
        if curatedTranslations[hadith.internalId]?.translation != nil
            || curatedGeneration[hadith.internalId]?.result != nil
        {
            return true
        }
        return language == "en" && !(hadith.englishText ?? "").isEmpty
    }
    func observeVisibleContent(hadiths: [ReaderHadith], frames: [String: ReaderAnchorFrame], viewport: Double) {
        if layeredSession != nil, hadiths.map(\.internalId) == currentPageHadiths.map(\.internalId) {
            let visible = hadiths.first { row in
                guard let frame = frames[row.internalId] else { return false }
                return frame.minY < viewport && frame.minY + frame.height > 0
            }
            observeOpenedPassage(visible)
        }
        guard verticalLanding == nil, hadiths.contains(where: { hadith in
            guard let frame = frames[hadith.internalId] else { return false }
            return frame.minY < viewport && frame.minY + frame.height > 0 && readable(hadith)
        }) else { return }
        let wasRendered = measurement.rendered
        emitMeasurement(measurement.visible(offline: usedOfflineForEntry))
        if !wasRendered, measurement.rendered { analytics?.firstReaderSucceeded() }
    }
    func inspectInitialTarget(hadiths: [ReaderHadith], frames: [String: ReaderAnchorFrame], viewport: Double) {
        let expected = openPosition?.anchor.providerHadithId ?? (targetSource == .notification ? openHadithNumber : nil)
        let desired = openPosition?.normalizedOffset ?? 0
        var exact = false
        if let hadith = hadiths.first(where: { $0.providerHadithId == expected }),
           let frame = (desired == 0 ? frames["chapter." + hadith.internalId] : nil) ?? frames[hadith.internalId] {
            exact = frame.minY < viewport && frame.minY + frame.height > 0 && abs(frame.minY + desired * frame.height) <= 8
        }
        emitMeasurement(measurement.settleTarget(exact: exact)); analytics?.flush()
    }
    func endMeasurement() { emitMeasurement(measurement.close()); analytics?.flush() }
    var offlineLocale: String?
    /// Base URL for the pool-independent reachability probe. When set, the
    /// reader checks it before issuing Convex calls so a stalled network
    /// serves the dump (or fails fast) instead of risking a wedged pool.
    var offlineProbeBaseURL: URL?

    // Reading state
    private(set) var phase: Phase = .loadingOutline {
        didSet { if case .failed = phase { emitMeasurement(measurement.failure()) } }
    }
    private(set) var volumes: [OutlineVolume] = []
    private(set) var pages: [ReaderPageResult] = []
    private(set) var selectedVolumeId: String? {
        didSet { if oldValue != selectedVolumeId { endViewportInteractions() } }
    }
    private(set) var isLoadingPage = false
    var pageIndex = 0 {
        didSet {
            guard oldValue != pageIndex else { return }
            retainedRenderedContext = nil
            endViewportInteractions()
            restoreCachedNeighbors()
            requestRecentLanding(for: pageIndex)
            trimPageSlots()
            lastCapturedAnchor = nil
            lastCapturedNormalizedOffset = nil
            prefetchForwardIfNeeded()
            loadCurrentPageIfNeeded()
            if layeredSession != nil { warmAdjacentVolumes() }
            scheduleTranslationsForCurrentPage()
            saveCurrentProgress()
        }
    }

    // Chrome & sheets
    var chromeVisible = true
    var speechPassage: String?
    var speechHighlight: String?

    // Translation state, keyed by hadith internal id.
    private(set) var translations: [String: TranslationState] = [:]
    private(set) var curatedTranslations: [String: CuratedTranslationState] = [:]
    private(set) var curatedGeneration: [String: CuratedGenerationUpdate] = [:]
    private(set) var startingCuratedGeneration: Set<String> = []
    private var curatedJobIds: [String: String] = [:]
    private(set) var translationAllowances: [String: TranslationAllowance] = [:]
    private var generationTasks: [String: Task<Void, Never>] = [:]
    private var generationRequestEpoch = 0
    private(set) var language: String

    private var outlineTask: Task<Void, Never>?
    private var curatedAccessDeadlineTask: Task<Void, Never>?
    private var curatedAccessTask: Task<Void, Never>?
    private var pageTask: Task<Void, Never>?
    private var warmingTask: Task<Void, Never>?
    private var warmingGeneration = 0
    private var preparedPublications: [PreparedNeighbor] = []
    private(set) var pageGeneration = 0
    private(set) var navigationRevision = 0
    private enum PageLoadOperation {
        case page(Int, String, String?)
        case edge(String, VolumeEdge)
    }
    private var pageLoadOperation: PageLoadOperation?
    enum JumpPageSource: Equatable {
        case live(contentVersion: String?, paginationVersion: Double?)
        case offline(contentVersion: String)
    }
    struct JumpPageCount: Equatable {
        let count: Int
        let source: JumpPageSource
    }
    struct JumpDestination: Equatable {
        let volumeId: String
        let pageIndex: Int
        let pageCount: JumpPageCount
    }
    enum TurnTarget {
        case page(String, Int)
        case volumeEdge(String, VolumeEdge)
        case jump(JumpDestination)
    }
    typealias TurnPresentation = (RenderedPageContext, @escaping () -> Bool, @escaping () -> Void) -> Void
    struct PendingTurn {
        enum Status { case loading, presenting, failed }
        let id: UUID
        let target: TurnTarget
        var status: Status
    }
    private(set) var pendingTurn: PendingTurn?
    private var pendingTurnTask: Task<Void, Never>?
    @ObservationIgnored private var pendingTurnPresentation: TurnPresentation?

    func knownPageCountForJump(volumeId: String) -> JumpPageCount? {
        guard volumes.contains(where: { $0.volumeId == volumeId }) else { return nil }
        let current = pages.indices.contains(pageIndex) ? pages[pageIndex] : nil
        if let current, !current.isPlaceholder, isLegacyPage(current) {
            return nil
        }
        let page = selectedVolumeId == volumeId && current?.isPlaceholder == false
            ? current
            : pageStore.peek(collection: collectionSlug, volume: volumeId, index: 0)
                ?? pageStore.peekLast(collection: collectionSlug, volume: volumeId)
        guard let page, !isLegacyPage(page), pageStore.isCompatible(page, collection: collectionSlug) else { return nil }
        return livePageCountForJump(page)
    }

    func pageCountForJump(volumeId: String) async throws -> JumpPageCount {
        if let known = knownPageCountForJump(volumeId: volumeId) { return known }
        guard volumes.contains(where: { $0.volumeId == volumeId }) else { throw OfflineFetchTimeout.timedOut }
        let revision = navigationRevision
        let current = pages.indices.contains(pageIndex) ? pages[pageIndex] : nil
        if let current, !current.isPlaceholder, isLegacyPage(current) {
            guard let count = offlinePageCountForJump(volumeId: volumeId) else { throw OfflineFetchTimeout.timedOut }
            return count
        }
        do {
            let page = try await fetchTurnPage(0, volumeId: volumeId)
            try Task.checkCancellation()
            guard revision == navigationRevision else { throw CancellationError() }
            guard let count = livePageCountForJump(page) else { throw OfflineFetchTimeout.timedOut }
            return count
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            guard revision == navigationRevision else { throw CancellationError() }
            guard let count = offlinePageCountForJump(volumeId: volumeId) else { throw error }
            return count
        }
    }

    private func livePageCountForJump(_ page: ReaderPageResult) -> JumpPageCount? {
        guard !page.items.isEmpty, page.page > 0, page.page <= page.totalPages, !isLegacyPage(page) else { return nil }
        return JumpPageCount(count: page.totalPages,
            source: .live(contentVersion: page.contentVersion, paginationVersion: page.paginationVersion))
    }

    private var offlineVersion: String? {
        readerSnapshot?.version ?? offlineStore?.registry.record(for: collectionSlug).activeBase
    }

    private func offlinePageCountForJump(volumeId: String) -> JumpPageCount? {
        guard let version = offlineVersion,
              let page = offlinePayload(0, volumeId: volumeId, jumpToHadithNumber: nil),
              !page.items.isEmpty, page.totalPages > 0 else { return nil }
        return JumpPageCount(count: page.totalPages, source: .offline(contentVersion: version))
    }

    func jumpToPage(_ destination: JumpDestination) {
        if destination.volumeId == selectedVolumeId, destination.pageIndex == activePageIndex { return }
        if destination.volumeId == selectedVolumeId, destination.pageIndex == pageIndex {
            requestTurn(.page(destination.volumeId, pageIndex))
            return
        }
        requestTurn(.jump(destination))
    }

    func cancelPendingTurn() {
        navigationRevision += 1
        pendingTurnTask?.cancel()
        pendingTurnTask = nil
        pendingTurn = nil
        pendingTurnPresentation = nil
    }

    func retryPendingTurn() {
        guard let pending = pendingTurn, pending.status == .failed else { return }
        if case let .jump(destination) = pending.target {
            let id = pending.id
            pendingTurn?.status = .loading
            pendingTurnTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let refreshed = try await self.refreshedJumpDestination(destination)
                    guard self.pendingTurn?.id == id, !Task.isCancelled else { return }
                    self.requestTurn(.jump(refreshed))
                } catch {
                    guard self.pendingTurn?.id == id, !Task.isCancelled else { return }
                    self.pendingTurn?.status = .failed
                    self.pendingTurnTask = nil
                }
            }
            return
        }
        requestTurn(pending.target)
    }

    private func refreshedJumpDestination(_ destination: JumpDestination) async throws -> JumpDestination {
        let count: JumpPageCount
        switch destination.pageCount.source {
        case .live:
            let page = try await fetchTurnPage(destination.pageIndex, volumeId: destination.volumeId)
            guard let refreshed = livePageCountForJump(page), page.page == destination.pageIndex + 1 else {
                throw OfflineFetchTimeout.timedOut
            }
            count = refreshed
        case .offline:
            guard let refreshed = offlinePageCountForJump(volumeId: destination.volumeId),
                  destination.pageIndex < refreshed.count else { throw OfflineFetchTimeout.timedOut }
            count = refreshed
        }
        return JumpDestination(volumeId: destination.volumeId, pageIndex: destination.pageIndex, pageCount: count)
    }

    func requestTurn(_ target: TurnTarget, onCommit: (() -> Void)? = nil, presentation: TurnPresentation? = nil) {
        cancelPendingTurn()
        if case .page(let volume, let index) = target, volume == selectedVolumeId,
            pages.indices.contains(index), !pages[index].isPlaceholder,
            pageStore.isCompatible(pages[index], collection: collectionSlug)
        {
            if index == pageIndex, activePageIndex != pageIndex {
                turnHistory = .init()
                saveCurrentProgress()
                lastStableAnchor = nil
                recentPositions.removeAll { $0.volumeId == volume && $0.pageIndex == index }
                requestHeaderLanding(for: index)
                return
            }
            guard commitWindowTurn(target, page: pages[index]) else { return }
            pageIndex = index
            onCommit?()
            return
        }
        let id = UUID()
        pendingTurnPresentation = presentation
        pendingTurn = PendingTurn(id: id, target: target, status: .loading)
        pendingTurnTask = Task { [weak self] in
            await self?.resolveTurn(target, id: id, onCommit: onCommit)
        }
    }

    private func resolveTurn(_ target: TurnTarget, id: UUID, onCommit: (() -> Void)?) async {
        let back = previousGroup
        let scope = turnScope
        do {
            let volume: String
            let index: Int
            let result: ReaderPageResult
            switch target {
            case let .page(v, i):
                volume = v
                if v == selectedVolumeId, pages.indices.contains(pageIndex),
                   isLegacyPage(pages[pageIndex]), !pages[pageIndex].isPlaceholder {
                    guard let offline = offlinePayload(i, volumeId: v, jumpToHadithNumber: nil) else {
                        throw OfflineFetchTimeout.timedOut
                    }
                    result = offline
                } else {
                    result = try await fetchTurnPage(i, volumeId: v)
                }
                index = max(0, result.page - 1)
            case let .volumeEdge(v, edge):
                volume = v
                do {
                    let first: ReaderPageResult
                    if edge == .last, let cached = pageStore.peekLast(collection: collectionSlug, volume: v) {
                        first = cached
                    } else {
                        first = try await fetchTurnPage(0, volumeId: v)
                    }
                    let requested = edge == .first ? 0 : max(0, first.totalPages - 1)
                    result = requested == 0 || first.page == requested + 1 ? first : try await fetchTurnPage(requested, volumeId: v)
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    guard let first = offlinePayload(0, volumeId: v, jumpToHadithNumber: nil) else { throw error }
                    let requested = edge == .first ? 0 : max(0, first.totalPages - 1)
                    guard let offline = offlinePayload(requested, volumeId: v, jumpToHadithNumber: nil) else { throw error }
                    result = offline
                }
                index = max(0, result.page - 1)
            case let .jump(destination):
                volume = destination.volumeId
                index = destination.pageIndex
                guard volumes.contains(where: { $0.volumeId == volume }),
                      index >= 0, index < destination.pageCount.count else { throw OfflineFetchTimeout.timedOut }
                switch destination.pageCount.source {
                case .live:
                    result = try await fetchTurnPage(index, volumeId: volume)
                    guard livePageCountForJump(result) == destination.pageCount else { throw OfflineFetchTimeout.timedOut }
                case let .offline(version):
                    guard offlineVersion == version,
                          let page = offlinePayload(index, volumeId: volume, jumpToHadithNumber: nil),
                          page.totalPages == destination.pageCount.count else { throw OfflineFetchTimeout.timedOut }
                    result = page
                }
                guard result.page == index + 1, !result.items.isEmpty else { throw OfflineFetchTimeout.timedOut }
            }
            guard pendingTurn?.id == id, !Task.isCancelled else { return }
            if let presentation = pendingTurnPresentation,
                let context = renderedPage(volumeId: volume, index: index, payload: result),
                let origin = renderedCurrentPage()?.id
            {
                let revision = navigationRevision
                let generation = pageGeneration
                let storeGeneration = pageStore.contextVersion
                pendingTurn?.status = .presenting
                let cancel = { [weak self] in
                    if self?.pendingTurn?.id == id { self?.cancelPendingTurn() }
                }
                presentation(
                    context,
                    { [weak self] in
                        guard let self, self.pendingTurn?.id == id,
                            self.navigationRevision == revision, self.pageGeneration == generation,
                            self.pageStore.contextVersion == storeGeneration,
                            self.renderedCurrentPage()?.id == origin, self.turnScope == scope
                        else {
                            cancel()
                            return false
                        }
                        return self.finishResolvedTurn(
                            target, id: id, volume: volume, index: index,
                            result: result, back: back, scope: scope, onCommit: onCommit)
                    }, cancel)
            } else {
                _ = finishResolvedTurn(
                    target, id: id, volume: volume, index: index,
                    result: result, back: back, scope: scope, onCommit: onCommit)
            }
        } catch {
            guard pendingTurn?.id == id, !Task.isCancelled else { return }
            pendingTurn?.status = .failed
            pendingTurnTask = nil
            pendingTurnPresentation = nil
        }
    }

    private func finishResolvedTurn(
        _ target: TurnTarget, id: UUID, volume: String, index: Int,
        result: ReaderPageResult, back: ReaderPassageWindow.TurnHistory.Start?,
        scope: ReaderPassageWindow.TurnHistory.Scope, onCommit: (() -> Void)?
    ) -> Bool {
        guard pendingTurn?.id == id else { return false }
        if case .page(_, let requested) = target, let back, requested == back.index,
            scope != turnScope || back != previousGroup
        {
            cancelPendingTurn()
            return false
        }
        guard commitWindowTurn(target, page: result) else {
            cancelPendingTurn()
            return false
        }
        saveCurrentProgress()
        // An older foreground prefetch must not publish over this committed turn.
        pageGeneration += 1
        pageTask?.cancel()
        pageTask = nil
        pageLoadOperation = nil
        isLoadingPage = false
        if selectedVolumeId != volume {
            resetReading(preservingPendingTurn: true)
            selectedVolumeId = volume
            landingHadithNumber = nil
            restoredPosition = nil
        }
        if isLegacyPage(result) {
            pages = pages.map { _ in emptyPage() }
        }
        while pages.count < index { pages.append(emptyPage()) }
        if pages.indices.contains(index) { pages[index] = result } else { pages.append(result) }
        let limit = max(index + 1, result.totalPages)
        if pages.count > limit { pages.removeSubrange(limit...) }
        phase = .reading
        pageIndex = index
        if case .jump = target {
            recentPositions.removeAll { $0.volumeId == volume && $0.pageIndex == index }
            requestHeaderLanding(for: index)
        } else {
            requestRecentLanding(for: index)
        }
        scheduleTranslationsForCurrentPage()
        saveCurrentProgress()
        trimPageSlots()
        if !isLegacyPage(result) { warmAdjacentVolumes() }
        let committed = pendingTurn?.id == id
        if committed {
            pendingTurn = nil
            pendingTurnTask = nil
            pendingTurnPresentation = nil
        }
        prefetchForwardIfNeeded()
        if committed {
            #if DEBUG
            navigationTraceForUITest?("turn-commit")
            #endif
            onCommit?()
        }
        return committed
    }

    private func fetchTurnPage(_ index: Int, volumeId: String) async throws -> ReaderPageResult {
#if DEBUG
        if Self.forceOfflineReader { throw OfflineFetchTimeout.timedOut }
#endif
        let request = ReaderPageContentStore.Request(collection: collectionSlug, volume: volumeId, index: index)
        if let cached = pageStore.cachedRequest(request) { return cached }
        if await backendUnreachable() { throw OfflineFetchTimeout.timedOut }
        return try await fetchReaderPage(index, volumeId: volumeId)
    }
    private var translationTask: Task<Void, Never>?
    private var publicationTask: Task<Void, Never>?
    private var publicationDeadlineTask: Task<Void, Never>?
    private var translationGeneration = 0
    @ObservationIgnored private var scrollProgressTask: Task<Void, Never>?
    @ObservationIgnored private var pendingScrollSave: (scope: UUID, updatedAt: Double)?
    @ObservationIgnored private var lastViewportMotionUptime = -Double.infinity
    @ObservationIgnored private var activeViewportIDs: Set<UUID> = []
    private var lastPositionUpdatedAt = 0.0
    private var lastCapturedAnchor: String?
    private var lastCapturedNormalizedOffset: Double?
    private var lastStableAnchor: ReaderHadith?
    private var lastStableRawPageOffset: Double = 0
    private var lastStableNormalizedOffset: Double = 0
    private(set) var restoredPosition: ReadingPosition?

    /// The reading location is the settled leading hadith, not the first
    /// row on a page. Reader-menu actions must use the same anchor that R1
    /// persists for Continue Reading.
    func positionedHadith() -> ReaderHadith? {
        let page = currentPageHadiths
        if let stable = lastStableAnchor,
           page.contains(where: { $0.internalId == stable.internalId }) {
            return stable
        }
        let target = restoredPosition?.anchor.providerHadithId ?? landingHadithNumber
        if isDailyLandingNumber(target) {
            return page.first(where: matchesDailyLanding) ?? page.first
        }
        return page.first(where: { $0.providerHadithId == target }) ?? page.first
    }
    private(set) var landingHadithNumber: String?
    /// The single state owner for vertical landing. It persists until the
    /// matching rendered page acknowledges the command.
    private(set) var verticalLanding: ReaderVerticalLandingRequest?
    private var nextVerticalLandingToken = 0
    @ObservationIgnored private var recentPositions: [RecentPagePosition] = []
    private(set) var recentSessionGeneration = 0
    @ObservationIgnored private var recentPositionToken = 0
    @ObservationIgnored private var recentLayout: (layout: ReadingLayout, signature: String)?

    private struct RecentPagePosition {
        let volumeId: String
        let pageIndex: Int
        let pageKey: String?
        let contentVersion: String?
        let paginationVersion: Double?
        let itemIDs: [String]
        let position: ReadingPosition?
        let request: ReaderVerticalLandingRequest

        func matches(_ page: ReaderPageResult, volume: String, index: Int) -> Bool {
            volumeId == volume && pageIndex == index && pageKey == page.pageKey
                && contentVersion == page.contentVersion && paginationVersion == page.paginationVersion
                && itemIDs == page.items.map(\.internalId)
        }
    }

    struct RenderedPageContext: Identifiable {
        let volume: OutlineVolume
        let volumeNumber: Int?
        let index: Int
        let payload: ReaderPageResult
        let range: (first: String, last: String)?
        let landing: ReaderVerticalLandingRequest?
        let generation: Int
        let storeGeneration: Int
        func rebased(generation: Int, storeGeneration: Int) -> RenderedPageContext {
            RenderedPageContext(volume: volume, volumeNumber: volumeNumber, index: index, payload: payload,
                range: range, landing: landing, generation: generation, storeGeneration: storeGeneration)
        }

        var id: String {
            [volume.volumeId, String(index), payload.pageKey ?? "legacy", payload.contentVersion ?? "legacy",
             String(describing: payload.paginationVersion), payload.items.map(\.internalId).joined(separator: "|")].joined(separator: ":")
        }
    }

    private(set) var preparedPageRevision = 0
    // Keep the preview's header metadata stable for this page visit; navigation clears it.
    private var retainedRenderedContext: RenderedPageContext?

    func renderedPage(volumeId: String, index: Int, payload: ReaderPageResult) -> RenderedPageContext? {
        guard let volumeIndex = volumes.firstIndex(where: { $0.volumeId == volumeId }), !payload.isPlaceholder else { return nil }
        let recent = recentPositions.last { $0.matches(payload, volume: volumeId, index: index) }?.request
        let landing = volumeId == selectedVolumeId && index == pageIndex ? verticalLanding : recent ??
            ReaderVerticalLandingRequest(id: 0, page: .init(volumeId: volumeId, pageIndex: index), landing: .header)
        let retainedRange = volumeId == selectedVolumeId && ReaderVolumeRange.isFullyCached(pages: pages)
            ? ReaderVolumeRange.endpointIDs(pages: pages) : nil
        let knownRange =
            pageStore.isCompatible(payload, collection: collectionSlug) && !isLegacyPage(payload)
            ? pageStore.knownRange(collection: collectionSlug, volume: volumeId) : nil
        return RenderedPageContext(volume: volumes[volumeIndex], volumeNumber: volumeIndex + 1,
            index: index, payload: payload, range: knownRange ?? retainedRange,
            landing: landing, generation: pageGeneration, storeGeneration: pageStore.contextVersion)
    }

    func renderedCurrentPage() -> RenderedPageContext? {
        guard let volume = selectedVolumeId, pages.indices.contains(pageIndex) else { return nil }
        let current = renderedPage(volumeId: volume, index: pageIndex, payload: pages[pageIndex])
        if let retained = retainedRenderedContext, let current, retained.id == current.id {
            guard retained.volume.title.isEmpty, !current.volume.title.isEmpty else { return retained }
            return RenderedPageContext(
                volume: current.volume, volumeNumber: retained.volumeNumber, index: retained.index,
                payload: retained.payload, range: retained.range, landing: retained.landing,
                generation: retained.generation, storeGeneration: retained.storeGeneration)
        }
        return current
    }

    func renderedNeighbor(_ turn: ReaderPageTurn) -> RenderedPageContext? {
        _ = preparedPageRevision
        guard let volume = selectedVolumeId else { return nil }
        let index = turn == .next ? nextTurnIndex : previousTurnIndex
        if (turn == .next ? hasNextPage : hasPreviousPage) {
            guard index != pageIndex, let page = preparedPayload(volume: volume, index: index) else { return nil }
            if let window = activeWindow {
                let expected = turn == .previous ? previousGroup : turnHistory.following(from: window, in: turnScope)
                if let expected, expected.index == index,
                    ReaderPassageWindow.TurnHistory.Start(page) != expected
                {
                    return nil
                }
            }
            return renderedPage(volumeId: volume, index: index, payload: page)
        }
        guard let neighbor = turn == .next ? nextVolume : previousVolume else { return nil }
        let page = turn == .next
            ? pageStore.peek(collection: collectionSlug, volume: neighbor.volumeId, index: 0)
            : pageStore.peekLast(collection: collectionSlug, volume: neighbor.volumeId)
        guard let page else { return nil }
        return renderedPage(volumeId: neighbor.volumeId, index: max(0, page.page - 1), payload: page)
    }

    private func preparedPayload(volume: String, index: Int) -> ReaderPageResult? {
        if selectedVolumeId == volume, pages.indices.contains(index), !pages[index].isPlaceholder,
            pageStore.isCompatible(pages[index], collection: collectionSlug)
        {
            return pages[index]
        }
        guard let cached = pageStore.peek(collection: collectionSlug, volume: volume, index: index),
            pageStore.isCompatible(cached, collection: collectionSlug)
        else { return nil }
        return cached
    }

    func isCommitted(_ context: RenderedPageContext) -> Bool {
        guard selectedVolumeId == context.volume.volumeId, pageIndex == context.index,
              pages.indices.contains(pageIndex), let current = renderedCurrentPage() else { return false }
        return current.id == context.id
    }

    @discardableResult
    func commitRenderedPage(_ context: RenderedPageContext) -> Bool {
        guard context.generation == pageGeneration, context.storeGeneration == pageStore.contextVersion else { return false }
        if context.volume.volumeId == selectedVolumeId {
            guard activeWindow == nil || context.index == previousTurnIndex || context.index == nextTurnIndex,
                let page = preparedPayload(volume: context.volume.volumeId, index: context.index),
                page.items == context.payload.items,
                renderedPage(volumeId: context.volume.volumeId, index: context.index, payload: page)?.id == context.id
            else { return false }
            while pages.count <= context.index { pages.append(emptyPage()) }
            pages[context.index] = page
            requestTurn(.page(context.volume.volumeId, context.index))
            guard pendingTurn == nil, isCommitted(context), pages[pageIndex].items == context.payload.items else {
                return false
            }
            verticalLanding = context.landing
            retainedRenderedContext = context.rebased(generation: pageGeneration, storeGeneration: pageStore.contextVersion)
            return true
        }
        guard let cached = pageStore.peek(collection: collectionSlug, volume: context.volume.volumeId, index: context.index),
              renderedPage(volumeId: context.volume.volumeId, index: context.index, payload: cached)?.id == context.id else { return false }
        cancelPendingTurn()
        saveCurrentProgress()
        resetReading()
        selectedVolumeId = context.volume.volumeId
        landingHadithNumber = nil
        restoredPosition = nil
        pages = (0..<context.index).map { _ in emptyPage() } + [context.payload]
        phase = .reading
        pageIndex = context.index
        verticalLanding = context.landing
        retainedRenderedContext = context.rebased(generation: pageGeneration, storeGeneration: pageStore.contextVersion)
        trimPageSlots()
        scheduleTranslationsForCurrentPage()
        saveCurrentProgress()
        warmAdjacentVolumes()
        prefetchForwardIfNeeded()
        return true
    }

    private func recentPosition(for index: Int) -> RecentPagePosition? {
        guard let volume = selectedVolumeId, pages.indices.contains(index) else { return nil }
        return recentPositions.last { $0.matches(pages[index], volume: volume, index: index) }
    }

    func landingForPage(_ index: Int) -> ReaderVerticalLandingRequest? {
        if index == pageIndex { return verticalLanding }
        if let recent = recentPosition(for: index) { return recent.request }
        return ReaderVerticalLandingRequest(id: 0,
            page: .init(volumeId: selectedVolumeId ?? "", pageIndex: index), landing: .header)
    }

    var knownVolumeRange: (first: String, last: String)? {
        guard let volume = selectedVolumeId else { return nil }
        return pageStore.knownRange(collection: collectionSlug, volume: volume)
    }

    func recentLandingForPage(_ index: Int) -> ReaderVerticalLandingRequest? {
        recentPosition(for: index)?.request
    }

    func clearRecentPositions(restartLoading: Bool = false) {
        turnHistory = .init()
        retainedRenderedContext = nil
        cancelPendingTurn()
        let resumeLoad = restartLoading && isLoadingPage ? pageLoadOperation : nil
        cancelAdjacentWarming()
        pageStore.clear()
        if restartLoading { pageStore.beginReading() }
        pageGeneration += 1
        pageTask?.cancel()
        isLoadingPage = false
        recentSessionGeneration += 1
        recentPositions.removeAll()
        if let landing = verticalLanding, landing.sessionGeneration != nil {
            requestHeaderLanding(for: pageIndex)
        }
        pageLoadOperation = nil
        if let resumeLoad {
            pageTask = Task {
                switch resumeLoad {
                case .page(let index, let volume, let target): await loadPage(index, volumeId: volume, jumpToHadithNumber: target)
                case .edge(let volume, let edge): await loadVolumeEdge(volume, edge: edge)
                }
            }
        }
    }

    private func requestRecentLanding(for index: Int) {
        if let recent = recentPosition(for: index) {
            verticalLanding = recent.request
        } else {
            requestHeaderLanding(for: index)
        }
    }

    func restorePositionAfterViewportResize() -> Bool {
        guard verticalLanding == nil else { return false }
        if activePageIndex != pageIndex {
            reanchorAfterLayoutChange()
            return verticalLanding != nil
        }
        guard let recent = recentPosition(for: pageIndex) else { return false }
        verticalLanding = recent.request
        return true
    }

    private func rememberPosition(anchor: ReaderHadith, page: ReaderPageResult, normalizedOffset: Double, atHeader: Bool, viewport: ReaderViewportSnapshot?) {
        guard let volume = selectedVolumeId else { return }
        recentPositionToken -= 1
        let layout = readingLayout(page.paginationVersion ?? 1)
        if recentLayout?.layout != layout { recentLayout = (layout, layout.signature) }
        let routeAnchor =
            anchor.layeredLegacyAnchor
            ?? (anchor.provider == "layered"
                ? nil
                : ReadingPositionAnchor(
                    provider: anchor.provider, collectionSlug: anchor.collectionSlug,
                    providerHadithId: anchor.providerHadithId
                ))
        let position = routeAnchor.map {
            ReadingPosition(
                anchor: $0, contentVersion: page.contentVersion ?? "legacy", volumeId: volume,
                chapterId: anchor.chapterId,
                pageKey: page.pageKey ?? "legacy", displayPageIndex: Double(max(1, page.page)),
                rawPageOffset: 0, normalizedOffset: normalizedOffset, layoutSignature: recentLayout!.signature,
                updatedAt: 0
            )
        }
        let index = activeWindow == nil ? pageIndex : page.page - 1
        recentPositions.removeAll { $0.volumeId == volume && $0.pageIndex == index }
        recentPositions.append(
            RecentPagePosition(
                volumeId: volume, pageIndex: index,
                pageKey: page.pageKey, contentVersion: page.contentVersion, paginationVersion: page.paginationVersion,
                itemIDs: page.items.map(\.internalId), position: position,
                request: ReaderVerticalLandingRequest(
                    id: recentPositionToken,
                    page: .init(volumeId: volume, pageIndex: index),
                    landing: atHeader
                        ? .header
                        : .semantic(providerHadithId: anchor.providerHadithId, normalizedOffset: normalizedOffset),
                    viewport: index == pageIndex ? viewport : nil, sessionGeneration: recentSessionGeneration)))
        if recentPositions.count > 32 { recentPositions.removeFirst(recentPositions.count - 32) }
    }

    init(
        convex: ConvexClientWithAuth<String>,
        collectionSlug: String,
        collectionName: String,
        language: String,
        isSignedIn: @escaping () -> Bool,
        library: UserLibraryModel? = nil,
        openVolumeId: String? = nil,
        openHadithNumber: String? = nil,
        openPosition: ReadingPosition? = nil,
        targetSource: ReaderTargetSource = .collection,
        currentPreferences: @escaping () -> ReaderPreferences = { ReaderPreferences() },
        setReadingLanguage: @escaping (String) -> Void = { _ in },
        widthClass: ReadingWidthClass = .compact,
        pageStore: ReaderPageContentStore? = nil,
        localContent: LocalReaderContent? = nil
    ) {
        self.convex = convex
        self.collectionSlug = collectionSlug
        self.collectionName = collectionName
        self.language = language
        self.isSignedIn = localContent == nil ? isSignedIn : { false }
        self.library = localContent == nil ? library : nil
        self.entryVolumeId = openVolumeId
        self.entryHadithNumber = openHadithNumber
        self.entryPosition = openPosition
        self.targetSource = targetSource
        self.currentPreferences = currentPreferences
        self.setReadingLanguage = setReadingLanguage
        self.widthClass = widthClass
        self.localContent = localContent
        self.pageStore = localContent?.pages ?? pageStore ?? ReaderPageContentStore(convex: convex)
        self.pageStore.beginReading()
    }

    var currentPages: [ReaderPageResult] { pages }

    private var passageWindow: ReaderPassageWindow?
    private var translationsSettled = false
    var translationLayoutSettled: Bool { translationsSettled }
    private var scheduledChannels: ReaderPassageWindow.Channels?

    func refreshReadingChannels() {
        guard isLayeredReading, let scheduledChannels, scheduledChannels != readingChannels else { return }
        scheduleTranslationsForCurrentPage()
    }

    var readingChannels: ReaderPassageWindow.Channels {
        let defaults = currentPreferences()
        return .init(
            arabic: language == "ar" || defaults.arabicVisible,
            translation: language != "ar" && defaults.translationVisible)
    }

    private var activeWindow: ReaderPassageWindow? {
        guard pages.indices.contains(pageIndex), let passageWindow, passageWindow.starts(at: pages[pageIndex])
        else { return nil }
        return passageWindow
    }

    var currentPageHadiths: [ReaderHadith] {
        guard pages.indices.contains(pageIndex) else { return [] }
        return activeWindow?.rows ?? pages[pageIndex].items
    }

    private func backingPage(for row: ReaderHadith) -> ReaderPageResult? {
        guard pages.indices.contains(pageIndex) else { return nil }
        if let activeWindow { return activeWindow.page(for: row) }
        let current = pages[pageIndex]
        return current.items.contains(row) ? current : nil
    }

    func needsReflow(in context: RenderedPageContext, revision: String) -> Bool {
        isCommitted(context) && activeWindow?.needsReflow(for: revision) == true
    }

    func reflowRequest(in context: RenderedPageContext, revision: String) -> ReaderPassageWindow.Reflow? {
        guard needsReflow(in: context, revision: revision), phase == .reading, pendingTurn == nil,
            translationsSettled, layeredSession != nil, currentLibrarySession() == readingBinding,
            let identity = demandIdentity(index: activePageIndex)
        else { return nil }
        return .init(revision: revision, identity: identity)
    }

    func reflow(_ request: ReaderPassageWindow.Reflow, in context: RenderedPageContext) {
        guard !Task.isCancelled, request == reflowRequest(in: context, revision: request.revision),
            let session = layeredSession, let window = activeWindow
        else { return }
        let anchor = lastStableAnchor.flatMap { window.page(for: $0) == nil ? nil : $0 }
        let atHeader = recentPosition(for: request.identity.index)?.request.landing == .header
        turnHistory = .init()
        retainedRenderedContext = nil
        navigationRevision += 1
        schedulePublishedReading(pages[pageIndex].items, session: session)
        if anchor != nil, !atHeader {
            reanchorAfterLayoutChange()
        } else {
            requestHeaderLanding(for: pageIndex)
        }
    }

    func continuationDemand(
        in context: RenderedPageContext, layout: ReaderPassageWindow.Layout,
        channels: ReaderPassageWindow.Channels
    ) -> ReaderPassageWindow.Demand? {
        guard translationsSettled, verticalLanding == nil, pendingTurn == nil, isCommitted(context),
            channels == readingChannels,
            let window = activeWindow,
            let index = turnHistory.continuationIndex(from: window, in: turnScope, layout: layout)
        else { return nil }
        for row in window.rows {
            guard
                channels.canContinue(
                    language: language, main: mainOutcomes[row.internalId],
                    comparison: comparisonOutcomes[row.internalId], arabicFallbackAvailable: !row.arabicText.isEmpty)
            else { return nil }
        }
        return demandIdentity(index: index)
    }

    private func demandIdentity(index: Int) -> ReaderPassageWindow.Demand? {
        guard let access = publicationReview.receipt, let origin = renderedCurrentPage()?.id,
            verticalLanding == nil
        else { return nil }
        return .init(
            access: access, generation: translationGeneration, account: readingBindingGeneration,
            revision: layeredSearchRevision, epoch: pageGeneration,
            index: index, origin: origin, channels: readingChannels)
    }

    func extendReading(
        _ demand: ReaderPassageWindow.Demand, in context: RenderedPageContext, layout: ReaderPassageWindow.Layout,
        currentLayout: @MainActor () -> ReaderPassageWindow.Layout?,
        measure:
            @MainActor (
                ReaderPassageWindow.Probe, ReaderHadith, PublishedReadingOutcome?, Bool
            ) async -> ReaderPassageWindow.Measurement?
    ) async {
        guard let session = layeredSession, let volume = selectedVolumeId else { return }
        func current() -> ReaderPassageWindow.Demand? {
            guard !Task.isCancelled, layeredSession === session, currentLibrarySession() == readingBinding,
                currentLayout() == layout
            else { return nil }
            return continuationDemand(in: context, layout: layout, channels: demand.channels)
        }
        guard current() == demand, let page = try? await fetchReaderPage(demand.index, volumeId: volume),
            current() == demand, activeWindow?.accepts(page) == true, let row = page.items.first,
            let resolved = await readPublication(for: row, session: session, generation: demand.generation)
        else { return }
        guard
            demand.channels.canContinue(
                language: language, main: resolved.main, comparison: resolved.comparison,
                arabicFallbackAvailable: !row.arabicText.isEmpty)
        else { return }
        guard current() == demand,
            let probe = activeWindow?.probe(page, for: demand, layout: layout)
        else { return }
        let measured = await measure(probe, row, resolved.main, resolved.fallback)
        guard
            demand.channels.canContinue(
                language: language, main: resolved.main, comparison: resolved.comparison,
                arabicFallbackAvailable: !row.arabicText.isEmpty)
        else { return }
        let live = currentLayout()
        let identity = current()
        guard passageWindow?.append(probe, measured: measured, current: identity, layout: live) == true else { return }
        applyPublication(resolved, to: row)
        warmAdjacentVolumes()
    }

    var activePageIndex: Int { activeWindow?.activeIndex(leading: lastStableAnchor) ?? pageIndex }

    var compactPageID: String? { activeWindow?.compactPageID(leading: lastStableAnchor) }

    var currentPageNumber: Int { activePageIndex + 1 }

    var totalPages: Int? {
        pages.last?.totalPages
    }

    var currentVolumeTitle: String? {
        guard let selectedVolumeId else { return nil }
        return volumes.first { $0.volumeId == selectedVolumeId }?.displayTitle
    }

    private var turnHistory = ReaderPassageWindow.TurnHistory()

    private var turnScope: ReaderPassageWindow.TurnHistory.Scope {
        .init(
            account: readingBindingGeneration, revision: layeredSearchRevision,
            layout: currentPreferences().layoutProjection, profile: publishedProfile)
    }

    private var previousGroup: ReaderPassageWindow.TurnHistory.Start? {
        activeWindow.flatMap { turnHistory.previous(from: $0, in: turnScope) }
    }

    private func commitWindowTurn(_ target: TurnTarget, page: ReaderPageResult) -> Bool {
        guard case .page(let volume, let index) = target, volume == selectedVolumeId,
            let window = activeWindow
        else {
            turnHistory = .init()
            return true
        }
        guard currentLibrarySession() == readingBinding else { return false }
        let expected = index < window.firstIndex ? previousGroup : turnHistory.following(from: window, in: turnScope)
        if let expected, expected.index == index,
            ReaderPassageWindow.TurnHistory.Start(page) != expected
        {
            return false
        }
        let keys = Set(window.rows.map(\.internalId))
        let group: ReaderPassageWindow.TurnHistory.RetainedGroup?
        if window.rows.count > 1, translationsSettled, let access = publicationReview.receipt,
            window.rows.allSatisfy({
                readingChannels.canContinue(
                    language: language, main: mainOutcomes[$0.internalId],
                    comparison: comparisonOutcomes[$0.internalId],
                    arabicFallbackAvailable: !$0.arabicText.isEmpty)
            })
        {
            group = .init(
                window: window, accessReceipt: access, main: mainOutcomes.filter { keys.contains($0.key) },
                comparison: comparisonOutcomes.filter { keys.contains($0.key) },
                fallback: fallbackPassages.intersection(keys))
        } else {
            group = nil
        }
        turnHistory.commit(from: window, to: page, in: turnScope, keeping: group)
        return true
    }

    var previousTurnIndex: Int { previousGroup?.index ?? ((activeWindow?.firstIndex ?? pageIndex) - 1) }
    var nextTurnIndex: Int { (activeWindow?.lastIndex ?? pageIndex) + 1 }

    var hasPreviousPage: Bool { previousTurnIndex >= 0 }

    var hasNextPage: Bool {
        guard pages.indices.contains(pageIndex) else { return false }
        if activeWindow != nil { return nextTurnIndex < pages[pageIndex].totalPages }
        if pageIndex < pages.count - 1 { return true }
        return pages[pageIndex].hasMore
    }

    // MARK: - Lifecycle

    func start() {
        watchLoadedPublications()
        guard case .loadingOutline = phase, outlineTask == nil else { return }
        outlineTask = Task { [weak self] in
            await self?.loadOutline()
        }
    }

    func retryOpening() {
        guard case .failed = phase, outlineTask == nil, !isLoadingPage else { return }
        usedOfflineForEntry = false
        phase = .loadingOutline
        start()
    }

    func stop() {
        speechPassage = nil
        speechHighlight = nil
        cancelGenerationRequests()
        cancelAdjacentWarming()
        cancelPendingTurn()
        endViewportInteractions()
        flushScrollProgress()
        pageGeneration += 1
        isLoadingPage = false
        outlineTask?.cancel()
        curatedAccessDeadlineTask?.cancel()
        curatedAccessTask?.cancel()
        pageTask?.cancel()
        translationTask?.cancel()
        publicationTask?.cancel()
        publicationDeadlineTask?.cancel()
        outlineTask = nil
        pageTask = nil
        translationTask = nil
    }

    /// A fetch that never resolves (dead network, hung socket) must not
    /// strand the reader on a spinner when a verified dump is on disk.
    /// Each Convex fetch races a bounded sleeper; the timeout error falls
    /// into the same offline-fallback path as any other fetch failure.
    private static let fetchTimeoutSeconds = 10.0

    /// DEBUG-only test hook (`-forceOfflineReader` launch argument): skips
    /// the network fetch so UI tests can prove the dump fallback path in a
    /// single launch (download online, then read offline). Never compiled
    /// into release builds.
#if DEBUG
    private static var forceOfflineReader: Bool {
        AutomationContext.allows("-forceOfflineReader")
    }
#endif

    /// True when the backend is provably unreachable. The probe runs on
    /// URLSession's own threads, so it answers even when every Convex call
    /// would wedge the cooperative pool.
    private func backendUnreachable() async -> Bool {
        guard !isLocalPreview, !isCuratedCollection, layeredSession == nil, !isReadingPartialEdition,
            let probeURL = offlineProbeBaseURL
        else { return false }
        return await OfflineProbe.shared.isReachable(probeURL) == false
    }

    private func scheduleCuratedAccessDeadline(_ manifest: OfflineManifest) {
        curatedAccessDeadlineTask?.cancel()
        guard let deadline = manifest.offlineAccessUntil else { return }
        curatedAccessDeadlineTask = Task { [weak self] in
            let seconds = max(0, deadline / 1_000 - Date.now.timeIntervalSince1970)
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, self.developmentManifest?.contentVersion == manifest.contentVersion else { return }
            if manifest.isWithinOfflineAccessWindow() {
                self.scheduleCuratedAccessDeadline(manifest)
            } else {
                self.closeCuratedReading()
            }
        }
    }

    private func watchCuratedAccess(_ manifest: OfflineManifest, in store: OfflineStore) {
        curatedAccessTask?.cancel()
        guard manifest.offlineAccessUntil != nil else { return }
        curatedAccessTask = Task { [weak self] in
            guard await store.awaitPublishedDenial(manifest), !Task.isCancelled,
                let self, self.developmentManifest?.contentVersion == manifest.contentVersion
            else { return }
            self.closeCuratedReading()
        }
    }

    private func closeCuratedReading() {
        cancelAdjacentWarming()
        outlineTask?.cancel()
        outlineTask = nil
        curatedAccessDeadlineTask?.cancel()
        curatedAccessTask?.cancel()
        resetReading()
        if layeredSession != nil {
            layeredSearchRevision += 1
            pageStore.clear()
        }
        publishedChoices = []
        layeredSession = nil
        firstLayeredTarget = nil
        layeredLocales = ["ar"]
        volumes = []
        selectedVolumeId = nil
        phase = .failed(.connection)
    }

    func recheckPublishedAccount() {
        guard let manifest = developmentManifest, manifest.restrictedToAccount == true,
            offlineStore?.allowsPublishedAccount(manifest) != true
        else { return }
        closeCuratedReading()
    }

    private func isCurrentTopicEntry(_ scope: InstalledPublisherTopics.Scope) -> Bool {
        let preferences = currentPreferences()
        let locale = preferences.translationVisible ? preferences.translationLocale : "ar"
        guard locale == "ar" || locale == language else { return false }
        let key = PublishedReadingProfile.key(
            reference: LibraryEditionGroup.workID(for: scope.collection), subject: currentLibrarySession()?.subject)
        let profile = PublishedReadingProfile.restored(key: key, referenceEdition: scope.collection)
        let preferred = profile.preferred[locale]
        guard preferred == nil || preferred?.digest != nil else { return false }
        return offlineStore?.publisherTopicScope(
            scope.collection, locale: locale, preferredDigest: preferred?.digest) == scope
    }

    private func openLayeredOutline(dailyOffline: Bool = false) async throws -> CollectionOutlineResult? {
        guard let offlineStore else { return nil }
        if dailyTarget != nil && !dailyOffline { return nil }
        let binding = readingBinding
        let generation = readingBindingGeneration
        let topic = installedTopicLanding
        offlineStore.layeredAccountChanged()
        let position = firstReadingAnchor ?? openPosition?.anchor
        let known = offlineStore.isLayeredCollection(collectionSlug)
        let hasTarget = position != nil || openHadithNumber != nil || guestPosition != nil
        let canDiscoverRemotely =
            known || position?.provider == "layered"
            || offlineStore.permitsLocalLayeredDiscovery && hasTarget
        let installedOnly =
            dailyOffline
            || (!canDiscoverRemotely && targetSource == .canonicalLink && openHadithNumber != nil)
        guard topic != nil || canDiscoverRemotely || installedOnly else { return nil }
        let session: LayeredReaderSession?
        var landingTarget: LayeredPassageLocation?
        let localResume = guestPosition
        if let localResume {
            let channels = readingChannels
            guard canResumeEntry, !isSignedIn(), binding == nil, currentLibrarySession() == nil,
                localResume.collection == collectionSlug, localResume.language == language,
                localResume.showsArabic == channels.arabic, (localResume.translation != nil) == channels.translation,
                publishedProfile.acceptsGuestPosition(localResume)
            else { throw PublishedReadingFailure.unverifiedMapping }
        }
        let recent: LayeredReaderSession?
        if localResume == nil, targetSource == .continueReading, !isSignedIn(), binding == nil,
            !publishedProfile.allowFallback, publishedProfile.comparison == nil, let saved = openPosition
        {
            recent = try? await offlineStore.openRecentLayeredReader(
                anchor: saved.anchor, contentVersion: saved.contentVersion, pageKey: saved.pageKey,
                locale: readingChannels.translation ? language : nil,
                preferred: readingChannels.translation ? publishedProfile.preferred[language] : nil)
            try Task.checkCancellation()
        } else {
            recent = nil
        }
        if let topic {
            guard canResumeEntry, topic.scope.collection == collectionSlug, isCurrentTopicEntry(topic.scope),
                let (installed, exact) = try await offlineStore.openInstalledPublisherTopic(topic)
            else { throw PublishedReadingFailure.unverifiedMapping }
            session = installed
            landingTarget = exact
        } else if let recent {
            session = recent
        } else {
            do {
                session = try await offlineStore.openLayeredReader(
                    collectionSlug, locale: language, installedOnly: installedOnly || localResume != nil,
                    guestPosition: localResume, hasExplicitTranslation: publishedProfile.preferred[language] != nil)
            } catch is URLError where !known {
                return nil
            }
        }
        guard let candidate = session else { return nil }
        if let topic {
            guard let landingTarget, topic.matches(landingTarget) else {
                throw PublishedReadingFailure.unverifiedMapping
            }
        } else if let dailyTarget {
            guard let anchor = dailyTarget.verifiedSourceAnchor, anchor.collectionSlug == collectionSlug,
                let exact = try await candidate.installedReviewedLocation(anchor)
            else { return nil }
            landingTarget = exact
        } else if let localResume {
            guard let exact = try await candidate.guestPositionLocation(localResume)
            else { throw PublishedReadingFailure.unverifiedMapping }
            landingTarget = exact
        } else if let landing = activeReviewedLanding {
            guard await candidate.referenceDigest == landing.manifestDigest,
                let exact = try await candidate.location(target: landing.sourceAddress),
                exact.canonicalId == landing.canonicalID
            else { throw PublishedReadingFailure.unverifiedMapping }
            landingTarget = exact
        } else if targetSource == .saved, canResumeEntry, let savedHadithId, let number = openHadithNumber {
            guard
                let exact = try await candidate.savedLocation(
                    hadithId: savedHadithId, number: number, provider: savedReferenceProvider)
            else {
                throw PublishedReadingFailure.unverifiedMapping
            }
            landingTarget = exact
        } else if let number = position?.providerHadithId ?? openHadithNumber {
            let address: [String: String]
            if position?.provider == "layered" {
                address = ["canonicalId": number]
            } else {
                address = [
                    "kind": "legacy", "provider": position?.provider ?? "sunnah_now",
                    "collectionSlug": position?.collectionSlug ?? collectionSlug, "providerHadithId": number,
                ]
            }
            guard
                let target = try? await candidate.location(
                    target: address, volumeHint: openPosition?.volumeId ?? openVolumeId)
            else { return nil }
            if let firstReadingAnchor, target.legacyAnchor != firstReadingAnchor { return nil }
            landingTarget = target
        }
        let outline = try await candidate.outline(openingAt: landingTarget?.volumeId ?? openVolumeId)
        let deadline = await candidate.deadline
        guard !Task.isCancelled, readingBindingGeneration == generation, currentLibrarySession() == binding
        else { throw CancellationError() }
        if let scope = topic?.scope, !isCurrentTopicEntry(scope) {
            throw PublishedReadingFailure.accessUnavailable
        }
        firstLayeredTarget = landingTarget
        layeredSession = candidate
        pageStore.clear()
        curatedAccessDeadlineTask?.cancel()
        curatedAccessDeadlineTask = Task { [weak self] in
            while !Task.isCancelled {
                let seconds = max(0, deadline / 1_000 - Date.now.timeIntervalSince1970)
                let delay = candidate.isRecentWindow ? min(seconds, 60) : seconds
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard let self, layeredSession === candidate else { return }
                if Date.now.timeIntervalSince1970 * 1_000 >= deadline || !candidate.isRecentWindow {
                    if let date = candidate.recentCaptureDate {
                        offlineStore.discardRecentLayeredWindow(capturedAt: date)
                    }
                    closeCuratedReading()
                    return
                }
                refreshLayeredAuthorization()
            }
        }
        return outline
    }

    private func loadOutline() async {
        defer { if !Task.isCancelled { outlineTask = nil } }
        do {
#if DEBUG
            if Self.forceOfflineReader {
                throw OfflineFetchTimeout.timedOut
            }
#endif
            layeredSession = nil
            firstLayeredTarget = nil
            let dailyOffline = dailyTarget == nil ? false : await backendUnreachable()
            let layeredOutline = localContent == nil ? try await openLayeredOutline(dailyOffline: dailyOffline) : nil
            if (installedTopicLanding != nil || activeReviewedLanding != nil || guestPosition != nil
                || openPosition?.anchor.provider == "layered"
                || (dailyTarget == nil && localContent == nil
                    && offlineStore?.isLayeredCollection(collectionSlug) == true))
                && layeredOutline == nil
            {
                throw PublishedReadingFailure.unverifiedMapping
            }
            let unreachable =
                layeredOutline == nil
                ? (dailyTarget == nil ? await backendUnreachable() : dailyOffline) : false
            guard !Task.isCancelled else { return }
            if unreachable {
                if !(await useOfflineOutline()) {
                    phase = .failed(dailyTarget == nil ? .connection : .page)
                }
                return
            }
            let result: CollectionOutlineResult
            if let layeredOutline {
                result = layeredOutline
            } else if let localContent {
                result = localContent.outline
            } else if isCuratedCollection, let store = offlineStore {
                let published = await store.publishedReaderManifest(collectionSlug)
                let allowed: OfflineManifest?
                if published != nil || store.isPublishedCollection(collectionSlug) {
                    allowed = published
                } else {
                    await store.refreshDevelopmentManifest()
                    allowed = store.developmentReaderManifest()
                }
                guard let allowed else { throw OfflineDownloadError.noData }
                developmentManifest = allowed
                scheduleCuratedAccessDeadline(allowed)
                watchCuratedAccess(allowed, in: store)
                result = DevelopmentContent.outline(allowed.chunks.count, name: allowed.developmentDisplayName)
            } else {
                let canonicalHadithNumber =
                    dailyTarget?.reference.providerHadithId
                    ?? (targetSource == .canonicalLink ? openHadithNumber : nil)
                result = try await OfflineModels.withFetchTimeout(seconds: Self.fetchTimeoutSeconds) {
                    #if DEBUG
                    if let fetch = await self.outlineFetchForUITest { return try await fetch() }
                    #endif
                    let route = "actions/hadithData:getCollectionOutline"
                    let args: [String: ConvexEncodable?] = ["collectionSlug": self.collectionSlug]
                    if let canonicalHadithNumber {
                        var exactArgs = args
                        exactArgs["canonicalHadithNumber"] = canonicalHadithNumber
                        do {
                            return try await self.convex.action(route, with: exactArgs)
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            try Task.checkCancellation()
                        }
                    }
                    return try await self.convex.action(route, with: args)
                }
            }
            guard !Task.isCancelled else { return }
            volumes = result.volumes
            let target = ReaderTargetResolver.resolve(.init(
                source: targetSource,
                collectionSlug: collectionSlug,
                hadithNumber: openHadithNumber,
                position: openPosition
            ))
            restoredPosition = target.position
            let landingNumber = firstLayeredTarget?.canonicalId ?? target.hadithNumber
            landingHadithNumber = landingNumber
            let targetVolume = target.hadithNumber.flatMap { number in
                if let localContent { return localContent.bookForReference(number) }
                return Self.volumeId(forHadithNumber: number, in: volumes)
            }
            let requested = result.volumes.first { $0.volumeId == openVolumeId }?.volumeId
            let restoredVolume = result.volumes.first { $0.volumeId == target.volumeId }?.volumeId
            let exactVolume =
                target.source == .canonicalLink || dailyTarget != nil
                ? result.volumes.first { $0.volumeId == result.canonicalVolumeId }?.volumeId : nil
            let firstVolume =
                firstLayeredTarget?.volumeId ?? restoredVolume ?? (dailyTarget == nil ? nil : exactVolume)
                ?? requested ?? exactVolume ?? targetVolume
                ?? result.volumes.first(where: { layeredSession == nil || $0.hadithCount > 0 })?.volumeId
            selectedVolumeId = firstVolume
            if let firstVolume {
                await loadPage(
                    0,
                    volumeId: firstVolume,
                    jumpToHadithNumber: landingNumber
                )
            } else {
                phase = .failed(.emptyOutline)
            }
        } catch {
            guard !Task.isCancelled else { return }
            if installedTopicLanding != nil || activeReviewedLanding != nil || guestPosition != nil
                || openPosition?.anchor.provider == "layered"
            {
                phase = .failed(.page)
                return
            }
            if !(await useOfflineOutline()) {
                #if DEBUG
                if await openDevelopmentSnapshot() || Task.isCancelled { return }
                #endif
                phase = .failed(OpeningFailure.outline.resolving(error))
            }
        }
    }

    #if DEBUG
    private func openDevelopmentSnapshot() async -> Bool {
        guard case .loadingOutline = phase, pages.isEmpty, !Task.isCancelled,
            !Self.forceOfflineReader, !isLocalPreview, !isCuratedCollection, readerSnapshot == nil,
            layeredSession == nil, reviewedLanding == nil, installedTopicLanding == nil, !hasReboundReadingAccount,
            entryPosition.map({ $0.anchor.provider == "sunnah_now" && $0.anchor.collectionSlug == collectionSlug })
                ?? true,
            let store = offlineStore
        else { return false }
        let generation = pageGeneration
        let binding = readingBindingGeneration
        guard let snapshot = try? await store.developmentReaderSnapshot(slug: collectionSlug),
            !Task.isCancelled, generation == pageGeneration, binding == readingBindingGeneration,
            !store.isLayeredCollection(collectionSlug), !store.isPublishedCollection(collectionSlug),
            !store.isCollectionActive(collectionSlug),
            let outline = store.offlineOutline(slug: collectionSlug, snapshot: snapshot)
        else { return false }
        let number = openPosition?.anchor.providerHadithId ?? openHadithNumber
        let volume: String
        if let number {
            guard let exact = snapshot.volume(for: number) else { return false }
            volume = exact
        } else {
            guard let first = openVolumeId ?? outline.volumes.first?.volumeId,
                outline.volumes.contains(where: { $0.volumeId == first })
            else { return false }
            volume = first
        }
        readerSnapshot = snapshot
        pageStore = ReaderPageContentStore { request in
            guard
                let page = store.offlinePage(
                    slug: request.collection, volumeId: request.volume, page: request.index,
                    locale: nil, targetHadith: request.target, snapshot: snapshot)
            else { throw OfflineDownloadError.noData }
            return page
        }
        volumes = outline.volumes
        selectedVolumeId = volume
        restoredPosition = openPosition
        landingHadithNumber = number
        return useOfflinePage(0, volumeId: volume, jumpToHadithNumber: number)
    }
    #endif

    /// O2: when the outline fetch fails (airplane mode, revoked session)
    /// and a verified dump is active, read the outline from disk. Volumes
    /// come from the dump's own volume ids; titles fall back to the id so
    /// nothing is invented. Returns false when no dump is active.
    @discardableResult
    private func useOfflineOutline() async -> Bool {
        usedOfflineForEntry = true
        guard installedTopicLanding == nil, !isCuratedCollection, let store = offlineStore,
            let outline = store.offlineOutline(slug: collectionSlug),
            !outline.volumes.isEmpty
        else { return false }
        volumes = outline.volumes
        let target = ReaderTargetResolver.resolve(.init(
            source: targetSource,
            collectionSlug: collectionSlug,
            hadithNumber: openHadithNumber,
            position: openPosition
        ))
        restoredPosition = target.position
        landingHadithNumber = target.hadithNumber
        let targetVolume = target.hadithNumber.flatMap { number in
            store.offlineHadith(canonicalId: "sunnah_now:\(collectionSlug):\(number)", slug: collectionSlug, locale: nil).map { $0.volumeId ?? "1" }
        }
        let requested = outline.volumes.first { $0.volumeId == openVolumeId }?.volumeId
        let restoredVolume = outline.volumes.first { $0.volumeId == target.volumeId }?.volumeId
        selectedVolumeId = targetVolume ?? restoredVolume ?? requested ?? outline.volumes.first?.volumeId
        if let selectedVolumeId {
            await loadPage(0, volumeId: selectedVolumeId, jumpToHadithNumber: target.hadithNumber)
        } else {
            phase = .failed(.emptyOutline)
        }
        return true
    }

    /// Uses provider label ranges when available. Older outlines only carry row counts.
    nonisolated static func volumeId(
        forHadithNumber hadithNumber: String,
        in volumes: [OutlineVolume]
    ) -> String? {
        guard
            let integerPart = hadithNumber.split(separator: ".").first,
            let target = Int(integerPart)
        else { return nil }
        func labelNumber(_ id: String?) -> Int? {
            id?.split(separator: ".").first.flatMap { Int($0) }
        }
        let ranges = volumes.compactMap { volume -> (String, ClosedRange<Int>)? in
            guard let first = labelNumber(volume.minProviderHadithId),
                let last = labelNumber(volume.maxProviderHadithId),
                first <= last
            else { return nil }
            return (volume.volumeId, first...last)
        }
        if ranges.count == volumes.count {
            return ranges.first { $0.1.contains(target) }?.0
        }
        if target == 0 { return volumes.first?.volumeId }
        var lower = 0
        for volume in volumes {
            let upper = lower + volume.hadithCount
            if target > lower && target <= upper { return volume.volumeId }
            lower = upper
        }
        return nil
    }

    func selectVolume(_ volumeId: String) {
        cancelPendingTurn()
        guard volumeId != selectedVolumeId else { return }
        // The R1 position of the page being left is saved before the
        // switch, exactly like the pill/swipe cross-volume path below.
        saveCurrentProgress()
        selectedVolumeId = volumeId
        resetReading()
        pageTask = Task { await loadPage(0, volumeId: volumeId) }
    }

    /// Volumes in outline order around the selection, for the bottom pills
    /// and the cross-volume swipe path. Nil at the absolute ends.
    var previousVolume: OutlineVolume? {
        ReaderPagePills.neighboringVolume(
            .previous, volumes: volumes, selectedVolumeId: selectedVolumeId, skipEmptyVolumes: isLayeredReading)
    }

    var nextVolume: OutlineVolume? {
        ReaderPagePills.neighboringVolume(
            .next, volumes: volumes, selectedVolumeId: selectedVolumeId, skipEmptyVolumes: isLayeredReading)
    }

    /// Where a cross-volume jump lands: the neighbor's first page, or its
    /// last page when coming from the other side.
    enum VolumeEdge {
        case first
        case last
    }

    /// The pure pill state behind the bottom pills and the boundary
    /// decision in the swipe path: neighbor page numbers mid-volume, the
    /// neighboring volume's full title at a volume edge, nothing at the
    /// absolute ends.
    var pillState: ReaderPagePills.State {
        // A cross-volume pill is offered only from a fully loaded page:
        // never from a deep-link placeholder or a next-page phantom that
        // is still fetching.
        let atLoadedPage = pages.indices.contains(pageIndex) && !pages[pageIndex].isPlaceholder
        return ReaderPagePills.state(
            pageIndex: previousTurnIndex + 1, lastPageIndex: nextTurnIndex - 1,
            hasPreviousPage: hasPreviousPage,
            hasNextPage: hasNextPage,
            atLoadedPage: atLoadedPage,
            volumes: volumes,
            selectedVolumeId: selectedVolumeId,
            skipEmptyVolumes: isLayeredReading
        )
    }

    /// Follows one bottom pill to its target: an in-volume page turn, or a
    /// cross-volume jump. The swipe path calls the same method, so pills
    /// and swipes can never disagree.
    func followPill(_ pill: ReaderPagePills.Pill) {
        switch pill.target {
        case .page(let index):
            // Same step semantics as the swipe path: forward onto (or
            // toward) the next page, back onto the previous page.
            if index == nextTurnIndex, hasNextPage {
                if let volume = selectedVolumeId { requestTurn(.page(volume, index)) }
            } else if index == previousTurnIndex, hasPreviousPage {
                if let volume = selectedVolumeId { requestTurn(.page(volume, index)) }
            }
        case .volumeFirst(let volumeId):
            switchToVolume(volumeId, edge: .first)
        case .volumeLast(let volumeId):
            switchToVolume(volumeId, edge: .last)
        }
    }

    /// Request a neighboring volume without replacing the visible page until ready.
    func switchToVolume(
        _ volumeId: String, edge: VolumeEdge, onCommit: (() -> Void)? = nil,
        presentation: TurnPresentation? = nil
    ) {
        guard volumeId != selectedVolumeId else { return }
        guard volumes.contains(where: { $0.volumeId == volumeId }) else { return }
        let turn: ReaderPageTurn = edge == .first ? .next : .previous
        if presentation == nil, let prepared = renderedNeighbor(turn), prepared.volume.volumeId == volumeId,
            edge == .first ? prepared.index == 0 : prepared.index == prepared.payload.totalPages - 1,
            commitRenderedPage(prepared)
        {
            onCommit?()
            return
        }
        requestTurn(.volumeEdge(volumeId, edge), onCommit: onCommit, presentation: presentation)
    }

    /// Loads a volume edge: page 1 for `.first`; for `.last` the first page
    /// is read only to learn the total, then the last page is fetched and
    /// published together so no intermediate page flashes.
    private func loadVolumeEdge(_ volumeId: String, edge: VolumeEdge) async {
        if isLoadingPage { return }
        pageLoadOperation = .edge(volumeId, edge)
        isLoadingPage = true
        let generation = pageGeneration
        var shouldPrefetchNeighbor = false
        defer {
            if generation == pageGeneration {
                pageLoadOperation = nil
                isLoadingPage = false
                // Prefetch only after this request releases its loading state.
                if shouldPrefetchNeighbor { prefetchForwardIfNeeded() }
            }
        }
        do {
            let first: ReaderPageResult
            if edge == .last, let cached = pageStore.peekLast(collection: collectionSlug, volume: volumeId) {
                first = cached
            } else {
                first = try await fetchReaderPage(0, volumeId: volumeId)
            }
            guard generation == pageGeneration, !Task.isCancelled else { return }
            let total = max(1, first.totalPages)
            switch edge {
            case .first:
                pages = [first]
                phase = .reading
                pageIndex = 0
                requestRecentLanding(for: 0)
                shouldPrefetchNeighbor = true
            case .last:
                let landingIndex = total - 1
                if landingIndex == 0 {
                    pages = [first]
                } else {
                    let last = try await fetchReaderPage(landingIndex, volumeId: volumeId)
                    guard generation == pageGeneration, !Task.isCancelled else { return }
                    var filled = (0..<landingIndex).map { _ in emptyPage() }
                    filled.append(last)
                    _ = first
                    pages = filled
                }
                phase = .reading
                pageIndex = landingIndex
                requestRecentLanding(for: landingIndex)
            }
            scheduleTranslationsForCurrentPage()
            saveCurrentProgress()
            warmAdjacentVolumes()
        } catch is CancellationError {
            // A newer page or volume target replaces this fetch.
        } catch {
            if generation == pageGeneration, !Task.isCancelled, pages.isEmpty {
                phase = .failed(OpeningFailure.page.resolving(error))
            }
        }
    }

    private var hasExactEntryIdentity: Bool {
        dailyTarget != nil || firstReadingAnchor != nil
            || (targetSource == .saved && canResumeEntry && savedHadithId != nil)
            || (targetSource == .continueReading && openPosition != nil)
    }
    private func matchesFirstReadingOrDailyLanding(_ hadith: ReaderHadith) -> Bool {
        guard let anchor = firstReadingAnchor else { return matchesDailyLanding(hadith) }
        if let proof = firstLayeredTarget, layeredSession != nil {
            return hadith.provider == "layered" && hadith.canonicalId == proof.canonicalId
                && hadith.layeredArabicIndexSHA256 == proof.indexSHA256 && hadith.layeredLegacyAnchor == anchor
        }
        return hadith.provider == anchor.provider && hadith.collectionSlug == anchor.collectionSlug
            && hadith.providerHadithId == anchor.providerHadithId
            && hadith.canonicalId == "\(anchor.provider):\(anchor.collectionSlug):\(anchor.providerHadithId)"
    }

    private func hasUniqueLanding(in page: ReaderPageResult) -> Bool {
        if targetSource == .saved, canResumeEntry, let savedHadithId {
            guard let number = openHadithNumber else { return false }
            return page.items.filter {
                $0.matchesSavedEntry(
                    id: savedHadithId, collection: collectionSlug, number: number, provider: savedReferenceProvider)
            }.count == 1
        }
        if targetSource == .continueReading, let position = openPosition {
            return position.matchesEntryPage(page)
        }
        guard let match = page.items.first(where: matchesFirstReadingOrDailyLanding) else { return false }
        return page.items.filter { $0.providerHadithId == match.providerHadithId }.count == 1
    }

    private func matchesDailyLanding(_ hadith: ReaderHadith) -> Bool {
        guard let dailyTarget else { return false }
        if let proof = firstLayeredTarget, layeredSession != nil {
            return hadith.provider == "layered" && hadith.canonicalId == proof.canonicalId
                && hadith.layeredArabicIndexSHA256 == proof.indexSHA256
                && hadith.layeredLegacyAnchor == dailyTarget.verifiedSourceAnchor
        }
        return dailyTarget.matches(hadith)
    }

    private func isDailyLandingNumber(_ number: String?) -> Bool {
        guard let dailyTarget, let number else { return false }
        return number == dailyTarget.reference.providerHadithId || number == firstLayeredTarget?.canonicalId
    }

    private func fetchReaderPage(_ index: Int, volumeId: String, targetHadithNumber: String? = nil) async throws -> ReaderPageResult {
        let request = ReaderPageContentStore.Request(collection: collectionSlug, volume: volumeId,
            index: index, target: targetHadithNumber)
        if let layeredSession {
            let initialTarget = firstLayeredTarget
            return try await pageStore.load(
                request,
                fetch: { request in
                    let target: LayeredPassageLocation?
                    if let number = request.target {
                        if initialTarget?.canonicalId == number {
                            target = initialTarget
                        } else {
                            target = try await layeredSession.location(target: ["canonicalId": number])
                        }
                        guard target != nil else { throw OfflineDownloadError.noData }
                    } else {
                        target = nil
                    }
                    return try await layeredSession.page(volume: request.volume, index: request.index, target: target)
                })
        }
        if isCuratedCollection {
            guard let manifest = developmentManifest, let store = offlineStore else {
                throw OfflineDownloadError.noData
            }
            return try await pageStore.load(
                request,
                fetch: { request in
                    try await store.developmentPage(
                        manifest: manifest, volume: request.volume, index: request.index, target: request.target)
                })
        }
        #if DEBUG
        if let pageFetchForUITest {
            return try await pageStore.load(request, fetch: { request in
                try await pageFetchForUITest(request.index, request.volume, request.target)
            })
        }
#endif
        return try await pageStore.load(request)
    }

    private func isLegacyPage(_ page: ReaderPageResult) -> Bool {
        page.pageKey == nil || page.pageKey == "legacy"
    }

    private func restoreCachedNeighbors() {
        guard let volume = selectedVolumeId else { return }
        if pages.indices.contains(pageIndex), !pages[pageIndex].isPlaceholder, isLegacyPage(pages[pageIndex]) { return }
        for index in [pageIndex - 1, pageIndex, pageIndex + 1] where pages.indices.contains(index) {
            if !pageStore.isCompatible(pages[index], collection: collectionSlug) { pages[index] = emptyPage() }
            guard pages[index].isPlaceholder else { continue }
            if let page = pageStore.peek(collection: collectionSlug, volume: volume, index: index) { pages[index] = page }
        }
    }

    private func trimPageSlots() {
        let pinned = Set([pageIndex - 1, pageIndex, pageIndex + 1, pages.count - 1])
        for index in pages.indices where !pinned.contains(index) { pages[index] = emptyPage() }
    }

#if DEBUG
    var translationFixture: ((ReaderHadith) async throws -> (TranslationState, TranslationAllowance?))?

    /// Seeds outline state for the R5 contents fixture without network.
    func seedQ1TranslationForUITest(id: String, state: TranslationState, allowance: TranslationAllowance?) {
        translations[id] = state
        translationAllowances[id] = allowance
    }

    func seedMainOutcomeForUITest(id: String, outcome: PublishedReadingOutcome?) {
        mainOutcomes[id] = outcome
    }

    func seedPagesForUITest(_ pages: [ReaderPageResult]) { self.pages = pages }

    func notifyPreparedPagesForUITest() { preparedPageRevision += 1 }

    func startContinueForUITest() async {
        let target = ReaderTargetResolver.resolve(.init(source: targetSource, collectionSlug: collectionSlug,
            hadithNumber: openHadithNumber, position: openPosition))
        restoredPosition = target.position
        landingHadithNumber = target.hadithNumber
        guard let volume = target.volumeId ?? volumes.first?.volumeId else { return }
        selectedVolumeId = volume
        await loadPage(0, volumeId: volume, jumpToHadithNumber: target.hadithNumber)
    }

    func seedForUITest(volumes: [OutlineVolume], selectedVolumeId: String) {
        self.volumes = volumes
        self.selectedVolumeId = selectedVolumeId
        self.phase = .reading
    }

    /// Seeds saved state for the R6A reader fixture without network. When
    /// seeded, `isBookmarked`/`isFavorite` answer from these sets so the
    /// mini markers render deterministically.
    private var uitestSavedStateSeeded = false
    private var uitestBookmarkedIds: Set<String> = []
    private var uitestFavoritedIds: Set<String> = []
    private var uitestNotedIds: Set<String> = []

    func seedSavedStateForUITest(bookmarkedIds: Set<String>, favoritedIds: Set<String>) {
        uitestSavedStateSeeded = true
        uitestBookmarkedIds = bookmarkedIds
        uitestFavoritedIds = favoritedIds
    }

    /// Seeds note presence for the R6 round-3 reader fixture without
    /// network. Seeded hadiths report a stub note so the green inline
    /// marker renders deterministically.
    func seedNotesForUITest(notedIds: Set<String>) {
        uitestSavedStateSeeded = true
        uitestNotedIds = notedIds
    }
#endif

    /// R5 contents navigation: selects the volume holding a source-provided
    /// chapter and lands on the chapter's first hadith through the same
    /// R2 target path as canonical links (`loadPage` with
    /// `jumpToHadithNumber`). Unlike `selectVolume`, this always navigates —
    /// even inside the current volume — because the target hadith differs.
    func selectChapter(volumeId: String, chapter: OutlineChapter) {
        guard !chapter.firstProviderHadithId.isEmpty else { return }
        selectedVolumeId = volumeId
        resetReading()
        landingHadithNumber = chapter.firstProviderHadithId
        restoredPosition = nil
        pageTask = Task { await loadPage(0, volumeId: volumeId, jumpToHadithNumber: chapter.firstProviderHadithId) }
    }

    func jumpToLayeredReference(_ number: String) async -> Bool {
        guard let session = layeredSession, !number.isEmpty, !number.utf8.contains(0) else { return false }
        let legacy: LayeredPassageLocation?
        if ReaderShare.isValidReferenceNumber(number, collectionSlug: collectionSlug) {
            do {
                legacy = try await session.location(target: [
                    "kind": "legacy", "provider": "sunnah_now", "collectionSlug": collectionSlug,
                    "providerHadithId": number,
                ])
            } catch {
                return false
            }
        } else {
            legacy = nil
        }
        let location: LayeredPassageLocation?
        if let legacy {
            location = legacy
        } else if let hits = try? await session.search(number, locale: "ar", limit: 2, referencesOnly: true),
            hits.count == 1
        {
            location = await session.searchLocation(hits[0], locale: "ar")
        } else {
            location = nil
        }
        guard let location, !Task.isCancelled, layeredSession === session else { return false }
        openLayeredLocation(location)
        return true
    }

    private func openLayeredLocation(_ location: LayeredPassageLocation) {
        firstLayeredTarget = location
        selectedVolumeId = location.volumeId
        resetReading()
        landingHadithNumber = location.canonicalId
        restoredPosition = nil
        pageTask = Task {
            await loadPage(0, volumeId: location.volumeId, jumpToHadithNumber: location.canonicalId)
        }
    }

    /// R5 jump-to-reference: validates the number against the canonical
    /// hadith-id pattern and navigates through the same volume-locator path
    /// as canonical links. Well-formed but stale numbers fall back to the
    /// first volume's start, exactly like a stale canonical link. Returns
    /// false for malformed input so the sheet can keep itself open with an
    /// inline error.
    @discardableResult
    func jumpToReference(_ number: String) -> Bool {
#if DEBUG
        navigationTraceForUITest?("jump:" + number)
#endif
        let trimmed = number.trimmingCharacters(in: .whitespacesAndNewlines)
        if let readerSnapshot {
            guard let volume = readerSnapshot.volume(for: trimmed) else { return false }
            jumpToHadith(volumeId: volume, hadithNumber: trimmed)
            return true
        }
        if let localContent {
            guard let book = localContent.bookForReference(trimmed) else { return false }
            jumpToHadith(volumeId: book, hadithNumber: trimmed)
            return true
        }
        guard ReaderShare.isValidReferenceNumber(trimmed, collectionSlug: collectionSlug) else { return false }
        if isCuratedCollection {
            guard developmentManifest?.chunks.contains(where: { $0.number == trimmed }) == true else { return false }
            jumpToHadith(volumeId: "1", hadithNumber: trimmed)
            return true
        }
        if let volume = Self.volumeId(forHadithNumber: trimmed, in: volumes) {
            selectedVolumeId = volume
            resetReading()
            landingHadithNumber = trimmed
            restoredPosition = nil
            pageTask = Task { await loadPage(0, volumeId: volume, jumpToHadithNumber: trimmed) }
        } else {
            landingHadithNumber = nil
            restoredPosition = nil
            guard let first = volumes.first?.volumeId else { return true }
            selectedVolumeId = first
            resetReading()
            pageTask = Task { await loadPage(0, volumeId: first) }
        }
        return true
    }

    /// Exact navigation for saved entries and search results that already
    /// name their volume: the R2 jump path pinned to that volume instead of
    /// the outline-count locator. Falls back to `jumpToReference` when the
    /// volume is unknown or not in the outline.
    func jumpToHadith(volumeId: String?, hadithNumber: String) {
        let trimmed = hadithNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        if let readerSnapshot {
            guard readerSnapshot.volume(for: trimmed) == volumeId, volumeId != nil else { return }
        } else if let localContent {
            guard localContent.bookForReference(trimmed) != nil else { return }
        } else {
            guard ReaderShare.isValidReferenceNumber(trimmed, collectionSlug: collectionSlug) else { return }
        }
        if let volumeId,
           volumes.contains(where: { $0.volumeId == volumeId }) {
            selectedVolumeId = volumeId
            resetReading()
            landingHadithNumber = trimmed
            restoredPosition = nil
            pageTask = Task { [weak self] in await self?.loadPage(0, volumeId: volumeId, jumpToHadithNumber: trimmed) }
        } else {
            jumpToReference(trimmed)
        }
    }

    func searchCoverage() async -> LayeredReaderSession.SearchCoverage {
        await layeredSession?.combinedSearchCoverage(
            locale: language, translationDigest: publishedProfile.preferred[language]?.digest)
            ?? .init(downloaded: [], online: [], onlineUnavailable: false)
    }

    var canSearchMeaning: Bool {
        isLayeredReading && ["fawaz-ara-nawawi", "samt-muwatta-malik"].contains(collectionSlug)
    }

    func searchMeaning(_ query: String, locale: String) async -> EnglishSearchResult? {
        guard let session = layeredSession else { return nil }
        let revision = layeredSearchRevision
        let selected = language
        let hit = try? await session.meaning(query, locale: locale)
        guard !Task.isCancelled, session === layeredSession, revision == layeredSearchRevision, selected == language
        else { return nil }
        return hit
    }

    func searchReader(text: String) async throws -> [EnglishSearchResult] {
        guard let session = layeredSession else { return await searchEnglish(text: text) }
        let locale = language
        let revision = layeredSearchRevision
        let hits = try await session.search(
            text, locale: locale, translationDigest: publishedProfile.preferred[locale]?.digest,
            limit: ReaderPrefetchTargets.defaultSearchLimit)
        guard !Task.isCancelled, layeredSession === session, layeredSearchRevision == revision, language == locale
        else { throw CancellationError() }
        return hits
    }

    func openSearchResult(_ hit: EnglishSearchResult) async -> Bool {
        guard let session = layeredSession else {
            return hit.searchDigest == nil && hit.layeredLocation == nil && jumpToReference(hit.providerHadithId)
        }
        let searchRevision = layeredSearchRevision
        let locale = language
        guard let location = await session.searchLocation(hit, locale: locale),
            !Task.isCancelled, layeredSession === session, layeredSearchRevision == searchRevision, language == locale
        else { return false }
        let base = await session.referenceDigest
        guard !Task.isCancelled, layeredSession === session, layeredSearchRevision == searchRevision else {
            return false
        }
        openLayeredLocation(location)
        matchedSearchSource = hit.searchDigest.flatMap { $0 == base ? nil : (hit.canonicalId, $0) }
        arabicSearchPassage = hit.searchDigest == base ? hit.canonicalId : nil
        return true
    }

    // MARK: - English-text search (R6 round 3)

    /// One-shot read of the public `hadiths:searchEnglish` query over
    /// cached provider English text. Blank text returns [] without touching
    /// the backend; failures degrade to [] so the sheet stays quiet
    /// (the query deploys after this client task). The SDK has no one-shot
    /// query call, so this takes the first subscription emission.
    func searchEnglish(text: String, limit: Int = ReaderPrefetchTargets.defaultSearchLimit) async -> [EnglishSearchResult] {
        let queryText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !queryText.isEmpty, !isLayeredReading else { return [] }
        let clamped = max(1, min(25, limit))
        if let localContent { return localContent.search(queryText, clamped) }
        if let readerSnapshot { return readerSnapshot.search(queryText, limit: clamped) }
#if DEBUG
        if let searchForUITest { return EnglishSearchMapping.navigable(searchForUITest(queryText)) }
#endif
        do {
            for try await rows in convex.subscribe(
                to: "hadiths:searchEnglish",
                with: [
                    "text": queryText as ConvexEncodable?,
                    "collectionSlug": collectionSlug as ConvexEncodable?,
                    "limit": Double(clamped) as ConvexEncodable?,
                ],
                yielding: [EnglishSearchResult].self
            ).values {
                return EnglishSearchMapping.navigable(rows)
            }
        } catch {
            return []
        }
        return []
    }

    // MARK: - Adjacent-volume prefetch (R6 round 3)

    private func resetReading(preservingPendingTurn: Bool = false) {
        turnHistory = .init()
        matchedSearchSource = nil
        arabicSearchPassage = nil
        clearPublishedBlocks()
        retainedRenderedContext = nil
        if !preservingPendingTurn { cancelPendingTurn() }
        flushScrollProgress()
        pageGeneration += 1
        pageTask?.cancel()
        isLoadingPage = false
        translationTask?.cancel()
        publicationTask?.cancel()
        publicationDeadlineTask?.cancel()
        pageTask = nil
        translationTask = nil
        translationGeneration += 1
        pages = []
        pageIndex = 0
        translations = [:]
        curatedTranslations = [:]
        translationAllowances = [:]
        lastCapturedAnchor = nil
        lastCapturedNormalizedOffset = nil
        lastStableAnchor = nil
        lastStableRawPageOffset = 0
        lastStableNormalizedOffset = 0
        verticalLanding = nil
    }

    func setLanguage(_ code: String) {
        guard code != language else { return }
        matchedSearchSource = nil
        arabicSearchPassage = nil
        layeredSearchRevision += 1
        language = code
        cancelGenerationRequests()
        translationTask?.cancel()
        publicationTask?.cancel()
        publicationDeadlineTask?.cancel()
        translationGeneration += 1
        translations = [:]
        curatedTranslations = [:]
        translationAllowances = [:]
        scheduleTranslationsForCurrentPage()
    }

    // MARK: - Paging

    /// Loads reader page `index` (0-based) for the given volume. Pages before
    /// the requested one are filled with empty results so the page index
    /// stays aligned. When `jumpToHadithNumber` is set (deep link from
    /// Today/Saved/continue reading), the backend resolves the page that
    /// contains that hadith and it is placed at its true position.
    private func loadPage(_ index: Int, volumeId: String, jumpToHadithNumber: String? = nil) async {
        if isLoadingPage { return }
        pageLoadOperation = .page(index, volumeId, jumpToHadithNumber)
        isLoadingPage = true
        let generation = pageGeneration
        var shouldPrefetchNeighbor = false
        defer {
            if generation == pageGeneration {
                pageLoadOperation = nil
                isLoadingPage = false
                if shouldPrefetchNeighbor { prefetchForwardIfNeeded() }
            }
        }
        do {
#if DEBUG
            if Self.forceOfflineReader {
                throw OfflineFetchTimeout.timedOut
            }
#endif
            let request = ReaderPageContentStore.Request(collection: collectionSlug, volume: volumeId,
                index: index, target: jumpToHadithNumber)
            let result: ReaderPageResult
            if let cached = pageStore.cachedRequest(request) {
                result = cached
            } else {
                let unreachable = await backendUnreachable()
                guard generation == pageGeneration, !Task.isCancelled else { return }
                if unreachable {
                    if !useOfflinePage(index, volumeId: volumeId, jumpToHadithNumber: jumpToHadithNumber),
                       pages.isEmpty {
                        phase = .failed(.connection)
                    }
                    return
                }
                result = try await fetchReaderPage(index, volumeId: volumeId, targetHadithNumber: jumpToHadithNumber)
            }
            guard generation == pageGeneration, !Task.isCancelled else { return }
            if case .loadingOutline = phase, let topic = installedTopicLanding {
                guard
                    isCurrentTopicEntry(topic.scope),
                    result.items.contains(where: {
                        $0.provider == "layered" && $0.collectionSlug == topic.scope.collection
                            && $0.canonicalId == topic.location.canonicalId
                            && $0.layeredArabicIndexSHA256 == topic.location.indexSHA256
                    })
                else {
                    phase = .failed(.page)
                    return
                }
            }
            if case .loadingOutline = phase, hasExactEntryIdentity, !hasUniqueLanding(in: result) {
                pageStore.discardRejected(result, for: request)
                if !useOfflinePage(index, volumeId: volumeId, jumpToHadithNumber: jumpToHadithNumber) {
                    phase = .failed(.page)
                }
                return
            }
            if case .loadingOutline = phase, result.items.isEmpty {
                if !useOfflinePage(index, volumeId: volumeId, jumpToHadithNumber: jumpToHadithNumber) {
                    phase = .failed(.emptyPage)
                }
                return
            }
            if jumpToHadithNumber != nil {
                // The server picked the page; slot it at its real position
                // and land there. Earlier pages load on demand when the
                // reader swipes back onto them.
                let landingIndex = max(0, result.page - 1)
                while pages.count < landingIndex { pages.append(emptyPage()) }
                if pages.indices.contains(landingIndex) {
                    pages[landingIndex] = result
                } else {
                    pages.append(result)
                }
                phase = .reading
                let needsTranslationRefresh = pageIndex == landingIndex
                pageIndex = landingIndex
                requestEntryLanding(for: landingIndex)
                restoreCachedNeighbors()
                trimPageSlots()
                if needsTranslationRefresh { scheduleTranslationsForCurrentPage() }
                warmAdjacentVolumes()
                shouldPrefetchNeighbor = true
            } else {
                while pages.count < index { pages.append(emptyPage()) }
                if pages.indices.contains(index) {
                    pages[index] = result
                } else {
                    pages.append(result)
                }
                phase = .reading
                if pageIndex == index {
                    if verticalLanding == nil || verticalLanding?.landing == .header {
                        requestRecentLanding(for: index)
                    }
                    restoreCachedNeighbors()
                    trimPageSlots()
                    scheduleTranslationsForCurrentPage()
                    saveCurrentProgress()
                    warmAdjacentVolumes()
                    shouldPrefetchNeighbor = true
                }
            }
            trimPageSlots()
        } catch {
            guard generation == pageGeneration, !Task.isCancelled else { return }
            if !useOfflinePage(index, volumeId: volumeId, jumpToHadithNumber: jumpToHadithNumber),
               pages.isEmpty
            {
                #if DEBUG
                if await openDevelopmentSnapshot() || Task.isCancelled || generation != pageGeneration { return }
                #endif
                phase = .failed(OpeningFailure.page.resolving(error))
            }
        }
    }

    /// O2: when a page fetch fails and a verified dump is active, serve the
    /// page from disk with the same content-sized chunking. Positions still
    /// resolve by semantic anchor, so approximate page numbers never strand
    /// the reader. Returns false when no dump covers the request.
    @discardableResult
    private func useOfflinePage(_ index: Int, volumeId: String, jumpToHadithNumber: String?) -> Bool {
        guard installedTopicLanding == nil,
            jumpToHadithNumber != nil || !pages.contains(where: { !$0.isPlaceholder && !isLegacyPage($0) })
        else { return false }
        guard let result = offlinePayload(index, volumeId: volumeId, jumpToHadithNumber: jumpToHadithNumber),
              !result.items.isEmpty else { return false }
        if case .loadingOutline = phase, hasExactEntryIdentity, !hasUniqueLanding(in: result) {
            return false
        }
        usedOfflineForEntry = true
        let landingIndex = jumpToHadithNumber == nil ? index : max(0, result.page - 1)
        while pages.count < landingIndex { pages.append(emptyPage()) }
        if pages.indices.contains(landingIndex) {
            pages[landingIndex] = result
        } else {
            pages.append(result)
        }
        phase = .reading
        if jumpToHadithNumber != nil {
            pageIndex = landingIndex
            requestEntryLanding(for: landingIndex)
            return true
        }
        if pageIndex == index {
            if verticalLanding == nil {
                requestHeaderLanding(for: index)
            }
            saveCurrentProgress()
        }
        return true
    }

    private func offlinePayload(_ index: Int, volumeId: String, jumpToHadithNumber: String?) -> ReaderPageResult? {
        guard layeredSession == nil else { return nil }
        guard !isCuratedCollection, let store = offlineStore else { return nil }
        return store.offlinePage(
            slug: collectionSlug, volumeId: volumeId, page: index, locale: offlineLocale,
            targetHadith: jumpToHadithNumber, snapshot: readerSnapshot)
    }

    private func emptyPage() -> ReaderPageResult {
        ReaderPageResult(
            items: [], page: 0, pageSize: 0, totalPages: 0, hasMore: false,
            contentVersion: nil, paginationVersion: nil, pageKey: nil
        )
    }

    /// Swiping back onto a page that was skipped by a deep-link jump loads
    /// it on demand. Placeholder pages carry page == 0.
    private func loadCurrentPageIfNeeded() {
        guard !isLoadingPage, pages.indices.contains(pageIndex) else { return }
        guard pages[pageIndex].isPlaceholder, let volumeId = selectedVolumeId else { return }
        pageTask?.cancel()
        pageTask = Task { await loadPage(pageIndex, volumeId: volumeId) }
    }

    /// Loads the next reader page when the selection moves onto or within
    /// one page of the loaded edge. The selection may legitimately sit one
    /// past the last loaded page while its content is in flight.
    func prefetchForwardIfNeeded() {
        guard !isLoadingPage, let volumeId = selectedVolumeId else { return }
        guard pages.indices.contains(pageIndex), !isLegacyPage(pages[pageIndex]) else { return }
        guard let lastPage = pages.last, lastPage.hasMore else { return }
        guard pageIndex >= pages.count - 1 else { return }
        pageTask?.cancel()
        pageTask = Task { await loadPage(pages.count, volumeId: volumeId) }
    }

    private func cancelAdjacentWarming() {
        warmingGeneration += 1
        warmingTask?.cancel()
        warmingTask = nil
        preparedPublications = []
    }

    private struct PreparedNeighbor {
        let start: ReaderPassageWindow.TurnHistory.Start
        let row: ReaderHadith
        let session: ObjectIdentifier
        let scope: ReaderPassageWindow.TurnHistory.Scope
        let receipt: Int
        let language: String
        let channels: ReaderPassageWindow.Channels
        let arabicDigest: String
        let expiresAt: Double
        let publication: Publication?

        var blockDigests: [String] {
            [publication?.main, publication?.comparison].compactMap {
                if case .available(let block) = $0 { return block.digest }
                return nil
            }
        }
    }

    private func preparedPublication(for page: ReaderPageResult, session: LayeredReaderSession) -> PreparedNeighbor? {
        guard let start = ReaderPassageWindow.TurnHistory.Start(page), let row = page.items.first,
            let receipt = publicationReview.receipt, currentLibrarySession() == readingBinding,
            pageStore.isCompatible(page, collection: collectionSlug)
        else { return nil }
        let scope = turnScope
        let channels = readingChannels
        return preparedPublications.last {
            $0.start == start && $0.row == row && $0.session == ObjectIdentifier(session)
                && $0.scope == scope && $0.receipt == receipt && $0.language == language && $0.channels == channels
                && session.permitsPreparedReading(
                    arabicDigest: $0.arabicDigest, expiresAt: $0.expiresAt,
                    translationDigests: $0.blockDigests)
        }
    }

    func preparedReadingPublication(
        for row: ReaderHadith, in context: RenderedPageContext
    ) -> ReaderSizingPublication? {
        guard !isCommitted(context), context.generation == pageGeneration,
            context.storeGeneration == pageStore.contextVersion, context.payload.items.first == row,
            let session = layeredSession,
            let publication = preparedPublication(for: context.payload, session: session)?.publication
        else { return nil }
        return .init(main: publication.main, fallback: publication.fallback)
    }

    private func layeredWarmTargets() -> [(volume: String, index: Int)] {
        guard phase == .reading, let selected = selectedVolumeId,
            pages.indices.contains(pageIndex), !pages[pageIndex].isPlaceholder
        else { return [] }
        let page = pages[pageIndex]
        var edges: [(String, Int)] = []
        if nextTurnIndex < page.totalPages {
            edges.append((selected, nextTurnIndex))
        } else if let nextVolume {
            edges.append((nextVolume.volumeId, 0))
        }
        if previousTurnIndex >= 0 {
            edges.append((selected, previousTurnIndex))
        } else if let previousVolume {
            edges.append((previousVolume.volumeId, previousVolume.hadithCount - 1))
        }
        return edges
    }

    private func prepareNeighborPublication(
        _ page: ReaderPageResult, session: LayeredReaderSession, warming: Int, generation: Int
    ) async {
        guard let start = ReaderPassageWindow.TurnHistory.Start(page), let row = page.items.first,
            let receipt = publicationReview.receipt, translationsSettled,
            preparedPublication(for: page, session: session) == nil
        else { return }
        let scope = turnScope
        let locale = language
        let channels = readingChannels
        func current() -> Bool {
            !Task.isCancelled && warmingGeneration == warming && translationGeneration == generation
                && layeredSession === session && turnScope == scope && language == locale && readingChannels == channels
                && currentLibrarySession() == readingBinding && publicationReview.receipt == receipt
                && layeredWarmTargets().contains { $0.volume == start.volume && $0.index == start.index }
        }
        guard current(),
            let result = await readPublication(for: row, session: session, generation: generation, preview: true),
            current()
        else { return }
        func stable(_ outcome: PublishedReadingOutcome?) -> Bool {
            switch outcome {
            case .none, .available: true
            default: false
            }
        }
        let publication = stable(result.main) && stable(result.comparison) ? result : nil
        let blocks: [PublishedReadingBlock] = [publication?.main, publication?.comparison].compactMap {
            if case .available(let block) = $0 { return block }
            return nil
        }
        let digest = await session.referenceDigest
        let deadline = min(await session.deadline, blocks.map(\.expiresAt).min() ?? .infinity)
        guard current(), row.arabicManifestDigest == digest,
            await session.permitsRetainedReading([row], blocks: blocks), current(),
            session.permitsPreparedReading(
                arabicDigest: digest, expiresAt: deadline, translationDigests: blocks.map(\.digest))
        else { return }
        preparedPublications.removeAll { $0.start == start }
        preparedPublications.append(
            .init(
                start: start, row: row, session: ObjectIdentifier(session), scope: scope, receipt: receipt,
                language: locale, channels: channels, arabicDigest: digest, expiresAt: deadline,
                publication: publication))
        if preparedPublications.count > 2 { preparedPublications.removeFirst() }
        preparedPageRevision += 1
    }

    func warmAdjacentVolumes() {
        guard warmingTask == nil, !isReadingPartialEdition else { return }
        let session = layeredSession
        let targets: [(volume: String, index: Int)]
        if let session {
            targets = layeredWarmTargets().filter { edge in
                guard let cached = preparedPayload(volume: edge.0, index: edge.1) else { return true }
                return translationsSettled && publicationReview.receipt != nil
                    && preparedPublication(for: cached, session: session) == nil
            }
        } else {
            targets = ReaderPrefetchTargets.adjacentVolumeIds(volumes: volumes, selectedVolumeId: selectedVolumeId)
                .map { ($0, 0) }
        }
        guard !targets.isEmpty else { return }
        warmingGeneration += 1
        let generation = warmingGeneration
        let originVolume = selectedVolumeId
        let originIndex = pageIndex
        let originBoundary = activeWindow?.lastIndex
        warmingTask = Task { [weak self] in
            guard let self else { return }
            let translationGeneration = self.translationGeneration
            let canPrepare = self.translationsSettled
            let receipt = self.publicationReview.receipt
            if session != nil {
                let edges = self.layeredWarmTargets()
                self.preparedPublications.removeAll { prepared in
                    !edges.contains { $0.volume == prepared.start.volume && $0.index == prepared.start.index }
                }
            }
            defer {
                if generation == self.warmingGeneration {
                    self.warmingTask = nil
                    if session != nil, self.layeredSession === session,
                        self.selectedVolumeId != originVolume || self.pageIndex != originIndex
                            || self.activeWindow?.lastIndex != originBoundary
                            || self.translationGeneration != translationGeneration
                            || self.publicationReview.receipt != receipt
                            || (!canPrepare && self.translationsSettled)
                    {
                        self.warmAdjacentVolumes()
                    }
                }
            }
            var pages: [ReaderPageResult] = []
            for (volumeId, index) in targets {
                guard !Task.isCancelled, self.layeredSession === session else { return }
                let cached = self.preparedPayload(volume: volumeId, index: index)
                let page: ReaderPageResult?
                if let cached {
                    page = cached
                } else {
                    page = try? await self.fetchReaderPage(index, volumeId: volumeId)
                }
                if let page, generation == self.warmingGeneration, !Task.isCancelled,
                    self.layeredSession === session
                {
                    pages.append(page)
                    self.preparedPageRevision += 1
                    await self.loadLayeredVolumeTitle(volumeId, cachedOnly: true)
                }
            }
            guard let session, self.translationsSettled else { return }
            for page in pages {
                await self.prepareNeighborPublication(
                    page, session: session, warming: generation, generation: translationGeneration)
            }
        }
    }

    // MARK: - Translations

    func retryLocalTranslations() {
        guard isLocalPreview else { return }
        scheduleTranslationsForCurrentPage()
    }

    private func clearPublishedBlocks() {
        clearOpenedTranslation()
        privateTranslation.close()
        passageWindow = nil
        translationsSettled = false
        scheduledChannels = nil
        mainOutcomes = [:]
        comparisonOutcomes = [:]
        fallbackPassages = []
    }

    private func schedulePublishedReading(_ rows: [ReaderHadith], session: LayeredReaderSession) {
        translationTask?.cancel()
        publicationDeadlineTask?.cancel()
        if let anchor = lastStableAnchor, let active = activeWindow?.page(for: anchor),
            active.page - 1 != pageIndex
        {
            let index = active.page - 1
            while pages.count <= index { pages.append(emptyPage()) }
            pages[index] = active
            pageIndex = index
            return
        }
        let scope = turnScope
        let origin = pages[pageIndex]
        let retained = turnHistory.returning(to: origin, in: scope, accessReceipt: publicationReview.receipt)
        let prepared = preparedPublication(for: origin, session: session)?.publication
        clearPublishedBlocks()
        passageWindow = ReaderPassageWindow(origin)
        scheduledChannels = readingChannels
        translations = [:]
        translationGeneration += 1
        let generation = translationGeneration
        let restoring = lastStableNormalizedOffset > 0 && rows.contains { $0 == lastStableAnchor }
        if let prepared, let row = origin.items.first {
            applyPublication(prepared, to: row)
        }
        if prepared != nil, retained == nil, rows.count == 1 {
            translationsSettled = true
            resolveSettledPassage()
            if restoring, verticalLanding == nil { reanchorAfterLayoutChange() }
            queueGuestPositionAfterPublication()
            warmAdjacentVolumes()
            return
        }
        translationTask = Task { [weak self] in
            if let retained, let self {
                let blocks: [PublishedReadingBlock] =
                    (Array(retained.main.values) + Array(retained.comparison.values)).compactMap {
                        if case .available(let block) = $0 { return block }
                        return nil
                    }
                let permitted = await session.permitsRetainedReading(retained.window.rows, blocks: blocks)
                guard !Task.isCancelled, translationGeneration == generation, layeredSession === session,
                    currentLibrarySession() == readingBinding, passageWindow?.starts(at: origin) == true
                else { return }
                if permitted, turnScope == scope, publicationReview.receipt == retained.accessReceipt {
                    passageWindow = retained.window
                    mainOutcomes = retained.main
                    comparisonOutcomes = retained.comparison
                    fallbackPassages = retained.fallback
                    for (key, outcome) in retained.main {
                        if case .available(let block) = outcome { translations[key] = .loaded(block.text) }
                    }
                    translationsSettled = true
                    schedulePublishedExpiry()
                    resolveSettledPassage()
                    if restoring, verticalLanding == nil { reanchorAfterLayoutChange() }
                    queueGuestPositionAfterPublication()
                    warmAdjacentVolumes()
                    return
                }
            }
            for row in rows {
                if let self, row == origin.items.first,
                    let stillPrepared = self.preparedPublication(for: origin, session: session)?.publication
                {
                    self.applyPublication(stillPrepared, to: row)
                    continue
                }
                guard
                    let resolved = await self?.readPublication(
                        for: row, session: session, generation: generation, showPrimaryImmediately: true),
                    !Task.isCancelled, self?.translationGeneration == generation
                else { return }
                self?.comparisonOutcomes[row.internalId] = resolved.comparison
                if resolved.comparison != nil { self?.schedulePublishedExpiry() }
            }
            self?.translationsSettled = true
            self?.resolveSettledPassage()
            if restoring, self?.verticalLanding == nil { self?.reanchorAfterLayoutChange() }
            self?.queueGuestPositionAfterPublication()
            self?.warmAdjacentVolumes()
        }
    }

    private func queueGuestPositionAfterPublication() {
        guard phase == .reading, verticalLanding == nil, pages.indices.contains(pageIndex),
            offlineStore?.permitsLocalLayeredDiscovery == true, !isSignedIn(), layeredSession != nil
        else { return }
        let page = pages[pageIndex]
        guard
            let passage = lastStableAnchor.flatMap({ anchor in
                page.items.first(where: { $0.internalId == anchor.internalId })
            }) ?? page.items.first, passage.provider == "layered"
        else { return }
        let hasStablePosition = lastStableAnchor?.internalId == passage.internalId
        saveProgress(
            anchor: passage, page: page,
            rawPageOffset: hasStablePosition ? lastStableRawPageOffset : 0,
            normalizedOffset: hasStablePosition ? lastStableNormalizedOffset : 0,
            coalescingScroll: true
        )
    }

    private struct Publication {
        var main: PublishedReadingOutcome?
        var comparison: PublishedReadingOutcome?
        var fallback = false
    }

    private func readPublication(
        for row: ReaderHadith, session: LayeredReaderSession, generation: Int,
        showPrimaryImmediately: Bool = false, preview: Bool = false
    ) async -> Publication? {
        let locale = language
        let profile = publishedProfile
        let channels = readingChannels
        let retained = guestPosition.flatMap { position in
            guestPrimaryPinned && position.canonicalID == row.canonicalId && position.language == locale
                && !hasReboundReadingAccount
                ? position.translation?.manifestDigest : nil
        }
        let topic = installedTopicLanding?.scope
        let topicDigest = topic.flatMap { scope in
            scope.locale == locale && isCurrentTopicEntry(scope) ? scope.requiredTranslationDigest : nil
        }
        let pinned =
            topicDigest ?? (matchedSearchSource?.canonical == row.canonicalId ? matchedSearchSource?.digest : retained)
        let preference = pinned == nil ? profile.preferred[locale] : nil
        func current() -> Bool {
            !Task.isCancelled && translationGeneration == generation && layeredSession === session
                && currentLibrarySession() == readingBinding && readingChannels == channels
        }
        guard current() else { return nil }
        var result = Publication()
        var actual: PublishedReadingBlock?
        if channels.readsPrimary(language: locale, exactSearchHit: pinned != nil) {
            do {
                (actual, result.fallback) = try await session.readPrimary(
                    row, locale: locale, preference: preference, pinned: pinned,
                    allowFallback: topic == nil && profile.allowsResolution(for: locale), choices: publishedChoices,
                    preview: preview)
                result.main = actual.map(PublishedReadingOutcome.available) ?? .unavailable(.unavailable)
            } catch { result.main = .unavailable(.init(error)) }
            guard current() else { return nil }
        }
        if showPrimaryImmediately { applyPublication(result, to: row) }
        if channels.translation, let second = profile.comparison {
            do {
                let block = try await session.readPublished(
                    row, locale: second.locale, choice: second, role: .comparison, preview: preview)
                if block.digest != actual?.digest { result.comparison = .available(block) }
            } catch { result.comparison = .unavailable(.init(error)) }
            guard current() else { return nil }
        }
        if let actual, actual.expiresAt <= Date.now.timeIntervalSince1970 * 1000 {
            result.main = .unavailable(.accessUnavailable)
            result.fallback = false
        }
        return result
    }

    private func applyPublication(_ result: Publication, to row: ReaderHadith) {
        let key = row.internalId
        mainOutcomes[key] = result.main
        comparisonOutcomes[key] = result.comparison
        if case .available(let actual)? = result.main {
            translations[key] = .loaded(actual.text)
        } else {
            translations[key] = nil
        }
        if result.fallback { fallbackPassages.insert(key) } else { fallbackPassages.remove(key) }
        schedulePublishedExpiry()
    }

    private func schedulePublishedExpiry() {
        publicationDeadlineTask?.cancel()
        let deadlines = (Array(mainOutcomes.values) + Array(comparisonOutcomes.values)).compactMap {
            outcome -> Double? in
            if case .available(let block) = outcome { block.expiresAt } else { nil }
        }
        guard let next = deadlines.min() else { return }
        publicationDeadlineTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, next / 1000 - Date.now.timeIntervalSince1970))) } catch {
                return
            }
            guard let self else { return }
            let now = Date.now.timeIntervalSince1970 * 1000
            for (key, outcome) in mainOutcomes {
                if case .available(let block) = outcome, block.expiresAt <= now {
                    mainOutcomes[key] = .unavailable(.accessUnavailable)
                    translations[key] = nil
                }
            }
            for (key, outcome) in comparisonOutcomes {
                if case .available(let block) = outcome, block.expiresAt <= now {
                    comparisonOutcomes[key] = .unavailable(.accessUnavailable)
                }
            }
            schedulePublishedExpiry()
        }
    }

    private func scheduleTranslationsForCurrentPage() {
        guard pages.indices.contains(pageIndex) else { return }
        let hadiths = pages[pageIndex].items
        guard !hadiths.isEmpty else { return }
        if let layeredSession {
            schedulePublishedReading(hadiths, session: layeredSession)
            return
        }
        if let localContent {
            translationTask?.cancel()
            let requested = language
            localTranslationSources = [:]
            for hadith in hadiths { translations[hadith.internalId] = .loading }
            translationTask = Task { [weak self] in
                do {
                    let result = try await localContent.translations(hadiths, requested)
                    guard let self, !Task.isCancelled, language == requested else { return }
                    localTranslationSources = result.mapValues(\.sourceLabel)
                    for hadith in hadiths {
                        let key = hadith.internalId
                        translations[key] = result[key]?.text.map(TranslationState.loaded)
                    }
                } catch {
                    guard let self, !Task.isCancelled, language == requested else { return }
                    for hadith in hadiths {
                        translations[hadith.internalId] = .failed(.failed("The local translation could not be read."))
                    }
                }
            }
            return
        }
        if isCuratedCollection {
            for hadith in hadiths {
                if let translation = hadith.sourceEditions?[language]?.first?.translation(
                    canonicalId: hadith.canonicalId)
                {
                    translations[hadith.internalId] = .loaded(translation)
                }
            }
            scheduleCuratedTranslations(for: hadiths)
            return
        }
        translationGeneration += 1
        let generation = translationGeneration
        let requestedLanguage = language
        translationTask?.cancel()
        translationTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await rows in convex.subscribe(to: "translations:getReaderDefaults", with: [
                    "hadithInternalIds": hadiths.map(\.internalId), "language": requestedLanguage,
                ], yielding: [ReaderDefaultTranslation].self).values {
                    guard generation == translationGeneration, !Task.isCancelled else { return }
                    for row in rows {
                        if let stored = row.translation {
                            translations[row.hadithInternalId] = .loaded(stored.readerTranslation)
                        }
                    }
                    watchLoadedPublications()
                    break
                }
            } catch { /* Cached/offline/provider reading stays available. */ }
        }
    }

    private func scheduleCuratedTranslations(for hadiths: [ReaderHadith]) {
        cancelGenerationRequests()
        translationTask?.cancel()
        publicationDeadlineTask?.cancel()
        translationGeneration += 1
        let generation = translationGeneration
        curatedTranslations = [:]
        guard let manifest = developmentManifest, manifest.offlineAccessUntil != nil, language != "ar" else { return }
        let requestedLanguage = language
        let unresolved = Array(hadiths.filter { $0.sourceEditions?[requestedLanguage]?.first?.text == nil }.prefix(10))
        guard !unresolved.isEmpty else { return }
        let fallback = Dictionary(
            uniqueKeysWithValues: unresolved.map {
                ($0.internalId, CuratedTranslationState(state: .unavailable))
            })
        curatedTranslations = fallback.mapValues { _ in CuratedTranslationState(state: .checking) }
        publicationDeadlineTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard let self, !Task.isCancelled, translationGeneration == generation else { return }
            curatedTranslations = fallback
        }
        translationTask = Task { [weak self] in
            let offline = await Self.networkIsOffline()
            guard let self, !Task.isCancelled, translationGeneration == generation else { return }
            if offline {
                publicationDeadlineTask?.cancel()
                useInstalledTranslations(
                    manifest, language: requestedLanguage, hadiths: unresolved, generation: generation)
                return
            }
            let originals = Dictionary(
                uniqueKeysWithValues: unresolved.map {
                    ($0.canonicalId, OfflineDumpValidation.sha256Hex(Data($0.arabicText.utf8)))
                })
            do {
                let rows = convex.subscribe(
                    to: "v2Translations:resolve",
                    with: [
                        "collectionSlug": manifest.collectionSlug, "contentVersion": manifest.contentVersion,
                        "canonicalIds": unresolved.map(\.canonicalId), "locale": requestedLanguage,
                    ], yielding: [CuratedTranslationLookup].self)
                for try await result in rows.values {
                    guard !Task.isCancelled, translationGeneration == generation else { return }
                    let byId = Dictionary(
                        result.map { ($0.canonicalId, $0.outcome) }, uniquingKeysWith: { first, _ in first })
                    let now = Date().timeIntervalSince1970 * 1000
                    curatedTranslations = Dictionary(
                        uniqueKeysWithValues: unresolved.map { hadith in
                            let found = byId[hadith.canonicalId]
                            if let found, found.state == .missing { return (hadith.internalId, found) }
                            if let found, found.state == .shared, let shared = found.translation,
                                shared.originalRevision == originals[hadith.canonicalId],
                                shared.locale == requestedLanguage, shared.validUntil > now
                            {
                                return (hadith.internalId, found)
                            }
                            return (hadith.internalId, CuratedTranslationState(state: .unavailable))
                        })
                    scheduleCuratedTranslationExpiry(generation: generation)
                }
            } catch {}
            let disconnected = await Self.networkIsOffline()
            guard !Task.isCancelled, translationGeneration == generation else { return }
            publicationDeadlineTask?.cancel()
            if disconnected {
                useInstalledTranslations(
                    manifest, language: requestedLanguage, hadiths: unresolved, generation: generation)
            } else {
                curatedTranslations = fallback
            }
        }
    }

    private func useInstalledTranslations(
        _ manifest: OfflineManifest, language: String, hadiths: [ReaderHadith], generation: Int
    ) {
        let installed =
            offlineStore?.installedSharedTranslations(manifest: manifest, locale: language, hadiths: hadiths) ?? [:]
        curatedTranslations = Dictionary(
            uniqueKeysWithValues: hadiths.map {
                ($0.internalId, installed[$0.internalId] ?? CuratedTranslationState(state: .offline))
            })
        scheduleCuratedTranslationExpiry(generation: generation, expiredState: .offline)
    }

    private func scheduleCuratedTranslationExpiry(
        generation: Int, expiredState: CuratedTranslationState.State = .unavailable
    ) {
        publicationDeadlineTask?.cancel()
        publicationDeadlineTask = Task { [weak self] in
            while let deadline = self?.curatedTranslations.values.compactMap({ $0.translation?.validUntil }).min() {
                try? await Task.sleep(for: .seconds(max(0, deadline / 1000 - Date().timeIntervalSince1970)))
                guard let self, !Task.isCancelled, translationGeneration == generation else { return }
                let now = Date().timeIntervalSince1970 * 1000
                curatedTranslations = curatedTranslations.mapValues { value in
                    guard let expiry = value.translation?.validUntil, expiry <= now else { return value }
                    return CuratedTranslationState(state: expiredState)
                }
            }
        }
    }

    private func generateCuratedTranslation(_ hadith: ReaderHadith, requestedLanguage: String) async {
        let id = hadith.internalId
        guard let manifest = developmentManifest, manifest.offlineAccessUntil != nil,
            curatedTranslations[id]?.generationAvailable == true
        else { return }
        guard isSignedIn(), let account = Clerk.shared.user?.id else {
            translations[id] = .failed(.requiresSignIn)
            return
        }
        let target = CuratedGenerationTarget(
            collectionSlug: manifest.collectionSlug, contentVersion: manifest.contentVersion,
            canonicalId: hadith.canonicalId, locale: requestedLanguage)
        let digest = OfflineDumpValidation.sha256Hex(Data(hadith.arabicText.utf8))
        let epoch = generationRequestEpoch
        func isCurrent() -> Bool {
            !Task.isCancelled && generationRequestEpoch == epoch && language == requestedLanguage && isSignedIn()
                && Clerk.shared.user?.id == account && developmentManifest?.contentVersion == target.contentVersion
                && currentPageHadiths.contains { $0.internalId == id }
        }
        translations[id] = nil
        curatedGeneration[id] = nil
        startingCuratedGeneration.insert(id)
        defer {
            if epoch == generationRequestEpoch {
                startingCuratedGeneration.remove(id)
                curatedJobIds[id] = nil
            }
        }
        do {
            let arguments = try await GenerationRequest.curatedArguments(target: target, convex: convex)
            guard isCurrent(), let arguments else { return }
            let admission: CuratedGenerationAdmission = try await convex.action(
                "actions/v2TranslationGeneration:start", with: arguments)
            guard isCurrent(), admission.kind == "job", let jobId = admission.jobId else { return }
            curatedJobIds[id] = jobId
            for try await event in convex.subscribe(
                to: "v2TranslationJobs:status", with: ["jobId": jobId], yielding: CuratedGenerationUpdate?.self
            ).values {
                guard isCurrent() else { return }
                guard let event, event.target == target, event.originalRevision == digest else {
                    curatedGeneration[id] = nil
                    return
                }
                startingCuratedGeneration.remove(id)
                if let result = event.result, result.expiresAt <= Date().timeIntervalSince1970 * 1000 {
                    curatedGeneration[id] = nil
                } else {
                    curatedGeneration[id] = event
                }
                if event.phase == .failed || event.phase == .cancelled || event.phase == .superseded { return }
            }
            if isCurrent() { curatedGeneration[id] = nil }
        } catch {
            if isCurrent(), !(error is CancellationError) {
                curatedGeneration[id] = nil
                translations[id] = .failed(TranslationFailure(error: error))
                await refreshTranslationAllowance(for: id, language: requestedLanguage, accountId: account)
            }
        }
    }

    func cancelCuratedGeneration(for hadith: ReaderHadith) {
        guard let jobId = curatedJobIds[hadith.internalId] else { return }
        Task {
            let _: Bool? = try? await convex.mutation("v2TranslationJobs:cancel", with: ["jobId": jobId])
        }
    }

    private static func networkIsOffline() async -> Bool {
        if AutomationContext.allows("-reader.offlineOverlayFixture") { return true }
        let monitor = NWPathMonitor()
        let (paths, continuation) = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
        monitor.pathUpdateHandler = { path in
            continuation.yield(path.status == .unsatisfied)
            continuation.finish()
        }
        monitor.start(queue: .global(qos: .utility))
        defer { monitor.cancel() }
        return await paths.first(where: { _ in true }) ?? false
    }

    private func generateTranslation(_ hadith: ReaderHadith, requestedLanguage: String) async {
        guard hadith.sourceEditions == nil else { return }
        #if DEBUG
        if let translationFixture {
            translations[hadith.internalId] = .loading
            if let (state, allowance) = try? await translationFixture(hadith),
               !Task.isCancelled, requestedLanguage == language {
                seedQ1TranslationForUITest(id: hadith.internalId, state: state, allowance: allowance)
            }
            return
        }
#endif
        analytics?.record(.translationResultStarted)
        let id = hadith.internalId
        let requestedAccountId = Clerk.shared.user?.id
        func isCurrent() -> Bool {
            !Task.isCancelled && language == requestedLanguage && Clerk.shared.user?.id == requestedAccountId
        }
        guard isSignedIn() else { translations[id] = .failed(.requiresSignIn); analytics?.record(.translationResultSignInRequired); return }
        translations[id] = .loading
        do {
            // An action retry can reuse a result even if device proof is unavailable.
            let stored = try? await convex.subscribe(to: "translations:getDefaultForProviderRef", with: [
                "provider": hadith.provider, "collectionSlug": hadith.collectionSlug,
                "providerHadithId": hadith.providerHadithId, "language": requestedLanguage,
            ], yielding: StoredReaderTranslation?.self).values.first(where: { _ in true })
            if let stored = stored ?? nil {
                guard isCurrent() else { return }
                translations[id] = .loaded(stored.readerTranslation)
                analytics?.record(.translationResultCache)
                watchLoadedPublications()
                await refreshTranslationAllowance(for: id, language: requestedLanguage, accountId: requestedAccountId)
                return
            }
            await refreshTranslationAllowance(for: id, language: requestedLanguage, accountId: requestedAccountId)
            guard isCurrent() else { return }
            let arguments = try await GenerationRequest.arguments(hadithId: id, language: requestedLanguage, convex: convex)
            guard isCurrent() else { return }
            let result: ReaderTranslation = try await convex.action("actions/ai:translateHadith", with: arguments)
            guard isCurrent() else { return }
            translations[id] = .loaded(result)
            analytics?.record(result.cached ? .translationResultCache : .translationResultGenerated)
            watchLoadedPublications()
        } catch {
            guard isCurrent(), !(error is CancellationError) else { return }
            translations[id] = .failed(TranslationFailure(error: error))
            switch TranslationFailure(error: error) {
            case .quotaExceeded: analytics?.record(.translationResultQuota)
            case .requiresSignIn: analytics?.record(.translationResultSignInRequired)
            case .failed: analytics?.record(.translationResultFailed)
            }
        }
        await refreshTranslationAllowance(for: id, language: requestedLanguage, accountId: requestedAccountId)
    }

    private func refreshTranslationAllowance(for id: String, language requestedLanguage: String, accountId: String?) async {
        guard let accountId else { return }
        if let allowance: TranslationAllowance = try? await convex.mutation(
            "quotas:readTranslationAllowance", with: ["expectedAccountId": accountId])
        {
            guard !Task.isCancelled else { return }
            guard language == requestedLanguage, Clerk.shared.user?.id == accountId, isSignedIn() else { return }
            translationAllowances[id] = allowance
        }
    }

    private func watchLoadedPublications() {
        guard !isLocalPreview else { return }
        publicationTask?.cancel()
        publicationDeadlineTask?.cancel()
        let entries = translations.compactMap { key, state -> (String, String)? in
            if case .loaded(let translation) = state { return (key, translation.translationId) }
            return nil
        }.sorted { $0.0 < $1.0 }
        let observed = Array(entries.suffix(40))
        for entry in entries.dropLast(observed.count) { translations.removeValue(forKey: entry.0) }
        guard !observed.isEmpty else { return }
        publicationTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await statuses in convex.subscribe(to: "translations:watchPublications", with: ["translationIds": observed.map(\.1)], yielding: [PublicationAvailability].self).values {
                    guard !Task.isCancelled else { return }
                    applyPublicationAvailability(statuses)
                    publicationDeadlineTask?.cancel()
                    if statuses.contains(where: { $0.validUntil != nil }) {
                        publicationDeadlineTask = Task { [weak self] in
                            while let deadline = statuses.compactMap(\.validUntil).filter({ $0 > Date().timeIntervalSince1970 * 1000 }).min() {
                                let delay = max(0, deadline / 1000 - Date().timeIntervalSince1970)
                                try? await Task.sleep(for: .seconds(delay))
                                guard !Task.isCancelled else { return }
                                self?.applyPublicationAvailability(statuses)
                            }
                        }
                    }
                }
                if !Task.isCancelled { for entry in observed { translations.removeValue(forKey: entry.0) } }
            } catch {
                guard !Task.isCancelled else { return }
                for entry in observed { translations.removeValue(forKey: entry.0) }
            }
        }
    }

    func applyPublicationAvailability(_ statuses: [PublicationAvailability], now: Double = Date().timeIntervalSince1970 * 1000) {
        translations = ReaderPublicationPolicy.keepingAvailable(translations, statuses: statuses, now: now)
    }

    /// The only path that creates new reader translations.
    func retryTranslation(for hadith: ReaderHadith) {
        guard !isLayeredReading else { return }
        guard generationTasks[hadith.internalId] == nil else { return }
        let requestedLanguage = language
        let epoch = generationRequestEpoch
        generationTasks[hadith.internalId] = Task { [weak self] in
            guard let self else { return }
            defer {
                if epoch == generationRequestEpoch { generationTasks.removeValue(forKey: hadith.internalId) }
            }
            guard !Task.isCancelled else { return }
            if hadith.sourceEditions != nil {
                await generateCuratedTranslation(hadith, requestedLanguage: requestedLanguage)
            } else {
                await generateTranslation(hadith, requestedLanguage: requestedLanguage)
            }
        }
    }

    func resetTranslationRequestsForAccount() {
        if layeredSession != nil { closeCuratedReading() }
        cancelScrollProgress()
        translationAllowances = [:]
        translations = translations.filter { _, state in
            if case .loaded = state { return true }
            return false
        }
        cancelGenerationRequests()
    }

    private func cancelGenerationRequests() {
        clearOpenedTranslation()
        privateTranslation.close()
        generationRequestEpoch += 1
        for task in generationTasks.values { task.cancel() }
        generationTasks = [:]
        curatedGeneration = [:]
        startingCuratedGeneration = []
        curatedJobIds = [:]
    }

    var hasQuotaFailure: Bool {
        translations.values.contains { state in
            if case .failed(.quotaExceeded) = state { return true }
            return false
        }
    }

    /// Purchase retry resumes only the hadiths explicitly rejected at quota.
    func retryTranslationsAfterPurchase() {
        let requested = currentPageHadiths.filter { hadith in
            if case .failed(.quotaExceeded) = translations[hadith.internalId] { return true }
            return false
        }
        for hadith in requested { retryTranslation(for: hadith) }
    }

    // MARK: - Translation contributions

    var canContribute: Bool { isSignedIn() }

    func reportTranslation(_ translation: ReaderTranslation, reason: String) async throws {
        let _: TranslationReportResult = try await convex.action(
            "actions/ai:reportTranslation",
            with: [
                "translationId": translation.translationId as ConvexEncodable?,
                "reason": reason as ConvexEncodable?,
            ]
        )
    }

    func correctionTarget(
        for hadith: ReaderHadith, translation: CuratedTranslationState.Shared
    ) -> CuratedCorrectionTarget? {
        guard let manifest = developmentManifest, manifest.collectionSlug == hadith.collectionSlug else {
            return nil
        }
        return CuratedCorrectionTarget(
            passage: CuratedGenerationTarget(
                collectionSlug: manifest.collectionSlug, contentVersion: manifest.contentVersion,
                canonicalId: hadith.canonicalId, locale: translation.locale
            ),
            originalRevision: translation.originalRevision, revisionId: translation.revisionId
        )
    }

    func sharedTranslationReport(
        for hadith: ReaderHadith, translation: CuratedTranslationState.Shared
    ) -> ((String) async throws -> Void)? {
        guard isSignedIn(), let account = Clerk.shared.user?.id,
            let target = correctionTarget(for: hadith, translation: translation)
        else { return nil }
        return { reason in
            guard self.isSignedIn(), Clerk.shared.user?.id == account else {
                throw ClientError.ServerError(msg: "V2_TRANSLATION_REPORT_SIGN_IN")
            }
            var arguments = target.arguments
            arguments["expectedSubject"] = account
            arguments["reason"] = reason
            let _: TranslationReportResult = try await self.convex.mutation(
                "v2Translations:reportShared", with: arguments
            )
        }
    }

    // MARK: - Saved data (bookmarks / favorites / notes / progress)

    func ref(for hadith: ReaderHadith) -> HadithRef {
        let collection = hadith.layeredLegacyAnchor?.collectionSlug ?? hadith.collectionSlug
        return HadithRef(
            hadithId: hadith._id,
            collectionSlug: collection,
            collectionName: hadith.collectionName,
            volumeId: collection == hadith.collectionSlug ? hadith.volumeId : nil,
            hadithNumber: hadith.layeredLegacyAnchor?.providerHadithId ?? hadith.providerHadithId,
            arabicText: hadith.arabicText,
            englishText: hadith.englishText,
            referenceDisplay: hadith.referenceDisplay,
            provider: hadith.shareAnchor?.provider
        )
    }

    func isBookmarked(_ hadith: ReaderHadith) -> Bool {
        #if DEBUG
        if uitestSavedStateSeeded { return uitestBookmarkedIds.contains(hadith._id) }
        #endif
        return library?.isBookmarked(hadithId: hadith._id) ?? false
    }

    func isFavorite(_ hadith: ReaderHadith) -> Bool {
        #if DEBUG
        if uitestSavedStateSeeded { return uitestFavoritedIds.contains(hadith._id) }
        #endif
        return library?.isFavorite(hadithId: hadith._id) ?? false
    }

    func savedItem(for hadith: ReaderHadith) -> SavedItemEntry? {
        library?.savedItems.first { $0.hadithId == hadith._id }
    }

    func restoreBookmark(_ hadith: ReaderHadith, createdAt: Date) { library?.restoreBookmark(ref(for: hadith), createdAt: createdAt) }
    func restoreFavorite(_ hadith: ReaderHadith, createdAt: Date) { library?.restoreFavorite(ref(for: hadith), createdAt: createdAt) }

    func toggleBookmark(_ hadith: ReaderHadith) {
        guard maySave(hadith) else { return }
        let adding = !isBookmarked(hadith)
        library?.toggleBookmark(ref(for: hadith))
        ReaderHapticDispatcher.trigger(adding ? .bookmarkAdd : .bookmarkRemove)
    }

    func toggleFavorite(_ hadith: ReaderHadith) {
        guard maySave(hadith) else { return }
        let adding = !isFavorite(hadith)
        library?.toggleFavorite(ref(for: hadith))
        ReaderHapticDispatcher.trigger(adding ? .favoriteAdd : .favoriteRemove)
    }

    var libraryActionScope: UUID? { library?.actionScope }
    func isLibraryActionCurrent(_ captured: UUID?) -> Bool { library?.isActionCurrent(captured) ?? false }

    private func maySave(_ hadith: ReaderHadith) -> Bool {
        hadith.provider != "layered" || hadith.layeredLegacyAnchor != nil
    }

    @discardableResult func saveNote(_ hadith: ReaderHadith, content: String) -> Bool {
        guard maySave(hadith) else { return false }
        return library?.saveNote(ref(for: hadith), content: content) ?? false
    }

    func noteContent(for hadith: ReaderHadith) -> String? {
        #if DEBUG
        if uitestSavedStateSeeded, uitestNotedIds.contains(hadith._id) { return "Fixture note" }
        #endif
        return library?.notes.first { $0.hadith?.hadithId == hadith._id }?.noteContent
    }

    /// Persists the position of the first hadith on the current page. Runs
    /// on every page turn and when the reader closes; the backend upserts
    /// per collection so repeats stay cheap.
    func saveCurrentProgress() {
        saveCurrentProgress(capturedAt: nil)
    }

    private func saveCurrentProgress(capturedAt: Double?) {
        cancelScrollProgress()
        guard phase == .reading, pages.indices.contains(pageIndex) else { return }
        let page = lastStableAnchor.flatMap { activeWindow?.page(for: $0) } ?? pages[pageIndex]
        guard let first = page.items.first else { return }
        let effectivePosition = recentPosition(for: pageIndex)?.position ?? restoredPosition
        let restoredHadith = effectivePosition.flatMap { position in
            page.items.first(where: {
                $0.layeredLegacyAnchor == position.anchor
                    || ($0.provider == position.anchor.provider && $0.collectionSlug == position.anchor.collectionSlug
                        && $0.providerHadithId == position.anchor.providerHadithId)
            })
        }
        let landingHadith = landingHadithNumber.flatMap { number in
            if isDailyLandingNumber(number) {
                return page.items.first(where: matchesDailyLanding)
            }
            return page.items.first { $0.providerHadithId == number }
        }
        let stableHadith = lastStableAnchor.flatMap { stable in
            page.items.first { $0.internalId == stable.internalId }
        }
        let rawPageOffset: Double
        let normalizedOffset: Double
        if stableHadith != nil {
            rawPageOffset = lastStableRawPageOffset
            normalizedOffset = lastStableNormalizedOffset
        } else if restoredHadith != nil {
            rawPageOffset = effectivePosition?.rawPageOffset ?? 0
            normalizedOffset = effectivePosition?.normalizedOffset ?? 0
        } else {
            rawPageOffset = 0
            normalizedOffset = 0
        }
        saveProgress(
            anchor: stableHadith ?? restoredHadith ?? landingHadith ?? first,
            page: page,
            rawPageOffset: rawPageOffset,
            normalizedOffset: normalizedOffset,
            capturedAt: capturedAt
        )
    }

    func setViewportActive(_ active: Bool, id: UUID) {
        if active {
            activeViewportIDs.insert(id)
            library?.setReaderViewportActive(true, id: id)
        } else if activeViewportIDs.remove(id) != nil {
            lastViewportMotionUptime = ProcessInfo.processInfo.systemUptime
            library?.setReaderViewportActive(false, id: id)
        }
    }

    func endViewportInteractions() {
        guard !activeViewportIDs.isEmpty else { return }
        let active = activeViewportIDs
        activeViewportIDs.removeAll()
        lastViewportMotionUptime = ProcessInfo.processInfo.systemUptime
        for id in active { library?.setReaderViewportActive(false, id: id) }
    }

    /// The scroll view reports its leading visible hadith after it has settled.
    /// Tiny layout updates are ignored so reading does not create a write storm.
    func captureStableScroll(
        hadiths: [ReaderHadith],
        leadingIndex: Int,
        rawPageOffset: Double,
        normalizedOffset: Double,
        atHeader: Bool = false,
        viewport: ReaderViewportSnapshot? = nil
    ) {
        guard verticalLanding == nil else { return }
        if !translationsSettled, let anchor = lastStableAnchor, activeWindow?.page(for: anchor) != nil { return }
        guard hadiths.indices.contains(leadingIndex),
            hadiths.map(\.internalId) == currentPageHadiths.map(\.internalId),
            let page = backingPage(for: hadiths[leadingIndex])
        else { return }
        lastViewportMotionUptime = ProcessInfo.processInfo.systemUptime
        library?.noteReaderViewportMotion(at: lastViewportMotionUptime)
        let anchor = hadiths[leadingIndex]
        let clamped = min(1, max(0, normalizedOffset))
        lastStableAnchor = anchor
        lastStableRawPageOffset = max(0, rawPageOffset)
        lastStableNormalizedOffset = clamped
        rememberPosition(anchor: anchor, page: page, normalizedOffset: clamped, atHeader: atHeader, viewport: viewport)
        let capturedAt = nextPositionUpdatedAt()
        if pendingScrollSave != nil { pendingScrollSave?.updatedAt = capturedAt }
        if lastCapturedAnchor == anchor.internalId,
           let lastCapturedNormalizedOffset,
           abs(lastCapturedNormalizedOffset - clamped) < 0.02 {
            return
        }
        lastCapturedAnchor = anchor.internalId
        lastCapturedNormalizedOffset = clamped
        saveProgress(
            anchor: anchor,
            page: page,
            rawPageOffset: max(0, rawPageOffset),
            normalizedOffset: clamped,
            coalescingScroll: true,
            capturedAt: capturedAt
        )
    }

    private func requestHeaderLanding(for page: Int) {
        guard let volumeId = selectedVolumeId else { return }
        requestVerticalLanding(.header, volumeId: volumeId, page: page)
    }

    /// Explicit entry targets take priority over temporary recent-page positions.
    private func requestEntryLanding(for page: Int) {
        guard let volumeId = selectedVolumeId,
              pages.indices.contains(page)
        else { return }
        recentPositions.removeAll { $0.volumeId == volumeId && $0.pageIndex == page }
        let items = pages[page].items
        if let guestPosition, !hasReboundReadingAccount,
            let match = items.first(where: { $0.canonicalId == guestPosition.canonicalID })
        {
            requestVerticalLanding(
                .semantic(providerHadithId: match.providerHadithId, normalizedOffset: guestPosition.normalizedOffset),
                volumeId: volumeId, page: page
            )
            verticalLanding?.canonicalId = match.canonicalId
            verticalLanding?.guestViewport = guestPosition.viewport
        } else if isDailyLandingNumber(landingHadithNumber),
            let match = items.first(where: matchesDailyLanding)
        {
            requestVerticalLanding(
                .semantic(providerHadithId: match.providerHadithId, normalizedOffset: 0),
                volumeId: volumeId, page: page
            )
            verticalLanding?.canonicalId = match.canonicalId
        } else if let position = restoredPosition,
            let match = items.first(where: {
                $0.layeredLegacyAnchor == position.anchor
                    || ($0.provider == position.anchor.provider && $0.collectionSlug == position.anchor.collectionSlug
                        && $0.providerHadithId == position.anchor.providerHadithId)
            })
        {
            requestVerticalLanding(
                .semantic(
                    providerHadithId: match.providerHadithId,
                    normalizedOffset: position.normalizedOffset
                ),
                volumeId: volumeId,
                page: page
            )
            verticalLanding?.canonicalId = match.canonicalId
        } else if let hadith = landingHadithNumber,
                  items.contains(where: { $0.providerHadithId == hadith }) {
            requestVerticalLanding(.semantic(providerHadithId: hadith, normalizedOffset: 0), volumeId: volumeId, page: page)
        } else {
            requestHeaderLanding(for: page)
        }
    }

    private func requestVerticalLanding(
        _ landing: ReaderVerticalLanding,
        volumeId: String,
        page: Int
    ) {
        nextVerticalLandingToken += 1
        verticalLanding = ReaderVerticalLandingRequest(
            id: nextVerticalLandingToken,
            page: .init(volumeId: volumeId, pageIndex: page),
            landing: landing
        )
    }

    func acknowledgeVerticalLanding(_ request: ReaderVerticalLandingRequest) {
        guard verticalLanding == request else { return }
        verticalLanding = nil
    }
    /// Compact top progress fraction (R4): the visible page over the known
    /// total. Nil when the backend has not reported a total yet.
    var compactProgressFraction: Double? {
        guard let total = totalPages, total > 0 else { return nil }
        return Double(currentPageNumber) / Double(total)
    }

    /// Re-issues restoration against the current layout signature (R4). After
    /// a font, size, visibility, or locale change the raw offset is stale; the
    /// last stable semantic anchor recovers the exact position.
    func reanchorAfterLayoutChange() {
        guard phase == .reading,
            let anchor = lastStableAnchor,
            let page = backingPage(for: anchor)
        else { return }
        restoredPosition = Self.reanchoredPosition(
            anchor: anchor,
            page: page,
            volumeId: anchor.volumeId ?? selectedVolumeId ?? "unknown",
            rawPageOffset: lastStableRawPageOffset,
            normalizedOffset: lastStableNormalizedOffset,
            layout: readingLayout(page.paginationVersion ?? 1)
        )
        if let volumeId = selectedVolumeId {
            requestVerticalLanding(
                .semantic(providerHadithId: anchor.providerHadithId, normalizedOffset: lastStableNormalizedOffset),
                volumeId: volumeId,
                page: pageIndex
            )
        }
    }

    /// The pure projection behind `reanchorAfterLayoutChange`: rebuilds a V1
    /// position for the stable anchor against the new layout signature.
    nonisolated static func reanchoredPosition(
        anchor: ReaderHadith,
        page: ReaderPageResult,
        volumeId: String?,
        rawPageOffset: Double,
        normalizedOffset: Double,
        layout: ReadingLayout
    ) -> ReadingPosition {
        ReadingPosition(
            anchor: .init(
                provider: anchor.provider,
                collectionSlug: anchor.collectionSlug,
                providerHadithId: anchor.providerHadithId
            ),
            contentVersion: page.contentVersion ?? "legacy",
            volumeId: volumeId ?? "unknown",
            chapterId: anchor.chapterId,
            pageKey: page.pageKey ?? "legacy",
            displayPageIndex: Double(max(1, page.page)),
            rawPageOffset: rawPageOffset,
            normalizedOffset: normalizedOffset,
            layoutSignature: layout.signature,
            updatedAt: 0
        )
    }

    private func readingLayout(_ paginationVersion: Double) -> ReadingLayout {
        let preferences = currentPreferences()
        return ReadingLayout(
            locale: preferences.translationLocale,
            arabicVisible: preferences.arabicVisible,
            translationVisible: preferences.translationVisible,
            arabicFontId: preferences.arabicFont.rawValue,
            arabicFontSize: preferences.arabicFontSize,
            widthClass: widthClass,
            paginationVersion: paginationVersion,
            translationFontSize: preferences.translationFontSize,
            translationFontId: preferences.translationFont.rawValue,
            arabicSpacing: preferences.localTypography.arabicSpacing,
            translationBold: preferences.localTypography.translationBold,
            translationSpacing: preferences.localTypography.translationSpacing,
            translationMargin: preferences.localTypography.translationMargin,
            arabicMargin: preferences.localTypography.arabicMargin,
            translationTracking: preferences.localTypography.translationTracking,
            translationWordSpacing: preferences.localTypography.translationWordSpacing,
            translationJustified: preferences.localTypography.translationJustified,
            arabicJustified: preferences.localTypography.arabicJustified,
            arabicWordSpacing: preferences.localTypography.arabicWordSpacing
        )
    }

    private func saveProgress(
        anchor: ReaderHadith,
        page: ReaderPageResult,
        rawPageOffset: Double,
        normalizedOffset: Double,
        coalescingScroll: Bool = false,
        capturedAt: Double? = nil
    ) {
        guard let library else { return }
        let sharedPosition = maySave(anchor)
        guard sharedPosition || (!isSignedIn() && offlineStore?.permitsLocalLayeredDiscovery == true) else { return }
        if coalescingScroll {
            pendingScrollSave = (scope: library.actionScope, updatedAt: capturedAt ?? nextPositionUpdatedAt())
            if scrollProgressTask == nil {
                scrollProgressTask = Task { [weak self] in
                    while let self {
                        guard let pendingScrollSave, library.isActionCurrent(pendingScrollSave.scope) else {
                            cancelScrollProgress()
                            return
                        }
                        let delay = activeViewportIDs.isEmpty
                            ? lastViewportMotionUptime + 0.5 - ProcessInfo.processInfo.systemUptime : 0.5
                        if delay > 0 {
                            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                        } else {
                            do { try await library.waitForReaderQuiet() } catch { return }
                            guard !Task.isCancelled else { return }
                            if activeViewportIDs.isEmpty,
                               ProcessInfo.processInfo.systemUptime >= lastViewportMotionUptime + 0.5 {
                                flushScrollProgress()
                                return
                            }
                        }
                    }
                }
            }
            return
        }
        let updatedAt = capturedAt ?? nextPositionUpdatedAt()
        if !sharedPosition {
            // Do not put an unmapped canonical id into the shared Saved/position contract.
            saveGuestLayeredPosition(
                anchor, page: page, rawOffset: rawPageOffset, normalizedOffset: normalizedOffset, at: updatedAt)
            return
        }
        let layout = readingLayout(page.paginationVersion ?? 1)
        let position = ReadingPosition(
            anchor: anchor.layeredLegacyAnchor
                ?? .init(
                    provider: anchor.provider,
                    collectionSlug: anchor.collectionSlug,
                    providerHadithId: anchor.providerHadithId
                ),
            contentVersion: page.contentVersion ?? "legacy",
            volumeId: anchor.volumeId ?? selectedVolumeId ?? "unknown",
            chapterId: anchor.chapterId,
            pageKey: page.pageKey ?? "legacy",
            displayPageIndex: Double(max(1, page.page)),
            rawPageOffset: rawPageOffset,
            normalizedOffset: normalizedOffset,
            layoutSignature: layout.signature,
            updatedAt: updatedAt
        )
        library.saveProgress(position, ref: ref(for: anchor))
        captureContinueWidgetExcerpt(
            anchor, target: .library(position.anchor, contentVersion: position.contentVersion),
            updatedAt: position.updatedAt, library: library)
        saveLocalRecentWindow(anchor)
    }

    private func captureContinueWidgetExcerpt(
        _ row: ReaderHadith, target: ContinueWidgetExcerptBinding.Target,
        updatedAt: Double, library: UserLibraryModel
    ) {
        guard !isLocalPreview, !isReadingPartialEdition else { return }
        let channels = readingChannels
        let translation: ReaderTranslation?
        let block = displayedTranslation(for: row)
        if channels.translation && !fallbackPassages.contains(row.internalId) {
            if layeredSession != nil {
                translation = block?.text
            } else if case .loaded(let value)? = translations[row.internalId],
                ["official", "gemini_ai"].contains(value.source)
            {
                translation = value
            } else {
                translation = nil
            }
        } else {
            translation = nil
        }
        let text: String
        let locale: String
        let isAI: Bool
        if let translation, ["official", "gemini_ai"].contains(translation.source),
            !translation.translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            text = translation.translation
            locale = language
            isAI = translation.source == "gemini_ai"
        } else if channels.arabic {
            text = row.arabicText
            locale = "ar"
            isAI = false
        } else {
            return
        }
        let mark =
            ["hadith", "collection"].contains(row.authenticity.claimScope) ? row.authenticity.normalizedGrade : nil
        let scope = library.actionScope
        let generation = readingBindingGeneration
        let session = layeredSession
        let upper = Date.now.addingTimeInterval(24 * 3600).timeIntervalSince1970 * 1000
        let sourceDeadline = min(upper, block?.expiresAt ?? upper, developmentManifest?.offlineAccessUntil ?? upper)
        Task { [self] in
            let deadline: Double
            if let session {
                deadline = min(sourceDeadline, await session.deadline)
            } else {
                deadline = sourceDeadline
            }
            guard readingBindingGeneration == generation,
                library.isActionCurrent(scope), session === layeredSession,
                locale == "ar" || locale == language,
                deadline > Date.now.timeIntervalSince1970 * 1000,
                let excerpt = WidgetContinueExcerpt(
                    text: text, language: locale, isAI: isAI,
                    authenticityMark: mark, expiresAt: Date(timeIntervalSince1970: deadline / 1000))
            else { return }
            library.captureContinueWidgetExcerpt(
                .init(target: target, updatedAt: updatedAt, excerpt: excerpt), scope: scope)
        }
    }

    private func saveLocalRecentWindow(_ passage: ReaderHadith) {
        guard !isSignedIn(), readingBinding == nil, let store = offlineStore, store.permitsLocalLayeredDiscovery,
            let session = layeredSession, let anchor = passage.layeredLegacyAnchor, let volume = passage.volumeId,
            publishedProfile.comparison == nil, !publishedProfile.allowFallback
        else { return }
        let locale = readingChannels.translation ? language : nil
        let digest: String?
        if let locale {
            guard case .available(let block)? = mainOutcomes[passage.internalId], block.locale == locale,
                !fallbackPassages.contains(passage.internalId)
            else { return }
            digest = block.digest
        } else {
            digest = nil
        }
        let captured = Date()
        let generation = readingBindingGeneration
        Task { [self] in
            guard
                let window = try? await session.captureRecentWindow(
                    anchor: anchor, canonicalID: passage.canonicalId, volume: volume,
                    locale: locale, translationDigest: digest, capturedAt: captured),
                generation == readingBindingGeneration, !isSignedIn()
            else { return }
            store.saveRecentLayeredWindow(window)
        }
    }

    private func saveGuestLayeredPosition(
        _ anchor: ReaderHadith, page: ReaderPageResult, rawOffset: Double, normalizedOffset: Double, at: Double
    ) {
        guard !isSignedIn(), readingBinding == nil, let store = offlineStore, store.permitsLocalLayeredDiscovery,
            let session = layeredSession, let library, publishedProfile.comparison == nil,
            !publishedProfile.allowFallback
        else { return }
        let actionScope = library.actionScope
        let channels = readingChannels
        let digest: String?
        if channels.translation {
            guard case .available(let block)? = mainOutcomes[anchor.internalId],
                block.locale == language, !fallbackPassages.contains(anchor.internalId)
            else { return }
            digest = block.digest
        } else {
            digest = nil
        }
        let locale = language
        let layout = readingLayout(page.paginationVersion ?? 1).signature
        let generation = readingBindingGeneration
        let viewport: GuestLayeredViewport?
        if let snapshot = recentPosition(for: pageIndex)?.request.viewport,
            let fingerprint = snapshot.layout.fingerprint
        {
            viewport = GuestLayeredViewport(fingerprint: fingerprint, offsetY: snapshot.offsetY)
        } else {
            viewport = nil
        }
        Task { [self] in
            guard
                let position = try? await session.installedGuestPosition(
                    for: anchor, language: locale, showsArabic: channels.arabic, visibleTranslationDigest: digest,
                    rawOffset: rawOffset, normalizedOffset: normalizedOffset, layoutSignature: layout,
                    viewport: viewport, at: at),
                readingBindingGeneration == generation, !isSignedIn(), library.isActionCurrent(actionScope)
            else { return }
            store.storeGuestLayeredPosition(position)
            captureContinueWidgetExcerpt(
                anchor,
                target: .guest(
                    collection: position.collection,
                    canonicalID: position.canonicalID, manifestDigest: position.arabic.manifestDigest),
                updatedAt: position.updatedAt, library: library)
        }
    }

    private func nextPositionUpdatedAt() -> Double {
        let storedUpdatedAt = library?.latestPositionTimestamp(for: collectionSlug) ?? 0
        let updatedAt = max(Date.now.millisecondsSinceEpoch, max(storedUpdatedAt + 1, lastPositionUpdatedAt + 1))
        lastPositionUpdatedAt = updatedAt
        return updatedAt
    }

    private func cancelScrollProgress() {
        scrollProgressTask?.cancel()
        scrollProgressTask = nil
        pendingScrollSave = nil
    }

    private func flushScrollProgress() {
        let pending = pendingScrollSave
        cancelScrollProgress()
        guard let pending, let library, library.isActionCurrent(pending.scope) else { return }
        let interval = ReaderScrollProfile.begin("ScrollProgressPersistence")
        defer { ReaderScrollProfile.end("ScrollProgressPersistence", interval) }
        saveCurrentProgress(capturedAt: pending.updatedAt)
    }
}


@MainActor
final class ReaderPageContentStore {
    struct Request: Hashable {
        let collection: String
        let volume: String
        let index: Int
        var target: String? = nil
    }

    private struct Slot: Hashable {
        let collection: String
        let volume: String
        let index: Int
    }

    private struct Identity: Equatable {
        let key: String
        let version: String
        let pagination: Double
        let providers: [String]
    }

    private struct Entry {
        let identity: Identity
        let page: ReaderPageResult
        let sequence: Int
        let storedAt: Date
    }

    private struct Flight {
        let task: Task<ReaderPageResult, Error>
        let sequence: Int
        let generation: Int
    }

    typealias Fetch = (Request) async throws -> ReaderPageResult
    private let fetch: Fetch
    private let capacity: Int
    private var entries: [Slot: Entry] = [:]
    private var order: [Slot] = []
    private var flights: [Request: Flight] = [:]
    private var latestSequences: [Slot: Int] = [:]
    private var sequenceOrder: [Slot] = []
    private var oldestAcceptedSequence = 0
    private var sequence = 0
    private var generation = 0
    private var reading = false
    private struct Volume: Hashable { let collection: String; let volume: String }
    private struct Coverage {
        var loaded = IndexSet()
        let total: Int
        var first: String?
        var last: String?
    }
    private var coverage: [Volume: Coverage] = [:]
    private var revisionByVolume: [Volume: (version: String, sequence: Int)] = [:]
    private var paginationByCollection: [String: (version: Double, sequence: Int)] = [:]
    private(set) var observedIdentityChanges = 0

    init(capacity: Int = 28, fetch: @escaping Fetch) {
        self.capacity = max(1, capacity)
        self.fetch = fetch
    }

    convenience init(convex: ConvexClientWithAuth<String>) {
        self.init { request in
            var arguments: [String: ConvexEncodable?] = [
                "collectionSlug": request.collection as ConvexEncodable?,
                "volumeId": request.volume as ConvexEncodable?,
                "page": Double(request.index + 1) as ConvexEncodable?,
            ]
            if let target = request.target { arguments["targetHadithNumber"] = target as ConvexEncodable? }
            return try await convex.action("actions/hadithData:getReaderPage", with: arguments)
        }
    }

    func beginReading() {
        if !reading { expireEntryWarmth() }
        reading = true
    }

    func clear() {
        generation += 1
        for flight in flights.values { flight.task.cancel() }
        flights.removeAll()
        entries.removeAll()
        order.removeAll()
        latestSequences.removeAll()
        sequenceOrder.removeAll()
        paginationByCollection.removeAll()
        coverage.removeAll()
        revisionByVolume.removeAll()
        reading = false
    }

    private func expireEntryWarmth() {
        let expired = entries.filter { Date().timeIntervalSince($0.value.storedAt) > 120 }.map(\.key)
        for key in expired { entries[key] = nil; order.removeAll { $0 == key } }
    }

    func knownRange(collection: String, volume: String) -> (first: String, last: String)? {
        guard let known = coverage[Volume(collection: collection, volume: volume)],
              known.loaded.count == known.total, let first = known.first, let last = known.last else { return nil }
        return (first, last)
    }

    private func rememberCoverage(_ page: ReaderPageResult, request: Request) {
        let index = page.page - 1
        guard index >= 0, index < page.totalPages, !page.items.isEmpty,
            page.hasMore == (index + 1 < page.totalPages),
            page.items.allSatisfy({ $0.collectionSlug == request.collection && $0.volumeId == request.volume })
        else { return }
        let key = Volume(collection: request.collection, volume: request.volume)
        var known = coverage[key].flatMap { $0.total == page.totalPages ? $0 : nil } ?? Coverage(total: page.totalPages)
        known.loaded.insert(index)
        if index == 0 { known.first = page.items.first?.rangeDisplayNumber }
        if index == page.totalPages - 1 { known.last = page.items.last?.rangeDisplayNumber }
        coverage[key] = known
    }

    func isCompatible(_ page: ReaderPageResult, collection: String) -> Bool {
        if let pagination = paginationByCollection[collection], pagination.version != page.paginationVersion {
            return false
        }
        if let volume = page.items.first?.volumeId,
            let revision = revisionByVolume[Volume(collection: collection, volume: volume)]
        {
            return revision.version == page.contentVersion
        }
        return true
    }

    func peek(collection: String, volume: String, index: Int) -> ReaderPageResult? {
        if !reading { expireEntryWarmth() }
        let slot = Slot(collection: collection, volume: volume, index: index)
        guard let entry = entries[slot] else { return nil }
        touch(slot)
        return entry.page
    }

    func cachedRequest(_ request: Request) -> ReaderPageResult? {
        if !reading { expireEntryWarmth() }
        guard let target = request.target else {
            return peek(collection: request.collection, volume: request.volume, index: request.index)
        }
        guard let hit = entries.filter({ $0.key.collection == request.collection && $0.key.volume == request.volume
            && $0.value.page.items.contains { $0.providerHadithId == target } }).max(by: { $0.value.sequence < $1.value.sequence }) else { return nil }
        touch(hit.key)
        return hit.value.page
    }

    func discardRejected(_ page: ReaderPageResult, for request: Request) {
        let slot = Slot(collection: request.collection, volume: request.volume, index: max(0, page.page - 1))
        guard let entry = entries[slot], entry.page.pageKey == page.pageKey,
            entry.page.contentVersion == page.contentVersion, entry.page.items == page.items
        else { return }
        entries[slot] = nil
        order.removeAll { $0 == slot }
        coverage[Volume(collection: request.collection, volume: request.volume)] = nil
    }

    func peekLast(collection: String, volume: String) -> ReaderPageResult? {
        guard let slot = entries.filter({ $0.key.collection == collection && $0.key.volume == volume
            && $0.key.index == $0.value.page.totalPages - 1 }).max(by: { $0.value.sequence < $1.value.sequence })?.key else { return nil }
        return peek(collection: collection, volume: volume, index: slot.index)
    }

    var contextVersion: Int { generation }

    func load(_ request: Request, fetch override: Fetch? = nil, expectedVersion: Int? = nil) async throws -> ReaderPageResult {
        try Task.checkCancellation()
        guard expectedVersion == nil || expectedVersion == generation else { throw CancellationError() }
        if let hit = cachedRequest(request) {
            try Task.checkCancellation()
            return hit
        }
        let flight: Flight
        if let existing = flights[request] { flight = existing }
        else {
            if flights.count >= 4 {
                let waitingGeneration = generation
                try await Task.sleep(for: .milliseconds(25))
                return try await load(request, fetch: override, expectedVersion: waitingGeneration)
            }
            sequence += 1
            let loader = override ?? fetch
            let task = Task { try await OfflineModels.withFetchTimeout(seconds: 10) { try await loader(request) } }
            flight = Flight(task: task, sequence: sequence, generation: generation)
            flights[request] = flight
        }
        do {
            let page = try await flight.task.value
            guard flight.generation == generation, !flight.task.isCancelled,
                  flight.sequence >= oldestAcceptedSequence else { throw CancellationError() }
            if flights[request]?.sequence == flight.sequence { flights[request] = nil }
            let slot = Slot(collection: request.collection, volume: request.volume, index: max(0, page.page - 1))
            if let latest = latestSequences[slot], latest > flight.sequence {
                guard let current = entries[slot], request.target.map({ target in current.page.items.contains { $0.providerHadithId == target } }) ?? true else { throw CancellationError() }
                try Task.checkCancellation()
                return current.page
            }
            if !page.items.isEmpty, page.page > 0, let key = page.pageKey, key != "legacy",
               let version = page.contentVersion, version != "legacy", let pagination = page.paginationVersion {
                if let prior = paginationByCollection[request.collection], prior.version != pagination {
                    guard prior.sequence <= flight.sequence else { throw CancellationError() }
                    coverage = coverage.filter { $0.key.collection != request.collection }
                    revisionByVolume = revisionByVolume.filter { $0.key.collection != request.collection }
                    let obsolete = entries.keys.filter { $0.collection == request.collection }
                    for key in obsolete { entries[key] = nil; order.removeAll { $0 == key } }
                }
                if (paginationByCollection[request.collection]?.sequence ?? -1) < flight.sequence {
                    paginationByCollection[request.collection] = (pagination, flight.sequence)
                }
                let priorIdentity = entries[slot]?.identity
                let volume = Volume(collection: request.collection, volume: request.volume)
                if let prior = revisionByVolume[volume], prior.version != version {
                    guard prior.sequence <= flight.sequence else { throw CancellationError() }
                    coverage[volume] = nil
                    let obsolete = entries.keys.filter {
                        $0.collection == request.collection && $0.volume == request.volume
                    }
                    for key in obsolete {
                        entries[key] = nil
                        order.removeAll { $0 == key }
                    }
                }
                if (revisionByVolume[volume]?.sequence ?? -1) < flight.sequence {
                    revisionByVolume[volume] = (version, flight.sequence)
                }
                rememberCoverage(page, request: request)
                let identity = Identity(key: key, version: version, pagination: pagination,
                    providers: page.items.map { "\($0.provider)|\($0.internalId)|\($0.id)" })
                if let priorIdentity, priorIdentity != identity {
                    observedIdentityChanges += 1
                    entries[slot] = nil
                }
                entries[slot] = Entry(identity: identity, page: page, sequence: flight.sequence, storedAt: Date())
                latestSequences[slot] = flight.sequence
                sequenceOrder.removeAll { $0 == slot }; sequenceOrder.append(slot)
                while sequenceOrder.count > capacity * 2 {
                    let removed = sequenceOrder.removeFirst()
                    oldestAcceptedSequence = max(oldestAcceptedSequence, latestSequences.removeValue(forKey: removed) ?? 0)
                }
                touch(slot)
                while order.count > capacity { entries[order.removeFirst()] = nil }
            }
            try Task.checkCancellation()
            return page
        } catch {
            if flight.generation == generation, flights[request]?.sequence == flight.sequence { flights[request] = nil }
            throw error
        }
    }

    private func touch(_ slot: Slot) { order.removeAll { $0 == slot }; order.append(slot) }

#if DEBUG
    var retainedPageCount: Int { entries.count }
    var inFlightPageCount: Int { flights.count }
#endif
}
