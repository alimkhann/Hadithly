import ConvexMobile
import SwiftUI
import UIKit

private struct SavedUndoPresenterKey: EnvironmentKey {
    static let defaultValue: ((SavedUndoNotice) -> Void)? = nil
}
extension EnvironmentValues {
    var presentSavedUndo: ((SavedUndoNotice) -> Void)? {
        get { self[SavedUndoPresenterKey.self] }
        set { self[SavedUndoPresenterKey.self] = newValue }
    }
}

enum SavedFacetRemoval: Identifiable {
    case bookmark(SavedItemEntry, HadithRef)
    case favorite(SavedItemEntry, HadithRef)
    case note(SavedItemEntry, HadithRef)

    var id: String {
        switch self {
        case .bookmark(let item, _): "bookmark-\(item.hadithId)"
        case .favorite(let item, _): "favorite-\(item.hadithId)"
        case .note(let item, _): "note-\(item.hadithId)"
        }
    }
}

struct SavedUndoNotice: Identifiable {
    var id = UUID()
    let message: LocalizedStringKey
    let undo: () -> Void
    var deadline = Date.now.addingTimeInterval(SavedUndoDeadline.duration)
}

/// Bottom-placed undo toast with a five-second countdown ring. The host
/// view owns the notice lifetime, so the banner only reports expiry.
struct SavedUndoBanner: View {
    let notice: SavedUndoNotice
    var onExpire: (() -> Void)? = nil

    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "arrow.uturn.backward.circle.fill").foregroundStyle(palette.textSecondary)
            Text(notice.message).appFont(.subheadline, weight: .medium)
            Spacer()
            Button {
                notice.undo()
                withAnimation(reducedMotion ? nil : .easeOut(duration: InterfaceMotion.quick)) { onExpire?() }
            } label: {
                HStack(spacing: Theme.Spacing.sm) {
                    Text("Undo").appFont(.body, weight: .semibold)
                    CountdownRing(deadline: notice.deadline)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("saved.undoButton")
        }
        .foregroundStyle(palette.textPrimary)
        .padding(.horizontal, Theme.Spacing.lg).padding(.vertical, Theme.Spacing.md)
        .background { DashboardGlass() }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.bottom, Theme.Spacing.md)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("saved.undoBanner")
        .transition(
            reducedMotion
                ? .opacity
                : .asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity)
        )
        .task(id: notice.id) {
            do { try await Task.sleep(for: .seconds(max(0, notice.deadline.timeIntervalSinceNow))) } catch { return }
            withAnimation(reducedMotion ? nil : .easeOut(duration: InterfaceMotion.quick)) { onExpire?() }
        }
    }
}

/// Small ring that empties over five seconds, matching the banner deadline.
struct CountdownRing: View {
    let deadline: Date
    @Environment(\.readerPalette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        TimelineView(.animation(paused: scenePhase != .active || reducedMotion)) { context in
            Canvas { graphics, size in
                let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
                graphics.stroke(Path(ellipseIn: rect), with: .color(palette.textSecondary.opacity(0.25)), lineWidth: 2)
                guard !reducedMotion else { return }
                let progress = min(1, max(0, deadline.timeIntervalSince(context.date) / SavedUndoDeadline.duration))
                var arc = Path()
                arc.addArc(
                    center: CGPoint(x: size.width / 2, y: size.height / 2),
                    radius: (min(size.width, size.height) - 2) / 2,
                    startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * progress), clockwise: false)
                graphics.stroke(
                    arc, with: .color(palette.textSecondary), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }.frame(width: 16, height: 16).accessibilityHidden(true)
    }
}

struct SharedSavedItemRow: View {
    let item: SavedItemEntry
    let folders: [SavedFolder]
    let folderName: String?
    let showsFolder: Bool
    let onOpen: (HadithRef) -> Void
    let onRemove: (SavedFacetRemoval) -> Void
    let onMove: (String?) -> Void
    var actionScope: UUID? = nil
    var allowsInlineDetails = true

