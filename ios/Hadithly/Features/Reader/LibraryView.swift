import RealityKit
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
    @State private var shelfFocus = 3
    @State private var wideGrid = false
    @State private var editionPicker: EditionPicker?
    @State private var queuedEditionSlug: String?
    @State private var readingRouteTask: Task<Void, Never>?
    private struct TopicTicket: Equatable {
        let owner: UUID
        let route: UUID
    }

    private struct TopicPresentation: Identifiable {
        let scope: InstalledPublisherTopics.Scope
        let ticket: TopicTicket
        var id: String { scope.id + ticket.route.uuidString + ticket.owner.uuidString }
    }

    @State private var topicPresentation: TopicPresentation?
    @State private var queuedTopic: (ReaderOpenTarget, InstalledPublisherTopics.Scope, TopicTicket)?

#if DEBUG
    private var isPreview = false
    init(readerEntry: ReaderEntryPresentation, previewLoading: Bool? = nil, progressExamples: Bool = false) {
        self.readerEntry = readerEntry
        isPreview = previewLoading != nil
        if isPreview && AutomationContext.allows("-NativeFinishingFixture")
            && ProcessInfo.processInfo.environment["FINISH_SCREEN"] == "wadi-library-list"
        {
            _presentation = State(initialValue: .list)
        }
        if isPreview && AutomationContext.allows("-NativeFinishingFixture")
            && ProcessInfo.processInfo.environment["WADI_LIBRARY_SHELF"] == "1"
        {
            _presentation = State(initialValue: .shelf)
        }
        let preview = LibraryModel()
        if let previewLoading { preview.seedPreview(loading: previewLoading, progressExamples: progressExamples) }
        _model = State(initialValue: preview)
    }
