import ClerkKit
import RealityKit
import SwiftUI

struct LibraryEditionChoice: Identifiable {
    let id = UUID()
    let workID: String
    let owner: UUID
    let session: LibrarySyncSession?

    func permits(
        _ slug: String?, in group: LibraryEditionGroup, currentOwner: UUID, currentSession: LibrarySyncSession?
    ) -> Bool {
        guard let slug else { return false }
        return owner == currentOwner && session == currentSession && workID == group.id
            && group.routeSlugs.contains(slug)
    }

    func save(
        _ slug: String?, in group: LibraryEditionGroup, currentOwner: UUID, currentSession: LibrarySyncSession?,
        defaults: UserDefaults = .standard
    ) -> Bool {
        guard let slug, permits(slug, in: group, currentOwner: currentOwner, currentSession: currentSession) else {
            return false
        }
        defaults.set(slug, forKey: LibraryEditionGroup.referencePreference(workID, subject: session?.subject))
        return true
    }
}

/// The Library is collection browsing, not a second progress dashboard.
/// Progress receives a deliberately empty visual slot until H2 supplies an
/// authoritative collection summary.
struct LibraryView: View {
    let readerEntry: ReaderEntryPresentation
    var shelfVisible: Bool = true

    @Environment(AppEnvironment.self) private var environment
    @Environment(UserLibraryModel.self) private var library
    @Environment(Clerk.self) private var clerk: Clerk?
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if FAWAZ_PREVIEW
    @Environment(FawazPreviewSession.self) private var preview
    #endif

    @State private var presentation: Presentation = .grid
    @State private var scopeTimedOut = false
    @State private var model = LibraryModel()
    @State private var shelfFocus = 3
    @State private var shelfRotor = ShelfRotor()
    @State private var shelfViewport = CGSize.zero
    @State private var wideGrid = false
    @State private var editionPicker: LibraryEditionChoice?
    @State private var editionDraftSlug: String?
    @State private var editionSourceRequest = 0
    @State private var loadingEditionSources = false
    @State private var coveragePicker: CoveragePicker?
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
    init(
        readerEntry: ReaderEntryPresentation, shelfVisible: Bool = true, previewLoading: Bool? = nil,
        progressExamples: Bool = false
    ) {
        self.readerEntry = readerEntry
        self.shelfVisible = shelfVisible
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

    private struct CoveragePicker: Identifiable {
        let id = UUID()
        let collection: String
        let name: String
        let edition: String
        let owner: UUID
        let downloads: Bool
    }

    static func mergedCollections(_ published: [(slug: String, name: String)]) -> [(slug: String, name: String)] {
        var seen = Set<String>()
        return (ReaderModels.collections + published).filter { seen.insert($0.slug).inserted }
    }

    private var collections: [LibraryEditionGroup] {
        #if FAWAZ_PREVIEW
        LibraryEditionGroup.visible(preview.collections, groupEditions: false)
        #else
        LibraryEditionGroup.visible(
            LibraryEditionGroup.readerRows(
                admitted: environment.offline.curatedCollections,
                authoritativeCatalog: environment.offline.usesAuthoritativeReaderCatalog))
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
                if groups.isEmpty && environment.offline.usesAuthoritativeReaderCatalog {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text("No collections available").foregroundStyle(Theme.textSecondary)
                        Button("Try again") { Task { await environment.offline.refreshContentCatalog() } }
                    }
                    .accessibilityIdentifier("library.catalogUnavailable")
                }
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
        .scenicHeader(.library)
        .appTabTitle("Library")
        .overlay(alignment: .topTrailing) {
            layoutToggle(allowsShelf: !AppMode.isPrivatePreview && !groups.isEmpty)
                .padding(.top, TabHeading.topInset)
                .padding(.trailing, Theme.Spacing.lg)
        }
        .sheet(item: $editionPicker) { picker in
            editionSheet(for: picker)
        }
        .floatingSheet(item: $coveragePicker, fraction: 0.84) { picker, close in
            if picker.downloads {
                CollectionDownloadsSheet(
                    slug: picker.collection, name: picker.name, edition: picker.edition,
                    close: close, isCurrent: { library.isActionCurrent(picker.owner) })
            } else {
                CollectionCoverageSheet(
                    name: picker.name, edition: picker.edition, close: close,
                    preferredLanguage: environment.preferences.preferences.translationLocale,
                    load: {
                        guard library.isActionCurrent(picker.owner) else { return nil }
                        let snapshot = await environment.offline.collectionTranslationCoverage(
                            picker.collection, includeExactCoverage: true)
                        return library.isActionCurrent(picker.owner) ? snapshot : nil
                    })
            }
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
        .onChange(of: library.actionScope) { _, _ in
            discardTopicRoute()
            editionPicker = nil
            coveragePicker = nil
        }
        .onChange(of: readerEntry.libraryTopics?.epoch) { _, _ in discardTopicRoute() }
        .onDisappear { readingRouteTask?.cancel() }
        .onChange(of: editionPicker?.id) { _, presented in
            if presented != nil { readingRouteTask?.cancel() }
        }
        .onChange(of: groups.map(\.id)) { _, visibleWorks in
            if let picker = editionPicker, !visibleWorks.contains(picker.workID) { editionPicker = nil }
        }
        .task(id: libraryScopeCurrent) {
            scopeTimedOut = false
            if !libraryScopeCurrent {
                try? await Task.sleep(for: .seconds(18))
                if !Task.isCancelled { scopeTimedOut = true }
            }
        }
        .task(id: library.actionScope) {
            guard !AppMode.isPrivatePreview else { return }
            #if DEBUG
            if isPreview { return }
            #endif
            await environment.offline.refreshContentCatalog()
            library.refresh()
            if currentLibrarySession() != nil { model.start(convex: environment.convex, scope: library.actionScope) }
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
            let source = ReaderEntrySource.libraryCollection(book.primary.slug)
            let open: () -> Void = {
                let cover = shelfRotor.openingCoverGeometry(source: source, focus: shelfFocus, viewport: shelfViewport)
                openGroup(book, openingCover: cover)
            }
            VStack(spacing: Theme.Spacing.md) {
                LibraryShelfStage(
                    books: books.map(\.binding), focus: $shelfFocus, visible: shelfVisible,
                    rotor: shelfRotor, open: open
                )
                .containerRelativeFrame(.vertical) { height, _ in min(490, max(235, height * 0.55)) }
                .onGeometryChange(for: CGSize.self) {
                    $0.size
                } action: {
                    shelfViewport = $0
                }
                .padding(.horizontal, -Theme.Spacing.lg)
                .readerEntrySource(source, in: readerEntry.namespace, measureCover: false)

                Button(action: open) {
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
                .modifier(editionActions(for: book))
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
        return .catalog(slug: group.primary.slug, position: position, boardOnly: true)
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
                CollectionTitle(name: name)
                collectionCaption(group)
            }
        }
        .buttonStyle(QuietPressStyle())
        .accessibilityLabel(name)
        .modifier(editionActions(for: group))
        .accessibilityIdentifier("library.collection.\(group.id)")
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
                    CollectionTitle(name: name, typeStyle: .body)
                    collectionCaption(group)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Theme.Spacing.sm)
            .background { DashboardGlass() }
            .contentShape(Theme.Shape.panel)
        }
        .buttonStyle(QuietPressStyle())
        .accessibilityLabel(name)
        .modifier(editionActions(for: group))
        .accessibilityIdentifier("library.collection.\(group.id)")
    }

