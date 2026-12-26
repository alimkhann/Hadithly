import ClerkKit
import ConvexMobile
import ImageIO
import LocalAuthentication
import PhotosUI
import StoreKit
import SwiftUI
import UserNotifications

// MARK: - Shared pieces (native)

// Settings follows the actual current app or Reader palette. Semantic
// destructive and success colors retain their meaning.
private struct SettingsPane: View {
    @Environment(\.readerPalette) private var palette

    var body: some View { palette.surface }
}

private struct SettingsRowAppearance: ViewModifier {
    @Environment(\.readerPalette) private var palette
    func body(content: Content) -> some View {
        content.listRowBackground(SettingsPane())
            .listRowSeparatorTint(palette.textPrimary.opacity(0.07))
            .listSectionSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 9, leading: 16, bottom: 9, trailing: 16))
    }
}

extension View {
    func scenicSettingsRows() -> some View { modifier(SettingsRowAppearance()) }

    func scenicSettingsList(reader: Bool = false) -> some View {
        scrollContentBackground(.hidden)
            .contentMargins(.top, 0, for: .scrollContent)
            .settingsSoftTopScrollEdge()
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
            SettingsHeadingRow(title: title)
            content.scenicSettingsRows()
        }
        .listStyle(.insetGrouped)
        .toggleStyle(SettingsToggleStyle())
        .scenicSettingsList(reader: usesReaderSeparators)
        .settingsNavigationChrome()
    }
}

struct SettingsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) {
            configuration.label
        }
        .toggleStyle(.switch)
        .tint(Theme.brand)
    }
}

/// Full contextual disclosure without making secondary detail the default
/// layout. SwiftUI supplies the expandable control and VoiceOver state.
struct SettingsDisclosure<Content: View>: View {
    let title: LocalizedStringKey
    let identifier: String
    let content: Content
    @Environment(\.readerPalette) private var palette
    @State private var expanded = false

    init(_ title: LocalizedStringKey, identifier: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.identifier = identifier
        self.content = content()
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                content
            }
            .appFont(.footnote)
            .foregroundStyle(palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
            .accessibilityElement(children: .contain)
        } label: {
            Text(title).appFont(.subheadline, weight: .medium)
                .foregroundStyle(palette.textSecondary)
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityIdentifier(identifier + ".label")
        }
        .tint(palette.textSecondary)
        .accessibilityIdentifier(identifier)
    }
}

private struct SettingsLinkRow: View {
    @Environment(\.readerPalette) private var palette
    let title: LocalizedStringKey
    let subtitle: String?
    let systemImage: String
    let destination: URL

    var body: some View {
        Link(destination: destination) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: systemImage)
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(palette.textPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .appFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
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

enum ProfileAvatarStyle: String, CaseIterable, Identifiable {
    case initials, person, photo, google
    var id: String { rawValue }
    static let metadataKey = "hadithlyAvatarStyle"

    static func current(_ user: ClerkKit.User?) -> Self {
        guard let user else { return .person }
        if case .object(let metadata)? = user.unsafeMetadata,
            case .string(let raw)? = metadata[metadataKey], let style = Self(rawValue: raw)
        {
            return style == .google && googleURL(user) == nil ? .initials : style
        }
        if let google = googleURL(user), safeURL(user.imageUrl, google: true) == google { return .google }
        return user.hasImage ? .photo : .initials
    }

    static func googleURL(_ user: ClerkKit.User?) -> URL? {
        user?.verifiedExternalAccounts.filter { $0.provider == "google" || $0.provider == "oauth_google" }
            .sorted { $0.id < $1.id }.compactMap { safeURL($0.imageUrl, google: true) }.first
    }

    static func safeURL(_ value: String?, google: Bool = false) -> URL? {
        guard let value, let url = URL(string: value), url.scheme == "https", url.user == nil, url.password == nil,
            let host = url.host?.lowercased(),
            ["img.clerk.com", "images.clerk.dev"].contains(host) || (google && host == "lh3.googleusercontent.com")
        else { return nil }
        return url
    }

    var title: LocalizedStringKey {
        switch self {
        case .initials: "Initials"
        case .person: "Default icon"
        case .photo: "Choose photo"
        case .google: "Google photo"
        }
    }
}

/// One account-scoped image store for the profile and its moving avatar.
@MainActor @Observable
private final class ProfileAvatarImages {
    private var owner: String?
    private var images: [URL: UIImage] = [:]

    func image(for user: ClerkKit.User?, style: ProfileAvatarStyle) -> UIImage? {
        guard owner == user?.id, let url = url(for: user, style: style) else { return nil }
        return images[url]
    }

    private func url(for user: ClerkKit.User?, style: ProfileAvatarStyle) -> URL? {
        switch style {
        case .google: ProfileAvatarStyle.googleURL(user)
        case .photo: ProfileAvatarStyle.safeURL(user?.imageUrl)
        default: nil
        }
    }

    func remember(_ image: UIImage, for user: ClerkKit.User, style: ProfileAvatarStyle) {
        guard owner == user.id, let url = url(for: user, style: style) else { return }
        images[url] = image
    }

    func load(_ user: ClerkKit.User?) async {
        let id = user?.id
        if owner != id {
            owner = id
            images.removeAll()
        }
        guard let id else { return }
        let urls = Set([url(for: user, style: .photo), url(for: user, style: .google)].compactMap { $0 })
        for url in urls where images[url] == nil {
            guard !Task.isCancelled, owner == id else { return }
            if let (data, response) = try? await URLSession.shared.data(from: url),
                let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                data.count <= 8 * 1024 * 1024, let image = UIImage(data: data),
                !Task.isCancelled, owner == id
            {
                images[url] = image
            }
        }
    }
}

struct ProfileAvatarContent: View {
    let user: ClerkKit.User?
    let style: ProfileAvatarStyle
    let diameter: CGFloat
    var preview: UIImage? = nil
    var sharedImage: UIImage? = nil
    var usesSharedImage = false
    @Environment(\.readerPalette) private var palette

    var body: some View {
        Group {
            if style == .photo, let preview {
                Image(uiImage: preview).resizable().scaledToFill()
            } else if let sharedImage {
                Image(uiImage: sharedImage).resizable().scaledToFill()
            } else if !usesSharedImage,
                let url = style == .google
                    ? ProfileAvatarStyle.googleURL(user)
                    : (style == .photo ? ProfileAvatarStyle.safeURL(user?.imageUrl) : nil)
            {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { placeholder }
                }
            } else {
                placeholder
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    @ViewBuilder private var placeholder: some View {
        if style == .initials || ((style == .photo || style == .google) && user != nil) {
            let name = [user?.firstName, user?.lastName].compactMap { $0 }.joined(separator: " ")
            let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
                .uppercased()
            if !letters.isEmpty {
                Text(letters).appFont(scaledSize: diameter * 0.36, weight: .semibold).foregroundStyle(
                    palette.textPrimary)
            } else {
                person
            }
        } else {
            person
        }
    }
    private var person: some View {
        Image(systemName: "person.fill").font(.system(size: diameter * 0.39, weight: .medium))
            .foregroundStyle(palette.textPrimary)
    }
}

extension View {
    @ViewBuilder fileprivate func profileAvatarGlass(interactive: Bool) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: Circle())
        } else {
            self.background(.regularMaterial, in: Circle())
        }
    }
}

private struct ProfileAvatarPresentation {
    let user: ClerkKit.User
    let owner: LibrarySyncSession
    let frame: CGRect
    let style: ProfileAvatarStyle
    let image: UIImage?
}

struct ProfileIdentityHeader: View {
    let account: ClerkKit.User?
    let owner: LibrarySyncSession?
    let confirmedGuest: Bool
    let onSignIn: () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.accessibilityReduceTransparency) private var opaqueName
    @Environment(\.colorSchemeContrast) private var nameContrast
    @State private var editedUser: ClerkKit.User?
    @State private var editing = false
    @State private var nameDraft = ""
    @State private var saving = false
    @State private var notice: String?
    @State private var showAvatar = false
    @State private var avatarInFlight = false
    @State private var avatarTicket: ProfileAvatarPresentation?
    @State private var avatarFrame: CGRect = .zero
    @State private var avatarImages = ProfileAvatarImages()
    @FocusState private var focused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var avatarSize = 112.0
    @ScaledMetric(relativeTo: .largeTitle) private var nameSize = 40.0

    private var user: ClerkKit.User? { editedUser?.id == account?.id ? (editedUser ?? account) : account }
    private var name: String {
        guard let user else { return AppLocalization.string(confirmedGuest ? "Guest" : "Account", locale: locale) }
        let full = [user.firstName, user.lastName].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        return full.isEmpty ? (user.username ?? AppLocalization.string("Account", locale: locale)) : full
    }
    private var canEdit: Bool { owner != nil && owner == currentLibrarySession() && user?.id == owner?.subject }

    var body: some View {
        VStack(spacing: 8) {
            Button {
                AppHaptics.selection()
                if canEdit {
                    if editing { closeName() }
                    presentAvatar(true)
                } else if confirmedGuest {
                    onSignIn()
                }
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    ProfileAvatarContent(
                        user: user, style: ProfileAvatarStyle.current(user), diameter: min(avatarSize, 148) - 16,
                        sharedImage: avatarImages.image(for: user, style: ProfileAvatarStyle.current(user)),
                        usesSharedImage: true
                    )
                    .padding(8)
                    .profileAvatarGlass(interactive: true)
                    if canEdit {
                        Image(systemName: "pencil").font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.textPrimary).frame(width: 32, height: 32)
                            .profileAvatarGlass(interactive: true)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Circle())
                .opacity(avatarInFlight ? 0 : 1)
            }
            .buttonStyle(.plain)
            .disabled(showAvatar || !canEdit && !confirmedGuest || saving)
            .accessibilityLabel(canEdit ? Text("Edit profile") : Text("Sign in"))
            .accessibilityIdentifier(canEdit ? "settings.profile.changePhoto" : "profile.avatar.signin")
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                avatarFrame = $0
            }

            if editing && canEdit {
                TextField("Name", text: $nameDraft)
                    .appFont(.largeTitle, scaledSize: nameSize, weight: .bold)
                    .foregroundStyle(palette.textPrimary).multilineTextAlignment(.center)
                    .textContentType(.name).submitLabel(.done).focused($focused)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(saving).accessibilityIdentifier("settings.profile.nameField")
                    .onSubmit { Task { await saveName() } }
                    .task {
                        await Task.yield()
                        if editing { focused = true }
                    }
            } else if canEdit {
                Button {
                    guard canEdit else { return }
                    nameDraft = name
                    notice = nil
                    AppHaptics.selection()
                    editing = true
                } label: {
                    nameLabel.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .accessibilityValue(Text(user?.primaryEmailAddress?.emailAddress ?? ""))
                .accessibilityIdentifier("settings.row.profile")
            } else {
                nameLabel
            }
            if let user, canEdit {
                if user.createdAt.timeIntervalSince1970 > 0, user.createdAt <= Date() {
                    let date = user.createdAt.formatted(.dateTime.month(.wide).year().locale(locale))
                    Text("Member since \(date)").appFont(.caption).foregroundStyle(palette.textSecondary)
                }
                ConnectedSignInProviders(accounts: user.externalAccounts)
            } else if confirmedGuest {
                Button(action: onSignIn) {
                    Text("Sign in").appFont(.subheadline, weight: .semibold)
                        .foregroundStyle(palette.onInteractive).padding(.horizontal, 20).frame(minHeight: 44)
                        .background(palette.interactive, in: Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("settings.signin")
            }
            if let notice { ProfileStatusNotice(source: notice) }
        }
        .padding(.bottom, 8).frame(maxWidth: .infinity)
        .task(
            id: "\(user?.id ?? "")|\(user?.imageUrl ?? "")|\(ProfileAvatarStyle.googleURL(user)?.absoluteString ?? "")"
        ) {
            await avatarImages.load(user)
        }
        .onChange(of: account) { _, next in if next != editedUser { editedUser = nil } }
        .onDisappear { if editing && !saving { closeName() } }
        .fullScreenCover(
            isPresented: $showAvatar,
            onDismiss: {
                avatarInFlight = false
                avatarTicket = nil
            },
            content: {
                if let ticket = avatarTicket, currentLibrarySession() == ticket.owner {
                    ProfileAvatarSheet(
                        ticket: ticket, images: avatarImages, onFlightStart: { avatarInFlight = true },
                        onClose: { presentAvatar(false) },
                        onSave: { updated in
                            if currentLibrarySession() == ticket.owner { editedUser = updated }
                        }
                    )
                    .presentationBackground(.clear)
                } else {
                    Color.clear.task { presentAvatar(false) }
                }
            }
        )
    }

    private func presentAvatar(_ open: Bool) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if open {
                guard let user, let owner, canEdit else { return }
                let style = ProfileAvatarStyle.current(user)
                avatarTicket = ProfileAvatarPresentation(
                    user: user, owner: owner, frame: avatarFrame,
                    style: style, image: avatarImages.image(for: user, style: style))
                showAvatar = true
            } else {
                avatarInFlight = false
                showAvatar = false
            }
        }
    }

    private var nameLabel: some View {
        let label = Text(name).appFont(.largeTitle, scaledSize: nameSize, weight: .bold)
            .multilineTextAlignment(.center)
        return label.foregroundStyle(
            canEdit && !opaqueName && nameContrast != .increased ? Color.clear : palette.textPrimary
        )
        .overlay {
            if canEdit && !opaqueName && nameContrast != .increased {
                Rectangle().fill(.regularMaterial)
                    .overlay {
                        LinearGradient(
                            colors: [
                                palette.textPrimary.opacity(0.82), palette.textPrimary.opacity(0.48),
                                palette.textPrimary.opacity(0.74),
                            ],
                            startPoint: .top, endPoint: .bottom)
                    }
                    .mask(label.foregroundStyle(.white))
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }.accessibilityAddTraits(.isHeader)
    }
    private func closeName() {
        focused = false
        editing = false
    }
    private func saveName() async {
        guard let owner, let user, canEdit, !saving else { return }
        let normalized = nameDraft.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !normalized.isEmpty else {
            closeName()
            return
        }
        guard normalized != name.split(whereSeparator: \.isWhitespace).joined(separator: " ") else {
            closeName()
            return
        }
        let parts = normalized.split(separator: " ", maxSplits: 1).map(String.init)
        saving = true
        notice = nil
        defer { saving = false }
        do {
            let updated = try await user.update(.init(firstName: parts[0], lastName: parts.count > 1 ? parts[1] : ""))
            guard currentLibrarySession() == owner else { return }
            editedUser = updated
            closeName()
        } catch { if currentLibrarySession() == owner { notice = ProfileNotice.nameFailed.rawValue } }
    }
}

