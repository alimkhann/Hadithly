import ClerkKit
import SwiftUI

/// A scroll-activated material at the real top edge of app-owned sheets.
/// Fixed headers and hit targets remain outside the blur; no mask clips text
/// at rest and accessible high-contrast/opaque presentation stays unchanged.
struct SheetTopEdgeBlur: ViewModifier {
    let height: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var scrolled = false

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18, *), !opaque, contrast != .increased {
            content
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top > 2
                } action: { _, next in
                    withAnimation(reduced ? nil : .easeOut(duration: 0.16)) { scrolled = next }
                }
                .overlay(alignment: .top) {
                    Rectangle().fill(.ultraThinMaterial)
                        .mask {
                            LinearGradient(
                                stops: [
                                    .init(color: .black, location: 0),
                                    .init(color: .black.opacity(0.65), location: 0.32),
                                    .init(color: .clear, location: 1),
                                ],
                                startPoint: .top, endPoint: .bottom)
                        }
                        .frame(height: height)
                        .opacity(scrolled ? 1 : 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        } else {
            content
        }
    }
}

extension View {
    func sheetTopEdgeBlur(height: CGFloat = 25) -> some View { modifier(SheetTopEdgeBlur(height: height)) }

    @ViewBuilder func nativeSheetTopEdgeBlur() -> some View {
        if #available(iOS 26, *) { self.scrollEdgeEffectStyle(.soft, for: .top) } else { self }
    }
}

struct ReaderSheetMaterial: View {
    var body: some View {
        SheetGlassSurface(shape: Rectangle(), reader: true)
    }
}

struct ReaderSheetScenery: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Group {
            if reduceTransparency || contrast == .increased || AppMode.isPrivatePreview {
                palette.background
            } else {
                palette.background.opacity(palette.isDark ? 0.08 : 0.12)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct ReaderSheetRow: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        palette.surfaceElevated.opacity(reduceTransparency || contrast == .increased ? 1 : 0.64)
    }
}

private struct ReaderJumpPosition: Hashable {
    let volumeId: String
    let pageIndex: Int
}

struct ReaderJumpSheet: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    let model: ReaderModel
    @State private var selection: ReaderJumpPosition
    @State private var counts: [String: ReaderModel.JumpPageCount] = [:]
    @State private var loadTask: Task<Void, Never>?
    @State private var pending = false
    @State private var failed = false
    @State private var retryVolume: String?
    @State private var retryInitial = false
    /// Bumped on every programmatic recenter so the page wheel knows when to
    /// jump without treating its own callbacks as outside moves.
    @State private var wheelGeneration = 0

    init(model: ReaderModel, volumeId: String, pageIndex: Int) {
        self.model = model
        _selection = State(initialValue: ReaderJumpPosition(volumeId: volumeId, pageIndex: pageIndex))
    }

    private var pageCount: Int {
        counts[selection.volumeId]?.count ?? 0
    }

    private var divisionTitleKey: String {
        guard model.usesSourceBookLabels else { return "volume" }
        guard model.usesNumericSections else { return model.sourceDivisionKey }
        guard let volume = model.volumes.first(where: { $0.volumeId == selection.volumeId }),
            model.sourceSectionNumber(volume) != nil
        else { return "Contents" }
        return model.sourceDivisionKey
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Capsule()
                .fill(palette.textSecondary.opacity(0.4))
                .frame(width: 36, height: 5)
                .padding(.top, Theme.Spacing.sm)
                .accessibilityHidden(true)
            HStack {
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 28, height: 28)
                        .readerControlSurface(in: Circle())
                        .contentShape(Rectangle())
                        .frame(width: 44, height: 44)
                }
                .foregroundStyle(palette.textPrimary)
                .accessibilityLabel(AppLocalization.string("Close", locale: locale))
                .accessibilityIdentifier("reader.jump.close")
            }
            .padding(.top, 2)
            HStack {
                Text(AppLocalization.string(divisionTitleKey, locale: locale))
                    .accessibilityIdentifier("reader.jump.division")
                    .frame(maxWidth: .infinity)
                Text(AppLocalization.string("page", locale: locale)).frame(maxWidth: .infinity)
            }
            .appFont(.caption, weight: .semibold)
            .foregroundStyle(palette.textSecondary)
            .textCase(.uppercase)
            .frame(maxWidth: .infinity)
            ReaderJumpWheels(
                volumes: model.volumes.map(\.volumeId),
                volumeId: selection.volumeId,
                pageCount: pageCount,
                page: selection.pageIndex,
                generation: wheelGeneration,
                locale: locale,
                rowColor: palette.textPrimary,
                pageEnabled: !pending && !failed,
                sourceBookLabels: model.usesSourceBookLabels ? model.volumes.map(model.sourceBookLabel) : nil,
                sourceDivisionKey: divisionTitleKey,
                onVolume: { chooseVolume($0) },
                onPage: pageWheelChanged
            )
            .frame(height: 180)
            ZStack {
                if pending {
                    ProgressView().accessibilityIdentifier("reader.jump.loading")
                } else if failed {
                    Button(AppLocalization.string("Retry", locale: locale)) {
                        if let retryVolume { chooseVolume(retryVolume, initial: retryInitial) }
                    }
                    .accessibilityIdentifier("reader.jump.retry")
                }
            }
            .frame(height: 22)
            Spacer(minLength: 0)
            goButton
                .disabled(pending || failed || counts[selection.volumeId] == nil)
                .accessibilityIdentifier("reader.jump.go")
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.top, 0)
        .padding(.bottom, Theme.Spacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task { loadInitialCount() }
        .onDisappear { loadTask?.cancel() }
    }

    private var goButton: some View {
        Button {
                guard let count = counts[selection.volumeId], !pending, !failed,
                      selection.pageIndex >= 0, selection.pageIndex < count.count else { return }
                dismiss()
                model.jumpToPage(.init(volumeId: selection.volumeId, pageIndex: selection.pageIndex, pageCount: count))
            } label: {
                Text(AppLocalization.string("Go", locale: locale))
                .appFont(.headline)
                    .foregroundStyle(palette.onInteractive)
                    .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Spacing.lg)
            }
            .modifier(ReaderProminentPillStyle())
            .tint(palette.interactive)
            .clipShape(Capsule())
    }

    private func loadInitialCount() {
        chooseVolume(selection.volumeId, initial: true)
        wheelGeneration += 1
    }

    private func pageWheelChanged(_ raw: Int) {
        guard !pending, !failed, pageCount > 0 else { return }
        let page = ((raw % pageCount) + pageCount) % pageCount
        guard page != selection.pageIndex else { return }
        selection = .init(volumeId: selection.volumeId, pageIndex: page)
    }

    private func chooseVolume(_ volumeId: String, initial: Bool = false) {
        loadTask?.cancel()
        failed = false
        retryVolume = volumeId
        retryInitial = initial
        if let count = counts[volumeId] ?? model.knownPageCountForJump(volumeId: volumeId) {
            counts[volumeId] = count
            selection = .init(volumeId: volumeId, pageIndex: initial ? min(selection.pageIndex, count.count - 1) : 0)
            wheelGeneration += 1
            pending = false
            return
        }
        pending = true
        loadTask = Task { @MainActor in
            do {
                let count = try await model.pageCountForJump(volumeId: volumeId)
                try Task.checkCancellation()
                counts[volumeId] = count
                selection = .init(volumeId: volumeId, pageIndex: initial ? min(selection.pageIndex, count.count - 1) : 0)
                wheelGeneration += 1
                pending = false
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                pending = false
                failed = true
            }
        }
    }
}

/// Both components share the system's single selection highlight.
private struct ReaderJumpWheels: UIViewRepresentable {
    @Environment(\.dynamicTypeSize) private var dynamicType
    let volumes: [String]
    let volumeId: String
    let pageCount: Int
    let page: Int
    let generation: Int
    let locale: Locale
    let rowColor: Color
    let pageEnabled: Bool
    let sourceBookLabels: [String]?
    var sourceDivisionKey: String = "Book"
    let onVolume: (String) -> Void
    let onPage: (Int) -> Void

    static let blocks = 200

    private var category: UIContentSizeCategory { .init(dynamicType) }

    private var rowFont: UIFont {
        AppTypography.face(size: AppTypography.pointSize(.title3, for: category), weight: .regular) as UIFont
    }

