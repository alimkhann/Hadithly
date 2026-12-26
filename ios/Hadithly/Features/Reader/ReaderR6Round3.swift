import ConvexMobile
import Foundation

/// Round 3 (R6 fixes): pure, UI-framework-free reader logic behind the ten
/// owner-video fixes. Every type here is provable in unit tests with no
/// network and no layout: axis-locked drag paging, the Arabic-only narrator
/// line, localized volume / chapter display titles, bookmark placement,
/// English-text search mapping, prefetch bounds, progress fractions, and
/// relative-time rows for the reader Saved shortcut.

// MARK: - 1. Axis-locked drag paging

/// Which gesture axis owns the current drag. The lock is sticky: once the
/// finger has moved far enough to declare a dominant axis, the rest of the
/// gesture stays on it — a mostly-vertical swipe never drags the page
/// horizontally, and a mostly-horizontal swipe never scrolls it vertically.
enum ReaderAxisLock: Equatable {
    case undecided
    case horizontal
    case vertical
}

enum ReaderAxisLockPolicy {
    /// Finger travel before the dominant axis is declared. Below this the
    /// gesture is still ambiguous and drags nothing.
    static let lockDistance: CGFloat = 12
    /// How much stronger one axis must be to own the gesture.
    static let dominanceRatio: CGFloat = 1.5
    /// Settled horizontal travel that commits a page turn on release.
    static let turnDistance: CGFloat = 55
    /// Short high-velocity flick that commits a page turn on release.
    static let flickVelocity: CGFloat = 700

    /// The lock for a single translation snapshot: undecided until the
    /// finger has traveled `lockDistance`, then the dominant axis.
    static func lock(for translation: CGPoint) -> ReaderAxisLock {
        let horizontal = abs(translation.x)
        let vertical = abs(translation.y)
        guard max(horizontal, vertical) >= lockDistance else { return .undecided }
        if horizontal > vertical * dominanceRatio { return .horizontal }
        if vertical > horizontal * dominanceRatio { return .vertical }
        // Inside the dead band the stronger axis still wins once the
        // finger is clearly moving; ties stay undecided.
        if horizontal > vertical { return .horizontal }
        if vertical > horizontal { return .vertical }
        return .undecided
    }

    /// Sticky update: a decided lock never flips mid-gesture.
    static func update(current: ReaderAxisLock, translation: CGPoint) -> ReaderAxisLock {
        guard current == .undecided else { return current }
        return lock(for: translation)
    }
}

/// The release decision for a horizontally-locked drag: which logical turn
/// the finger committed, or nil to cancel back to the current page.
enum ReaderDragRelease {
    static func turn(
        translation: CGPoint,
        velocity: CGPoint,
        lock: ReaderAxisLock,
        pageDirection: HorizontalDirection
    ) -> ReaderPageTurn? {
        guard lock == .horizontal else { return nil }
        let horizontalDistance = abs(translation.x) > abs(translation.y) * ReaderAxisLockPolicy.dominanceRatio
        let horizontalVelocity = abs(velocity.x) > abs(velocity.y) * ReaderAxisLockPolicy.dominanceRatio
        let commitsByDistance = horizontalDistance && abs(translation.x) >= ReaderAxisLockPolicy.turnDistance
        let commitsByFlick = horizontalVelocity && abs(velocity.x) >= ReaderAxisLockPolicy.flickVelocity
        guard commitsByDistance || commitsByFlick else { return nil }
        let motion = commitsByDistance ? translation.x : velocity.x
        let swipe: ReaderSwipeDirection = motion < 0 ? .left : .right
        return ReaderPagingPolicy(pageDirection: pageDirection).turn(for: swipe)
    }
}

/// Which logical turns the two screen-edge slots of the drag strip reveal.
/// The strip always lays out LTR internally (left slot, current, right
/// slot); in RTL the logical neighbors swap sides so a left drag still
/// moves backward.
enum ReaderDragStrip {
    static func slots(
        hasPrevious: Bool,
        hasNext: Bool,
        pageDirection: HorizontalDirection
    ) -> (left: ReaderPageTurn?, right: ReaderPageTurn?) {
        switch pageDirection {
        case .ltr:
            return (left: hasPrevious ? .previous : nil, right: hasNext ? .next : nil)
        case .rtl:
            return (left: hasNext ? .next : nil, right: hasPrevious ? .previous : nil)
        }
    }

