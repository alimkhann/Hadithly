import AVFoundation
import AVKit
import ClerkKit
import CoreTransferable
import ImageIO
import PhotosUI
import Speech
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct BetaFeedbackActionKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private struct GeneralFeedbackActionKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private struct TranslationFeedbackActionKey: EnvironmentKey {
    static let defaultValue: ((TranslationFeedbackContext?) -> Void)? = nil
}

extension EnvironmentValues {
    var openTranslationFeedback: ((TranslationFeedbackContext?) -> Void)? {
        get { self[TranslationFeedbackActionKey.self] }
        set { self[TranslationFeedbackActionKey.self] = newValue }
    }
    var openGeneralFeedback: (() -> Void)? {
        get { self[GeneralFeedbackActionKey.self] }
        set { self[GeneralFeedbackActionKey.self] = newValue }
    }
    var openBetaFeedback: (() -> Void)? {
        get { self[BetaFeedbackActionKey.self] }
        set { self[BetaFeedbackActionKey.self] = newValue }
    }
}

struct BetaFeedbackHost: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("betaFeedback.shake") private var shake = true
    @State private var capture: (() -> UIImage?)?
    @State private var attachment: FeedbackPresentation?
    @State private var listenerID = UUID()
    @State private var dismissLocked = false

    private struct FeedbackPresentation: Identifiable {
        let id = UUID()
        let attachment: FeedbackAttachment<UIImage>
        let scope: FeedbackAuthScope?
        let translation: TranslationFeedbackContext?
    }

    func body(content: Content) -> some View {
        if BetaFeedbackDraft.isEnabled(
            in: Bundle.main.infoDictionary, functionalLocalPreview: AppMode.isFunctionalLocalPreview
        ) {
            content
                .environment(\.openBetaFeedback, { open(.settings) })
                .environment(\.openGeneralFeedback, { open(.feedback) })
                .environment(\.openTranslationFeedback, { open(.translation, translation: $0) })
                .background {
                    BetaShakeListener(
                        active: shake && scenePhase == .active && attachment == nil, onShake: { open(.shake) },
                        capture: $capture
                    )
                    .accessibilityHidden(true)
                    .id(listenerID)
                }
                .floatingSheet(
                    item: $attachment, fraction: 0.62, fitContent: true, onDismiss: reset, dismissLocked: $dismissLocked
                ) { draft, close in
                    BetaFeedbackView(
                        attachment: draft.attachment, openedScope: draft.scope, translationContext: draft.translation,
                        close: close,
                        dismissLocked: $dismissLocked
                    ).id(draft.id)
                }
        } else {
            content
        }
    }

    private func reset() {
        dismissLocked = false
        listenerID = UUID()
    }

    private func open(_ entry: FeedbackAttachment<UIImage>.Entry, translation: TranslationFeedbackContext? = nil) {
        guard scenePhase == .active, attachment == nil else { return }
        let scope = FeedbackAuthScope.current()
        dismissLocked = false
        let presentation = FeedbackPresentation(
            attachment: FeedbackAttachment(entry) { capture?() }, scope: scope, translation: translation)
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { attachment = presentation }
    }
}

@MainActor
private enum FeedbackAuthScope: Equatable {
    case guest
    case account(LibrarySyncSession)

    static func current() -> Self? {
        guard Clerk.shared.isLoaded else { return nil }
        if let session = currentLibrarySession() { return .account(session) }
        guard Clerk.shared.session == nil, Clerk.shared.user == nil else { return nil }
        return .guest
    }

    func token() async throws -> String? {
        guard Self.current() == self else { throw FeedbackError.unavailable }
        switch self {
        case .guest: return nil
        case .account:
            guard let token = try await Clerk.shared.session?.getToken(), !token.isEmpty,
                Self.current() == self
            else { throw FeedbackError.unavailable }
            return token
        }
    }
}