    @Environment(UserLibraryModel.self) private var library
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openTranslationFeedback) private var openTranslationFeedback
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @State private var expanded = false
    @State private var rendered: SavedRenderedPreview?
    @State private var sourcePresentation: SavedSourcePresentation?
    @State private var loadingSource = false
    @State private var sourceFailed = false
    @State private var sourceTask: Task<Void, Never>?
    @State private var editingNote = false
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        if let ref = item.hadith {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack(spacing: Theme.Spacing.sm) {
                    Button {
                        open(ref)
                    } label: {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(
                                LibraryEditionGroup.collectionDisplayReference(
                                    for: ref.collectionSlug, original: ref.collectionName,
                                    reference: ref.referenceDisplay)
                            )
                            .appFont(.headline)
                            .foregroundStyle(palette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: Theme.Spacing.sm) {
                                if item.bookmarkCreatedAt != nil {
                                    Image(systemName: "bookmark.fill").foregroundStyle(palette.bookmark)
                                        .accessibilityLabel("Bookmarked")
                                }
                                if item.favoriteCreatedAt != nil {
                                    Image(systemName: "heart.fill").foregroundStyle(palette.favorite)
                                        .accessibilityLabel("Favorited")
                                }
                                if item.noteContent != nil {
                                    Image(systemName: "note.text").foregroundStyle(palette.textPrimary)
                                        .accessibilityLabel("Has note")
                                }
                                Text(SavedRelativeTime.string(since: item.sortDate, locale: locale))
                            }.appFont(.caption).foregroundStyle(palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Opens this hadith in the reader")
                    .accessibilityIdentifier("saved.open.\(item.hadithId)")

                    Menu {
                        rowActions(ref)
                    } label: {
                        Image(systemName: "ellipsis").font(.body).frame(width: 44, height: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Saved item actions")
                        .accessibilityIdentifier("saved.actions.\(item.hadithId)")

                    Button {
                        withAnimation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.step)) {
                            expanded.toggle()
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.subheadline.weight(.semibold))
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        Text(LocalizedStringKey(expanded ? "Hide hadith preview" : "Show hadith preview"))
                    )
                    .accessibilityIdentifier("saved.preview.\(item.hadithId)")
                }

                if let note = item.noteContent, !note.isEmpty {
                    Text(verbatim: note)
                        .appFont(.body)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(expanded ? nil : 3)
                        .padding(.leading, Theme.Spacing.md)
                        .overlay(alignment: .leading) {
                            Capsule().fill(palette.textSecondary.opacity(0.5)).frame(width: 2)
                        }
                }
                if showsFolder, let folderName {
                    Label(folderName, systemImage: "folder").appFont(.caption).foregroundStyle(palette.textSecondary)
                }
                if expanded {
                    Divider()
                    SavedHadithPreview(ref: ref) { preview in
                        rendered = preview
                    }
                    .transition(.opacity)
                }
            }
            .padding(Theme.Spacing.lg)
            .foregroundStyle(palette.textPrimary)
            .background { DashboardGlass() }
            .contextMenu { rowActions(ref) }
            .sheet(isPresented: $editingNote) {
                if let actionScope, isCurrent(ref) {
                    NoteEditorSheet(
                        initialContent: item.noteContent, initialScope: actionScope,
                        isScopeCurrent: { captured in captured == actionScope && isCurrent(ref) },
                        onSave: { content in
                            guard isCurrent(ref) else { return false }
                            let saved = library.saveNote(ref, content: content)
                            if saved { editingNote = false }
                            return saved
                        }
                    )
                    .presentationDetents([.medium])
                }
            }
            .sheet(item: $sourcePresentation) { source in
                if isCurrent(ref) { HadithSourceSheet(hadith: source.hadith, translation: source.translation) }
            }
            .alert("Could not load this hadith", isPresented: $sourceFailed) {
                Button("OK", role: .cancel) {}
            }
            .onDisappear { sourceTask?.cancel() }
            .onChange(of: library.actionScope) { _, _ in
                editingNote = false
                sourcePresentation = nil
                rendered = nil
                sourceTask?.cancel()
                loadingSource = false
            }
        }
    }