    static func rawIndex(page: Int, pageCount: Int) -> Int { (blocks / 2) * pageCount + page }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        picker.backgroundColor = .clear
        picker.accessibilityIdentifier = "reader.jump.wheels"
        return picker
    }

    func updateUIView(_ picker: UIPickerView, context: Context) {
        context.coordinator.parent = self
        let volumeIndex = volumes.firstIndex(of: volumeId) ?? 0
        let pageRows = max(pageCount, 1) * Self.blocks
        let needsReload =
            context.coordinator.category != category || picker.numberOfRows(inComponent: 0) != volumes.count
            || picker.numberOfRows(inComponent: 1) != pageRows
        let needsSync = context.coordinator.syncGeneration != generation
        guard needsReload || needsSync else { return }
        context.coordinator.category = category
        context.coordinator.syncGeneration = generation
        picker.reloadAllComponents()
        if !volumes.isEmpty { picker.selectRow(volumeIndex, inComponent: 0, animated: false) }
        picker.selectRow(Self.rawIndex(page: page, pageCount: max(pageCount, 1)), inComponent: 1, animated: false)
    }

    final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewAccessibilityDelegate {
        var parent: ReaderJumpWheels
        var syncGeneration = -1
        var category: UIContentSizeCategory?

        init(_ parent: ReaderJumpWheels) { self.parent = parent }

        func numberOfComponents(in pickerView: UIPickerView) -> Int { 2 }

        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
            component == 0 ? parent.volumes.count : max(parent.pageCount, 1) * ReaderJumpWheels.blocks
        }

        func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat {
            max(40, ceil(parent.rowFont.lineHeight) + 12)
        }

        func pickerView(_ pickerView: UIPickerView, accessibilityLabelForComponent component: Int) -> String? {
            let title = component == 0 ? (parent.sourceBookLabels != nil ? parent.sourceDivisionKey : "volume") : "page"
            return AppLocalization.string(title, locale: parent.locale)
        }

        func pickerView(_ pickerView: UIPickerView, viewForRow row: Int, forComponent component: Int, reusing view: UIView?) -> UIView {
            let label = (view as? UILabel) ?? UILabel()
            label.textAlignment = .center
            label.font = parent.rowFont
            label.textColor = UIColor(parent.rowColor)
            if component == 0, let books = parent.sourceBookLabels, books.indices.contains(row) {
                let labelValue = books[row]
                label.text = AppLocalization.string(labelValue, locale: parent.locale)
            } else {
                let value = component == 0 ? row + 1 : (row % max(parent.pageCount, 1)) + 1
                label.text =
                    component == 1 && parent.pageCount == 0
                    ? "–" : value.formatted(.number.locale(parent.locale))
            }
            return label
        }

        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            if component == 0 {
                guard parent.volumes.indices.contains(row) else { return }
                let volume = parent.volumes[row]
                if volume != parent.volumeId { parent.onVolume(volume) }
            } else if parent.pageEnabled {
                parent.onPage(row)
            }
            let count = max(parent.pageCount, 1)
            let target = component == 1 && (!parent.pageEnabled || row < count * 2 || row >= count * (ReaderJumpWheels.blocks - 2))
                ? ReaderJumpWheels.rawIndex(page: parent.pageEnabled ? row % count : parent.page, pageCount: count) : row
            if target != row {
                pickerView.selectRow(target, inComponent: component, animated: false)
            }
        }
    }
}

struct ReaderProminentPillStyle: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}

/// Opens the Saved tab. Posted by the reader shortcut sheet's EDIT
/// affordance after dismissing the reader; the tab view selects Saved.
extension Notification.Name {
    static let hadithlyOpenSavedTab = Notification.Name("hadithlyOpenSavedTab")
}

struct ReaderSheetChrome<Content: View>: View {
    let title: String
    let subtitle: String?
    let palette: ReaderPalette
    let closeIdentifier: String
    let titleIdentifier: String?
    let onClose: () -> Void
    var showsScenery = false
    var leadingActionTitle: String? = nil
    var leadingActionIdentifier: String? = nil
    var leadingAction: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).appFont(.caption)
                        .foregroundStyle(showsScenery ? palette.textPrimary : palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Spacing.lg).padding(.vertical, Theme.Spacing.sm)
                }
                content().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background {
                if showsScenery { ReaderSheetScenery() }
            }
            .toolbarBackground(showsScenery ? .hidden : .automatic, for: .navigationBar)
            .navigationTitle(AppLocalization.string(title, locale: locale))
            .appBarTypography()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(AppLocalization.string(title, locale: locale)).appFont(.headline)
                        .foregroundStyle(palette.textPrimary).accessibilityIdentifier(titleIdentifier ?? "")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onClose).foregroundStyle(palette.interactive)
                        .accessibilityIdentifier(closeIdentifier)
                }
                if let leadingAction, let leadingActionTitle {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(LocalizedStringKey(leadingActionTitle), action: leadingAction)
                            .foregroundStyle(palette.interactive).accessibilityIdentifier(leadingActionIdentifier ?? "")
                    }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

/// Uppercase section label for grouped sheet rows.
struct ReaderSheetSectionLabel: View {
    let text: String
    let palette: ReaderPalette

    var body: some View {
        Text(text)
            .appFont(.caption2, weight: .semibold)
            .foregroundStyle(palette.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.xs)
    }
}

func fawazWrapperTitle(_ source: ReaderHadith?, volumes: [OutlineVolume]) -> String? {
    guard let source, source.provider == "layered", source.volumeId == "edition",
        let edition = source.layeredArabicEdition, edition.publisher == "Fawaz Hadith API",
        edition.editionId.hasPrefix("ara-"), source.collectionSlug == "fawaz-" + edition.editionId,
        !edition.revision.isEmpty,
        edition.sourceUrl == "https://github.com/fawazahmed0/hadith-api/blob/"
            + "\(edition.revision)/editions/\(edition.editionId).min.json",
        volumes.count == 1, let volume = volumes.first, volume.volumeId == "edition",
        volume.title == "Fawaz edition", volume.hadithCount > 0,
        !source.collectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    return source.collectionName
}

enum ReaderContentsBookNumber {
    static func raw(_ chapter: OutlineChapter) -> Int? {
        guard chapter.isBookHeading, chapter.isLayeredHeading,
            let id = chapter.chapterId, id.hasPrefix("book-"),
            let number = Int(id.dropFirst("book-".count)), number >= 0, number < Int.max
        else { return nil }
        return number
    }

    static func untitled(_ title: String, raw: Int) -> Bool {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || value == "Book \(raw)"
    }

    static func display(raw: Int, namedZero: Bool) -> Int? {
        guard raw >= 0, raw < Int.max, raw > 0 || namedZero else { return nil }
        return namedZero ? raw + 1 : raw
    }

    private static func missingTitle(_ chapter: OutlineChapter, raw: Int) -> Bool {
        untitled(chapter.title, raw: raw)
            && (chapter.arabicTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    struct Row: Identifiable {
        let chapter: OutlineChapter
        let number: Int?
        let untitled: Bool
        var id: String { chapter.id }
    }

    static func rows(_ chapters: [OutlineChapter]) -> [Row] {
        let namedZero = chapters.contains { chapter in
            raw(chapter) == 0 && !missingTitle(chapter, raw: 0)
        }
        var rows: [Row] = []
        var unnamedZero: [Row] = []
        for chapter in chapters {
            guard let raw = raw(chapter) else {
                rows.append(Row(chapter: chapter, number: nil, untitled: false))
                continue
            }
            let missing = missingTitle(chapter, raw: raw)
            if raw == 0 && missing {
                if chapter.hadithCount > 0 || !chapter.firstProviderHadithId.isEmpty {
                    unnamedZero.append(Row(chapter: chapter, number: nil, untitled: true))
                }
            } else {
                rows.append(Row(chapter: chapter, number: display(raw: raw, namedZero: namedZero), untitled: missing))
            }
        }
        return rows + unnamedZero
    }
}

/// Volume index for the current collection, served from the cached outline.
/// Volumes expand to their source-provided chapters (R5, Sajda contents
/// sheet); outlines cached before R5 carry no chapters and keep rendering
/// exactly as before. Opening or dismissing this sheet never touches the
/// reader's pages, so the exact scroll position is preserved.
struct CollectionOutlineSheet: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.readerTheme) private var readerTheme
    @Environment(\.readerLocalAppearance) private var readerLocalAppearance
    @Environment(\.readerSystemDark) private var readerSystemDark
    let model: ReaderModel
    let arabicVisible: Bool
    var translationVisible: Bool = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var contentsDirection
    @State private var expandedVolumes: Set<String> = []
    private struct TitleRequest: Equatable {
        let volumes: Set<String>
        let digest: String?
    }

    @State private var titleDigest: String?
    @State private var titles: [String: [String: String]] = [:]

    private var translation: PublishedReadingBlock? {
        translationVisible ? model.displayedTranslation(for: model.positionedHadith()) : nil
    }

    private var selectedDigest: String? {
        translation?.locale == "en" ? translation?.digest : nil
    }

    @State private var jumpText = ""
    @State private var jumpError: String?

    private var prefs: ReaderPreferences {
        var preferences = ReaderPreferences()
        preferences.arabicVisible = arabicVisible
        preferences.translationVisible = translationVisible
        preferences.translationLocale = model.language
        return preferences
    }