private struct BetaFeedbackView: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @Environment(Clerk.self) private var clerk: Clerk?
    let attachment: FeedbackAttachment<UIImage>
    let openedScope: FeedbackAuthScope?
    let translationContext: TranslationFeedbackContext?
    let close: FloatingSheetClose
    @Binding var dismissLocked: Bool
    @State private var text = ""
    @State private var subject = ""
    @State private var collectionChoice = ""
    @State private var manualCollection = ""
    @State private var hadithReference = ""
    @State private var translationLanguage = ""
    @State private var useManualContext = false
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @AppStorage("betaFeedback.shake") private var shakeFeedback = true
    @FocusState private var subjectFocused: Bool
    @State private var media: [FeedbackMedia] = []
    @State private var images: [PhotosPickerItem] = []
    @State private var videoSelection: PhotosPickerItem?
    @State private var importing = false
    @State private var importError: LocalizedStringKey?
    @State private var preview: FeedbackMedia?
    @State private var player: AVPlayer?
    @StateObject private var voice = FeedbackDictation()
    @State private var identity = FeedbackRequestIdentity()
    @State private var captured = false
    @State private var uploadTask: Task<Void, Never>?
    @State private var attempt: UUID?
    @State private var uploadProgress = 0.0
    @State private var failed = false
    @State private var referenceUnavailable = false
    @State private var receipt: FeedbackUpload.Receipt?
    @AppStorage("betaFeedback.installID") private var installation = ""

    private var general: Bool { attachment.entry == .feedback }
    private var translationIssue: Bool { attachment.entry == .translation }
    private var collectionOptions: [LibraryEditionGroup.Edition] {
        guard let environment else { return [] }
        return LibraryEditionGroup.visible(
            LibraryEditionGroup.readerRows(
                admitted: environment.offline.curatedCollections,
                authoritativeCatalog: environment.offline.usesAuthoritativeReaderCatalog)
        ).flatMap(\.editions)
    }
    private var reportTarget: FeedbackTranslationTarget? {
        guard translationIssue else { return nil }
        if let translationContext, !useManualContext { return translationContext.target }
        let selected = collectionOptions.first { $0.slug == collectionChoice }
        return .manual(
            collection: selected?.displayName ?? (collectionChoice == "other" ? manualCollection : ""),
            reference: hadithReference, language: translationLanguage)
    }
    private var draft: BetaFeedbackDraft {
        BetaFeedbackDraft(
            text: text, subject: general ? subject : nil, translation: reportTarget, info: Bundle.main.infoDictionary)
    }
    private var generalTextTooLong: Bool {
        subject.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count > 120
            || subject.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count + 2
                + text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
                > BetaFeedbackDraft.maximumCharacters
    }
    private var endpoint: FeedbackEndpoint? {
        FeedbackEndpoint.configured(
            in: Bundle.main.infoDictionary, functionalLocalPreview: AppMode.isFunctionalLocalPreview)
    }
    private var canDictate: Bool {
        BetaFeedbackDraft.canDictate(
            in: Bundle.main.infoDictionary, functionalLocalPreview: AppMode.isFunctionalLocalPreview)
    }
    private var currentScope: FeedbackAuthScope? {
        guard clerk?.isLoaded == true else { return nil }
        return FeedbackAuthScope.current()
    }
    private var sending: Bool { attempt != nil }
    private var maximumBytes: Int { endpoint?.maximumBytes ?? FeedbackLimits.hostedBytes }
    private var imageCount: Int { media.filter { $0.kind == .image }.count }
    private var canSend: Bool {
        draft.canSubmit && (!translationIssue || reportTarget?.isValid == true) && endpoint != nil && openedScope != nil
            && openedScope == currentScope
            && FeedbackMedia.validate(media, maximumBytes: maximumBytes)
            && !sending && !importing && !voice.active
    }

    var body: some View {
        VStack(spacing: 0) {
            FloatingSheetHeader(
                title: Text(
                    general ? "feedback" : (translationIssue ? "translation_report" : "send"), tableName: "BetaFeedback"
                ), close: close,
                closeID: "betaFeedback.close", onClose: { if sending { cancelUpload() } else { close() } },
                closeEnabled: !importing)
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    if receipt != nil {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(
                            palette.interactive
                        )
                        .accessibilityHidden(true)
                        Text(general ? "feedback_sent" : "sent", tableName: "BetaFeedback").appFont(
                            .title3, weight: .semibold
                        )
                        .accessibilityIdentifier("betaFeedback.sent")
                        primaryButton("done") { close() }
                    } else {
                        if general { generalForm } else if translationIssue { translationForm } else { reportForm }
                        if sending {
                            VStack(spacing: 8) {
                                if uploadProgress > 0 {
                                    ProgressView(value: uploadProgress).tint(palette.interactive)
                                } else {
                                    ProgressView().tint(palette.interactive)
                                }
                                Text("sending", tableName: "BetaFeedback").appFont(.caption).foregroundStyle(
                                    palette.textSecondary)
                                Button {
                                    cancelUpload()
                                } label: {
                                    Text("cancel_upload", tableName: "BetaFeedback").appFont(.body)
                                }.buttonStyle(.plain).foregroundStyle(palette.textPrimary)
                                    .accessibilityIdentifier("betaFeedback.cancelUpload")
                            }
                        } else {
                            if failed {
                                Text("send_error", tableName: "BetaFeedback").appFont(.footnote)
                                    .foregroundStyle(palette.destructive)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if endpoint == nil {
                                Text("not_available", tableName: "BetaFeedback").appFont(.footnote)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Text(
                                general || translationIssue ? "feedback_privacy" : "privacy", tableName: "BetaFeedback"
                            )
                            .appFont(.footnote).foregroundStyle(palette.textSecondary).multilineTextAlignment(.center)
                            primaryButton(failed ? "retry" : (general ? "feedback_submit" : "submit"), enabled: canSend)
                            { submit() }
                            .accessibilityIdentifier("betaFeedback.submit")
                        }
                    }
                }.padding(Theme.Spacing.lg)
                    .floatingSheetHeightContribution()
            }
            .foregroundStyle(palette.textPrimary)
            .scrollDismissesKeyboard(.interactively)
            .sheetTopEdgeBlur()
        }
        .onChange(of: sending || importing, initial: true) { _, locked in dismissLocked = locked }
        .task {
            guard !captured else { return }
            captured = true
            guard openedScope == currentScope else {
                releaseMedia()
                close()
                return
            }
            FeedbackTemporaryFile.cleanupAbandoned()
            if general { subjectFocused = true }
            if translationIssue {
                translationLanguage =
                    translationContext?.target.language ?? environment?.preferences.preferences.translationLocale ?? ""
            }
            if let image = attachment.image {
                do { media.append(try FeedbackMediaProcessor.screenshot(image)) } catch { importError = "image_error" }
                attachment.clear()
            }
        }
        .task(id: images) {
            guard !images.isEmpty else { return }
            let selection = images
            importing = true
            importError = nil
            defer {
                if images == selection {
                    images = []
                    importing = false
                }
            }
            for item in selection {
                guard !Task.isCancelled, images == selection, openedScope == currentScope else { return }
                do {
                    guard let photo = try await item.loadTransferable(type: FeedbackPhoto.self) else {
                        throw FeedbackError.invalidMedia
                    }
                    guard !Task.isCancelled, images == selection, openedScope == currentScope else { return }
                    append(photo.media)
                } catch {
                    if !Task.isCancelled { importError = "image_error" }
                }
            }
        }
        .task(id: videoSelection) {
            guard let item = videoSelection else { return }
            importing = true
            importError = nil
            defer {
                if videoSelection == item {
                    videoSelection = nil
                    importing = false
                }
            }
            do {
                guard let video = try await item.loadTransferable(type: FeedbackVideo.self) else {
                    throw FeedbackError.invalidMedia
                }
                guard !Task.isCancelled, videoSelection == item, openedScope == currentScope else { return }
                append(video.media)
            } catch {
                if !Task.isCancelled { importError = "video_error" }
            }
        }
        .onChange(of: currentScope) { _, scope in
            if captured, scope != openedScope {
                cancelUpload()
                releaseMedia()
                close()
            }
        }
        .onDisappear {
            voice.stop()
            cancelUpload()
            releaseMedia()
        }
        .onChange(of: phase) { _, value in
            if value == .background {
                voice.stop()
                player?.pause()
            }
        }
    }

    private var generalForm: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: 7) {
                Text("subject", tableName: "BetaFeedback").appFont(.caption, weight: .medium)
                    .foregroundStyle(palette.textSecondary)
                TextField(text: $subject) {
                    Text("subject_hint", tableName: "BetaFeedback")
                }
                .appFont(.body)
                .focused($subjectFocused)
                .accessibilityLabel(Text("subject", tableName: "BetaFeedback"))
                .accessibilityIdentifier("feedback.subject")
                .disabled(sending)
                .onChange(of: subject) { _, _ in
                    identity.contentChanged()
                    failed = false
                }
            }
            .padding(14)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 7) {
                Text("message", tableName: "BetaFeedback").appFont(.caption, weight: .medium)
                    .foregroundStyle(palette.textSecondary)
                TextField(text: $text, axis: .vertical) {
                    Text("message_hint", tableName: "BetaFeedback")
                }
                .appFont(.body).lineLimit(4...8)
                .accessibilityLabel(Text("message", tableName: "BetaFeedback"))
                .accessibilityIdentifier("feedback.message")
                .disabled(sending)
                .onChange(of: text) { _, _ in
                    identity.contentChanged()
                    failed = false
                }
            }
            .padding(14)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
            if generalTextTooLong {
                Text("text_limit", tableName: "BetaFeedback").appFont(.footnote)
                    .foregroundStyle(palette.destructive)
            }
        }
    }

    private var translationForm: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if let context = translationContext, !useManualContext {
                VStack(alignment: .leading, spacing: 5) {
                    Text(context.collectionLabel).appFont(.headline)
                    Text(context.referenceLabel).appFont(.subheadline).foregroundStyle(palette.textSecondary)
                    Text(SettingsLanguageDisplay.name(for: context.target.language)).appFont(.caption)
                    if let source = context.sourceLabel, !source.isEmpty {
                        Text(source).appFont(.caption).foregroundStyle(palette.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(palette.surfaceElevated, in: Theme.Shape.control)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("feedback.translation.context")
                if referenceUnavailable, context.target.kind != .manual {
                    Button {
                        collectionChoice = "other"
                        manualCollection = [context.collectionLabel, context.sourceLabel].compactMap { $0 }.filter {
                            !$0.isEmpty
                        }.joined(separator: " · ")
                        hadithReference = context.referenceLabel
                        translationLanguage = context.target.language
                        useManualContext = true
                        editedTranslation()
                    } label: {
                        Text("translation_use_reference", tableName: "BetaFeedback")
                            .appFont(.subheadline, weight: .medium).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("feedback.translation.useReference")
                }
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Picker(selection: $collectionChoice) {
                        Text("translation_collection_select", tableName: "BetaFeedback").tag("")
                        ForEach(collectionOptions) { option in
                            Text(verbatim: option.displayName).tag(option.slug)
                        }
                        Text("translation_collection_other", tableName: "BetaFeedback").tag("other")
                    } label: {
                        Text("translation_collection", tableName: "BetaFeedback")
                    }
                    .accessibilityIdentifier("feedback.translation.collection")
                    if collectionChoice == "other" {
                        TextField(text: $manualCollection) { Text("translation_collection", tableName: "BetaFeedback") }
                            .accessibilityIdentifier("feedback.translation.manualCollection")
                    }
                    Divider()
                    TextField(text: $hadithReference) { Text("translation_reference", tableName: "BetaFeedback") }
                        .accessibilityIdentifier("feedback.translation.reference")
                    Divider()
                    Picker(selection: $translationLanguage) {
                        Text("translation_language_select", tableName: "BetaFeedback").tag("")
                        ForEach(SupportedLanguages.websiteAll) { option in
                            Text(verbatim: option.name).tag(option.code)
                        }
                    } label: {
                        Text("translation_language", tableName: "BetaFeedback")
                    }
                    .accessibilityIdentifier("feedback.translation.language")
                }
                .appFont(.body)
                .padding(14)
                .background(palette.surfaceElevated, in: Theme.Shape.control)
                .disabled(sending)
                .onChange(of: collectionChoice) { _, _ in editedTranslation() }
                .onChange(of: manualCollection) { _, _ in editedTranslation() }
                .onChange(of: hadithReference) { _, _ in editedTranslation() }
                .onChange(of: translationLanguage) { _, _ in editedTranslation() }
            }
            TextField(text: $text, axis: .vertical) {
                Text("translation_reason", tableName: "BetaFeedback")
            }
            .appFont(.body)
            .lineLimit(4...8)
            .padding(14)
            .background(palette.surfaceElevated, in: Theme.Shape.control)
            .accessibilityIdentifier("feedback.translation.reason")
            .disabled(sending)
            .onChange(of: text) { _, _ in editedTranslation() }
            if text.unicodeScalars.count > BetaFeedbackDraft.maximumCharacters
                || manualCollection.unicodeScalars.count > 120 || hadithReference.unicodeScalars.count > 120
            {
                Text("translation_limit", tableName: "BetaFeedback").appFont(.footnote).foregroundStyle(
                    palette.destructive)
            }
        }
    }

    private func editedTranslation() {
        identity.contentChanged()
        failed = false
        referenceUnavailable = false
    }

    private var reportForm: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .bottom, spacing: 4) {
                TextField(text: $text, axis: .vertical) {
                    Text("description", tableName: "BetaFeedback").foregroundStyle(palette.textSecondary)
                }
                .appFont(.body).lineLimit(4...8)
                .accessibilityIdentifier("betaFeedback.description")
                .onChange(of: text) { _, value in
                    let bounded = BetaFeedbackDraft.bounded(value)
                    if bounded != value { text = bounded }
                    identity.contentChanged()
                    failed = false
                }
                .disabled(voice.active || sending)
                if canDictate {
                    Button {
                        if voice.active {
                            voice.stop()
                        } else {
                            let prefix = text.isEmpty || text.last?.isWhitespace == true ? text : text + " "
                            Task {
                                await voice.start(locale: locale) { words in
                                    text = BetaFeedbackDraft.bounded(prefix + words)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: voice.active ? "stop.circle.fill" : "mic")
                            .font(.title2).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text(voice.active ? "stop" : "dictate", tableName: "BetaFeedback"))
                    .accessibilityIdentifier("betaFeedback.dictate")
                    .disabled(
                        sending || (!voice.active && text.unicodeScalars.count >= BetaFeedbackDraft.maximumCharacters))
                }
            }
            .padding(Theme.Spacing.lg)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 18))
            if voice.unavailable { Text("unavailable", tableName: "BetaFeedback").appFont(.footnote) }
            Toggle(isOn: $shakeFeedback) {
                Label {
                    Text("shake", tableName: "BetaFeedback")
                } icon: {
                    Image(systemName: "iphone.radiowaves.left.and.right")
                }
            }
            .appFont(.subheadline)
            .accessibilityIdentifier("settings.row.shakeFeedback")
            .disabled(sending)
            if !media.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(media) { item in mediaTile(item) }
                    }
                }.scrollIndicators(.hidden)
            }
            if let preview {
                if let player, preview.kind == .video {
                    VideoPlayer(player: player).frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 14))
                } else if preview.kind == .image, let image = UIImage(contentsOfFile: preview.file.url.path) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 270)
                        .frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14))
                }
                Button {
                    stopPreview()
                } label: {
                    Text("close_preview", tableName: "BetaFeedback").appFont(.caption)
                }
                .frame(minHeight: 44)
            }
            if importing {
                ProgressView().frame(maxWidth: .infinity, minHeight: 44)
            } else if !sending {
                let layout =
                    typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: Theme.Spacing.sm))
                    : AnyLayout(HStackLayout(spacing: Theme.Spacing.md))
                layout {
                    if imageCount < FeedbackLimits.images {
                        PhotosPicker(
                            selection: $images, maxSelectionCount: FeedbackLimits.images - imageCount,
                            matching: .images, preferredItemEncoding: .current
                        ) {
                            Label {
                                Text("add_image", tableName: "BetaFeedback")
                            } icon: {
                                Image(systemName: "photo.badge.plus")
                            }
                            .appFont(.subheadline).frame(maxWidth: .infinity, minHeight: 44)
                            .background(palette.surfaceElevated, in: Capsule())
                        }.accessibilityIdentifier("betaFeedback.addImage")
                    }
                    if !media.contains(where: { $0.kind == .video }) {
                        PhotosPicker(selection: $videoSelection, matching: .videos, preferredItemEncoding: .current) {
                            Label {
                                Text("add_video", tableName: "BetaFeedback")
                            } icon: {
                                Image(systemName: "video.badge.plus")
                            }
                            .appFont(.subheadline).frame(maxWidth: .infinity, minHeight: 44)
                            .background(palette.surfaceElevated, in: Capsule())
                        }.accessibilityIdentifier("betaFeedback.addVideo")
                    }
                }
                Text("attachments_hint", tableName: "BetaFeedback").appFont(.caption).foregroundStyle(
                    palette.textSecondary)
                if !media.isEmpty || importError != nil {
                    Text(
                        endpoint?.maximumBytes == FeedbackLimits.localBytes ? "local_limit" : "hosted_limit",
                        tableName: "BetaFeedback"
                    ).appFont(.caption).foregroundStyle(palette.textSecondary)
                }
            }
            if let importError {
                Text(importError, tableName: "BetaFeedback").appFont(.footnote).foregroundStyle(palette.destructive)
            }
        }
    }

    private func mediaTile(_ item: FeedbackMedia) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                stopPreview()
                preview = item
                if item.kind == .video { player = AVPlayer(url: item.file.url) }
            } label: {
                ZStack {
                    if let thumbnail = item.thumbnail, let image = UIImage(data: thumbnail) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Rectangle().fill(palette.interactiveSoft)
                    }
                    if item.kind == .video {
                        Image(systemName: "play.circle.fill").font(.title).foregroundStyle(.white).shadow(radius: 2)
                    }
                }.frame(width: 96, height: 96).clipShape(RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain)
                .accessibilityLabel(
                    Text(item.kind == .video ? "preview_video" : "preview_image", tableName: "BetaFeedback"))
            Button {
                if preview?.id == item.id { stopPreview() }
                media.removeAll { $0.id == item.id }
                identity.contentChanged()
                failed = false
                importError = nil
            } label: {
                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.75)).font(.title2).frame(width: 44, height: 44)
            }.buttonStyle(.plain).disabled(sending)
                .accessibilityLabel(Text("remove", tableName: "BetaFeedback"))
        }
    }

    private func primaryButton(_ key: LocalizedStringKey, enabled: Bool = true, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            Text(key, tableName: "BetaFeedback").appFont(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(palette.onInteractive)
                .background(palette.interactive.opacity(enabled ? 1 : 0.45), in: Capsule())
        }.buttonStyle(.plain).disabled(!enabled)
    }

    private func append(_ item: FeedbackMedia) {
        guard FeedbackMedia.validate(media + [item], maximumBytes: maximumBytes) else {
            importError = "limit_error"
            return
        }
        media.append(item)
        identity.contentChanged()
        failed = false
    }

    private func stopPreview() {
        player?.pause()
        player = nil
        preview = nil
    }

    private func releaseMedia() {
        stopPreview()
        media = []
        images = []
        videoSelection = nil
        attachment.clear()
    }

    private func cancelUpload() {
        uploadTask?.cancel()
        uploadTask = nil
        attempt = nil
    }

    private func submit() {
        guard canSend, let endpoint, let scope = openedScope else { return }
        subjectFocused = false
        voice.stop()
        stopPreview()
        let requestID = identity.requestID
        let installID = UUID(uuidString: installation) ?? UUID()
        installation = installID.uuidString.lowercased()
        let snapshot = media
        let message = draft
        let id = UUID()
        attempt = id
        uploadProgress = 0
        failed = false
        referenceUnavailable = false
        uploadTask = Task { @MainActor in
            defer {
                if attempt == id {
                    attempt = nil
                    uploadTask = nil
                }
            }
            do {
                let token = try await scope.token()
                guard !Task.isCancelled, attempt == id, scope == currentScope else { return }
                let worker = Task.detached(priority: .utility) {
                    try FeedbackUpload.multipart(
                        draft: message, media: snapshot, requestID: requestID,
                        installID: installID, maximumBytes: endpoint.maximumBytes)
                }
                let body = try await withTaskCancellationHandler(
                    operation: { try await worker.value },
                    onCancel: { worker.cancel() })
                guard !Task.isCancelled, attempt == id, scope == currentScope else { return }
                let result = try await FeedbackUpload.send(body: body, endpoint: endpoint, token: token) { fraction in
                    Task { @MainActor in
                        if attempt == id { uploadProgress = fraction }
                    }
                }
                guard !Task.isCancelled, attempt == id, scope == currentScope else { return }
                receipt = result
                releaseMedia()
            } catch {
                if !Task.isCancelled, attempt == id, scope == currentScope {
                    failed = true
                    referenceUnavailable =
                        message.translation?.kind != .manual
                        && message.translation != nil && (error as? FeedbackError) == .referenceUnavailable
                }
            }
        }
    }
}

