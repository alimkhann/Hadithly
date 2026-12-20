import MessageUI
import SwiftUI
import UIKit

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
    @State private var screenshot: UIImage?
    @State private var showingDraft = false
    @State private var listenerID = UUID()

    func body(content: Content) -> some View {
        if BetaFeedbackDraft.isEnabled(in: Bundle.main.infoDictionary) {
            content
                .environment(\.openBetaFeedback, open)
                .background {
                    BetaShakeListener(active: shake && scenePhase == .active && !showingDraft, onShake: open, capture: $capture)
                        .accessibilityHidden(true)
                        .id(listenerID)
                }
                .sheet(isPresented: $showingDraft, onDismiss: { screenshot = nil; listenerID = UUID() }) {
                    BetaFeedbackView(screenshot: $screenshot, shake: $shake)
                }
        } else {
            content
        }
    }

    private func open() {
        guard scenePhase == .active, !showingDraft else { return }
        screenshot = capture?()
        showingDraft = true
    }
}

private struct BetaFeedbackView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var screenshot: UIImage?
    @Binding var shake: Bool
    @State private var text = ""
    @State private var composing = false

    private var draft: BetaFeedbackDraft { BetaFeedbackDraft(text: text, info: Bundle.main.infoDictionary) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(alignment: .leading) {
                        if let screenshot {
                            Image(uiImage: screenshot)
                                .resizable().scaledToFill()
                                .frame(width: 112, height: 112, alignment: .top)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                                .overlay(alignment: .topTrailing) {
                                    Button { self.screenshot = nil } label: {
                                        Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical)
                                            .font(.title2).frame(width: 44, height: 44).background(.regularMaterial, in: Circle())
                                    }
                                    .accessibilityLabel(Text("remove", tableName: "BetaFeedback"))
                                }
                        }
                        TextField(text: $text, axis: .vertical) {
                            Text("description", tableName: "BetaFeedback")
                        }
                        .lineLimit(3...7)
                        .accessibilityIdentifier("betaFeedback.description")
                        .onChange(of: text) { _, value in
                            text = String(value.prefix(BetaFeedbackDraft.maximumCharacters))
                        }
                    }
                    .padding()
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 24))
                    Toggle(isOn: $shake) { Text("shake", tableName: "BetaFeedback") }
                        .padding()
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 24))
                    Button { composing = true } label: {
                        Text(MFMailComposeViewController.canSendMail() ? "open_email" : "share_draft", tableName: "BetaFeedback")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(!draft.canOpen)
                    .accessibilityIdentifier("betaFeedback.openEmail")
                    Text("privacy", tableName: "BetaFeedback").font(.footnote).foregroundStyle(.secondary)
                    Text(verbatim: SettingsLinks.supportEmail).font(.footnote).textSelection(.enabled)
                }
                .multilineTextAlignment(.leading)
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Text("send", tableName: "BetaFeedback"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Label("Cancel", systemImage: "xmark") }
                }
            }
            .sheet(isPresented: $composing) {
                FeedbackComposer(bodyText: draft.body, screenshot: screenshot, close: { composing = false })
            }
        }
        .presentationDetents([.fraction(0.68), .large])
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
        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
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
                self, selector: #selector(responderEnvironmentChanged(_:)), name: UIWindow.didBecomeKeyNotification, object: nil
            )
            NotificationCenter.default.addObserver(
                self, selector: #selector(responderEnvironmentChanged(_:)), name: UIResponder.keyboardDidHideNotification, object: nil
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
               isVisible(in: window) {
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