    private func isCurrent(_ ref: HadithRef) -> Bool {
        guard let actionScope, library.isActionCurrent(actionScope) else { return false }
        return library.savedItems.contains { $0.hadithId == item.hadithId && $0.hadith == ref }
    }

    private func open(_ ref: HadithRef) {
        guard actionScope == nil || isCurrent(ref) else { return }
        onOpen(ref)
    }

    private func currentPreview(_ ref: HadithRef) -> SavedRenderedPreview? {
        guard expanded, let rendered, rendered.ref == ref,
            rendered.language == environment.preferences.preferences.translationLocale
        else { return nil }
        return rendered
    }

    private func openSource(_ ref: HadithRef) {
        guard isCurrent(ref), ref.hasExactLegacySource, !loadingSource else { return }
        let preview = currentPreview(ref)
        loadingSource = true
        sourceTask = Task {
            defer { loadingSource = false }
            do {
                let source = try await loadSavedReaderSource(ref, environment: environment)
                guard !Task.isCancelled, isCurrent(ref) else { return }
                sourcePresentation = .init(hadith: source, translation: preview?.translation)
            } catch {
                if !Task.isCancelled, isCurrent(ref) { sourceFailed = true }
            }
        }
    }

    private func copy(_ ref: HadithRef) {
        guard actionScope == nil || isCurrent(ref) else { return }
        let prefs = environment.preferences.preferences
        let preview = currentPreview(ref)
        let original = prefs.arabicVisible ? (preview?.arabic ?? ref.arabicText) : nil
        let translation =
            prefs.translationVisible && prefs.translationLocale != "ar"
            ? (preview?.translatedText ?? (prefs.translationLocale == "en" ? ref.englishText : nil)) : nil
        UIPasteboard.general.string = savedCopyText(
            ref: ref, arabic: original, translation: translation,
            translationSource: preview?.translation?.sourceLabel, isAI: preview?.translation?.source == "gemini_ai",
            locale: locale)
    }

