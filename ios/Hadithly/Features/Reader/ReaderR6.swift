import Foundation
import SwiftUI

/// Slice A (R6): Sajda-quiet page view-model logic.
///
/// Every type here is pure and UI-framework-free except for the grade-dot
/// color resolver, so the full slice-A contract is provable in unit tests:
/// grade mapping, compact source labels, bracketed header text, narrator
/// visibility, saved-state markers, chapter subtitles, volume corner/range
/// rules, and the per-block action set. Copy/share payloads are untouched
/// (`ReaderShare` keeps the full source line).
enum ReaderGradeKind: String, Equatable {
    case sahih
    case hasan
    case daif
    case unverified

    init(normalizedGrade: String?) {
        switch normalizedGrade?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        {
        case "sahih", "ṣaḥīḥ", "صحيح":
            self = .sahih
        case "hasan", "ḥasan", "حسن":
            self = .hasan
        case "daif", "dhaif", "daeef", "da'if", "da’if", "ḍaʿīf", "ضعيف":
            self = .daif
        default:
            self = .unverified
        }
    }

    /// The publisher may retain `unknown` in its machine field while supplying
    /// a literal attributed grade. Only exact, unambiguous labels are recognized;
    /// a qualified or conflicting assessment never becomes a generic grade.
    static func consensus(_ assessments: [LayeredPassage.Grade]) -> Self {
        guard !assessments.isEmpty else { return .unverified }
        let resolved = assessments.map { item -> Self in
            guard !item.authority.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                LayeredContent.isSourceURL(item.sourceUrl)
            else { return .unverified }
            let normalized = Self(normalizedGrade: item.grade)
            let literal = Self(normalizedGrade: item.label)
            if normalized != .unverified {
                return literal == .unverified || literal == normalized ? normalized : .unverified
            }
            guard item.grade.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "unknown" else {
                return .unverified
            }
            return literal
        }
        guard let first = resolved.first, first != .unverified,
            resolved.allSatisfy({ $0 == first })
        else { return .unverified }
        return first
    }

    static func forHadith(_ hadith: ReaderHadith) -> Self {
        if let assessments = hadith.layeredGrades { return consensus(assessments) }
        return Self(
            normalizedGrade: hadith.authenticity.claimScope == "hadith" ? hadith.authenticity.normalizedGrade : nil)
    }

    var accessibilityName: String {
        switch self {
        case .sahih: "Sahih"
        case .hasan: "Hasan"
        case .daif: "Daif"
        case .unverified: "Unverified"
        }
    }
}

/// Display-only publisher mark. Never infers a source from language,
/// collection title, or another edition's record.
enum ReaderProvenance {
    static func publisherMark(_ publisher: String) -> String {
        let value = publisher.trimmingCharacters(in: .whitespacesAndNewlines)
        switch value.lowercased() {
        case "fawaz", "fawaz hadith api", "isnad.link (via fawaz hadith api)": return "F"
        case "sunnah.now": return "SN"
        case "sunnah.com": return "SC"
        case "samt", "samt.io", "samt-qa": return "ST"
        case "hadeethenc", "hadeethenc.com": return "HE"
        case "islamhouse", "islamhouse.com": return "IH"
        case "rowad", "rowad translation center": return "RT"
        case "mhashim6": return "MH"
        default:
            if value.hasPrefix("OpenITI / HadithHub (") { return "OI" }
            let words = value.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            let initials = words.prefix(3).compactMap(\.first)
            return initials.count > 1 ? String(initials).uppercased() : String(value.prefix(3)).uppercased()
        }
    }
}

/// The grade dot beside the compact source label. Colors are fixed pairs —
/// a brighter value on dark backgrounds, a darker value on light/paper —
/// so the dot stays visible on all four reader themes.
enum ReaderGradeDot {
    static func hex(for kind: ReaderGradeKind, dark: Bool) -> String {
        switch (kind, dark) {
        case (.sahih, true): "34D399"
        case (.sahih, false): "15803D"
        case (.hasan, true): "FBBF24"
        case (.hasan, false): "B45309"
        case (.daif, true): "F87171"
        case (.daif, false): "B91C1C"
        case (.unverified, true): "9CA3AF"
        case (.unverified, false): "6B7280"
        }
    }

    static func color(for kind: ReaderGradeKind, palette: ReaderPalette) -> Color {
        Color(hex: hex(for: kind, dark: palette.isDark))
    }
}

/// The compact tappable source label: `short name – provider id`.
/// The full source line stays in copy/share payloads; the page shows only
/// this quiet label with the grade dot before it.
enum ReaderSourceLabel {
    static func shortName(collectionSlug: String, collectionName: String) -> String {
        switch collectionSlug {
        case "bukhari": "Bukhari"
        case "muslim": "Muslim"
        case "sunan-nasai": "Nasa'i"
        case "abu-dawood": "Abu Dawud"
        case "tirmidhi": "Tirmidhi"
        case "ibn-majah": "Ibn Majah"
        case "mishkat-al-masabih": "Mishkat"
        default: collectionName
        }
    }

