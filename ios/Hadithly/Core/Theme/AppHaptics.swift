import SwiftUI
import UIKit

/// App-owned tactile cues may be disabled locally. The native UIKit and
/// SwiftUI feedback APIs retain the platform's own hardware/system policy.
enum AppHaptics {
    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: AppInterfacePreferences.hapticsKey) as? Bool ?? true
    }

    static func performIfEnabled(defaults: UserDefaults = .standard, _ feedback: () -> Void) {
        if isEnabled(defaults: defaults) { feedback() }
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat? = nil) {
        performIfEnabled {
            let generator = UIImpactFeedbackGenerator(style: style)
            if let intensity {
                generator.impactOccurred(intensity: intensity)
            } else {
                generator.impactOccurred()
            }
        }
    }

    static func selection() {
        performIfEnabled { UISelectionFeedbackGenerator().selectionChanged() }
    }

    static func notification(_ kind: UINotificationFeedbackGenerator.FeedbackType) {
        performIfEnabled { UINotificationFeedbackGenerator().notificationOccurred(kind) }
    }
}

/// Coalesces a carousel's intermediate geometry positions into a single
/// committed tactile selection. A tap may commit immediately; its ensuing
/// programmatic scroll must not emit again.
struct SettledHapticSelection<Value: Equatable> {
    private(set) var selected: Value
    private var userScrolling = false

    init(_ selected: Value) { self.selected = selected }

    mutating func beginScroll() { userScrolling = true }

    mutating func settle(_ value: Value?) -> Bool {
        guard userScrolling else { return false }
        userScrolling = false
        guard let value else { return false }
        return commit(value)
    }

    mutating func commit(_ value: Value) -> Bool {
        userScrolling = false
        guard value != selected else { return false }
        selected = value
        return true
    }
}

extension View {
    func appSelectionFeedback<Value: Equatable>(
        trigger: Value,
        condition: @escaping (Value, Value) -> Bool = { _, _ in true }
    ) -> some View {
        sensoryFeedback(.selection, trigger: trigger) { old, new in
            AppHaptics.isEnabled() && condition(old, new)
        }
    }
}