    var body: some View {
        let booksOnly =
            model.isLayeredReading && fawazWrapperTitle(model.currentPageHadiths.first, volumes: model.volumes) != nil
        ReaderSheetChrome(
            title: "Contents",
            subtitle: LibraryEditionGroup.collectionDisplayTitle(
                for: model.collectionSlug, original: model.collectionName),
            palette: palette,

            closeIdentifier: "reader.contents.close",
            titleIdentifier: "reader.contents.title",
            onClose: { dismiss() },
            showsScenery: true
        ) {
            Group {
                if model.volumes.isEmpty {
                    ContentSkeleton(kind: .rows, label: "Building the index…")
                        .padding(Theme.Spacing.lg)
                } else {
                    List {
                        Section {
                            jumpField
                                .listRowBackground(Color.clear)
                                .listRowInsets(EdgeInsets())
                        } footer: {
                            let hint =
                                model.isLocalPreview
                                ? "Enter a Fawaz passage number." : "Jump to a hadith number, e.g. 57."
                            Text(LocalizedStringKey(jumpError ?? hint))
                                .foregroundStyle(palette.textPrimary)
                                .accessibilityIdentifier(jumpError == nil ? "reader.contents.jumpHint" : "reader.contents.jumpError")
                        }
                        Section {
                            ForEach(contentsVolumes) { volume in
                                Group {
                                    if model.isLayeredReading {
                                        volumeDisclosure(volume, chapters: volume.chapters ?? [], booksOnly: booksOnly)
                                    } else if let chapters = volume.chapters, !chapters.isEmpty {
                                        volumeDisclosure(volume, chapters: chapters)
                                    } else {
                                        volumeRow(volume)
                                    }
                                }
                                .multilineTextAlignment(.leading)
                                .environment(\.layoutDirection, booksOnly ? contentsDirection : .leftToRight)
                                .listRowBackground(ReaderSheetRow())
                                .listRowSeparatorTint(palette.textPrimary.opacity(0.14))
                                .task(id: volume.volumeId) { await model.loadLayeredVolumeTitle(volume.volumeId) }
                            }
                        } header: {
                            if !booksOnly {
                                Text(
                                    LocalizedStringKey(
                                        model.isLocalPreview ? "Books" : "Volumes")
                                )
                                .foregroundStyle(palette.textPrimary)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .contentMargins(.top, Theme.Spacing.sm, for: .scrollContent)
                    .scrollContentBackground(.hidden)
                    .sheetTopEdgeBlur()
                }
            }
        }
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: readerTheme, localAppearance: readerLocalAppearance, systemDark: readerSystemDark))
        .task(id: TitleRequest(volumes: expandedVolumes, digest: selectedDigest)) {
            let digest = selectedDigest
            titleDigest = digest
            titles = [:]
            for volume in expandedVolumes.sorted() {
                await model.loadLayeredContents(volume)
                if let digest {
                    let rows = await model.chapterTitles(volume: volume, digest: digest)
                    guard !Task.isCancelled, selectedDigest == digest else { return }
                    titles[volume] = rows
                }
            }
        }
        .onAppear {
            if let selected = model.selectedVolumeId {
                expandedVolumes.insert(selected)
            }
        }
    }

    private var outlineSecondary: Color { palette.textPrimary.opacity(0.84) }

    private var localNamedZero: Bool {
        model.volumes.contains {
            $0.volumeId == "0" && !ReaderContentsBookNumber.untitled($0.title, raw: 0)
        }
    }

    private var contentsVolumes: [OutlineVolume] {
        guard model.isLocalPreview, !localNamedZero else { return model.volumes }
        let zero = model.volumes.filter { $0.volumeId == "0" && $0.hadithCount > 0 }
        return model.volumes.filter { $0.volumeId != "0" } + zero
    }

    /// Jump-to-reference: a well-formed hadith number dismisses and
    /// navigates through the same path as canonical links (stale numbers
    /// land on the first volume's start); malformed input shows a quiet
    /// inline error and keeps the sheet open.
    private var jumpField: some View {
        let canSubmit = !jumpText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(outlineSecondary)
                .accessibilityHidden(true)
            TextField("Hadith number", text: $jumpText,
                prompt: Text("Hadith number").foregroundStyle(outlineSecondary)
            )
                .keyboardType(.numbersAndPunctuation)
                .submitLabel(.go)
                .accessibilityIdentifier("reader.contents.jump")
                .accessibilityLabel("Jump to hadith number")
                .onSubmit { submitJump() }
                .onChange(of: jumpText) { _, _ in jumpError = nil }
            Button("Go", action: submitJump)
                .appFont(.body, weight: .semibold)
                .foregroundStyle(canSubmit ? palette.interactive : outlineSecondary)
                .frame(minWidth: 44, minHeight: 44)
                .buttonStyle(.borderless)
                .disabled(!canSubmit)
                .accessibilityIdentifier("reader.contents.jumpGo")
        }
        .padding(.leading, Theme.Spacing.lg)
        .padding(.trailing, Theme.Spacing.sm)
        .foregroundStyle(palette.textPrimary)
        .tint(palette.interactive)
        .readerControlSurface(in: Theme.Shape.panel)
    }

    private func submitJump() {
        let input = jumpText.trimmingCharacters(in: .whitespacesAndNewlines)
#if DEBUG
        model.navigationTraceForUITest?("submit:" + input)
#endif
        if model.isLayeredReading {
            Task {
                if await model.jumpToLayeredReference(input) {
                    dismiss()
                } else {
                    jumpError = "This number has no reviewed link. Choose a section in Contents."
                }
            }
            return
        }
        if model.isLocalPreview {
            if model.jumpToReference(input) {
                dismiss()
            } else {
                jumpError = "This number is unavailable in the Fawaz snapshot."
            }
            return
        }
        guard ReaderShare.isValidReferenceNumber(input, collectionSlug: model.collectionSlug) else {
            jumpError = "Enter a hadith number like 57 or 4.5."
            return
        }
        jumpError = nil
        dismiss()
        model.jumpToReference(input)
    }

