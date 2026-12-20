import CoreText
import SwiftUI
import UIKit
import XCTest
@testable import Hadithly

final class AppTypographyTests: XCTestCase {
    func testBundlesTheSoraFaceAndLicense() {
        XCTAssertNotNil(Bundle.main.url(forResource: "Sora", withExtension: "ttf"))
        XCTAssertNotNil(Bundle.main.url(forResource: "Sora-OFL", withExtension: "txt"))
        XCTAssertEqual(CTFontCopyFamilyName(AppTypography.face(size: 17, weight: .regular)) as String, "Sora")
    }

    func testUsesTheVariableWeightAxisWithoutFallingBackToAnotherFamily() {
        let axis = NSNumber(value: 0x7767_6874)
        for weight: AppTypography.Weight in [.regular, .medium, .semibold, .bold] {
            let font = AppTypography.face(size: 22, weight: weight)
            XCTAssertEqual(CTFontCopyFamilyName(font) as String, "Sora")
            XCTAssertEqual(CTFontGetSize(font), 22, accuracy: 0.001)
            let axes = CTFontCopyVariation(font) as? [NSNumber: NSNumber]
            XCTAssertEqual(axes?[axis]?.intValue ?? 400, weight.rawValue)
        }
    }

    func testTextUsesPlatformFallbackForUnsupportedScripts() throws {
        let font = AppTypography.face(size: 20, weight: .semibold)
        let key = NSAttributedString.Key(kCTFontAttributeName as String)
        for text in ["Hadith", "Hadisler", "Қазақша", "العربية", "اردو", "हिन्दी", "বাংলা"] {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [key: font]))
            let runs = try XCTUnwrap(CTLineGetGlyphRuns(line) as? [CTRun])
            XCTAssertFalse(runs.isEmpty, text)
            var families = Set<String>()
            for run in runs {
                let attributes = CTRunGetAttributes(run) as NSDictionary
                let runFont = try XCTUnwrap(attributes[key.rawValue] as? NSObject)
                XCTAssertEqual(CFGetTypeID(runFont), CTFontGetTypeID())
                families.insert(CTFontCopyFamilyName(unsafeBitCast(runFont, to: CTFont.self)) as String)
                let count = CTRunGetGlyphCount(run)
                var glyphs = Array(repeating: CGGlyph(0), count: count)
                CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
                XCTAssertFalse(glyphs.contains(0), text)
            }
            XCTAssertEqual(families.contains("Sora"), text == "Hadith" || text == "Hadisler", text)
        }
    }

    func testUsesNativeDynamicTypeForBodyAndHeadings() {
        for style: AppTypography.Style in [.body, .headline, .largeTitle, .caption] {
            let normal = AppTypography.pointSize(style, for: .large)
            let largest = AppTypography.pointSize(style, for: .accessibilityExtraExtraExtraLarge)
            XCTAssertGreaterThan(largest, normal)
        }
        XCTAssertEqual(AppTypography.pointSize(.body, for: .large), 17, accuracy: 0.001)
        XCTAssertEqual(AppTypography.pointSize(.largeTitle, for: .large), 34, accuracy: 0.001)
    }

    @MainActor
    func testNativeNavigationTitlesPreserveMaterialAndScaleWithDynamicType() throws {
        let bar = UINavigationBar()
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = .systemTeal
        appearance.titleTextAttributes[.foregroundColor] = UIColor.systemYellow
        bar.standardAppearance = appearance
        bar.scrollEdgeAppearance = nil

        AppBarTypography.apply(category: .large, to: bar)
        let normal = try XCTUnwrap(bar.standardAppearance.titleTextAttributes[.font] as? UIFont)
        let large = try XCTUnwrap(bar.standardAppearance.largeTitleTextAttributes[.font] as? UIFont)
        XCTAssertEqual(normal.familyName, "Sora")
        XCTAssertEqual(large.familyName, "Sora")
        XCTAssertEqual(normal.pointSize, 17, accuracy: 0.001)
        XCTAssertEqual(large.pointSize, 34, accuracy: 0.001)
        XCTAssertEqual(bar.standardAppearance.backgroundColor, .systemTeal)
        XCTAssertEqual(bar.standardAppearance.titleTextAttributes[.foregroundColor] as? UIColor, .systemYellow)
        XCTAssertNil(bar.scrollEdgeAppearance)

        AppBarTypography.apply(category: .accessibilityExtraExtraExtraLarge, to: bar)
        let zoomed = try XCTUnwrap(bar.standardAppearance.titleTextAttributes[.font] as? UIFont)
        XCTAssertGreaterThan(zoomed.pointSize, normal.pointSize)
    }

    @MainActor
    func testNativeTabTitlesKeepExistingAppearanceAndUseSoraForAllStates() throws {
        let bar = UITabBar()
        let appearance = UITabBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.stackedLayoutAppearance.selected.titleTextAttributes[.foregroundColor] = UIColor.systemBlue
        bar.standardAppearance = appearance
        bar.scrollEdgeAppearance = nil

        AppBarTypography.apply(category: .large, to: bar)
        let updated = bar.standardAppearance
        for layout in [
            updated.stackedLayoutAppearance, updated.inlineLayoutAppearance, updated.compactInlineLayoutAppearance,
        ] {
            for state in [layout.normal, layout.selected, layout.focused, layout.disabled] {
                let font = try XCTUnwrap(state.titleTextAttributes[.font] as? UIFont)
                XCTAssertEqual(font.familyName, "Sora")
                XCTAssertEqual(font.pointSize, 10, accuracy: 0.001)
            }
        }
        XCTAssertEqual(updated.backgroundColor, appearance.backgroundColor)
        XCTAssertEqual(
            updated.stackedLayoutAppearance.selected.titleTextAttributes[.foregroundColor] as? UIColor, .systemBlue)
        XCTAssertNil(bar.scrollEdgeAppearance)
    }

    @MainActor
    func testSwiftUIPlatformTabAndNavigationLabelsRenderInSora() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousKey = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: AppTypographyRenderedChromeFixture())
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            previousKey?.makeKeyAndVisible()
        }

        func labels(in view: UIView) -> [UILabel] {
            if let label = view as? UILabel, !label.isHidden, label.alpha > 0.1 { return [label] }
            return view.subviews.flatMap(labels)
        }
        var found: [UILabel] = []
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(100))
            found = labels(in: window)
            if ["Home", "Library", "Saved", "Settings"].allSatisfy({ title in
                found.contains(where: { $0.text == title && $0.font.familyName == "Sora" })
            }) {
                break
            }
        }
        let visibleLabels = found.map { "\($0.text ?? "<empty>"): \($0.font.familyName)" }.joined(separator: ", ")
        for title in ["Home", "Library", "Saved", "Settings"] {
            XCTAssertTrue(found.contains(where: { $0.text == title && $0.font.familyName == "Sora" }), visibleLabels)
        }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let proof = XCTAttachment(image: image)
        proof.name = "Sora-native-platform-labels"
        proof.lifetime = .keepAlways
        add(proof)
    }
}

