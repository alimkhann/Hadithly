import SwiftUI

struct EntryArtworkBackdrop: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        palette.background
            .overlay {
                if !reduceTransparency {
                    RadialGradient(
                        colors: [palette.textPrimary.opacity(0.09), .clear],
                        center: .top, startRadius: 0, endRadius: 360
                    )
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

struct EntryObject: View {
    enum Subject: String {
        case search = "EntrySearch"
        case saved = "EntrySaved"
        case downloads = "EntryDownloads"
    }

    let subject: Subject
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var visible = false

    var body: some View {
        Image(subject.rawValue)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .scaleEffect(visible || reduced ? 1 : 0.92)
            .opacity(visible || reduced ? 1 : 0)
            .onAppear {
                withAnimation(reduced ? nil : .smooth(duration: 0.36)) { visible = true }
            }
    }
}
