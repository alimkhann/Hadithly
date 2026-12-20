import SwiftUI

enum SavedContentFilter: String, CaseIterable, Identifiable {
    case all, bookmarks, favorites, notes
    var id: Self { self }

    func entries(in items: [SavedItemEntry], folderId: String?) -> [SavedItemEntry] {
        items.filter { item in
            guard item.hadith != nil, folderId == nil || item.folderId == folderId else { return false }
            switch self {
            case .all: return true
            case .bookmarks: return item.bookmarkCreatedAt != nil
            case .favorites: return item.favoriteCreatedAt != nil
            case .notes: return item.noteContent != nil
            }
        }.sorted { $0.sortDate > $1.sortDate }
    }

    var title: String { switch self { case .all: "All"; case .bookmarks: "Bookmarks"; case .favorites: "Favorites"; case .notes: "Notes" } }
    var symbol: String { switch self { case .all: "square.stack"; case .bookmarks: "bookmark"; case .favorites: "heart"; case .notes: "note.text" } }
    var emptyTitle: String { switch self { case .all: "Nothing saved yet"; case .bookmarks: "No bookmarks yet"; case .favorites: "No favorites yet"; case .notes: "No notes yet" } }
    var emptyMessage: String { switch self {
    case .all: "Hold a hadith while reading to bookmark it, favorite it, or add a note."
    case .bookmarks: "Hold a hadith and choose Bookmark to keep your place here."
    case .favorites: "Hold a hadith and choose Favorite to find it here."
    case .notes: "Hold a hadith and choose Add note to keep your thoughts here."
    } }
}

enum SavedOrder {
    case recent, collection

    struct Row: Identifiable {
        let item: SavedItemEntry
        let heading: String?
        var id: String { item.id }
    }

    func rows(_ recent: [SavedItemEntry], locale: Locale) -> [Row] {
        guard self == .collection else { return recent.map { Row(item: $0, heading: nil) } }
        let editions = recent.compactMap { item in
            item.hadith.map { (slug: $0.collectionSlug, name: $0.collectionName) }
        }
        let groups = LibraryEditionGroup.visible(editions).sorted { left, right in
            let comparison = left.title.compare(right.title, options: [.caseInsensitive, .numeric], locale: locale)
            return comparison == .orderedSame ? left.id < right.id : comparison == .orderedAscending
        }
        let byWork = Dictionary(grouping: recent) { item in
            item.hadith.map { LibraryEditionGroup.workID(for: $0.collectionSlug) }
        }
        return groups.flatMap { group in
            (byWork[group.id] ?? []).enumerated().map { index, item in
                Row(item: item, heading: index == 0 ? group.title : nil)
            }
        }
    }
}

struct SavedFilterBar: View {
    @Binding var selection: SavedContentFilter
    var identifier = "saved.filter"
    @Namespace private var highlight
    @Environment(\.layoutDirection) private var direction
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        Group {
            if size.isAccessibilitySize {
                Menu {
                    Picker("Saved filter", selection: $selection) {
                        ForEach(SavedContentFilter.allCases) { filter in Label(LocalizedStringKey(filter.title), systemImage: filter.symbol).tag(filter) }
                    }
                } label: {
                    Label(LocalizedStringKey(selection.title), systemImage: selection.symbol)
                        .appFont(.body, weight: .medium).frame(maxWidth: .infinity, minHeight: 48)
                }.buttonStyle(.plain).accessibilityIdentifier(identifier)
            } else {
                GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(SavedContentFilter.allCases) { filter in
                        Button { selection = filter } label: {
                                VStack(spacing: Theme.Spacing.xs) {
                                Image(systemName: filter.symbol + (selection == filter && filter != .notes ? ".fill" : ""))
                                    .font(Theme.Typography.actionSymbol)
                                    Text(LocalizedStringKey(filter.title)).appFont(
                                        .caption2, weight: selection == filter ? .semibold : .regular)
                            }
                            .foregroundStyle(selection == filter ? palette.textPrimary : palette.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background {
                                if selection == filter {
                                    Capsule().fill(palette.interactiveSoft)
                                        .matchedGeometryEffect(id: "selection", in: highlight)
                                }
                            }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(LocalizedStringKey(filter.title)))
                        .accessibilityAddTraits(selection == filter ? .isSelected : [])
                        .accessibilityIdentifier("\(identifier).\(filter.rawValue)")
                    }
                    }.padding(Theme.Spacing.xs)
                .simultaneousGesture(DragGesture(minimumDistance: 6).onChanged { gesture in
                    guard abs(gesture.translation.width) > abs(gesture.translation.height) else { return }
                    let filters = SavedContentFilter.allCases
                    let physical = min(filters.count - 1, max(0, Int((gesture.location.x - 4) / max(1, (geometry.size.width - 8) / CGFloat(filters.count)))))
                    selection = filters[direction == .rightToLeft ? filters.count - 1 - physical : physical]
                })
                }.frame(height: 56)
            }
        }
        .readerControlSurface(in: Capsule())
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.step), value: selection)
    }
}

struct SavedEmptyState: View {
    let filter: SavedContentFilter
    var isFolder = false
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if size.isAccessibilitySize {
            ScrollView { content.fixedSize(horizontal: false, vertical: true) }
                .accessibilityIdentifier("saved.emptyScroll")
        } else { content }
    }

    private var content: some View {
        QuietEmptyState(title: isFolder ? "This folder is empty" : filter.emptyTitle,
            message: isFolder ? "Move saved hadiths into this folder from their menu." : filter.emptyMessage,
            symbol: isFolder ? "folder" : filter.symbol, artwork: !isFolder && filter == .all ? .saved : nil)
    }
}