    private func expansionBinding(for volumeId: String) -> Binding<Bool> {
        Binding(
            get: { expandedVolumes.contains(volumeId) },
            set: {
                let expanded = $0
                withAnimation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.step)) {
                    if expanded { expandedVolumes.insert(volumeId) }
                    else { expandedVolumes.remove(volumeId) }
                }
            }
        )
    }

    @ViewBuilder
    private func volumeDisclosure(
        _ volume: OutlineVolume, chapters: [OutlineChapter], booksOnly: Bool = false
    ) -> some View {
        let expansion = expansionBinding(for: volume.volumeId)
        Button { expansion.wrappedValue.toggle() } label: {
            HStack(spacing: Theme.Spacing.sm) {
                if booksOnly {
                    Text("Books", tableName: "ReaderContents")
                        .appFont(.subheadline, weight: .semibold)
                        .foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(volume.hadithCount.formatted(.number.locale(locale)))
                        .appFont(.caption, monospacedDigits: true)
                        .foregroundStyle(outlineSecondary)
                } else {
                    volumeLabel(volume, isSelected: volume.volumeId == model.selectedVolumeId)
                }
                Image(systemName: expansion.wrappedValue ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(outlineSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(LocalizedStringKey(expansion.wrappedValue ? "Expanded" : "Collapsed")))
        .accessibilityIdentifier("reader.volume.\(volume.volumeId)")
        if expansion.wrappedValue {
            if !booksOnly && volume.hadithCount > 0 { volumeStartRow(volume) }
            if booksOnly {
                ForEach(ReaderContentsBookNumber.rows(chapters)) { row in
                    chapterRow(volume: volume, chapter: row.chapter, book: row)
                }
            } else {
                ForEach(chapters) { chapter in chapterRow(volume: volume, chapter: chapter) }
            }
        }
    }

    private func volumeStartRow(_ volume: OutlineVolume) -> some View {
        Button {
            model.selectVolume(volume.volumeId)
            dismiss()
        } label: {
            Label("Start of volume", systemImage: "arrow.up.to.line")
                .appFont(.subheadline)
                .foregroundStyle(outlineSecondary)
                .padding(.leading, Theme.Spacing.lg)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("reader.contents.volumeStart.\(volume.volumeId)")
    }

    private func chapterRow(
        volume: OutlineVolume, chapter: OutlineChapter, book: ReaderContentsBookNumber.Row? = nil
    ) -> some View {
        let localized = titleDigest == selectedDigest ? titles[volume.volumeId]?[chapter.chapterId ?? ""] : nil
        let arabic = localized == nil ? chapter.arabicTitle : chapter.title
        let display = ReaderChapterLine.displayTitle(
            title: localized ?? chapter.title, arabicTitle: arabic,
            arabicVisible: arabicVisible, translationVisible: translationVisible && model.language != "ar")
        let visibleTitle: String
        if book?.untitled == true, localized == nil {
            visibleTitle = String(localized: "Passages without a book title", table: "ReaderContents", locale: locale)
        } else if let raw = ReaderContentsBookNumber.raw(chapter), book != nil, localized == nil,
            ReaderContentsBookNumber.untitled(chapter.title, raw: raw), let arabic, !arabic.isEmpty
        {
            visibleTitle = arabic
        } else {
            visibleTitle = display
        }
        let numberedTitle =
            book?.number.map { "\($0.formatted(.number.locale(locale))). \(visibleTitle)" } ?? visibleTitle
        return Button {
            model.selectChapter(volumeId: volume.volumeId, chapter: chapter); dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(verbatim: numberedTitle)
                        .appFont(.body, weight: chapter.isBookHeading ? .semibold : .regular)
                        .foregroundStyle(palette.textPrimary)
                    if let subtitle = ReaderChapterLine.arabicSubtitle(
                        title: visibleTitle, arabicTitle: arabic, arabicVisible: arabicVisible)
                    {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(outlineSecondary)
                            .environment(\.layoutDirection, .rightToLeft)
                    }
                }
                .padding(.leading, chapter.isLayeredHeading && !chapter.isBookHeading ? 32 : 16)
                Spacer()
                Text(chapter.hadithCount.formatted(.number.locale(locale))).appFont(
                    .subheadline, monospacedDigits: true
                )
                    .foregroundStyle(outlineSecondary)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .disabled(chapter.firstProviderHadithId.isEmpty)
        .accessibilityIdentifier(
            "reader.contents.chapter.\(volume.volumeId).\(chapter.isLayeredHeading ? chapter.id : chapter.firstProviderHadithId)"
        )
    }

    private func volumeRow(_ volume: OutlineVolume) -> some View {
        let isSelected = volume.volumeId == model.selectedVolumeId
        return Button {
            model.selectVolume(volume.volumeId)
            dismiss()
        } label: {
            volumeLabel(volume, isSelected: isSelected, showsChevron: true)
                .padding(.vertical, Theme.Spacing.xs)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("reader.volume.\(volume.volumeId)")
    }

    private func volumeLabel(_ volume: OutlineVolume, isSelected: Bool, showsChevron: Bool = false) -> some View {
        let sourceName =
            model.usesNumericSections
            ? volume.displayTitle
            : ReaderVolumeHeaderTitle.actualTitle(
                volume: volume, arabicVisible: arabicVisible, translationVisible: translationVisible)
        let name = localizedVolumeTitle(sourceName, preferences: prefs, locale: locale)
        let number = ReaderVolumeTitle.volumeNumber(in: volume.title) ?? Int(volume.volumeId)
        let hasArabicTitle =
            model.isLocalPreview
            && name.unicodeScalars.contains {
                (0x0600...0x06ff).contains($0.value)
            }
        let title: String
        if model.isLocalPreview, let raw = Int(volume.volumeId), raw >= 0 {
            let displayNumber = ReaderContentsBookNumber.display(raw: raw, namedZero: localNamedZero)
            let label =
                ReaderContentsBookNumber.untitled(volume.title, raw: raw)
                ? String(localized: "Passages without a book title", table: "ReaderContents", locale: locale)
                : volume.title
            title = displayNumber.map { "\($0.formatted(.number.locale(locale))). \(label)" } ?? label
        } else if model.usesSourceBookLabels, let book = Int(model.sourceBookLabel(volume)) {
            let division = AppLocalization.string(model.sourceDivisionKey, locale: locale)
            let label = "\(division) \(book.formatted(.number.locale(locale)))"
            if model.usesNumericSections {
                title =
                    ReaderVolumeHeaderTitle.sectionTitle(volume: volume, locale: locale) == nil
                    ? label
                    : "\(label): \(name)"
            } else {
                let isNumberOnly = sourceName == volume.volumeId || Int(sourceName) != nil
                title = isNumberOnly ? label : "\(label): \(name)"
            }
        } else if let number, number > 0, ReaderVolumeTitle.volumeNumber(in: sourceName) == nil,
            sourceName != String(number)
        {
            title = "\(number.formatted(.number.locale(locale))). \(name)"
        } else { title = name }
        return HStack {
            Text(title)
                .appFont(.subheadline, weight: isSelected ? .semibold : .regular)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, hasArabicTitle ? .rightToLeft : .leftToRight)
            Text(volume.hadithCount.formatted(.number.locale(locale)))
                .appFont(.caption, monospacedDigits: true)
                .foregroundStyle(outlineSecondary)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.interactive)
            } else if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(outlineSecondary)
            }
        }
    }
}

struct ReaderSettingsSheet: View {
    let onLanguage: (String) -> Void
    var publishedLocales: [String]?
    var reader: ReaderModel?
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var detent: PresentationDetent = .height(480)
    @State private var path: [ReaderPreferencePanel] = {
        #if DEBUG
        switch NativeFinishingFixtureView.readerScreen {
        case "reader-arabic": return [.arabic]
        case "reader-translation": return [.translation]
        case "reader-appearance": return [.appearance]
        default: break
        }
        #endif
        return []
    }()

    private var readingLanguage: Binding<String> {
        Binding(
            get: { reader?.language ?? environment.preferences.preferences.translationLocale },
            set: { code in
                if let reader, reader.isLayeredReading {
                    reader.selectPublishedLanguage(code)
                } else {
                    environment.preferences.setTranslationLocale(code)
                    onLanguage(code)
                }
            })
    }

    var body: some View {
        NavigationStack(path: $path) {
            ReaderQuickSettings(
                unifiedReading: reader?.isLayeredReading == true,
                language: readingLanguage
            )
            .nativeSheetTopEdgeBlur()
            .appNavigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ReaderPreferencePanel.self) { panel in
                Group {
                    if panel == .language {
                        ReaderLanguageAndSourcePicker(
                            selection: readingLanguage, available: publishedLocales, reader: reader)
                    } else if panel == .translation, let reader, reader.isLayeredReading {
                        PublishedReadingSettings(reader: reader)
                    } else {
                        ReaderPreferenceDetail(
                            panel: panel, prefix: "reader", onLanguage: onLanguage,
                            publishedLocales: publishedLocales)
                    }
                }
                .nativeSheetTopEdgeBlur()
                .toolbar { closeControl }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Done")
                    .accessibilityIdentifier("reader.settings.close")
                }
            }
        }
        .tint(palette.interactive)
        .presentationDetents(
            dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(480), .large],
            selection: Binding(
                get: { dynamicTypeSize.isAccessibilitySize ? .large : detent },
                set: { detent = $0 })
        )
        .onChange(of: path, initial: true) { _, next in
            if next.last == .language { detent = .large }
        }
        .presentationDragIndicator(.visible)
        .preferredColorScheme(palette.isDark ? .dark : .light)
    }

    private var closeControl: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Done") { dismiss() }
                .accessibilityIdentifier("reader.settings.close")
        }
    }
}

/// Source and permission citations for a materialized translation.
struct TranslationCitationsSheet: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    let translation: ReaderTranslation

    var body: some View {
        NavigationStack {
            ScrollView { TranslationSourceDetails(translation: translation).padding(Theme.Spacing.lg) }
                .sheetTopEdgeBlur()
                .navigationTitle("Sources")
                .appBarTypography()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
        .presentationBackground { ReaderSheetMaterial() }
    }
}

struct ReaderSourceWebsiteLink: View {
    enum Purpose {
        case edition
        case grade(authority: String, assessment: String)
        case translation
        case legacy
    }

    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    let url: URL
    let purpose: Purpose

    var body: some View {
        Link(destination: url) {
            Group {
                if let host = url.host {
                    Text(verbatim: host)
                } else {
                    Text("Sources")
                }
            }
            .appFont(.footnote)
            .foregroundStyle(palette.interactive)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(verbatim: accessibilityName))
    }

    private var accessibilityName: String {
        let role: String
        switch purpose {
        case .edition:
            role = AppLocalization.string("la2.source", locale: locale)
        case .grade(let authority, let assessment):
            let sources = AppLocalization.string("Sources", locale: locale)
            let assessmentCredit = [authority, assessment].filter { !$0.isEmpty }.joined(separator: ", ")
            role = AppLocalization.format("%@: %@", locale: locale, sources, assessmentCredit)
        case .translation:
            role = AppLocalization.string("Translation source", locale: locale)
        case .legacy:
            role = AppLocalization.string("Original source", locale: locale)
        }
        guard let host = url.host else { return role }
        return AppLocalization.format("%@: %@", locale: locale, role, host)
    }
}

struct TranslationSourceDetails: View {
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(\.openURL) private var openURL
    let translation: ReaderTranslation
    var showsTranslation = true
    var showsReferenceHost = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            if showsTranslation {
                Text(translation.translation).font(.subheadline).foregroundStyle(palette.textPrimary).lineSpacing(5)
            }

