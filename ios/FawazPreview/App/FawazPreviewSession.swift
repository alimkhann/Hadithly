import ConvexMobile
import SwiftUI

struct PrivatePreviewAuthProvider: AuthProvider {
    func login(onIdToken: @Sendable @escaping (String?) -> Void) async throws -> String {
        throw CancellationError()
    }

    func loginFromCache(onIdToken: @Sendable @escaping (String?) -> Void) async throws -> String {
        throw CancellationError()
    }

    func logout() async throws {}

    func extractIdToken(from authResult: String) -> String { authResult }
}

@MainActor
@Observable
final class FawazPreviewSession {
    let store = FawazStore()
    private(set) var catalog: FawazCatalog?
    private(set) var folderReady = false
    private(set) var opening = true
    private(set) var catalogUnreadable = false
    var showingImport = false
    var confirmingRemoval = false
    var error: String?
    var arabicSelections: [String: String] = [:]

    var availableLocales: [String] {
        Set(catalog?.collections.flatMap { $0.editions.map(\.locale) } ?? []).sorted()
    }

    var collections: [(slug: String, name: String)] {
        catalog?.collections.map { (slug: "fawaz-\($0.id)", name: $0.title) } ?? []
    }

    func collection(for slug: String) -> FawazCollection? {
        catalog?.collections.first { "fawaz-\($0.id)" == slug }
    }

    func prepare() async {
        opening = true
        catalogUnreadable = false
        defer { opening = false }
        do {
            try await store.prepareIncomingFolder()
            folderReady = true
            catalog = try await store.catalog()
        } catch {
            catalogUnreadable = folderReady
            self.error = "Could not open the local Fawaz catalog."
        }
    }

    func didImport(_ catalog: FawazCatalog) {
        self.catalog = catalog
        catalogUnreadable = false
    }

    func remove() async {
        do {
            try await store.remove()
            catalog = nil
            catalogUnreadable = false
            arabicSelections = [:]
        } catch {
            self.error = "Could not remove the installed Fawaz catalog."
        }
    }
}

struct PrivatePreviewCover: ViewModifier {
    @Environment(FawazPreviewSession.self) private var preview
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        @Bindable var preview = preview
        content
            .task { await preview.prepare() }
            .sheet(isPresented: $preview.showingImport) {
                FawazImportView(store: preview.store, onImport: preview.didImport)
            }
            .confirmationDialog(
                "Remove the imported catalog?", isPresented: $preview.confirmingRemoval, titleVisibility: .visible
            ) {
                Button("Remove imported copy", role: .destructive) { Task { await preview.remove() } }
            } message: {
                Text("You can import your original file again from Files.")
            }
            .alert(
                "Private Fawaz preview",
                isPresented: Binding(
                    get: { preview.error != nil }, set: { if !$0 { preview.error = nil } }
                )
            ) {
                Button("OK") { preview.error = nil }
            } message: {
                Text(preview.error ?? "")
            }
            .overlay {
                if phase != .active { Rectangle().fill(.background).ignoresSafeArea().accessibilityHidden(true) }
            }
    }
}

struct FawazCatalogControls: View {
    @Environment(FawazPreviewSession.self) private var preview

    var body: some View {
        if preview.opening {
            ProgressView("Opening local catalog…")
        } else if preview.folderReady {
            Button("Import from Files") { preview.showingImport = true }
                .accessibilityIdentifier("fawaz.import")
            if preview.catalog != nil {
                NavigationLink("Fawaz editions and coverage") { FawazEditionsView() }
            }
            if preview.catalogUnreadable { Button("Retry opening the catalog") { Task { await preview.prepare() } } }
            if preview.catalog != nil || preview.catalogUnreadable {
                Button("Remove imported copy", role: .destructive) { preview.confirmingRemoval = true }
                    .accessibilityIdentifier("fawaz.remove")
            }
        } else {
            Button("Retry local folder setup") { Task { await preview.prepare() } }
        }
    }
}

struct FawazEditionsView: View {
    @Environment(FawazPreviewSession.self) private var preview

    var body: some View {
        List(preview.catalog?.collections ?? []) { collection in
            NavigationLink(collection.title) { FawazCollectionEditions(collection: collection) }
                .accessibilityIdentifier("fawaz.editions.\(collection.id)")
        }
        .navigationTitle("Fawaz editions")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FawazCollectionEditions: View {
    let collection: FawazCollection
    @Environment(FawazPreviewSession.self) private var preview

    var body: some View {
        List {
            Section("Arabic edition") {
                Picker(
                    "Arabic edition",
                    selection: Binding(
                        get: {
                            preview.arabicSelections[collection.id] ?? collection.editions.first(where: \.isArabic)?.id
                                ?? ""
                        },
                        set: { preview.arabicSelections[collection.id] = $0 }
                    )
                ) {
                    ForEach(collection.editions.filter(\.isArabic)) { edition in
                        Text(verbatim: edition.name).tag(edition.id)
                    }
                }
                .accessibilityIdentifier("fawaz.arabic.edition")
            }
            Section("Fawaz catalog editions") {
                ForEach(collection.editions) { edition in
                    DisclosureGroup {
                        LabeledContent("Edition code", value: edition.id)
                        LabeledContent("Catalog credit", value: edition.credit.isEmpty ? "Unspecified" : edition.credit)
                        if !edition.source.isEmpty { LabeledContent("Catalog source", value: edition.source) }
                        if !edition.comments.isEmpty { Text(verbatim: edition.comments).foregroundStyle(.secondary) }
                    } label: {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(verbatim: edition.name)
                            Text("\(edition.populated) of \(edition.total) source entries contain text")
                                .font(.footnote).foregroundStyle(.secondary)
                                .accessibilityIdentifier("fawaz.coverage.\(edition.id)")
                        }
                    }
                }
            }
        }
        .navigationTitle(collection.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct FawazPreviewSettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(FawazPreviewSession.self) private var preview
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale

    var body: some View {
        List {
            Section {
                TabHeading("Settings")
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            .listSectionSpacing(TabHeading.contentGap)
            Section("Reading") {
                SettingsLinkRow(destination: .appearance)
                SettingsLinkRow(
                    destination: .appLanguage, value: languageName(for: environment.preferences.preferences.uiLocale))
                SettingsLinkRow(
                    destination: .hadithTranslation,
                    value: languageName(for: environment.preferences.preferences.translationLocale))
                SettingsLinkRow(destination: .readingAndType)
            }
            .listRowBackground(palette.surface)
            Section("Private Fawaz catalog") { FawazCatalogControls() }
                .listRowBackground(palette.surface)
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, TabHeading.topInset - Theme.Spacing.xs, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .toolbarBackground(palette.background, for: .navigationBar)
        .id(LocaleFallback.isRTL(locale.identifier))
        .navigationDestination(for: SettingsDestination.self) { destination in
            switch destination {
            case .appearance: AppearanceView()
            case .appLanguage: AppLanguageView()
            case .hadithTranslation: TranslationLanguageView(availableLocales: preview.availableLocales)
            case .readingAndType: ReadingTypeView(availableTranslationLocales: preview.availableLocales)
            default: EmptyView()
            }
        }
        .appTabTitle("Settings")
    }

    private func languageName(for code: String) -> String {
        SupportedLanguages.all.first(where: { $0.code == code })?.name ?? code
    }
}