    private func editionActions(for group: LibraryEditionGroup) -> EditionActions {
        let store = environment.offline
        let supportsCoverage =
            libraryScopeCurrent && group.routeSlugs.contains(where: store.isLayeredCollection)
            && store.isLayeredCollection(readingSelection(group).edition.slug)
        return EditionActions(
            available: libraryScopeCurrent
                && (group.editions.count > 1
                    || group.mayHaveUnloadedEditions(catalogIncomplete: store.layeredCatalogIncomplete)),
            showCoverage: supportsCoverage ? { openCoverage(group, downloads: false) } : nil,
            showDownloads: { openCoverage(group, downloads: true) },
            showEditions: { [scope = library.actionScope] in
                if library.isActionCurrent(scope) { openEditionPicker(group) }
            }
        )
    }

    private func openCoverage(_ group: LibraryEditionGroup, downloads: Bool) {
        guard libraryScopeCurrent else { return }
        let edition = readingSelection(group).edition
        guard downloads || environment.offline.isLayeredCollection(edition.slug) else { return }
        readingRouteTask?.cancel()
        coveragePicker = CoveragePicker(
            collection: edition.slug, name: group.title,
            edition: edition.source, owner: library.actionScope, downloads: downloads)
    }

    private struct EditionActions: ViewModifier {
        let available: Bool
        let showCoverage: (() -> Void)?
        let showDownloads: () -> Void
        let showEditions: () -> Void

