import SwiftUI
import UIKit

struct CollectionCover: View {
    let position: Int
    var aspectRatio: CGFloat = 0.66
    var showsArtwork = true

    static func catalog(slug: String, position: Int) -> CollectionCover {
        #if FAWAZ_PREVIEW
        let existingArtwork = [
            "fawaz-bukhari": 1, "fawaz-muslim": 2, "fawaz-nasai": 3,
            "fawaz-abudawud": 4, "fawaz-tirmidhi": 5, "fawaz-ibnmajah": 6,
        ]
        if let cover = existingArtwork[slug] { return CollectionCover(position: cover) }
        return CollectionCover(position: position, showsArtwork: false)
        #else
        return CollectionCover(position: position)
        #endif
    }

    static func bindingColor(for position: Int) -> Color {
        CollectionCoverPalette.paper(for: position)
    }

    private var image: UIImage? {
        guard showsArtwork, let resource = CollectionCoverPalette.resource(for: position) else { return nil }
        return UIImage(named: resource)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(CollectionCoverPalette.paper(for: position))
            }
        }
        .shadow(color: Color.black.opacity(0.18), radius: 6, x: 1, y: 4)
        .aspectRatio(aspectRatio, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

private enum CollectionCoverPalette {
    static func resource(for position: Int) -> String? {
        [
            "cover_bukhari", "cover_muslim", "cover_sunan_nasai", "cover_abu_dawood", "cover_tirmidhi",
            "cover_ibn_majah", "cover_mishkat",
        ][safe: position - 1]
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