    /// The drag offset that fully reveals the neighbor for `turn`: the
    /// settle target the strip animates to before committing the pageIndex
    /// swap, so both pages stay in the hierarchy for the whole gesture.
    /// Nil when `turn` has no slot (a clamped edge drag that must cancel).
    /// Direction-agnostic: `slots` already encodes the LTR/RTL mirroring.
    static func commitDragOffset(
        viewportWidth: CGFloat,
        turn: ReaderPageTurn,
        slots: (left: ReaderPageTurn?, right: ReaderPageTurn?)
    ) -> CGFloat? {
        if turn == slots.left { return viewportWidth }
        if turn == slots.right { return -viewportWidth }
        return nil
    }
}

enum ReaderSlideGeometry {
    static func adjustment(for page: ReaderPageTurn?, offset: CGFloat, width: CGFloat,
                           slots: (left: ReaderPageTurn?, right: ReaderPageTurn?)) -> CGFloat {
        let turn = offset > 0 ? slots.left : offset < 0 ? slots.right : nil
        if turn == .next && page == .next {
            let side: CGFloat = slots.left == .next ? -1 : 1
            return -(side * width + offset)
        }
        if turn == .previous && page == nil { return -offset }
        return 0
    }

    static func isMovingSheet(_ page: ReaderPageTurn?, offset: CGFloat,
                              slots: (left: ReaderPageTurn?, right: ReaderPageTurn?)) -> Bool {
        let turn = offset > 0 ? slots.left : offset < 0 ? slots.right : nil
        return (turn == .next && page == nil) || (turn == .previous && page == .previous)
    }
}

// MARK: - Confirmed tap vs drag (round 7)

/// Tap-vs-drag disambiguation behind the chrome toggle. The chrome (and its
/// single light tick) toggles only on a confirmed tap: touch-up with <10pt
/// of finger travel inside a short press. Anything that becomes a drag,
/// swipe, or scroll — or a press-and-hold — never toggles nor ticks.
enum ReaderConfirmedTap {
    /// Maximum finger travel that still counts as a tap.
    static let maxMovement: Double = 10
    /// Maximum press duration that still counts as a tap. Above this the
    /// touch is a press-and-hold (the context menu owns it from 0.5s).
    static let maxDuration: TimeInterval = 0.4

    static func isConfirmedTap(movement: Double, duration: TimeInterval) -> Bool {
        duration >= 0 && movement < maxMovement && duration < maxDuration
    }
}

/// The model owns one vertical landing command for the active reader page.
/// Manual navigation is always `.header`; R1/R2 is the only semantic exception.
struct ReaderVerticalLandingPage: Equatable {
    let volumeId: String
    let pageIndex: Int
}

enum ReaderVerticalLanding: Equatable {
    case header
    case semantic(providerHadithId: String, normalizedOffset: Double)
}

struct ReaderViewportLayout: Equatable, Encodable {
    let projection: String
    let width: Double
    let height: Double
    let texts: [String]

    var fingerprint: String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(self)).map(LayeredContent.digest)
    }
}

struct ReaderViewportSnapshot: Equatable {
    let layout: ReaderViewportLayout
    let offsetY: Double
}

struct ReaderVerticalLandingRequest: Equatable, Identifiable {
    let id: Int
    let page: ReaderVerticalLandingPage
    let landing: ReaderVerticalLanding
    var canonicalId: String? = nil
    var viewport: ReaderViewportSnapshot? = nil
    var sessionGeneration: Int? = nil
    var guestViewport: GuestLayeredViewport? = nil
}

// MARK: - 2. Arabic-only narrator line + volume/chapter display titles

