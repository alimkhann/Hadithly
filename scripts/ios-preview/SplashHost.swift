import AppKit
import SwiftUI

let args = CommandLine.arguments
let assets = URL(fileURLWithPath: args[1], isDirectory: true)
let output = URL(fileURLWithPath: args[2])
let selected = ReaderPreset(rawValue: args[3])
let progress = Double(args[4]) ?? 0.82
let width = Double(args[5]) ?? 198
let height = Double(args[6]) ?? 430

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
            .renderingMode(name == "ScenicDrift" || name == "HadithlyWordmark" ? .template : .original)
    } catch {
        fatalError("Cannot load \(name): \(error)")
    }
}

extension Color {
    init(hex: String) {
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(
            .sRGB, red: Double((value >> 16) & 255) / 255,
            green: Double((value >> 8) & 255) / 255,
            blue: Double(value & 255) / 255, opacity: 1)
    }
}

@MainActor
func artwork(_ scene: ReaderPreset) -> some View {
    LaunchArtwork(scene: scene, progress: progress)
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
    if let selected {
        try save(artwork(selected))
    } else {
        let scenes = ReaderPreset.allCases
        try save(
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                ForEach(0..<2) { row in
                    GridRow {
                        ForEach(0..<3) { column in
                            let scene = scenes[row * 3 + column]
                            VStack(alignment: .leading, spacing: 7) {
                                Text(scene.sceneName).font(.system(size: 13, weight: .semibold))
                                artwork(scene)
                            }
                        }
                    }
                }
            }.padding(12).background(Color.white).environment(\.colorScheme, .light))
    }
}