    static func text(for hadith: ReaderHadith) -> String {
        if hadith.provider == "layered" { return hadith.referenceDisplay }
        if hadith.provider == "fawaz_private" { return "Fawaz #\(hadith.providerHadithId)" }
        return
            "\(shortName(collectionSlug: hadith.collectionSlug, collectionName: hadith.collectionName)) – \(hadith.providerHadithId)"
    }

    static func headerText(for hadith: ReaderHadith) -> String {
        if hadith.provider == "layered" { return hadith.readingReference }
        let name = shortName(collectionSlug: hadith.collectionSlug, collectionName: hadith.collectionName)
        guard hadith.provider == "sunnah_now" || hadith.provider == "fawaz_private",
            !hadith.providerHadithId.isEmpty
        else { return name }
        return "\(name) · \(hadith.providerHadithId)"
    }
}

/// The narrator line shows in every visibility mode (round-2 correction):
/// it is hidden only when there is no narrator text or when both text
/// layers are hidden (a state the F2 contract rejects before it renders).
enum ReaderNarratorLine {
    static func shouldShow(
        narrator: String?,
        arabicVisible: Bool,
        translationVisible: Bool
    ) -> Bool {
        guard arabicVisible || translationVisible else { return false }
        guard let narrator = narrator?.trimmingCharacters(in: .whitespacesAndNewlines),
              !narrator.isEmpty
        else { return false }
        return true
    }
}

/// Saved-state mini markers: small non-interactive indicators inline after
/// the header label. Bookmark first, then favorite, then the green note
/// marker. Notes stay actionable through the long-press menu, VoiceOver
/// actions, and the bottom menu — the marker only signals presence.
enum ReaderSavedMarker: Hashable {
    case bookmark
    case favorite
    case note
}

enum ReaderSavedMarkers {
    static func visible(bookmarked: Bool, favorited: Bool, hasNote: Bool = false) -> [ReaderSavedMarker] {
        var markers: [ReaderSavedMarker] = []
        if bookmarked { markers.append(.bookmark) }
        if favorited { markers.append(.favorite) }
        if hasNote { markers.append(.note) }
        return markers
    }
}

/// The seven R5 actions. The sighted path is the long-press context menu;
/// VoiceOver custom actions are the screen-reader equivalent. Report stays
/// gated on a loaded non-English translation, exactly like the menu.
enum ReaderHadithAction: String, CaseIterable, Equatable {
    case bookmark
    case favorite
    case note
    case copy
    case share
    case report
    case suggest
}

enum ReaderHadithActions {
    static func available(hasLoadedTranslation: Bool) -> [ReaderHadithAction] {
        hasLoadedTranslation
            ? ReaderHadithAction.allCases
            : ReaderHadithAction.allCases.filter { $0 != .report }
    }
}

/// Chapter transition subtitle: the Arabic title renders as a second line
/// only when the source provided one and it differs from the title.
/// Hadith rows carry no Arabic chapter title, so the outline's
/// source-provided chapters are consulted by chapter id. Nothing is
/// synthesized: no match means no subtitle.
enum ReaderChapterLine {
    static func arabicSubtitle(title: String, arabicTitle: String?, arabicVisible: Bool) -> String? {
        guard arabicVisible else { return nil }
        guard let arabic = arabicTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !arabic.isEmpty, arabic != title
        else { return nil }
        return arabic
    }

    static func arabicTitle(
        forChapterId chapterId: String?,
        in volumes: [OutlineVolume],
        volumeId: String?
    ) -> String? {
        guard let chapterId, !chapterId.isEmpty else { return nil }
        let chapters = volumes.first { $0.volumeId == volumeId }?.chapters ?? []
        return chapters.first { $0.chapterId == chapterId }?.arabicTitle
    }
}

/// Page-top corner label and volume-range rules. The `: first–last`
/// hadith-number range is appended ONLY when the volume is fully cached
/// (every loaded page is real and the backend reports no further pages)
/// and the range is computable from loaded items; otherwise title only.
enum ReaderVolumeRange {
    static func isFullyCached(pages: [ReaderPageResult]) -> Bool {
        guard let first = pages.first, first.totalPages == pages.count,
            let volume = first.items.first?.volumeId, let collection = first.items.first?.collectionSlug,
            pages.last?.hasMore == false
        else { return false }
        return pages.enumerated().allSatisfy { index, page in
            page.page == index + 1 && page.totalPages == first.totalPages
                && page.contentVersion == first.contentVersion
                && page.paginationVersion == first.paginationVersion && !page.items.isEmpty
                && page.hasMore == (index + 1 < first.totalPages)
                && page.items.allSatisfy { $0.volumeId == volume && $0.collectionSlug == collection }
        }
    }

    /// First/last provider ids across loaded (non-empty) pages.
    static func endpointIDs(pages: [ReaderPageResult]) -> (first: String, last: String)? {
        let rows = pages.flatMap(\.items)
        guard let first = rows.first?.rangeDisplayNumber, let last = rows.last?.rangeDisplayNumber else { return nil }
        return (first, last)
    }