private struct FeedbackPhoto: Transferable {
    let media: FeedbackMedia

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { file in
            FeedbackPhoto(media: try FeedbackMediaProcessor.photo(file.file))
        }
    }
}

private struct FeedbackVideo: Transferable {
    let media: FeedbackMedia

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { file in
            FeedbackVideo(media: try await FeedbackMediaProcessor.video(file.file))
        }
    }
}

enum FeedbackMediaProcessor {
    static func photo(_ url: URL) throws -> FeedbackMedia {
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            size > 0, size <= 32 * 1024 * 1024,
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2048,
                    kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary)
        else { throw FeedbackError.invalidMedia }
        return try encodePhoto(image)
    }

    @MainActor static func screenshot(_ image: UIImage) throws -> FeedbackMedia {
        guard let bitmap = image.cgImage else { throw FeedbackError.invalidMedia }
        return try encodePhoto(bitmap)
    }

    private static func encodePhoto(_ image: CGImage) throws -> FeedbackMedia {
        let file = try FeedbackTemporaryFile(extension: "jpg")
        for (pixels, quality) in [(2048, 0.86), (1536, 0.74), (1024, 0.62)] {
            try Task.checkCancellation()
            let scaled = try resize(image, maximum: pixels)
            try? FileManager.default.removeItem(at: file.url)
            guard
                let destination = CGImageDestinationCreateWithURL(
                    file.url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw FeedbackError.invalidMedia }
            // New image, new JPEG container; no original EXIF/GPS metadata copied.
            CGImageDestinationAddImage(
                destination, scaled, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination),
                let bytes = try file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize
            else { throw FeedbackError.invalidMedia }
            if (1...FeedbackLimits.imageBytes).contains(bytes) {
                return FeedbackMedia(
                    kind: .image, mimeType: "image/jpeg", byteSize: bytes,
                    file: file, thumbnail: try thumbnail(scaled), duration: nil)
            }
        }
        throw FeedbackError.limits
    }

    private static func resize(_ image: CGImage, maximum: Int) throws -> CGImage {
        let ratio = min(1, Double(maximum) / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * ratio))
        let height = max(1, Int(Double(image.height) * ratio))
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        else { throw FeedbackError.invalidMedia }
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let result = context.makeImage() else { throw FeedbackError.invalidMedia }
        return result
    }

    private static func thumbnail(_ image: CGImage) throws -> Data {
        let image = try resize(image, maximum: 320)
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw FeedbackError.invalidMedia }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw FeedbackError.invalidMedia }
        return data as Data
    }

    private static func copyVideo(_ source: URL, to destination: URL, expected: Int) throws {
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw FeedbackError.invalidMedia
        }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        var total = 0
        while let bytes = try input.read(upToCount: 64 * 1024), !bytes.isEmpty {
            try Task.checkCancellation()
            total += bytes.count
            guard total <= expected, total <= FeedbackLimits.videoBytes else { throw FeedbackError.limits }
            try output.write(contentsOf: bytes)
        }
        guard total == expected else { throw FeedbackError.invalidMedia }
    }

    static func video(_ url: URL) async throws -> FeedbackMedia {
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            (1...FeedbackLimits.videoBytes).contains(size)
        else { throw FeedbackError.limits }
        let suffix = url.pathExtension.lowercased()
        guard ["mp4", "mov", "m4v"].contains(suffix) else { throw FeedbackError.invalidMedia }
        let input = try FeedbackTemporaryFile(extension: suffix)
        try copyVideo(url, to: input.url, expected: size)
        let asset = AVURLAsset(url: input.url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0, duration <= FeedbackLimits.maximumDuration,
            !(try await asset.loadTracks(withMediaType: .video)).isEmpty
        else { throw FeedbackError.invalidMedia }
        let output = try FeedbackTemporaryFile(extension: "mp4")
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720),
            exporter.supportedFileTypes.contains(.mp4)
        else { throw FeedbackError.invalidMedia }
        exporter.metadata = []
        exporter.metadataItemFilter = AVMetadataItemFilter.forSharing()
        try await withTaskCancellationHandler(
            operation: {
                if #available(iOS 18.0, *) {
                    try await exporter.export(to: output.url, as: .mp4)
                } else {
                    exporter.outputURL = output.url
                    exporter.outputFileType = .mp4
                    await withCheckedContinuation { continuation in
                        exporter.exportAsynchronously { continuation.resume() }
                    }
                    guard exporter.status == .completed else { throw FeedbackError.invalidMedia }
                }
            }, onCancel: { exporter.cancelExport() })
        try Task.checkCancellation()
        guard let bytes = try output.url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            (1...FeedbackLimits.videoBytes).contains(bytes)
        else { throw FeedbackError.limits }
        let exported = AVURLAsset(url: output.url)
        let exportedDuration = try await exported.load(.duration).seconds
        guard exportedDuration.isFinite, exportedDuration > 0, exportedDuration <= FeedbackLimits.maximumDuration,
            !(try await exported.loadTracks(withMediaType: .video)).isEmpty
        else { throw FeedbackError.invalidMedia }
        let generator = AVAssetImageGenerator(asset: exported)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 320)
        let preview = try? await generator.image(at: .zero).image
        return FeedbackMedia(
            kind: .video, mimeType: "video/mp4", byteSize: bytes, file: output,
            thumbnail: preview.flatMap { try? thumbnail($0) }, duration: exportedDuration)
    }
}

