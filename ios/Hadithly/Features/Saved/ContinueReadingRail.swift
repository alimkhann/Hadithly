import SwiftUI

/// Today shows up to three Continue Reading positions, newest first.
struct ContinueReadingRail: View {
    let entries: [ProgressEntry]
    let showsTitle: Bool
    let readerEntry: Namespace.ID
    var cardWidth: CGFloat = 234
    let onOpen: (ProgressEntry, HadithRef) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if showsTitle {
                Text("Continue reading")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .shadow(color: Theme.background.opacity(0.65), radius: 4, y: 1)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.md) {
                    ForEach(recentEntries) { entry in
                        if let hadith = entry.hadith {
                            Button {
                                onOpen(entry, hadith)
                            } label: {
                                ContinueReadingCard(
                                    hadith: hadith,
                                    position: Self.coverPosition(for: entry.collectionSlug),
                                    width: cardWidth
                                )
                            }
                            .buttonStyle(.plain)
                            .readerEntrySource(.continueReading(entry.collectionSlug), in: readerEntry)
                            .accessibilityIdentifier("today.continueCard.\(entry.collectionSlug)")
                        }
                    }
                }
                .padding(.horizontal, showsTitle ? 16 : 0)
            }
            .padding(.horizontal, showsTitle ? -16 : 0)
        }
    }

    private var recentEntries: ArraySlice<ProgressEntry> {
        entries.filter { $0.hadith != nil }.sorted { $0.updatedAt > $1.updatedAt }.prefix(3)
    }

    static func coverPosition(for slug: String) -> Int {
        ReaderModels.collections.firstIndex(where: { $0.slug == slug }).map { $0 + 1 } ?? 0
    }
}

private struct ContinueReadingCard: View {
    let hadith: HadithRef
    let position: Int
    let width: CGFloat
    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            CollectionCover(position: position).frame(width: width * 52 / 234, height: width * 76 / 234)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(hadith.collectionName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary).lineLimit(2)
                Text(hadith.referenceDisplay).font(.caption).foregroundStyle(Theme.textPrimary.opacity(0.84)).lineLimit(
                    1)
            }
        }
        .padding(Theme.Spacing.sm)
        .frame(width: width, alignment: .leading)
        .background { DashboardGlass() }
        .contentShape(Theme.Shape.panel)
    }
}
