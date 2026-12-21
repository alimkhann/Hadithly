import AVFoundation
import CoreTransferable
import ImageIO
import MessageUI
import PhotosUI
import Speech
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct BetaFeedbackActionKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var openBetaFeedback: (() -> Void)? {
        get { self[BetaFeedbackActionKey.self] }
        set { self[BetaFeedbackActionKey.self] = newValue }
    }
}

struct BetaFeedbackHost: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("betaFeedback.shake") private var shake = true
    @State private var capture: (() -> UIImage?)?
    @State private var attachment: FeedbackAttachment<UIImage>?
    @State private var listenerID = UUID()

    func body(content: Content) -> some View {
        if BetaFeedbackDraft.isEnabled(in: Bundle.main.infoDictionary) {
            content
                .environment(\.openBetaFeedback, { open(.settings) })
                .background {
                    BetaShakeListener(
                        active: shake && scenePhase == .active && attachment == nil, onShake: { open(.shake) },
                        capture: $capture
                    )
                    .accessibilityHidden(true)
                    .id(listenerID)
                }
                .sheet(item: $attachment, onDismiss: reset) { draft in
                    BetaFeedbackView(attachment: draft, shake: $shake).id(draft.id)
                }
        } else {
            content
        }
    }

    private func reset() {
        listenerID = UUID()
    }

    private func open(_ entry: FeedbackAttachment<UIImage>.Entry) {
        guard scenePhase == .active, attachment == nil else { return }
        attachment = FeedbackAttachment(entry) { capture?() }
    }
}

private struct BetaFeedbackView: View {
    @Environment(\.dismiss) private var dismiss
    let attachment: FeedbackAttachment<UIImage>
    @State private var selection: PhotosPickerItem?
    @Binding var shake: Bool
    @State private var text = ""
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var phase
    @StateObject private var voice = FeedbackDictation()
    @State private var composing = false

