import CoreText
import SwiftUI
import UIKit

enum AppTypography {
    enum Style: Equatable {
        case largeTitle, title, title2, title3, headline, subheadline
        case body, callout, footnote, caption, caption2

        var platform: UIFont.TextStyle {
            switch self {
            case .largeTitle: .largeTitle
            case .title: .title1
            case .title2: .title2
            case .title3: .title3
            case .headline: .headline
            case .subheadline: .subheadline
            case .body: .body
            case .callout: .callout
            case .footnote: .footnote
            case .caption: .caption1
            case .caption2: .caption2
            }
        }
    }

    enum Weight: Int {
        case regular = 400
        case medium = 500
        case semibold = 600
        case bold = 700

        var platform: UIFont.Weight {
            switch self {
            case .regular: .regular
            case .medium: .medium
            case .semibold: .semibold
            case .bold: .bold
            }
        }
    }

    static let postScriptName = "Sora-Regular"
    private static let weightAxis = NSNumber(value: 0x7767_6874)
    private static let baseFont = CTFontCreateWithName(postScriptName as CFString, 17, nil)
    private static let registeredFace = CTFontCopyPostScriptName(baseFont) as String == postScriptName

    static func pointSize(_ style: Style, for category: UIContentSizeCategory) -> CGFloat {
        UIFont.preferredFont(
            forTextStyle: style.platform, compatibleWith: UITraitCollection(preferredContentSizeCategory: category)
        ).pointSize
    }

    static func face(size: CGFloat, weight: Weight) -> CTFont {
        guard registeredFace else {
            return CTFontCreateWithName(
                UIFont.systemFont(ofSize: size, weight: weight.platform).fontName as CFString, size, nil)
        }
        let descriptor = CTFontDescriptorCreateCopyWithVariation(
            CTFontCopyFontDescriptor(baseFont), weightAxis, CGFloat(weight.rawValue)
        )
        return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }
}

private struct AppFontModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let style: AppTypography.Style
    let size: CGFloat?
    let weight: AppTypography.Weight?
    let monospacedDigits: Bool

    func body(content: Content) -> some View {
        let pointSize = size ?? AppTypography.pointSize(style, for: UIContentSizeCategory(dynamicTypeSize))
        let font = Font(
            AppTypography.face(size: pointSize, weight: weight ?? (style == .headline ? .semibold : .regular)))
        content.font(monospacedDigits ? font.monospacedDigit() : font)
    }
}

extension View {
    func appFont(
        _ style: AppTypography.Style,
        scaledSize: CGFloat? = nil,
        weight: AppTypography.Weight? = nil,
        monospacedDigits: Bool = false
    ) -> some View {
        modifier(AppFontModifier(style: style, size: scaledSize, weight: weight, monospacedDigits: monospacedDigits))
    }

    func appFont(scaledSize: CGFloat, weight: AppTypography.Weight = .regular) -> some View {
        modifier(AppFontModifier(style: .body, size: scaledSize, weight: weight, monospacedDigits: false))
    }
}

@MainActor
enum AppBarTypography {
    private struct Fonts {
        let inline: UIFont
        let large: UIFont
        let tab: UIFont
        let selectedTab: UIFont

        init(category: UIContentSizeCategory) {
            inline =
                AppTypography.face(size: AppTypography.pointSize(.body, for: category), weight: .semibold) as UIFont
            large =
                AppTypography.face(size: AppTypography.pointSize(.largeTitle, for: category), weight: .bold) as UIFont
            let traits = UITraitCollection(preferredContentSizeCategory: category)
            let size = min(13, UIFontMetrics(forTextStyle: .caption2).scaledValue(for: 10, compatibleWith: traits))
            tab = AppTypography.face(size: size, weight: .medium) as UIFont
            selectedTab = AppTypography.face(size: size, weight: .semibold) as UIFont
        }
    }

    private static var cache: [UIContentSizeCategory: Fonts] = [:]

