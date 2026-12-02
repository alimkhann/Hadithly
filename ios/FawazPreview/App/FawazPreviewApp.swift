import CoreText
import SwiftUI

#if !DEBUG
#error("Fawaz Preview is an owner-private Debug app.")
#endif

@main
struct FawazPreviewApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var store = FawazStore()

    init() {
        if let font = Bundle.main.url(forResource: "Amiri-Regular", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
        }
    }

    var body: some Scene {
        WindowGroup {
            FawazLibrary(store: store)
                .overlay {
                    if phase != .active {
                        Rectangle().fill(.background).ignoresSafeArea()
                            .overlay { Text("Fawaz Preview") }
                            .accessibilityHidden(true)
                    }
                }
        }
    }
}

struct FawazLibrary: View {
    let store: FawazStore
    @State private var catalog: FawazCatalog?
    @State private var loading = true
    @State private var folderReady = false
    @State private var reopeningFailed = false
    @State private var showingImport = false
    @State private var confirmingRemoval = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    ProgressView("Opening preview…")
                } else if !folderReady {
                    ContentUnavailableView {
                        Label("Local folder unavailable", systemImage: "folder.badge.questionmark")
                    } description: {
                        Text("Retry to prepare the private Files folder.")
                    } actions: {
                        Button("Retry") { Task { await openCatalog() } }
                    }
                } else if let catalog {
                    library(catalog)
                } else {
                    ContentUnavailableView {
                        Label("Import the Fawaz catalog", systemImage: "books.vertical")
                    } description: {
                        Text("For private development reading on this device.")
                    } actions: {
                        Button("Import from Files") { showingImport = true }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("fawaz.import")
                        if reopeningFailed {
                            Button("Remove imported copy", role: .destructive) { confirmingRemoval = true }
                        }
                    }
                }
            }
            .navigationTitle("Fawaz Preview")
            .sheet(isPresented: $showingImport) {
                FawazImportView(store: store) {
                    catalog = $0
                    reopeningFailed = false
                }
            }
            .confirmationDialog(
                "Remove the imported catalog?", isPresented: $confirmingRemoval, titleVisibility: .visible
            ) {
                Button("Remove imported copy", role: .destructive) {
                    Task {
                        do {
                            try await store.remove()
                            catalog = nil
                            reopeningFailed = false
                        } catch {
                            errorMessage = "The imported copy could not be removed."
                        }
                    }
                }
            } message: {
                Text("You can import your original file again from Files.")
            }
            .alert(
                "Fawaz Preview",
                isPresented: Binding(
                    get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .task { await openCatalog() }
        }
    }

    private func openCatalog() async {
        loading = true
        defer { loading = false }
        do {
            try await store.prepareIncomingFolder()
            folderReady = true
        } catch {
            folderReady = false
            return
        }
        do {
            catalog = try await store.catalog()
        } catch {
            reopeningFailed = true
            errorMessage = "The imported catalog could not be opened. Import a fresh copy from Files."
        }
    }

    private func library(_ catalog: FawazCatalog) -> some View {
        List {
            Section {
                ForEach(catalog.collections) { collection in
                    NavigationLink {
                        FawazCollectionView(collection: collection, store: store)
                    } label: {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(verbatim: collection.title)
                            Text("\(collection.editions.count) editions")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("fawaz.collection.\(collection.id)")
                }
            } header: {
                Text(
                    "\(catalog.collections.count) collections · \(catalog.editionCount) editions · \(catalog.languageCount) languages"
                )
                .accessibilityIdentifier("fawaz.catalog.counts")
            }
            Text("Fawaz snapshot \(String(catalog.revision.prefix(8))). Private development preview.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Manage catalog", systemImage: "ellipsis.circle") {
                    Button("Import from Files", systemImage: "square.and.arrow.down") { showingImport = true }
                    Button("Remove imported copy", systemImage: "trash", role: .destructive) {
                        confirmingRemoval = true
                    }
                }
                .accessibilityIdentifier("fawaz.manage")
            }
        }
    }
}

struct FawazImportView: View {
    let store: FawazStore
    let onImport: (FawazCatalog) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var files: [URL] = []
    @State private var importing = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(
                        "Copy the .fawazpreview file into Fawaz Preview under On My iPhone or On My iPad in Files, then select it below."
                    )
                    .foregroundStyle(.secondary)
                    if importing {
                        ProgressView("Checking the local file…")
                    } else if files.isEmpty {
                        Text("No preview files found")
                    } else {
                        ForEach(files, id: \.self) { file in
                            Button(file.lastPathComponent) { importFile(file.lastPathComponent) }
                                .accessibilityIdentifier("fawaz.file.\(file.lastPathComponent)")
                        }
                    }
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.circle")
                            .accessibilityIdentifier("fawaz.import.error")
                    }
                }
            }
            .navigationTitle("Import from Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(importing)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        Task { await refresh() }
                    }
                    .disabled(importing)
                }
            }
            .interactiveDismissDisabled(importing)
            .task(id: phase) {
                if phase == .active { await refresh() }
            }
        }
    }

    private func refresh() async {
        do {
            files = try await store.incomingFiles()
        } catch {
            errorMessage = "The local Files folder could not be opened."
        }
    }

    private func importFile(_ filename: String) {
        importing = true
        errorMessage = nil
        Task {
            defer { importing = false }
            do {
                onImport(try await store.importFile(filename))
                dismiss()
            } catch let error as FawazFileError {
                errorMessage = error.localizedDescription
            } catch {
                errorMessage = "The file could not be imported. Check that it is fully copied and there is free space."
            }
        }
    }
}
