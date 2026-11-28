import SwiftUI
import UIKit

@MainActor
@Observable
final class ReaderBrightnessSession {
    private let read: @MainActor () -> CGFloat
    private let write: @MainActor (CGFloat) -> Void
    private var baseline: CGFloat?
    private var lastWritten: CGFloat?
    private var desired: CGFloat?
    private var suspendedBaseline: CGFloat?
    private(set) var value: Double

    init(
        read: @escaping @MainActor () -> CGFloat = { UIScreen.main.brightness },
        write: @escaping @MainActor (CGFloat) -> Void = { UIScreen.main.brightness = $0 }
    ) {
        self.read = read
        self.write = write
        value = Double(read())
    }

    func resume() {
        guard baseline == nil else { return }
        let current = read()
        baseline = current
        if let desired, let suspendedBaseline, approximatelyEqual(current, suspendedBaseline) {
            apply(desired)
        } else {
            desired = nil
            value = Double(current)
        }
        self.suspendedBaseline = nil
    }

    func set(_ newValue: Double) {
        guard baseline != nil else { return }
        observeSystemChange()
        let brightness = CGFloat(min(1, max(0.05, newValue)))
        desired = brightness
        apply(brightness)
    }

    func observeSystemChange() {
        guard baseline != nil else { return }
        let current = read()
        if let lastWritten, approximatelyEqual(current, lastWritten) { return }
        baseline = current
        self.lastWritten = nil
        desired = nil
        value = Double(current)
    }

    func suspend() {
        guard let baseline else { return }
        let current = read()
        if let lastWritten, approximatelyEqual(current, lastWritten) {
            write(baseline)
            suspendedBaseline = baseline
        } else {
            desired = nil
            suspendedBaseline = current
        }
        self.baseline = nil
        lastWritten = nil
    }

    func finish() {
        suspend()
        desired = nil
        suspendedBaseline = nil
        value = Double(read())
    }

    private func apply(_ brightness: CGFloat) {
        lastWritten = brightness
        value = Double(brightness)
        write(brightness)
    }

    private func approximatelyEqual(_ a: CGFloat, _ b: CGFloat) -> Bool {
        abs(a - b) < 0.005
    }
}

private struct ReaderBrightnessKey: EnvironmentKey {
    static let defaultValue: ReaderBrightnessSession? = nil
}

extension EnvironmentValues {
    var readerBrightnessSession: ReaderBrightnessSession? {
        get { self[ReaderBrightnessKey.self] }
        set { self[ReaderBrightnessKey.self] = newValue }
    }
}

private struct ReaderBrightnessScope: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session = ReaderBrightnessSession()

    func body(content: Content) -> some View {
        content
            .environment(\.readerBrightnessSession, session)
            .onAppear { if scenePhase == .active { session.resume() } }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { session.resume() } else { session.suspend() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScreen.brightnessDidChangeNotification)) { _ in
                session.observeSystemChange()
            }
            .onDisappear { session.finish() }
    }
}

extension View {
    func readerBrightnessScope() -> some View { modifier(ReaderBrightnessScope()) }
}
