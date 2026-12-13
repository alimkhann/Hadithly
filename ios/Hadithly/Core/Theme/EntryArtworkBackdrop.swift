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
    let position: Int
    let width: CGFloat
    let facesRight: Bool
    let isLoading: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened = false

    private var height: CGFloat { width / 0.66 }
    private var leadingSpine: UnitPoint { facesRight ? .leading : .trailing }

    static func width(in viewport: CGSize, sideInset: CGFloat, isLoading: Bool) -> CGFloat {
        let horizontal = (viewport.width - 2 * sideInset) / 2
        let vertical = viewport.height * (isLoading ? 0.30 : 0.22) * 0.66
        return max(0, min(164, horizontal, vertical))
    }

    var body: some View {
        let isOpen = isLoading && (reduceMotion || opened)
        let direction: CGFloat = facesRight ? 1 : -1
        let alignment: Alignment = facesRight ? .trailing : .leading
        ZStack {
            Ellipse()
                .fill(.black.opacity(0.18))
                .frame(width: width * 1.56, height: width * 0.10)
                .scaleEffect(x: isOpen ? 1 : 0.57, y: 1)
                .blur(radius: width * 0.09)
                .offset(y: height * 0.47)
            ZStack {
                OpeningBookPaper(position: position, spine: leadingSpine)
                OpeningBookLeaf(position: position, facesRight: facesRight, angle: isOpen ? 148 : 0)
            }
            .frame(width: width, height: height)
            .frame(width: width * 2, alignment: alignment)
            .offset(x: direction * width * (isOpen ? -0.08 : -0.5))
        }
        .frame(width: width * 2, height: height)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onAppear {
            guard isLoading, !reduceMotion else { return }
            withAnimation(.timingCurve(0.20, 0.75, 0.29, 1, duration: 0.28)) { opened = true }
        }
    }
}

private struct OpeningBookLeaf: View, Animatable {
    let position: Int
    let facesRight: Bool
    var angle: Double
    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        let spine: UnitPoint = facesRight ? .leading : .trailing
        ZStack {
            OpeningBookPaper(position: position, spine: spine, isLining: true)
                .opacity(angle >= 90 ? 1 : 0)
            CollectionCover(position: position)
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(angle < 90 ? 1 : 0)
        }
        .rotation3DEffect(
            .degrees(facesRight ? -angle : angle), axis: (x: 0, y: 1, z: 0), anchor: spine, perspective: 0.24
        )
    }
}

private struct OpeningBookPaper: View {
    let position: Int
    let spine: UnitPoint
    var isLining = false

    var body: some View {
        let ink = ReaderPalette.paper
        let shape = RoundedRectangle(cornerRadius: Theme.Spacing.xs, style: .continuous)
        ZStack {
            shape.fill(CollectionCover.bindingColor(for: position))
            shape.fill(ink.divider).padding(2)
            shape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: ink.divider, location: 0),
                            .init(color: isLining ? ink.surface : ink.background, location: 0.16),
                            .init(color: ink.surfaceElevated, location: 1),
                        ],
                        startPoint: spine, endPoint: spine == .leading ? .trailing : .leading
                    )
                )
                .overlay {
                    if isLining {
                        shape
                            .strokeBorder(ink.textPrimary.opacity(0.16), lineWidth: 1)
                            .padding(Theme.Spacing.sm)
                    }
                }
                .padding(.bottom, isLining ? 2 : 5)
                .padding([.top, .leading, .trailing], 2)
        }
    }
}
