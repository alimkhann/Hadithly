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

struct TodayView: View {
    let readerEntry: ReaderEntryPresentation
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

#if DEBUG
    private var previewState: String?
    @State private var previewRequests = 0
    init(readerEntry: ReaderEntryPresentation, previewState: String? = nil) {
        self.readerEntry = readerEntry
        self.previewState = previewState
    }
#endif

    private var preferences: ReaderPreferences { environment.preferences.preferences }
    private var readerPalette: ReaderPalette {
        ReaderPalette.resolved(preferences.appTheme, systemDark: systemColorScheme == .dark)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TabHeading.contentGap) {
                header
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    if library.continueReading != nil { continueReadingSection }
                    dailySection
                    libraryShelf
                }
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.bottom, Theme.Spacing.lg)
        }
        .contentMargins(.top, TabHeading.topInset, for: .scrollContent)
        .safeAreaInset(edge: .bottom) {
            if let notice = undoNotice {
                SavedUndoBanner(notice: notice, onExpire: { if undoNotice?.id == notice.id { undoNotice = nil } })
            }
        }
        .environment(\.presentSavedUndo) { notice in
            withAnimation(reducedMotion ? nil : .easeOut(duration: InterfaceMotion.step)) { undoNotice = notice }
        }
        .background(Theme.background)
        .appTabTitle("Today")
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
            TabHeading("Today")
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
            .foregroundStyle(Theme.textSecondary)
        }
    }

    private var date: some View {
        Text(Date.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)))
    }

    private var greeting: some View {
        TodayGreetingText(name: clerk?.user?.username)
    }

    private var continueReadingSection: some View {
        ContinueReadingRail(
            entries: library.progress, showsTitle: true, readerEntry: readerEntry.namespace
        ) { entry, hadith in
            readerEntry.open(.resume(entry, hadith: hadith, entrySource: .continueReading(entry.collectionSlug)))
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
                    onNote: { noteTarget = hadith },
                    onCopy: { copy(hadith) },
                    onSuggest: { openDaily(hadith, entrySource: nil) },
                    onSource: { showingDailySource = true }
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

    private var libraryShelf: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            sectionTitle("Library")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.md) {
                    ForEach(Array(shelfCollections.enumerated()), id: \.element.slug) { index, collection in
                        Button {
                            readerEntry.open(
                                .collection(
                                    slug: collection.slug,
                                    name: collection.name,
                                    progress: library.progress(for: collection.slug),
                                    origin: .todayCollection(collection.slug)))
                        } label: {
                            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                                CollectionCover.catalog(slug: collection.slug, position: index + 1)
                                    .frame(width: 126, height: 164)
                                    .readerEntrySource(.todayCollection(collection.slug), in: readerEntry.namespace)
                                CollectionTitle(number: index + 1, name: collection.name)
                                if !AppMode.isPrivatePreview { homeProgress(for: collection.slug) }
                            }
                            .frame(width: 142, alignment: .leading)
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

    private func sectionTitle(_ title: LocalizedStringKey) -> some View { Text(title).font(.headline.weight(.semibold)).foregroundStyle(Theme.textPrimary) }
    private func homeShell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content().frame(maxWidth: .infinity, alignment: .leading).padding(Theme.Spacing.lg).background(Theme.surface)
            .clipShape(Theme.Shape.panel)
    }
    private func openDaily(_ hadith: DailyHadith, entrySource: ReaderEntrySource? = .daily) {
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
            dailyHadith = !loadFailed && previewState != "empty" ? NativePolishFixtureView.dailyExample : nil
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
        .padding(Theme.Spacing.lg).insetPanel(palette)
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
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                Button(action: onSource) {
                    HStack(spacing: Theme.Spacing.sm) {
                        Circle()
                            .fill(
                                ReaderGradeDot.color(
                                    for: ReaderGradeKind(normalizedGrade: hadith.authenticity.normalizedGrade),
                                    palette: palette)
                            )
                            .frame(width: 8, height: 8)
                        Text(hadith.referenceDisplay).font(Theme.Typography.captionLabel)
                        Image(systemName: "chevron.forward")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(palette.textSecondary)
                            .accessibilityHidden(true)
                        Spacer(minLength: 0)
                        if offline {
                            Text("Offline").font(.caption2.weight(.medium)).foregroundStyle(palette.textSecondary)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.textPrimary)
                .accessibilityIdentifier("today.authenticity")
                Button(action: requestBookmark) {
                    Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.body.weight(.medium))
                        .foregroundStyle(isBookmarked ? palette.bookmark : palette.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(QuietPressStyle())
                .accessibilityLabel(Text(LocalizedStringKey(isBookmarked ? "Remove bookmark" : "Add bookmark")))
                .accessibilityIdentifier("today.bookmark")
            }
            Divider()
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
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.md) {
                    readingActions
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    readingActions
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(palette.interactive)
            .buttonStyle(QuietPressStyle())
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var readingActions: some View {
        if shouldCollapse {
            Button {
                expanded.toggle()
            } label: {
                Text(LocalizedStringKey(expanded ? "Show less" : "Read more"))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("today.expand")
        }
        Button(action: onOpen) {
            HStack(spacing: Theme.Spacing.sm) {
                Text("Open in reader")
                Image(systemName: "arrow.forward").accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.md)
            .frame(minHeight: 44)
            .background(palette.interactiveSoft, in: Capsule())
            .contentShape(Capsule())
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityIdentifier("today.openReader")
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