extension ReaderNarratorLine {
    /// The narration line for these visibility layers. Arabic-only mode
    /// shows the provider Arabic narrator (`narratorAr`), RTL-aligned
    /// between the header and the Arabic block; when it is absent the line
    /// hides (it never falls back to the English narrator there).
    /// Mixed and translation-only modes keep the English narrator line.
    static func text(
        narrator: String?,
        narratorAr: String?,
        arabicVisible: Bool,
        translationVisible: Bool
    ) -> String? {
        guard arabicVisible || translationVisible else { return nil }
        let raw: String?
        if arabicVisible, !translationVisible {
            raw = narratorAr
        } else {
            raw = narrator
        }
        guard let line = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !line.isEmpty
        else { return nil }
        return line
    }
}

/// Volume titles follow the visible layers. Arabic-only mode renders the
/// localized volume name (`Volume %lld`, so an Arabic UI reads
/// `المجلد ٢`) instead of the backend English title; every other mode
/// keeps the outline title untouched. Titles that do not parse as
/// `Volume N` are never rewritten.
enum ReaderVolumeTitle {
    static let formatKey = "Volume %lld"

    static func headingLocale(
        arabicVisible: Bool, translationVisible: Bool, translationLocale: String?, fallback: Locale
    ) -> Locale {
        if translationVisible, let translationLocale, !translationLocale.isEmpty {
            return Locale(identifier: translationLocale)
        }
        return arabicVisible && !translationVisible ? Locale(identifier: "ar") : fallback
    }

    static func cornerTitle(_ title: String, localizedFormat: (Int) -> String) -> String {
        guard let number = volumeNumber(in: title) else { return title }
        return localizedFormat(number)
    }

    /// The trailing volume number in backend titles like `Volume 2`.
    static func volumeNumber(in title: String) -> Int? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: " ")
        guard parts.count == 2,
              parts[0].caseInsensitiveCompare("Volume") == .orderedSame,
              let number = Int(parts[1]), number > 0
        else { return nil }
        return number
    }

    static func displayTitle(
        title: String,
        arabicVisible: Bool,
        translationVisible: Bool,
        localizedFormat: (Int) -> String
    ) -> String {
        guard let number = volumeNumber(in: title) else { return title }
        return localizedFormat(number)
    }
}

extension ReaderChapterLine {
    /// Chapter names follow the visible layers. Arabic-only mode shows the
    /// source-provided `arabicTitle` when present, else the title.
    /// Mixed and translation-only modes keep the English title (with the
    /// existing Arabic second line where applicable).
    static func displayTitle(
        title: String,
        arabicTitle: String?,
        arabicVisible: Bool,
        translationVisible: Bool
    ) -> String {
        guard arabicVisible, !translationVisible else { return title }
        guard let arabic = arabicTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !arabic.isEmpty
        else { return title }
        return arabic
    }
}

enum ReaderVolumeHeaderTitle {
    static func sectionTitle(volume: OutlineVolume, locale: Locale) -> String? {
        let labels = ["Section", "Volume", "Book"]
        return sectionTitle(
            volume: volume,
            placeholderLabels: labels
                + labels.map {
                    AppLocalization.string($0, locale: locale)
                })
    }

    static func sectionTitle(
        volume: OutlineVolume,
        placeholderLabels: [String]
    ) -> String? {
        // The verified base outline supplies this title. It is not a translation or a chapter-title fallback.
        let title = volume.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != volume.volumeId else { return nil }
        let parts = title.split(whereSeparator: \.isWhitespace)
        if let number = parts.last, number.allSatisfy(\.isNumber) {
            let prefix = parts.dropLast().joined(separator: " ")
            let numberedPlaceholder = placeholderLabels.contains {
                $0.caseInsensitiveCompare(prefix) == .orderedSame
            }
            if prefix.isEmpty || numberedPlaceholder {
                return nil
            }
        }
        return title
    }

