import ImageIO
import SwiftUI
import UIKit

/// Artwork identity follows the explicitly authored work aliases, never catalog row order.
enum CatalogBookArtwork {
    struct Entry: Decodable, Sendable {
        let key: String
        let aliases: [String]
        let coverResource: String?
        let modelResource: String?
        let clothHex: String?
        var isGenerated: Bool { coverResource == nil }
    }
    private struct Manifest: Decodable, Sendable {
        let schemaVersion: Int
        let existing: [Entry]
        let generated: [Entry]
    }

    private static let manifest: [String: Entry] = {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json", subdirectory: "book-jackets"),
            let bytes = try? Data(contentsOf: url),
            let parsed = try? JSONDecoder().decode(Manifest.self, from: bytes), parsed.schemaVersion == 1
        else { return [:] }
        var result: [String: Entry] = [:]
        for entry in parsed.existing + parsed.generated {
            guard entry.key.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil else { continue }
            for alias in [entry.key] + entry.aliases where result[alias] == nil { result[alias] = entry }
        }
        return result
    }()

    static func entry(for slug: String) -> Entry? {
        manifest[slug] ?? manifest[LibraryEditionGroup.workID(for: slug)]
    }

    static func legacyPosition(for slug: String) -> Int? {
        let aliases = [
            "fawaz-bukhari": "bukhari", "fawaz-muslim": "muslim", "fawaz-nasai": "sunan-nasai",
            "fawaz-abudawud": "abu-dawood", "fawaz-tirmidhi": "tirmidhi", "fawaz-ibnmajah": "ibn-majah",
        ]
        let work = entry(for: slug)?.key ?? aliases[slug] ?? LibraryEditionGroup.workID(for: slug)
        return ReaderModels.collections.firstIndex { $0.slug == work }.map { $0 + 1 }
    }

    static func assetURL(for entry: Entry, texture: Bool = false) -> URL? {
        guard entry.isGenerated else { return nil }
        return Bundle.main.url(
            forResource: entry.key, withExtension: texture ? "jpg" : "png",
            subdirectory: texture ? "book-jackets/textures" : "book-jackets/covers")
    }

    static func hasCover(for slug: String) -> Bool {
        legacyPosition(for: slug) != nil || entry(for: slug).flatMap { assetURL(for: $0) } != nil
    }
}

struct CollectionCover: View {
    let position: Int
    var aspectRatio: CGFloat = 0.66
    var showsArtwork = true
    var catalogSlug: String?
    var boardOnly = false
    var thumbnail = false

    static func catalog(slug: String, position: Int = 0, boardOnly: Bool = false, thumbnail: Bool = false)
        -> CollectionCover
    {
        CollectionCover(
            position: CatalogBookArtwork.legacyPosition(for: slug) ?? 0,
            aspectRatio: boardOnly ? 720.0 / 1024.0 : 0.66,
            catalogSlug: slug, boardOnly: boardOnly, thumbnail: thumbnail)
    }

    private static let generatedCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 20 * 1024 * 1024
        return cache
    }()

    private static let thumbnailCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    private var thumbnailImage: UIImage? {
        if let catalogSlug, let entry = CatalogBookArtwork.entry(for: catalogSlug),
            let url = CatalogBookArtwork.assetURL(for: entry)
        {
            let key = url.path as NSString
            if let cached = Self.thumbnailCache.object(forKey: key) { return cached }
            let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
            let thumbnailOptions =
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 180,
                    kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary
            if let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions),
                let result = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions)
            {
                let image = UIImage(cgImage: result)
                Self.thumbnailCache.setObject(image, forKey: key, cost: result.bytesPerRow * result.height)
                return image
            }
        }
        guard let resource = CollectionCoverPalette.resource(for: position) else { return nil }
        let key = resource as NSString
        if let cached = Self.thumbnailCache.object(forKey: key) { return cached }
        guard let original = UIImage(named: resource),
            let image = original.preparingThumbnail(of: CGSize(width: 120, height: 180))
        else { return nil }
        Self.thumbnailCache.setObject(
            image, forKey: key,
            cost: (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0))
        return image
    }

    private var image: UIImage? {
        guard showsArtwork else { return nil }
        if thumbnail, !boardOnly, let image = thumbnailImage { return image }
        if let catalogSlug, let entry = CatalogBookArtwork.entry(for: catalogSlug),
            let url = CatalogBookArtwork.assetURL(for: entry)
        {
            let cacheKey = "\(url.path)|\(boardOnly)" as NSString
            if let image = Self.generatedCache.object(forKey: cacheKey) { return image }
            if let original = UIImage(contentsOfFile: url.path) {
                let image = boardImage(original)
                let cost = (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0)
                Self.generatedCache.setObject(image, forKey: cacheKey, cost: cost)
                return image
            }
        }
        guard let resource = CollectionCoverPalette.resource(for: position) else { return nil }
        let cacheKey = "\(resource)|\(boardOnly)" as NSString
        if let cached = Self.generatedCache.object(forKey: cacheKey) { return cached }
        guard let original = UIImage(named: resource) else { return nil }
        let image = boardImage(original)
        if boardOnly {
            Self.generatedCache.setObject(
                image, forKey: cacheKey, cost: (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0))
        }
        return image
    }

    /// All jackets use a 720×1080 canvas; the board ends by row 1023.
    /// The extra rows contain only ribbon/transparent padding, not the cover.
    private func boardImage(_ image: UIImage) -> UIImage {
        guard boardOnly, let cg = image.cgImage,
            let cropped = cg.cropping(
                to: CGRect(
                    x: 0, y: 0, width: CGFloat(cg.width),
                    height: CGFloat((Double(cg.height) * 1024 / 1080).rounded(.up))))
        else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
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
                    .fill(catalogSlug == nil ? CollectionCoverPalette.paper(for: position) : Theme.surfaceElevated)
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