            if let reference = translation.sourceReferenceUrl, let url = URL(string: reference) {
                if showsReferenceHost {
                    ReaderSourceWebsiteLink(url: url, purpose: .translation)
                        .accessibilityIdentifier("reader.sourceSheet.translationURL")
                } else {
                    Button {
                        openURL(url)
                    } label: {
                        HStack(spacing: Theme.Spacing.sm) {
                            Image(systemName: "book")
                            Text(verbatim: reference)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .appFont(.footnote)
                        .foregroundStyle(palette.interactive)
                    }
                    .buttonStyle(.plain)
                }
            }

            if translation.source != "official" || !translation.citations.isEmpty {
                Divider().overlay(palette.divider)

                if translation.citations.isEmpty {
                    Text("No external sources were cited for this translation.")
                        .appFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                } else {
                    ForEach(Array(translation.citations.enumerated()), id: \.offset) { index, citation in
                        citationRow(index: index + 1, citation: citation)
                    }
                }
            }

            if translation.source == "gemini_ai" {
            Text(AppLocalization.format("This translation was generated by AI (%@). It is not an authoritative rendering; verify important meanings against a qualified source.", locale: locale, translation.aiModel ?? AppLocalization.string("model unavailable", locale: locale)))
                .appFont(.caption2)
                .foregroundStyle(palette.textSecondary)
                .padding(.top, Theme.Spacing.xs)
                .accessibilityIdentifier("translation.sources.ai")
            } else if translation.source == "official" {
                Text(verbatim: translation.sourceLabel).appFont(.caption2).foregroundStyle(palette.textSecondary)
            } else {
                Text("e3.community_sources_message").appFont(.caption2).foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("translation.sources.community")
            }
        }

    }

    private func citationRow(index: Int, citation: ReaderCitation) -> some View {
        Button {
            if let url = URL(string: citation.url) {
                openURL(url)
            }
        } label: {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                Text(index.formatted(.number.locale(locale)))
                    .appFont(.caption, monospacedDigits: true)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(citation.title ?? citation.url)
                        .appFont(.footnote)
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.leading)
                    if let domain = citation.domain {
                        Text(domain)
                            .appFont(.caption2)
                            .foregroundStyle(palette.interactive)
                    }
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption2)
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.vertical, Theme.Spacing.xs)
        }
        .buttonStyle(.plain)
    }

}

/// Private report path for the currently displayed stored translation.
struct TranslationReportSheet: View {
    @Environment(Clerk.self) private var clerk
    @Environment(\.readerPalette) private var palette
    @Environment(\.readerTheme) private var readerTheme
    @Environment(\.readerLocalAppearance) private var readerLocalAppearance
    @Environment(\.readerSystemDark) private var readerSystemDark
    let referenceDisplay: String
    let sendReport: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var isSubmitting = false
    @State private var wasSubmitted = false
    @State private var errorMessage: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if wasSubmitted {
                    VStack(spacing: Theme.Spacing.md) {
                        Image(systemName: "checkmark.circle")
                            .font(.title2)
                            .foregroundStyle(palette.interactive)
                        Text("Report sent privately")
                            .appFont(.headline)
                            .foregroundStyle(palette.textPrimary)
                        Text("e3.report_saved_detail")
                            .appFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(Theme.Spacing.xxl)
                    .accessibilityIdentifier("report.confirmation")
                } else {
                    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                        Text(referenceDisplay)
                            .appFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                        Text("Describe a meaning, wording, or attribution concern. Reports are private and are not votes or ratings.")
                        .appFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                        TextEditor(text: $reason)
                            .focused($isFocused)
                            .appFont(.body)
                            .foregroundStyle(palette.textPrimary)
                            .scrollContentBackground(.hidden)
                            .padding(Theme.Spacing.sm)
                            .frame(minHeight: 130)
                            .background { ReaderSheetRow() }
                            .clipShape(Theme.Shape.control)
                            .accessibilityIdentifier("report.editor")
                        if let errorMessage {
                            Group {
                                if errorMessage.contains("V2_TRANSLATION_REPORT_SIGN_IN") {
                                    Text("Sign in").accessibilityIdentifier("report.signIn")
                                } else {
                                    RuntimeStatusNotice(source: errorMessage)
                                }
                            }
                            .appFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                        }
                        Button {
                            Task { await submit() }
                        } label: {
                            Text(LocalizedStringKey(isSubmitting ? "Sending…" : "Send private report"))
                                .appFont(.subheadline, weight: .semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, Theme.Spacing.md)
                                .background(canSubmit ? palette.interactive : palette.surfaceElevated)
                                .foregroundStyle(canSubmit ? palette.onInteractive : palette.textSecondary)
                                .clipShape(Theme.Shape.control)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSubmit)
                        .accessibilityIdentifier("report.submit")
                    }
                    .padding(Theme.Spacing.lg)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Report translation")
            .appBarTypography()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(LocalizedStringKey(wasSubmitted ? "Done" : "Cancel")) { dismiss() }
                        .foregroundStyle(palette.interactive)
                }
            }
        }
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: readerTheme, localAppearance: readerLocalAppearance, systemDark: readerSystemDark))
        .presentationBackground { ReaderSheetMaterial() }
        .onAppear { isFocused = true }
        .onChange(of: clerk.user?.id) { _, _ in dismiss() }
    }

    private var canSubmit: Bool {
        !isSubmitting && !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() async {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await sendReport(trimmed)
            isFocused = false
            wasSubmitted = true
        } catch {
            errorMessage = ReaderModels.errorMessage(of: error)
        }
    }
}

// MARK: - English-text search (R6 round 3)