    static func actualTitle(
        volume: OutlineVolume,
        arabicVisible: Bool = true,
        translationVisible: Bool = true
    ) -> String {
        if let name = sectionTitle(volume: volume, placeholderLabels: ["Section", "Volume", "Book"]) {
            return name
        }
        if let first = volume.firstChapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !first.isEmpty {
            let chapter = volume.chapters?.first
            let original = volume.firstChapterArabicTitle ?? (chapter?.title == first ? chapter?.arabicTitle : nil)
            return ReaderChapterLine.displayTitle(
                title: first, arabicTitle: original,
                arabicVisible: arabicVisible, translationVisible: translationVisible)
        }
        if let firstChapter = volume.chapters?.first {
            return ReaderChapterLine.displayTitle(
                title: firstChapter.title,
                arabicTitle: firstChapter.arabicTitle,
                arabicVisible: arabicVisible,
                translationVisible: translationVisible
            )
        }
        if !volume.title.isEmpty, volume.title != volume.volumeId { return volume.title }
        if let number = Int(volume.volumeId), number > 0 { return "Volume \(number)" }
        return ""
    }
}

// MARK: - 8. Bookmark placement

/// Where the menu bookmark lands. `pageStart` bookmarks the first hadith
/// on the current page; `currentHadith` bookmarks the positioned (R2
/// anchor) hadith.
enum ReaderBookmarkPlacement: Equatable {
    case pageStart
    case currentHadith
}

enum ReaderBookmarkTarget {
    /// Resolves the placement to a hadith. Falls back to the positioned
    /// hadith when the page is empty.
    static func resolve(
        placement: ReaderBookmarkPlacement,
        pageFirst: ReaderHadith?,
        positioned: ReaderHadith?
    ) -> ReaderHadith? {
        switch placement {
        case .pageStart:
            return pageFirst ?? positioned
        case .currentHadith:
            return positioned ?? pageFirst
        }
    }
}

// MARK: - Search mapping (public `hadiths:searchEnglish`)

// Note: the backend deploys this query after the client task, so every
// field decodes defensively: a row missing `snippet` (or any optional
// shape detail) still maps instead of dropping the whole result page.
struct MeaningSearchReceipt: Equatable, Sendable {
    let locale: String
    let value: String

    var isValid: Bool {
        !locale.isEmpty && locale.utf8.count <= 35 && LayeredContent.isDigest(value)
    }
}

struct EnglishSearchResult: Decodable, Identifiable, Equatable, Sendable {
    let hadithId: String
    let canonicalId: String
    let collectionSlug: String
    let providerHadithId: String
    let referenceDisplay: String
    let snippet: String

    let layeredLocation: LayeredPassageLocation?
    let searchSource: String?
    let arabicSearchDigest: String?
    let searchDigest: String?
    let searchDeadline: Double?
    let meaningReceipt: MeaningSearchReceipt?

    var id: String { hadithId }

    private enum CodingKeys: String, CodingKey {
        case hadithId, canonicalId, collectionSlug, providerHadithId, referenceDisplay, snippet
    }

    init(
        hadithId: String,
        canonicalId: String,
        collectionSlug: String,
        providerHadithId: String,
        referenceDisplay: String,
        snippet: String,
        layeredLocation: LayeredPassageLocation? = nil,
        searchSource: String? = nil,
        arabicSearchDigest: String? = nil,
        searchDigest: String? = nil,
        searchDeadline: Double? = nil,
        meaningReceipt: MeaningSearchReceipt? = nil
    ) {
        self.hadithId = hadithId
        self.canonicalId = canonicalId
        self.collectionSlug = collectionSlug
        self.providerHadithId = providerHadithId
        self.referenceDisplay = referenceDisplay
        self.snippet = snippet
        self.layeredLocation = layeredLocation
        self.searchSource = searchSource
        self.arabicSearchDigest = arabicSearchDigest
        self.searchDigest = searchDigest
        self.searchDeadline = searchDeadline
        self.meaningReceipt = meaningReceipt
    }

    init(from decoder: Decoder) throws {
        layeredLocation = nil
        searchSource = nil
        arabicSearchDigest = nil
        searchDigest = nil
        searchDeadline = nil
        meaningReceipt = nil
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hadithId = try container.decodeIfPresent(String.self, forKey: .hadithId) ?? ""
        canonicalId = try container.decodeIfPresent(String.self, forKey: .canonicalId) ?? ""
        collectionSlug = try container.decodeIfPresent(String.self, forKey: .collectionSlug) ?? ""
        providerHadithId = try container.decodeIfPresent(String.self, forKey: .providerHadithId) ?? ""
        referenceDisplay = try container.decodeIfPresent(String.self, forKey: .referenceDisplay) ?? ""
        snippet = try container.decodeIfPresent(String.self, forKey: .snippet) ?? ""
    }
}