private struct ProfileAvatarSheet: View {
    let ticket: ProfileAvatarPresentation
    let images: ProfileAvatarImages
    let onFlightStart: () -> Void
    let onClose: () -> Void
    let onSave: (ClerkKit.User) -> Void
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var direction
    @State private var opened = false
    @State private var closing = false
    @State private var flightUser: ClerkKit.User?
    @State private var flightStyle: ProfileAvatarStyle?
    @State private var flightPreview: UIImage?
    @State private var flightImage: UIImage?
    @State private var selection: ProfileAvatarStyle
    @State private var carouselDrag: CGFloat = 0
    @GestureState private var carouselTouch = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var preview: UIImage?
    @State private var busy = false
    @State private var loading = false
    @State private var notice: String?
    init(
        ticket: ProfileAvatarPresentation, images: ProfileAvatarImages, onFlightStart: @escaping () -> Void,
        onClose: @escaping () -> Void, onSave: @escaping (ClerkKit.User) -> Void
    ) {
        self.ticket = ticket
        self.images = images
        self.onFlightStart = onFlightStart
        self.onClose = onClose
        self.onSave = onSave
        _selection = State(initialValue: ticket.style)
    }
    private var user: ClerkKit.User { ticket.user }
    private var owner: LibrarySyncSession { ticket.owner }
    private var sourceFrame: CGRect { ticket.frame }
    private var style: ProfileAvatarStyle { selection }
    private var options: [ProfileAvatarStyle] {
        [.initials, .person, .photo] + (ProfileAvatarStyle.googleURL(user) == nil ? [] : [.google])
    }
    private var canSave: Bool {
        !busy && !loading && currentLibrarySession() == owner && (style != .photo || photoData != nil || user.hasImage)
    }
    var body: some View {
        GeometryReader { proxy in
            let width = min(proxy.size.width - 16, 520)
            let height = min(proxy.size.height * 0.62, 580)
            let sheet = CGRect(
                x: (proxy.size.width - width) / 2, y: proxy.size.height - 10 - height, width: width, height: height)
            let source =
                sourceFrame.isEmpty
                ? CGRect(x: sheet.midX - 56, y: proxy.size.height * 0.19 - 56, width: 112, height: 112) : sourceFrame
            let scale = min(1, height / 540)
            let diameter = 142 * scale
            let destination = CGRect(
                x: sheet.midX - diameter / 2, y: sheet.minY + 40 + 143 * scale - diameter / 2, width: diameter,
                height: diameter)
            AvatarSheetMorph(
                progress: opened ? 1 : 0, source: source, sheet: sheet, destination: destination,
                reducedMotion: reducedMotion || dynamicTypeSize.isAccessibilitySize,
                reduceTransparency: reduceTransparency,
                palette: palette, onBackdrop: { if !busy { close() } },
                panel: { handoff in
                    panel(width: width, height: height, avatarHandoff: handoff)
                },
                hero: { amount in
                    ZStack {
                        Circle().fill(palette.surfaceElevated.opacity(Double(amount)))
                            .profileAvatarGlass(interactive: false)
                        Circle().strokeBorder(palette.textPrimary.opacity(0.10), lineWidth: 1)
                        ProfileAvatarContent(
                            user: flightUser ?? user, style: flightStyle ?? ticket.style,
                            diameter: diameter
                                * ((max(1, source.width - 16) / max(1, source.width)) * (1 - amount) + 0.79 * amount),
                            preview: flightPreview,
                            sharedImage: closing ? flightImage : ticket.image,
                            usesSharedImage: true)
                    }.frame(width: diameter, height: diameter)
                }
            )
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { if !busy { close() } }
        }.ignoresSafeArea()
            .foregroundStyle(palette.textPrimary)
            .interactiveDismissDisabled(true)
            .task {
                onFlightStart()
                // Establish the source pose on a presented frame before the flight.
                try? await Task.sleep(for: .milliseconds(17))
                guard !Task.isCancelled else { return }
                withAnimation(
                    reducedMotion ? .easeOut(duration: 0.12) : .timingCurve(0.20, 0.75, 0.20, 1, duration: 0.37)
                ) { opened = true }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    loading = true
                    defer { loading = false }
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self),
                            data.count <= 30 * 1024 * 1024,
                            let source = CGImageSourceCreateWithData(data as CFData, nil),
                            let image = CGImageSourceCreateThumbnailAtIndex(
                                source, 0,
                                [
                                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                                    kCGImageSourceCreateThumbnailWithTransform: true,
                                    kCGImageSourceThumbnailMaxPixelSize: 1024,
                                ] as CFDictionary),
                            let compressed = UIImage(cgImage: image).jpegData(compressionQuality: 0.88),
                            currentLibrarySession() == owner
                        else {
                            notice = "Could not read that photo."
                            return
                        }
                        photoData = compressed
                        preview = UIImage(cgImage: image)
                        selection = .photo
                        notice = nil
                    } catch { if currentLibrarySession() == owner { notice = "Could not read that photo." } }
                }
            }
    }
    private func panel(width: CGFloat, height: CGFloat, avatarHandoff: CGFloat) -> some View {
        let scale = min(1, height / 540)
        let spacing = max(8, 18 * scale)
        return VStack(spacing: 0) {
            HStack {
                Text("Profile photo").appFont(.title2, weight: .bold)
                Spacer()
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 40, height: 40)
                        .readerControlSurface(in: Circle())
                }
                .buttonStyle(.plain).accessibilityLabel("Close").disabled(busy)
            }.frame(height: dynamicTypeSize.isAccessibilitySize ? nil : 40)
                .padding(.horizontal, 22).padding(.top, 18 * scale)
            if dynamicTypeSize.isAccessibilitySize || height < 400 {
                ScrollView { avatarChoices(scale: scale, avatarHandoff: avatarHandoff) }
                    .scrollIndicators(.hidden).sheetTopEdgeBlur()
            } else {
                avatarChoices(scale: scale, avatarHandoff: avatarHandoff)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            Group {
                if style == .photo && photoData == nil && !user.hasImage {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        primaryLabel("Choose photo", symbol: "photo.on.rectangle")
                    }
                    .buttonStyle(.plain).disabled(busy || loading)
                } else {
                    Button {
                        Task { await save() }
                    } label: {
                        primaryLabel("Save")
                    }
                    .buttonStyle(.plain).disabled(!canSave).accessibilityIdentifier("profile.avatar.save")
                }
            }.padding(.horizontal, 19).padding(.top, spacing).padding(.bottom, 62 * scale)
        }
    }

    private func avatarChoices(scale: CGFloat, avatarHandoff: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 45 * scale).accessibilityHidden(true)
            carousel(diameter: 142 * scale, height: 160 * scale, transition: avatarHandoff)
            Color.clear.frame(height: 28 * scale).accessibilityHidden(true)
            Text(style.title).appFont(.title2, weight: .bold).multilineTextAlignment(.center)
                .id(style).transition(.opacity.combined(with: .offset(y: reducedMotion ? 0 : 5)))
                .animation(reducedMotion ? nil : .easeInOut(duration: 0.18), value: style)
                .frame(minHeight: 48 * scale)
            if style == .photo && (photoData != nil || user.hasImage) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label("Choose photo", systemImage: "photo.on.rectangle")
                        .appFont(.footnote, weight: .semibold).foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(palette.surfaceElevated, in: Capsule())
                }.buttonStyle(.plain).disabled(busy || loading)
            } else {
                Color.clear.frame(height: 44 * scale).accessibilityHidden(true)
            }
            if let notice { ProfileStatusNotice(source: notice).padding(.horizontal, 18) }
        }.frame(maxWidth: .infinity)
    }

    private func carousel(diameter: CGFloat, height: CGFloat, transition: CGFloat) -> some View {
        GeometryReader { proxy in
            let step = min(diameter, proxy.size.width * 0.40)
            let selectedIndex = options.firstIndex(of: style) ?? 0
            let sign: CGFloat = direction == .rightToLeft ? -1 : 1
            let ownsCenter = transition >= 0.999
            let neighborReveal = min(1, max(0, (transition - 0.72) / 0.25))
            ZStack {
                Circle().fill(palette.surfaceElevated).frame(width: diameter, height: diameter)
                    .profileAvatarGlass(interactive: true)
                    .overlay { Circle().strokeBorder(palette.textPrimary.opacity(0.10), lineWidth: 1) }
                    .opacity(ownsCenter ? 1 : 0)
                ForEach(Array(options.enumerated()), id: \.element) { index, item in
                    let distance = CGFloat(index - selectedIndex) + carouselDrag * sign / max(1, step)
                    Button {
                        choose(item)
                    } label: {
                        Group {
                            if item == .photo && preview == nil && !user.hasImage {
                                Image(systemName: "photo.on.rectangle").font(
                                    .system(size: diameter * 0.34, weight: .medium))
                            } else {
                                ProfileAvatarContent(
                                    user: user, style: item, diameter: diameter * 0.79, preview: preview,
                                    sharedImage: images.image(for: user, style: item), usesSharedImage: true)
                            }
                        }
                        .frame(width: step, height: height)
                        .scaleEffect(reducedMotion ? 1 : 1 - 0.48 * min(abs(distance), 1))
                        .opacity(
                            abs(distance) > 1.55
                                ? 0
                                : (1 - 0.46 * min(abs(distance), 1))
                                    * (item == style ? (ownsCenter ? 1 : 0) : neighborReveal)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: distance * step * sign)
                    .allowsHitTesting(ownsCenter && abs(distance) < 1.5)
                    .accessibilityHidden(abs(index - selectedIndex) > 1)
                    .accessibilityLabel(Text(item.title))
                    .accessibilityAddTraits(style == item ? .isSelected : [])
                    .accessibilityIdentifier("profile.avatar.\(item.rawValue)")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .clipped()
            .highPriorityGesture(
                DragGesture(minimumDistance: 3)
                    .updating($carouselTouch) { _, active, _ in active = true }
                    .onChanged { value in
                        let delta = value.translation.width * sign
                        let lower = -CGFloat(options.count - 1 - selectedIndex) * step
                        let upper = CGFloat(selectedIndex) * step
                        let limited = min(upper, max(lower, delta))
                        let elastic = limited + (delta - limited) * 0.24
                        var transaction = Transaction(animation: nil)
                        transaction.disablesAnimations = true
                        withTransaction(transaction) { carouselDrag = elastic * sign }
                    }
                    .onEnded { value in
                        let delta = value.translation.width * sign
                        let projected = value.predictedEndTranslation.width * sign
                        let travel = abs(delta) > step * 0.16 || abs(projected) > step * 0.22
                        let pages = travel ? max(1, min(2, Int((abs(projected) / step).rounded()))) : 0
                        let next = min(options.count - 1, max(0, selectedIndex + (projected < 0 ? pages : -pages)))
                        if options[next] != selection { AppHaptics.selection() }
                        withAnimation(reducedMotion ? nil : .snappy(duration: 0.30, extraBounce: 0.02)) {
                            selection = options[next]
                            carouselDrag = 0
                        }
                    }
            )
            .onChange(of: carouselTouch) { _, active in
                if !active && carouselDrag != 0 {
                    withAnimation(reducedMotion ? nil : .snappy(duration: 0.24)) { carouselDrag = 0 }
                }
            }
            .disabled(busy || loading || closing || !ownsCenter)
            .accessibilityAdjustableAction { direction in
                let next = selectedIndex + (direction == .increment ? 1 : -1)
                if options.indices.contains(next) { choose(options[next]) }
            }
        }.frame(height: height)
    }

    private func choose(_ next: ProfileAvatarStyle) {
        guard !busy, !loading, next != selection else { return }
        AppHaptics.selection()
        withAnimation(reducedMotion ? nil : .snappy(duration: 0.28)) { selection = next }
    }

    private func primaryLabel(_ title: LocalizedStringKey, symbol: String? = nil) -> some View {
        Group {
            if busy || loading {
                ProgressView()
            } else if let symbol {
                Label(title, systemImage: symbol).appFont(.headline)
            } else {
                Text(title).appFont(.headline)
            }
        }.frame(maxWidth: .infinity, minHeight: 52).foregroundStyle(palette.onInteractive)
            .background(palette.interactive.opacity(busy || loading ? 0.38 : 1), in: Capsule())
    }

    private func close(saved: ClerkKit.User? = nil) {
        guard !closing else { return }
        closing = true
        let returnStyle = saved == nil ? ticket.style : style
        let returnUser = saved ?? user
        flightUser = returnUser
        flightStyle = returnStyle
        flightPreview = saved != nil && returnStyle == .photo ? preview : nil
        flightImage = images.image(for: returnUser, style: returnStyle)
        // Cancel restores the original selection before contraction, so the
        // central avatar and flight are never different images.
        if saved == nil, selection != returnStyle {
            withAnimation(reducedMotion ? nil : .snappy(duration: 0.20), completionCriteria: .logicallyComplete) {
                selection = returnStyle
                carouselDrag = 0
            } completion: {
                contract()
            }
        } else {
            contract()
        }
    }

    private func contract() {
        withAnimation(
            reducedMotion ? .easeOut(duration: 0.10) : .timingCurve(0.35, 0, 0.7, 1, duration: 0.32),
            completionCriteria: .logicallyComplete
        ) {
            opened = false
        } completion: {
            onClose()
        }
    }
    private func save() async {
        guard canSave else { return }
        busy = true
        defer { busy = false }
        notice = nil
        do {
            if style == .photo, let data = photoData {
                let uploaded = try await ProfilePhotoChange.upload(
                    owner: owner, current: currentLibrarySession,
                    load: { data }, send: { _ = try await user.setProfileImage(imageData: $0) })
                guard uploaded != nil, currentLibrarySession() == owner else { return }
            }
            guard currentLibrarySession() == owner else { return }
            let updated = try await user.updateMetadata(
                unsafeMetadata: .object([ProfileAvatarStyle.metadataKey: .string(style.rawValue)]))
            guard currentLibrarySession() == owner else { return }
            if style == .photo, let preview { images.remember(preview, for: updated, style: .photo) }
            onSave(updated)
            close(saved: updated)
        } catch { if currentLibrarySession() == owner { notice = "Could not update your photo. Please try again." } }
    }
}

private struct AvatarSheetMorph<Panel: View, Hero: View>: View, Animatable {
    var progress: CGFloat
    let source: CGRect
    let sheet: CGRect
    let destination: CGRect
    let reducedMotion: Bool
    let reduceTransparency: Bool
    let palette: ReaderPalette
    let onBackdrop: () -> Void
    @ViewBuilder let panel: (CGFloat) -> Panel
    @ViewBuilder let hero: (CGFloat) -> Hero
    @GestureState private var touching = false

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    private func mix(_ a: CGFloat, _ b: CGFloat, _ p: CGFloat) -> CGFloat { a + (b - a) * p }
    private func ramp(_ lo: CGFloat, _ hi: CGFloat, _ p: CGFloat) -> CGFloat {
        let x = min(1, max(0, (p - lo) / (hi - lo)))
        return x * x * (3 - 2 * x)
    }
    var body: some View {
        let p = min(1, max(0, progress))
        let travel = reducedMotion ? 1 : p
        let reveal = reducedMotion ? 1 : ramp(0.08, 1, p)
        let handoff = reducedMotion ? 1 : p
        let centerOwnedByPanel = handoff >= 0.999
        let cover = CGPoint(x: mix(source.midX, sheet.midX, travel), y: mix(source.midY, sheet.midY, travel))
        let circle = CGPoint(
            x: mix(source.midX, destination.midX, travel), y: mix(source.midY, destination.midY, travel))
        let revealWidth = mix(source.width, sheet.width, reveal)
        let revealHeight = mix(source.height, sheet.height, reveal)
        let radius = mix(source.width / 2, 36, reveal)
        let silhouette = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let pressed = touching && p > 0.98 && !reducedMotion
        ZStack {
            Group {
                if reduceTransparency {
                    palette.background.opacity(0.94)
                } else {
                    Rectangle().fill(.ultraThinMaterial).overlay(Color.black.opacity(palette.isDark ? 0.38 : 0.25))
                }
            }.opacity(Double(p)).onTapGesture(perform: onBackdrop)
            ZStack {
                if #available(iOS 26.0, *), !reduceTransparency {
                    Color.clear.glassEffect(.regular.tint(palette.surface.opacity(0.70)).interactive(), in: silhouette)
                } else {
                    silhouette.fill(palette.surface)
                }
                silhouette.strokeBorder(palette.textPrimary.opacity(pressed ? 0.20 : 0.10), lineWidth: 1)
                silhouette.fill(palette.textPrimary.opacity(pressed ? 0.035 : 0))
            }.frame(width: revealWidth, height: revealHeight)
                .scaleEffect(pressed ? 1.014 : 1)
                .animation(.snappy(duration: 0.23), value: pressed)
                .position(cover).opacity(Double(reducedMotion ? p : ramp(0.12, 0.72, p)))
                .allowsHitTesting(false)
            panel(handoff)
                .frame(width: sheet.width, height: sheet.height)
                .scaleEffect(reducedMotion ? 1 : mix(0.80, 1, reveal))
                .position(cover)
                .mask { silhouette.frame(width: revealWidth, height: revealHeight).position(cover) }
                .opacity(Double(reducedMotion ? p : ramp(0.22, 0.86, p)))
                .allowsHitTesting(p > 0.98)
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.06, maximumDistance: 12)
                        .updating($touching) { value, state, _ in state = value })
            if !reducedMotion && !centerOwnedByPanel {
                hero(p).frame(width: destination.width, height: destination.height)
                    .scaleEffect(mix(source.width, destination.width, p) / max(1, destination.width))
                    .position(circle)
                    .transition(.identity)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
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
    @Environment(\.layoutDirection) private var layoutDirection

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
                SettingsContentHeading(key: readerOnly ? "Reader appearance" : "Appearance")
                    .padding(.horizontal, Theme.Spacing.lg)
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
                AppearanceDevicePreview(reader: reader, preferences: preferences)
                    .id(reader)
                    .overlay {
                        GeometryReader { region in
                            Color.clear.contentShape(Rectangle())
                                .simultaneousGesture(
                                    DragGesture(minimumDistance: 24).onEnded { value in
                                        guard
                                            let next = ScenicPreviewSwipe.next(
                                                selected, width: region.size.width, startX: value.startLocation.x,
                                                delta: value.translation, rtl: layoutDirection == .rightToLeft
                                            )
                                        else { return }
                                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) {
                                            selection.wrappedValue = next
                                        }
                                    }
                                )
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityIdentifier("settings.appearance.preview")
                ScenicThemePicker(
                    selection: selection, identifierPrefix: reader ? "settings.readerTheme" : "settings.theme",
                    compact: true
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

            }
            .padding(.top, Theme.Spacing.xs)
            .padding(.bottom, Theme.Spacing.lg)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background {
            display.background.ignoresSafeArea()
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: reader)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: display.isDark)
        .environment(\.readerPalette, display)
        .environment(\.colorScheme, display.isDark ? .dark : .light)
        .foregroundStyle(display.textPrimary)
        .tint(display.interactive)
        .toggleStyle(SettingsToggleStyle())
        .settingsNavigationChrome()
        .scenicShelfEdgeBackOnly()
        .toolbarBackground(.hidden, for: .navigationBar)
    }
}

private struct AppearanceDevicePreview: View {
    let reader: Bool
    let preferences: ReaderPreferences
    @Environment(Clerk.self) private var clerk: Clerk?
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Namespace private var previewNamespace
    @State private var measuredWidth: CGFloat = 340
    @State private var contentHeight: CGFloat = 366
    @State private var arrived = false

    private static let bodyWidth = PreviewHandsetMetrics.bodyWidth
    private static let bodyHeight = PreviewHandsetMetrics.bodyHeight
    private static let screenWidth = PreviewHandsetMetrics.screenWidth
    private static let screenHeight = PreviewHandsetMetrics.screenHeight
    private static let statusHeight: CGFloat = 56
    private var scale: CGFloat { min(340, measuredWidth * 0.84) / Self.bodyWidth }
    private var cropHeight: CGFloat {
        min(reader ? 640 : Self.bodyHeight, max(360, contentHeight + Self.statusHeight + 32))
    }

    var body: some View {
        handset
            .frame(width: Self.bodyWidth, height: cropHeight, alignment: .top)
            .clipped()
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: Self.bodyWidth * scale, height: cropHeight * scale, alignment: .topLeading)
            .modifier(SettingsHandsetBottomFade(height: cropHeight * scale))
            .offset(y: reducedMotion || arrived ? 0 : 80)
            .blur(radius: reducedMotion || arrived ? 0 : 8)
            .opacity(reducedMotion || arrived ? 1 : 0)
            .animation(
                reducedMotion ? nil : .timingCurve(0.20, 0.76, 0.24, 1, duration: 0.48).delay(0.20), value: arrived
            )
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: { width in
                if width > 0 { measuredWidth = width }
            }
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Reader appearance"))
            .accessibilityValue(Text(verbatim: readerPreviewCredit))
            .accessibilityHidden(!reader)
            .onAppear { arrived = true }
    }

    private var readerPreviewCredit: String {
        guard reader, let sample = ReaderAppearanceSample.local else { return "" }
        var credits = [String]()
        if preferences.arabicVisible { credits.append(sample.source.publisher) }
        if preferences.translationVisible,
            let credit = sample.translation(locale: preferences.translationLocale)?.credit,
            !credits.contains(credit)
        {
            credits.append(credit)
        }
        return credits.joined(separator: " · ")
    }

    private var handset: some View {
        NativePreviewHandset { screen }
    }

    private var screen: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack {
                    TimelineView(.everyMinute) { context in
                        Text(context.date, format: .dateTime.hour().minute().locale(locale))
                            .font(.system(size: 15, weight: .semibold))
                            .monospacedDigit()
                    }
                    Spacer()
                    HStack(spacing: 5) {
                        Image(systemName: "cellularbars").font(.system(size: 14, weight: .semibold))
                        Image(systemName: "wifi").font(.system(size: 15, weight: .semibold))
                        Image(systemName: "battery.100percent").font(.system(size: 20, weight: .medium))
                    }
                }
                .padding(.horizontal, 38)
                Capsule().fill(.black).frame(width: 116, height: 32)
            }
            .frame(height: Self.statusHeight)
            Group {
                if reader {
                    ReaderAppearancePagePreview(preferences: preferences)
                } else {
                    TodayView(
                        readerEntry: ReaderEntryPresentation(namespace: previewNamespace, open: { _ in }),
                        openSettings: {}, homePlusScope: currentReadingActivityScope(clerk), appearancePreviewOnly: true
                    )
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: { height in
                if height > 0 { contentHeight = height }
            }
            Spacer(minLength: 0)
        }
        .frame(width: Self.screenWidth, height: Self.screenHeight, alignment: .top)
        .background {
            if reader {
                ReaderScenicBackground(offset: 0, stationary: true)
            } else {
                let pose = TabSceneryPose.settled(.home)
                ZStack(alignment: .top) {
                    palette.background
                    WadiRumBackdrop(unshaded: true)
                        .frame(width: Self.screenWidth, height: min(640, Self.screenHeight * pose.fraction))
                        .mask {
                            LinearGradient(
                                stops: homeSceneryMaskStops(visibility: pose.visibility),
                                startPoint: .top, endPoint: .bottom)
                        }
                }
            }
        }
        .environment(\.horizontalSizeClass, .compact)
        .environment(\.dynamicTypeSize, .large)
        .foregroundStyle(palette.textPrimary)
    }
}

