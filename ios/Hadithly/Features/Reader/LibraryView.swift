import SwiftUI

/// The Library is collection browsing, not a second progress dashboard.
/// Progress receives a deliberately empty visual slot until H2 supplies an
/// authoritative collection summary.
struct LibraryView: View {
    let readerEntry: ReaderEntryPresentation

    @Environment(AppEnvironment.self) private var environment
    @Environment(UserLibraryModel.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if FAWAZ_PREVIEW
    @Environment(FawazPreviewSession.self) private var preview
    #endif

    @State private var presentation: Presentation = .grid
    @State private var model = LibraryModel()

#if DEBUG
    private var isPreview = false
    init(readerEntry: ReaderEntryPresentation, previewLoading: Bool? = nil, progressExamples: Bool = false) {
        self.readerEntry = readerEntry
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

    private var collections: [(slug: String, name: String)] {
        #if FAWAZ_PREVIEW
        preview.collections
        #else
        Self.mergedCollections(environment.offline.curatedCollections)
        #endif
    }

    static func mergedCollections(_ published: [(slug: String, name: String)]) -> [(slug: String, name: String)] {
        var seen = Set<String>()
        return (ReaderModels.collections + published).filter { seen.insert($0.slug).inserted }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TabHeading.contentGap) {
                TabHeading("Library")
                    .padding(.trailing, dynamicTypeSize.isAccessibilitySize ? 0 : 60)
                #if FAWAZ_PREVIEW
                if let catalog = preview.catalog {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text(
                            "\(catalog.collections.count) collections · \(catalog.editionCount) editions · \(catalog.languageCount) languages"
                        )
                        .foregroundStyle(Theme.textSecondary).accessibilityIdentifier("fawaz.catalog.counts")
                        NavigationLink("Fawaz editions and coverage") { FawazEditionsView() }
                    }
                    .font(.footnote)
                } else {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text("Private Fawaz catalog").font(.headline)
                        FawazCatalogControls()
                    }
                }
                #endif
                Group {
                    switch presentation {
                    case .grid:
                        LazyVGrid(columns: columns, spacing: 24) {
                            ForEach(Array(collections.enumerated()), id: \.element.slug) { index, collection in
                                collectionGridItem(slug: collection.slug, name: collection.name, position: index + 1)
                                    .task {
                                        if !AppMode.isPrivatePreview {
                                            await environment.offline.loadMoreContentCollections(after: collection.slug)
                                        }
                                    }
                                    .task(id: nextLayeredPage(after: index)) {
                                        if let cursor = nextLayeredPage(after: index) {
                                            await environment.offline.loadMoreLayeredCollections(after: cursor)
                                        }
                                    }
                            }
                        }
                    case .list:
                        LazyVStack(spacing: 12) {
                            ForEach(Array(collections.enumerated()), id: \.element.slug) { index, collection in
                                collectionListItem(slug: collection.slug, name: collection.name, position: index + 1)
                                    .task {
                                        if !AppMode.isPrivatePreview {
                                            await environment.offline.loadMoreContentCollections(after: collection.slug)
                                        }
                                    }
                                    .task(id: nextLayeredPage(after: index)) {
                                        if let cursor = nextLayeredPage(after: index) {
                                            await environment.offline.loadMoreLayeredCollections(after: cursor)
                                        }
                                    }
                            }
                        }
                    }
                }
                .id(presentation)
                .transition(.opacity)
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.bottom, Theme.Spacing.lg)
        }
        .contentMargins(.top, TabHeading.topInset, for: .scrollContent)
        .padding(.trailing, dynamicTypeSize.isAccessibilitySize ? 60 : 0)
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.step), value: presentation)
        .background(Theme.background)
        .appTabTitle("Library")
        .overlay(alignment: .topTrailing) {
            layoutToggle
                .padding(.top, TabHeading.topInset)
                .padding(.trailing, Theme.Spacing.lg)
        }
        .task {
            guard !AppMode.isPrivatePreview else { return }
#if DEBUG
            if isPreview { return }
            #endif
            await environment.offline.refreshContentCatalog()
            library.refresh()
            model.start(convex: environment.convex)
            ReaderPrefetch.warmEntry(
                convex: environment.convex,
                target: ReaderPrefetchTargets.entryTarget(progress: library.continueReading), pages: environment.readerPages
            )
        }
    }

    private func nextLayeredPage(after index: Int) -> String? {
        guard !AppMode.isPrivatePreview, index == collections.count - 1 else { return nil }
        return environment.offline.layeredCursor
    }

    private var layoutToggle: some View {
        Button {
            presentation = presentation == .grid ? .list : .grid
        } label: {
            Image(systemName: presentation == .grid ? "list.bullet" : "square.grid.2x2")
                .font(.system(size: 18, weight: .medium))
                .dynamicTypeSize(.large)
                .frame(width: 44, height: 44)
                .readerControlSurface(in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(presentation == .grid ? "Show Library list" : "Show Library grid")))
        .accessibilityIdentifier("library.layoutToggle")
    }

    private func collectionGridItem(slug: String, name: String, position: Int) -> some View {
        Button {
            openCollection(slug: slug, name: name)
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                CollectionCover.catalog(slug: slug, position: position)
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? 200 : .infinity)
                    .readerEntrySource(.libraryCollection(slug), in: readerEntry.namespace)
                    .frame(maxWidth: .infinity)
                CollectionTitle(number: position, name: name)
                collectionCaption(slug)
            }
        }
        .buttonStyle(QuietPressStyle())
        .accessibilityLabel("\(position). \(name)")
        .accessibilityIdentifier("library.collection.\(slug)")
    }

    private func collectionListItem(slug: String, name: String, position: Int) -> some View {
        Button {
            openCollection(slug: slug, name: name)
        } label: {
            HStack(spacing: 14) {
                CollectionCover.catalog(slug: slug, position: position)
                    .frame(width: 56, height: 82)
                    .readerEntrySource(.libraryCollection(slug), in: readerEntry.namespace)
                VStack(alignment: .leading, spacing: 7) {
                    CollectionTitle(number: position, name: name, font: .body)
                    collectionCaption(slug)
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

    private func openCollection(slug: String, name: String) {
        readerEntry.open(
            .collection(slug: slug, name: name, progress: library.progress(for: slug), origin: .libraryCollection(slug))
        )
    }

    @ViewBuilder
    private func collectionCaption(_ slug: String) -> some View {
        #if FAWAZ_PREVIEW
        if let count = preview.collection(for: slug)?.editions.count {
            Text("\(count) editions").font(.caption2).foregroundStyle(Theme.textSecondary)
        }
        #else
        progressSlot(summary(for: slug))
        #endif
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
