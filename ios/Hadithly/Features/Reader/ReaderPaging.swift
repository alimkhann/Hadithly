import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

enum ReaderPageTurn: Equatable, Hashable {
    case previous
    case next
}

enum ReaderSwipeDirection {
    case left
    case right
}

struct ReaderPagingPolicy {
    let pageDirection: HorizontalDirection

    init(preferences: ReaderPreferences) {
        pageDirection = ReaderPreferencesValidator
            .directionMetadata(for: preferences)
            .pageDirection
    }

    init(pageDirection: HorizontalDirection) {
        self.pageDirection = pageDirection
    }

    func turn(for swipe: ReaderSwipeDirection) -> ReaderPageTurn {
        switch (pageDirection, swipe) {
        case (.ltr, .left), (.rtl, .right):
            .next
        case (.ltr, .right), (.rtl, .left):
            .previous
        }
    }

    func destination(from index: Int, pageCount: Int, turn: ReaderPageTurn) -> Int? {
        guard pageCount > 0, index >= 0, index < pageCount else { return nil }
        let candidate = turn == .next ? index + 1 : index - 1
        return candidate >= 0 && candidate < pageCount ? candidate : nil
    }

    var endControlOrder: [ReaderPageTurn] {
        pageDirection == .ltr ? [.previous, .next] : [.next, .previous]
    }
}

enum ReaderScrollRestoration {
    static func anchorY(
        normalizedOffset: Double,
        itemHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> CGFloat {
        guard itemHeight > viewportHeight, viewportHeight > 0 else { return 0 }
        let offset = CGFloat(min(1, max(0, normalizedOffset))) * itemHeight
        return max(0, offset / (itemHeight - viewportHeight))
    }
}


enum ReaderHapticEvent: String, Equatable, CaseIterable {
    case menuToggle
    case menuItemTap
    case contextMenuOpen
    case bookmarkAdd
    case bookmarkRemove
    case favoriteAdd
    case favoriteRemove
    case layersRejected
}

enum ReaderHapticStyle: Equatable {
    case light
    case medium
    case error
}

enum ReaderHaptics {
    static func style(for event: ReaderHapticEvent) -> ReaderHapticStyle {
        switch event {
        case .menuToggle, .menuItemTap, .contextMenuOpen, .bookmarkRemove, .favoriteRemove:
            .light
        case .bookmarkAdd, .favoriteAdd:
            .medium
        case .layersRejected:
            .error
        }
    }
}

protocol ReaderHapticPlayer {
    func play(_ event: ReaderHapticEvent)
}

struct SystemReaderHapticPlayer: ReaderHapticPlayer {
    func play(_ event: ReaderHapticEvent) {
        switch ReaderHaptics.style(for: event) {
        case .light:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .medium:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .error:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

enum ReaderHapticDispatcher {
    static var shared: any ReaderHapticPlayer = SystemReaderHapticPlayer()

    static func trigger(_ event: ReaderHapticEvent) {
        shared.play(event)
    }
}

@MainActor
final class ReaderIdleTouchActivity {
    private(set) var isActive = false
    private var lastRelease: TimeInterval?

    func record(_ active: Bool, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        isActive = active
        if !active { lastRelease = time }
    }

    func remaining(at time: TimeInterval, startedAt: TimeInterval) -> TimeInterval? {
        guard !isActive else { return nil }
        return max(0, max(startedAt, lastRelease ?? startedAt) + 8 - time)
    }
}

@MainActor
final class ReaderPagingPanHandler: NSObject, UIGestureRecognizerDelegate {
    var pageDirection: HorizontalDirection
    var isEnabled: () -> Bool
    var onTurn: (ReaderPageTurn) -> Void
    var onProgress: (CGFloat) -> Void
    var onRelease: ((ReaderPageTurn?) -> Void)?
    var onTouchActivity: ((Bool) -> Void)?
    private weak var touchObserver: ReaderTouchObserver?
    private(set) var axisLock: ReaderAxisLock = .undecided
    private(set) weak var recognizer: UIPanGestureRecognizer?

    init(
        pageDirection: HorizontalDirection,
        isEnabled: @escaping () -> Bool,
        onTurn: @escaping (ReaderPageTurn) -> Void,
        onProgress: @escaping (CGFloat) -> Void = { _ in },
        onRelease: ((ReaderPageTurn?) -> Void)? = nil,
        onTouchActivity: ((Bool) -> Void)? = nil
    ) {
        self.pageDirection = pageDirection
        self.isEnabled = isEnabled
        self.onTurn = onTurn
        self.onProgress = onProgress
        self.onRelease = onRelease
        self.onTouchActivity = onTouchActivity
    }

    func installIfNeeded(on window: UIView) {
        guard recognizer == nil else { return }
        let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        recognizer.delegate = self
        recognizer.cancelsTouchesInView = false
        recognizer.maximumNumberOfTouches = 1
        window.addGestureRecognizer(recognizer)
        self.recognizer = recognizer
        if onTouchActivity != nil {
            let observer = ReaderTouchObserver { [weak self] active in self?.onTouchActivity?(active) }
            window.addGestureRecognizer(observer)
            touchObserver = observer
        }
    }

    func uninstall() {
        if let touchObserver { touchObserver.view?.removeGestureRecognizer(touchObserver) }
        touchObserver = nil
        guard let recognizer else { return }
        recognizer.view?.removeGestureRecognizer(recognizer)
        self.recognizer = nil
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        handle(
            state: recognizer.state,
            translation: recognizer.translation(in: recognizer.view),
            velocity: recognizer.velocity(in: recognizer.view)
        )
    }

    func handle(
        state: UIGestureRecognizer.State,
        translation: CGPoint,
        velocity: CGPoint
    ) {
        guard isEnabled() else { return }
        switch state {
        case .began:
            axisLock = .undecided
            onProgress(0)
            return
        case .changed:
            axisLock = ReaderAxisLockPolicy.update(current: axisLock, translation: translation)
            onProgress(axisLock == .horizontal ? translation.x : 0)
            return
        case .ended:
            axisLock = ReaderAxisLockPolicy.update(current: axisLock, translation: translation)
            let turn = ReaderDragRelease.turn(
                translation: translation,
                velocity: velocity,
                lock: axisLock,
                pageDirection: pageDirection
            )
            axisLock = .undecided
            if let turn {
                onTurn(turn)
            }
            if onRelease != nil {
                onRelease?(turn)
            } else {
                onProgress(0)
            }
            return
        default:
            axisLock = .undecided
            if onRelease != nil {
                onRelease?(nil)
            } else {
                onProgress(0)
            }
            return
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

private final class ReaderTouchObserver: UIGestureRecognizer {
    private let onActivity: (Bool) -> Void
    private var touches = Set<UITouch>()

    init(onActivity: @escaping (Bool) -> Void) {
        self.onActivity = onActivity
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if self.touches.isEmpty { onActivity(true) }
        self.touches.formUnion(touches)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        self.touches.subtract(touches)
        if self.touches.isEmpty {
            onActivity(false)
            state = .failed
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        touchesEnded(touches, with: event)
    }

    override func reset() {
        super.reset()
        if !touches.isEmpty {
            touches.removeAll()
            onActivity(false)
        }
    }
}
