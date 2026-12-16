import ClerkKit
import ConvexMobile
import SwiftUI
import UIKit

struct DailyTranslation: Codable, Equatable {
    let text: String
    let language: String
    let source: String
    let sourceLabel: String
    let isAI: Bool
}

struct DailyHadith: Codable, Identifiable, Equatable {
    let _id: String
    let provider: String
    let canonicalId: String
    let providerHadithId: String
    let collectionSlug: String
    let collectionName: String
    let volumeId: String?
    let arabicText: String
    let englishText: String?
    let translation: DailyTranslation?
    let referenceDisplay: String
    let authenticity: ReaderAuthenticity

    var id: String { _id }
    var ref: HadithRef {
        HadithRef(hadithId: _id, collectionSlug: collectionSlug, collectionName: collectionName,
                  volumeId: volumeId, hadithNumber: providerHadithId, arabicText: arabicText,
                  englishText: englishText, referenceDisplay: referenceDisplay)
    }
    var readerHadith: ReaderHadith {
        ReaderHadith(_id: _id, provider: provider, canonicalId: canonicalId, providerHadithId: providerHadithId,
                     collectionSlug: collectionSlug, volumeId: volumeId, chapterId: nil, arabicText: arabicText,
                     englishText: englishText, narrator: nil, referenceDisplay: referenceDisplay,
                     collectionName: collectionName, chapterName: nil, authenticity: authenticity)
    }
}

/// Home is a preview, not a second reader: long readings expand into a bounded
/// native scroller instead of pushing the Library out of reach.
enum TodayContentPolicy {
    static let collapsedCharacterLimit = 680
    static let expandedScrollHeight: CGFloat = 420
    static func needsCollapsedPreview(arabic: String, translation: String?) -> Bool {
        arabic.count + (translation?.count ?? 0) > collapsedCharacterLimit
    }
}

private struct CachedDailyHadith: Codable { let hadith: DailyHadith }
private enum DailyHadithCache {
    private static func key(locale: String, timezone: String) -> String {
        let formatter = DateFormatter(); formatter.timeZone = TimeZone(identifier: timezone)
        formatter.dateFormat = "yyyy-MM-dd"
        return "today.daily-hadith.cache.v1.\(formatter.string(from: .now)).\(timezone).\(locale)"
    }
    static func load(locale: String, timezone: String) -> DailyHadith? {
        guard let data = UserDefaults.standard.data(forKey: key(locale: locale, timezone: timezone)) else { return nil }
        return try? JSONDecoder().decode(CachedDailyHadith.self, from: data).hadith
    }
    static func save(_ hadith: DailyHadith, locale: String, timezone: String) {
        guard let data = try? JSONEncoder().encode(CachedDailyHadith(hadith: hadith)) else { return }
        UserDefaults.standard.set(data, forKey: key(locale: locale, timezone: timezone))
    }
}

struct TodayGreetingText: View {
    let name: String?
    @Environment(\.locale) private var locale
    var body: some View {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(AppLocalization.format("As-salamu alaykum, %@", locale: locale, name.trimmingCharacters(in: .whitespacesAndNewlines)))
        } else {
            Text("As-salamu alaykum")
        }
    }
}

private struct DailyPassageColumn: LayoutValueKey {
    static let defaultValue = false
}

private struct TodayColumns: Layout {
    let fold: ClosedRange<CGFloat>?
    let minimumReadingWidth: CGFloat

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let gap = Theme.Spacing.xxl
        let leadingEnd = (fold?.lowerBound ?? width / 2) - gap / 2
        let trailingStart = (fold?.upperBound ?? width / 2) + gap / 2
        let paired = min(leadingEnd, width - trailingStart) >= minimumReadingWidth
        var nextRow: CGFloat = 0
        return subviews.map { child in
            let isDaily = paired && child[DailyPassageColumn.self]
            let x = isDaily ? trailingStart : 0
            let available = !paired ? width : (isDaily ? width - x : leadingEnd)
            let height = child.sizeThatFits(.init(width: available, height: nil)).height
            let frame = CGRect(x: x, y: isDaily ? 0 : nextRow, width: available, height: height)
            if !isDaily { nextRow = frame.maxY + Theme.Spacing.xl }
            return frame
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let height = frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, rect) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            view.place(
                at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                anchor: .topLeading, proposal: ProposedViewSize(rect.size))
        }
    }
}

