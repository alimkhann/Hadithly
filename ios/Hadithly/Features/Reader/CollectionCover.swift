import SwiftUI
import UIKit

/// A small, code-native book object shared by Home and Library. The artwork is
/// deliberately wordless: collection identity remains available as accessible
/// text beside the cover rather than competing with the reader's typography.
struct CollectionCover: View {
    let position: Int
    var aspectRatio: CGFloat = 0.66

    private var image: UIImage? {
        guard let url = Bundle.main.url(
            forResource: CollectionCoverPalette.resource(for: position),
            withExtension: "png"
        ) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(CollectionCoverPalette.paper(for: position))
                }
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
                Rectangle()
                    .fill(LinearGradient(colors: [.black.opacity(0.34), .clear], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(5, proxy.size.width * 0.075))
                Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: 1)
                    .padding(.leading, max(5, proxy.size.width * 0.075))
            }
            .shadow(color: Color.black.opacity(0.42), radius: 10, x: 4, y: 7)
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

private enum CollectionCoverPalette {
    static func resource(for position: Int) -> String {
        ["cover_bukhari", "cover_muslim", "cover_sunan_nasai", "cover_abu_dawood", "cover_tirmidhi", "cover_ibn_majah", "cover_mishkat"][safe: position - 1] ?? "cover_bukhari"
    }

    static func paper(for position: Int) -> Color {
        ["C8A46D", "A96F61", "8B9B86", "B48F77", "8F93A5", "9A8065", "78949A"][safe: position - 1]
            .map(Color.init(hex:)) ?? Theme.surfaceElevated
    }

}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

enum ReaderEntrySource: Hashable {
    case collection(String)
    case daily
    case continueReading(String)
    case saved(String)
    case onboarding
}

extension View {
    @ViewBuilder
    func readerEntrySource(_ source: ReaderEntrySource, in namespace: Namespace.ID?) -> some View {
        if #available(iOS 18, *), let namespace {
            matchedTransitionSource(id: source, in: namespace)
        } else {
            self
        }
    }

    func readerEntryCover(item: Binding<ReaderOpenTarget?>, in namespace: Namespace.ID? = nil) -> some View {
        modifier(ReaderEntryCover(item: item, namespace: namespace))
    }
}

private struct ReaderEntryCover: ViewModifier {
    @Binding var item: ReaderOpenTarget?
    let namespace: Namespace.ID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $item) { target in
            destination(target)
        }
        .transaction(value: item?.id) { transaction in
            if reduceMotion {
                transaction.disablesAnimations = true
            } else if #unavailable(iOS 27) {
                if #unavailable(iOS 18) {
                    transaction.disablesAnimations = true
                } else if item?.entrySource == nil || namespace == nil {
                    transaction.disablesAnimations = true
                }
            }
        }
    }

    @ViewBuilder
    private func destination(_ target: ReaderOpenTarget) -> some View {
        let reader = ReaderView(
            collectionSlug: target.slug, collectionName: target.name,
            openVolumeId: target.volumeId, openHadithNumber: target.hadithNumber,
            openPosition: target.position, targetSource: target.source
        )
        .interactiveDismissDisabled()
        if reduceMotion {
            reader
        } else if #available(iOS 18, *), let source = target.entrySource, let namespace {
            reader.navigationTransition(.zoom(sourceID: source, in: namespace))
        } else if #available(iOS 27, *) {
            reader.navigationTransition(.crossFade)
        } else {
            ReaderEntryFade(content: reader)
        }
    }
}

private struct ReaderEntryFade<Content: View>: View {
    let content: Content
    @State private var appeared = false

    var body: some View {
        content
            .opacity(appeared ? 1 : 0)
            .onAppear {
                withAnimation(.easeOut(duration: 0.15)) { appeared = true }
            }
    }
}