private struct BetaShakeListener: UIViewRepresentable {
    let active: Bool
    let onShake: () -> Void

    @Binding var capture: (() -> UIImage?)?

    func makeUIView(context: Context) -> Receiver {
        let receiver = Receiver()
        DispatchQueue.main.async { [weak receiver] in
            capture = { [weak receiver] in
                guard let window = receiver?.window, window.isKeyWindow else { return nil }
                return UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
                }
            }
        }
        return receiver
    }

    func updateUIView(_ view: Receiver, context: Context) {
        view.onShake = active ? onShake : nil
        if active { view.listenWhenReady() } else { view.resignFirstResponder() }
    }

    final class Receiver: UIView {
        var onShake: (() -> Void)?

        override var canBecomeFirstResponder: Bool { onShake != nil }

        override init(frame: CGRect = .zero) {
            super.init(frame: frame)
            NotificationCenter.default.addObserver(
                self, selector: #selector(responderEnvironmentChanged(_:)), name: UIWindow.didBecomeKeyNotification,
                object: nil
            )
            NotificationCenter.default.addObserver(
                self, selector: #selector(responderEnvironmentChanged(_:)),
                name: UIResponder.keyboardDidHideNotification, object: nil
            )
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            listenWhenReady()
        }

        @objc private func responderEnvironmentChanged(_ notification: Notification) {
            listenWhenReady()
        }

        func listenWhenReady() {
            Task { @MainActor [weak self] in
                guard let self, canBecomeFirstResponder, !isFirstResponder,
                    let window, window.isKeyWindow, isVisible(in: window),
                    !hasFirstResponder(in: window)
                else { return }
                becomeFirstResponder()
            }
        }

        override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
            if motion == .motionShake, let onShake, let window, window.isKeyWindow,
                isVisible(in: window)
            {
                onShake()
            } else {
                super.motionEnded(motion, with: event)
            }
        }

        private func isVisible(in window: UIWindow) -> Bool {
            var top = window.rootViewController
            while let presented = top?.presentedViewController { top = presented }
            return top?.viewIfLoaded.map { isDescendant(of: $0) } == true
        }

        private func hasFirstResponder(in view: UIView) -> Bool {
            (view.isFirstResponder && !(view is Receiver)) || view.subviews.contains(where: hasFirstResponder(in:))
        }
    }
}