enum EnglishSearchMapping {
    /// Rows without a provider hadith id cannot navigate the R2 path, so
    /// the sheet drops them instead of showing a dead row.
    static func navigable(_ results: [EnglishSearchResult]) -> [EnglishSearchResult] {
        results.filter { !$0.providerHadithId.isEmpty }
    }
}

// MARK: - 7. Prefetch bounds

/// Pure target selection behind quiet prefetching. Network calls stay in
/// the views/model (existing cache-first actions, results discarded,
/// errors swallowed); only the bounded selection is pinned here.
enum ReaderPrefetchTargets {
    /// At most this many volumes are warmed around the reader at once.
    static let maxAdjacentVolumes = 2
    /// Search/debug default; the client passes 10 and the server clamps.
    static let defaultSearchLimit = 10

    /// The continue-reading target to warm when an entry tab appears: the
    /// outline plus the target volume's first page. Nil with no progress.
    static func entryTarget(progress: ProgressEntry?) -> ReaderPrefetchEntry? {
        guard let progress, let hadith = progress.hadith else { return nil }
        return ReaderPrefetchEntry(
            collectionSlug: progress.collectionSlug,
            volumeId: hadith.volumeId,
            hadithNumber: hadith.hadithNumber
        )
    }

    /// Volumes around the selection in outline order, nearest first,
    /// bounded to `maxAdjacentVolumes`. Empty at a single-volume
    /// collection; one neighbor at either end.
    static func adjacentVolumeIds(
        volumes: [OutlineVolume],
        selectedVolumeId: String?,
        maxCount: Int = maxAdjacentVolumes
    ) -> [String] {
        guard maxCount > 0,
              let selected = selectedVolumeId,
              let index = volumes.firstIndex(where: { $0.volumeId == selected })
        else { return [] }
        var ids: [String] = []
        // Nearest-first: previous, next, then outward.
        var distance = 1
        while ids.count < maxCount, distance < volumes.count {
            if index - distance >= 0 {
                ids.append(volumes[index - distance].volumeId)
                if ids.count >= maxCount { break }
            }
            if index + distance < volumes.count {
                ids.append(volumes[index + distance].volumeId)
            }
            distance += 1
        }
        return ids
    }
}

// MARK: - 7. Quiet entry prefetch (fire-and-forget)

struct ReaderPrefetchEntry: Equatable {
    let collectionSlug: String
    let volumeId: String?
    let hadithNumber: String?
}

/// When Library, Today, or Saved appears, quietly ensures the outline
/// plus the continue-reading target volume's first page are cached.
/// Existing actions share bounded public page content with the reader.
/// Errors remain silent.
enum ReaderPrefetch {
    private static let warmOutlineAction = "actions/hadithData:warmCollectionOutline"

    @MainActor static func requestOutlineWarmth(
        _ collectionSlug: String, request: (String, String) async throws -> Void
    ) async throws {
        do {
            try await request(warmOutlineAction, collectionSlug)
        } catch ClientError.ServerError(let message)
            where message.contains("Could not find public function for '\(warmOutlineAction)'.")
        {
            try Task.checkCancellation()
            try await request("actions/hadithData:getCollectionOutline", collectionSlug)
        }
    }

    static func warmEntry(
        convex: ConvexClientWithAuth<String>,
        target: ReaderPrefetchEntry?,
        pages: ReaderPageContentStore? = nil
    ) {
        guard let target else { return }
        Task { @MainActor in
            let store = pages ?? ReaderPageContentStore(convex: convex)
            let context = store.contextVersion
            try? await requestOutlineWarmth(target.collectionSlug) { route, slug in
                let args: [String: ConvexEncodable?] = ["collectionSlug": slug]
                if route == warmOutlineAction {
                    let _: String? = try await convex.action(route, with: args)
                } else {
                    let _: CollectionOutlineResult = try await convex.action(route, with: args)
                }
            }
            if let volumeId = target.volumeId {
                _ = try? await store.load(.init(collection: target.collectionSlug, volume: volumeId, index: 0), expectedVersion: context)
            }
        }
    }
}