struct ReaderSearchSheet: View {
    @Environment(\.locale) private var locale
    let collectionSlug: String
    let collectionName: String
    var searchesFawazNumbers = false
    var layeredCoverage: (() async -> LayeredReaderSession.SearchCoverage)? = nil
    var meaning: ((String) async -> EnglishSearchResult?)?
    @State private var findingMeaning = false
    private var offersMeaning: Bool {
        guard meaning != nil, let language = locale.language.languageCode?.identifier else { return false }
        return coverage?.meaningLocales.contains(language) == true
    }
    @State private var meaningHit: EnglishSearchResult?
    @State private var meaningTask: Task<Void, Never>?
    let search: (String) async throws -> [EnglishSearchResult]
    let onOpen: (EnglishSearchResult) async -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.readerPalette) private var palette
    @Environment(\.readerTheme) private var readerTheme
    @Environment(\.readerLocalAppearance) private var readerLocalAppearance
    @Environment(\.readerSystemDark) private var readerSystemDark
    @State private var query = ""
    @State private var results: (query: String, rows: [EnglishSearchResult]) = ("", [])
    @State private var isLoading = false
    @State private var didFail = false
    @State private var generation = 0
    @State private var searchPresented = true
    @State private var coverage: LayeredReaderSession.SearchCoverage?
    private var searchesLayered: Bool { layeredCoverage != nil }
    private var hasNoCoverage: Bool { coverage?.hasNoIndexes == true }
    private var searchDeadline: Double? { results.rows.compactMap(\.searchDeadline).min() }
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        ReaderSheetChrome(
            title: "Search",
            subtitle: LibraryEditionGroup.collectionDisplayTitle(for: collectionSlug, original: collectionName),
            palette: palette,

            closeIdentifier: "reader.search.close",
            titleIdentifier: "reader.search.title",
            onClose: { dismiss() }
        ) {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                if let coverage {
                    if !coverage.downloaded.isEmpty { coverageLine("Offline", locales: coverage.downloaded) }
                    if !coverage.online.isEmpty { coverageLine("Online", locales: coverage.online) }
                }
                if offersMeaning && meaningHit == nil && !findingMeaning {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text("Online")
                        Text("By meaning")
                    }
                    .appFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                }
                if hasNoCoverage {
                    QuietEmptyState(
                        title: "Search this collection", message: "Download this collection to search its text.",
                        symbol: "arrow.down.circle"
                    )
                } else if isLoading || (findingMeaning && results.rows.isEmpty) {
                    loadingState
                } else if didFail && meaningHit == nil {
                    failureState
                } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    hintState
                } else if results.rows.isEmpty && meaningHit == nil {
                    emptyState
                } else {
                    resultsList
                }
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.bottom, Theme.Spacing.lg)
            // The content fills all allocated vertical space so the initial
            // and empty states center within the full detent height — no
            // dead blank region below short content.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .preferredColorScheme(
            ReaderPalette.preferredColorScheme(
                for: readerTheme, localAppearance: readerLocalAppearance, systemDark: readerSystemDark)
        )
        .task {
            if let layeredCoverage { coverage = await layeredCoverage() }
        }
        .task(id: searchDeadline) {
            guard let searchDeadline else { return }
            let remaining = max(0.001, searchDeadline / 1000 - Date.now.timeIntervalSince1970)
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            results.rows.removeAll { ($0.searchDeadline ?? .infinity) <= Date.now.timeIntervalSince1970 * 1000 }
            if let layeredCoverage { coverage = await layeredCoverage() }
        }
        .onChange(of: query) { _, _ in scheduleSearch() }
        .searchable(
            text: $query, isPresented: $searchPresented, placement: .navigationBarDrawer(displayMode: .always),
            prompt: searchesLayered
                ? (offersMeaning || coverage?.online.isEmpty == false || coverage?.onlineUnavailable == true
                    ? "Search this collection" : "Search downloaded text")
                : searchesFawazNumbers ? "Find a Fawaz number" : "Search English text"
        )
        .onSubmit(of: .search) {
            scheduleSearch()
            guard let meaning, offersMeaning, !hasNoCoverage else { return }
            findingMeaning = true
            let submitted = query
            meaningTask = Task { @MainActor in
                let response = await meaning(submitted)
                guard !Task.isCancelled, query == submitted else { return }
                findingMeaning = false
                guard let hit = response, let expiry = hit.searchDeadline else { return }
                meaningHit = hit
                do {
                    try await Task.sleep(for: .seconds(max(0, expiry / 1000 - Date.now.timeIntervalSince1970)))
                    meaningHit = nil
                } catch { return }
            }
        }
        .onDisappear {
            searchTask?.cancel()
            meaningTask?.cancel()
        }
    }

    private func coverageLine(_ title: LocalizedStringKey, locales: [String]) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(title)
            Text(locales.map { locale.localizedString(forIdentifier: $0) ?? $0 }.joined(separator: " · "))
        }
        .appFont(.caption)
        .foregroundStyle(palette.textSecondary)
    }

    private func topicCaption(_ result: EnglishSearchResult) -> String? {
        guard let digest = result.arabicSearchDigest else { return nil }
        return ReadingTopics.catalog(for: digest)?.caption(
            id: result.canonicalId, language: locale.language.languageCode?.identifier ?? "en")
    }

    private var resultsList: some View {
        List {
            if !results.rows.isEmpty {
                Section {
                    ForEach(Array(results.rows.enumerated()), id: \.element.id) { index, result in
                        let caption = topicCaption(result)
                        Button {
                            Task { await onOpen(result) }
                        } label: {
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                Text(result.referenceDisplay).appFont(.subheadline, weight: .semibold).foregroundStyle(
                                    palette.textPrimary)
                                if !result.snippet.isEmpty {
                                    Text(
                                        Self.highlightedSnippet(result.snippet, query: results.query, palette: palette)
                                    )
                                    .appFont(.subheadline)
                                    .lineLimit(3)
                                }
                                if let source = result.searchSource {
                                    Text(source).appFont(.caption).foregroundStyle(palette.textSecondary)
                                }
                                if let caption {
                                    Text(verbatim: caption).appFont(.caption).foregroundStyle(palette.textSecondary)
                                }
                            }.padding(.vertical, Theme.Spacing.xs).frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(
                                    Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .accessibilityLabel(
                            Text(
                                verbatim: (searchesFawazNumbers || searchesLayered)
                                    ? [result.referenceDisplay, caption].compactMap { $0 }.joined(separator: ", ")
                                    : AppLocalization.format(
                                        "%1$@, Sunnah.now English text", locale: locale, result.referenceDisplay))
                        )
                        .accessibilityIdentifier("reader.search.result.\(index)")
                    }
                } header: {
                    let count = results.rows.count.formatted(.number.locale(locale))
                    Text(
                        searchesLayered
                            ? count
                            : searchesFawazNumbers
                                ? "Fawaz numbers (\(count))"
                                : AppLocalization.format(
                                    "Sunnah.now English (%@)", locale: locale, count)
                    )
                    .textCase(nil).accessibilityIdentifier("reader.search.section")
                }
            }
            if let hit = meaningHit, !results.rows.contains(where: { $0.canonicalId == hit.canonicalId }) {
                Section {
                    Button {
                        meaningTask?.cancel()
                        meaningHit = nil
                        meaningTask = Task { await onOpen(hit) }
                    } label: {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(hit.referenceDisplay).appFont(.subheadline, weight: .semibold)
                            Text(hit.snippet).appFont(.subheadline).lineLimit(3)
                            if let caption = topicCaption(hit) {
                                Text(verbatim: caption).appFont(.caption).foregroundStyle(palette.textSecondary)
                            }
                            Text(hit.searchSource ?? "").appFont(.caption).foregroundStyle(palette.textSecondary)
                        }
                        .foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("reader.search.meaning")
                } header: {
                    Text("By meaning").textCase(nil)
                }
            }
        }.listStyle(.plain).scrollContentBackground(.hidden).sheetTopEdgeBlur()
    }

    static func highlightedSnippet(_ snippet: String, query: String, palette: ReaderPalette) -> AttributedString {
        var styled = AttributedString(snippet)
        styled.foregroundColor = palette.textSecondary
        let literal = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !literal.isEmpty else { return styled }

        var start = snippet.startIndex
        while let match = snippet.range(
            of: literal, options: [.caseInsensitive, .literal], range: start..<snippet.endIndex)
        {
            start = match.upperBound
            guard let lower = AttributedString.Index(match.lowerBound, within: styled),
                let upper = AttributedString.Index(match.upperBound, within: styled)
            else { continue }
            styled[lower..<upper].foregroundColor = palette.textPrimary
            styled[lower..<upper].backgroundColor = palette.interactiveSoft
            styled[lower..<upper].font = .subheadline.weight(.semibold)
        }
        return styled
    }

    private var loadingState: some View {
        ContentSkeleton(
            kind: .rows,
            label: searchesLayered
                ? "Searching…" : searchesFawazNumbers ? "Searching Fawaz numbers…" : "Searching cached English…"
        )
        .padding(.vertical, Theme.Spacing.md)
        .accessibilityIdentifier("reader.search.loading")
    }

    private var hintState: some View {
        QuietEmptyState(
            title: "Search this collection",
            message: searchesLayered
                ? "Find a word, phrase, or printed number."
                : searchesFawazNumbers
                    ? "Enter a Fawaz passage number." : "Find a word or phrase in the available English text.",
            symbol: "magnifyingglass"
        )
        .accessibilityIdentifier("reader.search.hint")
    }
    private var emptyState: some View {
        QuietEmptyState(
            title: "No results",
            message: searchesFawazNumbers ? "Try another Fawaz number." : "Try another word or a shorter phrase.",
            symbol: "magnifyingglass"
        )
        .accessibilityIdentifier("reader.search.empty")
    }
    private var failureState: some View {
        VStack {
            QuietEmptyState(
                title: "Search is unavailable",
                message: searchesLayered
                    ? "You can keep reading." : "Try again when you are connected. You can keep reading.",
                symbol: "wifi.exclamationmark")
            Button("Try again") { scheduleSearch() }.buttonStyle(.bordered).padding(.bottom, Theme.Spacing.xl)
        }.accessibilityIdentifier("reader.search.error")
    }

    private func scheduleSearch() {
        meaningTask?.cancel()
        meaningHit = nil
        findingMeaning = false
        searchTask?.cancel()
        generation += 1
        let current = generation
        let text = query
        guard !hasNoCoverage, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            isLoading = false
            didFail = false
            results = ("", [])
            return
        }
        isLoading = true
        didFail = false
        searchTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(0.4)) } catch { return }
            guard !Task.isCancelled, current == generation else { return }
            do {
                let rows = try await search(text)
                guard !Task.isCancelled, current == generation else { return }
                results = (text, rows)
            } catch {
                guard !Task.isCancelled, current == generation else { return }
                results = ("", [])
                didFail = true
            }
            isLoading = false
            if let layeredCoverage, didFail || coverage?.onlineUnavailable == true {
                let refreshed = await layeredCoverage()
                guard !Task.isCancelled, current == generation else { return }
                coverage = refreshed
            }
        }
    }
}

// MARK: - Reader Bookmarks & Notes shortcut (R6 round 3)