    private static func fonts(for category: UIContentSizeCategory) -> Fonts {
        if let font = cache[category] { return font }
        let font = Fonts(category: category)
        cache[category] = font
        return font
    }

    static func installInitialFonts(category: UIContentSizeCategory) {
        let font = fonts(for: category)
        let navigation = UINavigationBar.appearance()
        navigation.titleTextAttributes = [.font: font.inline]
        navigation.largeTitleTextAttributes = [.font: font.large]
        let tab = UITabBarItem.appearance()
        tab.setTitleTextAttributes([.font: font.tab], for: .normal)
        tab.setTitleTextAttributes([.font: font.selectedTab], for: .selected)
        tab.setTitleTextAttributes([.font: font.tab], for: .disabled)
        tab.setTitleTextAttributes([.font: font.selectedTab], for: .focused)
    }

    static func apply(category: UIContentSizeCategory, to bar: UINavigationBar) {
        let font = fonts(for: category)
        func styled(_ original: UINavigationBarAppearance) -> UINavigationBarAppearance? {
            guard
                original.titleTextAttributes[.font] as? UIFont != font.inline
                    || original.largeTitleTextAttributes[.font] as? UIFont != font.large
            else { return nil }
            let updated = original.copy()
            updated.titleTextAttributes[.font] = font.inline
            updated.largeTitleTextAttributes[.font] = font.large
            return updated
        }

        if let updated = styled(bar.standardAppearance) { bar.standardAppearance = updated }
        if let updated = bar.compactAppearance.flatMap(styled) { bar.compactAppearance = updated }
        if let updated = bar.scrollEdgeAppearance.flatMap(styled) { bar.scrollEdgeAppearance = updated }
        if let updated = bar.compactScrollEdgeAppearance.flatMap(styled) { bar.compactScrollEdgeAppearance = updated }
        if let item = bar.topItem {
            if let updated = item.standardAppearance.flatMap(styled) { item.standardAppearance = updated }
            if let updated = item.compactAppearance.flatMap(styled) { item.compactAppearance = updated }
            if let updated = item.scrollEdgeAppearance.flatMap(styled) { item.scrollEdgeAppearance = updated }
            if let updated = item.compactScrollEdgeAppearance.flatMap(styled) {
                item.compactScrollEdgeAppearance = updated
            }
        }
    }

    static func apply(category: UIContentSizeCategory, to bar: UITabBar) {
        let font = fonts(for: category)

        func layouts(_ appearance: UITabBarAppearance) -> [UITabBarItemAppearance] {
            [
                appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance,
                appearance.compactInlineLayoutAppearance,
            ]
        }
        func states(_ layout: UITabBarItemAppearance) -> [(UITabBarItemStateAppearance, UIFont)] {
            [
                (layout.normal, font.tab), (layout.selected, font.selectedTab), (layout.disabled, font.tab),
                (layout.focused, font.selectedTab),
            ]
        }
        func styled(_ original: UITabBarAppearance) -> UITabBarAppearance? {
            guard
                layouts(original).flatMap(states).contains(where: { $0.0.titleTextAttributes[.font] as? UIFont != $0.1 }
                )
            else { return nil }
            let updated = original.copy()
            for (state, font) in layouts(updated).flatMap(states) { state.titleTextAttributes[.font] = font }
            return updated
        }

        if let updated = styled(bar.standardAppearance) { bar.standardAppearance = updated }
        if let updated = bar.scrollEdgeAppearance.flatMap(styled) { bar.scrollEdgeAppearance = updated }
        for item in bar.items ?? [] {
            if let updated = item.standardAppearance.flatMap(styled) { item.standardAppearance = updated }
            if let updated = item.scrollEdgeAppearance.flatMap(styled) { item.scrollEdgeAppearance = updated }
        }
    }
}

enum AppInterfacePreferences {
    static let showTabLabelsKey = "ui.showTabLabels.v1"
    static let hapticsKey = "ui.hapticsEnabled.v1"
}

