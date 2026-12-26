import AppKit
import SwiftUI

let args = CommandLine.arguments
let assets = URL(fileURLWithPath: args[1], isDirectory: true)
let output = URL(fileURLWithPath: args[2])
let progress = Double(args[3]) ?? 0.82
let width = Double(args[4]) ?? 198
let height = Double(args[5]) ?? 430

struct Catalog: Decodable {
    struct Entry: Decodable {
        let filename: String?
    }
    let images: [Entry]
}

@MainActor
func assetImage(_ name: String) -> Image {
    let folder = assets.appending(path: name + ".imageset")
    do {
        let catalog = try JSONDecoder().decode(
            Catalog.self, from: Data(contentsOf: folder.appending(path: "Contents.json")))
        guard let nameOnDisk = catalog.images.compactMap(\.filename).first,
            let image = NSImage(contentsOf: folder.appending(path: nameOnDisk))
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return Image(nsImage: image)
            .renderingMode(.template)
    } catch {
        fatalError("Cannot load \(name): \(error)")
    }
}

@MainActor
func artwork() -> some View {
    WebsiteWordmarkPreloader(
        progress: progress, reduceMotion: false,
        size: CGSize(width: width, height: height)
    )
    .environment(\.layoutDirection, .leftToRight)
    .frame(width: width, height: height)
    .clipped()
}

@MainActor
func save<V: View>(_ view: V) throws {
    guard let image = ImageRenderer(content: view).cgImage,
        let bytes = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else {
        throw CocoaError(.fileWriteUnknown)
    }
    try bytes.write(to: output, options: .atomic)
}

try MainActor.assumeIsolated {
    try save(artwork())
}