    @ViewBuilder private func rowActions(_ ref: HadithRef) -> some View {
        let current = isCurrent(ref)
        Button {
            open(ref)
        } label: {
            Label("Open in reader", systemImage: "book")
        }
        .accessibilityIdentifier("saved.menu.open")
        if item.bookmarkCreatedAt != nil {
            Button(role: .destructive) {
                if current && isCurrent(ref) { onRemove(.bookmark(item, ref)) }
            } label: {
                Label("Remove bookmark", systemImage: "bookmark.fill")
            }
        } else if current {
            Button {
                if isCurrent(ref), !library.isBookmarked(hadithId: ref.hadithId) { library.toggleBookmark(ref) }
            } label: {
                Label("Add bookmark", systemImage: "bookmark")
            }
            .accessibilityIdentifier("saved.menu.bookmark")
        }
        if item.favoriteCreatedAt != nil {
            Button(role: .destructive) {
                if current && isCurrent(ref) { onRemove(.favorite(item, ref)) }
            } label: {
                Label("Remove favorite", systemImage: "heart.fill")
            }
        } else if current {
            Button {
                if isCurrent(ref), !library.isFavorite(hadithId: ref.hadithId) { library.toggleFavorite(ref) }
            } label: {
                Label("Add to favorites", systemImage: "heart")
            }
            .accessibilityIdentifier("saved.menu.favorite")
        }
        if current && allowsInlineDetails {
            Button {
                if isCurrent(ref) { editingNote = true }
            } label: {
                Label(
                    LocalizedStringKey(item.noteContent == nil ? "Add note" : "Edit note"),
                    systemImage: "square.and.pencil")
            }
            .accessibilityIdentifier("saved.menu.note")
        }
        Menu {
            Button("No folder") { if isCurrent(ref) { onMove(nil) } }
            ForEach(folders) { folder in Button(folder.name) { if isCurrent(ref) { onMove(folder.id) } } }
        } label: {
            Label("Move to folder", systemImage: "folder")
        }
        if item.noteContent != nil {
            Button(role: .destructive) {
                if current && isCurrent(ref) { onRemove(.note(item, ref)) }
            } label: {
                Label("Delete note", systemImage: "trash")
            }
        }
        Divider()
        Button {
            copy(ref)
        } label: {
            Label("Copy", systemImage: "doc.on.doc")
        }
        .accessibilityIdentifier("saved.menu.copy")
        if let url = ReaderShare.canonicalURL(for: ref), current || actionScope == nil {
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
        }
        if current && allowsInlineDetails && ref.hasExactLegacySource {
            Button {
                openSource(ref)
            } label: {
                Label("Source", systemImage: "info.circle")
            }
            .disabled(loadingSource)
            .accessibilityIdentifier("saved.menu.source")
        }
        if current, allowsInlineDetails, environment.preferences.preferences.translationVisible,
            let preview = currentPreview(ref), let openTranslationFeedback,
            let context = preview.feedbackContext
        {
            Button {
                guard isCurrent(ref), environment.preferences.preferences.translationVisible,
                    currentPreview(ref)?.feedbackContext?.target == context.target
                else { return }
                openTranslationFeedback(context)
            } label: {
                Label("Report translation", systemImage: "flag")
            }
            .accessibilityIdentifier("saved.menu.reportTranslation")
        }
    }
}

private struct SavedSourcePresentation: Identifiable {
    let id = UUID()
    let hadith: ReaderHadith
    let translation: ReaderTranslation?
}

private struct SavedRenderedPreview {
    let ref: HadithRef
    let language: String
    let arabic: String
    let translatedText: String?
    let translation: ReaderTranslation?

    var feedbackContext: TranslationFeedbackContext? {
        guard let translation, translatedText == translation.translation else { return nil }
        return savedTranslationFeedback(
            ref: ref, language: language, translationId: translation.translationId,
            source: translation.source, sourceLabel: translation.sourceLabel, visibleText: translatedText)
    }
}

func savedTranslationFeedback(
    ref: HadithRef, language: String, translationId: String,
    source: String, sourceLabel: String, visibleText: String?
) -> TranslationFeedbackContext? {
    guard ref.hasExactLegacySource, language != "ar", visibleText?.isEmpty == false,
        ["official", "gemini_ai", "community"].contains(source)
    else { return nil }
    let target = FeedbackTranslationTarget.legacy(translationId: translationId, language: language)
    guard target.isValid else { return nil }
    return .init(
        target: target, collectionLabel: ref.collectionName, referenceLabel: ref.referenceDisplay,
        sourceLabel: sourceLabel)
}

func savedCopyText(
    ref: HadithRef, arabic: String?, translation: String?,
    translationSource: String?, isAI: Bool, locale: Locale
) -> String {
    let selected = [arabic, translation].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    var credit = ref.referenceDisplay
    if translation?.isEmpty == false, let translationSource, !translationSource.isEmpty {
        credit += " · " + translationSource
    }
    if translation?.isEmpty == false && isAI {
        credit += " · " + AppLocalization.string("AI translation", locale: locale)
    }
    return (selected + [credit]).joined(separator: "\n\n")
}

extension HadithRef {
    var hasExactLegacySource: Bool { ReaderShare.canonicalURL(for: self) != nil }

    var previewCanonicalId: String? {
        guard let hadithNumber else { return nil }
        return "\(provider ?? "sunnah_now"):\(collectionSlug):\(hadithNumber)"
    }

