import SwiftUI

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
                        "Copy the .fawazpreview file into Hadithly Preview under On My iPhone or On My iPad in Files, then select it below."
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
