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
    @State private var editionPicker: EditionPicker?
    @State private var queuedEditionSlug: String?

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

    private struct EditionPicker: Identifiable {
        let id: String
    }

    static func mergedCollections(_ published: [(slug: String, name: String)]) -> [(slug: String, name: String)] {
        var seen = Set<String>()
        return (ReaderModels.collections + published).filter { seen.insert($0.slug).inserted }
    }

    private var collections: [LibraryEditionGroup] {
        #if FAWAZ_PREVIEW
        LibraryEditionGroup.visible(preview.collections, groupEditions: false)
        #else
        LibraryEditionGroup.visible(ReaderModels.collections + environment.offline.curatedCollections)
        #endif
    }

    var body: some View {
        let groups = collections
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
                            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                                collectionGridItem(group, position: index + 1)
                                    .modifier(
                                        CatalogPagination(group: group, cursor: nextLayeredPage(index, groups.count)))
                            }
                        }
                    case .list:
                        LazyVStack(spacing: 12) {
                            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                                collectionListItem(group, position: index + 1)
                                    .modifier(
                                        CatalogPagination(group: group, cursor: nextLayeredPage(index, groups.count)))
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
        .sheet(item: $editionPicker, onDismiss: openQueuedEdition) { picker in
            editionSheet(for: picker.id)
        }
        .onChange(of: groups.map(\.id)) { _, visibleWorks in
            if let picker = editionPicker, !visibleWorks.contains(picker.id) { editionPicker = nil }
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

    private func nextLayeredPage(_ index: Int, _ count: Int) -> String? {
        guard !AppMode.isPrivatePreview else { return nil }
        return LibraryEditionGroup.layeredCursor(environment.offline.layeredCursor, after: index, groupCount: count)
    }

    private struct CatalogPagination: ViewModifier {
        @Environment(AppEnvironment.self) private var environment
        let group: LibraryEditionGroup
        let cursor: String?

        func body(content: Content) -> some View {
            content
                .task(id: group.routeSlugs) {
                    guard !AppMode.isPrivatePreview else { return }
                    for slug in group.routeSlugs {
                        await environment.offline.loadMoreContentCollections(after: slug)
                    }
                }
                .task(id: cursor) {
                    if let cursor { await environment.offline.loadMoreLayeredCollections(after: cursor) }
                }
        }
    }

    private var layoutToggle: some View {
        Button {
            presentation = presentation == .grid ? .list : .grid
        } label: {
            Image(systemName: presentation == .grid ? "list.bullet" : "square.grid.2x2")
                .font(Theme.Typography.actionSymbol)
                .dynamicTypeSize(.large)
                .frame(width: 44, height: 44)
                .readerControlSurface(in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(presentation == .grid ? "Show Library list" : "Show Library grid")))
        .accessibilityIdentifier("library.layoutToggle")
    }

    private func collectionGridItem(_ group: LibraryEditionGroup, position: Int) -> some View {
        let (slug, name) = (group.primary.slug, group.title)
        return Button {
            openGroup(group)
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                CollectionCover.catalog(slug: slug, position: position)
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? 200 : .infinity)
                    .readerEntrySource(.libraryCollection(slug), in: readerEntry.namespace)
                    .frame(maxWidth: .infinity)
                CollectionTitle(number: position, name: name)
                collectionCaption(group)
            }
        }
        .buttonStyle(QuietPressStyle())
        .accessibilityLabel("\(position). \(name)")
        .modifier(
            EditionActions(available: group.editions.count > 1) {
                editionPicker = EditionPicker(id: group.id)
            }
        )
        .accessibilityIdentifier("library.collection.\(slug)")
    }

    private func collectionListItem(_ group: LibraryEditionGroup, position: Int) -> some View {
        let (slug, name) = (group.primary.slug, group.title)
        return Button {
            openGroup(group)
        } label: {
            HStack(spacing: Theme.Spacing.lg) {
                CollectionCover.catalog(slug: slug, position: position)
                    .frame(width: 56, height: 82)
                    .readerEntrySource(.libraryCollection(slug), in: readerEntry.namespace)
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    CollectionTitle(number: position, name: name, font: .body)
                    collectionCaption(group)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Theme.Spacing.sm)
            .background(Theme.surface)
            .clipShape(Theme.Shape.control)
        }
        .buttonStyle(QuietPressStyle())
        .accessibilityLabel("\(position). \(name)")
        .modifier(
            EditionActions(available: group.editions.count > 1) {
                editionPicker = EditionPicker(id: group.id)
            }
        )
        .accessibilityIdentifier("library.collection.\(slug)")
    }

    private struct EditionActions: ViewModifier {
        let available: Bool
        let showEditions: () -> Void

        func body(content: Content) -> some View {
            if available {
                content
                    .contextMenu { Button("Choose an edition", action: showEditions) }
                    .accessibilityActions { Button("Choose an edition", action: showEditions) }
            } else {
                content
            }
        }
    }

    private func openGroup(_ group: LibraryEditionGroup) {
        guard let current = collections.first(where: { $0.id == group.id }) else { return }
        openCollection(current.readingEdition(subject: currentLibrarySession()?.subject), from: current.primary.slug)
    }

    private func openCollection(_ edition: LibraryEditionGroup.Edition, from coverSlug: String) {
        readerEntry.open(
            .collection(
                slug: edition.slug, name: edition.name, progress: library.progress(for: edition.slug),
                origin: .libraryCollection(coverSlug)
            ))
    }

    private func openQueuedEdition() {
        guard let slug = queuedEditionSlug else { return }
        queuedEditionSlug = nil
        guard let selection = LibraryEditionGroup.selection(of: slug, in: collections) else { return }
        openCollection(selection.edition, from: selection.coverSlug)
    }

    @ViewBuilder
    private func editionSheet(for workID: String) -> some View {
        if let group = collections.first(where: { $0.id == workID }) {
            NavigationStack {
                List(group.editions) { edition in
                    Button {
                        queuedEditionSlug = edition.slug
                        editionPicker = nil
                    } label: {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(edition.source)
                                .font(.body.weight(.semibold))
                            Text(edition.name)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if edition.isUnvocalizedFawaz {
                                Text("Without diacritics")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, Theme.Spacing.xs)
                    }
                    .accessibilityIdentifier("library.edition.\(edition.slug)")
                }
                .accessibilityIdentifier("library.editions")
                .navigationTitle(group.primary.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { editionPicker = nil }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func collectionCaption(_ group: LibraryEditionGroup) -> some View {
        #if FAWAZ_PREVIEW
        if let count = preview.collection(for: group.primary.slug)?.editions.count {
            Text("\(count) editions").font(.caption2).foregroundStyle(Theme.textSecondary)
        }
        #else
        let owner = currentLibrarySession()?.subject
        let edition = group.readingEdition(subject: owner)
        let profileKey = PublishedReadingProfile.key(reference: group.id, subject: owner)
        let profile = UserDefaults.standard.data(forKey: profileKey).flatMap {
            try? JSONDecoder().decode(PublishedReadingProfile.self, from: $0)
        }
        progressSlot(summary(for: edition.slug))
        if environment.offline.isLayeredCollection(edition.slug) {
            PublishedCoverageCaption(
                slug: edition.slug,
                language: profile?.language ?? environment.preferences.preferences.translationLocale,
                subject: owner,
                preference: profile?.preferred[
                    profile?.language ?? environment.preferences.preferences.translationLocale],
                store: environment.offline)
        }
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
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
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
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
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


private struct PublishedCoverageCaption: View {
    let slug: String
    let language: String
    let subject: String?
    let preference: PublishedLayerChoice?
    let store: OfflineStore
    @State private var coverage: OfflineStore.ReaderCoverage?
    private var scope: [String] {
        [
            slug, language, subject ?? "", preference?.digest ?? preference?.editionId ?? "",
            preference?.revision ?? "",
            store.readingCatalogDigest(slug) ?? "", store.readingInstallIdentity(slug) ?? "",
        ]
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(verbatim: language.uppercased())
            if let coverage, let count = coverage.translated {
                Text("· \(count.formatted()) / \(coverage.total.formatted())")
                    .accessibilityLabel("\(count) of \(coverage.total) passages")
                Image(systemName: coverage.downloaded ? "arrow.down.circle.fill" : "icloud")
                    .accessibilityLabel(coverage.downloaded ? "Downloaded" : "Not downloaded")
            } else {
                Text("· Coverage not loaded")
            }
        }
        .font(.caption2)
        .foregroundStyle(Theme.textSecondary)
        .task(id: scope) {
            coverage = nil
            let result = await store.readingCoverage(slug, language: language, preferred: preference)
            guard !Task.isCancelled else { return }
            coverage = result
        }
    }
}