private struct CompactMainTabBarKey: EnvironmentKey {
    static let defaultValue = false
}

private struct MainTabLabelsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var compactMainTabBar: Bool {
        get { self[CompactMainTabBarKey.self] }
        set { self[CompactMainTabBarKey.self] = newValue }
    }

    var showMainTabLabels: Bool {
        get { self[MainTabLabelsKey.self] }
        set { self[MainTabLabelsKey.self] = newValue }
    }
}

@MainActor
enum CompactMainTabBar {
    private static let names = ["Home", "Library", "Saved"]
    static let itemWidth: CGFloat = 56
    static let itemSpacing: CGFloat = 6

    static func shouldUseCompact(isPhone: Bool, isCompactWidth: Bool, showLabels: Bool) -> Bool {
        isPhone && isCompactWidth && !showLabels
    }

    static func apply(to bar: UITabBar, compact: Bool, locale: Locale) {
        guard let items = bar.items, items.count == names.count else { return }
        if compact {
            if bar.itemPositioning != .centered { bar.itemPositioning = .centered }
            if bar.itemWidth != itemWidth { bar.itemWidth = itemWidth }
            if bar.itemSpacing != itemSpacing { bar.itemSpacing = itemSpacing }
        } else if bar.itemPositioning == .centered, bar.itemWidth == itemWidth, bar.itemSpacing == itemSpacing {
            bar.itemPositioning = .automatic
            bar.itemWidth = 0
            bar.itemSpacing = 0
        }
        for (item, name) in zip(items, names) {
            let title = AppLocalization.string(name, locale: locale)
            if item.accessibilityLabel != title { item.accessibilityLabel = title }
            if compact {
                if item.title != nil { item.title = nil }
            } else if item.title != title {
                item.title = title
            }
        }
    }
}

private struct AppBarTypographyBridge: UIViewControllerRepresentable {
    let category: UIContentSizeCategory
    let tabs: Bool
    let compactMainTabBar: Bool
    let showMainTabLabels: Bool
    let locale: Locale

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.category = category
        controller.tabs = tabs
        controller.compactMainTabBar = compactMainTabBar
        controller.showMainTabLabels = showMainTabLabels
        controller.locale = locale
        controller.apply()
    }

    final class Controller: UIViewController {
        var category: UIContentSizeCategory = .large
        var tabs = false
        var compactMainTabBar = false
        var showMainTabLabels = false
        var locale = Locale.current

        override func loadView() {
            view = UIView(frame: .zero)
            view.isUserInteractionEnabled = false
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            apply()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        override func viewWillLayoutSubviews() {
            super.viewWillLayoutSubviews()
            apply()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            apply()
        }

        func apply() {
            guard parent != nil else { return }
            if let bar = navigationController?.navigationBar {
                AppBarTypography.apply(category: category, to: bar)
            }
            if tabs, let bar = tabBarController?.tabBar {
                AppBarTypography.apply(category: category, to: bar)
                if compactMainTabBar {
                    let compact = CompactMainTabBar.shouldUseCompact(
                        isPhone: bar.traitCollection.userInterfaceIdiom == .phone,
                        isCompactWidth: bar.traitCollection.horizontalSizeClass == .compact,
                        showLabels: showMainTabLabels)
                    CompactMainTabBar.apply(to: bar, compact: compact, locale: locale)
                }
            }
        }
    }
}

private struct AppBarTypographyModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.compactMainTabBar) private var compactMainTabBar
    @Environment(\.showMainTabLabels) private var showMainTabLabels
    @Environment(\.locale) private var locale
    let tabs: Bool

    func body(content: Content) -> some View {
        content.background {
            AppBarTypographyBridge(category: UIContentSizeCategory(dynamicType), tabs: tabs,
                                   compactMainTabBar: compactMainTabBar, showMainTabLabels: showMainTabLabels, locale: locale)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    func appBarTypography(tabs: Bool = false) -> some View {
        modifier(AppBarTypographyModifier(tabs: tabs))
    }
}
