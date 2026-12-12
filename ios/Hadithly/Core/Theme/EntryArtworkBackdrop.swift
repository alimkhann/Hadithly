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

struct OpeningBook: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var frame = 0

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let index = reduced ? 35 : frame
            Image("EntryAccount")
                .resizable()
                .frame(width: size.width * 6, height: size.height * 6)
                .offset(x: -CGFloat(index % 6) * size.width, y: -CGFloat(index / 6) * size.height)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()
                .environment(\.layoutDirection, .leftToRight)
        }
        .aspectRatio(1.6, contentMode: .fit)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task(id: reduced) {
            guard !reduced else { return }
            let start = ContinuousClock.now
            for index in 0..<36 {
                do {
                    try await Task.sleep(
                        until: start.advanced(by: .milliseconds(index * 1000 / 24)), clock: .continuous)
                } catch { return }
                frame = index
            }
        }
    }
}