/// A quiet reader shortcut over the private saved list: segmented
/// Bookmarks/Favorites/Notes tabs with reference + relative-time rows.
/// Tapping a row navigates to the exact hadith; EDIT opens the Saved tab
/// destination. Full folders and filters stay H3 in the Saved tab — this
/// sheet never duplicates them.
struct ReaderSavedShortcutSheet: View {
    @Environment(\.locale) private var locale
    typealias Tab = SavedContentFilter
    let onOpen: (HadithRef) -> Void
    let onEdit: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.readerPalette) private var palette
    @Environment(\.readerTheme) private var readerTheme
    @Environment(\.readerLocalAppearance) private var readerLocalAppearance
    @Environment(\.readerSystemDark) private var readerSystemDark
    @Environment(UserLibraryModel.self) private var library
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var tab: Tab = .bookmarks
    @State private var folderId: String?
    @State private var pendingRemoval: SavedFacetRemoval?
    @State private var pendingRemovalScope: UUID?
    @State private var undoNotice: SavedUndoNotice?

    private var entries: [SavedItemEntry] {
        tab.entries(in: library.savedItems, folderId: folderId)
    }

    var body: some View {
        ReaderSheetChrome(
            title: "Bookmarks & Notes",
            subtitle: "Your private saved reading",
            palette: palette,

            closeIdentifier: "reader.savedShortcut.close",
            titleIdentifier: "reader.savedShortcut.title",
            onClose: { dismiss() },
            leadingActionTitle: "Edit",
            leadingActionIdentifier: "reader.savedShortcut.edit",
            leadingAction: onEdit
        ) {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                let visible = entries
                if !library.folders.isEmpty { folderControl }
                if library.savedItems.isEmpty && library.loadState == .loading {
                    ContentSkeleton(kind: .savedRows, label: "Loading saved items").padding(.top, Theme.Spacing.lg)
                } else if library.savedItems.isEmpty && library.loadState == .failed {
                    VStack(spacing: Theme.Spacing.md) {
                        Text("Saved items could not load").appFont(.subheadline).foregroundStyle(palette.textSecondary)
                        Button("Retry") { library.refresh() }.buttonStyle(.bordered)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if visible.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(visible) { entry in
                                SharedSavedItemRow(
                                    item: entry, folders: library.folders,
                                    folderName: library.folders.first(where: { $0.id == entry.folderId })?.name,
                                    showsFolder: folderId == nil, onOpen: onOpen,
                                    onRemove: { [scope = library.actionScope] in requestRemoval($0, scope: scope) },
                                    onMove: { [scope = library.actionScope] in
                                        if library.isActionCurrent(scope) {
                                            library.assignFolder(hadithId: entry.hadithId, folderId: $0, scope: scope)
                                        }
                                    }, actionScope: library.actionScope, allowsInlineDetails: false)
                            }
                        }
                        .padding(.vertical, Theme.Spacing.xs)
                    }
                    .sheetTopEdgeBlur()
                }
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.bottom, Theme.Spacing.lg)
            // The content fills all allocated vertical space so the empty
            // state centers within the full detent height — no dead blank
            // region below short content.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .safeAreaInset(edge: .bottom) {
            SavedFilterBar(selection: $tab, identifier: "reader.savedShortcut.filter")
                .frame(maxWidth: 340).padding(.horizontal, Theme.Spacing.lg).padding(.vertical, Theme.Spacing.sm)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let notice = undoNotice {
                SavedUndoBanner(notice: notice, onExpire: { undoNotice = nil })
            } else if let deletion = library.lastFolderDeletion {
                SavedUndoBanner(notice: SavedUndoNotice(id: deletion.undoID, message: "Folder \(deletion.name) deleted", undo: library.undoDeleteFolder, deadline: deletion.undoDeadline), onExpire: { library.clearFolderDeletion() })
            }
        }
        .animation(reducedMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: InterfaceMotion.reveal), value: undoNotice?.id)
        .animation(reducedMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: InterfaceMotion.reveal), value: library.lastFolderDeletion?.undoID)
        .onChange(of: library.actionScope) { _, _ in pendingRemoval = nil; pendingRemovalScope = nil; folderId = nil; undoNotice = nil }
        .onChange(of: library.folders) { _, folders in
            if let folderId, !folders.contains(where: { $0.id == folderId }) {
                self.folderId = nil
            }
        }
        .confirmationDialog("Remove saved item?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
            if let removal = pendingRemoval {
            Button("Remove", role: .destructive) { performRemoval(removal); pendingRemoval = nil }
            Button("Remove and don't ask again", role: .destructive) { environment.savedSafety.confirmsRemoval = false; performRemoval(removal); pendingRemoval = nil }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can undo this action for five seconds from the message at the bottom.")
        }
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: readerTheme, localAppearance: readerLocalAppearance, systemDark: readerSystemDark))
    }

    private var folderControl: some View {
        Menu {
            Picker("Folder", selection: $folderId) {
                Text("All folders").tag(String?.none)
                ForEach(library.folders) { folder in Text(folder.name).tag(Optional(folder.id)) }
            }
            if !library.folders.isEmpty {
                Menu("Delete folder") { [scope = library.actionScope] in
                    ForEach(library.folders) { folder in
                        Button(folder.name, role: .destructive) {
                            if folderId == folder.id { folderId = nil }
                            library.deleteFolder(folder, scope: scope)
                        }
                    }
                }
            }
        } label: {
            Label(savedFolderFilterTitle(library.folders.first(where: { $0.id == folderId })?.name, locale: locale), systemImage: "folder")
            .appFont(.subheadline, weight: .medium)
            .padding(.horizontal, Theme.Spacing.lg)
            .frame(minHeight: 44)
            .readerControlSurface(in: Capsule())
        }
        .tint(palette.textPrimary)
    }

    /// Sajda bookmarks-tab rows: a tinted icon, the reference title with
    /// its relative stamp, a chevron, and minimal dividers. Notes keep one
    /// content line so they stay distinguishable.
    private func requestRemoval(_ removal: SavedFacetRemoval, scope: UUID) { if environment.savedSafety.confirmsRemoval { pendingRemovalScope = scope; pendingRemoval = removal } else { performRemoval(removal, scope: scope) } }

    private func performRemoval(_ removal: SavedFacetRemoval, scope: UUID? = nil) {
        guard library.isActionCurrent(scope ?? pendingRemovalScope) else { return }
        switch removal {
        case .bookmark(let item, let ref): if let date = item.bookmarkCreatedAt { if library.removeBookmark(ref, scope: scope ?? pendingRemovalScope ?? library.actionScope) { undoNotice = SavedUndoNotice(message: "Bookmark removed") { library.restoreBookmark(ref, createdAt: date); undoNotice = nil } } }
        case .favorite(let item, let ref): if let date = item.favoriteCreatedAt { if library.removeFavorite(ref, scope: scope ?? pendingRemovalScope ?? library.actionScope) { undoNotice = SavedUndoNotice(message: "Favorite removed") { library.restoreFavorite(ref, createdAt: date); undoNotice = nil } } }
        case .note(let item, let ref): if let content = item.noteContent { if library.deleteNote(ref, scope: scope ?? pendingRemovalScope ?? library.actionScope) { undoNotice = SavedUndoNotice(message: "Note deleted") { library.restoreNote(ref, content: content, createdAt: item.createdAt, updatedAt: item.updatedAt); undoNotice = nil } } }
        }
    }

    private var emptyState: some View {
        SavedEmptyState(
            filter: tab, isFolder: folderId != nil && !library.savedItems.contains { $0.folderId == folderId }
        )
            .accessibilityIdentifier("reader.savedShortcut.empty")
    }

}

// MARK: - Native bookmark placement

struct ReaderBookmarkPlacementDialog: View {
    @Environment(\.locale) private var locale
    let pageFirst: ReaderHadith?
    let positioned: ReaderHadith
    let onChoose: (ReaderHadith) -> Void
    let onCancel: () -> Void
    @State private var presented = false
    @State private var completed = false

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .confirmationDialog("Add bookmark", isPresented: $presented, titleVisibility: .visible) {
                if let target = ReaderBookmarkTarget.resolve(placement: .pageStart, pageFirst: pageFirst, positioned: positioned) {
                    Button("Start of page") { finish { onChoose(target) } }
                }
                Button { finish { onChoose(positioned) } } label: {
                    let title = ReaderSourceLabel.headerText(for: positioned)
                    Text(verbatim: AppLocalization.format("Current hadith %1$@", locale: locale, title))
                }
                Button("Cancel", role: .cancel) { finish(onCancel) }
            }
            .onAppear { presented = true }
            // SwiftUI dismisses its presentation binding before a chosen action.
            // Defer outside-tap cancellation until that action has completed.
            .onChange(of: presented) { _, shown in
                if !shown { Task { @MainActor in await Task.yield(); finish(onCancel) } }
            }
    }
    private func finish(_ action: () -> Void) {
        guard !completed else { return }
        completed = true
        action()
    }

}

func readerWordSpacedText(_ text: String, tracking: Int, wordSpacing: Int) -> Text {
    guard wordSpacing > 0 else { return Text(verbatim: text) }
    var result = AttributedString()
    var run = ""
    for character in text {
        if character == " " || character == "\u{00a0}" || character == "\u{202f}" {
            result.append(AttributedString(run))
            run = ""
            var space = AttributedString(String(character))
            space.kern = Double(tracking + wordSpacing) / 10
            result.append(space)
        } else {
            run.append(character)
        }
    }
    result.append(AttributedString(run))
    return Text(result)
}

enum ReaderJustifiedFont {
    case arabic(ArabicFont)
    case translation(TranslationFont)
}

private final class ReaderJustifiedLabel: UILabel {
    var alignsFinalLineRight = false

    override func drawText(in rect: CGRect) {
        guard alignsFinalLineRight, let attributedText else { super.drawText(in: rect); return }
        // UILabel leaves the last line of a justified RTL paragraph at the left edge.
        let storage = NSTextStorage(attributedString: attributedText)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: rect.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = numberOfLines
        container.lineBreakMode = lineBreakMode
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let glyphs = layout.glyphRange(for: container)
        let source = attributedText.string as NSString
        layout.enumerateLineFragments(forGlyphRange: glyphs) { line, used, _, range, _ in
            let characters = layout.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            let end = NSMaxRange(characters)
            let paragraphEnd = end == source.length || (end > 0 && Unicode.Scalar(source.character(at: end - 1)).map { CharacterSet.newlines.contains($0) } == true)
            let finalVisibleLine = NSMaxRange(range) == NSMaxRange(glyphs)
            let shift = paragraphEnd || finalVisibleLine ? max(0, line.maxX - used.maxX) : 0
            layout.drawGlyphs(forGlyphRange: range, at: CGPoint(x: rect.minX + shift, y: rect.minY))
        }
    }
}

