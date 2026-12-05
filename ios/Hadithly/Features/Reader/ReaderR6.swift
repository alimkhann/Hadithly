import Foundation
import SwiftUI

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
        case "sahih":
            self = .sahih
        case "hasan":
            self = .hasan
        case "daif", "dhaif", "daeef":
            self = .daif
        default:
            self = .unverified
        }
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
        Color(hex: hex(for: kind, dark: palette == .dark))
    }
}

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
        text(for: hadith)
    }
}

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

enum ReaderNarratorPlacement: Equatable {
    case aboveArabic
    case belowArabic

    static func placement(arabicVisible: Bool, translationVisible: Bool) -> ReaderNarratorPlacement {
        if arabicVisible, !translationVisible {
            return .aboveArabic
        }
        return .belowArabic
    }
}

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

enum ReaderVolumeRange {
    static func isFullyCached(pages: [ReaderPageResult]) -> Bool {
        guard !pages.isEmpty else { return false }
        guard pages.allSatisfy({ !$0.isPlaceholder }) else { return false }
        return pages.last?.hasMore == false
    }

    static func endpointIDs(pages: [ReaderPageResult]) -> (first: String, last: String)? {
        let ids = pages.flatMap { $0.items }.map { $0.providerHadithId }
        guard let first = ids.first, let last = ids.last else { return nil }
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

enum ReaderVolumeHeader {
    static func showsHeader(pageIndex: Int) -> Bool {
        pageIndex == 0
    }

    static func showsCornerLabel(pageIndex: Int) -> Bool {
        !showsHeader(pageIndex: pageIndex)
    }
}

enum ReaderPagePills {
    enum Target: Equatable {
        case page(Int)
        case volumeFirst(volumeId: String)
        case volumeLast(volumeId: String)
    }

    struct Pill: Equatable {
        let label: String
        let target: Target
        let turn: ReaderPageTurn
        let crossesVolume: Bool
    }

    struct State: Equatable {
        let previous: Pill?
        let next: Pill?
    }

    static func state(
        pageIndex: Int,
        hasPreviousPage: Bool,
        hasNextPage: Bool,
        atLoadedPage: Bool,
        volumes: [OutlineVolume],
        selectedVolumeId: String?
    ) -> State {
        let selectedIndex = volumes.firstIndex { $0.volumeId == selectedVolumeId }
        let previous: Pill?
        if hasPreviousPage {
            previous = Pill(
                label: "Page \(pageIndex)",
                target: .page(pageIndex - 1),
                turn: .previous,
                crossesVolume: false
            )
        } else if atLoadedPage, let index = selectedIndex, index > 0 {
            let neighbor = volumes[index - 1]
            previous = Pill(
                label: neighbor.displayTitle,
                target: .volumeLast(volumeId: neighbor.volumeId),
                turn: .previous,
                crossesVolume: true
            )
        } else {
            previous = nil
        }
        let next: Pill?
        if hasNextPage {
            next = Pill(
                label: "Page \(pageIndex + 2)",
                target: .page(pageIndex + 1),
                turn: .next,
                crossesVolume: false
            )
        } else if atLoadedPage, let index = selectedIndex, index < volumes.count - 1 {
            let neighbor = volumes[index + 1]
            next = Pill(
                label: neighbor.displayTitle,
                target: .volumeFirst(volumeId: neighbor.volumeId),
                turn: .next,
                crossesVolume: true
            )
        } else {
            next = nil
        }
        return State(previous: previous, next: next)
    }

    static func chevronImage(for turn: ReaderPageTurn, pageDirection: HorizontalDirection) -> String {
        let pointsLeft = switch pageDirection {
        case .ltr: turn == .previous
        case .rtl: turn == .next
        }
        return pointsLeft ? "chevron.left" : "chevron.right"
    }
}
