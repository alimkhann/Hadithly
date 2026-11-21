import SwiftUI

/// The Library is collection browsing, not a second progress dashboard.
/// Progress receives a deliberately empty visual slot until H2 supplies an
/// authoritative collection summary.
struct LibraryView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(UserLibraryModel.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Namespace private var readerEntry
    @State private var openTarget: ReaderOpenTarget?
    @State private var presentation: Presentation = .grid
    @State private var model = LibraryModel()

#if DEBUG
    private var isPreview = false
    init(previewLoading: Bool? = nil, progressExamples: Bool = false) {
        isPreview = previewLoading != nil
        let preview = LibraryModel()
        if let previewLoading { preview.seedPreview(loading: previewLoading, progressExamples: progressExamples) }
        _model = State(initialValue: preview)
    }
#endif

    private enum Presentation: Hashable { case grid, list }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 16), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !dynamicTypeSize.isAccessibilitySize {
                    Text("Library")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.trailing, 60)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
                Group {
                    switch presentation {
                    case .grid:
                        LazyVGrid(columns: columns, spacing: 24) {
                            ForEach(Array(ReaderModels.collections.enumerated()), id: \.element.slug) { index, collection in
                                collectionGridItem(slug: collection.slug, name: collection.name, position: index + 1)
                            }
                        }
                    case .list:
                        LazyVStack(spacing: 12) {
                            ForEach(Array(ReaderModels.collections.enumerated()), id: \.element.slug) { index, collection in
                                collectionListItem(slug: collection.slug, name: collection.name, position: index + 1)
                            }
                        }
                    }
                }
                .padding(16)
                .id(presentation)
                .transition(.opacity)
            }
        }
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.step), value: presentation)
        .background(Theme.background)
        .appTabTitle("Library")
        .toolbar(dynamicTypeSize.isAccessibilitySize ? .visible : .hidden, for: .navigationBar)
        .toolbar {
            if dynamicTypeSize.isAccessibilitySize {
                ToolbarItem(placement: .topBarTrailing) { layoutToggle(inToolbar: true) }
            }
        }
        .overlay(alignment: .topTrailing) {
            if !dynamicTypeSize.isAccessibilitySize {
                layoutToggle(inToolbar: false)
                    .padding(.trailing, 16)
            }
        }
        .task {
#if DEBUG
            if isPreview { return }
#endif
            library.refresh()
            model.start(convex: environment.convex)
            ReaderPrefetch.warmEntry(
                convex: environment.convex,
                target: ReaderPrefetchTargets.entryTarget(progress: library.continueReading), pages: environment.readerPages
            )
        }
        .readerEntryCover(item: $openTarget, in: readerEntry)
    }

    private func layoutToggle(inToolbar: Bool) -> some View {
        Button {
            presentation = presentation == .grid ? .list : .grid
        } label: {
            let icon = Image(systemName: presentation == .grid ? "list.bullet" : "square.grid.2x2")
                .font(.system(size: 18, weight: .medium)).dynamicTypeSize(.large)
            if inToolbar {
                icon
            } else {
                icon.frame(width: 44, height: 44).readerControlSurface(in: Circle()).contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(presentation == .grid ? "Show Library list" : "Show Library grid")))
        .accessibilityIdentifier("library.layoutToggle")
    }

    private func collectionGridItem(slug: String, name: String, position: Int) -> some View {
        Button { openTarget = collectionTarget(slug: slug, name: name) } label: {
            VStack(alignment: .leading, spacing: 9) {
                CollectionCover(position: position)
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? 200 : .infinity)
                    .readerEntrySource(.collection(slug), in: readerEntry)
                    .frame(maxWidth: .infinity)
                CollectionTitle(number: position, name: name)
                progressSlot(summary(for: slug))
            }
        }
        .buttonStyle(QuietPressStyle())
        .accessibilityLabel("\(position). \(name)")
        .accessibilityIdentifier("library.collection.\(slug)")
    }

    private func collectionListItem(slug: String, name: String, position: Int) -> some View {
        Button { openTarget = collectionTarget(slug: slug, name: name) } label: {
            HStack(spacing: 14) {
                CollectionCover(position: position)
                    .frame(width: 56, height: 82)
                    .readerEntrySource(.collection(slug), in: readerEntry)
                VStack(alignment: .leading, spacing: 7) {
                    CollectionTitle(number: position, name: name, font: .body)
                    progressSlot(summary(for: slug))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(QuietPressStyle())
        .accessibilityLabel("\(position). \(name)")
        .accessibilityIdentifier("library.collection.\(slug)")
    }

    private func collectionTarget(slug: String, name: String) -> ReaderOpenTarget {
        guard let progress = library.progress.first(where: { $0.collectionSlug == slug }),
              let hadith = progress.hadith,
              let position = progress.position
        else { return ReaderOpenTarget(slug: slug, name: name, entrySource: .collection(slug)) }
        return ReaderOpenTarget(slug: slug, name: name, volumeId: hadith.volumeId,
                                hadithNumber: hadith.hadithNumber, source: .continueReading,
                                position: position, entrySource: .collection(slug))
    }

    private func progressSlot(_ summary: LibraryModel.ProgressSummary?) -> some View {
        let label: String = switch summary?.state {
        case "unopened": AppLocalization.string("Not started", locale: locale)
        case "in_progress":
            if let read = summary?.readOrdinal, let total = summary?.totalHadiths, total > 0 {
                String(format: AppLocalization.string("Hadith %1$@ of %2$@", locale: locale), locale: locale,
                       Int(read).formatted(.number.locale(locale)), Int(total).formatted(.number.locale(locale)))
            } else { AppLocalization.string("Continue reading", locale: locale) }
        case "completed": AppLocalization.string("Complete", locale: locale)
        case "stale": AppLocalization.string("Position unavailable", locale: locale)
        default: AppLocalization.string("Progress unavailable", locale: locale)
        }
        return VStack(alignment: .leading, spacing: 4) {
            if summary == nil && model.isLoading {
                ContentSkeleton(kind: .compact, label: "Loading reading progress")
            } else {
            GeometryReader { proxy in
                Capsule().fill(Theme.surfaceElevated)
                if let fraction = progressFraction(summary) {
                    Capsule().fill(Theme.accent).frame(width: proxy.size.width * fraction)
                }
            }
            .frame(height: 3)
            Text(label).font(.caption2).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private func progressFraction(_ summary: LibraryModel.ProgressSummary?) -> CGFloat? {
        guard summary?.state == "in_progress", let read = summary?.readOrdinal,
              let total = summary?.totalHadiths, total > 0 else { return nil }
        return min(1, max(0, read / total))
    }

    private func summary(for slug: String) -> LibraryModel.ProgressSummary? {
        if let progress = library.progress(for: slug), model.progressSummaries[slug]?.state == "unopened" {
            return .init(collectionSlug: slug, state: "in_progress", totalHadiths: model.progressSummaries[slug]?.totalHadiths, readOrdinal: Double(progress.hadith?.hadithNumber ?? "") )
        }
        return model.progressSummaries[slug]
    }
}

struct CollectionTitle: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let number: Int
    let name: String
    var font: Font = .subheadline
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(number)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
                .fixedSize()
            Text(name)
                .font(font.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.leading)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: dynamicTypeSize.isAccessibilitySize)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}