struct ReaderJustifiedText: UIViewRepresentable {
    let text: String
    let font: ReaderJustifiedFont
    let size: CGFloat
    let bold: Bool
    let lineSpacing: CGFloat
    let tracking: Int
    let wordSpacing: Int
    let color: Color
    let rightToLeft: Bool
    var maxLines = 0

    func makeUIView(context: Context) -> UILabel {
        let label = ReaderJustifiedLabel()
        label.numberOfLines = 0
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        label.numberOfLines = maxLines
        label.semanticContentAttribute = rightToLeft ? .forceRightToLeft : .forceLeftToRight
        (label as? ReaderJustifiedLabel)?.alignsFinalLineRight = rightToLeft
        let face: UIFont
        switch font {
        case .translation(.system): face = .systemFont(ofSize: size)
        case .translation(.literata): face = UIFont(name: "Literata-Regular", size: size) ?? .systemFont(ofSize: size)
        case .translation(.notoSans): face = UIFont(name: "NotoSans-Regular", size: size) ?? .systemFont(ofSize: size)
        case .translation(.systemSerif):
            let system = UIFont.systemFont(ofSize: size)
            face = UIFont(descriptor: system.fontDescriptor.withDesign(.serif) ?? system.fontDescriptor, size: size)
        case .translation(.monospace): face = .monospacedSystemFont(ofSize: size, weight: .regular)
        case .arabic(.system): face = .systemFont(ofSize: size, weight: .regular)
        case .arabic(.amiri):
            face = UIFont(name: "Amiri-Regular", size: size) ?? .systemFont(ofSize: size, weight: .regular)
        case .arabic(.scheherazadeNew):
            face = UIFont(name: "ScheherazadeNew-Regular", size: size) ?? .systemFont(ofSize: size, weight: .regular)
        case .arabic(.notoNaskhArabic):
            face = UIFont(name: "NotoNaskhArabic-Regular", size: size) ?? .systemFont(ofSize: size, weight: .regular)
        }
        let selectedFont = bold ? UIFont(descriptor: face.fontDescriptor.withSymbolicTraits(.traitBold) ?? face.fontDescriptor, size: size) : face
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .justified
        paragraph.baseWritingDirection = rightToLeft ? .rightToLeft : .leftToRight
        paragraph.lineSpacing = lineSpacing
        let attributed = NSMutableAttributedString(string: text, attributes: [
            .font: selectedFont, .foregroundColor: UIColor(color), .paragraphStyle: paragraph,
        ])
        if tracking != 0 {
            attributed.addAttribute(.kern, value: CGFloat(tracking) / 10, range: NSRange(location: 0, length: attributed.length))
        }
        if wordSpacing > 0 {
            let source = text as NSString
            for index in 0..<source.length where [0x20, 0xa0, 0x202f].contains(Int(source.character(at: index))) {
                attributed.addAttribute(.kern, value: CGFloat(tracking + wordSpacing) / 10, range: NSRange(location: index, length: 1))
            }
        }
        label.attributedText = attributed
        label.accessibilityLabel = text
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        return uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }
}

struct ReaderStoredTranslationView: View {
    let text: String
    let translation: ReaderTranslation?
    let palette: ReaderPalette
    var fontSize: Double = 16
    var font: TranslationFont = .system
    var bold = false
    var spacing = 0
    var margin = 0
    var tracking = 0
    var wordSpacing = 0
    var justified = false
    var ink: ReaderInkText.Request? = nil
    @ScaledMetric(relativeTo: .body) private var textScale = 1.0
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var revealed = false

    var body: some View {
        let shapingFont = font.shapingFont(for: text)
        let face = Theme.translation(fontSize * textScale, shapingFont)
        VStack(spacing: Theme.Spacing.sm) {
            Group {
                if justified {
                    ReaderJustifiedText(text: text, font: .translation(shapingFont), size: fontSize * textScale, bold: bold, lineSpacing: 7 * (1 + CGFloat(spacing) / 100), tracking: tracking, wordSpacing: wordSpacing, color: palette.textPrimary.opacity(0.92), rightToLeft: layoutDirection == .rightToLeft)
                        .opacity(ink?.requested == true && ink?.active == true && !reduceMotion && scenePhase == .active && !revealed ? 0 : 1)
                        .onAppear {
                            guard let ink else { return }
                            ink.consume()
                            if ink.requested && ink.active && !reduceMotion && scenePhase == .active {
                                withAnimation(.easeOut(duration: 0.34)) { revealed = true }
                            } else { revealed = true }
                        }
                } else if let ink { ReaderInkText(text: text, request: ink, tracking: tracking, wordSpacing: wordSpacing) }
                else { readerWordSpacedText(text, tracking: tracking, wordSpacing: wordSpacing) }
            }
            .font(bold ? face.bold() : face)
            .lineSpacing(7 * (1 + Double(spacing) / 100))
            .tracking(Double(tracking) / 10)
            .multilineTextAlignment(.leading).foregroundStyle(palette.textPrimary.opacity(0.92))
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, CGFloat(margin))
            .accessibilityIdentifier(translation?.source == "gemini_ai" ? "reader.aiTranslation" : "reader.translation")
        }
    }
}

struct ReaderInkText: View {
    fileprivate static let duration = 0.42
    struct Request {
        let requested: Bool
        let active: Bool
        let consume: () -> Void
    }

    private let text: String
    private let request: Request
    private let tracking: Int
    private let wordSpacing: Int
    @State private var phrases: [String]?
    @State private var time: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    init(text: String, request: Request, tracking: Int = 0, wordSpacing: Int = 0) {
        self.text = text
        self.request = request
        self.tracking = tracking
        self.wordSpacing = wordSpacing
        let words = request.requested ? text.split(whereSeparator: \.isWhitespace).count : 0
        _phrases = State(initialValue: request.requested ? Self.phrases(in: text, target: max(6, (words + 8) / 9)) : nil)
        _time = State(initialValue: request.requested ? 0 : Self.duration)
    }

    var body: some View {
        let enabled = request.active && !reduceMotion && scenePhase == .active
        let elapsed = enabled ? time : Self.duration
        Group {
            if let phrases, #available(iOS 18, *) {
                phrases.enumerated().reduce(Text(verbatim: "")) { result, phrase in
                    result + readerWordSpacedText(phrase.element, tracking: tracking, wordSpacing: wordSpacing).customAttribute(InkPhrase(index: phrase.offset))
                }
                .textRenderer(InkRenderer(time: elapsed, phraseCount: phrases.count))
            } else if phrases != nil {
                let remaining = pow(1 - min(1, elapsed / 0.24), 3)
                readerWordSpacedText(text, tracking: tracking, wordSpacing: wordSpacing)
                    .opacity(1 - remaining)
                    .blur(radius: 2 * remaining)
                    .offset(y: 4 * remaining)
            } else {
                readerWordSpacedText(text, tracking: tracking, wordSpacing: wordSpacing)
            }
        }
        .accessibilityLabel(Text(verbatim: text))
        .onAppear {
            request.consume()
            guard time == 0 else { return }
            if !enabled { time = Self.duration }
            else if #available(iOS 18, *) {
                withAnimation(.linear(duration: Self.duration)) { time = Self.duration }
            } else {
                withAnimation(.easeOut(duration: 0.24)) { time = Self.duration }
            }
        }
    }

    private static func phrases(in text: String, target: Int) -> [String] {
        var phrases: [String] = []
        var start = text.startIndex
        var words = 0
        var previous: Character?
        for index in text.indices {
            let character = text[index]
            if character.isWhitespace, let previous, !previous.isWhitespace {
                words += 1
                if words >= target || (words >= target / 2 && ".!?،؛؟,;".contains(previous)) {
                    phrases.append(String(text[start..<index]))
                    start = index
                    words = 0
                }
            }
            previous = character
        }
        if start < text.endIndex { phrases.append(String(text[start...])) }
        return phrases
    }
}

@available(iOS 18, *)
private struct InkPhrase: TextAttribute {
    let index: Int
}

@available(iOS 18, *)
private struct InkRenderer: TextRenderer {
    var time: Double
    let phraseCount: Int

    var animatableData: Double {
        get { time }
        set { time = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let lastGroup = max(1, phraseCount > 0 ? phraseCount - 1 : layout.count - 1)
        let step = min(0.032, 0.18 / Double(lastGroup))
        for (lineIndex, line) in layout.enumerated() {
            if time >= ReaderInkText.duration {
                context.draw(line)
                continue
            }
            for run in line {
                let index = phraseCount > 0 ? run[InkPhrase.self]?.index ?? lineIndex : lineIndex
                let progress = min(1, (time - Double(index) * step) / 0.24)
                guard progress > 0 else { continue }
                if progress >= 1 {
                    context.draw(run)
                    continue
                }
                let remaining = pow(1 - progress, 3)
                var ink = context
                ink.opacity *= 1 - remaining
                ink.translateBy(x: 0, y: 4 * remaining)
                ink.addFilter(.blur(radius: 2 * remaining))
                ink.draw(run)
            }
        }
    }
}
