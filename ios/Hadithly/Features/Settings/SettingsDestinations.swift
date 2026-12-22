import ClerkKit
import ConvexMobile
import LocalAuthentication
import PhotosUI
import SwiftUI
import UserNotifications

// MARK: - Shared pieces (native)

// Monochrome: interactive elements resolve to white; semantic colors
// (red destructive, amber bookmark, pink favorite, emerald grade dots and
// success) keep their meaning. No other hue is used for chrome.
private var settingsTint: Color { Theme.accent }

private struct SettingsPane: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if reduceTransparency || contrast == .increased || AppMode.isPrivatePreview {
            palette.surface
        } else {
            Rectangle().fill(.thinMaterial)
                .overlay(palette.surface.opacity(palette.isDark ? 0.18 : 0.26))
        }
    }
}

extension View {
    func scenicSettingsRows() -> some View {
        listRowBackground(SettingsPane())
            .listRowSeparatorTint(.primary.opacity(0.14))
            .listSectionSeparator(.hidden)
    }

    func scenicSettingsList(reader: Bool = false) -> some View {
        scrollContentBackground(.hidden)
            .background {
                if reader { ReaderSheetScenery() } else { DashboardBackdrop() }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
    }
}

struct SettingsList<Content: View>: View {
    let title: String
    var usesReaderSeparators = false
    let content: Content
    init(_ title: String, usesReaderSeparators: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.usesReaderSeparators = usesReaderSeparators
        self.content = content()
    }

    var body: some View {
        List {
            content.scenicSettingsRows()
        }
        .listStyle(.insetGrouped)
        .toggleStyle(SettingsToggleStyle())
        .scenicSettingsList(reader: usesReaderSeparators)
        .appNavigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SettingsToggleStyle: ToggleStyle {
    @Environment(\.readerPalette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) {
            configuration.label
        }
        .toggleStyle(.switch)
        .tint(palette.textSecondary)
    }
}

private struct SettingsLinkRow: View {
    let title: LocalizedStringKey
    let subtitle: String?
    let systemImage: String
    let destination: URL

