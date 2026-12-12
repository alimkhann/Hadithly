import SwiftUI

/// Today shows up to three Continue Reading positions, newest first.
struct ContinueReadingRail: View {
    let entries: [ProgressEntry]
    let showsTitle: Bool
    let readerEntry: Namespace.ID
    let onOpen: (ProgressEntry, HadithRef) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if showsTitle {
                Text("Continue reading")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.md) {
                    ForEach(recentEntries) { entry in
                        if let hadith = entry.hadith {
                            Button {
                                onOpen(entry, hadith)
                            } label: {
                                ContinueReadingCard(hadith: hadith, position: collectionPosition(entry.collectionSlug))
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

    private func collectionPosition(_ slug: String) -> Int {
        ReaderModels.collections.firstIndex(where: { $0.slug == slug }).map { $0 + 1 } ?? 0
    }
}

private struct ContinueReadingCard: View {
    let hadith: HadithRef
    let position: Int
    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            CollectionCover(position: position).frame(width: 52, height: 76)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(hadith.collectionName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary).lineLimit(2)
                Text(hadith.referenceDisplay).font(.caption2).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
        }
        .frame(width: 218, alignment: .leading)
        .padding(Theme.Spacing.sm)
        .background(Theme.surface)
        .clipShape(Theme.Shape.panel)
    }
}