struct ReaderAppearanceSample: Decodable {
    struct Source: Decodable {
        let publisher: String
        let edition: String
        let url: String
        let licenseScope: String
    }

    struct Translation: Decodable {
        enum Kind: String, Decodable { case source, ai }
        let text: String
        let kind: Kind
        let publisher: String?
        let url: String?

        func displayText(locale: String) -> String {
            locale == "ru" ? text.replacingOccurrences(of: "\\n", with: "\n") : text
        }

        var credit: String? {
            switch kind {
            case .ai: "Hadithly AI"
            case .source:
                if let publisher, !publisher.isEmpty, let url, LayeredContent.isSourceURL(url) {
                    publisher
                } else {
                    nil
                }
            }
        }
    }

    let canonicalId: String
    let collectionSlug: String
    let hadithNumber: Int
    let arabic: String
    let source: Source
    let translations: [String: Translation]

    private enum CodingKeys: CodingKey { case canonicalId, collectionSlug, hadithNumber, arabic, source, translations }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        canonicalId = try fields.decode(String.self, forKey: .canonicalId)
        collectionSlug = try fields.decode(String.self, forKey: .collectionSlug)
        if let number = try? fields.decode(Int.self, forKey: .hadithNumber) {
            hadithNumber = number
        } else {
            let number = try fields.decode(String.self, forKey: .hadithNumber)
            hadithNumber = number == "1" ? 1 : 0
        }
        arabic = try fields.decode(String.self, forKey: .arabic)
        source = try fields.decode(Source.self, forKey: .source)
        translations = try fields.decode([String: Translation].self, forKey: .translations)
    }

    static func decode(_ bytes: Data) -> Self? {
        guard bytes.count <= 256 * 1024, let sample = try? JSONDecoder().decode(Self.self, from: bytes),
            sample.hadithNumber == 1, sample.collectionSlug == "fawaz-ara-bukhari",
            sample.canonicalId == "fawaz-fc6ca3ef2fb5a723054895cc3fad084a6ab4cffff26cf392963648c6c4ae088b",
            !sample.arabic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            sample.source.publisher == "Fawaz Hadith API", !sample.source.edition.isEmpty,
            !sample.source.licenseScope.isEmpty,
            LayeredContent.isSourceURL(sample.source.url)
        else { return nil }
        return sample
    }

    func translation(locale: String) -> Translation? {
        guard let result = translations[locale], result.credit != nil,
            !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return result
    }

    static let local: Self? = {
        guard AppMode.isFunctionalLocalPreview,
            let url = Bundle.main.url(forResource: "ReaderAppearanceBukhari", withExtension: "json"),
            let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            size <= 256 * 1024, let bytes = try? Data(contentsOf: url)
        else { return nil }
        return decode(bytes)
    }()
}

