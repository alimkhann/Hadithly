import SwiftUI

/// One private Saved list. A row may carry every saved meaning without being repeated.
struct SavedView: View {
    let readerEntry: ReaderEntryPresentation

    private typealias Filter = SavedContentFilter
    @Environment(UserLibraryModel.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(AppEnvironment.self) private var environment
    @State private var filter: Filter = .all
    @State private var folderId: String?
    @State private var newFolderName = ""
    @State private var showNewFolder = false
    @State private var newFolderScope: UUID?
    @State private var pendingRemoval: SavedFacetRemoval?
    @State private var pendingRemovalScope: UUID?
    @State private var undoNotice: SavedUndoNotice?

#if DEBUG
    private var previewState: UserLibraryModel.LoadState?
    init(readerEntry: ReaderEntryPresentation, previewState: UserLibraryModel.LoadState? = nil) {
        self.readerEntry = readerEntry
        self.previewState = previewState
    }
#endif

    private var currentLoadState: UserLibraryModel.LoadState {
        if AppMode.isPrivatePreview { return .ready }
#if DEBUG
        if let previewState { return previewState }
#endif
        return library.loadState
    }

    private var items: [SavedItemEntry] {
#if DEBUG
        if previewState != nil { return [] }
#endif
        return library.savedItems.filter { item in
            let facet = switch filter { case .all: true; case .bookmarks: item.bookmarkCreatedAt != nil; case .favorites: item.favoriteCreatedAt != nil; case .notes: item.noteContent != nil }
            return facet && (folderId == nil || item.folderId == folderId)
        }.sorted { $0.sortDate > $1.sortDate }
    }

    var body: some View {
        VStack(spacing: TabHeading.contentGap) {
            if items.isEmpty {
                savedTitle
                    .padding(.top, TabHeading.topInset)
                if !library.folders.isEmpty { folders }
                if library.savedItems.isEmpty && currentLoadState == .loading {
                    ContentSkeleton(kind: .rows, label: "Loading saved items")
                        .padding(.top, Theme.Spacing.lg)
                    Spacer()
                } else if library.savedItems.isEmpty && currentLoadState == .failed {
                    ContentUnavailableView {
                        Label("Saved items could not load", systemImage: "wifi.exclamationmark")
                    } actions: {
                        Button("Try again") { library.refresh() }
                    }
                } else {
                    SavedEmptyState(filter: filter, isFolder: folderId != nil)
                }
            } else {
                List {
                    savedTitle
                        .padding(.bottom, TabHeading.contentGap)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    if !library.folders.isEmpty {
                        folders.listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.clear)
                    }
                    ForEach(items) { item in
                        if item.hadith != nil {
                            SharedSavedItemRow(
                                item: item,
                                folders: library.folders,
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
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(
                                EdgeInsets(top: Theme.Spacing.sm, leading: 0, bottom: Theme.Spacing.sm, trailing: 0))
                        }
                    }
                }
                .listStyle(.plain)
                .contentMargins(.top, TabHeading.topInset, for: .scrollContent)
                .scrollContentBackground(.hidden)
            }
        }
        .safeAreaInset(edge: .bottom) {
            SavedFilterBar(selection: $filter).padding(.vertical, Theme.Spacing.sm)
        }
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.reveal), value: currentLoadState)
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.quick), value: filter)
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.quick), value: folderId)
        .task {
#if DEBUG
            if previewState != nil { return }
#endif
            library.refresh()
        }
        .padding(.horizontal).appTabTitle("Saved")
        .background(Theme.background.ignoresSafeArea())
        .onChange(of: library.actionScope) { _, _ in
            pendingRemoval = nil; pendingRemovalScope = nil; undoNotice = nil
            showNewFolder = false; newFolderName = ""; newFolderScope = nil; folderId = nil
        }
        .overlay(alignment: .topTrailing) {
            if !AppMode.isPrivatePreview {
                newFolderButton
                    .padding(.top, TabHeading.topInset)
                    .padding(.trailing, Theme.Spacing.lg)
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
            Button("Create") { if let scope = newFolderScope { library.createFolder(name: newFolderName, scope: scope) }; newFolderName = "" }
        } message: { Text("Folders are private and can contain saved hadiths.") }
    }

    private var savedTitle: some View {
        TabHeading("Saved")
            .padding(.trailing, 60)
    }

    private var newFolderButton: some View {
        Button {
            newFolderScope = library.actionScope
            showNewFolder = true
        } label: {
            Image(systemName: "folder.badge.plus")
                .font(Theme.Typography.actionSymbol)
                .dynamicTypeSize(.large)
                .frame(width: 44, height: 44)
                .readerControlSurface(in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Create saved folder")
        .accessibilityIdentifier("saved.newFolder")
    }

    private var folders: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                Button("All folders") { folderId = nil }
                    .buttonStyle(.bordered)
                    .tint(folderId == nil ? Theme.accent : Theme.textSecondary)
                ForEach(library.folders) { folder in
                    Button { folderId = folder.id } label: {
                        Label(folder.name, systemImage: "folder")
                    }
                    .buttonStyle(.bordered)
                    .tint(folderId == folder.id ? Theme.accent : Theme.textSecondary)
                    .contextMenu { [scope = library.actionScope] in
                        Button("Delete folder", role: .destructive) {
                            if folderId == folder.id { folderId = nil }
                            library.deleteFolder(folder, scope: scope)
                        }
                    }
                    .accessibilityAction(named: "Delete folder") { [scope = library.actionScope] in
                        if folderId == folder.id { folderId = nil }
                        library.deleteFolder(folder, scope: scope)
                    }
                    .accessibilityHint("Opens this folder. Long press for folder actions.")
                }
            }
        }.accessibilityLabel("Saved folders")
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