    func previewSource(in items: [ReaderHadith]) -> ReaderHadith? {
        items.first { row in
            guard row.collectionSlug == collectionSlug, row.providerHadithId == hadithNumber else { return false }
            guard let provider else { return true }
            return row.provider == provider && row.canonicalId == previewCanonicalId
        }
    }
}

private struct SavedHadithPreview: View {
    let ref: HadithRef
    let onRendered: (SavedRenderedPreview) -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @State private var source: (ref: HadithRef, result: Result<ReaderHadith, Error>)?
    @State private var stored: (request: TranslationRequest, result: Result<ReaderTranslation?, Error>)?
    @State private var retry = 0

    private struct SourceRequest: Equatable {
        let ref: HadithRef
        let retry: Int
    }

    private struct TranslationRequest: Equatable {
        let ref: HadithRef
        let language: String
        let retry: Int
    }

    var body: some View {
        let preferences = environment.preferences.preferences
        let language = preferences.translationLocale
        let request =
            preferences.translationVisible ? TranslationRequest(ref: ref, language: language, retry: retry) : nil
        let translationResult = stored?.request == request ? stored?.result : nil
        let translation = try? translationResult?.get()
        let needsSource =
            (preferences.arabicVisible && ref.arabicText.isEmpty)
            || (preferences.translationVisible && language == "en" && ref.englishText?.isEmpty != false)
        let sourceResult = source?.ref == ref ? source?.result : nil
        let hadith = try? sourceResult?.get()
        let arabic = hadith?.arabicText ?? ref.arabicText
        let english = language == "en" ? (hadith?.englishText ?? ref.englishText) : nil
        let text = translation?.translation ?? english
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            if preferences.arabicVisible, !arabic.isEmpty {
                ReaderArabicText(
                    text: arabic,
                    size: preferences.arabicFontSize,
                    font: preferences.arabicFont,
                    color: palette.textPrimary,
                    spacing: preferences.localTypography.arabicSpacing,
                    margin: preferences.localTypography.arabicMargin,
                    justified: preferences.localTypography.arabicJustified,
                    wordSpacing: preferences.localTypography.arabicWordSpacing
                )
            }
            if preferences.translationVisible, let text, !text.isEmpty {
                ReaderStoredTranslationView(
                    text: text,
                    translation: translation,
                    palette: palette,
                    fontSize: preferences.translationFontSize,
                    font: preferences.translationFont,
                    bold: preferences.localTypography.translationBold,
                    spacing: preferences.localTypography.translationSpacing,
                    margin: preferences.localTypography.translationMargin,
                    tracking: preferences.localTypography.translationTracking,
                    wordSpacing: preferences.localTypography.translationWordSpacing,
                    justified: preferences.localTypography.translationJustified
                )
                .environment(\.layoutDirection, LocaleFallback.isRTL(language) ? .rightToLeft : .leftToRight)
            }
            if (needsSource && sourceResult == nil) || (request != nil && translationResult == nil && text == nil) {
                ProgressView().tint(palette.textSecondary)
            } else if (needsSource && hadith == nil) || (translationResult?.failed == true && text == nil) {
                Button("Preview unavailable. Tap to retry.") {
                    if hadith == nil { source = nil }
                    retry += 1
                }.foregroundStyle(palette.textSecondary)
            } else if preferences.translationVisible, text?.isEmpty != false {
                Text("No translation yet").foregroundStyle(palette.textSecondary)
            }
        }
        .task(id: [
            language, arabic, preferences.translationVisible ? (text ?? "") : "",
            translation?.translationId ?? "", preferences.arabicVisible ? "ar" : "",
        ]) {
            onRendered(
                .init(
                    ref: ref, language: language, arabic: arabic,
                    translatedText: preferences.translationVisible ? text : nil,
                    translation: preferences.translationVisible ? translation : nil))
        }
        .task(id: needsSource ? SourceRequest(ref: ref, retry: retry) : nil) {
            guard needsSource, source?.ref != ref else { return }
            do {
                let hadith = try await loadSavedReaderSource(ref, environment: environment)
                try Task.checkCancellation()
                source = (ref, .success(hadith))
            } catch {
                if !Task.isCancelled { source = (ref, .failure(error)) }
            }
        }
        .task(id: request) {
            guard let request else { return }
            do {
                let translation = try await loadTranslation(language: request.language)
                try Task.checkCancellation()
                stored = (request, .success(translation))
            } catch {
                if !Task.isCancelled { stored = (request, .failure(error)) }
            }
        }
    }

    private func loadTranslation(language: String) async throws -> ReaderTranslation? {
        #if DEBUG
        if AutomationContext.allows("-NativeFinishingFixture"),
            ProcessInfo.processInfo.environment["FINISH_SCREEN"] == "wadi-saved-populated"
        {
            return nil
        }
        #endif
        guard let id = ref.previewCanonicalId else { return nil }
        let rows = environment.convex.subscribe(
            to: "translations:getReaderDefaults",
            with: [
                "hadithInternalIds": [id], "language": language,
            ], yielding: [ReaderDefaultTranslation].self)
        for try await value in rows.values {
            return value.first { $0.hadithInternalId == id }?.translation?.readerTranslation
        }
        return nil
    }

}