private struct ReaderAppearancePagePreview: View {
    let preferences: ReaderPreferences
    @Environment(\.readerPalette) private var palette
    private let sample = ReaderAppearanceSample.local

    private var bothVisible: Bool { preferences.arabicVisible && preferences.translationVisible }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(verbatim: LibraryEditionGroup.collectionDisplayTitle(for: "bukhari", original: "Sahih al-Bukhari"))
                .appFont(.title2, weight: .semibold)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, Theme.Spacing.sm)

            if let sample {
                let translation =
                    preferences.translationVisible ? sample.translation(locale: preferences.translationLocale) : nil
                HStack {
                    Text(verbatim: String(sample.hadithNumber))
                        .appFont(.caption, weight: .semibold)
                    Spacer()
                    sourceMarker(sample: sample, translation: translation)
                }
                .foregroundStyle(palette.textSecondary)

                if preferences.arabicVisible {
                    ReaderAppearanceExcerpt(limit: bothVisible ? 218 : 452) {
                        ReaderArabicText(
                            text: sample.arabic, size: preferences.arabicFontSize, font: preferences.arabicFont,
                            color: palette.textPrimary, spacing: preferences.localTypography.arabicSpacing,
                            margin: preferences.localTypography.arabicMargin,
                            justified: preferences.localTypography.arabicJustified,
                            wordSpacing: preferences.localTypography.arabicWordSpacing)
                    }
                }
                if preferences.translationVisible {
                    if let translation {
                        ReaderAppearanceExcerpt(limit: bothVisible ? 195 : 452) {
                            ReaderStoredTranslationView(
                                text: translation.displayText(locale: preferences.translationLocale),
                                translation: nil, palette: palette,
                                fontSize: preferences.translationFontSize, font: preferences.translationFont,
                                bold: preferences.localTypography.translationBold,
                                spacing: preferences.localTypography.translationSpacing,
                                margin: preferences.localTypography.translationMargin,
                                tracking: preferences.localTypography.translationTracking,
                                wordSpacing: preferences.localTypography.translationWordSpacing,
                                justified: preferences.localTypography.translationJustified
                            )
                            .environment(
                                \.layoutDirection,
                                LocaleFallback.isRTL(preferences.translationLocale) ? .rightToLeft : .leftToRight)
                        }
                    } else {
                        Text("No translation yet").appFont(.footnote).foregroundStyle(palette.textSecondary)
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func sourceMarker(
        sample: ReaderAppearanceSample, translation: ReaderAppearanceSample.Translation?
    ) -> some View {
        if let translation {
            switch translation.kind {
            case .ai:
                Text(verbatim: "AI")
                    .appFont(.caption, weight: .medium)
                    .accessibilityLabel(Text("AI translation"))
            case .source:
                if let publisher = translation.publisher {
                    Text(verbatim: ReaderProvenance.publisherMark(publisher)).appFont(.caption, weight: .medium)
                        .accessibilityLabel(Text(verbatim: publisher))
                }
            }
        } else if preferences.arabicVisible {
            Text(verbatim: ReaderProvenance.publisherMark(sample.source.publisher)).appFont(.caption, weight: .medium)
                .accessibilityLabel(Text(verbatim: sample.source.publisher))
        }
    }
}

private struct ReaderAppearanceExcerpt<Content: View>: View {
    let limit: CGFloat
    @ViewBuilder let content: () -> Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        content()
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                contentHeight = $0
            }
            .frame(maxHeight: limit, alignment: .top)
            .clipped()
            .mask {
                if contentHeight > limit {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.88),
                            .init(color: .clear, location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                } else {
                    Rectangle()
                }
            }
    }
}

private struct SceneImageControls: View {
    @Environment(\.readerPalette) private var palette
    let reader: Bool
    let onChange: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("scenery.app.image") private var appImage = true
    @AppStorage("scenery.app.dim") private var appDim = 0.0
    @AppStorage("scenery.reader.image") private var readerImage = true
    @AppStorage("scenery.reader.dim") private var readerDim = ReaderSceneryMotion.defaultDim

    private var independent: Bool { reader && environment.preferences.preferences.usesSeparateReaderTheme }
    private var image: Binding<Bool> {
        Binding(
            get: { independent ? readerImage : appImage },
            set: { value in
                if reader {
                    onChange()
                    readerImage = value
                } else {
                    appImage = value
                }
            })
    }
    private var dim: Binding<Double> {
        Binding(
            get: { ReaderSceneryMotion.displayDim(isReader: reader, appDim: appDim, readerDim: readerDim) },
            set: { value in
                if reader {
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
                        .foregroundStyle(palette.textSecondary)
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
            title: "App language", identifierPrefix: "settings.uiLanguage", settingsContext: true
        )
        .background { WadiRumBackdrop() }
        .settingsNavigationChrome()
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
            available: availableLocales, title: "Hadith translation", identifierPrefix: "settings.language",
            settingsContext: true
        )
        .background { WadiRumBackdrop() }
        .settingsNavigationChrome()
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
                    Text("Automatic").foregroundStyle(palette.textPrimary).tag(ReadingDirection.auto)
                    Text("Right to left").foregroundStyle(palette.textPrimary).tag(ReadingDirection.rtl)
                    Text("Left to right").foregroundStyle(palette.textPrimary).tag(ReadingDirection.ltr)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }
    }
}

// MARK: - Offline storage (O2 download management)

struct OfflineStorageView: View {
    @Environment(\.readerPalette) private var palette
    @Environment(AppEnvironment.self) private var environment
    @State private var cacheSize: String = "…"
    @State private var storageUsage: OfflineStore.StorageUsage?
    @State private var clearNotice: String?
    @State private var actionNotice: String?
    @State private var showLearnMore = false
    @State private var sourceRequest = 0
    @State private var loadingSources = false

    private var locale: String {
        environment.preferences.preferences.translationLocale
    }

    private var offlineCollections: [LibraryEditionGroup] {
        LibraryEditionGroup.visible(
            LibraryEditionGroup.readerRows(
                admitted: environment.offline.curatedCollections + environment.offline.retainedLayeredCollections,
                authoritativeCatalog: environment.offline.usesAuthoritativeReaderCatalog))
    }