    static func cornerText(volumeTitle: String, pages: [ReaderPageResult]) -> String {
        guard isFullyCached(pages: pages),
              let range = endpointIDs(pages: pages)
        else { return volumeTitle }
        if range.first == range.last { return "\(volumeTitle): \(range.first)" }
        return "\(volumeTitle): \(range.first)–\(range.last)"
    }
}

/// Volume-start header rule: the title header with its localized count
/// line renders on the first page of a volume only. The page-top corner
/// label yields to it there so the title never repeats on one page.
enum ReaderVolumeHeader {
    static func showsHeader(pageIndex: Int) -> Bool {
        pageIndex == 0
    }

    static func showsCornerLabel(pageIndex: Int) -> Bool {
        !showsHeader(pageIndex: pageIndex)
    }
}

/// The two bottom page pills (R6 round 2, Sajda `209 Page` style): LEFT is
/// the previous page, RIGHT is the next page. Every pill carries one snug
/// internal chevron pointing the logical way; the stack keeps the ambient
/// layout direction, so in RTL the previous pill sits on the right with
/// mirrored chevrons while the labels stay logical.
///
/// At a volume edge the outward pill names the neighboring volume (its full
/// localized title, never a bare number) and jumps across: the first page
/// of a volume (unless it is the first volume) offers the previous
/// volume's LAST page; the last page (unless last volume) offers the next
/// volume's FIRST page. The absolute ends have no outward pill. Volume
/// order is the outline order.
enum ReaderPagePills {
    enum Target: Equatable {
        case page(Int)
        case volumeFirst(volumeId: String)
        case volumeLast(volumeId: String)
    }

    struct Pill: Equatable {
        /// The pill text without the chevron (`Page 4`, or the neighbor
        /// volume's full title at a volume edge).
        let label: String
        let target: Target
        /// The logical turn this pill performs.
        let turn: ReaderPageTurn
        /// True when the pill crosses into another volume.
        let crossesVolume: Bool
    }

    struct State: Equatable {
        let previous: Pill?
        let next: Pill?
    }

    static func neighboringVolume(
        _ turn: ReaderPageTurn, volumes: [OutlineVolume], selectedVolumeId: String?, skipEmptyVolumes: Bool
    ) -> OutlineVolume? {
        guard let selectedVolumeId, let index = volumes.firstIndex(where: { $0.volumeId == selectedVolumeId }) else {
            return nil
        }
        let eligible: (OutlineVolume) -> Bool = { !skipEmptyVolumes || $0.hadithCount > 0 }
        return switch turn {
        case .previous: volumes.prefix(index).last(where: eligible)
        case .next: volumes.dropFirst(index + 1).first(where: eligible)
        }
    }

    static func state(
        pageIndex: Int,
        lastPageIndex: Int? = nil,
        hasPreviousPage: Bool,
        hasNextPage: Bool,
        atLoadedPage: Bool,
        volumes: [OutlineVolume],
        selectedVolumeId: String?,
        skipEmptyVolumes: Bool = false
    ) -> State {
        let previous: Pill?
        if hasPreviousPage {
            previous = Pill(
                label: "Page \(pageIndex)",
                target: .page(pageIndex - 1),
                turn: .previous,
                crossesVolume: false
            )
        } else if atLoadedPage,
            let neighbor = neighboringVolume(
                .previous, volumes: volumes, selectedVolumeId: selectedVolumeId, skipEmptyVolumes: skipEmptyVolumes)
        {
            previous = Pill(
                label: neighbor.navigationTitle,
                target: .volumeLast(volumeId: neighbor.volumeId),
                turn: .previous,
                crossesVolume: true
            )
        } else {
            previous = nil
        }
        let next: Pill?
        if hasNextPage {
            let target = (lastPageIndex ?? pageIndex) + 1
            next = Pill(
                label: "Page \(target + 1)",
                target: .page(target),
                turn: .next,
                crossesVolume: false
            )
        } else if atLoadedPage,
            let neighbor = neighboringVolume(
                .next, volumes: volumes, selectedVolumeId: selectedVolumeId, skipEmptyVolumes: skipEmptyVolumes)
        {
            next = Pill(
                label: neighbor.navigationTitle,
                target: .volumeFirst(volumeId: neighbor.volumeId),
                turn: .next,
                crossesVolume: true
            )
        } else {
            next = nil
        }
        return State(previous: previous, next: next)
    }

    /// The chevron image inside a pill: it points back (previous) or
    /// forward (next) in the reading direction, so RTL mirrors both pills.
    static func chevronImage(for turn: ReaderPageTurn, pageDirection: HorizontalDirection) -> String {
        let pointsLeft = switch pageDirection {
        case .ltr: turn == .previous
        case .rtl: turn == .next
        }
        return pointsLeft ? "chevron.left" : "chevron.right"
    }
}
