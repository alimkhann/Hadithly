import ConvexMobile
import Foundation



enum ReaderAxisLock: Equatable {
    case undecided
    case horizontal
    case vertical
}

enum ReaderAxisLockPolicy {
    static let lockDistance: CGFloat = 12
    static let dominanceRatio: CGFloat = 1.5
    static let turnDistance: CGFloat = 55
    static let flickVelocity: CGFloat = 700

    static func lock(for translation: CGPoint) -> ReaderAxisLock {
        let horizontal = abs(translation.x)
        let vertical = abs(translation.y)
        guard max(horizontal, vertical) >= lockDistance else { return .undecided }
        if horizontal > vertical * dominanceRatio { return .horizontal }
        if vertical > horizontal * dominanceRatio { return .vertical }
        if horizontal > vertical { return .horizontal }
        if vertical > horizontal { return .vertical }
        return .undecided
    }

    static func update(current: ReaderAxisLock, translation: CGPoint) -> ReaderAxisLock {
        guard current == .undecided else { return current }
        return lock(for: translation)
    }
}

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


enum ReaderConfirmedTap {
    static let maxMovement: Double = 10
    static let maxDuration: TimeInterval = 0.4

    static func isConfirmedTap(movement: Double, duration: TimeInterval) -> Bool {
        duration >= 0 && movement < maxMovement && duration < maxDuration
    }
}

struct ReaderVerticalLandingPage: Equatable {
    let volumeId: String
    let pageIndex: Int
}

enum ReaderVerticalLanding: Equatable {
    case header
    case semantic(providerHadithId: String, normalizedOffset: Double)
}

struct ReaderViewportLayout: Equatable {
    let projection: String
    let width: Double
    let height: Double
    let texts: [String]
}

struct ReaderViewportSnapshot: Equatable {
    let layout: ReaderViewportLayout
    let offsetY: Double
}

struct ReaderVerticalLandingRequest: Equatable, Identifiable {
    let id: Int
    let page: ReaderVerticalLandingPage
    let landing: ReaderVerticalLanding
    var viewport: ReaderViewportSnapshot? = nil
    var sessionGeneration: Int? = nil
}


extension ReaderNarratorLine {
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

enum ReaderVolumeTitle {
    static let formatKey = "Volume %lld"

    static func cornerTitle(_ title: String, localizedFormat: (Int) -> String) -> String {
        guard let number = volumeNumber(in: title) else { return title }
        return localizedFormat(number)
    }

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
        guard arabicVisible, !translationVisible,
              let number = volumeNumber(in: title)
        else { return title }
        return localizedFormat(number)
    }
}

extension ReaderChapterLine {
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
    static func actualTitle(
        volume: OutlineVolume,
        arabicVisible: Bool = true,
        translationVisible: Bool = true
    ) -> String {
        if let first = volume.firstChapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !first.isEmpty {
            return first
        }
        if let firstChapter = volume.chapters?.first {
            return ReaderChapterLine.displayTitle(
                title: firstChapter.title,
                arabicTitle: firstChapter.arabicTitle,
                arabicVisible: arabicVisible,
                translationVisible: translationVisible
            )
        }
        return volume.displayTitle
    }
}


enum ReaderBookmarkPlacement: Equatable {
    case pageStart
    case currentHadith
}

enum ReaderBookmarkTarget {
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


struct EnglishSearchResult: Decodable, Identifiable, Equatable, Sendable {
    let hadithId: String
    let canonicalId: String
    let collectionSlug: String
    let providerHadithId: String
    let referenceDisplay: String
    let snippet: String

    let layeredLocation: LayeredPassageLocation?
    let searchSource: String?
    let searchDigest: String?
    let searchDeadline: Double?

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
        searchDigest: String? = nil,
        searchDeadline: Double? = nil
    ) {
        self.hadithId = hadithId
        self.canonicalId = canonicalId
        self.collectionSlug = collectionSlug
        self.providerHadithId = providerHadithId
        self.referenceDisplay = referenceDisplay
        self.snippet = snippet
        self.layeredLocation = layeredLocation
        self.searchSource = searchSource
        self.searchDigest = searchDigest
        self.searchDeadline = searchDeadline
    }

    init(from decoder: Decoder) throws {
        layeredLocation = nil
        searchSource = nil
        searchDigest = nil
        searchDeadline = nil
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
    static func navigable(_ results: [EnglishSearchResult]) -> [EnglishSearchResult] {
        results.filter { !$0.providerHadithId.isEmpty }
    }
}


enum ReaderPrefetchTargets {
    static let maxAdjacentVolumes = 2
    static let defaultSearchLimit = 10

    static func entryTarget(progress: ProgressEntry?) -> ReaderPrefetchEntry? {
        guard let progress, let hadith = progress.hadith else { return nil }
        return ReaderPrefetchEntry(
            collectionSlug: progress.collectionSlug,
            volumeId: hadith.volumeId,
            hadithNumber: hadith.hadithNumber
        )
    }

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


struct ReaderPrefetchEntry: Equatable {
    let collectionSlug: String
    let volumeId: String?
    let hadithNumber: String?
}

enum ReaderPrefetch {
    static func warmEntry(
        convex: ConvexClientWithAuth<String>,
        target: ReaderPrefetchEntry?,
        pages: ReaderPageContentStore? = nil
    ) {
        guard let target else { return }
        Task { @MainActor in
            let store = pages ?? ReaderPageContentStore(convex: convex)
            let context = store.contextVersion
            _ = try? await convex.action(
                "actions/hadithData:getCollectionOutline",
                with: ["collectionSlug": target.collectionSlug as ConvexEncodable?]
            ) as CollectionOutlineResult
            if let volumeId = target.volumeId {
                _ = try? await store.load(.init(collection: target.collectionSlug, volume: volumeId, index: 0), expectedVersion: context)
            }
        }
    }
}


enum ReaderProgressBars {
    static func volumeFraction(selectedVolumeId: String?, volumes: [OutlineVolume]) -> Double? {
        guard !volumes.isEmpty,
              let selected = selectedVolumeId,
              let index = volumes.firstIndex(where: { $0.volumeId == selected })
        else { return nil }
        return Double(index + 1) / Double(volumes.count)
    }

    static func pageFraction(pageIndex: Int, totalPages: Int?) -> Double? {
        guard let total = totalPages, total > 0 else { return nil }
        return min(1, max(0, Double(pageIndex + 1) / Double(total)))
    }

    static func scrollFraction(contentHeight: CGFloat, viewportHeight: CGFloat, scrolled: CGFloat) -> Double {
        guard contentHeight > viewportHeight, viewportHeight > 0 else { return 1 }
        return min(1, max(0, scrolled / (contentHeight - viewportHeight)))
    }

    static func volumePosition(selectedVolumeId: String?, volumes: [OutlineVolume]) -> Int? {
        guard let selected = selectedVolumeId,
              let index = volumes.firstIndex(where: { $0.volumeId == selected })
        else { return nil }
        return index + 1
    }

    static func pagePillFillFraction(_ intraPageFraction: Double) -> Double {
        min(1, max(0, intraPageFraction))
    }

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


enum SavedRelativeTime {
    static func string(since date: Date, now: Date = Date(), locale: Locale) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .full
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
