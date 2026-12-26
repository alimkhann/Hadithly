import SwiftUI

/// A single pass of reflected light on the existing action, not a pulsing button.
struct WelcomeTapShimmer: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif

    private var label: some View {
        Text("Tap to explore").appFont(.body, weight: .medium)
    }

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(content)
        #else
        return content
        #endif
    }

    private var content: some View {
        label.foregroundStyle(.white.opacity(0.66))
            .shadow(color: .black.opacity(0.92), radius: 3, y: 1)
            .overlay {
                if !reduced {
                    TimelineView(.animation(minimumInterval: 1 / 30)) { clock in
                        let phase = clock.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.8) / 2.8
                        let x = -0.65 + 2.30 * phase
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.93), .clear],
                            startPoint: UnitPoint(x: x - 0.24, y: 0.40),
                            endPoint: UnitPoint(x: x + 0.24, y: 0.60)
                        )
                        .mask { label }
                    }
                    .accessibilityHidden(true)
                }
            }
    }
}