@MainActor
private final class FeedbackDictation: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var unavailable = false
    private var restoreAudio: (() -> Void)?
    private var engine: AVAudioEngine?
    private var task: SFSpeechRecognitionTask?
    private var sessionID = UUID()

    func start(locale: Locale, update: @escaping (String) -> Void) async {
        guard !active else { return }
        guard
            BetaFeedbackDraft.canDictate(
                in: Bundle.main.infoDictionary, functionalLocalPreview: AppMode.isFunctionalLocalPreview
            )
        else {
            unavailable = true
            return
        }
        unavailable = false
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition,
            recognizer.isAvailable
        else {
            unavailable = true
            return
        }
        active = true
        let id = sessionID
        let permission = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard sessionID == id else { return }
        guard permission == .authorized, await AVAudioApplication.requestRecordPermission() else {
            if sessionID == id { stop(failed: true) }
            return
        }
        guard sessionID == id, UIApplication.shared.applicationState == .active else {
            if sessionID == id { stop() }
            return
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            let input = AVAudioEngine()
            let category = audio.category
            let mode = audio.mode
            let options = audio.categoryOptions
            restoreAudio = {
                try? audio.setActive(false, options: .notifyOthersOnDeactivation)
                try? audio.setCategory(category, mode: mode, options: options)
            }
            try audio.setCategory(.record, mode: .measurement)
            try audio.setActive(true)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            let node = input.inputNode
            let format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                stop(failed: true)
                return
            }
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            engine = input
            input.prepare()
            try input.start()
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let words = result?.bestTranscription.formattedString
                let final = result?.isFinal == true
                let failed = error != nil
                Task { @MainActor in
                    guard let self, self.sessionID == id else { return }
                    if let words, !words.isEmpty { update(words) }
                    if final || failed { self.stop(failed: failed) }
                }
            }
        } catch {
            stop(failed: true)
        }
    }

    func stop(failed: Bool = false) {
        sessionID = UUID()
        active = false
        unavailable = failed
        task?.cancel()
        task = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        restoreAudio?()
        restoreAudio = nil
    }
}