struct TodayView: View {
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var fold: ClosedRange<CGFloat>?
    @ScaledMetric(relativeTo: .body) private var minimumReadingWidth: CGFloat = 250

    private func dashboard(in viewport: GeometryProxy) -> some View {
        let regular = widthClass == .regular
        let spread = ReadingStage.showsSpread(
            size: viewport.size, regularWidth: regular,
            accessibility: typeSize.isAccessibilitySize,
            division: viewport.verticalReadingDivision)
        let portrait = regular && !spread
        let measure = ReadingStage.column - 2 * Theme.Spacing.xl
        let width = min(measure, max(0, viewport.size.width - 2 * Theme.Spacing.lg))
        let tileWidth = portrait ? max(142, (width - 2 * Theme.Spacing.md) / 3) : 142
        let layout =
            spread
            ? AnyLayout(TodayColumns(fold: fold, minimumReadingWidth: minimumReadingWidth))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: portrait ? Theme.Spacing.xxl : Theme.Spacing.xl))
        return ScrollView {
            VStack(alignment: .leading, spacing: portrait ? Theme.Spacing.xl : TabHeading.contentGap) {
                header
                layout {
                    if continueEntries.contains(where: { $0.hadith != nil }) {
                        continueReadingSection(cardWidth: portrait ? max(234, (width - Theme.Spacing.md) / 2) : 234)
                    }
                    dailySection.layoutValue(key: DailyPassageColumn.self, value: true)
                    libraryShelf(tileWidth: tileWidth)
                }
                .onGeometryChange(for: ClosedRange<CGFloat>?.self) { proxy in
                    proxy.verticalReadingDivision
                } action: {
                    fold = $0
                }
            }
            .frame(maxWidth: portrait ? measure : 1_160)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.bottom, Theme.Spacing.lg)
        }
        .contentMargins(.top, portrait ? Theme.Spacing.xl : TabHeading.topInset, for: .scrollContent)
        .scenicHeader()
    }

    let readerEntry: ReaderEntryPresentation
    let openSettings: () -> Void
    @Environment(\.locale) private var locale
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk: Clerk?
    #if FAWAZ_PREVIEW
    @Environment(FawazPreviewSession.self) private var preview
    #endif
    @Environment(UserLibraryModel.self) private var library
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var undoNotice: SavedUndoNotice?
    @State private var dailyHadith: DailyHadith?
    @State private var isLoadingDaily = true
    @State private var loadFailed = false
    @State private var isOffline = false
    @State private var noteTarget: DailyHadith?
    @State private var showingDailySource = false
    @State private var readingRouteTask: Task<Void, Never>?

#if DEBUG
    private var previewState: String?
    @State private var previewRequests = 0
    init(readerEntry: ReaderEntryPresentation, openSettings: @escaping () -> Void = {}, previewState: String? = nil) {
        self.readerEntry = readerEntry
        self.openSettings = openSettings
        self.previewState = previewState
    }