    private var draft: BetaFeedbackDraft { BetaFeedbackDraft(text: text, info: Bundle.main.infoDictionary) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        if let image = attachment.image {
                            Image(uiImage: image)
                                .resizable().aspectRatio(contentMode: attachment.entry == .settings ? .fit : .fill)
                                .frame(width: 114, height: 114, alignment: .top)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                                .overlay(alignment: .topTrailing) {
                                    Button {
                                        attachment.clear()
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, .black.opacity(0.75))
                                            .font(.title2).frame(width: 44, height: 44)
                                    }
                                    .accessibilityLabel(Text("remove", tableName: "BetaFeedback"))
                                }
                        } else if attachment.entry == .settings {
                            if selection != nil {
                                ProgressView().frame(minHeight: 44)
                            } else {
                                PhotosPicker(selection: $selection, matching: .images) {
                                    Label {
                                        Text("add_image", tableName: "BetaFeedback")
                                    } icon: {
                                        Image(systemName: "photo.badge.plus")
                                    }
                                    .frame(minHeight: 44)
                                }
                                .accessibilityIdentifier("betaFeedback.addImage")
                                if attachment.failed {
                                    Text("image_error", tableName: "BetaFeedback").font(.footnote)
                                }
                            }
                        }
                        HStack(alignment: .bottom, spacing: 4) {
                            TextField(text: $text, axis: .vertical) {
                                Text("description", tableName: "BetaFeedback").foregroundStyle(
                                    Color(uiColor: .label).opacity(0.65))
                            }
                            .lineLimit(2...7)
                            .accessibilityIdentifier("betaFeedback.description")
                            .onChange(of: text) { _, value in
                                text = String(value.prefix(BetaFeedbackDraft.maximumCharacters))
                            }
                            .disabled(voice.active)
                            Button {
                                if voice.active {
                                    voice.stop()
                                } else {
                                    let prefix = text.isEmpty || text.last?.isWhitespace == true ? text : text + " "
                                    Task {
                                        await voice.start(locale: locale) { words in
                                            text = String((prefix + words).prefix(BetaFeedbackDraft.maximumCharacters))
                                        }
                                    }
                                }
                            } label: {
                                Image(systemName: voice.active ? "stop.circle.fill" : "mic")
                                    .font(.title2)
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(Text(voice.active ? "stop" : "dictate", tableName: "BetaFeedback"))
                            .disabled(!voice.active && text.count >= BetaFeedbackDraft.maximumCharacters)
                        }
                        if voice.unavailable {
                            Text("unavailable", tableName: "BetaFeedback").font(.footnote)
                        }
                    }
                    .padding(14)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 28))
                    Toggle(isOn: $shake) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("shake", tableName: "BetaFeedback")
                            Text("hint", tableName: "BetaFeedback").font(.footnote).foregroundStyle(
                                Color(uiColor: .label).opacity(0.76))
                        }
                    }
                    .tint(.blue)
                    .padding()
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 24))
                    Button {
                        composing = true
                    } label: {
                        Text(
                            MFMailComposeViewController.canSendMail() ? "open_email" : "share_draft",
                            tableName: "BetaFeedback"
                        )
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .background(Color(uiColor: .label).opacity(draft.canOpen ? 1 : 0.70), in: Capsule())
                    .disabled(!draft.canOpen || voice.active || selection != nil)
                    .accessibilityIdentifier("betaFeedback.openEmail")
                    VStack(spacing: 2) {
                        Text("privacy", tableName: "BetaFeedback")
                        Link(destination: SettingsLinks.support) {
                            Text("support", tableName: "BetaFeedback").underline()
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Color(uiColor: .label).opacity(0.76))
                    .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Text("send", tableName: "BetaFeedback"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .cancel) {
                        dismiss()
                    } label: {
                        Label("Cancel", systemImage: "xmark")
                    }
                }
            }
            .sheet(isPresented: $composing) {
                FeedbackComposer(bodyText: draft.body, screenshot: attachment.image, close: { composing = false })
            }
        }
        .task(id: selection) {
            guard let item = selection else { return }
            let token = attachment.begin()
            let photo = try? await item.loadTransferable(type: FeedbackPhoto.self)
            guard !Task.isCancelled, selection == item else { return }
            attachment.finish(token, image: photo.map { UIImage(cgImage: $0.image) })
            selection = nil
        }
        .onDisappear {
            voice.stop()
            if attachment.pending != nil {
                attachment.clear()
                selection = nil
            }
        }
        .onChange(of: phase) { _, value in
            if value == .background { voice.stop() }
        }
        .presentationDragIndicator(.hidden)
        .presentationBackground(Color(uiColor: .systemBackground))
        .presentationDetents([.height(510), .large])
    }
}

private struct FeedbackPhoto: Transferable {
    let image: CGImage

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { file in
            let url = file.file
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2048,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            guard let size, size > 0, size <= 20 * 1024 * 1024,
                let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { throw CocoaError(.fileReadCorruptFile) }
            return FeedbackPhoto(image: image)
        }
    }
}

private struct FeedbackComposer: UIViewControllerRepresentable {
    let bodyText: String
    let screenshot: UIImage?
    let close: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(close: close) }

    func makeUIViewController(context: Context) -> UIViewController {
        guard MFMailComposeViewController.canSendMail() else {
            var items: [Any] = [bodyText]
            if let screenshot { items.append(screenshot) }
            return UIActivityViewController(activityItems: items, applicationActivities: nil)
        }
        let mail = MFMailComposeViewController()
        mail.mailComposeDelegate = context.coordinator
        mail.setToRecipients([SettingsLinks.supportEmail])
        mail.setSubject("Hadithly beta feedback")
        mail.setMessageBody(bodyText, isHTML: false)
        if let data = screenshot?.pngData() {
            mail.addAttachmentData(data, mimeType: "image/png", fileName: "Hadithly.png")
        }
        return mail
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let close: () -> Void
        init(close: @escaping () -> Void) { self.close = close }
        func mailComposeController(
            _ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?
        ) {
            close()
        }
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
