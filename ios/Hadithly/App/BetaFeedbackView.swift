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
    @State private var showingDraft = false
    @State private var listenerID = UUID()

    func body(content: Content) -> some View {
        if BetaFeedbackDraft.isEnabled(in: Bundle.main.infoDictionary) {
            content
                .environment(\.openBetaFeedback, open)
                .background {
                    BetaShakeListener(active: scenePhase == .active && !showingDraft, onShake: open)
                        .accessibilityHidden(true)
                        .id(listenerID)
                }
                .sheet(isPresented: $showingDraft, onDismiss: { listenerID = UUID() }) {
                    BetaFeedbackView()
                }
        } else {
            content
        }
    }

    private func open() {
        guard scenePhase == .active, !showingDraft else { return }
        showingDraft = true
    }
}

private struct BetaFeedbackView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var text = ""
    @State private var emailUnavailable = false

    private var draft: BetaFeedbackDraft { BetaFeedbackDraft(text: text, info: Bundle.main.infoDictionary) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 130)
                        .accessibilityLabel(Text("description", tableName: "BetaFeedback"))
                        .accessibilityIdentifier("betaFeedback.description")
                        .onChange(of: text) { _, value in
                            if value.count > BetaFeedbackDraft.maximumCharacters {
                                text = String(value.prefix(BetaFeedbackDraft.maximumCharacters))
                            }
                        }
                } header: {
                    Text("description", tableName: "BetaFeedback")
                } footer: {
                    Text("privacy", tableName: "BetaFeedback")
                }

                Section {
                    Button {
                        guard let url = draft.mailURL(to: SettingsLinks.supportEmail) else { return }
                        openURL(url) { accepted in
                            if !accepted { emailUnavailable = true }
                        }
                    } label: {
                        Label {
                            Text("open_email", tableName: "BetaFeedback")
                        } icon: {
                            Image(systemName: "envelope")
                        }
                    }
                    .disabled(!draft.canOpen)
                    .accessibilityIdentifier("betaFeedback.openEmail")

                    if emailUnavailable {
                        ShareLink(item: draft.body) {
                            Text("share_draft", tableName: "BetaFeedback")
                        }
                        .disabled(!draft.canOpen)
                    }
                } footer: {
                    if emailUnavailable { Text(verbatim: SettingsLinks.supportEmail) }
                }
            }
            .navigationTitle(Text("send", tableName: "BetaFeedback"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

private struct BetaShakeListener: UIViewRepresentable {
    let active: Bool
    let onShake: () -> Void

    func makeUIView(context: Context) -> Receiver { Receiver() }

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
                      let window, window.isKeyWindow, window.rootViewController?.presentedViewController == nil,
                      !hasFirstResponder(in: window)
                else { return }
                becomeFirstResponder()
            }
        }

        override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
            if motion == .motionShake, let onShake, let window, window.isKeyWindow,
               window.rootViewController?.presentedViewController == nil {
                onShake()
            } else {
                super.motionEnded(motion, with: event)
            }
        }

        private func hasFirstResponder(in view: UIView) -> Bool {
            view.isFirstResponder || view.subviews.contains(where: hasFirstResponder(in:))
        }
    }
}