    var body: some View {
        let collections = offlineCollections
        let subject = currentLibrarySession()?.subject
        SettingsList("Offline storage") {
            Section {
                usage("Downloads", icon: "arrow.down.circle", bytes: storageUsage?.downloads)
                    .accessibilityIdentifier("settings.offline.downloadSize")
                if storageUsage == nil || storageUsage?.free != nil {
                    usage("Free", icon: "internaldrive", bytes: storageUsage?.free)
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
                        .foregroundStyle(palette.textSecondary)
                }
                if let lastError = environment.offline.lastError, !environment.offline.displaysLayeredFailure(lastError)
                {
                    OfflineStatusNotice(source: lastError)
                        .appFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }

            Section("Collections") {
                if loadingSources {
                    Label("Loading…", systemImage: "arrow.triangle.2.circlepath")
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("settings.offline.sources.loading")
                } else if environment.offline.layeredCatalogIncomplete {
                    Button("Load more sources") { sourceRequest += 1 }
                        .accessibilityIdentifier("settings.offline.sources.more")
                }
                ForEach(collections) { collection in
                    OfflineCollectionRow(
                        group: collection,
                        locale: locale,
                        sourcesIncomplete: environment.offline.layeredCatalogIncomplete,
                        onLoadSources: { sourceRequest += 1 },
                        onNotice: { actionNotice = $0 }
                    )
                    .id("\(collection.id)|\(subject ?? "")")
                    .task(id: collection.routeSlugs) {
                        for slug in collection.routeSlugs {
                            await environment.offline.loadMoreContentCollections(after: slug)
                        }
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
                        .foregroundStyle(palette.textSecondary)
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
            }
        }
        .task { await refreshSize() }
        .task {
            while !Task.isCancelled {
                let next = await environment.offline.storageUsage()
                guard !Task.isCancelled else { return }
                if next != storageUsage { storageUsage = next }
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
            }
        }
        .task(id: sourceRequest) {
            loadingSources = true
            defer { if !Task.isCancelled { loadingSources = false } }
            if sourceRequest == 0 { await environment.offline.refresh(translationLocale: locale) }
            await environment.offline.discoverSettingsSources()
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

    private func usage(_ title: LocalizedStringKey, icon: String, bytes: Int64?) -> some View {
        LabeledContent {
            Text(bytes.map { $0 == 0 ? "0 KB" : OfflineModels.format(bytes: $0) } ?? "…")
                .appFont(.body, weight: .semibold)
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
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
            for url
                in (try? fileManager.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: nil
                )) ?? []
            {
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
            guard
                let urls = try? fileManager.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: [.fileSizeKey]
                )
            else { continue }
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
    @Environment(AppEnvironment.self) private var environment
    let group: LibraryEditionGroup
    let locale: String
    let sourcesIncomplete: Bool
    let onLoadSources: () -> Void
    let onNotice: (String?) -> Void
    var clarifyWholeDownloadRemoval = false
    @State private var selectedSlug: String?
    private var edition: LibraryEditionGroup.Edition {
        if let selected = group.editions.first(where: { $0.slug == selectedSlug }) { return selected }
        let store = environment.offline
        let preferred = UserDefaults.standard.string(
            forKey: LibraryEditionGroup.referencePreference(
                group.id, subject: currentLibrarySession()?.subject))
        return group.readingEdition(
            language: locale, preferred: preferred, recent: nil,
            offlineBase: group.routeSlugs.first { store.readableInstall($0) != nil }
        ) {
            store.hasLayeredTranslation($0, locale: locale)
        }
    }

    var body: some View {
        OfflineCollectionEditionRow(
            group: group, locale: locale, sourcesIncomplete: sourcesIncomplete,
            onLoadSources: onLoadSources, onNotice: onNotice, edition: edition, selectedSlug: $selectedSlug,
            clarifyWholeDownloadRemoval: clarifyWholeDownloadRemoval)
    }
}

private struct OfflineCollectionEditionRow: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var uiLocale
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dynamicTypeSize) private var typeSize
    let group: LibraryEditionGroup
    let locale: String
    let sourcesIncomplete: Bool
    let onLoadSources: () -> Void
    let onNotice: (String?) -> Void
    let edition: LibraryEditionGroup.Edition
    @Binding var selectedSlug: String?
    var clarifyWholeDownloadRemoval = false
    @State private var displayedProgress = 0.0
    @State private var syncingTranslation = false
    @State private var removal: (() -> Void)?
    @State private var confirmsRemoval = false

    private var slug: String { edition.slug }
    private var name: String { group.title }

    var body: some View {
        let store = environment.offline
        let layered = store.isLayeredCollection(slug)
        let status = layered ? store.layeredStatus(slug) : store.status(for: slug, translationLocale: locale)
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.sm))
        layout {
            HStack(spacing: Theme.Spacing.sm) {
                CollectionCover.catalog(slug: slug, thumbnail: true).frame(width: 40, height: 58)
                    .accessibilityHidden(true)
                details(status, store: store, layered: layered)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 0) {
                if layered {
                    layeredButtons(for: status, store: store)
                } else {
                    actionButtons(for: status, store: store)
                    if group.editions.count > 1 || hasUnloadedSources {
                        Menu {
                            editionsMenu(store)
                        } label: {
                            moreIcon
                        }
                        .accessibilityLabel(Text("Source"))
                    }
                }
            }
        }
        .buttonStyle(.borderless)
        .confirmationDialog("Delete download", isPresented: $confirmsRemoval, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                let perform = removal
                removal = nil
                perform?()
            }
            Button("Cancel", role: .cancel) { removal = nil }
        } message: {
            if clarifyWholeDownloadRemoval {
                Text("Removing Arabic also removes all downloaded translations for this edition.")
            }
        }
        .task(id: slug) {
            if layered { await store.updateLayeredInstallStatus(slug) }
            displayedProgress = fraction(status)
        }
        .onChange(of: fraction(status)) { _, next in
            withAnimation(.easeOut(duration: 0.25)) { displayedProgress = next }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.offline.\(slug).row")
    }

    private func confirmRemoval(_ perform: @escaping () -> Void) {
        let scope = currentLibrarySession()
        removal = {
            guard currentLibrarySession() == scope else { return }
            perform()
        }
        confirmsRemoval = true
    }

    private var hasUnloadedSources: Bool {
        group.mayHaveUnloadedEditions(catalogIncomplete: sourcesIncomplete)
    }

    @ViewBuilder private func editionsMenu(_ store: OfflineStore) -> some View {
        if group.editions.count > 1 || hasUnloadedSources {
            Menu("Source") {
                ForEach(group.editions) { item in
                    Button {
                        selectedSlug = item.slug
                    } label: {
                        if item.slug == slug {
                            Label(item.displayName, systemImage: "checkmark")
                        } else if store.readableInstall(item.slug) != nil {
                            Label(item.displayName, systemImage: "arrow.down.circle.fill")
                        } else {
                            Text(item.displayName)
                        }
                    }
                    .accessibilityIdentifier("settings.offline.edition.\(item.slug)")
                }
                if hasUnloadedSources {
                    Button("Load more sources", action: onLoadSources)
                        .accessibilityIdentifier("settings.offline.editions.more")
                }
            }
        }
    }

    private var moreIcon: some View {
        Image(systemName: "ellipsis.circle")
            .appFont(.title2)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    private func details(_ status: OfflineCollectionStatus, store: OfflineStore, layered: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(name)
                .appFont(.body, weight: .medium)
                .foregroundStyle(palette.textPrimary)
            if group.editions.count > 1 {
                Text(
                    verbatim: edition.source
                        + (edition.isUnvocalizedFawaz
                            ? " · " + AppLocalization.string("Without diacritics", locale: uiLocale) : "")
                )
                .appFont(.caption)
                .foregroundStyle(palette.textSecondary)
            }
            Text(statusLine(for: status, store: store))
                .appFont(.caption)
                .foregroundStyle(palette.textSecondary)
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
        switch status {
        case .downloading(let value), .queued(let value): value
        default: 0
        }
    }

    private func statusLine(for status: OfflineCollectionStatus, store: OfflineStore) -> String {
        switch status {
        case .notInstalled:
            if let manifest = store.baseManifest(for: slug) {
                return AppLocalization.string("Not downloaded", locale: uiLocale) + " · "
                    + OfflineModels.format(bytes: Int64(manifest.byteSize))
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
            let error = OfflineCopy.message(reason, locale: uiLocale)
            if store.isLayeredCollection(slug), store.readableInstall(slug) != nil {
                return AppLocalization.string("Downloaded", locale: uiLocale) + " · " + error
            }
            return error
        case .active(_, let updateAvailable, let stalePack):
            var parts: [String] = [AppLocalization.string("Downloaded", locale: uiLocale)]
            if updateAvailable { parts.append(AppLocalization.string("update available", locale: uiLocale)) }
            if stalePack { parts.append(AppLocalization.string("translation outdated", locale: uiLocale)) }
            if let pack = store.packManifest(for: slug, locale: locale),
                store.registry.record(for: slug).activePacks[locale] == nil
            {
                parts.append(
                    AppLocalization.format(
                        "%@ translation available", locale: uiLocale, OfflineModels.format(bytes: Int64(pack.byteSize)))
                )
            }
            if store.isLayeredCollection(slug), locale != "ar" {
                if let coverage = store.installedFreshOpenCoverage(slug, locale: locale)?.coverage {
                    if !coverage.isComplete {
                        parts.append(
                            "\(SettingsLanguageDisplay.name(for: locale)) \(coverage.translated.formatted())/\(coverage.total.formatted())"
                        )
                    } else {
                        parts.append(SettingsLanguageDisplay.name(for: locale))
                    }
                } else {
                    parts.append(AppLocalization.string("Arabic only", locale: uiLocale))
                }
            }
            return parts.joined(separator: " · ")
        case .appUpdateRequired(let minimum):
            return AppLocalization.format("Needs Hadithly %@ or newer.", locale: uiLocale, minimum)
        }
    }

    @ViewBuilder
    private func layeredButtons(for status: OfflineCollectionStatus, store: OfflineStore) -> some View {
        let exactSlug = slug
        switch status {
        case .downloading, .verifying, .queued:
            action("Pause", icon: "pause.circle") { store.pauseLayered(exactSlug) }
                .accessibilityIdentifier("settings.offline.\(slug).pause")
        case .paused:
            action("Resume", icon: "play.circle") { report(store.retryLayered(exactSlug)) }
                .accessibilityIdentifier("settings.offline.\(slug).resume")
        case .failed(let reason):
            if reason == "No translation yet" {
                if store.readableInstall(exactSlug) != nil {
                    Image(systemName: "checkmark.circle.fill").appFont(.title2)
                        .frame(minWidth: 44, minHeight: 44).foregroundStyle(palette.textSecondary)
                        .accessibilityLabel(Text("Downloaded"))
                } else {
                    action("Arabic only", icon: "arrow.down.circle") {
                        report(store.downloadLayered(exactSlug, locale: nil))
                    }
                    .accessibilityIdentifier("settings.offline.\(slug).downloadArabic")
                }
            } else {
                action("Retry", icon: "arrow.clockwise.circle") { report(store.retryLayered(exactSlug)) }
                    .accessibilityIdentifier("settings.offline.\(slug).retry")
            }
        case .active(_, let updateAvailable, _):
            if updateAvailable {
                action("Update", icon: "arrow.triangle.2.circlepath") {
                    report(store.downloadLayered(exactSlug, locale: nil))
                }
                .accessibilityIdentifier("settings.offline.\(slug).update")
            } else if locale != "ar" && !store.hasLayeredTranslation(exactSlug, locale: locale) {
                action("Download translation", icon: "arrow.down.circle") {
                    report(store.downloadLayered(exactSlug, locale: locale))
                }
                .accessibilityIdentifier("settings.offline.\(slug).translation")
            } else {
                Image(systemName: "checkmark.circle.fill").appFont(.title2)
                    .frame(minWidth: 44, minHeight: 44)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityLabel(Text("Downloaded"))
            }
        case .notInstalled:
            action(locale == "ar" ? "Arabic only" : "Download translation", icon: "arrow.down.circle") {
                report(store.downloadLayered(exactSlug, locale: locale == "ar" ? nil : locale))
            }
            .accessibilityIdentifier("settings.offline.\(slug).download")
        case .appUpdateRequired:
            Image(systemName: "exclamationmark.circle").appFont(.title2)
                .frame(minWidth: 44, minHeight: 44).accessibilityHidden(true)
        }
        Menu {
            editionsMenu(store)
            switch status {
            case .downloading, .verifying, .queued:
                EmptyView()
            case .appUpdateRequired:
                EmptyView()
            default:
                if store.readableInstall(exactSlug) == nil {
                    Button("Arabic only", systemImage: "arrow.down.circle") {
                        report(store.downloadLayered(exactSlug, locale: nil))
                    }
                }
                if locale != "ar" {
                    Button(
                        store.hasLayeredTranslation(exactSlug, locale: locale)
                            ? "Update translation" : "Download translation",
                        systemImage: "character.bubble"
                    ) {
                        report(store.downloadLayered(exactSlug, locale: locale))
                    }
                }
                if case .paused = status {
                    Button("Cancel", systemImage: "xmark.circle") { store.dismissLayeredInterruption(exactSlug) }
                } else if case .failed = status {
                    Button("Cancel", systemImage: "xmark.circle") { store.dismissLayeredInterruption(exactSlug) }
                }
                if store.canRollbackLayered(exactSlug) {
                    Button("Roll back", systemImage: "arrow.uturn.backward.circle") {
                        Task { await store.rollbackLayered(exactSlug, locale: locale) }
                    }
                }
                ForEach(store.installedTranslationSlots(exactSlug)) { slot in
                    Menu {
                        if slot.previous != nil {
                            Button("Roll back", systemImage: "arrow.uturn.backward.circle") {
                                Task { await store.manageTranslation(exactSlug, slot: slot, rollback: true) }
                            }
                        }
                        Button("Remove", systemImage: "trash", role: .destructive) {
                            confirmRemoval {
                                Task { await store.manageTranslation(exactSlug, slot: slot, rollback: false) }
                            }
                        }
                    } label: {
                        Text(
                            verbatim:
                                "\(slot.layer.manifest.edition.publisher) · \(SettingsLanguageDisplay.name(for: slot.layer.manifest.locale)) · \(slot.layer.manifest.edition.editionId) · \(slot.layer.manifest.edition.revision)"
                        )
                    }
                }
                if store.readableInstall(exactSlug) != nil {
                    Button("Remove", systemImage: "trash", role: .destructive) {
                        confirmRemoval { Task { await store.removeLayered(exactSlug) } }
                    }
                    .accessibilityIdentifier("settings.offline.\(slug).delete")
                }
            }
        } label: {
            moreIcon
        }
        .disabled((status == .verifying || isLayeredRunning(status)) && group.editions.count == 1)
        .accessibilityLabel(Text("More"))
        .accessibilityIdentifier("settings.offline.\(slug).more")
    }

    private func isLayeredRunning(_ status: OfflineCollectionStatus) -> Bool {
        switch status {
        case .downloading, .queued: true
        default: false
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
                .foregroundStyle(palette.textSecondary)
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
                    let exactSlug = slug
                    confirmRemoval {
                        store.delete(slug: exactSlug)
                        onNotice(OfflineCopy.removed(name, locale: uiLocale))
                    }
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

private struct DailyNotificationDraft: Equatable, Sendable {
    var enabled = false
    var time = "08:00"
}

private struct CurrentDailyNotificationUser: Decodable, Sendable {
    let clerkId: String
    let dailyNotificationEnabled: Bool?
    let dailyNotificationTime: String?
}

struct NotificationsView: View {
    @Binding var showSignIn: Bool
    @Environment(Clerk.self) private var clerk
    @Environment(AppEnvironment.self) private var environment
    @Environment(PushNotificationManager.self) private var push
    @Environment(ReadingActivity.self) private var activity: ReadingActivity?
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale

    @AppStorage("notifications.dailyEnabled") private var dailyEnabled = false
    @AppStorage("notifications.dailyTime") private var dailyTime = "08:00"
    @AppStorage(GoalReminderPreferences.storageKey) private var goalReminderData = Data()
    @State private var draftGoal = GoalReminderPreferences(data: Data())
    @State private var draftDaily = DailyNotificationDraft()
    @State private var savedDaily: DailyNotificationDraft?
    @State private var dailyLoadFailed = false
    @State private var saving = false
    @State private var statusLine: String?
    @State private var authorization: UNAuthorizationStatus?
    @State private var requestingGoalPermission = false

    private var denied: Bool { authorization == .denied }
    private var canRequestGoalPermission: Bool {
        scopeReady && goalReady && savedGoal.enabled && draftGoal.enabled && authorization == .notDetermined
    }

    private var owner: LibrarySyncSession? { currentLibrarySession() }
    private var verifiedGuest: Bool { clerk.isLoaded && clerk.session == nil && clerk.user == nil && owner == nil }
    private var scopeReady: Bool { owner != nil || verifiedGuest }
    private var goalReady: Bool {
        guard let scope = currentReadingActivityScope(clerk), let activity,
            activity.isBound(to: scope), !activity.storageUnavailable
        else { return false }
        return activity.progress.trackingEnabled && activity.progress.goal?.isValid == true
    }
    private var selectedReadingDays: String {
        guard let goal = activity?.progress.goal, goal.isValid else { return "" }
        let formatter = DateFormatter()
        formatter.locale = locale
        let symbols = formatter.shortWeekdaySymbols ?? []
        guard symbols.count == 7 else { return "" }
        return (0..<7).filter { goal.weekdays & (1 << $0) != 0 }
            .map { symbols[($0 + 1) % 7] }.joined(separator: ", ")
    }
    private var savedGoal: GoalReminderPreferences { GoalReminderPreferences(data: goalReminderData) }
    private var goalDirty: Bool { draftGoal != savedGoal }
    private var dailyDirty: Bool { savedDaily.map { draftDaily != $0 } ?? false }
    private var dirty: Bool { goalDirty || dailyDirty }

    var body: some View {
        SettingsList("Notifications") {
            if scopeReady {
                Section {
                    Toggle(isOn: $draftGoal.enabled) {
                        Label("Goal reminders", systemImage: "bell.fill").frame(minHeight: 44)
                    }
                    .disabled(saving || (!goalReady && !draftGoal.enabled))
                    .accessibilityIdentifier("settings.notifications.goal")
                    if draftGoal.enabled {
                        Toggle(isOn: $draftGoal.smart) {
                            Label("Smart timing", systemImage: "clock.arrow.circlepath").frame(minHeight: 44)
                        }
                        .disabled(saving)
                        .accessibilityIdentifier("settings.notifications.smart")
                        timeRow($draftGoal.time, fallback: "20:00", id: "settings.notifications.goalTime")
                            .disabled(saving)
                    }
                } footer: {
                    if !goalReady {
                        Text("Set a reading goal on Home to use reminders.")
                    } else if draftGoal.enabled {
                        if !selectedReadingDays.isEmpty {
                            Label(selectedReadingDays, systemImage: "calendar")
                        }
                        Text(
                            "Smart timing reminds you 30 minutes before your usual reading time. Until then, it uses the chosen time."
                        )
                    }
                }
            }
            if let owner {
                Section {
                    if savedDaily != nil {
                        Toggle(isOn: $draftDaily.enabled) {
                            Label("Daily hadith", systemImage: "book.closed").frame(minHeight: 44)
                        }
                        .disabled(saving)
                        .accessibilityIdentifier("settings.notificationsToggle")
                        if draftDaily.enabled {
                            timeRow($draftDaily.time, fallback: "08:00", id: "settings.notificationsTime")
                                .disabled(saving)
                        }
                    } else if dailyLoadFailed {
                        Button("Retry") { Task { await loadDaily(for: owner) } }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                } footer: {
                    if dailyLoadFailed { Text("Could not load notification settings.") }
                }
                if environment.notificationSyncFailed {
                    Section {
                        Text("Could not save notification settings. Please try again.")
                        Button("Retry") {
                            Task {
                                await environment.completeSignIn()
                                await loadDaily(for: owner)
                            }
                        }
                    }
                }
            } else if clerk.session == nil {
                Section {
                    Button {
                        showSignIn = true
                    } label: {
                        Label("Sign in", systemImage: "person.crop.circle").frame(minHeight: 44)
                    }
                } footer: {
                    Text("Sign in to receive the daily hadith on this device.")
                        .accessibilityIdentifier("settings.notifications.signedOut")
                }
            }
            if canRequestGoalPermission {
                Section {
                    Button {
                        Task { await requestGoalPermission() }
                    } label: {
                        Label("Allow notifications", systemImage: "bell")
                    }
                    .disabled(saving || requestingGoalPermission)
                    .accessibilityIdentifier("settings.notifications.allow")
                }
            } else if denied {
                Section {
                    Button {
                        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
                        openURL(url)
                    } label: {
                        Label("Open Settings", systemImage: "gearshape")
                    }
                } footer: {
                    Text("Notifications are not allowed in system settings.")
                }
            }
            if let statusLine, !denied {
                Section {
                    RuntimeStatusNotice(
                        source: statusLine, fallback: "Could not save notification settings. Please try again.")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 8) {
            if scopeReady {
                let canSave =
                    dirty && !saving && !requestingGoalPermission
                    && !(goalDirty && draftGoal.enabled && !goalReady)
                OnboardingPrimaryButton(
                    "Save", available: canSave, appearanceAvailable: canSave || saving, busy: saving
                ) {
                    Task { await save() }
                }
                .accessibilityIdentifier("settings.notificationsSave")
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.bottom, 8)
            }
        }
        .task(id: owner) {
            draftGoal = savedGoal
            draftDaily = .init()
            savedDaily = nil
            dailyLoadFailed = false
            saving = false
            statusLine = nil
            if let owner { await loadDaily(for: owner) }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active, !AutomationContext.isActive else { return }
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard !Task.isCancelled else { return }
            authorization = settings.authorizationStatus
            // Returning from system settings changes permission, never silently saves a draft.
        }
    }

    private func requestGoalPermission() async {
        let captured = owner
        let guest = verifiedGuest
        guard canRequestGoalPermission, !saving, !requestingGoalPermission else { return }
        requestingGoalPermission = true
        defer { requestingGoalPermission = false }
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            if granted {
                NotificationCenter.default.post(name: GoalReminderScheduler.permissionChanged, object: nil)
            }
            let latest = await center.notificationSettings().authorizationStatus
            guard owner == captured, captured != nil || (guest && verifiedGuest) else { return }
            authorization = latest
        } catch {
            if owner == captured, captured != nil || (guest && verifiedGuest) {
                statusLine = "Could not save notification settings. Please try again."
            }
        }
    }

    private func timeRow(_ value: Binding<String>, fallback: String, id: String) -> some View {
        DatePicker(
            selection: Binding(
                get: { Self.time(from: value.wrappedValue) ?? Self.time(from: fallback) ?? .now },
                set: { value.wrappedValue = Self.string(from: $0) }
            ), displayedComponents: .hourAndMinute
        ) {
            Label("Time", systemImage: "clock").frame(minHeight: 44)
        }
        .tint(palette.interactive)
        .accessibilityIdentifier(id)
    }

    private static func time(from string: String) -> Date? {
        let parts = string.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: .now)
    }

    private static func string(from date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 8, parts.minute ?? 0)
    }

    private func loadDaily(for captured: LibrarySyncSession) async {
        guard owner == captured else { return }
        dailyLoadFailed = false
        do {
            let app = environment
            let row = try await OfflineModels.withFetchTimeout(seconds: 8) { @MainActor in
                try await app.convex.subscribe(
                    to: "users:getCurrentUser", yielding: Optional<CurrentDailyNotificationUser>.self
                )
                .values.first(where: { _ in true }) ?? nil
            }
            guard !Task.isCancelled, owner == captured, let row, row.clerkId == captured.subject else {
                if !Task.isCancelled, owner == captured { dailyLoadFailed = true }
                return
            }
            let time = row.dailyNotificationTime ?? "08:00"
            let result = DailyNotificationDraft(
                enabled: row.dailyNotificationEnabled ?? false,
                time: Self.time(from: time) == nil ? "08:00" : time)
            savedDaily = result
            draftDaily = result
            dailyEnabled = result.enabled
            dailyTime = result.time
        } catch {
            if !Task.isCancelled, owner == captured { dailyLoadFailed = true }
        }
    }

    private func save() async {
        let captured = owner
        let guest = verifiedGuest
        let goal = draftGoal
        let daily = draftDaily
        let updateGoal = goalDirty
        let updateDaily = dailyDirty
        func remainsCurrent() -> Bool {
            !Task.isCancelled && owner == captured && (captured != nil || (guest && verifiedGuest))
        }
        guard !saving, !requestingGoalPermission, dirty, remainsCurrent(),
            !updateGoal || !goal.enabled || goalReady
        else { return }
        saving = true
        statusLine = nil
        defer { if remainsCurrent() { saving = false } }
        do {
            if updateDaily && daily.enabled {
                guard captured != nil else { return }
                let granted = await push.requestAuthorizationAndRegister()
                guard remainsCurrent() else { return }
                guard granted else {
                    await updatePermissionDenial(owner: captured, guest: guest)
                    return
                }
            } else if updateGoal && goal.enabled {
                let center = UNUserNotificationCenter.current()
                let current = await center.notificationSettings().authorizationStatus
                guard remainsCurrent() else { return }
                var granted = current == .authorized || current == .provisional || current == .ephemeral
                if !granted { granted = try await center.requestAuthorization(options: [.alert, .sound, .badge]) }
                guard remainsCurrent() else { return }
                guard granted else {
                    await updatePermissionDenial(owner: captured, guest: guest)
                    return
                }
            }
            if updateDaily, let captured {
                let context = try environment.librarySync.captureWriteContext()
                let capability = try environment.librarySync.capability(for: context)
                guard remainsCurrent() else { return }
                let prefs = environment.preferences.preferences
                let _: Double = try await environment.convex.mutation(
                    "library:setDailyNotification",
                    with: [
                        "capability": capability as ConvexEncodable?,
                        "enabled": daily.enabled as ConvexEncodable?, "dailyTime": daily.time as ConvexEncodable?,
                        "timezone": TimeZone.current.identifier as ConvexEncodable?,
                        "uiLocale": prefs.uiLocale as ConvexEncodable?,
                        "translationLocale": prefs.translationLocale as ConvexEncodable?,
                        "tzOffsetMinutes": Double(-TimeZone.current.secondsFromGMT() / 60) as ConvexEncodable?,
                    ])
                guard remainsCurrent(), owner == captured else { return }
                _ = try environment.librarySync.capability(for: context)
                environment.clearOnboardingNotificationGrant()
                savedDaily = daily
                dailyEnabled = daily.enabled
                dailyTime = daily.time
            }
            guard remainsCurrent(), !updateGoal || !goal.enabled || goalReady else { return }
            if updateGoal { goalReminderData = goal.data }
            if (updateDaily && daily.enabled) || (updateGoal && goal.enabled) {
                let latest = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                if remainsCurrent() { authorization = latest }
            }
        } catch {
            if remainsCurrent() { statusLine = "Could not save notification settings. Please try again." }
        }
    }

    private func updatePermissionDenial(owner captured: LibrarySyncSession?, guest: Bool) async {
        let latest = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        guard owner == captured, captured != nil || (guest && verifiedGuest) else { return }
        authorization = latest
        if !denied { statusLine = "Could not register this device. Check your connection and try again." }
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

    func verifiedCosmeticDeadline(in current: LibrarySyncSession?, at now: Double = Date().timeIntervalSince1970 * 1000)
        -> Double?
    {
        guard let current, let plan = visible(in: current, at: now),
            plan.accountId == current.subject, plan.subscriptionTier == "pro",
            let expiry = plan.entitlementExpiresAt, expiry.isFinite, expiry > now
        else { return nil }
        return expiry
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
                if plan.session != session { plan = SettingsPlan(session: session) }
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
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var plan: SettingsPlan
    @State private var retry = 0
    @State private var restoringSession: LibrarySyncSession?
    @State private var showPlans = false
    private let previewMembership: Bool

    init(initialPlan: SettingsPlan = SettingsPlan()) {
        _plan = State(initialValue: initialPlan)
        previewMembership = false
    }

    #if DEBUG
    init(previewMembership: Bool) {
        _plan = State(initialValue: SettingsPlan())
        self.previewMembership = previewMembership
    }
    #endif

    var body: some View {
        let session = currentLibrarySession()
        let status = plan.visible(in: session)
        let storeEntitlement = environment.purchases.hasProEntitlement
        let member = SettingsSubscription.showsMember(
            plan: plan, session: session, hasStoreEntitlement: storeEntitlement)
        let memberStatus = SettingsSubscription.verifiedMemberStatus(plan: plan, session: session)
        let mayOffer = SettingsSubscription.canOpenOffer(
            plan: plan, session: session, hasStoreEntitlement: storeEntitlement)
        let loadFailed = plan.session == session && plan.failed
        Group {
            if previewMembership {
                memberPaywall(session: nil, status: nil)
                    .toolbar(.hidden, for: .navigationBar)
            } else if member, let session {
                memberPaywall(session: session, status: memberStatus)
                    .toolbar(.hidden, for: .navigationBar)
            } else {
                SettingsList("Subscription") {
                    if let session {
                        let isRestoring = restoringSession == session
                        Section {
                            if mayOffer {
                                Text(
                                    AppLocalization.string(
                                        SettingsSubscription.displayName(tier: status?.subscriptionTier), locale: locale
                                    )
                                )
                                .appFont(.headline)
                                Button("See plans") {
                                    guard session == currentLibrarySession(),
                                        SettingsSubscription.canOpenOffer(
                                            plan: plan, session: session,
                                            hasStoreEntitlement: environment.purchases.hasProEntitlement)
                                    else { return }
                                    showPlans = true
                                }
                                .disabled(isRestoring || environment.purchases.isPurchasing)
                                .accessibilityIdentifier("settings.subscription.seePlans")
                            } else if !loadFailed && status == nil {
                                ContentSkeleton(kind: .compact, label: "Loading subscription")
                            } else {
                                Text("Subscription details could not load").foregroundStyle(palette.textSecondary)
                                Button("Try again") { retry += 1 }
                            }
                        }
                        Section {
                            Button {
                                restore(for: session)
                            } label: {
                                Text(isRestoring ? LocalizedStringKey("Restoring…") : LocalizedStringKey("la2.restore"))
                            }
                            .disabled(isRestoring)
                            .accessibilityIdentifier("settings.subscription.restore")
                            if let managementURL = SettingsSubscription.managementURL(for: status?.store) {
                                Link("Manage subscription", destination: managementURL)
                                    .accessibilityIdentifier("settings.subscription.manage")
                            }
                            if let message = environment.purchases.errorMessage {
                                RuntimeStatusNotice(source: message).appFont(.footnote)
                            }
                        }
                    } else {
                        Section {
                            Text(
                                "Sign in to see your subscription. Purchases stay attached to your Hadithly account across devices."
                            )
                            .foregroundStyle(palette.textSecondary)
                            .accessibilityIdentifier("settings.subscription.signedOut")
                        }
                    }
                }
            }
        }
        .modifier(ObserveSettingsPlan(plan: $plan, session: previewMembership ? nil : session, retry: retry))
        .fullScreenCover(isPresented: $showPlans) {
            if let session, session == currentLibrarySession() {
                QuotaPaywallView(
                    isReaderSheet: false,
                    onUnlocked: {
                        if session == currentLibrarySession() { retry += 1 }
                    })
            }
        }
        .onChange(of: session) { _, _ in showPlans = false }
    }

    private func restore(for session: LibrarySyncSession) {
        guard restoringSession == nil, session == currentLibrarySession() else { return }
        restoringSession = session
        Task {
            defer { if restoringSession == session { restoringSession = nil } }
            guard session == currentLibrarySession() else { return }
            _ = await environment.purchases.restore()
            if session == currentLibrarySession() { retry += 1 }
        }
    }

    private func memberPaywall(session: LibrarySyncSession?, status: SubscriptionStatus?) -> some View {
        let managementURL = SettingsSubscription.managementURL(for: status?.store)
        let accent = PaywallAccent.color(
            for: environment.preferences.preferences.appScenery(systemDark: palette.isDark))
        let close: () -> Void = { dismiss() }
        return PlusPaywallLayout(onClose: close, accent: accent) {
            PaywallHeading(showsQuotaExhausted: false)
        } content: {
            VStack(spacing: Theme.Spacing.md) {
                Label(
                    previewMembership ? LocalizedStringKey("Subscription preview") : "Hadithly+ is active",
                    systemImage: "checkmark.circle.fill"
                )
                .appFont(.title2, weight: .bold)
                .foregroundStyle(ReaderPalette.dark.textPrimary)
                .accessibilityIdentifier(
                    previewMembership ? "settings.subscription.preview" : "settings.subscription.active")
                if let expiry = status?.entitlementExpiresAt {
                    LabeledContent(
                        status?.phase == "grace" ? "Grace ends" : "Access until",
                        value: Date(timeIntervalSince1970: expiry / 1000).formatted(
                            Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
                    )
                    .appFont(.subheadline)
                    .foregroundStyle(ReaderPalette.dark.textSecondary)
                }
                if !previewMembership && (status?.entitlementExpiresAt == nil || managementURL == nil) {
                    Button("Try again") { retry += 1 }
                        .foregroundStyle(ReaderPalette.dark.textSecondary)
                        .accessibilityIdentifier("settings.subscription.retry")
                }
            }
            .frame(maxWidth: .infinity)
            PaywallFeatures()
        } footer: {
            VStack(spacing: Theme.Spacing.sm) {
                PlusPaywallCTA(
                    title: "Manage subscription",
                    action: {
                        guard let session, currentLibrarySession() == session, let managementURL,
                            let currentStatus = SettingsSubscription.verifiedMemberStatus(plan: plan, session: session),
                            SettingsSubscription.managementURL(for: currentStatus.store) == managementURL
                        else { return }
                        openURL(managementURL)
                    }
                )
                .disabled(session == nil || managementURL == nil)
                .accessibilityIdentifier("settings.subscription.manage")
                Button(
                    restoringSession != nil ? LocalizedStringKey("Restoring…") : LocalizedStringKey("la2.restore")
                ) {
                    if let session { restore(for: session) }
                }
                .disabled(session == nil || restoringSession != nil)
                .foregroundStyle(ReaderPalette.dark.textPrimary)
                .frame(minHeight: 44)
                .accessibilityIdentifier("settings.subscription.restore")
                if !previewMembership, let message = environment.purchases.errorMessage {
                    RuntimeStatusNotice(source: message).appFont(.subheadline)
                        .foregroundStyle(ReaderPalette.dark.textSecondary)
                }
            }
        }
    }
}

// MARK: - Privacy & data

struct AccountDeletionWarning: View {
    var body: some View {
        Text(LocalizedStringKey(SettingsDeletionCopy.subscriptionWarning))
            .accessibilityIdentifier("settings.deletionSubscriptionWarning")
    }
}

/// Compact native confirmation styled like other profile sheets. The
/// essential deletion disclosure remains scrollable and the destructive
/// action stays separate from cancel for all Dynamic Type sizes.
struct SettingsConfirmationSheet: View {
    let title: LocalizedStringKey
    let message: String?
    let symbol: String
    let actionTitle: LocalizedStringKey
    let destructive: Bool
    var showsCancel = false
    var confirmIdentifier: String? = nil
    var cancelIdentifier: String? = nil
    let close: FloatingSheetClose
    let action: () -> Void
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: symbol)
                        .font(.headline)
                        .foregroundStyle(destructive ? palette.destructive : palette.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(
                            destructive ? palette.destructive.opacity(0.12) : palette.surfaceElevated, in: Circle()
                        )
                        .accessibilityHidden(true)
                    Spacer()
                    Button {
                        close()
                    } label: {
                        Image(systemName: "xmark").font(.headline)
                            .frame(width: 44, height: 44)
                            .readerControlSurface(in: Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityLabel(Text("Close"))
                }
                .contentShape(Rectangle())
                Text(title).appFont(.title2, weight: .bold)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let message {
                    Text(verbatim: message)
                        .appFont(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .floatingSheetHeightContribution()
        }
        .scrollBounceBehavior(.basedOnSize)
        .sheetTopEdgeBlur()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                Button(role: destructive ? .destructive : nil, action: action) {
                    Text(actionTitle).appFont(.headline, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .padding(.horizontal, 8)
                        .foregroundStyle(destructive ? .white : palette.onInteractive)
                        .background(
                            destructive ? Theme.SettingsConfirmation.destructiveAction : palette.interactive,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(confirmIdentifier ?? "settings.confirm")
                if showsCancel {
                    Button(role: .cancel) {
                        close()
                    } label: {
                        Text("Cancel").appFont(.headline)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(palette.textPrimary)
                            .background(palette.surfaceElevated, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(cancelIdentifier ?? "settings.cancel")
                }
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.md)
            .floatingSheetHeightContribution()
        }
    }
}

struct AccountDeletionConfirmationContent: View {
    @Environment(\.locale) private var locale
    let close: FloatingSheetClose
    let onDelete: () -> Void

    var body: some View {
        SettingsConfirmationSheet(
            title: LocalizedStringKey(SettingsDeletionCopy.title),
            message: AppLocalization.string(SettingsDeletionCopy.message, locale: locale) + "\n\n"
                + AppLocalization.string(SettingsDeletionCopy.subscriptionWarning, locale: locale),
            symbol: "trash.fill",
            actionTitle: "Delete account and data",
            destructive: true,
            showsCancel: true,
            confirmIdentifier: "settings.confirmDeletion",
            cancelIdentifier: "settings.cancelDeletion", close: close
        ) { close.finish { onDelete() } }
    }
}

struct AccountDeletionConfirmation: ViewModifier {
    @Binding var isPresented: Bool
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        content.floatingSheet(isPresented: $isPresented, fraction: 0.46, fitContent: true) { close in
            AccountDeletionConfirmationContent(close: close, onDelete: onDelete)
        }
    }
}

private struct AccountDeletionPresentation: Identifiable {
    let session: LibrarySyncSession
    var id: String { session.id }
}

struct AccountDeletionSection: View {
    @Environment(Clerk.self) private var clerk
    let isDeleting: Bool
    let isBusy: Bool
    let onRequest: (LibrarySyncSession) -> Void

    var body: some View {
        if clerk.session?.status == .active {
            let owner = currentLibrarySession()
            Section {
                Button(role: .destructive) {
                    guard let owner, currentLibrarySession() == owner else { return }
                    onRequest(owner)
                } label: {
                    if isDeleting {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Label("Delete account", systemImage: "trash")
                    }
                }
                .accessibilityIdentifier("settings.deleteAccount")
            }
            .disabled(isBusy || isDeleting || owner == nil)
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
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk

    @Binding var showSignIn: Bool

    @State private var showExportConfirm = false
    @State private var pendingExportContext: LibraryWriteContext?
    @State private var isExporting = false
    @State private var isDeletingAccount = false
    @State private var deletionPresentation: AccountDeletionPresentation?
    @State private var deletionError: String?
    @State private var exportTask: Task<Void, Never>?
    @State private var preparedExport: LibraryPreparedExport?
    private var exportURL: URL? { preparedExport?.url }
    @State private var exportError: String?
    @State private var crashConsent = CrashReporting.shared.hasConsent

    var body: some View {
        SettingsList("Privacy & data") {
            Section {
                Toggle(
                    "Usage statistics",
                    isOn: Binding(
                        get: { environment.analytics.recordedChoice == true },
                        set: { environment.analytics.setUserChoice($0) })
                )
                .accessibilityIdentifier("settings.usageStatistics")
                Toggle("Crash reports", isOn: $crashConsent)
                    .accessibilityIdentifier("settings.crashReports")
                    .onChange(of: crashConsent) { _, enabled in CrashReporting.shared.setConsent(enabled) }
                SettingsDisclosure("What is shared?", identifier: "settings.privacy.diagnosticsDetails") {
                    Text(
                        "Share basic app statistics to help improve Hadithly. Your reading text, notes and account details are never included. Turning this off clears pending statistics."
                    )
                    Text(
                        "Crash reports help us fix problems. They never include your reading text, notes or account details. Turning this off clears pending reports on this device."
                    )
                }
            } header: {
                Text("Optional diagnostics")
            } footer: {
                Text("Reading text, notes and account details are never included.")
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
                            .foregroundStyle(palette.destructive)
                    }
                } else {
                    Button("Sign in") { showSignIn = true }
                        .accessibilityIdentifier("settings.signin")
                }
                SettingsDisclosure("What can I export?", identifier: "settings.privacy.exportDetails") {
                    Text(
                        "Download your profile, settings, saved items, folders, reading progress and contributions. Guest data stays on this device."
                    )
                }
            } header: {
                Text("Your data")
            }

            AccountDeletionSection(
                isDeleting: isDeletingAccount, isBusy: isExporting || showExportConfirm || deletionPresentation != nil
            ) { captured in
                guard currentLibrarySession() == captured, !isDeletingAccount, !isExporting, !showExportConfirm else {
                    return
                }
                deletionPresentation = AccountDeletionPresentation(session: captured)
            }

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
            }
        }
        // A lazy List Section is not a stable presentation anchor. Own the
        // one account-bound ticket at the screen level before presenting.
        .floatingSheet(item: $deletionPresentation, fraction: 0.46, fitContent: true) { ticket, close in
            AccountDeletionConfirmationContent(close: close) {
                guard !isDeletingAccount, !isExporting, !showExportConfirm,
                    currentLibrarySession() == ticket.session
                else { return }
                isDeletingAccount = true
                Task { await deleteAccount(ticket.session) }
            }
        }
        .alert(
            "Account deletion failed",
            isPresented: Binding(
                get: { deletionError != nil }, set: { if !$0 { deletionError = nil } }
            )
        ) {
            Button("OK") { deletionError = nil }
        } message: {
            RuntimeStatusNotice(source: deletionError ?? "Please try again.")
        }
        .onChange(of: clerk.session?.id) { _, _ in
            clearExportPresentation()
            deletionPresentation = nil
            deletionError = nil
        }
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
            Text(
                "The file contains only your portable data. Confirm with Face ID, Touch ID, or your device passcode when asked."
            )
        }

    }

    private func deleteAccount(_ captured: LibrarySyncSession) async {
        defer { isDeletingAccount = false }
        do {
            try await environment.deleteAccount(captured)
        } catch {
            if currentLibrarySession() == captured { deletionError = error.localizedDescription }
        }
    }

    private func clearExportPresentation() {
        exportTask?.cancel()
        exportTask = nil
        discardPreparedExport()
        exportError = nil
        showExportConfirm = false
        pendingExportContext = nil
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
                        localizedReason: AppLocalization.string(
                            "Confirm it is you before exporting your data.", locale: locale)
                    )
                } catch {
                    exportError = "Export cancelled: device check did not pass."
                    return
                }
            }
            let capability = try environment.librarySync.capability(for: captured)
            guard
                let server = try await environment.convex
                    .subscribe(
                        to: "users:exportCurrentUserData", with: ["capability": capability],
                        yielding: LibraryExportValue.self
                    )
                    .values.first(where: { _ in true })
            else {
                exportError = "Export is unavailable right now."
                return
            }
            try Task.checkCancellation()
            _ = try environment.librarySync.capability(for: captured)
            preparedExport = try await environment.librarySync.preparePortableExport(
                server: server, context: captured, fileName: SettingsExport.fileName())
            exportError = nil
        } catch is CancellationError {} catch {
            exportError = "Export failed. Please try again."
        }
    }
}

// MARK: - Help & support

struct HelpSupportView: View {
    @Environment(\.readerPalette) private var palette
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk
    @Environment(\.openGeneralFeedback) private var openGeneralFeedback
    @Environment(\.openTranslationFeedback) private var openTranslationFeedback
    @Environment(\.openBetaFeedback) private var openBetaFeedback
    @Environment(\.openURL) private var openURL
    @State private var recoveringAccount = false
    @State private var emailUnavailable = false

    var body: some View {
        SettingsList("Contact support") {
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
                if let openGeneralFeedback {
                    Button(action: openGeneralFeedback) {
                        Label {
                            Text("feedback", tableName: "BetaFeedback")
                        } icon: {
                            Image(systemName: "bubble.left")
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("settings.help.feedback")
                }
                if let openTranslationFeedback {
                    Button {
                        openTranslationFeedback(nil)
                    } label: {
                        Label {
                            Text("translation_report", tableName: "BetaFeedback")
                        } icon: {
                            Image(systemName: "text.bubble")
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("settings.help.translation")
                }
                if let openBetaFeedback {
                    Button(action: openBetaFeedback) {
                        Label {
                            Text("send", tableName: "BetaFeedback")
                        } icon: {
                            Image(systemName: "exclamationmark.bubble")
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("settings.help.issue")
                }
                if openGeneralFeedback == nil && openBetaFeedback == nil && openTranslationFeedback == nil {
                    Text("not_available", tableName: "BetaFeedback").foregroundStyle(palette.textSecondary)
                }
            }
            Section {
                Button {
                    guard let url = URL(string: "mailto:" + SettingsLinks.supportEmail) else {
                        emailUnavailable = true
                        return
                    }
                    openURL(url) { accepted in
                        if !accepted { emailUnavailable = true }
                    }
                } label: {
                    Label {
                        Text("email_us", tableName: "BetaFeedback")
                    } icon: {
                        Image(systemName: "envelope")
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("settings.help.email")
            }
        }
        .alert(Text("email_unavailable", tableName: "BetaFeedback"), isPresented: $emailUnavailable) {
            Button("Copy") { UIPasteboard.general.string = SettingsLinks.supportEmail }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: SettingsLinks.supportEmail)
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
    @Environment(\.readerPalette) private var palette
    @Environment(\.requestReview) private var requestReview
    @ScaledMetric(relativeTo: .title2) private var iconSize = 92.0
    @ScaledMetric(relativeTo: .subheadline) private var wordmarkWidth = 112.0

    var body: some View {
        SettingsList("About & legal") {
            Section {
                if !environment.config.isExternalTestFlight && !AppMode.isPrivatePreview {
                    Button {
                        requestReview()
                    } label: {
                        Label("Rate Hadithly", systemImage: "star")
                            .frame(minHeight: 44)
                    }
                }
                SettingsLinkRow(
                    title: "Terms of Use", subtitle: nil, systemImage: "doc.text",
                    destination: environment.config.termsOfUseURL ?? SettingsLinks.terms)
                NavigationLink {
                    SettingsPrivacyOverview(policyURL: environment.config.privacyPolicyURL ?? SettingsLinks.privacy)
                } label: {
                    Label("Privacy Policy", systemImage: "lock.shield").frame(minHeight: 44)
                }
                NavigationLink {
                    SettingsCreditsView()
                } label: {
                    Label("Credits", systemImage: "heart").frame(minHeight: 44)
                }
            } header: {
                VStack(spacing: 8) {
                    Image("HadithlyIconPreview")
                        .resizable().scaledToFit()
                        .frame(width: min(iconSize, 124), height: min(iconSize, 124))
                        .clipShape(RoundedRectangle(cornerRadius: min(iconSize, 124) * 0.22))
                        .accessibilityHidden(true)
                    Image("HadithlyWordmark").renderingMode(.template)
                        .resizable().scaledToFit()
                        .frame(maxWidth: wordmarkWidth)
                        .foregroundStyle(palette.textPrimary)
                        .accessibilityLabel(Text(verbatim: "Hadithly"))
                    Text(SettingsLinks.appVersion).appFont(.caption).foregroundStyle(palette.textSecondary)
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .textCase(nil)
            }
        }
    }
}

/// An overview uses existing, verified privacy statements. The full policy
/// remains the authoritative external document at its actual configured URL.
private struct SettingsPrivacyOverview: View {
    let policyURL: URL
    @Environment(\.readerPalette) private var palette

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                SettingsContentHeading(key: "Privacy Policy")
                privacyCard(
                    "Your data",
                    message:
                        "Your saved items and reading progress sync when you sign in. Guest data stays on this device.",
                    symbol: "person.crop.circle")
                privacyCard(
                    "Optional diagnostics",
                    message:
                        "Usage statistics and crash reports are optional. They never include your reading text, notes or account details.",
                    symbol: "chart.bar.xaxis")
                privacyCard(
                    "Privacy & data", message: "Export your data or delete your account in Settings.",
                    symbol: "lock.shield")
                Link(destination: policyURL) {
                    Label("Privacy Policy", systemImage: "arrow.up.right")
                        .appFont(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(palette.textPrimary)
                        .background(palette.surfaceElevated, in: Capsule())
                }
                .accessibilityIdentifier("settings.privacy.fullPolicy")
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.xs)
            .padding(.bottom, Theme.Spacing.lg)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background { DashboardBackdrop() }
        .settingsNavigationChrome()
    }

    private func privacyCard(_ title: LocalizedStringKey, message: LocalizedStringKey, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: symbol)
                .appFont(.headline)
                .foregroundStyle(palette.textPrimary)
            Text(message).appFont(.subheadline).foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { DashboardGlass() }
    }
}

private struct SettingsCreditsView: View {
    private struct FontCredit: Identifiable {
        let name: String
        let file: String
        var id: String { file }
    }
    private static let fonts = [
        FontCredit(name: "Sora", file: "Sora-OFL"),
        FontCredit(name: "Literata", file: "Literata-OFL"),
        FontCredit(name: "Noto Sans", file: "NotoSans-OFL"),
        FontCredit(name: "Amiri", file: "Amiri-OFL"),
        FontCredit(name: "Scheherazade New", file: "ScheherazadeNew-OFL"),
        FontCredit(name: "Noto Naskh Arabic", file: "NotoNaskhArabic-OFL"),
    ]
    @Environment(\.readerPalette) private var palette

    var body: some View {
        SettingsList("Credits") {
            Section("Fonts") {
                ForEach(Self.fonts) { credit in
                    NavigationLink {
                        FontCreditView(name: credit.name, file: credit.file)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: credit.name).appFont(.body)
                            Text(verbatim: "SIL Open Font License 1.1").appFont(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
            Section("Music") {
                SettingsLinkRow(
                    title: "Ambiment", subtitle: "Kevin MacLeod", systemImage: "music.note",
                    destination: URL(string: "https://hadithly.app/credits/")!)
                Link(destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!) {
                    Text(verbatim: "CC BY 4.0")
                }
            }
            Section {
                SettingsLinkRow(
                    title: "Credits", subtitle: nil, systemImage: "arrow.up.right",
                    destination: URL(string: "https://hadithly.app/credits/")!)
            }
        }
    }
}

private struct FontCreditView: View {
    let name: String
    let file: String
    @State private var text: String?
    @Environment(\.readerPalette) private var palette
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                SettingsContentHeading(key: name, verbatim: true)
                if let text {
                    Text(verbatim: text).appFont(.body).textSelection(.enabled)
                } else {
                    Link("SIL Open Font License 1.1", destination: URL(string: "https://openfontlicense.org/")!)
                }
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.xs)
            .padding(.bottom, Theme.Spacing.lg)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background { DashboardBackdrop() }
        .foregroundStyle(palette.textPrimary)
        .settingsNavigationChrome()
        .task {
            let url =
                Bundle.main.url(forResource: file, withExtension: "txt")
                ?? Bundle.main.url(forResource: file, withExtension: "txt", subdirectory: "Fonts")
            if let url { text = try? String(contentsOf: url, encoding: .utf8) }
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
    @Environment(\.readerPalette) private var palette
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
        .foregroundStyle(palette.textSecondary)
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
        "No translation yet",
        "Wi-Fi only",
    ]
    static func removed(_ name: String, locale: Locale) -> String {
        AppLocalization.format(
            "Deleted the %@ files. Your saved items and positions stay.", locale: locale, "\u{2068}" + name + "\u{2069}"
        )
    }
    static func message(_ source: String, locale: Locale) -> String {
        if keys.contains(source), !source.contains("%@"), !source.contains("%lld") {
            return AppLocalization.string(source, locale: locale)
        }
        if source.hasPrefix("Could not check for updates ("),
            source.hasSuffix("). Your downloads keep working offline.")
        {
            return AppLocalization.string(
                "Could not check for updates. Your downloads keep working offline.", locale: locale)
        }
        let storage = #"^Not enough storage: need ([0-9.]+ [A-Z]+), ([0-9.]+ [A-Z]+) free\.$"#
        if let values = captures(storage, source), values.count == 2 {
            return AppLocalization.format("Not enough storage: need %@, %@ free.", locale: locale, values[0], values[1])
        }
        if let values = captures(
            #"^The new file is missing ([0-9]+) of your saved hadiths\. Your copy stays active\.$"#, source),
            let count = Int(values[0])
        {
            return AppLocalization.format(
                "The new file is missing %lld of your saved hadiths. Your copy stays active.", locale: locale, count)
        }
        return AppLocalization.string("Download failed.", locale: locale)
    }
    private static func captures(_ pattern: String, _ source: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source))
        else { return nil }
        return (1..<match.numberOfRanges).compactMap {
            Range(match.range(at: $0), in: source).map { String(source[$0]) }
        }
    }
}

struct OfflineStatusNotice: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    let source: String
    var body: some View {
        Text(OfflineCopy.message(source, locale: locale)).appFont(.caption).foregroundStyle(palette.textSecondary)
            .accessibilityIdentifier("settings.offline.notice")
    }
}

#if DEBUG
struct OfflineNoticeCopyAuditFixture: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @State private var index = 0
    @State private var callbacks = 0
    private let name = "Original %lld %@ اسم"
    var body: some View {
        SettingsList("Offline storage") {
            Section {
                Text(name).accessibilityIdentifier("offlineAudit.name")
                Text(rendered).appFont(.caption).foregroundStyle(palette.textSecondary).accessibilityIdentifier(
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
        case 23:
            return OfflineCopy.message(
                "The new file is missing 2 of your saved hadiths. Your copy stays active.", locale: locale)
        default: return OfflineCopy.message(key, locale: locale)
        }
    }
}
#endif