        func body(content: Content) -> some View {
            content
                .contextMenu {
                    if available { Button("Choose an edition", systemImage: "books.vertical", action: showEditions) }
                    if let showCoverage {
                        Button("Translation coverage", systemImage: "chart.bar.xaxis", action: showCoverage)
                    }
                    Button("Manage downloads", systemImage: "arrow.down.circle", action: showDownloads)
                }
                .accessibilityActions {
                    if available { Button("Choose an edition", action: showEditions) }
                    if let showCoverage { Button("Translation coverage", action: showCoverage) }
                    Button("Manage downloads", action: showDownloads)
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
        let preferred = LibraryEditionGroup.savedReference(group.id, subject: owner, language: language)
        let routes = group.routeSlugs
        let recent = library.progress.lazy.filter {
            ReaderOpenTarget.hasExactLibraryProgress($0) && routes.contains($0.collectionSlug)
        }.max { $0.updatedAt < $1.updatedAt }
        let store = environment.offline
        let standardMatches = store.isLayeredCollection(group.id) || preferences.translationVisible
        let offlineBase = store.layeredCatalogOffline ? routes.first { store.readableInstall($0) != nil } : nil
        let guest =
            libraryScopeCurrent && isConfirmedGuest
            ? GuestReaderEntry.positions(in: environment).first { routes.contains($0.collection) } : nil
        let recentSlug: String? =
            if let guest, guest.updatedAt > (recent?.updatedAt.millisecondsSinceEpoch ?? 0) {
                guest.collection
            } else { recent?.collectionSlug }
        let edition = group.readingEdition(
            language: language, preferred: preferred, recent: recentSlug,
            supportsStandard: standardMatches, offlineBase: offlineBase
        ) { slug in
            let scoped = PublishedReadingProfile.restored(key: key, referenceEdition: slug)
            return store.hasLayeredTranslation(slug, locale: language, preferred: scoped.preferred[language])
        }
        let scoped = PublishedReadingProfile.restored(key: key, referenceEdition: edition.slug)
        return (edition, language, scoped.preferred[language])
    }

    private func openGroup(_ group: LibraryEditionGroup, openingCover: ReaderOpeningCoverGeometry? = nil) {
        readingRouteTask?.cancel()
        readingRouteTask = Task {
            let edition = await LibraryFreshOpen.resolve(
                group: { collections.first { $0.id == group.id } }, environment: environment, library: library)
            guard !Task.isCancelled, let edition, let live = collections.first(where: { $0.id == group.id }) else {
                return
            }
            openCollection(edition, from: live.primary.slug, openingCover: openingCover)
        }
    }

    private func openCollection(
        _ edition: LibraryEditionGroup.Edition, from coverSlug: String, openingCover: ReaderOpeningCoverGeometry? = nil
    ) {
        var target = ReaderOpenTarget.collection(
            slug: edition.slug, name: edition.name, progress: library.progress(for: edition.slug),
            origin: .libraryCollection(coverSlug),
            guestPosition: GuestReaderEntry.position(in: environment, collection: edition.slug))
        target.openingCoverGeometry = openingCover
        readerEntry.open(target)
    }

    private func openEditionPicker(_ group: LibraryEditionGroup) {
        guard libraryScopeCurrent, let live = collections.first(where: { $0.id == group.id }) else { return }
        readingRouteTask?.cancel()
        let session = currentLibrarySession()
        editionDraftSlug =
            UserDefaults.standard.string(
                forKey: LibraryEditionGroup.referencePreference(live.id, subject: session?.subject))
            ?? readingSelection(live).edition.slug
        editionSourceRequest = 0
        loadingEditionSources = false
        editionPicker = LibraryEditionChoice(workID: live.id, owner: library.actionScope, session: session)
    }

    private func editionChoiceCurrent(_ picker: LibraryEditionChoice) -> Bool {
        libraryScopeCurrent && library.isActionCurrent(picker.owner)
            && currentLibrarySession() == picker.session && editionPicker?.id == picker.id
    }

    private func saveEditionChoice(_ picker: LibraryEditionChoice) {
        guard editionChoiceCurrent(picker),
            let live = collections.first(where: { $0.id == picker.workID }),
            picker.save(
                editionDraftSlug, in: live, currentOwner: library.actionScope, currentSession: currentLibrarySession())
        else { return }
        editionPicker = nil
    }

    @ViewBuilder
    private func editionSheet(for picker: LibraryEditionChoice) -> some View {
        if let group = collections.first(where: { $0.id == picker.workID }) {
            let mayDiscover = group.mayHaveUnloadedEditions(
                catalogIncomplete: environment.offline.layeredCatalogIncomplete)
            let canSave =
                editionChoiceCurrent(picker)
                && picker.permits(
                    editionDraftSlug, in: group, currentOwner: library.actionScope,
                    currentSession: currentLibrarySession())
            NavigationStack {
                List {
                    ForEach(group.editions) { edition in
                        let selected = editionDraftSlug == edition.slug
                        Button {
                            guard editionChoiceCurrent(picker) else { return }
                            if !selected { AppHaptics.selection() }
                            editionDraftSlug = edition.slug
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                    Text(edition.source)
                                        .appFont(.body, weight: .semibold)
                                    if edition.name != edition.source {
                                        Text(edition.name)
                                            .appFont(.subheadline)
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    if edition.isUnvocalizedFawaz {
                                        Text("Without diacritics")
                                            .appFont(.caption)
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                }
                                .padding(.vertical, Theme.Spacing.xs)
                            } icon: {
                                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(selected ? palette.interactive : palette.textSecondary)
                                    .accessibilityHidden(true)
                            }
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(ReaderSheetRow())
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("library.edition.\(edition.slug)")
                    }
                    if loadingEditionSources {
                        ProgressView().frame(maxWidth: .infinity)
                            .accessibilityIdentifier("library.editions.loading")
                    } else if mayDiscover {
                        Button("Load more sources") { editionSourceRequest += 1 }
                            .accessibilityIdentifier("library.editions.more")
                    } else if !canSave {
                        Text("Unavailable").appFont(.caption).foregroundStyle(palette.textSecondary)
                    }
                }
                .scrollContentBackground(.hidden)
                .nativeSheetTopEdgeBlur()
                .accessibilityIdentifier("library.editions")
                .navigationTitle(group.title)
                .appBarTypography()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { editionPicker = nil }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 8) {
                    OnboardingPrimaryButton("Save", available: canSave) { saveEditionChoice(picker) }
                        .accessibilityIdentifier("library.editions.save")
                        .padding(.horizontal, Theme.Spacing.lg)
                        .padding(.bottom, 8)
                }
                .task(id: editionSourceRequest) {
                    guard mayDiscover, editionChoiceCurrent(picker) else { return }
                    loadingEditionSources = true
                    defer { if editionChoiceCurrent(picker) { loadingEditionSources = false } }
                    await environment.offline.discoverSettingsSources()
                }
            }
            .presentationBackground { ReaderSheetMaterial() }
        }
    }

    @ViewBuilder
    private func collectionCaption(_ group: LibraryEditionGroup) -> some View {
        #if FAWAZ_PREVIEW
        if let count = preview.collection(for: group.primary.slug)?.editions.count {
            Text("\(count) editions").appFont(.caption2).foregroundStyle(Theme.textSecondary)
        }
        #else
        let (edition, _, _) = readingSelection(group)
        progressSlot(summary(for: edition.slug))
        #endif
    }

    private func progressSlot(_ summary: LibraryModel.ProgressSummary?) -> some View {
        let label: String =
            switch summary?.state {
            case "unopened": AppLocalization.string("Not started", locale: locale)
            case "in_progress":
                if let read = summary?.readOrdinal, let total = summary?.totalHadiths, total > 0 {
                    String(
                        format: AppLocalization.string("Hadith %1$@ of %2$@", locale: locale), locale: locale,
                        Int(read).formatted(.number.locale(locale)), Int(total).formatted(.number.locale(locale)))
                } else {
                    AppLocalization.string("Continue reading", locale: locale)
                }
            case "completed": AppLocalization.string("Complete", locale: locale)
            case "stale": AppLocalization.string("Position unavailable", locale: locale)
            default: AppLocalization.string("Progress unavailable", locale: locale)
            }
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if summary == nil && positionsLoading {
                ContentSkeleton(kind: .compact, label: "Loading reading progress")
            } else {
                if let fraction = progressFraction(summary) {
                    GeometryReader { proxy in
                        Capsule().fill(Theme.surfaceElevated)
                        Capsule().fill(Theme.accent).frame(width: proxy.size.width * fraction)
                    }
                    .frame(height: 3)
                } else {
                    Color.clear.frame(height: 3).accessibilityHidden(true)
                }
                Text(label).appFont(.caption2).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private func progressFraction(_ summary: LibraryModel.ProgressSummary?) -> CGFloat? {
        if summary?.state == "unopened" { return 0 }
        if summary?.state == "completed" { return 1 }
        guard summary?.state == "in_progress", let read = summary?.readOrdinal,
            let total = summary?.totalHadiths, total > 0
        else { return nil }
        return min(1, max(0, read / total))
    }

    private var isConfirmedGuest: Bool {
        clerk?.isLoaded == true && clerk?.session == nil && clerk?.user == nil
    }

    private var libraryScopeCurrent: Bool {
        (isConfirmedGuest || currentLibrarySession() != nil) && library.isActionCurrent(library.actionScope)
    }

    private var positionsLoading: Bool {
        #if DEBUG
        if isPreview { return model.isLoading }
        #endif
        return libraryScopeCurrent ? library.positionsLoadState == .loading : !scopeTimedOut
    }

    private func summary(for slug: String) -> LibraryModel.ProgressSummary? {
        #if DEBUG
        if isPreview { return model.progressSummaries[slug] }
        #endif
        guard libraryScopeCurrent else { return nil }
        let summary =
            currentLibrarySession() != nil && model.progressScope == library.actionScope
            ? model.progressSummaries[slug] : nil
        let progress = library.progress(for: slug)
        let unavailable = library.unavailableTargets.first { $0.position.anchor.collectionSlug == slug }
        let guest =
            isConfirmedGuest
            ? environment.offline.guestLayeredPositions.first { $0.collection == slug } : nil
        let validGuest = guest.map { GuestReaderEntry.positions(in: environment).contains($0) } ?? false
        let position: LibraryPositionEvidence
        if let guest, guest.updatedAt > (progress?.updatedAt.millisecondsSinceEpoch ?? 0),
            guest.updatedAt > (unavailable?.position.updatedAt ?? 0)
        {
            position = validGuest ? .exact : .stale
        } else if let unavailable,
            unavailable.position.updatedAt >= (progress?.updatedAt.millisecondsSinceEpoch ?? 0)
        {
            position = .stale
        } else if let progress {
            position =
                progress.hadith?.collectionSlug == slug && progress.position?.anchor.collectionSlug == slug
                ? .exact : .stale
        } else {
            position = .absent
        }
        return LibraryModel.ProgressSummary.resolved(
            slug: slug, summary: summary, position: position,
            ready: library.positionsLoadState == .ready && library.positionsComplete)
    }

}

/// Library covers already carry the full book title. Keep ordinary captions
/// one line; use a trailing feather only when native text exceeds that line.
enum LibraryTitleFade {
    private static let firstStrong = try? NSRegularExpression(
        pattern: #"(?<left>\p{Bidi_Class=L})|(?<right>\p{Bidi_Class=R}|\p{Bidi_Class=AL})"#)

    static func direction(for title: String, fallback: LayoutDirection) -> LayoutDirection {
        guard let firstStrong,
            let match = firstStrong.firstMatch(in: title, range: NSRange(title.startIndex..., in: title))
        else { return fallback }
        return match.range(withName: "right").location == NSNotFound ? .leftToRight : .rightToLeft
    }

    static func opaqueFraction(width: CGFloat) -> CGFloat {
        guard width > 0 else { return 1 }
        return 1 - min(22 / width, 0.25)
    }
}

struct CollectionTitle: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    let name: String
    var typeStyle: AppTypography.Style = .subheadline

    private var text: some View {
        Text(verbatim: name)
            .appFont(typeStyle, weight: .semibold)
            .foregroundStyle(Theme.textPrimary)
    }

    private var direction: LayoutDirection {
        LibraryTitleFade.direction(for: name, fallback: layoutDirection)
    }

    var body: some View {
        Group {
            if dynamicTypeSize >= .xxxLarge {
                text.multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ViewThatFits(in: .horizontal) {
                    text.lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    // A normally laid out (hidden) line establishes intrinsic height.
                    // Only the second candidate needs feathering; no ellipsis is drawn.
                    text.lineLimit(1).hidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) {
                            text.lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        }
                        .clipped()
                        .mask {
                            GeometryReader { bounds in
                                LinearGradient(
                                    stops: [
                                        .init(color: .black, location: 0),
                                        .init(
                                            color: .black,
                                            location: LibraryTitleFade.opaqueFraction(width: bounds.size.width)),
                                        .init(color: .clear, location: 1),
                                    ], startPoint: UnitPoint(x: direction == .rightToLeft ? 1 : 0, y: 0.5),
                                    endPoint: UnitPoint(x: direction == .rightToLeft ? 0 : 1, y: 0.5))
                            }
                        }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, direction)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
    }
}

struct ShelfBook: Hashable {
    private static let artwork = [
        ("bukhari", "bukhari"), ("muslim", "muslim"), ("sunan-nasai", "sunan_nasai"),
        ("abu-dawood", "abu_dawood"), ("tirmidhi", "tirmidhi"), ("ibn-majah", "ibn_majah"),
        ("mishkat-al-masabih", "mishkat"),
    ]
    let position: Int
    let name: String
    let title: String
    var artworkKey: String? = nil

    @MainActor var cover: CollectionCover {
        artworkKey.map { .catalog(slug: $0) } ?? CollectionCover(position: position)
    }

    static func wrapped(_ turn: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return (turn % count + count) % count
    }

    static func match(_ group: LibraryEditionGroup) -> Self? {
        if let position = CatalogBookArtwork.legacyPosition(for: group.primary.slug),
            artwork.indices.contains(position - 1)
        {
            return Self(position: position, name: artwork[position - 1].1, title: group.title)
        }
        guard let entry = CatalogBookArtwork.entry(for: group.primary.slug), entry.isGenerated,
            CatalogBookArtwork.assetURL(for: entry, texture: true) != nil
        else { return nil }
        return Self(position: 0, name: entry.key, title: group.title, artworkKey: entry.key)
    }
}

private struct LibraryShelfStage: View {
    let books: [ShelfBook]
    @Binding var focus: Int
    let visible: Bool
    let rotor: ShelfRotor
    let open: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.layoutDirection) private var direction
    @GestureState private var dragging = false
    @State private var failed = false

    private var index: Int { ShelfBook.wrapped(focus, count: books.count) }
    private var sign: CGFloat { direction == .rightToLeft ? -1 : 1 }
    private var staticView: Bool { !visible || reduceMotion || voiceOver || failed }

    var body: some View {
        GeometryReader { viewport in
            let size = viewport.size
            let step = max(80, min(size.width * 0.36, size.height * 0.46))
            ZStack {
                if #available(iOS 18.0, *), !staticView {
                    LibraryShelfScene(
                        books: books, rotor: rotor, focus: $focus, direction: sign,
                        aspectRatio: size.width / max(1, size.height), failed: $failed
                    )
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
                    ShelfCoverPlaceholder(book: books[index])
                        .accessibilityHidden(true)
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
        .onChange(of: staticView) { _, active in if active { rotor.uninstall() } }
        .onDisappear { rotor.uninstall() }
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

private struct ShelfCoverPlaceholder: View {
    let book: ShelfBook

    var body: some View {
        GeometryReader { viewport in
            book.cover
                .frame(height: ShelfRotor.placeholderCoverSize(in: viewport.size).height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

@MainActor
final class ShelfRotor {
    static let distance: CGFloat = 3.7
    static let fieldHeight: CGFloat = 1.56
    static let elevation: CGFloat = 0.64
    private var volumes: [Entity] = []
    private var centers: [(turn: Int, x: CGFloat)] = []
    private var direction: CGFloat = 1
    private var viewportAspect: CGFloat = 1
    private var loadID: UUID?
    private weak var installedShelf: Entity?
    private var current: CGFloat = 0
    private(set) var dragStart: CGFloat?
    private var pendingDrag: CGFloat?
    private var animation: CADisplayLink?
    private var start = CGFloat.zero
    private var destination = CGFloat.zero
    private var began: CFTimeInterval = 0
    private var duration: CFTimeInterval = 0

    func beginLoad(_ id: UUID, direction: CGFloat, aspectRatio: CGFloat) {
        uninstall()
        loadID = id
        self.direction = direction
        viewportAspect = aspectRatio
    }

    func install(_ shelf: Entity, load id: UUID, focus: Int) -> Bool {
        guard loadID == id else { return false }
        stop()
        volumes = Array(shelf.children)
        installedShelf = shelf
        place(CGFloat(focus))
        return true
    }

    func isCurrent(load id: UUID) -> Bool { loadID == id }

    func uninstall(load id: UUID? = nil) {
        guard id == nil || loadID == id else { return }
        stop()
        loadID = nil
        installedShelf?.removeFromParent()
        installedShelf = nil
        volumes.removeAll()
        centers.removeAll()
    }

    func resize(aspectRatio: CGFloat) {
        guard viewportAspect != aspectRatio else { return }
        viewportAspect = aspectRatio
        place(current)
    }

    func setDirection(_ sign: CGFloat) {
        direction = sign
        place(current)
    }

    func turn(at x: CGFloat) -> Int? {
        centers.min { abs($0.x - x) < abs($1.x - x) }?.turn
    }

    static func placeholderCoverSize(in viewport: CGSize) -> CGSize {
        let height = max(0, min(viewport.height * 0.75, viewport.width / 0.66))
        return CGSize(width: height * 0.66, height: height)
    }

    func openingCoverGeometry(source: ReaderEntrySource, focus: Int, viewport: CGSize) -> ReaderOpeningCoverGeometry? {
        if !volumes.isEmpty {
            let book = volumes[ShelfBook.wrapped(focus, count: volumes.count)]
            if book.isEnabled {
                let bounds = book.visualBounds(relativeTo: book)
                var points: [SIMD3<Float>] = []
                for x in [bounds.min.x, bounds.max.x] {
                    for y in [bounds.min.y, bounds.max.y] {
                        for z in [bounds.min.z, bounds.max.z] {
                            points.append(book.convert(position: SIMD3(x, y, z), to: nil))
                        }
                    }
                }
                if let size = Self.projectedCoverSize(worldPoints: points, viewport: viewport) {
                    return ReaderOpeningCoverGeometry(source: source, size: size, boardOnly: true)
                }
            }
            return nil
        }
        return ReaderOpeningCoverGeometry(
            source: source, size: Self.placeholderCoverSize(in: viewport), boardOnly: false)
    }

    static func projectedCoverSize(worldPoints: [SIMD3<Float>], viewport: CGSize) -> CGSize? {
        guard !worldPoints.isEmpty, viewport.width > 0, viewport.height > 0 else { return nil }
        let camera = SIMD3<Float>(0, Float(elevation), Float(distance))
        let forward = simd_normalize(-camera)
        let right = simd_normalize(simd_cross(forward, SIMD3(0, 1, 0)))
        let up = simd_cross(right, forward)
        let focalLength = viewport.height * distance / fieldHeight
        var projected: [CGPoint] = []
        for point in worldPoints {
            let relative = point - camera
            let depth = simd_dot(relative, forward)
            guard depth.isFinite, depth > 0 else { return nil }
            let x = viewport.width / 2 + CGFloat(simd_dot(relative, right) / depth) * focalLength
            let y = viewport.height / 2 - CGFloat(simd_dot(relative, up) / depth) * focalLength
            guard x.isFinite, y.isFinite else { return nil }
            projected.append(CGPoint(x: x, y: y))
        }
        guard let minX = projected.map(\.x).min(), let maxX = projected.map(\.x).max(),
            let minY = projected.map(\.y).min(), let maxY = projected.map(\.y).max()
        else { return nil }
        let rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            .intersection(CGRect(origin: .zero, size: viewport))
        return rect.isNull || rect.isEmpty ? nil : rect.size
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

    static func isInViewport(screenX: CGFloat, aspectRatio: CGFloat) -> Bool {
        abs(screenX) <= Self.fieldHeight * max(0, aspectRatio) / 2 + 0.55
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
            let visible = Self.isInViewport(screenX: screenX, aspectRatio: viewportAspect)
            if book.isEnabled != visible { book.isEnabled = visible }
            guard visible else { continue }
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
    let aspectRatio: CGFloat
    @Binding var failed: Bool
    @State private var loadID = UUID()
    @Environment(\.readerPalette) private var palette
    @Environment(AppEnvironment.self) private var app

    private var scenery: ReaderPreset { app.preferences.preferences.appScenery(systemDark: palette.isDark) }

    var body: some View {
        RealityView { content in
            rotor.beginLoad(loadID, direction: direction, aspectRatio: aspectRatio)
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
                    models.append(try await ShelfBookModels.book(book))
                }
                let copies = max(1, Int(ceil(17 / Double(models.count))))
                for cycle in 0..<copies {
                    for model in models {
                        shelf.addChild(cycle == 0 ? model : model.clone(recursive: true))
                    }
                }
                try Task.checkCancellation()
                if rotor.install(shelf, load: loadID, focus: focus) {
                    content.add(shelf)
                }
            } catch {
                if !Task.isCancelled, rotor.isCurrent(load: loadID) { failed = true }
            }
        } update: { content in
            if let lights = content.entities.first(where: { $0.name == ShelfLights.name }) {
                ShelfLights.apply(to: lights, scenery: scenery, dark: palette.isDark)
            }
        } placeholder: {
            ShelfCoverPlaceholder(book: books[ShelfBook.wrapped(focus, count: books.count)])
        }
        .onChange(of: aspectRatio) { _, value in rotor.resize(aspectRatio: value) }
        .onDisappear { rotor.uninstall(load: loadID) }
    }
}

@MainActor
@available(iOS 18.0, *)
enum ShelfBookModels {
    private static let jacketCache = NSCache<NSURL, Entity>()
    private static let litJacketCache = NSCache<NSURL, Entity>()
    private static let authoredJackets = NSCache<NSString, Entity>()
    private static let completeBooks: NSCache<NSString, Entity> = {
        let cache = NSCache<NSString, Entity>()
        cache.countLimit = 8
        return cache
    }()

    private static func jacket(at url: URL, lit: Bool) async throws -> Entity {
        let cache = lit ? litJacketCache : jacketCache
        if let model = cache.object(forKey: url as NSURL) { return model.clone(recursive: true) }
        let model = try await Entity(contentsOf: url)
        if lit { ShelfMatteFinish.apply(to: model) } else { ShelfPrintedFinish.apply(to: model) }
        cache.setObject(model, forKey: url as NSURL)
        return model.clone(recursive: true)
    }

    private static func authoredJacket(_ entry: CatalogBookArtwork.Entry, lit: Bool) async throws -> Entity {
        let cacheKey = "\(entry.key):\(lit)" as NSString
        if let model = authoredJackets.object(forKey: cacheKey) { return model.clone(recursive: true) }
        guard
            let template = Bundle.main.url(
                forResource: "front_bukhari", withExtension: "usdz", subdirectory: "WadiBooks"),
            let url = CatalogBookArtwork.assetURL(for: entry, texture: true),
            let image = UIImage(contentsOfFile: url.path)?.cgImage
        else { throw CocoaError(.fileNoSuchFile) }
        let model = try await Entity(contentsOf: template)
        let texture = try await TextureResource(image: image, options: .init(semantic: .color))
        let cloth = entry.clothHex.map { UIColor(Color(hex: $0)) } ?? .darkGray
        guard paint(model, texture: texture, cloth: cloth, lit: lit) else { throw CocoaError(.fileReadCorruptFile) }
        authoredJackets.setObject(model, forKey: cacheKey)
        authoredJackets.countLimit = 12
        return model.clone(recursive: true)
    }

    /// The template has a single printed front material, dark cloth, and separate warm paper.
    /// Replace only the printed material and dark cloth; retain real page geometry/material.
    private static func paint(_ entity: Entity, texture: TextureResource, cloth: UIColor, lit: Bool) -> Bool {
        var replaced = false
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { original in
                guard var material = original as? PhysicallyBasedMaterial else { return original }
                if material.baseColor.texture != nil {
                    replaced = true
                    if !lit {
                        var print = UnlitMaterial()
                        print.color = .init(texture: .init(texture))
                        return print
                    }
                    material.baseColor = .init(texture: .init(texture))
                    ShelfMatteFinish.configure(&material)
                } else {
                    var red: CGFloat = 0
                    var green: CGFloat = 0
                    var blue: CGFloat = 0
                    var alpha: CGFloat = 0
                    if material.baseColor.tint.getRed(&red, green: &green, blue: &blue, alpha: &alpha),
                        max(red, max(green, blue)) < 0.35
                    {
                        material.baseColor = .init(tint: cloth)
                        ShelfMatteFinish.configure(&material)
                    }
                }
                return material
            }
            entity.components.set(model)
        }
        for child in entity.children {
            if paint(child, texture: texture, cloth: cloth, lit: lit) { replaced = true }
        }
        return replaced
    }

    static func book(_ binding: ShelfBook, lit: Bool = false) async throws -> Entity {
        let key = "\(binding.artworkKey ?? binding.name):\(lit):\(binding.title)" as NSString
        if let model = completeBooks.object(forKey: key) { return model.clone(recursive: true) }
        let book = Entity()
        let jacket: Entity
        if let key = binding.artworkKey, let entry = CatalogBookArtwork.entry(for: key) {
            jacket = try await authoredJacket(entry, lit: lit)
        } else {
            guard
                let url = Bundle.main.url(
                    forResource: "front_" + binding.name, withExtension: "usdz", subdirectory: "WadiBooks")
            else { throw CocoaError(.fileNoSuchFile) }
            jacket = try await Self.jacket(at: url, lit: lit)
        }
        jacket.scale *= 1.0 / 3.0
        book.addChild(jacket)
        guard let image = ShelfBinding.texture(for: binding) else { throw CocoaError(.fileReadCorruptFile) }
        let texture = try await TextureResource(image: image, options: .init(semantic: .color))
        let cloth: any RealityKit.Material
        if lit {
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(texture: .init(texture))
            ShelfMatteFinish.configure(&material)
            cloth = material
        } else {
            var material = UnlitMaterial()
            material.color = .init(texture: .init(texture))
            cloth = material
        }
        let strip = ModelEntity(
            mesh: .generatePlane(width: 0.170, height: 1, cornerRadius: 0.004),
            materials: [cloth])
        strip.orientation = simd_quatf(angle: -.pi / 2, axis: [0, 1, 0])
        strip.position.x = -0.342
        book.addChild(strip)
        completeBooks.setObject(book, forKey: key)
        return book.clone(recursive: true)
    }
}

@MainActor
@available(iOS 18.0, *)
enum ShelfLights {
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

/// The printed book jackets are matte dielectrics, not coated plastic.
/// Keep the USDZ's original sRGB texture and ink colors; suppress reflected
/// white glare before changing the artwork or using an unlit shader.
@MainActor
private enum ShelfMatteFinish {
    static func configure(_ material: inout PhysicallyBasedMaterial) {
        material.roughness = .init(floatLiteral: 0.92)
        material.specular = .init(floatLiteral: 0.08)
        material.metallic = .init(floatLiteral: 0)
        material.clearcoat = .init(floatLiteral: 0)
    }

    static func apply(to entity: Entity) {
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { original in
                guard var material = original as? PhysicallyBasedMaterial else { return original }
                configure(&material)
                return material
            }
            entity.components.set(model)
        }
        for child in entity.children { apply(to: child) }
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
        let authoredCloth = book.artworkKey.flatMap { CatalogBookArtwork.entry(for: $0)?.clothHex }
        let base = (authoredCloth ?? cloth[book.name]).map { UIColor(Color(hex: $0)) } ?? .darkGray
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
                            .nativeSheetTopEdgeBlur()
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
                    .nativeSheetTopEdgeBlur()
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

private struct CollectionCoverageSheet: View {
    let name: String
    let edition: String
    let close: FloatingSheetClose
    let preferredLanguage: String
    let load: () async -> CollectionCoverageSnapshot?
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @State private var snapshot: CollectionCoverageSnapshot?
    @State private var loading = true
    @State private var retry = 0

    private var publishedInk: Color { palette.interactive }
    private var aiInk: Color { Theme.brand }
    private var unknownInk: Color { palette.textSecondary.opacity(0.24) }

    var body: some View {
        VStack(spacing: 0) {
            FloatingSheetHeader(title: Text("Translation coverage"), close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    Text(name).appFont(.headline)
                    Text(edition).appFont(.footnote).foregroundStyle(palette.textSecondary)
                    if let snapshot {
                        if snapshot.installedOnly {
                            Text("Installed editions only").appFont(.caption).foregroundStyle(palette.textSecondary)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            legendPair(("Published", publishedInk), ("AI translation", aiInk))
                            legendPair(("Missing", palette.divider), ("Not measured", unknownInk))
                        }
                        Text("AI and missing coverage are not measured yet.").appFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                        ForEach(languages(snapshot), id: \.self) { code in
                            if let row = snapshot.row(locale: code) {
                                coverageRow(row, language: code)
                            }
                        }
                    } else if loading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Coverage unavailable").foregroundStyle(palette.textSecondary)
                        Button("Try again") { retry += 1 }
                    }
                }
                .padding(.horizontal, 22).padding(.bottom, Theme.Spacing.xl)
            }
            .sheetTopEdgeBlur()
        }
        .foregroundStyle(palette.textPrimary)
        .task(id: retry) {
            snapshot = nil
            loading = true
            let value = await load()
            guard !Task.isCancelled else { return }
            loading = false
            snapshot = value
            if let value {
                let remaining = max(0, (value.expiresAt - Date.now.timeIntervalSince1970 * 1000) / 1000)
                do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
                snapshot = nil
            }
        }
    }

    private func languages(_ snapshot: CollectionCoverageSnapshot) -> [String] {
        let codes = snapshot.availableLocales.union(LayeredPrivateTranslation.locales)
            .union(SupportedLanguages.websiteAll.map(\.code)).subtracting(["ar"])
        return codes.sorted { a, b in
            if a == preferredLanguage { return b != preferredLanguage }
            if b == preferredLanguage { return false }
            return languageName(a).localizedStandardCompare(languageName(b)) == .orderedAscending
        }
    }

    private func languageName(_ code: String) -> String {
        locale.localizedString(forIdentifier: code) ?? SupportedLanguages.language(for: code).name
    }

    private func legendPair(
        _ first: (LocalizedStringKey, Color), _ second: (LocalizedStringKey, Color)
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                legend(first.0, tint: first.1)
                legend(second.0, tint: second.1)
            }
            VStack(alignment: .leading, spacing: 8) {
                legend(first.0, tint: first.1)
                legend(second.0, tint: second.1)
            }
        }
    }

    private func legend(_ label: LocalizedStringKey, tint: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(label).appFont(.caption).foregroundStyle(palette.textSecondary)
        }
    }

    private func coverageRow(_ row: CollectionCoverageSplit, language: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(languageName(language)).appFont(.subheadline, weight: .semibold)
                Spacer()
                Text(verbatim: countLabel(row)).appFont(.caption, monospacedDigits: true)
                    .foregroundStyle(palette.textSecondary)
            }
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    Rectangle().fill(publishedInk).frame(
                        width: geometry.size.width * CGFloat(row.published) / CGFloat(row.total))
                    Rectangle().fill(aiInk).frame(
                        width: geometry.size.width * CGFloat(row.aiExclusive ?? 0) / CGFloat(row.total))
                    Rectangle().fill(palette.divider).frame(
                        width: geometry.size.width * CGFloat(row.missing ?? 0) / CGFloat(row.total))
                    Rectangle().fill(unknownInk).frame(
                        width: geometry.size.width * CGFloat(row.unmeasured) / CGFloat(row.total))
                }
                .clipShape(Capsule())
            }
            .frame(height: 9)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: languageName(language)))
        .accessibilityValue(Text(verbatim: spokenCoverage(row)))
    }

    private func spokenCoverage(_ row: CollectionCoverageSplit) -> String {
        let counts: [(label: String, count: String)] =
            if let ai = row.aiExclusive, let missing = row.missing {
                [
                    ("Published", countLabel(row)),
                    ("AI translation", ai.formatted(.number.locale(locale))),
                    ("Missing", missing.formatted(.number.locale(locale))),
                ]
            } else if row.published == 0 && !row.publishedExact {
                [("Not measured", row.total.formatted(.number.locale(locale)))]
            } else {
                [
                    ("Published", countLabel(row)),
                    ("Not measured", row.unmeasured.formatted(.number.locale(locale))),
                ]
            }
        return counts.map {
            AppLocalization.format("%@: %@", locale: locale, AppLocalization.string($0.label, locale: locale), $0.count)
        }.formatted(.list(type: .and).locale(locale))
    }

    private func countLabel(_ row: CollectionCoverageSplit) -> String {
        if row.published == 0 && !row.publishedExact { return "—" }
        let prefix = row.publishedExact ? "" : "≥"
        return
            "\(prefix)\(row.published.formatted(.number.locale(locale)))/\(row.total.formatted(.number.locale(locale)))"
    }
}

private struct CollectionDownloadsSheet: View {
    let slug: String
    let name: String
    let edition: String
    let close: FloatingSheetClose
    let isCurrent: () -> Bool
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @State private var snapshot: CollectionCoverageSnapshot?
    @State private var loading = true
    @State private var working = false
    @State private var notice: String?
    @State private var retry = 0
    @State private var pendingRemoval: Removal?
    @State private var confirming = false

    private enum Removal {
        case base(identity: String)
        case translation(LayeredInstallation.TranslationSlot)
    }
    private var store: OfflineStore { environment.offline }
    private var baseInstalled: Bool { store.readableInstall(slug) != nil }
    private var slots: [LayeredInstallation.TranslationSlot] { store.installedTranslationSlots(slug) }
    private var busy: Bool {
        if working { return true }
        switch store.layeredStatus(slug) {
        case .queued, .downloading, .verifying: return true
        default: return false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            FloatingSheetHeader(title: Text("Manage downloads"), close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    Text(name).appFont(.headline)
                    Text(edition).appFont(.caption).foregroundStyle(palette.textSecondary)
                    if store.isLayeredCollection(slug) {
                        downloadStatus
                        downloadRow(
                            title: "Arabic", detail: edition,
                            installed: baseInstalled, enabled: baseInstalled || snapshot?.installedOnly == false
                        ) {
                            if baseInstalled, let identity = store.readingInstallIdentity(slug) {
                                pendingRemoval = .base(identity: identity)
                                confirming = true
                            } else if let snapshot {
                                enqueue(snapshot: snapshot, pack: nil)
                            }
                        }
                        ForEach(slots) { slot in
                            downloadRow(
                                title: languageName(slot.layer.manifest.locale),
                                detail: slot.layer.manifest.edition.publisher, installed: true, enabled: true
                            ) {
                                pendingRemoval = .translation(slot)
                                confirming = true
                            }
                        }
                        if let snapshot, !snapshot.installedOnly {
                            ForEach(
                                distinctPacks(snapshot).filter { pack in
                                    pack.locale != "ar" && pack.manifestSHA256 != nil
                                        && !slots.contains { $0.id == pack.manifestSHA256 }
                                }.sorted { ($0.locale, $0.editionId) < ($1.locale, $1.editionId) }
                            ) { pack in
                                downloadRow(
                                    title: languageName(pack.locale), detail: pack.publisher,
                                    installed: false,
                                    enabled: snapshot.expiresAt > Date.now.timeIntervalSince1970 * 1000
                                ) {
                                    enqueue(snapshot: snapshot, pack: pack)
                                }
                            }
                        } else if loading {
                            ProgressView().frame(maxWidth: .infinity)
                        } else if snapshot == nil {
                            Text("Coverage unavailable").foregroundStyle(palette.textSecondary)
                            Button("Try again") { retry += 1 }
                        }
                    } else if let group = LibraryEditionGroup.visible([(slug: slug, name: name)], groupEditions: false)
                        .first
                    {
                        OfflineCollectionRow(
                            group: group, locale: environment.preferences.preferences.translationLocale,
                            sourcesIncomplete: false, onLoadSources: {}, onNotice: { notice = $0 },
                            clarifyWholeDownloadRemoval: true)
                    }
                    if let notice {
                        Text(OfflineCopy.message(notice, locale: locale)).appFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .padding(.horizontal, 22).padding(.bottom, Theme.Spacing.xl)
            }
            .sheetTopEdgeBlur()
        }
        .foregroundStyle(palette.textPrimary)
        .task(id: retry) {
            loading = true
            await store.updateLayeredInstallStatus(slug)
            let result = await store.collectionTranslationCoverage(slug)
            guard !Task.isCancelled, isCurrent() else { return }
            snapshot = result
            loading = false
        }
        .confirmationDialog("Delete download", isPresented: $confirming, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                let action = pendingRemoval
                pendingRemoval = nil
                guard isCurrent(), !busy, let action else { return }
                Task {
                    guard isCurrent(), !busy else { return }
                    switch action {
                    case .base(let identity):
                        guard store.readingInstallIdentity(slug) == identity else { return }
                        await store.removeLayered(slug)
                    case .translation(let slot):
                        guard slots.contains(where: { $0.id == slot.id }) else { return }
                        await store.manageTranslation(slug, slot: slot, rollback: false)
                    }
                }
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        } message: {
            if case .some(.base) = pendingRemoval {
                Text("Removing Arabic also removes all downloaded translations for this edition.")
            } else if case .some(.translation(let slot)) = pendingRemoval {
                Text(
                    verbatim: languageName(slot.layer.manifest.locale) + " · " + slot.layer.manifest.edition.publisher
                        + " · " + slot.layer.manifest.edition.revision)
            }
        }
    }
    private func distinctPacks(_ snapshot: CollectionCoverageSnapshot) -> [LayeredLocalePage.Coverage] {
        var seen = Set<String>()
        return snapshot.packs.filter { seen.insert($0.id).inserted }
    }
    private func languageName(_ code: String) -> String {
        locale.localizedString(forIdentifier: code) ?? SupportedLanguages.language(for: code).name
    }
    @ViewBuilder private var downloadStatus: some View {
        switch store.layeredStatus(slug) {
        case .queued, .downloading, .verifying:
            HStack {
                ProgressView()
                Spacer()
                Button("Pause") { store.pauseLayered(slug) }
            }
        case .paused:
            Button("Resume") { report(store.retryLayered(slug)) }
        case .failed:
            Button("Retry") { report(store.retryLayered(slug)) }
        default: EmptyView()
        }
    }
    private func enqueue(snapshot: CollectionCoverageSnapshot, pack: LayeredLocalePage.Coverage?) {
        guard isCurrent(), !busy, !snapshot.installedOnly, snapshot.expiresAt > Date.now.timeIntervalSince1970 * 1000
        else { return }
        working = true
        notice = nil
        Task {
            defer { working = false }
            guard isCurrent() else { return }
            let result = await store.enqueueLibraryDownload(slug, arabicDigest: snapshot.arabicDigest, pack: pack)
            if isCurrent() { report(result) }
        }
    }
    private func report(_ result: OfflineEnqueueResult) {
        if case .blocked(let reason) = result { notice = reason } else { notice = nil }
    }
    private func downloadRow(
        title: String, detail: String, installed: Bool, enabled: Bool, action: @escaping () -> Void
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalizedStringKey(title)).appFont(.subheadline, weight: .semibold)
                Text(LocalizedStringKey(detail)).appFont(.caption).foregroundStyle(palette.textSecondary)
                Text(installed ? "Downloaded" : "Not downloaded").appFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer()
            Button(role: installed ? .destructive : nil, action: action) {
                Label(installed ? "Remove" : "Download", systemImage: installed ? "trash" : "arrow.down.circle")
                    .labelStyle(.iconOnly).appFont(.title2).frame(width: 44, height: 44)
            }
            .disabled(busy || !enabled || !isCurrent())
            .accessibilityLabel(Text(installed ? "Remove" : "Download"))
            .accessibilityHint(Text(verbatim: title))
        }
    }
}
