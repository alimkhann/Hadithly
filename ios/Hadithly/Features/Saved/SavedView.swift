import SwiftUI

struct SavedView: View {
    let readerEntry: ReaderEntryPresentation
    var openLibrary: (() -> Void)?
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    private typealias Filter = SavedContentFilter
    @Environment(UserLibraryModel.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(AppEnvironment.self) private var environment
    @State private var filter: Filter = .all
    @State private var order: SavedOrder = .recent
    @Environment(\.locale) private var locale
    @State private var folderId: String?
    @State private var newFolderName = ""
    @State private var showNewFolder = false
    @State private var newFolderScope: UUID?
    @State private var pendingRemoval: SavedFacetRemoval?
    @State private var pendingRemovalScope: UUID?
    @State private var undoNotice: SavedUndoNotice?

#if DEBUG
    private var previewState: UserLibraryModel.LoadState?
    init(
        readerEntry: ReaderEntryPresentation, previewState: UserLibraryModel.LoadState? = nil,
        openLibrary: (() -> Void)? = nil
    ) {
        self.readerEntry = readerEntry
        self.previewState = previewState
        self.openLibrary = openLibrary
    }
#endif

    private var currentLoadState: UserLibraryModel.LoadState {
        if AppMode.isPrivatePreview { return .ready }
#if DEBUG
        if let previewState { return previewState }
#endif
        return library.loadState
    }

    private var sourceItems: [SavedItemEntry] {
#if DEBUG
        if previewState != nil { return [] }
#endif
        return library.savedItems
    }

    private var items: [SavedItemEntry] {
        filter.entries(in: sourceItems, folderId: folderId)
    }

    var body: some View {
        let visible = order.rows(items, locale: locale)
        GeometryReader { viewport in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    savedTitle
                        .padding(.bottom, Theme.Spacing.xs)
                    if !library.folders.isEmpty { folders }
                    if visible.isEmpty {
                        emptyContent
                            .frame(
                                minHeight: max(0, viewport.size.height * (library.folders.isEmpty ? 0.74 : 0.50)),
                                alignment: sourceItems.isEmpty && currentLoadState == .loading ? .top : .center)
                    }
                    ForEach(visible) { row in
                        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                            if let heading = row.heading {
                                Text(verbatim: heading)
                                    .appFont(.headline)
                                    .foregroundStyle(palette.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, Theme.Spacing.sm)
                                    .accessibilityAddTraits(.isHeader)
                                    .accessibilityIdentifier("saved.collectionHeading")
                            }
                            savedRow(row.item)
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, TabHeading.topInset)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .task {
#if DEBUG
            if previewState != nil { return }
#endif
            library.refresh()
        }
        .appTabTitle("Saved")
        .scenicHeader(.saved)
        .onChange(of: library.actionScope) { _, _ in
            order = .recent
            pendingRemoval = nil; pendingRemovalScope = nil; undoNotice = nil
            showNewFolder = false; newFolderName = ""; newFolderScope = nil; folderId = nil
        }
        .onChange(of: library.folders) { _, folders in
            if let folderId, !folders.contains(where: { $0.id == folderId }) {
                self.folderId = nil
            }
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
        .confirmationDialog("Remove saved item?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
            if let removal = pendingRemoval {
            Button("Remove", role: .destructive) { performRemoval(removal); pendingRemoval = nil }
            Button("Remove and don't ask again", role: .destructive) { environment.savedSafety.confirmsRemoval = false; performRemoval(removal); pendingRemoval = nil }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("You can undo this action for five seconds from the message at the bottom.") }
        .alert("New folder", isPresented: $showNewFolder) {
            TextField("Folder name", text: $newFolderName)
            Button("Cancel", role: .cancel) { newFolderName = "" }
            Button("Create") {
                if let scope = newFolderScope { library.createFolder(name: newFolderName, scope: scope) }
                newFolderName = ""
            }
            .disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: { Text("Folders are private and can contain saved hadiths.") }
    }

    private var savedTitle: some View {
        HStack(spacing: Theme.Spacing.sm) {
            TabHeading("Saved")
            ReaderGlassGroup {
                HStack(spacing: Theme.Spacing.sm) {
                    Menu {
                        Section("Show") {
                            Picker("Show", selection: $filter) {
                                ForEach(Filter.allCases) { option in
                                    Label(LocalizedStringKey(option.title), systemImage: option.symbol).tag(option)
                                }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                        }
                        Section("Order") {
                            Picker("Order", selection: $order) {
                                Label("Recent", systemImage: "clock").tag(SavedOrder.recent)
                                Label("By collection", systemImage: "books.vertical").tag(SavedOrder.collection)
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                        }
                    } label: {
                        Image(systemName: filter == .all ? "line.3.horizontal.decrease" : filter.symbol)
                            .font(Theme.Typography.actionSymbol)
                            .dynamicTypeSize(.large)
                            .frame(width: 44, height: 44)
                            .readerControlSurface(in: Circle())
                            .contentShape(Circle())
                    }
                    .accessibilityLabel("Saved filter")
                    .accessibilityValue(
                        Text(LocalizedStringKey(filter.title)) + Text(verbatim: ", ")
                            + (order == .recent ? Text("Recent") : Text("By collection"))
                    )
                    .accessibilityIdentifier("saved.filter")
                    if !AppMode.isPrivatePreview {
                        Button {
                            newFolderScope = library.actionScope
                            showNewFolder = true
                        } label: {
                            Image(systemName: "folder.badge.plus")
                                .font(Theme.Typography.actionSymbol)
                                .dynamicTypeSize(.large)
                                .frame(width: 44, height: 44)
                                .readerControlSurface(in: Circle())
                                .contentShape(Circle())
                        }
                        .accessibilityLabel("Create saved folder")
                        .accessibilityIdentifier("saved.newFolder")
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.textPrimary)
            }
        }
    }

    @ViewBuilder
    private var emptyContent: some View {
        if sourceItems.isEmpty && currentLoadState == .loading {
            ContentSkeleton(kind: .savedRows, label: "Loading saved items")
                .padding(.top, Theme.Spacing.lg)
        } else if sourceItems.isEmpty && currentLoadState == .failed {
            ContentUnavailableView {
                Label("Saved items could not load", systemImage: "wifi.exclamationmark")
            } actions: {
                Button("Try again") { library.refresh() }
            }
        } else {
            let emptyFolder = folderId != nil && !sourceItems.contains { $0.folderId == folderId }
            VStack(spacing: Theme.Spacing.lg) {
                if !emptyFolder && filter == .all && !typeSize.isAccessibilitySize {
                    HStack(alignment: .bottom, spacing: Theme.Spacing.sm) {
                        ForEach([2, 1, 4], id: \.self) { position in
                            CollectionCover(position: position)
                                .frame(height: position == 1 ? 112 : 88)
                        }
                    }
                    .accessibilityHidden(true)
                    .padding(.bottom, Theme.Spacing.xs)
                } else {
                    Image(systemName: emptyFolder ? "folder" : filter.symbol)
                        .font(.largeTitle)
                        .accessibilityHidden(true)
                }
                VStack(spacing: Theme.Spacing.sm) {
                    Text(LocalizedStringKey(emptyFolder ? "This folder is empty" : filter.emptyTitle))
                        .appFont(.title2, weight: .bold)
                    Text(
                        LocalizedStringKey(
                            emptyFolder
                                ? "Move saved hadiths into this folder from their menu." : filter.emptyMessage)
                    )
                    .appFont(.subheadline)
                    .foregroundStyle(palette.textPrimary.opacity(0.84))
                    .lineSpacing(3)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                if emptyFolder || filter != .all {
                    Button {
                        if emptyFolder { folderId = nil }
                        filter = .all
                    } label: {
                        Label(LocalizedStringKey(emptyFolder ? "All folders" : "All"), systemImage: "square.stack")
                            .padding(.horizontal, Theme.Spacing.lg)
                            .frame(minHeight: 44)
                            .readerControlSurface(in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else if let openLibrary {
                    Button(action: openLibrary) {
                        Label("Library", systemImage: "books.vertical")
                            .appFont(.headline)
                            .padding(.horizontal, Theme.Spacing.lg)
                            .frame(minHeight: 44)
                            .readerControlSurface(in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("saved.openLibrary")
                }
            }
            .foregroundStyle(palette.textPrimary)
            .padding(Theme.Spacing.xl)
            .frame(maxWidth: 360)
            .background { DashboardGlass() }
            .frame(maxWidth: .infinity)
        }
    }

    private func savedRow(_ item: SavedItemEntry) -> some View {
        SharedSavedItemRow(
            item: item, folders: library.folders,
            folderName: library.folders.first(where: { $0.id == item.folderId })?.name,
            showsFolder: folderId == nil,
            onOpen: { open($0, entrySource: .saved(item.hadithId)) },
            onRemove: { [scope = library.actionScope] in requestRemoval($0, scope: scope) },
            onMove: { [scope = library.actionScope] in
                if library.isActionCurrent(scope) {
                    library.assignFolder(hadithId: item.hadithId, folderId: $0, scope: scope)
                }
            },
            onSuggestTranslation: { open($0, entrySource: nil) }
        )
        .readerEntrySource(.saved(item.hadithId), in: readerEntry.namespace)
    }

    private var folders: some View {
        let counts = sourceItems.reduce(into: [String: Int]()) { result, item in
            if let id = item.folderId, item.hadith != nil { result[id, default: 0] += 1 }
        }
        return ScrollView(.horizontal) {
            LazyHStack(spacing: Theme.Spacing.md) {
                folderButton(id: nil, name: Text("All folders"), count: sourceItems.count)
                ForEach(library.folders) { folder in
                    folderButton(id: folder.id, name: Text(verbatim: folder.name), count: counts[folder.id, default: 0])
                        .contextMenu { [scope = library.actionScope] in
                            Button("Delete folder", role: .destructive) { delete(folder, scope: scope) }
                        }
                        .accessibilityAction(named: "Delete folder") { [scope = library.actionScope] in
                            delete(folder, scope: scope)
                        }
                        .accessibilityHint("Opens this folder. Long press for folder actions.")
                }
            }
            .scrollTargetLayout()
            .padding(.vertical, Theme.Spacing.xs)
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, Theme.Spacing.lg, for: .scrollContent)
        .padding(.horizontal, -Theme.Spacing.lg)
        .accessibilityLabel("Saved folders")
    }

    private func folderButton(id: String?, name: Text, count: Int) -> some View {
        let selected = id == folderId
        return Button {
            folderId = selected ? nil : id
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack {
                    Image(systemName: id == nil ? "tray.full" : selected ? "folder.fill" : "folder")
                        .font(.title3)
                    Spacer(minLength: Theme.Spacing.md)
                    Text(count, format: .number)
                        .appFont(.subheadline, monospacedDigits: true)
                }
                name.appFont(.subheadline, weight: .semibold).lineLimit(1)
            }
            .padding(Theme.Spacing.lg)
            .frame(width: typeSize.isAccessibilitySize ? 220 : 144, alignment: .leading)
            .foregroundStyle(palette.textPrimary)
            .background { DashboardGlass() }
            .overlay {
                Theme.Shape.panel.strokeBorder(palette.interactive.opacity(selected ? 0.9 : 0), lineWidth: 1.5)
                    .animation(reducedMotion ? nil : .easeOut(duration: InterfaceMotion.quick), value: selected)
            }
            .contentShape(Theme.Shape.panel)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(Text(count, format: .number))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func delete(_ folder: SavedFolder, scope: UUID) {
        guard library.isActionCurrent(scope) else { return }
        if folderId == folder.id { folderId = nil }
        library.deleteFolder(folder, scope: scope)
    }

    private func open(_ ref: HadithRef, entrySource: ReaderEntrySource?) {
        readerEntry.open(.saved(ref, origin: entrySource))
    }

    private func requestRemoval(_ removal: SavedFacetRemoval, scope: UUID) {
        if environment.savedSafety.confirmsRemoval { pendingRemovalScope = scope; pendingRemoval = removal } else { performRemoval(removal, scope: scope) }
    }

    private func performRemoval(_ removal: SavedFacetRemoval, scope: UUID? = nil) {
        guard library.isActionCurrent(scope ?? pendingRemovalScope) else { return }
        switch removal {
        case .bookmark(let item, let ref):
            guard let createdAt = item.bookmarkCreatedAt else { return }
            guard library.removeBookmark(ref, scope: scope ?? pendingRemovalScope ?? library.actionScope) else { return }
            undoNotice = SavedUndoNotice(message: "Bookmark removed") { library.restoreBookmark(ref, createdAt: createdAt); undoNotice = nil }
        case .favorite(let item, let ref):
            guard let createdAt = item.favoriteCreatedAt else { return }
            guard library.removeFavorite(ref, scope: scope ?? pendingRemovalScope ?? library.actionScope) else { return }
            undoNotice = SavedUndoNotice(message: "Favorite removed") { library.restoreFavorite(ref, createdAt: createdAt); undoNotice = nil }
        case .note(let item, let ref):
            guard let content = item.noteContent else { return }
            guard library.deleteNote(ref, scope: scope ?? pendingRemovalScope ?? library.actionScope) else { return }
            undoNotice = SavedUndoNotice(message: "Note deleted") { library.restoreNote(ref, content: content, createdAt: item.createdAt, updatedAt: item.updatedAt); undoNotice = nil }
        }
    }
}