private enum SavedPreviewError: Error { case unavailable }

@MainActor private func loadSavedReaderSource(_ ref: HadithRef, environment: AppEnvironment) async throws
    -> ReaderHadith
{
    #if DEBUG
    if AutomationContext.allows("-NativeFinishingFixture"),
        ProcessInfo.processInfo.environment["FINISH_SCREEN"] == "wadi-saved-populated"
    {
        throw SavedPreviewError.unavailable
    }
    if ProcessInfo.processInfo.environment["FINISH_SAVED_PRESET"] == "paper-dark" {
        return ReaderHadith(
            _id: "fixture-7", provider: "sunnah_now", canonicalId: ref.hadithId,
            providerHadithId: "7", collectionSlug: "bukhari", volumeId: "1", chapterId: nil,
            arabicText: ProcessInfo.processInfo.environment["FINISH_ARABIC_JUSTIFY"] == nil
                ? "نص الحديث التجريبي"
                : "اقرأ النص الأصلي، وافهم معناه بلغتك، وتابع القراءة بالخط الذي يناسبك. هذا نص طويل للاختبار حتى يظهر توزيع الكلمات على عدة أسطر متتابعة.",
            englishText: ProcessInfo.processInfo.environment["FINISH_JUSTIFY"] == nil
                ? "A sample reading."
                : "A person who follows a path seeking knowledge will find the way easier. This longer sample has enough words to show several lines in the saved preview.",
            narrator: nil,
            referenceDisplay: "Bukhari 7", collectionName: "Sahih al-Bukhari", chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "unknown", normalizedGrade: "unknown", claimScope: "hadith", sourceLabel: "Fixture",
                sourceName: "Fixture", sourceUrl: "", verificationMethod: "fixture")
        )
    }
    #endif
    guard let number = ref.hadithNumber else { throw SavedPreviewError.unavailable }
    let volume: String
    if let knownVolume = ref.volumeId, !knownVolume.isEmpty {
        volume = knownVolume
    } else {
        let outline: CollectionOutlineResult = try await environment.convex.action(
            "actions/hadithData:getCollectionOutline", with: ["collectionSlug": ref.collectionSlug]
        )
        guard let resolved = ReaderModel.volumeId(forHadithNumber: number, in: outline.volumes) else {
            throw SavedPreviewError.unavailable
        }
        volume = resolved
    }
    let page = try await environment.readerPages.load(
        .init(collection: ref.collectionSlug, volume: volume, index: 0, target: number))
    guard let hadith = ref.previewSource(in: page.items) else { throw SavedPreviewError.unavailable }
    return hadith
}

extension Result {
    fileprivate var failed: Bool {
        if case .failure = self { return true }
        return false
    }
}