#endif

    private var preferences: ReaderPreferences { environment.preferences.preferences }
    private var readerPalette: ReaderPalette {
        ReaderPalette.resolvedApp(preferences, systemDark: systemColorScheme == .dark)
    }

    private var guestContinue: GuestLayeredReadingPosition? {
        let store = environment.offline
        guard store.permitsLocalLayeredDiscovery, clerk?.session == nil, currentLibrarySession() == nil,
            let receipt = store.readableGuestLayeredPosition, receipt.language == preferences.translationLocale,
            receipt.showsArabic == (preferences.arabicVisible || receipt.language == "ar"),
            (receipt.translation != nil) == (preferences.translationVisible && receipt.language != "ar")
        else { return nil }
        let key = PublishedReadingProfile.key(
            reference: LibraryEditionGroup.workID(for: receipt.collection), subject: nil)
        let profile = PublishedReadingProfile.restored(key: key, referenceEdition: receipt.collection)
        return profile.acceptsGuestPosition(receipt) ? receipt : nil
    }

    private var continueEntries: [ProgressEntry] {
        #if DEBUG
        if previewState == "wadi" {
            let sample = NativeFinishingFixtureView.wadiDaily
            return [ProgressEntry(collectionSlug: sample.collectionSlug, hadith: sample.ref, updatedAt: .now)]
        }
        #endif
        guard let local = guestContinue else { return library.progress }
        let date = Date(timeIntervalSince1970: local.updatedAt / 1000)
        if library.progress.contains(where: { $0.collectionSlug == local.collection && $0.updatedAt >= date }) {
            return library.progress
        }
        let ref = HadithRef(
            hadithId: local.canonicalID, collectionSlug: local.collection, collectionName: local.collectionName,
            volumeId: local.volumeID, hadithNumber: nil, arabicText: "", englishText: nil,
            referenceDisplay: local.reference)
        return library.progress.filter { $0.collectionSlug != local.collection }
            + [ProgressEntry(collectionSlug: local.collection, hadith: ref, updatedAt: date)]
    }

    var body: some View {
        GeometryReader { viewport in
            dashboard(in: viewport)
        }
        .safeAreaInset(edge: .bottom) {
            if let notice = undoNotice {
                SavedUndoBanner(notice: notice, onExpire: { if undoNotice?.id == notice.id { undoNotice = nil } })
            }
        }
        .environment(\.presentSavedUndo) { notice in
            withAnimation(reducedMotion ? nil : .easeOut(duration: InterfaceMotion.step)) { undoNotice = notice }
        }
        .appTabTitle("Today")
        .task(id: environment.offline.guestLayeredPosition?.collection) {
            let store = environment.offline
            guard store.permitsLocalLayeredDiscovery, clerk?.session == nil,
                let receipt = store.guestLayeredPosition
            else { return }
            await store.updateLayeredInstallStatus(receipt.collection)
        }
        .task(id: "\(preferences.translationLocale)|\(preferences.arabicVisible)|\(preferences.translationVisible)") {
            if AppMode.isPrivatePreview {
                isLoadingDaily = false
                return
            }
            library.refresh()
#if DEBUG
            if previewState == nil { writeContinueWidget() }
#else
            writeContinueWidget()
#endif
#if DEBUG
            if previewState != nil { await loadDailyHadith(); return }
#endif
            ReaderPrefetch.warmEntry(convex: environment.convex,
                                     target: ReaderPrefetchTargets.entryTarget(progress: library.continueReading), pages: environment.readerPages)
            await loadDailyHadith()
        }
        .onChange(of: library.progress) { _, _ in
            guard !AppMode.isPrivatePreview else { return }
#if DEBUG
            if previewState != nil { return }
#endif
            writeContinueWidget()
        }
        .onChange(of: environment.widgetProgress.progressSummaries) { _, _ in
            guard !AppMode.isPrivatePreview else { return }
#if DEBUG
            if previewState != nil { return }
#endif
            writeContinueWidget()
        }
        .onDisappear { readingRouteTask?.cancel() }
        .refreshable { await loadDailyHadith() }
        .sheet(item: $noteTarget) { hadith in
            TodayNoteEditor(
                initialContent: library.notes.first(where: { $0.hadith?.hadithId == hadith._id })?.noteContent,
                onSave: { content in library.saveNote(hadith.ref, content: content); noteTarget = nil }
            )
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showingDailySource) {
            if let dailyHadith {
                HadithSourceSheet(hadith: dailyHadith.readerHadith)
                    .environment(\.readerPalette, readerPalette)
                    .environment(\.readerTheme, preferences.appTheme)
                    .presentationDetents([.medium])
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.md) {
                TabHeading("Today")
                profileButton
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.sm) {
                    greeting
                    Text(verbatim: "·")
                    date
                }.fixedSize()
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    greeting
                    date
                }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.textPrimary.opacity(0.92))
        }
        .shadow(color: Theme.background.opacity(0.40), radius: 4, y: 1)
    }

    @ViewBuilder private var profileButton: some View {
        let button = Button {
            readingRouteTask?.cancel()
            openSettings()
        } label: {
            Group {
                if let imageURL = clerk?.user?.imageUrl, let url = URL(string: imageURL) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            profilePlaceholder
                        }
                    }
                } else {
                    profilePlaceholder
                }
            }
            .frame(width: 36, height: 36)
            .clipShape(Circle())
            .padding(Theme.Spacing.xs)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Settings"))
        .accessibilityIdentifier("today.settings")

        if #available(iOS 26.0, *) {
            button.glassEffect(.regular.interactive(), in: Circle())
        } else {
            button.background(.regularMaterial, in: Circle())
        }
    }

    private var profilePlaceholder: some View {
        Image(systemName: "person.fill")
            .font(.title3)
            .foregroundStyle(readerPalette.textPrimary)
    }

    private var date: some View {
        Text(Date.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)))
    }

    private var greeting: some View {
        TodayGreetingText(name: clerk?.user?.firstName)
    }

    private func continueReadingSection(cardWidth: CGFloat) -> some View {
        let renderedGuest = guestContinue
        return ContinueReadingRail(
            entries: continueEntries, showsTitle: true, readerEntry: readerEntry.namespace, cardWidth: cardWidth
        ) { entry, hadith in
            readingRouteTask?.cancel()
            if let local = renderedGuest, local.collection == entry.collectionSlug, local.canonicalID == hadith.id,
                entry.position == nil
            {
                readerEntry.open(.resumeGuest(local))
            } else {
                readerEntry.open(.resume(entry, hadith: hadith, entrySource: .continueReading(entry.collectionSlug)))
            }
        }
    }

    private var dailySection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            sectionTitle("Daily hadith")
            if let hadith = dailyHadith {
                DailyHadithCard(
                    hadith: hadith, preferences: preferences, palette: readerPalette, offline: isOffline,
                    isBookmarked: library.isBookmarked(hadithId: hadith._id),
                    isFavorited: library.isFavorite(hadithId: hadith._id),
                    hasNote: library.notes.contains(where: { $0.hadith?.hadithId == hadith._id }),
                    onOpen: { openDaily(hadith) },
                    onBookmark: { library.toggleBookmark(hadith.ref) },
                    onFavorite: { library.toggleFavorite(hadith.ref) },
                    onNote: {
                        readingRouteTask?.cancel()
                        noteTarget = hadith
                    },
                    onCopy: { copy(hadith) },
                    onSuggest: { openDaily(hadith, entrySource: nil) },
                    onSource: {
                        readingRouteTask?.cancel()
                        showingDailySource = true
                    }
                )
                .readerEntrySource(.daily, in: readerEntry.namespace)
                .accessibilityIdentifier("today.dailyCard")
                .transition(.opacity)
            } else if isLoadingDaily {
                homeShell { ContentSkeleton(kind: .daily, label: "Bringing today's hadith…").accessibilityIdentifier("today.dailyLoading") }
            } else if loadFailed {
                homeShell {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text("Today's hadith could not load").font(.subheadline.weight(.medium))
                        Text("Pull down to try again.").font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
            } else {
                homeShell { QuietEmptyState(title: "Your daily reading", message: "Today’s hadith is not available yet. Choose a collection below to keep reading.", symbol: "book") }
            }
        }
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.reveal), value: dailyHadith?.id)
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.reveal), value: isLoadingDaily)
    }

    private var shelfCollections: [(slug: String, name: String)] {
        #if FAWAZ_PREVIEW
        preview.collections
        #else
        ReaderModels.collections
        #endif
    }

    private func openShelfCollection(_ collection: (slug: String, name: String)) {
        readingRouteTask?.cancel()
        readingRouteTask = Task {
            @MainActor func group() -> LibraryEditionGroup? {
                #if FAWAZ_PREVIEW
                let groups = LibraryEditionGroup.visible(shelfCollections, groupEditions: false)
                #else
                let groups = LibraryEditionGroup.visible(shelfCollections + environment.offline.curatedCollections)
                #endif
                return groups.first { $0.routeSlugs.contains(collection.slug) }
            }
            let edition = await LibraryFreshOpen.resolve(group: group, environment: environment, library: library)
            guard !Task.isCancelled, let edition else { return }
            readerEntry.open(
                .collection(
                    slug: edition.slug, name: edition.name, progress: library.progress(for: edition.slug),
                    origin: .todayCollection(collection.slug)))
        }
    }

    private func libraryShelf(tileWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            sectionTitle("Library")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.md) {
                    ForEach(Array(shelfCollections.enumerated()), id: \.element.slug) { index, collection in
                        Button {
                            openShelfCollection(collection)
                        } label: {
                            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                                Group {
                                    if let position = ReaderModels.collections.firstIndex(where: {
                                        $0.slug == collection.slug
                                    }) {
                                        WadiShelfBook(position: position + 1)
                                    } else {
                                        CollectionCover.catalog(slug: collection.slug, position: index + 1)
                                    }
                                }
                                .frame(width: tileWidth * 126 / 142, height: tileWidth * 164 / 142)
                                    .readerEntrySource(.todayCollection(collection.slug), in: readerEntry.namespace)
                                CollectionTitle(number: index + 1, name: collection.name)
                                if !AppMode.isPrivatePreview { homeProgress(for: collection.slug) }
                            }
                            .frame(width: tileWidth, alignment: .leading)
                        }
                        .buttonStyle(QuietPressStyle()).accessibilityIdentifier("today.library.\(collection.slug)")
                    }
                }
                .padding(.horizontal, Theme.Spacing.lg)
            }
            .padding(.horizontal, -16)
        }
    }

    private func collectionPosition(_ slug: String) -> Int {
        (ReaderModels.collections.firstIndex(where: { $0.slug == slug }) ?? 0) + 1
    }

    private func homeProgress(for slug: String) -> some View {
        let summary = environment.widgetProgress.progressSummaries[slug]
        let localOrdinal = Double(library.progress(for: slug)?.hadith?.hadithNumber ?? "")
        let read = summary?.readOrdinal ?? localOrdinal
        let total = summary?.totalHadiths
        let fraction = (read != nil && total != nil && total! > 0) ? min(1, max(0, read! / total!)) : nil
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if summary == nil && environment.widgetProgress.isLoading {
                ContentSkeleton(kind: .compact, label: "Loading reading progress")
            } else {
            GeometryReader { proxy in
                Capsule().fill(Theme.surfaceElevated)
                if let fraction { Capsule().fill(Theme.accent).frame(width: proxy.size.width * fraction) }
            }.frame(height: 3)
            Group {
                if fraction != nil, let read, let total {
                    Text(String(format: AppLocalization.string("Hadith %1$@ of %2$@", locale: locale), locale: locale,
                                Int(read).formatted(.number.locale(locale)), Int(total).formatted(.number.locale(locale))))
                } else { Text("Not started") }
            }.font(.caption2).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
        }
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.headline.weight(.semibold))
            .foregroundStyle(Theme.textPrimary)
            .shadow(color: Theme.background.opacity(0.65), radius: 4, y: 1)
    }
    private func homeShell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content().frame(maxWidth: .infinity, alignment: .leading).padding(Theme.Spacing.lg)
            .background { DashboardGlass() }
    }
    private func openDaily(_ hadith: DailyHadith, entrySource: ReaderEntrySource? = .daily) {
        readingRouteTask?.cancel()
        readerEntry.open(
            ReaderOpenTarget(
                slug: hadith.collectionSlug, name: hadith.collectionName, volumeId: hadith.volumeId,
                hadithNumber: hadith.providerHadithId, source: .today, entrySource: entrySource))
    }

    private func copy(_ hadith: DailyHadith) {
        var parts: [String] = []
        if preferences.arabicVisible { parts.append(hadith.arabicText) }
        if preferences.translationVisible, let text = hadith.translation?.text, !text.isEmpty { parts.append(text) }
        let source = CopyAttribution.line(collection: hadith.collectionName, id: hadith.providerHadithId, source: hadith.authenticity.sourceName, isAI: preferences.translationVisible && hadith.translation?.isAI == true, locale: locale)
        UIPasteboard.general.string = parts.isEmpty ? source : parts.joined(separator: "\n\n") + "\n\n\(source)"
    }
    private func loadDailyHadith() async {
        guard !AppMode.isPrivatePreview else { return }
#if DEBUG
        if let previewState {
            previewRequests += 1
            if previewState == "loading" && previewRequests == 1 { isLoadingDaily = true; return }
            isLoadingDaily = false
            loadFailed = previewState == "failure" && previewRequests == 1
            dailyHadith =
                !loadFailed && previewState != "empty"
                ? (previewState == "wadi" ? NativeFinishingFixtureView.wadiDaily : NativePolishFixtureView.dailyExample)
                : nil
            return
        }
#endif
        isLoadingDaily = dailyHadith == nil
        defer { isLoadingDaily = false }
        do {
            let result: DailyHadith? = try await environment.convex.action(
                "actions/daily:getDailyHadith",
                with: ["timezone": TimeZone.current.identifier, "translationLocale": preferences.translationLocale]
            )
            dailyHadith = result
            if let result {
                DailyHadithCache.save(result, locale: preferences.translationLocale, timezone: TimeZone.current.identifier)
            }
            await writeDailyWidget(timezone: TimeZone.current.identifier, isOffline: false)
            loadFailed = false; isOffline = false
        } catch {
            if let cached = DailyHadithCache.load(locale: preferences.translationLocale, timezone: TimeZone.current.identifier) {
                dailyHadith = cached
                _ = WidgetSnapshotStore.markDailyOffline(locale: preferences.translationLocale, timezone: TimeZone.current.identifier)
                isOffline = true; loadFailed = false
            }
            else { loadFailed = true }
        }
    }

    private func writeDailyWidget(timezone: String, isOffline: Bool) async {
        do {
            let payload: DailyWidgetPayload? = try await environment.convex.action(
                "actions/daily:getDailyWidgetPayload",
                with: ["timezone": timezone, "translationLocale": preferences.translationLocale, "arabicVisible": preferences.arabicVisible, "translationVisible": preferences.translationVisible]
            )
            WidgetSnapshotStore.saveDaily(payload?.snapshot(isOffline: isOffline))
        } catch {
            // The Today view has already loaded successfully. Preserve an
            // exact-locale safe cache instead of deriving a widget body from
            // its broader reader model.
            _ = WidgetSnapshotStore.markDailyOffline(locale: preferences.translationLocale, timezone: timezone)
        }
    }

    private func writeContinueWidget() {
        guard let entry = library.continueReading, let hadith = entry.hadith else {
            WidgetSnapshotStore.saveContinue(nil)
            return
        }
        let summary = environment.widgetProgress.progressSummaries[entry.collectionSlug]
        let ordinal = Double(hadith.hadithNumber ?? "")
        let total = summary?.totalHadiths
        let fraction = ordinal.flatMap { read in total.map { max(0, min(1, read / $0)) } }
        WidgetSnapshotStore.saveContinue(WidgetContinueSnapshot(
            reference: hadith.referenceDisplay,
            progressFraction: fraction,
            progressOrdinal: ordinal.map(Int.init),
            progressTotal: total.map(Int.init),
            locale: preferences.uiLocale,
            updatedAt: entry.updatedAt
        ))
    }
}