// MARK: - 6. Progress fractions

enum ReaderProgressBars {
    /// Static volume fraction for the unfocused volume bar: the selected
    /// volume's position in outline order. Nil with no outline.
    static func volumeFraction(selectedVolumeId: String?, volumes: [OutlineVolume]) -> Double? {
        guard !volumes.isEmpty,
              let selected = selectedVolumeId,
              let index = volumes.firstIndex(where: { $0.volumeId == selected })
        else { return nil }
        return Double(index + 1) / Double(volumes.count)
    }

    /// Static page fraction within the volume for the unfocused page bar.
    /// Nil until the backend reports a total.
    static func pageFraction(pageIndex: Int, totalPages: Int?) -> Double? {
        guard let total = totalPages, total > 0 else { return nil }
        return min(1, max(0, Double(pageIndex + 1) / Double(total)))
    }

    /// Dynamic focused fraction from the page scroll: 0 at the top, 1 at
    /// the bottom; a page that fits its viewport reads full.
    static func scrollFraction(contentHeight: CGFloat, viewportHeight: CGFloat, scrolled: CGFloat) -> Double {
        guard contentHeight > viewportHeight, viewportHeight > 0 else { return 1 }
        return min(1, max(0, scrolled / (contentHeight - viewportHeight)))
    }

    /// 1-based position of the selected volume in outline order, for the
    /// unfocused Volume pill and the volume header eyebrow. Nil with no
    /// outline or no selection.
    static func volumePosition(selectedVolumeId: String?, volumes: [OutlineVolume]) -> Int? {
        guard let selected = selectedVolumeId,
              let index = volumes.firstIndex(where: { $0.volumeId == selected })
        else { return nil }
        return index + 1
    }

    /// Unfocused Page pill (`Page N`) fill: the intra-page scroll fraction
    /// only — position within the current page. Clamped, never nil.
    /// Mirrors Android `pagePillFillFraction`.
    static func pagePillFillFraction(_ intraPageFraction: Double) -> Double {
        min(1, max(0, intraPageFraction))
    }

    /// Unfocused Volume pill (`Volume N`) fill: the current page fraction
    /// within the volume — page index plus intra-page scroll over the
    /// backend-reported total. Nil until the total is known.
    /// Mirrors Android `volumePillFillFraction`.
    static func volumePillFillFraction(
        pageIndex: Int,
        totalPages: Int?,
        intraPageFraction: Double
    ) -> Double? {
        guard let total = totalPages, total > 0 else { return nil }
        let intra = min(1, max(0, intraPageFraction))
        return min(1, max(0, (Double(max(0, pageIndex)) + intra) / Double(total)))
    }
}

// MARK: - 10. Relative-time rows

enum SavedRelativeTime {
    static func string(
        since date: Date, now: Date = Date(), locale: Locale, unitsStyle: RelativeDateTimeFormatter.UnitsStyle = .full
    ) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = unitsStyle
        formatter.dateTimeStyle = seconds < 60 ? .named : .numeric
        let components: DateComponents
        switch seconds {
        case 0..<60: components = DateComponents(second: 0)
        case 60..<3_600: components = DateComponents(minute: -(seconds / 60))
        case 3_600..<86_400: components = DateComponents(hour: -(seconds / 3_600))
        case 86_400..<7 * 86_400: components = DateComponents(day: -(seconds / 86_400))
        case 7 * 86_400..<30 * 86_400: components = DateComponents(weekOfMonth: -(seconds / (7 * 86_400)))
        case 30 * 86_400..<365 * 86_400: components = DateComponents(month: -(seconds / (30 * 86_400)))
        default: components = DateComponents(year: -(seconds / (365 * 86_400)))
        }
        return formatter.localizedString(from: components)
    }
}