#endif

    private enum Presentation: Hashable { case grid, list, shelf }

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: 16),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : (wideGrid ? 4 : 2))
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
                if let scope = eligibleTopics, let route = readerEntry.libraryTopics {
                    Button("HadeethEnc topics") {
                        let ticket = TopicTicket(owner: library.actionScope, route: route.epoch)
                        guard isCurrentTopic(scope, ticket: ticket) else { return }
                        readingRouteTask?.cancel()
                        topicPresentation = .init(scope: scope, ticket: ticket)
                    }
                    .accessibilityIdentifier("library.publisherTopics")
                }
                #if FAWAZ_PREVIEW
                if let catalog = preview.catalog {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text(
                            "\(catalog.collections.count) collections · \(catalog.editionCount) editions · \(catalog.languageCount) languages"
                        )
                        .foregroundStyle(Theme.textSecondary).accessibilityIdentifier("fawaz.catalog.counts")
                        NavigationLink("Fawaz editions and coverage") { FawazEditionsView() }
                    }
                    .appFont(.footnote)
                } else {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text("Private Fawaz catalog").appFont(.headline)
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
                    case .shelf:
                        rollingShelf(groups)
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
        .onGeometryChange(for: Bool.self) {
            $0.size.width >= 700
        } action: {
            wideGrid = $0
        }
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.step), value: presentation)
        .scenicHeader(library: true)
        .appTabTitle("Library")
        .overlay(alignment: .topTrailing) {
            layoutToggle(allowsShelf: !AppMode.isPrivatePreview && !groups.isEmpty)
                .padding(.top, TabHeading.topInset)
                .padding(.trailing, Theme.Spacing.lg)
        }
        .sheet(item: $editionPicker, onDismiss: openQueuedEdition) { picker in
            editionSheet(for: picker.id)
        }
        .sheet(
            item: $topicPresentation,
            onDismiss: {
                guard let (target, scope, ticket) = queuedTopic else { return }
                queuedTopic = nil
                if isCurrentTopic(scope, ticket: ticket) {
                    readerEntry.libraryTopics?.open(target, ticket.route)
                }
            }
        ) { presentation in
            let scope = presentation.scope
            let ticket = presentation.ticket
            InstalledTopicsSheet(
                store: environment.offline, scope: scope,
                stillCurrent: { isCurrentTopic(scope, ticket: ticket) }
            ) { location in
                guard isCurrentTopic(scope, ticket: ticket),
                    let name = groups.flatMap(\.editions)
                        .first(where: { $0.slug == scope.collection })?.name
                else { return }
                let target = ReaderOpenTarget(
                    slug: scope.collection, name: name, volumeId: location.volumeId,
                    entrySource: .libraryCollection(scope.collection),
                    installedTopicLanding: .init(scope: scope, location: location))
                queuedTopic = (target, scope, ticket)
                topicPresentation = nil
            }
        }
        .onChange(of: eligibleTopics) { _, next in
            if let presentation = topicPresentation, next != presentation.scope { discardTopicRoute() }
        }
        .onChange(of: library.actionScope) { _, _ in discardTopicRoute() }
        .onChange(of: readerEntry.libraryTopics?.epoch) { _, _ in discardTopicRoute() }
        .onDisappear { readingRouteTask?.cancel() }
        .onChange(of: editionPicker?.id) { _, presented in
            if presented != nil { readingRouteTask?.cancel() }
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

    private func isCurrentTopic(_ scope: InstalledPublisherTopics.Scope, ticket: TopicTicket) -> Bool {
        library.isActionCurrent(ticket.owner) && readerEntry.libraryTopics?.epoch == ticket.route
            && eligibleTopics == scope
    }

    private func discardTopicRoute() {
        queuedTopic = nil
        topicPresentation = nil
    }

    private var eligibleTopics: InstalledPublisherTopics.Scope? {
        guard !AppMode.isPrivatePreview,
            let group = collections.first(where: {
                $0.routeSlugs.contains("hadeethenc-pilot")
            })
        else { return nil }
        let (edition, language, preference) = readingSelection(group)
        guard preference == nil || preference?.digest != nil else { return nil }
        return environment.offline.publisherTopicScope(
            edition.slug, locale: language, preferredDigest: preference?.digest)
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

    @ViewBuilder
    private func rollingShelf(_ groups: [LibraryEditionGroup]) -> some View {
        let books = groups.compactMap { group in
            ShelfBook.match(group).map { (group: group, binding: $0) }
        }
        let additional = groups.enumerated().filter { ShelfBook.match($0.element) == nil }
        let index = ShelfBook.wrapped(shelfFocus, count: books.count)
        if books.indices.contains(index) {
            let book = books[index].group
            VStack(spacing: Theme.Spacing.md) {
                LibraryShelfStage(books: books.map(\.binding), focus: $shelfFocus) {
                    openGroup(book)
                }
                .containerRelativeFrame(.vertical) { height, _ in min(490, max(235, height * 0.55)) }
                .padding(.horizontal, -Theme.Spacing.lg)
                .readerEntrySource(.libraryCollection(book.primary.slug), in: readerEntry.namespace)

                Button {
                    openGroup(book)
                } label: {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text(book.title)
                            .appFont(.headline)
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        collectionCaption(book)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.Spacing.lg)
                    .background { DashboardGlass() }
                    .contentShape(Theme.Shape.panel)
                }
                .buttonStyle(QuietPressStyle())
                .modifier(
                    EditionActions(available: book.editions.count > 1) {
                        editionPicker = EditionPicker(id: book.id)
                    }
                )
                .modifier(CatalogPagination(group: book, cursor: nextLayeredPage(index, groups.count)))
                .accessibilityIdentifier("library.collection.\(book.primary.slug)")
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
        }
        if !additional.isEmpty {
            LazyVStack(spacing: Theme.Spacing.md) {
                ForEach(additional, id: \.element.id) { row, group in
                    collectionListItem(group, position: row + 1)
                        .modifier(
                            CatalogPagination(
                                group: group,
                                cursor:
                                    row == additional.last?.offset
                                    ? nextLayeredPage(groups.count - 1, groups.count) : nil))
                }
            }
        }
    }

    private func layoutToggle(allowsShelf: Bool) -> some View {
        let next: Presentation =
            switch presentation {
            case .grid: .list
            case .list: allowsShelf ? .shelf : .grid
            case .shelf: .grid
            }
        let icon =
            switch next {
            case .grid: "square.grid.2x2"
            case .list: "list.bullet"
            case .shelf: "books.vertical"
            }
        let label: LocalizedStringKey =
            switch next {
            case .grid: "Show Library grid"
            case .list: "Show Library list"
            case .shelf: "Show 3D shelf"
            }
        return Button {
            presentation = next
        } label: {
            Image(systemName: icon)
                .font(Theme.Typography.actionSymbol)
                .dynamicTypeSize(.large)
                .frame(width: 44, height: 44)
                .readerControlSurface(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier("library.layoutToggle")
    }

    private func cover(for group: LibraryEditionGroup, position: Int) -> CollectionCover {
        if AppMode.isPrivatePreview { return .catalog(slug: group.primary.slug, position: position) }
        guard let book = ShelfBook.match(group) else { return CollectionCover(position: position, showsArtwork: false) }
        return CollectionCover(position: book.position)
    }

    private func collectionGridItem(_ group: LibraryEditionGroup, position: Int) -> some View {
        let (slug, name) = (group.primary.slug, group.title)
        return Button {
            openGroup(group)
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                cover(for: group, position: position)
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
                cover(for: group, position: position)
                    .frame(width: 56, height: 82)
                    .readerEntrySource(.libraryCollection(slug), in: readerEntry.namespace)
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    CollectionTitle(number: position, name: name, typeStyle: .body)
                    collectionCaption(group)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Theme.Spacing.sm)
            .background { DashboardGlass() }
            .contentShape(Theme.Shape.panel)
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

    private func readingSelection(_ group: LibraryEditionGroup) -> (
        edition: LibraryEditionGroup.Edition, language: String,
        preference: PublishedLayerChoice?
    ) {
        let owner = currentLibrarySession()?.subject
        let key = PublishedReadingProfile.key(reference: group.id, subject: owner)
        let preferences = environment.preferences.preferences
        let language = preferences.translationVisible ? preferences.translationLocale : "ar"
        let preferred = UserDefaults.standard.string(
            forKey: LibraryEditionGroup.referencePreference(group.id, subject: owner))
        let routes = group.routeSlugs
        let recent = library.progress.lazy.filter {
            $0.hadith != nil && $0.position != nil && routes.contains($0.collectionSlug)
        }.max { $0.updatedAt < $1.updatedAt }
        let store = environment.offline
        let standardMatches = store.isLayeredCollection(group.id) || preferences.translationVisible
        let offlineBase = store.layeredCatalogOffline ? routes.first { store.readableInstall($0) != nil } : nil
        let edition = group.readingEdition(
            language: language, preferred: preferred, recent: recent?.collectionSlug,
            supportsStandard: standardMatches, offlineBase: offlineBase
        ) { slug in
            let scoped = PublishedReadingProfile.restored(key: key, referenceEdition: slug)
            return store.hasLayeredTranslation(slug, locale: language, preferred: scoped.preferred[language])
        }
        let scoped = PublishedReadingProfile.restored(key: key, referenceEdition: edition.slug)
        return (edition, language, scoped.preferred[language])
    }

    private func openGroup(_ group: LibraryEditionGroup) {
        readingRouteTask?.cancel()
        readingRouteTask = Task {
            let edition = await LibraryFreshOpen.resolve(
                group: { collections.first { $0.id == group.id } }, environment: environment, library: library)
            guard !Task.isCancelled, let edition, let live = collections.first(where: { $0.id == group.id }) else {
                return
            }
            openCollection(edition, from: live.primary.slug)
        }
    }

    private func openCollection(_ edition: LibraryEditionGroup.Edition, from coverSlug: String) {
        readerEntry.open(
            .collection(
                slug: edition.slug, name: edition.name, progress: library.progress(for: edition.slug),
                origin: .libraryCollection(coverSlug), guestPosition: GuestReaderEntry.position(in: environment)
            ))
    }

    private func openQueuedEdition() {
        guard let slug = queuedEditionSlug else { return }
        queuedEditionSlug = nil
        readingRouteTask?.cancel()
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
                                .appFont(.body, weight: .semibold)
                            Text(edition.name)
                                .appFont(.subheadline)
                                .foregroundStyle(.secondary)
                            if edition.isUnvocalizedFawaz {
                                Text("Without diacritics")
                                    .appFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, Theme.Spacing.xs)
                    }
                    .accessibilityIdentifier("library.edition.\(edition.slug)")
                }
                .accessibilityIdentifier("library.editions")
                .navigationTitle(group.primary.name)
                .appBarTypography()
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
            Text("\(count) editions").appFont(.caption2).foregroundStyle(Theme.textSecondary)
        }
        #else
        let (edition, language, preference) = readingSelection(group)
        progressSlot(summary(for: edition.slug))
        if environment.offline.isLayeredCollection(edition.slug) {
            PublishedCoverageCaption(
                slug: edition.slug,
                language: language,
                subject: currentLibrarySession()?.subject,
                preference: preference,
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
                Text(label).appFont(.caption2).foregroundStyle(Theme.textSecondary)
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
    var typeStyle: AppTypography.Style = .subheadline
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
            Text("\(number)")
                .appFont(.caption, monospacedDigits: true)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize()
            Text(name)
                .appFont(typeStyle, weight: .semibold)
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
        .appFont(.caption2)
        .foregroundStyle(Theme.textSecondary)
        .task(id: scope) {
            coverage = nil
            let result = await store.readingCoverage(slug, language: language, preferred: preference)
            guard !Task.isCancelled else { return }
            coverage = result
        }
    }
}

private struct ShelfBook: Hashable {
    private static let artwork = [
        ("bukhari", "bukhari"), ("muslim", "muslim"), ("sunan-nasai", "sunan_nasai"),
        ("abu-dawood", "abu_dawood"), ("tirmidhi", "tirmidhi"), ("ibn-majah", "ibn_majah"),
        ("mishkat-al-masabih", "mishkat"),
    ]
    let position: Int
    let name: String
    let title: String

    static func wrapped(_ turn: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return (turn % count + count) % count
    }

    static func match(_ group: LibraryEditionGroup) -> Self? {
        guard
            let index = artwork.firstIndex(where: { header in
                group.editions.contains { $0.slug == header.0 }
            })
        else { return nil }
        return Self(position: index + 1, name: artwork[index].1, title: group.title)
    }
}

private struct LibraryShelfStage: View {
    let books: [ShelfBook]
    @Binding var focus: Int
    let open: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.layoutDirection) private var direction
    @GestureState private var dragging = false
    @State private var failed = false
    @State private var rotor = ShelfRotor()

    private var index: Int { ShelfBook.wrapped(focus, count: books.count) }
    private var sign: CGFloat { direction == .rightToLeft ? -1 : 1 }
    private var staticView: Bool { reduceMotion || voiceOver || failed }

    var body: some View {
        GeometryReader { viewport in
            let size = viewport.size
            let step = max(80, min(size.width * 0.36, size.height * 0.46))
            ZStack {
                if #available(iOS 18.0, *), !staticView {
                    LibraryShelfScene(books: books, rotor: rotor, focus: $focus, direction: sign, failed: $failed)
                        .id(books)
                        .mask {
                            let side = reduceTransparency || contrast == .increased ? 1.0 : 0.70
                            LinearGradient(
                                stops: [
                                    .init(color: .black.opacity(side), location: 0),
                                    .init(color: .black, location: 0.06),
                                    .init(color: .black, location: 0.94),
                                    .init(color: .black.opacity(side), location: 1),
                                ], startPoint: .leading, endPoint: .trailing)
                        }
                        .allowsHitTesting(false)
                } else {
                    CollectionCover(position: books[index].position)
                        .padding(.vertical, Theme.Spacing.lg)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { point in
                let x = (point.x - size.width / 2) / max(1, size.height)
                guard !staticView, let turn = rotor.turn(at: x) else {
                    open()
                    return
                }
                if focus == turn { open() } else { focus = turn }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .updating($dragging) { _, pressed, _ in pressed = true }
                    .onChanged { value in
                        guard !staticView, abs(value.translation.width) > abs(value.translation.height) else { return }
                        rotor.move(by: -sign * value.translation.width / step)
                    }
                    .onEnded { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        let projection = (value.predictedEndTranslation.width - value.translation.width) / step
                        let extra = min(2.6, max(-2.6, projection * 0.70))
                        let base = rotor.dragStart ?? CGFloat(focus)
                        let destination = Int((base - sign * (value.translation.width / step + extra)).rounded())
                        focus = destination
                        if !staticView { rotor.settle(on: destination) }
                    }
            )
        }
        .onChange(of: dragging) { _, active in
            if !active && rotor.dragStart != nil { rotor.settle(on: focus) }
        }
        .onChange(of: focus) { _, new in
            if !staticView && rotor.dragStart == nil { rotor.settle(on: new) }
        }
        .onChange(of: sign) { _, new in rotor.setDirection(new) }
        .onChange(of: staticView) { _, active in if active { rotor.stop() } }
        .onDisappear { rotor.stop() }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("library.shelf")
        .accessibilityLabel(Text(books[index].title))
        .accessibilityValue(Text("\(index + 1) of \(books.count)"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .accessibilityAction(named: Text("Previous collection")) { focus -= 1 }
        .accessibilityAction(named: Text("Next collection")) { focus += 1 }
        .accessibilityAdjustableAction { change in
            switch change {
            case .increment: focus += 1
            case .decrement: focus -= 1
            @unknown default: break
            }
        }
    }
}

@MainActor
private final class ShelfRotor {
    static let distance: CGFloat = 3.7
    static let fieldHeight: CGFloat = 1.56
    static let elevation: CGFloat = 0.64
    private var volumes: [Entity] = []
    private var centers: [(turn: Int, x: CGFloat)] = []
    private var direction: CGFloat = 1
    private var current: CGFloat = 0
    private(set) var dragStart: CGFloat?
    private var pendingDrag: CGFloat?
    private var animation: CADisplayLink?
    private var start = CGFloat.zero
    private var destination = CGFloat.zero
    private var began: CFTimeInterval = 0
    private var duration: CFTimeInterval = 0

    func install(_ shelf: Entity, focus: Int, direction: CGFloat) {
        stop()
        volumes = Array(shelf.children)
        self.direction = direction
        place(CGFloat(focus))
    }

    func setDirection(_ sign: CGFloat) {
        direction = sign
        place(current)
    }

    func turn(at x: CGFloat) -> Int? {
        centers.min { abs($0.x - x) < abs($1.x - x) }?.turn
    }

    func move(by offset: CGFloat) {
        guard !volumes.isEmpty else { return }
        if dragStart == nil {
            stop()
            dragStart = current
            startDisplayLink()
        }
        pendingDrag = (dragStart ?? current) + offset
        animation?.isPaused = false
    }

    func settle(on turn: Int) {
        guard !volumes.isEmpty else { return }
        if dragStart == nil, destination == CGFloat(turn), animation != nil { return }
        start = pendingDrag ?? current
        stop()
        destination = CGFloat(turn)
        let travel = abs(destination - start)
        guard travel > 0.002 else {
            place(destination)
            return
        }
        began = CACurrentMediaTime()
        duration = min(0.74, 0.24 + travel * 0.18)
        startDisplayLink()
    }

    private func startDisplayLink() {
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        animation = link
    }

    func stop() {
        animation?.invalidate()
        animation = nil
        pendingDrag = nil
        dragStart = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard link === animation else { return }
        if dragStart != nil {
            if let pendingDrag {
                place(pendingDrag)
                self.pendingDrag = nil
            } else {
                link.isPaused = true
            }
            return
        }
        let t = min(1, max(0, (link.targetTimestamp - began) / duration))
        let value = 1 - pow(1 - t, 3)
        place(start + (destination - start) * value)
        if t >= 1 { stop() }
    }

    private func place(_ progress: CGFloat) {
        guard !volumes.isEmpty else { return }
        current = progress
        let lower = Int(floor(progress))
        let fraction = progress - floor(progress)
        let middle = volumes.count / 2
        var edge: CGFloat = 0
        var poses: [(turn: Int, center: CGFloat, yaw: CGFloat, depth: CGFloat, lift: CGFloat)] = []
        poses.reserveCapacity(volumes.count)
        for slot in volumes.indices {
            let turn = lower + slot - middle
            let distance = abs(CGFloat(turn) - progress)
            let openness = max(0, 1 - distance)
            let shoulder = max(0, 1 - distance / 1.65)
            let yaw = (90 - 47 * openness - 29 * shoulder) * .pi / 180
            let depth = 0.48 * openness + 0.075 * shoulder
            let projectedWidth = (0.676 * cos(yaw) + 0.171 * sin(yaw)) * Self.distance / (Self.distance - depth)
            let gap = 0.014 + 0.028 * openness
            poses.append((turn, edge + projectedWidth / 2 + gap / 2, yaw, depth, openness))
            edge += projectedWidth + gap
        }
        let anchor = poses[middle].center + fraction * (poses[middle + 1].center - poses[middle].center)
        centers.removeAll(keepingCapacity: true)
        for pose in poses {
            let book = volumes[ShelfBook.wrapped(pose.turn, count: volumes.count)]
            let screenX = (pose.center - anchor) * direction
            let bearing = atan(screenX / Self.distance)
            let yaw = simd_quatf(angle: Float(pose.yaw - bearing), axis: [0, 1, 0])
            let roll = simd_quatf(angle: Float(pose.lift * 0.027), axis: [0, 0, 1])
            let location = SIMD3<Float>(
                Float(screenX * (Self.distance - pose.depth) / Self.distance),
                Float(0.025 + 0.095 * pose.lift), Float(pose.depth)
            )
            book.transform = Transform(rotation: roll * yaw, translation: location)
            centers.append((pose.turn, screenX / Self.fieldHeight))
        }
    }
}

@available(iOS 18.0, *)
private struct LibraryShelfScene: View {
    let books: [ShelfBook]
    let rotor: ShelfRotor
    @Binding var focus: Int
    let direction: CGFloat
    @Binding var failed: Bool
    @Environment(\.readerPalette) private var palette
    @Environment(AppEnvironment.self) private var app

    private var scenery: ReaderPreset { app.preferences.preferences.appScenery(systemDark: palette.isDark) }

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            let camera = Entity()
            let angle = 2 * atan(ShelfRotor.fieldHeight / (2 * ShelfRotor.distance))
            let lens = PerspectiveCameraComponent(
                near: 0.02, far: 20, fieldOfViewInDegrees: Float(angle * 180 / .pi),
                fieldOfViewOrientation: .vertical)
            camera.components.set(lens)
            camera.look(at: .zero, from: [0, Float(ShelfRotor.elevation), Float(ShelfRotor.distance)], relativeTo: nil)
            content.add(camera)
            let lights = Entity()
            lights.name = ShelfLights.name
            lights.addChild(ShelfLights.emitter(from: ShelfLights.keyPosition, toward: [0.18, -0.12, 0.08]))
            lights.addChild(ShelfLights.emitter(from: [0.2, 1.35, 3.4], toward: .zero))
            ShelfLights.apply(to: lights, scenery: scenery, dark: palette.isDark)
            content.add(lights)
            do {
                let shelf = Entity()
                var models: [Entity] = []
                for book in books {
                    try Task.checkCancellation()
                    models.append(try await Self.book(book))
                }
                let copies = max(3, Int(ceil(17 / Double(models.count))))
                for cycle in 0..<copies {
                    for model in models {
                        shelf.addChild(cycle == 0 ? model : model.clone(recursive: true))
                    }
                }
                try Task.checkCancellation()
                rotor.install(shelf, focus: focus, direction: direction)
                content.add(shelf)
            } catch {
                if !Task.isCancelled { failed = true }
            }
        } update: { content in
            if let lights = content.entities.first(where: { $0.name == ShelfLights.name }) {
                ShelfLights.apply(to: lights, scenery: scenery, dark: palette.isDark)
            }
        } placeholder: {
            CollectionCover(position: books[ShelfBook.wrapped(focus, count: books.count)].position)
                .padding(.vertical, Theme.Spacing.lg)
        }
    }

    private static let jacketCache = NSCache<NSURL, Entity>()

    private static func jacket(at url: URL) async throws -> Entity {
        if let model = jacketCache.object(forKey: url as NSURL) { return model.clone(recursive: true) }
        let model = try await Entity(contentsOf: url)
        ShelfPrintedFinish.apply(to: model)
        jacketCache.setObject(model, forKey: url as NSURL)
        return model.clone(recursive: true)
    }

    private static func book(_ binding: ShelfBook) async throws -> Entity {
        guard
            let url = Bundle.main.url(
                forResource: "front_" + binding.name,
                withExtension: "usdz", subdirectory: "WadiBooks")
        else { throw CocoaError(.fileNoSuchFile) }
        let book = Entity()
        let jacket = try await Self.jacket(at: url)
        jacket.scale *= 1.0 / 3.0
        book.addChild(jacket)
        guard let image = ShelfBinding.texture(for: binding) else { throw CocoaError(.fileReadCorruptFile) }
        let texture = try await TextureResource(image: image, options: .init(semantic: .color))
        var cloth = UnlitMaterial()
        cloth.color = .init(texture: .init(texture))
        let strip = ModelEntity(
            mesh: .generatePlane(width: 0.170, height: 1, cornerRadius: 0.004),
            materials: [cloth])
        strip.orientation = simd_quatf(angle: -.pi / 2, axis: [0, 1, 0])
        strip.position.x = -0.342
        book.addChild(strip)
        return book
    }
}

@MainActor
@available(iOS 18.0, *)
private enum ShelfLights {
    static let name = "Library shelf lights"
    static let keyPosition: SIMD3<Float> = [-1.55, 2.2, 2.3]

    static func emitter(from position: SIMD3<Float>, toward target: SIMD3<Float>) -> Entity {
        let emitter = Entity()
        emitter.look(at: target, from: position, relativeTo: nil)
        return emitter
    }

    static func apply(to rig: Entity, scenery: ReaderPreset, dark: Bool) {
        let colors = Theme.ShelfLighting.colors(for: scenery)
        let keyIntensity: Float = dark ? 940 : 980
        let fillIntensity: Float = dark ? 245 : 320

        if let key = rig.children.first {
            let current = key.components[SpotLightComponent.self]
            if current?.color != colors.key || current?.intensity != keyIntensity {
                key.components.set(
                    SpotLightComponent(
                        color: colors.key, intensity: keyIntensity, innerAngleInDegrees: 10,
                        outerAngleInDegrees: 37, attenuationRadius: 8))
            }
        }
        if let fill = rig.children.dropFirst().first {
            let current = fill.components[DirectionalLightComponent.self]
            if current?.color != colors.fill || current?.intensity != fillIntensity {
                fill.components.set(DirectionalLightComponent(color: colors.fill, intensity: fillIntensity))
            }
        }
    }
}

@MainActor
private enum ShelfPrintedFinish {
    static func apply(to entity: Entity) {
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { original in
                guard let material = original as? PhysicallyBasedMaterial, let ink = material.baseColor.texture else {
                    return original
                }
                var print = UnlitMaterial()
                print.color = .init(tint: material.baseColor.tint, texture: ink)
                return print
            }
            entity.components.set(model)
        }
        for child in entity.children { apply(to: child) }
    }
}

@MainActor
private enum ShelfBinding {
    private static let cloth = [
        "bukhari": "29292A", "muslim": "B9B9B6", "sunan_nasai": "1B3059",
        "abu_dawood": "611821", "tirmidhi": "1B3A29", "ibn_majah": "492A39", "mishkat": "533425",
    ]

    static func texture(for book: ShelfBook) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 1
        let size = CGSize(width: 144, height: 848)
        let ink: UIColor = book.name == "muslim" ? .black : .white
        let base = cloth[book.name].map { UIColor(Color(hex: $0)) } ?? .darkGray
        return UIGraphicsImageRenderer(size: size, format: format).image { canvas in
            let context = canvas.cgContext
            base.setFill()
            canvas.fill(CGRect(origin: .zero, size: size))
            let edge = UIColor.black.withAlphaComponent(0.18)
            let shades = [edge.cgColor, UIColor.clear.cgColor, UIColor.clear.cgColor, edge.cgColor] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shades,
                locations: [0, 0.14, 0.86, 1])
            {
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: 0), options: [])
            }
            for thread in 0..<Int(size.width) {
                let sheen = CGFloat((thread * 17) % 11) * 0.003
                ink.withAlphaComponent(sheen).setFill()
                canvas.fill(CGRect(x: CGFloat(thread), y: 0, width: 1, height: size.height), blendMode: .normal)
            }
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.rotate(by: .pi / 2)
            let title = book.title as NSString
            let baseSize: CGFloat = 52
            let face = AppTypography.face(size: baseSize, weight: .semibold) as UIFont
            let measured = title.size(withAttributes: [.font: face])
            let fontSize = baseSize * min(1, 652 / max(1, measured.width))
            let font = AppTypography.face(size: fontSize, weight: .semibold) as UIFont
            let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
            let bounds = title.size(withAttributes: style)
            title.draw(at: CGPoint(x: -bounds.width / 2, y: -bounds.height / 2), withAttributes: style)
        }.cgImage
    }
}

