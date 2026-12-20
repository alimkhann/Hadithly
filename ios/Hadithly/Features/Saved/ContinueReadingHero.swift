import SwiftUI

struct ContinueReadingProgress: Equatable {
    let ordinal: Int
    let total: Int

    init?(ordinal: String?, total: Double?) {
        guard let ordinal, ordinal.utf8.allSatisfy({ (48...57).contains($0) }),
            let ordinal = Int(ordinal), ordinal > 0,
            let total, let total = Int(exactly: total), ordinal <= total
        else { return nil }
        self.ordinal = ordinal
        self.total = total
    }

    var fraction: Double { Double(ordinal) / Double(total) }

    func label(locale: Locale) -> String {
        String(
            format: AppLocalization.string("Hadith %1$@ of %2$@", locale: locale), locale: locale,
            ordinal.formatted(.number.locale(locale)), total.formatted(.number.locale(locale)))
    }
}

struct ContinueReadingHero: View {
    let entry: ProgressEntry
    let hadith: HadithRef
    let progress: ContinueReadingProgress?
    let readerEntry: Namespace.ID
    let onOpen: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let caption = progress?.label(locale: locale) ?? hadith.referenceDisplay
        VStack(spacing: Theme.Spacing.sm) {
            Text("Continue reading")
                .appFont(.headline, weight: .semibold)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Button(action: onOpen) {
                VStack(spacing: Theme.Spacing.sm) {
                    CollectionCover(position: Self.coverPosition(for: entry.collectionSlug))
                        .readerEntrySource(.continueReading(entry.collectionSlug), in: readerEntry)
                    if let progress {
                        ProgressView(value: progress.fraction)
                            .tint(Theme.accent)
                            .accessibilityHidden(true)
                    }
                    Text(hadith.collectionName)
                        .appFont(.subheadline, weight: .semibold)
                        .foregroundStyle(Theme.textPrimary)
                    Text(caption)
                        .appFont(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(QuietPressStyle())
            .accessibilityLabel(Text(verbatim: hadith.collectionName))
            .accessibilityValue(Text(verbatim: caption))
            .accessibilityIdentifier("today.continueCard.\(entry.collectionSlug)")
        }
        .frame(maxWidth: typeSize.isAccessibilitySize ? 200 : 212)
        .frame(maxWidth: .infinity)
    }

    static func newest(in entries: [ProgressEntry]) -> ProgressEntry? {
        entries.lazy.filter { $0.hadith != nil }.max { $0.updatedAt < $1.updatedAt }
    }

    static func coverPosition(for slug: String) -> Int {
        ReaderModels.collections.firstIndex(where: { $0.slug == slug }).map { $0 + 1 } ?? 0
    }
}