private struct DailyHadithCard: View {
    let hadith: DailyHadith; let preferences: ReaderPreferences; let palette: ReaderPalette
    let offline: Bool; let isBookmarked: Bool; let isFavorited: Bool; let hasNote: Bool
    let onOpen: () -> Void; let onBookmark: () -> Void; let onFavorite: () -> Void; let onNote: () -> Void; let onCopy: () -> Void; let onSuggest: () -> Void; let onSource: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var expanded = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(UserLibraryModel.self) private var library
    @Environment(\.presentSavedUndo) private var presentSavedUndo
    @State private var pendingRemoval: String?
    @State private var undoNotice: SavedUndoNotice?
    private func showUndo(_ notice: SavedUndoNotice) {
        if let presentSavedUndo { presentSavedUndo(notice) } else { undoNotice = notice }
    }
    private var shouldCollapse: Bool { TodayContentPolicy.needsCollapsedPreview(arabic: hadith.arabicText, translation: hadith.translation?.text) }

    var body: some View {
        Group { if expanded && shouldCollapse { ScrollView { readingUnit }.frame(maxHeight: TodayContentPolicy.expandedScrollHeight) } else { readingUnit } }
            .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.step), value: expanded)
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.top, Theme.Spacing.xs)
        .padding(.bottom, Theme.Spacing.lg)
        .background { DashboardGlass() }
        .contentShape(Theme.Shape.panel).onTapGesture { onOpen() }.contextMenu { menuContents }
            .overlay(alignment: .bottom) { if presentSavedUndo == nil, let undoNotice { SavedUndoBanner(notice: undoNotice, onExpire: { self.undoNotice = nil }) } }
            .confirmationDialog("Remove saved item?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
                Button("Remove", role: .destructive) { performPendingRemoval(false) }
                Button("Remove and don't ask again", role: .destructive) { performPendingRemoval(true) }
                Button("Cancel", role: .cancel) {}
            }
            .accessibilityElement(children: .contain).accessibilityAction(named: "Open in reader") { onOpen() }
            .accessibilityAction(named: Text(LocalizedStringKey(isBookmarked ? "Remove bookmark" : "Add bookmark"))) { requestBookmark() }
            .accessibilityAction(named: Text(LocalizedStringKey(isFavorited ? "Remove favorite" : "Add to favorites"))) { requestFavorite() }
            .accessibilityAction(named: Text(LocalizedStringKey(hasNote ? "Edit note" : "Add note"))) { onNote() }
            .accessibilityAction(named: "Copy") { onCopy() }
    }
    private var readingUnit: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Button(action: onSource) {
                HStack(spacing: Theme.Spacing.sm) {
                    Circle()
                        .fill(
                            ReaderGradeDot.color(
                                for: ReaderGradeKind(normalizedGrade: hadith.authenticity.normalizedGrade),
                                palette: palette)
                        )
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(hadith.referenceDisplay).font(Theme.Typography.captionLabel).foregroundStyle(
                        palette.textPrimary)
                    Spacer(minLength: 0)
                    if offline {
                        Text("Offline").font(.caption2.weight(.medium)).foregroundStyle(palette.textSecondary)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("today.authenticity")
            HadithReadingText(
                arabicText: hadith.arabicText,
                translation: hadith.translation?.text,
                translationLanguage: hadith.translation?.language,
                arabicVisible: preferences.arabicVisible,
                translationVisible: preferences.translationVisible,
                arabicFontSize: preferences.arabicFontSize,
                arabicFont: preferences.arabicFont,
                translationLineLimit: expanded || !shouldCollapse ? nil : 7,
                textColor: palette.textPrimary
            )
            if preferences.translationVisible && hadith.translation == nil {
                Text("No \(preferences.translationLocale) translation is available yet.").font(.caption).foregroundStyle(palette.textSecondary)
            }
            if shouldCollapse {
                Button {
                    expanded.toggle()
                } label: {
                    Text(LocalizedStringKey(expanded ? "Show less" : "Read more"))
                        .font(Theme.Typography.captionLabel)
                        .foregroundStyle(palette.interactive)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(QuietPressStyle())
                .accessibilityIdentifier("today.expand")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var menuContents: some View {
        Button(action: requestBookmark) { Label(LocalizedStringKey(isBookmarked ? "Remove bookmark" : "Add bookmark"), systemImage: isBookmarked ? "bookmark.fill" : "bookmark") }
        Button(action: requestFavorite) { Label(LocalizedStringKey(isFavorited ? "Remove favorite" : "Add to favorites"), systemImage: isFavorited ? "heart.fill" : "heart") }
        Button(action: onNote) { Label(LocalizedStringKey(hasNote ? "Edit note" : "Add note"), systemImage: "square.and.pencil") }
        Button(action: onCopy) { Label("Copy", systemImage: "doc.on.doc") }
        if let url = ReaderShare.canonicalURL(collectionSlug: hadith.collectionSlug, providerHadithId: hadith.providerHadithId) { ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") } }
        Divider()
        Button(action: onSuggest) { Label("Suggest a translation", systemImage: "text.bubble") }
    }

    private func requestBookmark() { if isBookmarked && environment.savedSafety.confirmsRemoval { pendingRemoval = "bookmark" } else { toggleBookmark() } }
    private func requestFavorite() { if isFavorited && environment.savedSafety.confirmsRemoval { pendingRemoval = "favorite" } else { toggleFavorite() } }
    private func performPendingRemoval(_ disable: Bool) { if disable { environment.savedSafety.confirmsRemoval = false }; if pendingRemoval == "bookmark" { toggleBookmark() } else { toggleFavorite() }; pendingRemoval = nil }
    private func toggleBookmark() { let date = library.savedItems.first(where: { $0.hadithId == hadith._id })?.bookmarkCreatedAt; onBookmark(); if isBookmarked, let date { showUndo(SavedUndoNotice(message: "Bookmark removed") { library.restoreBookmark(hadith.ref, createdAt: date); undoNotice = nil }) } }
    private func toggleFavorite() { let date = library.savedItems.first(where: { $0.hadithId == hadith._id })?.favoriteCreatedAt; onFavorite(); if isFavorited, let date { showUndo(SavedUndoNotice(message: "Favorite removed") { library.restoreFavorite(hadith.ref, createdAt: date); undoNotice = nil }) } }
}

private struct TodayNoteEditor: View {
    let initialContent: String?; let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss; @State private var content = ""
    var body: some View {
        NavigationStack { TextEditor(text: $content).padding().navigationTitle("Note").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(content) } } }.onAppear { content = initialContent ?? "" } }
    }
}