// Local topic labels and exact source numbers only; Reader owns the passage itself.
private struct InstalledTopicsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let store: OfflineStore
    let scope: InstalledPublisherTopics.Scope
    let stillCurrent: () -> Bool
    let open: (LayeredPassageLocation) -> Void
    @State private var result: InstalledPublisherTopics?
    @State private var loading = true
    @State private var opening = false
    @State private var requestedPassage: String?

    var body: some View {
        NavigationStack {
            Group {
                if let result, !result.topics.isEmpty {
                    let titles = Dictionary(uniqueKeysWithValues: result.topics.map { ($0.id, $0.category.title) })
                    List(result.topics) { topic in
                        NavigationLink {
                            List(topic.passages) { passage in
                                Button {
                                    requestedPassage = passage.id
                                } label: {
                                    Text("Hadith \(passage.number)")
                                }
                                .disabled(opening)
                                .accessibilityIdentifier("library.publisherTopic.passage.\(passage.id)")
                            }
                            .navigationTitle(topic.category.title)
                            .appBarTypography()
                        } label: {
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                Text(verbatim: topic.category.title)
                                if let parent = topic.category.parentId.flatMap({ titles[$0] }) {
                                    Text(verbatim: parent).appFont(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("library.publisherTopic.\(topic.id)")
                    }
                } else if loading {
                    ProgressView()
                } else {
                    Text("No topics available")
                }
            }
            .navigationTitle("HadeethEnc topics")
            .appBarTypography()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("library.publisherTopic.close")
                }
            }
        }
        .task {
            guard stillCurrent() else {
                dismiss()
                return
            }
            let loaded = try? await store.installedPublisherTopics(scope)
            guard !Task.isCancelled else { return }
            guard stillCurrent(), loaded.map(allows) != false else {
                dismiss()
                return
            }
            result = loaded
            loading = false
            guard let result else { return }
            while allows(result) {
                let remaining = result.expiresAt - Date.now.timeIntervalSince1970 * 1000
                do {
                    try await Task.sleep(for: .milliseconds(min(max(remaining, 0), 5_000)))
                } catch { return }
            }
            if !Task.isCancelled { dismiss() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, !stillCurrent() || result.map(allows) == false { dismiss() }
        }
        .task(id: requestedPassage) {
            guard let requestedPassage, let result else { return }
            guard allows(result) else {
                dismiss()
                return
            }
            opening = true
            defer {
                opening = false
                self.requestedPassage = nil
            }
            if let location = try? await store.installedPublisherTopicLocation(scope, canonicalID: requestedPassage),
                !Task.isCancelled, allows(result)
            {
                open(location)
            } else if !Task.isCancelled {
                dismiss()
            }
        }
    }

    private func allows(_ result: InstalledPublisherTopics) -> Bool {
        result.scope == scope && stillCurrent()
            && result.expiresAt > Date.now.timeIntervalSince1970 * 1000
    }
}