    var body: some View {
        Link(destination: destination) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: systemImage)
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(Theme.textPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .appFont(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

enum ProfilePhotoChange {
    @MainActor
    static func upload(
        owner: LibrarySyncSession,
        current: () -> LibrarySyncSession?,
        load: () async throws -> Data?,
        send: (Data) async throws -> Void
    ) async throws -> String? {
        guard current() == owner else { return nil }
        let data = try await load()
        guard current() == owner else { return nil }
        guard let data else { return "Could not read that photo." }
        try await send(data)
        return current() == owner ? "Profile photo updated." : nil
    }
}

struct ProfileView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk

    @Environment(\.dismiss) private var dismiss
    @State private var owner: LibrarySyncSession?
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var isSigningOut = false
    @State private var isDeletingAccount = false
    @State private var notice: String?
    @State private var isSaving = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isUploadingPhoto = false

    private var endingSession: Bool { isSigningOut || isDeletingAccount }

    var body: some View {
        SettingsList("Profile") {
            Section {
                HStack(spacing: Theme.Spacing.lg) {
                    avatar
                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayName)
                            .appFont(.headline)
                            .foregroundStyle(Theme.textPrimary)
                        if let email = clerk.user?.primaryEmailAddress?.emailAddress {
                            Text(email)
                                .appFont(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        if clerk.user?.hasImage != true {
                            Text("Avatar is set by your sign-in method.")
                                .appFont(.caption2)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    Spacer()
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Image(systemName: "photo.badge.plus")
                            .font(.title3)
                            .foregroundStyle(settingsTint)
                    }
                    .buttonStyle(.plain)
                    .disabled(isUploadingPhoto || endingSession)
                    .accessibilityIdentifier("settings.profile.changePhoto")
                    .onChange(of: photoItem) { _, item in
                        Task { await uploadPhoto(item) }
                    }
                }
                .padding(.vertical, Theme.Spacing.xs)
            }

            Section("Name") {
                TextField("First name", text: $firstName)
                TextField("Last name", text: $lastName)
                Button {
                    Task { await saveName() }
                } label: {
                    if isSaving {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Save name").frame(maxWidth: .infinity)
                    }
                }
                .disabled(isSaving)
                .accessibilityIdentifier("settings.profile.saveName")
            }
            .disabled(endingSession)

            if let notice {
                Section {
                    ProfileStatusNotice(source: notice)
                }
            }

            if let session = clerk.session {
                Section {
                    Button(role: .destructive) {
                        Task { await signOut(sessionID: session.id) }
                    } label: {
                        if isSigningOut {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    }
                    .accessibilityIdentifier("settings.signout")
                }
                .disabled(endingSession || isSaving || isUploadingPhoto)

                AccountDeletionSection(
                    isDeleting: $isDeletingAccount, isBusy: isSigningOut || isSaving || isUploadingPhoto)
            }
        }
        .task {
            owner = currentLibrarySession()
            firstName = clerk.user?.firstName ?? ""
            lastName = clerk.user?.lastName ?? ""
        }
        .onChange(of: clerk.session?.id) { _, _ in
            owner = nil
            dismiss()
        }
    }

    private var displayName: String {
        let full = [clerk.user?.firstName, clerk.user?.lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return full.isEmpty ? AppLocalization.string("Account", locale: uiLocale) : full
    }

    @ViewBuilder
    private var avatar: some View {
        if let urlString = clerk.user?.imageUrl, let url = URL(string: urlString) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    initialsBadge
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(Circle())
            .accessibilityIdentifier("settings.profile.avatar")
        } else {
            initialsBadge
                .frame(width: 56, height: 56)
                .clipShape(Circle())
        }
    }

    private var initialsBadge: some View {
        ZStack {
            Theme.surfaceElevated
            Text(initials)
                .appFont(.title3, weight: .semibold)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var initials: String {
        let parts = displayName.split(separator: " ")
        let letters = parts.prefix(2).compactMap { $0.first.map(String.init) }
        return letters.joined().uppercased()
    }

    private func signOut(sessionID: String) async {
        guard !endingSession, clerk.session?.id == sessionID else { return }
        isSigningOut = true
        defer { isSigningOut = false }
        do {
            try await clerk.auth.signOut(sessionId: sessionID)
            if clerk.session == nil { environment.handleSignOut() }
        } catch {
            notice = ProfileNotice.retry.rawValue
        }
    }

    private func saveName() async {
        guard let owner, currentLibrarySession() == owner, let user = clerk.session?.user else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await user.update(
                .init(
                    firstName: firstName.trimmingCharacters(in: .whitespacesAndNewlines),
                    lastName: lastName.trimmingCharacters(in: .whitespacesAndNewlines)
                ))
            if currentLibrarySession() == owner { notice = ProfileNotice.nameSaved.rawValue }
        } catch {
            if currentLibrarySession() == owner { notice = ProfileNotice.nameFailed.rawValue }
        }
    }

    private func uploadPhoto(_ item: PhotosPickerItem?) async {
        guard let item, let owner, currentLibrarySession() == owner, let user = clerk.session?.user else { return }
        isUploadingPhoto = true
        defer { isUploadingPhoto = false }
        do {
            notice = try await ProfilePhotoChange.upload(
                owner: owner,
                current: currentLibrarySession,
                load: { try await item.loadTransferable(type: Data.self) },
                send: { _ = try await user.setProfileImage(imageData: $0) }
            )
        } catch {
            if currentLibrarySession() == owner { notice = "Could not update your photo. Please try again." }
        }
    }
}

// MARK: - Appearance

struct AppearanceView: View {
    var readerOnly = false
    @State private var editingReader = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerSystemDark) private var deviceDark
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var store: PreferencesStore { environment.preferences }
    private var preferences: ReaderPreferences { store.preferences }
    private var reader: Bool { readerOnly || editingReader }
    private var systemDark: Bool { deviceDark ?? (scheme == .dark) }
    private var display: ReaderPalette {
        reader ? .resolved(preferences, systemDark: systemDark) : .resolvedApp(preferences, systemDark: systemDark)
    }
    private var selected: ReaderPreset {
        reader ? preferences.readerScenery(systemDark: systemDark) : preferences.appScenery(systemDark: systemDark)
    }
    private var selection: Binding<ReaderPreset> {
        Binding(
            get: { selected },
            set: { scene in
                if reader { store.setReaderScene(scene, dark: true) } else { store.setAppScene(scene, dark: true) }
            })
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.xl) {
                if !readerOnly {
                    Picker("App appearance", selection: $editingReader) {
                        Text("App").tag(false)
                        Text("Reader").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, Theme.Spacing.xl)
                    .accessibilityLabel("App appearance")
                    .accessibilityIdentifier("settings.appearance.target")
                }
                ScenicThemePicker(
                    selection: selection, identifierPrefix: reader ? "settings.readerTheme" : "settings.theme"
                )
                .id(reader)

                VStack(spacing: Theme.Spacing.lg) {
                    SceneImageControls(
                        reader: reader,
                        onChange: {
                            if reader && !preferences.usesSeparateReaderTheme {
                                store.setReaderScene(selected, dark: true)
                            }
                        })
                }
                .padding(Theme.Spacing.lg)
                .background { DashboardGlass() }
                .padding(.horizontal, Theme.Spacing.xl)

                if reader {
                    Toggle(
                        "Use a separate reader appearance",
                        isOn: Binding(
                            get: { preferences.usesSeparateReaderTheme },
                            set: { enabled in
                                if enabled {
                                    store.setReaderScene(selected, dark: true)
                                } else {
                                    store.useAppSceneForReader()
                                }
                            }
                        )
                    )
                    .accessibilityIdentifier("settings.appearance.separateReader")
                    .padding(Theme.Spacing.lg)
                    .background { DashboardGlass() }
                    .padding(.horizontal, Theme.Spacing.xl)
                }

                if !reader && !AppMode.isPrivatePreview { ScenicIconPicker() }
            }
            .padding(.vertical, Theme.Spacing.lg)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background {
            if readerOnly { ReaderSheetScenery() } else { WadiRumBackdrop(isReader: reader) }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: reader)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: display.isDark)
        .environment(\.readerPalette, display)
        .environment(\.colorScheme, display.isDark ? .dark : .light)
        .foregroundStyle(display.textPrimary)
        .tint(display.interactive)
        .appNavigationTitle(readerOnly ? "Reader appearance" : "Appearance")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
    }
}

private struct SceneImageControls: View {
    let reader: Bool
    let onChange: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("scenery.app.image") private var appImage = true
    @AppStorage("scenery.app.dim") private var appDim = 0.0
    @AppStorage("scenery.reader.image") private var readerImage = true
    @AppStorage("scenery.reader.dim") private var readerDim = 0.0

    private var independent: Bool { reader && environment.preferences.preferences.usesSeparateReaderTheme }
    private var image: Binding<Bool> {
        Binding(
            get: { independent ? readerImage : appImage },
            set: { value in
                if reader {
                    if !independent { readerDim = appDim }
                    onChange()
                    readerImage = value
                } else {
                    appImage = value
                }
            })
    }
    private var dim: Binding<Double> {
        Binding(
            get: { independent ? readerDim : appDim },
            set: { value in
                if reader {
                    if !independent { readerImage = appImage }
                    onChange()
                    readerDim = value
                } else {
                    appDim = value
                }
            })
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            Toggle(isOn: image) {
                Label("Background image", systemImage: "photo")
            }
            .accessibilityIdentifier(reader ? "settings.readerAppearance.image" : "settings.appearance.image")
            if image.wrappedValue {
                Divider()
                HStack {
                    Text("Dimming")
                    Spacer()
                    Text(dim.wrappedValue, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .appFont(.subheadline)
                .accessibilityHidden(true)
                Slider(value: dim, in: 0...1)
                    .accessibilityLabel("Dimming")
                    .accessibilityIdentifier(reader ? "settings.readerAppearance.dim" : "settings.appearance.dim")
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: image.wrappedValue)
    }
}

// MARK: - Languages

struct AppLanguageView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        LanguagePickerView(
            selection: Binding(
                get: { environment.preferences.preferences.uiLocale },
                set: { environment.preferences.setUILocale($0) }
            ),
            title: nil, identifierPrefix: "settings.uiLanguage"
        )
        .background { WadiRumBackdrop() }
        .appNavigationTitle("App language")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TranslationLanguageView: View {
    @Environment(AppEnvironment.self) private var environment
    var availableLocales: [String]?

    var body: some View {
        LanguagePickerView(
            selection: Binding(
                get: { environment.preferences.preferences.translationLocale },
                set: { environment.preferences.setTranslationLocale($0) }
            ),
            available: availableLocales, title: nil, identifierPrefix: "settings.language"
        )
        .background { WadiRumBackdrop() }
        .appNavigationTitle("Hadith translation")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Reading & type (F2 controls)

struct ReadingTypeView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    var availableTranslationLocales: [String]?

    var body: some View {
        SettingsList("Reading & type") {
            ReaderPreferenceSections(prefix: "settings", publishedLocales: availableTranslationLocales)
            Section("Reading direction") {
                Picker(
                    "Reading direction",
                    selection: Binding(
                        get: { environment.preferences.preferences.readingDirection },
                        set: { environment.preferences.setReadingDirection($0) }
                    )
                ) {
                    Text("Automatic").tag(ReadingDirection.auto)
                    Text("Right to left").tag(ReadingDirection.rtl)
                    Text("Left to right").tag(ReadingDirection.ltr)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            if !AppMode.isPrivatePreview {
                Section("Saved") {
                    Toggle(
                        isOn: Binding(
                            get: { environment.savedSafety.confirmsRemoval },
                            set: { environment.savedSafety.confirmsRemoval = $0 }
                        )
                    ) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Confirm before removing")
                            Text("Ask before removing saved items")
                                .appFont(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .accessibilityIdentifier("settings.confirmSavedRemoval")
                }
            }
        }
    }
}

// MARK: - Offline storage (O2 download management)

struct OfflineStorageView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var cacheSize: String = "…"
    @State private var clearNotice: String?
    @State private var actionNotice: String?
    @State private var showLearnMore = false

    private var locale: String {
        environment.preferences.preferences.translationLocale
    }

    private var offlineCollections: [(slug: String, name: String)] {
        LibraryView.mergedCollections(
            environment.offline.curatedCollections + environment.offline.retainedLayeredCollections)
    }

    var body: some View {
        let collections = offlineCollections
        SettingsList("Offline storage") {
            Section {
                usage("Downloads", icon: "arrow.down.circle", bytes: environment.offline.offlineBytes())
                    .accessibilityIdentifier("settings.offline.downloadSize")
                if let free = environment.offline.freeBytes() {
                    usage("Free", icon: "internaldrive", bytes: free)
                        .accessibilityIdentifier("settings.offline.freeSpace")
                }
                Toggle(
                    isOn: Binding(
                        get: { environment.offline.registry.wifiOnly },
                        set: {
                            environment.offline.setWifiOnly($0)
                            actionNotice = nil
                        }
                    )
                ) {
                    Label("Wi-Fi only", systemImage: "wifi")
                }
                .accessibilityIdentifier("settings.offline.wifiOnly")
                Button {
                    showLearnMore = true
                } label: {
                    Label("How offline works", systemImage: "questionmark.circle")
                }
                .accessibilityIdentifier("settings.offline.learnMore")
                if let actionNotice {
                    Text(actionNotice)
                        .appFont(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                if let lastError = environment.offline.lastError {
                    OfflineStatusNotice(source: lastError)
                        .appFont(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            } footer: {
                Text("Your current copy stays available during updates.")
                    .foregroundStyle(Theme.textPrimary.opacity(0.86))
            }

            Section("Collections") {
                ForEach(Array(collections.enumerated()), id: \.element.slug) { index, collection in
                    let cursor = index == collections.count - 1 ? environment.offline.layeredCursor : nil
                    OfflineCollectionRow(
                        slug: collection.slug,
                        name: collection.name,
                        position: index + 1,
                        locale: locale,
                        onNotice: { actionNotice = $0 }
                    )
                    .task { await environment.offline.loadMoreContentCollections(after: collection.slug) }
                    .task(id: cursor) {
                        guard let cursor else { return }
                        await environment.offline.loadMoreLayeredCollections(after: cursor)
                    }
                }
            }

            Section {
                LabeledContent {
                    Text(cacheSize).monospacedDigit()
                } label: {
                    Label("Used", systemImage: "externaldrive")
                }
                Button {
                    clearCache()
                } label: {
                    Label("Clear temporary cache", systemImage: "trash")
                }
                .accessibilityIdentifier("settings.offline.clearCache")
                if let clearNotice {
                    OfflineStatusNotice(source: clearNotice)
                        .appFont(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            } header: {
                Text("Temporary cache")
            } footer: {
                Text("Clearing never deletes bookmarks, favorites, notes, reading progress, or downloaded collections.")
            }

            Section {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("Open app settings", systemImage: "gear")
                }
                .accessibilityIdentifier("settings.offline.systemSettings")
            } footer: {
                Text("See Hadithly's total device storage from the system settings page.")
            }
        }
        .task { await refreshSize() }
        .task {
            await environment.offline.refresh(translationLocale: locale)
        }
        .sheet(isPresented: $showLearnMore) {
            NavigationStack {
                SettingsList("How offline works") {
                    Section {
                        Label(
                            "Hadithly checks each download before it replaces your current copy.",
                            systemImage: "checkmark.shield")
                        Label(
                            "Deleting a download removes files only. Your bookmarks, notes, and positions stay.",
                            systemImage: "bookmark")
                    }
                }
            }
        }
    }

    private func usage(_ title: LocalizedStringKey, icon: String, bytes: Int64) -> some View {
        LabeledContent {
            Text(bytes == 0 ? "0 KB" : OfflineModels.format(bytes: bytes))
                .appFont(.body, weight: .semibold)
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: true, vertical: false)
        } label: {
            Label(title, systemImage: icon)
        }
        .accessibilityElement(children: .combine)
    }

    private func refreshSize() async {
        let bytes = await Task.detached { Self.temporaryBytes() }.value
        cacheSize = OfflineModels.format(bytes: Int64(bytes) + Int64(environment.offline.readingCacheBytes()))
    }

    private func clearCache() {
        environment.offline.clearReadingCache()
        URLCache.shared.removeAllCachedResponses()
        let fileManager = FileManager.default
        for directory in [fileManager.temporaryDirectory] {
            for url in (try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            )) ?? [] {
                try? fileManager.removeItem(at: url)
            }
        }
        clearNotice = "Temporary cache cleared."
        Task { await refreshSize() }
    }

    private nonisolated static func temporaryBytes() -> Int {
        let fileManager = FileManager.default
        var total = 0
        for directory in [fileManager.temporaryDirectory] {
            guard let urls = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.fileSizeKey]
            ) else { continue }
            for url in urls {
                total += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            }
        }
        return total
    }


}

/// One collection's download state and actions. Base and translation-pack
/// rows share the same state machine; deleting either removes files only.
struct OfflineCollectionRow: View {
    @Environment(\.locale) private var uiLocale
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dynamicTypeSize) private var typeSize
    let slug: String
    let name: String
    let position: Int
    let locale: String
    let onNotice: (String?) -> Void
    @State private var displayedProgress = 0.0
    @State private var syncingTranslation = false

    var body: some View {
        let store = environment.offline
        let layered = store.isLayeredCollection(slug)
        let status = layered ? store.layeredStatus(slug) : store.status(for: slug, translationLocale: locale)
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.md) {
                CollectionCover(position: position).frame(width: 40, height: 58)
                details(status, store: store, layered: layered)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !layered && !typeSize.isAccessibilitySize {
                    actionButtons(for: status, store: store)
                }
            }
            if layered {
                VStack(alignment: .leading, spacing: 0) {
                    layeredButtons(for: status, store: store)
                }
                .appFont(.subheadline, weight: .medium)
                .labelStyle(.titleAndIcon)
                .multilineTextAlignment(.leading)
            } else if typeSize.isAccessibilitySize {
                actionButtons(for: status, store: store)
            }
        }
        .buttonStyle(.borderless)
        .task(id: layered ? locale : "") {
            if layered { await store.updateLayeredInstallStatus(slug) }
        }
        .onChange(of: fraction(status)) { _, next in withAnimation(.easeOut(duration: 0.25)) { displayedProgress = next } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.offline.\(slug).row")
    }

    private func details(_ status: OfflineCollectionStatus, store: OfflineStore, layered: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(name)
                .appFont(.body, weight: .medium)
                .foregroundStyle(Theme.textPrimary)
            Text(statusLine(for: status, store: store))
                .appFont(.caption)
                .foregroundStyle(Theme.textPrimary.opacity(0.76))
            if layered && status == .verifying {
                ProgressView()
                    .accessibilityIdentifier("settings.offline.\(slug).progress")
            } else if case .downloading = status {
                ProgressView(value: layered ? fraction(status) : displayedProgress)
                    .accessibilityIdentifier("settings.offline.\(slug).progress")
            } else if case .queued(let fraction) = status, fraction > 0 {
                ProgressView(value: displayedProgress)
                    .accessibilityIdentifier("settings.offline.\(slug).progress")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func fraction(_ status: OfflineCollectionStatus) -> Double {
        switch status { case .downloading(let value), .queued(let value): value; default: 0 }
    }

    private func statusLine(for status: OfflineCollectionStatus, store: OfflineStore) -> String {
        switch status {
        case .notInstalled:
            if let manifest = store.baseManifest(for: slug) {
                return AppLocalization.string("Not downloaded", locale: uiLocale) + " · " + OfflineModels.format(bytes: Int64(manifest.byteSize))
            }
            return AppLocalization.string("Not downloaded", locale: uiLocale)
        case .queued:
            return AppLocalization.string("Waiting to download…", locale: uiLocale)
        case .downloading(let fraction):
            return AppLocalization.format("Downloading… %lld%%", locale: uiLocale, Int(fraction * 100))
        case .paused:
            return AppLocalization.string("Paused — resumes where it stopped.", locale: uiLocale)
        case .verifying:
            return AppLocalization.string("Checking the file…", locale: uiLocale)
        case .failed(let reason):
            return OfflineCopy.message(reason, locale: uiLocale)
        case .active(_, let updateAvailable, let stalePack):
            var parts: [String] = [AppLocalization.string("Downloaded", locale: uiLocale)]
            if updateAvailable { parts.append(AppLocalization.string("update available", locale: uiLocale)) }
            if stalePack { parts.append(AppLocalization.string("translation outdated", locale: uiLocale)) }
            if let pack = store.packManifest(for: slug, locale: locale),
               store.registry.record(for: slug).activePacks[locale] == nil
            {
                parts.append(AppLocalization.format("%@ translation available", locale: uiLocale, OfflineModels.format(bytes: Int64(pack.byteSize))))
            }
            return parts.joined(separator: " · ")
        case .appUpdateRequired(let minimum):
            return AppLocalization.format("Needs Hadithly %@ or newer.", locale: uiLocale, minimum)
        }
    }

    @ViewBuilder
    private func layeredButtons(for status: OfflineCollectionStatus, store: OfflineStore) -> some View {
        switch status {
        case .downloading, .verifying:
            Button("Pause", systemImage: "pause.circle") { store.pauseLayered(slug) }
                .accessibilityIdentifier("settings.offline.\(slug).pause")
        case .active(_, let updateAvailable, _):
            if updateAvailable {
                Button("Update", systemImage: "arrow.triangle.2.circlepath") {
                    report(store.downloadLayered(slug, locale: nil))
                }
                    .accessibilityIdentifier("settings.offline.\(slug).update")
            } else if locale != "ar" {
                let title: LocalizedStringKey =
                    store.hasLayeredTranslation(slug, locale: locale)
                    ? "Update translation" : "Download translation"
                Button(title, systemImage: "character.bubble") { report(store.downloadLayered(slug, locale: locale)) }
                    .accessibilityIdentifier("settings.offline.\(slug).translation")
            }
            if store.canRollbackLayered(slug) {
                Button("Roll back", systemImage: "arrow.uturn.backward.circle") {
                    Task { await store.rollbackLayered(slug, locale: locale) }
                }
            }
            ForEach(store.installedTranslationSlots(slug)) { slot in
                Menu {
                    if slot.previous != nil {
                        Button("Roll back", systemImage: "arrow.uturn.backward.circle") {
                            Task { await store.manageTranslation(slug, slot: slot, rollback: true) }
                        }
                    }
                    if slot.current != nil || slot.previous != nil {
                        Button("Remove", systemImage: "trash", role: .destructive) {
                            Task { await store.manageTranslation(slug, slot: slot, rollback: false) }
                        }
                    }
                } label: {
                    Label {
                        Text(
                            verbatim:
                                "\(slot.layer.manifest.edition.publisher) · \(slot.layer.manifest.locale) · \(slot.layer.manifest.edition.editionId) · \(slot.layer.manifest.edition.revision)"
                        )
                        .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            Button("Remove", systemImage: "trash", role: .destructive) {
                Task { await store.removeLayered(slug) }
            }
        default:
            VStack(alignment: .leading, spacing: 0) {
                if store.canRollbackLayered(slug) {
                    Button("Roll back", systemImage: "arrow.uturn.backward.circle") {
                        Task { await store.rollbackLayered(slug, locale: locale) }
                    }
                }
                Button("Download Arabic", systemImage: "arrow.down.circle") {
                    report(store.downloadLayered(slug, locale: nil))
                }
                    .accessibilityIdentifier("settings.offline.\(slug).download")
                if locale != "ar" {
                    Button("Download translation", systemImage: "character.bubble") {
                        report(store.downloadLayered(slug, locale: locale))
                    }
                        .accessibilityIdentifier("settings.offline.\(slug).translation")
                }
            }
        }
    }

    private func action(
        _ title: LocalizedStringKey, icon: String, role: ButtonRole? = nil,
        perform: @escaping @MainActor () -> Void
    ) -> some View {
        Button(role: role, action: perform) {
            Label(title, systemImage: icon)
                .labelStyle(.iconOnly)
                .appFont(.title2)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(verbatim: name))
    }

    @ViewBuilder
    private func actionButtons(for status: OfflineCollectionStatus, store: OfflineStore) -> some View {
        switch status {
        case .notInstalled:
            action("Download", icon: "arrow.down.circle") {
                Task {
                    if store.isPublishedCollection(slug) { await store.refreshPublishedManifest(slug) }
                    report(store.enqueue(slug: slug, kind: "base", locale: locale))
                }
            }
            .accessibilityIdentifier("settings.offline.\(slug).download")
        case .queued, .downloading:
            HStack(spacing: Theme.Spacing.xs) {
                action("Pause", icon: "pause.circle") { store.pause(slug: slug) }
                    .accessibilityIdentifier("settings.offline.\(slug).pause")
                action("Cancel", icon: "xmark.circle") { store.cancel(slug: slug) }
                    .accessibilityIdentifier("settings.offline.\(slug).cancel")
            }
        case .paused:
            HStack(spacing: Theme.Spacing.xs) {
                action("Resume", icon: "play.circle") { store.retry(slug: slug) }
                    .accessibilityIdentifier("settings.offline.\(slug).resume")
                action("Cancel", icon: "xmark.circle") { store.cancel(slug: slug) }
                    .accessibilityIdentifier("settings.offline.\(slug).cancel")
            }
        case .verifying:
            Text("Checking…")
                .appFont(.caption)
                .foregroundStyle(Theme.textSecondary)
        case .failed:
            HStack(spacing: Theme.Spacing.xs) {
                action("Retry", icon: "arrow.clockwise.circle") { store.retry(slug: slug) }
                    .accessibilityIdentifier("settings.offline.\(slug).retry")
                action("Cancel", icon: "xmark.circle") { store.cancel(slug: slug) }
                    .accessibilityIdentifier("settings.offline.\(slug).cancel")
            }
        case .active(_, let updateAvailable, _):
            HStack(spacing: Theme.Spacing.xs) {
                if updateAvailable {
                    action("Update", icon: "arrow.triangle.2.circlepath") {
                        Task {
                            report(await store.update(slug: slug, translationLocale: locale))
                        }
                    }
                        .accessibilityIdentifier("settings.offline.\(slug).update")
                } else if store.canSyncTranslationOverlay(slug: slug, locale: locale) {
                    action(
                        syncingTranslation ? "Checking…" : "Download translation",
                        icon: syncingTranslation ? "hourglass" : "character.bubble"
                    ) {
                        syncingTranslation = true
                        Task {
                            defer { syncingTranslation = false }
                            let state = try? await store.syncTranslationOverlay(slug: slug, locale: locale)
                            let notice: String.LocalizationValue =
                                switch state {
                                case .ready, .unchanged: "Downloaded"
                                case .absent: "No offline file is published for this collection yet."
                                case .unavailable, .changed, nil:
                                    "Could not reach the server. Try again when you are online."
                                }
                            onNotice(String(localized: notice, locale: uiLocale))
                        }
                    }
                    .disabled(syncingTranslation)
                    .accessibilityIdentifier("settings.offline.\(slug).downloadOverlay")
                } else if store.packManifest(for: slug, locale: locale) != nil,
                          store.registry.record(for: slug).activePacks[locale] == nil
                {
                    action("Download translation", icon: "character.bubble") {
                        report(store.enqueue(slug: slug, kind: "pack", locale: locale))
                    }
                    .accessibilityIdentifier("settings.offline.\(slug).downloadPack")
                }
                action("Remove", icon: "trash", role: .destructive) {
                    store.delete(slug: slug)
                    onNotice(OfflineCopy.removed(name, locale: uiLocale))
                }
                .accessibilityIdentifier("settings.offline.\(slug).delete")
            }
        case .appUpdateRequired:
            EmptyView()
        }
    }

    private func report(_ result: OfflineEnqueueResult) {
        if case .blocked(let reason) = result {
            onNotice(OfflineCopy.message(reason, locale: uiLocale))
        } else {
            onNotice(nil)
        }
    }
}

// MARK: - Notifications

struct DailyReminderCard: View {
    let signedIn: Bool
    var onboarding = true

    var body: some View {
        HStack(spacing: Theme.Spacing.lg) {
            Image(systemName: "bell").font(.title2)
                .frame(width: 44, height: 44)
                .background(.thinMaterial, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("One hadith a day").appFont(.headline)
                    .accessibilityIdentifier(onboarding ? "onboarding.reminder.title" : "settings.notifications.title")
                if signedIn {
                    Text("One quiet reminder with the selected translation.").appFont(.subheadline)
                } else {
                    Text("Sign in to receive the daily hadith on this device.").appFont(.subheadline)
                        .accessibilityIdentifier("settings.notifications.signedOut")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.lg)
        .background { DashboardGlass() }
    }
}

struct NotificationsView: View {
    @Binding var showSignIn: Bool
    @Environment(Clerk.self) private var clerk
    @Environment(AppEnvironment.self) private var environment
    @Environment(PushNotificationManager.self) private var push
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.readerPalette) private var palette

    @AppStorage("notifications.dailyEnabled") private var enabled = false
    @AppStorage("notifications.dailyTime") private var dailyTime = "08:00"
    @State private var isRegistering = false
    @State private var statusLine: String?
    @State private var denied = false
    @State private var resumeAfterSettings = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                Text("Daily hadith")
                    .appFont(.largeTitle, weight: .bold)
                    .accessibilityAddTraits(.isHeader)
                DailyReminderCard(signedIn: clerk.session != nil, onboarding: false)
                if clerk.session != nil {
                    reminderControls
                    if denied {
                        OnboardingPrimaryButton("Open Settings") {
                            guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
                            resumeAfterSettings = true
                            openURL(url)
                        }
                    }
                    if environment.notificationSyncFailed {
                        RuntimeStatusNotice(source: "Could not save notification settings. Please try again.", fallback: "Could not save notification settings. Please try again.")
                        Button("Retry") { Task { await environment.completeSignIn() } }
                    }
                } else {
                    OnboardingPrimaryButton("Sign in") { showSignIn = true }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background { DashboardBackdrop() }
        .foregroundStyle(palette.textPrimary)
        .appNavigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: scenePhase) {
            guard scenePhase == .active, !AutomationContext.isActive, clerk.session != nil else { return }
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            denied = status == .denied
            guard resumeAfterSettings else { return }
            resumeAfterSettings = false
            if status == .authorized || status == .provisional || status == .ephemeral {
                await setEnabled(true)
            }
        }
    }

    private var reminderControls: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Toggle(
                "Daily hadith",
                isOn: Binding(
                    get: { enabled },
                    set: { newValue in Task { await setEnabled(newValue) } }
                )
            )
            .accessibilityIdentifier("settings.notificationsToggle")
            Divider()
            DatePicker(
                selection: Binding(
                    get: { Self.time(from: dailyTime) ?? .now },
                    set: { newValue in setDailyTime(newValue) }
                ),
                displayedComponents: .hourAndMinute
            ) { Label("Time", systemImage: "clock") }
            .tint(settingsTint)
            .disabled(!enabled)
            .accessibilityIdentifier("settings.notificationsTime")
            if let statusLine {
                RuntimeStatusNotice(
                    source: statusLine, fallback: "Could not register this device. Check your connection and try again."
                )
                .appFont(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .disabled(isRegistering)
        .padding(Theme.Spacing.lg)
        .background { DashboardGlass() }
    }

    private static func time(from string: String) -> Date? {
        let parts = string.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return Calendar.current.date(
            bySettingHour: parts[0],
            minute: parts[1],
            second: 0,
            of: .now
        )
    }

    private static func string(from date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 8, parts.minute ?? 0)
    }

    private func setEnabled(_ newValue: Bool) async {
        environment.clearOnboardingNotificationGrant()
        let previous = enabled
        isRegistering = true
        defer { isRegistering = false }
        if newValue {
            let granted = await push.requestAuthorizationAndRegister()
            guard granted else {
                denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
                statusLine = denied ? "Notifications are not allowed in system settings." : pushStateLine
                enabled = false
                return
            }
            statusLine = pushStateLine
        } else {
            statusLine = nil
        }
        guard await savePreferences(enabled: newValue) else {
            enabled = previous
            return
        }
        enabled = newValue
    }

    private func setDailyTime(_ date: Date) {
        environment.clearOnboardingNotificationGrant()
        let previous = dailyTime
        dailyTime = Self.string(from: date)
        Task {
            guard await savePreferences(enabled: enabled) else {
                dailyTime = previous
                return
            }
        }
    }

    private func savePreferences(enabled: Bool) async -> Bool {
        let tzOffsetMinutes = Double(-TimeZone.current.secondsFromGMT() / 60)
        let prefs = environment.preferences.preferences
        do {
            let _: Double = try await environment.convex.mutation(
                "library:setDailyNotification",
                with: [
                "enabled": enabled as ConvexEncodable?,
                "dailyTime": dailyTime as ConvexEncodable?,
                "timezone": TimeZone.current.identifier as ConvexEncodable?,
                "uiLocale": prefs.uiLocale as ConvexEncodable?,
                "translationLocale": prefs.translationLocale as ConvexEncodable?,
                "tzOffsetMinutes": tzOffsetMinutes as ConvexEncodable?,
                ]
            )
            return true
        } catch {
            statusLine = "Could not save notification settings. Please try again."
            return false
        }
    }

    private var pushStateLine: String? {
        switch push.state {
        case .registered: "This device is registered."
        case .notAuthorized: "Notifications are not allowed in system settings."
        case .failed(let message): message
        case .unknown: nil
        }
    }
}

struct SubscriptionStatus: Decodable {
    var accountId: String?
    var subscriptionTier: String?
    var entitlementExpiresAt: Double?
    var phase: String?
    var store: String?

    func visible(to subject: String, at now: Double) -> Self? {
        guard accountId == nil || accountId == subject else { return nil }
        guard subscriptionTier == "pro", let expiry = entitlementExpiresAt, expiry.isFinite, expiry > now else {
            let freePhase = subscriptionTier == "free" && accountId == subject ? phase : nil
            return Self(accountId: subject, subscriptionTier: "free", phase: freePhase)
        }
        return self
    }
}

struct SettingsPlan {
    var session: LibrarySyncSession?
    var status: SubscriptionStatus?
    var failed = false

    func visible(in current: LibrarySyncSession?, at now: Double = Date().timeIntervalSince1970 * 1000)
        -> SubscriptionStatus?
    {
        guard let current, current == session else { return nil }
        return status?.visible(to: current.subject, at: now)
    }

    func canShowTestFlightPlans(in current: LibrarySyncSession?, config: AppConfig) -> Bool {
        guard config.isExternalTestFlight, let status = visible(in: current) else { return false }
        return status.subscriptionTier == "free" && status.phase == "free"
    }
}

struct ObserveSettingsPlan: ViewModifier {
    @Environment(AppEnvironment.self) private var environment
    @Binding var plan: SettingsPlan
    let session: LibrarySyncSession?
    var retry = 0

    private struct Request: Equatable {
        let session: LibrarySyncSession?
        let retry: Int
        let accountRevision: Int
    }

    func body(content: Content) -> some View {
        let request = Request(session: session, retry: retry, accountRevision: environment.purchases.operationRevision)
        let expiry = plan.status?.entitlementExpiresAt
        content
            .task(id: request) {
                guard !Task.isCancelled, session == currentLibrarySession() else { return }
                plan = SettingsPlan(session: session)
                guard let session else { return }
                do {
                    let stream = environment.convex.subscribe(
                        to: "subscriptions:getStatus", yielding: SubscriptionStatus.self)
                    for try await value in stream.values {
                        guard !Task.isCancelled, session == currentLibrarySession() else { return }
                        let visible = value.visible(to: session.subject, at: Date().timeIntervalSince1970 * 1000)
                        plan = SettingsPlan(session: session, status: visible, failed: visible == nil)
                    }
                } catch {
                    guard !Task.isCancelled, session == currentLibrarySession() else { return }
                    plan = SettingsPlan(session: session, failed: true)
                }
            }
            .task(id: expiry) {
                guard let expiry else { return }
                do {
                    try await Task.sleep(for: .milliseconds(max(0, expiry - Date().timeIntervalSince1970 * 1000)))
                } catch { return }
                guard !Task.isCancelled, plan.status?.entitlementExpiresAt == expiry,
                    plan.session == currentLibrarySession()
                else { return }
                plan.status = plan.visible(in: plan.session, at: expiry)
            }
    }
}

struct SubscriptionView: View {
    @Environment(\.locale) private var locale
    @Environment(AppEnvironment.self) private var environment

    @State private var plan = SettingsPlan()
    @State private var retry = 0
    @State private var restoringSession: LibrarySyncSession?
    @State private var showTestFlightPlans = false

    var body: some View {
        let session = currentLibrarySession()
        let status = plan.visible(in: session)
        let loadFailed = plan.session == session && plan.failed
        SettingsList("Subscription") {
            if let session {
                let isRestoring = restoringSession == session
                Section {
                    if !loadFailed && status == nil {
                        ContentSkeleton(kind: .compact, label: "Loading subscription")
                    } else if loadFailed && status == nil {
                        Text("Subscription details could not load").foregroundStyle(Theme.textSecondary)
                        Button("Try again") { retry += 1 }
                    } else {
                        LabeledContent("Plan", value: AppLocalization.string(SettingsSubscription.displayName(tier: status?.subscriptionTier), locale: locale))
                    }
                    if let expires = status?.entitlementExpiresAt, expires > 0 {
                        LabeledContent(
                            status?.phase == "grace" ? "Grace ends" : "Access until",
                            value: Date(timeIntervalSince1970: expires / 1000).formatted(date: .abbreviated, time: .omitted)
                        )
                    }
                    if status?.subscriptionTier == "pro" {
                        Label("Pro is active for this account", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Theme.textPrimary)
                    } else if plan.canShowTestFlightPlans(in: session, config: environment.config) {
                        Button("See plans") {
                            guard session == currentLibrarySession() else { return }
                            showTestFlightPlans = true
                        }
                        .disabled(isRestoring || environment.purchases.isPurchasing)
                        .accessibilityIdentifier("settings.subscription.seePlans")
                    }
                } footer: {
                    Text("q2.quota")
                }

                Section {
                    Button {
                        guard session == currentLibrarySession() else { return }
                        restoringSession = session
                        Task {
                            defer {
                                if restoringSession == session { restoringSession = nil }
                            }
                            guard session == currentLibrarySession() else { return }
                            _ = await environment.purchases.restore()
                            if session == currentLibrarySession() { retry += 1 }
                        }
                    } label: {
                        Text(isRestoring ? LocalizedStringKey("Restoring…") : LocalizedStringKey("la2.restore"))
                    }
                    .disabled(isRestoring)
                    .accessibilityIdentifier("settings.subscription.restore")
                    Link("Manage subscription", destination: status?.store == "play_store" ? URL(string: "https://play.google.com/store/account/subscriptions")! : SettingsLinks.appleSubscriptions)
                    Text("q2.manage")
                        .appFont(.footnote)
                    if let message = environment.purchases.errorMessage {
                        RuntimeStatusNotice(source: message).appFont(.footnote)
                    }
                }
            } else {
                Section {
                    Text("Sign in to see your subscription. Purchases stay attached to your Hadithly account across devices.")
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("settings.subscription.signedOut")
                }
            }
        }
        .modifier(ObserveSettingsPlan(plan: $plan, session: session, retry: retry))
        .sheet(isPresented: $showTestFlightPlans) {
            QuotaPaywallView {
                if session == currentLibrarySession() { retry += 1 }
            }
        }
        .onChange(of: session) { _, _ in showTestFlightPlans = false }
    }
}

// MARK: - Privacy & data

struct AccountDeletionWarning: View {
    var body: some View {
        Text(LocalizedStringKey(SettingsDeletionCopy.subscriptionWarning))
            .accessibilityIdentifier("settings.deletionSubscriptionWarning")
    }
}

struct AccountDeletionConfirmation: ViewModifier {
    @Environment(\.locale) private var locale
    @Binding var isPresented: Bool
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(LocalizedStringKey(SettingsDeletionCopy.title), isPresented: $isPresented, titleVisibility: .visible) {
            Button("Delete account and data", role: .destructive, action: onDelete)
                .accessibilityIdentifier("settings.confirmDeletion")
            Button("Cancel", role: .cancel) {}
                .accessibilityIdentifier("settings.cancelDeletion")
        } message: {
            Text(verbatim: AppLocalization.string(SettingsDeletionCopy.message, locale: locale) + "\n\n" + AppLocalization.string(SettingsDeletionCopy.subscriptionWarning, locale: locale))
        }
    }
}

private struct AccountDeletionSection: View {
    @Environment(Clerk.self) private var clerk
    @Environment(AppEnvironment.self) private var environment
    @Binding var isDeleting: Bool
    let isBusy: Bool

    @State private var showConfirmation = false
    @State private var pendingSession: LibrarySyncSession?
    @State private var deletionError: String?

    var body: some View {
        if clerk.session?.status == .active {
            Section {
                Button(role: .destructive) {
                    pendingSession = currentLibrarySession()
                    showConfirmation = pendingSession != nil
                } label: {
                    if isDeleting {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Label("Delete account", systemImage: "trash")
                    }
                }
                .accessibilityIdentifier("settings.deleteAccount")
            } footer: {
                AccountDeletionWarning()
            }
            .disabled(isBusy || isDeleting)
            .onChange(of: clerk.session?.id) { _, _ in
                pendingSession = nil
                showConfirmation = false
                deletionError = nil
            }
            .modifier(
                AccountDeletionConfirmation(isPresented: $showConfirmation) {
                    guard !isBusy, !isDeleting, let captured = pendingSession,
                        currentLibrarySession() == captured
                    else { return }
                    pendingSession = nil
                    isDeleting = true
                    Task { await delete(captured) }
                }
            )
            .alert(
                "Account deletion failed",
                isPresented: Binding(
                    get: { deletionError != nil },
                    set: { if !$0 { deletionError = nil } }
                )
            ) {
                Button("OK") { deletionError = nil }
            } message: {
                RuntimeStatusNotice(source: deletionError ?? "Please try again.")
            }
        }
    }

    private func delete(_ captured: LibrarySyncSession) async {
        defer { isDeleting = false }
        do {
            try await environment.deleteAccount(captured)
        } catch {
            if currentLibrarySession() == captured {
                deletionError = error.localizedDescription
            }
        }
    }
}

#if DEBUG
struct AccountDeletionCopyAuditFixture: View {
    @State private var showConfirmation = false
    @State private var deletionRequests = 0
    var body: some View {
        Form {
            AccountDeletionWarning()
            Button("Delete account") { showConfirmation = true }
                .accessibilityIdentifier("deletionAudit.present")
            Text(String(deletionRequests)).accessibilityIdentifier("deletionAudit.requests")
        }
        .modifier(AccountDeletionConfirmation(isPresented: $showConfirmation) { deletionRequests += 1 })
    }
}
#endif

struct PrivacyDataView: View {
    @Environment(\.locale) private var locale
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk

    @Binding var showSignIn: Bool

    @State private var showExportConfirm = false
    @State private var pendingExportContext: LibraryWriteContext?
    @State private var isExporting = false
    @State private var isDeletingAccount = false
    @State private var exportTask: Task<Void, Never>?
    @State private var preparedExport: LibraryPreparedExport?
    private var exportURL: URL? { preparedExport?.url }
    @State private var exportError: String?
    @State private var crashConsent = CrashReporting.shared.hasConsent

    var body: some View {
        SettingsList("Privacy & data") {
            Section {
                Toggle("la2.usage", isOn: Binding(get: { environment.analytics.sharing },
                    set: { environment.analytics.setSharing($0) }))
                    .accessibilityIdentifier("settings.usageStatistics")
            } footer: { Text("Share basic app statistics to help improve Hadithly. Your reading text, notes and account details are never included. Turning this off clears pending statistics.") }
            Section {
                Toggle("Send crash reports", isOn: $crashConsent)
                    .accessibilityIdentifier("settings.crashReports")
                    .onChange(of: crashConsent) { _, enabled in CrashReporting.shared.setConsent(enabled) }
            } footer: {
                Text("Crash reports help us fix problems. They never include your reading text, notes or account details. Turning this off clears pending reports on this device.")
            }
            Section {
                if clerk.session?.status == .active {
                    Button {
                        do {
                            pendingExportContext = try environment.librarySync.captureWriteContext()
                            showExportConfirm = true
                        } catch { exportError = "Export failed. Please try again." }
                    } label: {
                        Text(LocalizedStringKey(isExporting ? "Preparing…" : "Export my data"))
                    }
                    .disabled(isExporting || isDeletingAccount)
                    .accessibilityIdentifier("settings.export")
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Share export file", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("settings.export.share")
                    }
                    if let exportError {
                        RuntimeStatusNotice(source: exportError)
                            .appFont(.caption)
                            .foregroundStyle(.red)
                    }
                } else {
                    Button("Sign in") { showSignIn = true }
                        .accessibilityIdentifier("settings.signin")
                }
            } header: {
                Text("Your data")
            } footer: {
                Text("Download your profile, settings, saved items, folders, reading progress and contributions. Guest data stays on this device.")
            }

            AccountDeletionSection(isDeleting: $isDeletingAccount, isBusy: isExporting || showExportConfirm)

            Section("Policies") {
                SettingsLinkRow(
                    title: "Privacy Policy",
                    subtitle: nil,
                    systemImage: "lock.shield",
                    destination: SettingsLinks.privacy
                )
                SettingsLinkRow(
                    title: "Terms of Use",
                    subtitle: nil,
                    systemImage: "doc.text",
                    destination: SettingsLinks.terms
                )
                SettingsLinkRow(
                    title: "How deletion works",
                    subtitle: "hadithly.app",
                    systemImage: "trash",
                    destination: SettingsLinks.deleteAccountInfo
                )
                .accessibilityIdentifier("settings.deletionInfo")
            }
        }
        .onChange(of: clerk.session?.id) { _, _ in clearExportPresentation() }
        .onDisappear {
            exportTask?.cancel()
            discardPreparedExport()
        }
        .confirmationDialog(
            "Export your data?",
            isPresented: $showExportConfirm,
            titleVisibility: .visible
        ) {
            Button("Export after device check") {
                guard let captured = pendingExportContext else { return }
                pendingExportContext = nil
                exportTask = Task { await exportWithReauth(captured) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The file contains only your portable data. Confirm with Face ID, Touch ID, or your device passcode when asked.")
        }

    }

    private func clearExportPresentation() {
        exportTask?.cancel(); exportTask = nil
        discardPreparedExport()
        exportError = nil; showExportConfirm = false; pendingExportContext = nil
    }

    private func discardPreparedExport() {
        if let preparedExport { try? environment.librarySync.discardPreparedExport(preparedExport) }
        preparedExport = nil
    }

    /// Device reauthentication precedes the export whenever the device can
    /// enforce it; the query itself additionally requires a valid Clerk
    /// session, so an expired sign-in forces a fresh sign-in first.
    private func exportWithReauth(_ captured: LibraryWriteContext) async {
        isExporting = true
        defer { isExporting = false }
        do {
            try Task.checkCancellation()
            if let preparedExport { try? environment.librarySync.discardPreparedExport(preparedExport) }
            preparedExport = nil
            let context = LAContext()
            var authError: NSError?
            if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) {
                do {
                    _ = try await context.evaluatePolicy(
                        .deviceOwnerAuthentication,
                        localizedReason: AppLocalization.string("Confirm it is you before exporting your data.", locale: locale)
                    )
                } catch {
                    exportError = "Export cancelled: device check did not pass."
                    return
                }
            }
            let capability = try environment.librarySync.capability(for: captured)
            guard let server = try await environment.convex
                .subscribe(to: "users:exportCurrentUserData", with: ["capability": capability], yielding: LibraryExportValue.self)
                .values.first(where: { _ in true }) else {
                exportError = "Export is unavailable right now."
                return
            }
            try Task.checkCancellation()
            _ = try environment.librarySync.capability(for: captured)
            preparedExport = try await environment.librarySync.preparePortableExport(server: server, context: captured, fileName: SettingsExport.fileName())
            exportError = nil
        } catch is CancellationError { }
        catch {
            exportError = "Export failed. Please try again."
        }
    }
}

// MARK: - Help & support

struct HelpSupportView: View {
    @Environment(\.locale) private var locale
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk
    @State private var recoveringAccount = false

    var body: some View {
        SettingsList("Help & support") {
            if clerk.session == nil && !AppMode.isPrivatePreview {
                Section("Account") {
                    Button {
                        recoveringAccount = true
                    } label: {
                        Label("Forgot password?", systemImage: "key")
                    }
                    .accessibilityIdentifier("settings.help.recover")
                }
            }
            Section {
                SettingsLinkRow(
                    title: "FAQ & guides",
                    subtitle: "hadithly.app",
                    systemImage: "book.pages",
                    destination: SettingsLinks.support
                )
                SettingsLinkRow(
                    title: "Contact support",
                    subtitle: SettingsLinks.supportEmail,
                    systemImage: "envelope",
                    destination: URL(string: "mailto:\(SettingsLinks.supportEmail)?subject=Hadithly%20support")!
                )
                .accessibilityIdentifier("settings.help.contact")
                SettingsLinkRow(
                    title: "Report a translation issue",
                    subtitle: AppLocalization.string("Include the collection and hadith number", locale: locale),
                    systemImage: "exclamationmark.bubble",
                    destination: URL(string: "mailto:\(SettingsLinks.supportEmail)?subject=Translation%20issue")!
                )
                ShareLink(item: URL(string: "https://hadithly.app")!) {
                    HStack(spacing: Theme.Spacing.md) {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 26)
                        Text("Share Hadithly")
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.help.share")
            }
        }
        .navigationDestination(isPresented: $recoveringAccount) {
            SignInView(
                onAuthenticated: {
                    await environment.completeSignIn()
                    recoveringAccount = false
                },
                onDismiss: { recoveringAccount = false },
                embeddedInNavigation: true,
                recoveringAccount: true
            )
        }
    }
}

// MARK: - About & legal

struct AboutLegalView: View {
    @Environment(AppEnvironment.self) private var environment
    @ScaledMetric(relativeTo: .subheadline) private var wordmarkWidth = 107.0

    var body: some View {
        SettingsList("About & legal") {
            Section {
                LabeledContent("Version", value: SettingsLinks.appVersion)
                Text("A quiet reader for the seven major hadith collections. Arabic text is licensed from its sources; AI translations are always labeled.")
                .appFont(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            } header: {
                Image("HadithlyWordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: wordmarkWidth)
                    .accessibilityLabel(Text(verbatim: "Hadithly"))
            }

            Section("Legal") {
                if let privacyURL = environment.config.privacyPolicyURL {
                    Link("Privacy Policy", destination: privacyURL)
                } else {
                    Link("Privacy Policy", destination: SettingsLinks.privacy)
                }
                if let termsURL = environment.config.termsOfUseURL {
                    Link("Terms of Use", destination: termsURL)
                } else {
                    Link("Terms of Use", destination: SettingsLinks.terms)
                }
            }
        }

    }
}

enum ProfileNotice: String, CaseIterable {
    case nameSaved = "Name saved."
    case nameFailed = "Could not save your name. Please try again."
    case tooShort = "Usernames need at least 3 characters."
    case usernameSaved = "Username saved."
    case unavailable = "That username is not available."
    case retry = "This action could not be completed. Please try again."

    static func usernameFailure(code: String?) -> Self {
        switch code {
        case "form_username_in_use", "form_identifier_exists": return .unavailable
        default: return .retry
        }
    }
}

struct ProfileStatusNotice: View {
    let source: String
    var body: some View {
        Group {
            if ProfileNotice(rawValue: source) != nil {
                Text(LocalizedStringKey(source))
            } else {
                RuntimeStatusNotice(source: source)
            }
        }
        .appFont(.footnote)
        .foregroundStyle(Theme.textSecondary)
        .accessibilityIdentifier("settings.profile.notice")
    }
}

#if DEBUG
struct ProfileNoticeCopyAuditFixture: View {
    @State private var index = 0
    @State private var name = "Original %lld %@ اسم"
    private let notices = ProfileNotice.allCases.map(\.rawValue)
    var body: some View {
        SettingsList("Profile") {
            Section {
                TextField("First name", text: $name).accessibilityIdentifier("profileAudit.name")
                ProfileStatusNotice(source: notices[index])
                Button("Next fixture notice") { index = (index + 1) % notices.count }
                    .accessibilityIdentifier("profileAudit.next")
            }
        }
    }
}
#endif

enum OfflineCopy {
    static let keys: [String] = [
        "Temporary cache cleared.",
        "Deleted the %@ files. Your saved items and positions stay.",
        "Not downloaded",
        "Waiting to download…",
        "Downloading… %lld%%",
        "Paused — resumes where it stopped.",
        "Checking the file…",
        "Downloaded",
        "update available",
        "translation outdated",
        "%@ translation available",
        "Needs Hadithly %@ or newer.",
        "You're offline. Showing your downloaded content.",
        "Could not check for updates. Your downloads keep working offline.",
        "Pick a translation language first.",
        "No offline file is published for this collection yet.",
        "Update Hadithly to download this collection.",
        "The server offers an older file than your installed copy. Your copy stays active.",
        "Not enough storage: need %@, %@ free.",
        "You're offline. Reconnect and retry — your installed copy still works.",
        "Could not reach the server. Try again when you are online.",
        "The download link is invalid. Try again.",
        "The download was interrupted. Your installed copy still works.",
        "The new file is missing %lld of your saved hadiths. Your copy stays active.",
        "The file failed its checksum. Your installed copy still works.",
        "This file needs a newer Hadithly. Update the app and try again.",
        "This translation does not match the installed Arabic file.",
        "This file's license could not be verified.",
        "This file failed validation. Your installed copy still works.",
        "Download failed.",
        "Wi-Fi only"
    ]
    static func removed(_ name: String, locale: Locale) -> String {
        AppLocalization.format("Deleted the %@ files. Your saved items and positions stay.", locale: locale, "\u{2068}" + name + "\u{2069}")
    }
    static func message(_ source: String, locale: Locale) -> String {
        if keys.contains(source), !source.contains("%@"), !source.contains("%lld") {
            return AppLocalization.string(source, locale: locale)
        }
        if source.hasPrefix("Could not check for updates ("), source.hasSuffix("). Your downloads keep working offline.") {
            return AppLocalization.string("Could not check for updates. Your downloads keep working offline.", locale: locale)
        }
        let storage = #"^Not enough storage: need ([0-9.]+ [A-Z]+), ([0-9.]+ [A-Z]+) free\.$"#
        if let values = captures(storage, source), values.count == 2 {
            return AppLocalization.format("Not enough storage: need %@, %@ free.", locale: locale, values[0], values[1])
        }
        if let values = captures(#"^The new file is missing ([0-9]+) of your saved hadiths\. Your copy stays active\.$"#, source),
           let count = Int(values[0]) {
            return AppLocalization.format("The new file is missing %lld of your saved hadiths. Your copy stays active.", locale: locale, count)
        }
        return AppLocalization.string("Download failed.", locale: locale)
    }
    private static func captures(_ pattern: String, _ source: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) else { return nil }
        return (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: source).map { String(source[$0]) } }
    }
}

struct OfflineStatusNotice: View {
    @Environment(\.locale) private var locale
    let source: String
    var body: some View {
        Text(OfflineCopy.message(source, locale: locale)).appFont(.caption).foregroundStyle(Theme.textSecondary)
            .accessibilityIdentifier("settings.offline.notice")
    }
}

#if DEBUG
struct OfflineNoticeCopyAuditFixture: View {
    @Environment(\.locale) private var locale
    @State private var index = 0
    @State private var callbacks = 0
    private let name = "Original %lld %@ اسم"
    var body: some View {
        SettingsList("Offline storage") {
            Section {
                Text(name).accessibilityIdentifier("offlineAudit.name")
                Text(rendered).appFont(.caption).foregroundStyle(Theme.textSecondary).accessibilityIdentifier(
                    "offlineAudit.notice")
                Button("Next fixture notice") { index = (index + 1) % OfflineCopy.keys.count }
                    .accessibilityIdentifier("offlineAudit.next")
                Button("Local callback") { callbacks += 1 }.accessibilityIdentifier("offlineAudit.callback")
                Text(String(callbacks)).accessibilityIdentifier("offlineAudit.callbacks")
            }
        }
    }
    private var rendered: String {
        let key = OfflineCopy.keys[index]
        switch index {
        case 0: return OfflineCopy.message(key, locale: locale)
        case 1: return OfflineCopy.removed(name, locale: locale)
        case 4: return AppLocalization.format(key, locale: locale, 42)
        case 10: return AppLocalization.format(key, locale: locale, "12 MB")
        case 11: return AppLocalization.format(key, locale: locale, "2.0")
        case 18: return OfflineCopy.message("Not enough storage: need 12 MB, 8 MB free.", locale: locale)
        case 23: return OfflineCopy.message("The new file is missing 2 of your saved hadiths. Your copy stays active.", locale: locale)
        default: return OfflineCopy.message(key, locale: locale)
        }
    }
}
#endif