private struct AppTypographyRenderedChromeFixture: View {
    private var tabs: some View {
        TabView {
            NavigationStack {
                Text("Reading tools")
                    .navigationTitle("Settings")
                    .navigationBarTitleDisplayMode(.inline)
                    .appBarTypography(tabs: true)
            }
            .tabItem { Label("Home", systemImage: "sun.max") }
            Text("Library content").tabItem { Label("Library", systemImage: "books.vertical") }
            Text("Saved content").tabItem { Label("Saved", systemImage: "bookmark") }
        }
    }

    @available(iOS 18.0, *)
    private var adaptableTabs: some View {
        TabView {
            Tab("Home", systemImage: "sun.max") {
                NavigationStack {
                    Text("Reading tools")
                        .navigationTitle("Settings")
                        .navigationBarTitleDisplayMode(.inline)
                        .appBarTypography(tabs: true)
                }
            }
            Tab("Library", systemImage: "books.vertical") { Text("Library content") }
            Tab("Saved", systemImage: "bookmark") { Text("Saved content") }
        }
        .tabViewStyle(.sidebarAdaptable)
    }

    @ViewBuilder
    private var nativeTabs: some View {
        if #available(iOS 27.0, *) {
            adaptableTabs.defaultTabBarPlacement(.sidebar)
        } else if #available(iOS 18.0, *) {
            adaptableTabs
        } else {
            tabs
        }
    }

    var body: some View {
        nativeTabs
            .environment(\.locale, Locale(identifier: "en"))
            .environment(\.dynamicTypeSize, .large)
            .preferredColorScheme(.dark)
    }
}
