import ClerkKit
import SwiftUI
import UIKit
import WidgetKit

/// App-owned floating panel. System pickers and platform permission sheets
/// still use their native presentations; this host is only for Hadithly content.
struct FloatingSheetClose {
    let action: () -> Void
    let finish: (@escaping () -> Void) -> Void
    func callAsFunction() { action() }
}

private struct FloatingSheetFlag: Identifiable {
    let id = "floating"
}

extension View {
    func floatingSheet<Content: View>(
        isPresented: Binding<Bool>, fraction: CGFloat, fitContent: Bool = false, onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (FloatingSheetClose) -> Content
    ) -> some View {
        let request = Binding<FloatingSheetFlag?>(
            get: { isPresented.wrappedValue ? FloatingSheetFlag() : nil },
            set: { if $0 == nil { isPresented.wrappedValue = false } })
        return modifier(
            FloatingSheetPresentation(
                request: request, fraction: fraction, fitContent: fitContent,
                onDismiss: onDismiss, dismissLocked: nil, animateContentHeight: false,
                panel: { _, close in content(close) }))
    }

    func floatingSheet<Item: Identifiable, Content: View>(
        item: Binding<Item?>, fraction: CGFloat, fitContent: Bool = false, onDismiss: (() -> Void)? = nil,
        dismissLocked: Binding<Bool>? = nil, animateContentHeight: Bool = false,
        @ViewBuilder content: @escaping (Item, FloatingSheetClose) -> Content
    ) -> some View {
        modifier(
            FloatingSheetPresentation(
                request: item, fraction: fraction, fitContent: fitContent,
                onDismiss: onDismiss, dismissLocked: dismissLocked, animateContentHeight: animateContentHeight,
                panel: content))
    }
}

/// Keep the real modal host for focus, keyboard and accessibility, but let
/// only FloatingSheetHost animate. A system full-screen slide would bring
/// the transparent dimmer in as a moving curtain above the panel.
private struct FloatingSheetPresentation<Item: Identifiable, Panel: View>: ViewModifier {
    @Binding var request: Item?
    let fraction: CGFloat
    let fitContent: Bool
    let onDismiss: (() -> Void)?
    let dismissLocked: Binding<Bool>?
    let animateContentHeight: Bool
    let panel: (Item, FloatingSheetClose) -> Panel
    @State private var presented: Item? = nil

    func body(content: Content) -> some View {
        content
            .onChange(of: request?.id, initial: true) { _, _ in
                guard presented?.id != request?.id else { return }
                withoutSystemTransition { presented = request }
            }
            .fullScreenCover(item: $presented, onDismiss: onDismiss) { ticket in
                FloatingSheetHost(
                    fraction: fraction, fitContent: fitContent,
                    onClose: {
                        withoutSystemTransition {
                            // A stale outgoing panel cannot dismiss a newer request.
                            if request?.id == ticket.id { request = nil }
                            if presented?.id == ticket.id { presented = nil }
                        }
                    }, dismissLocked: dismissLocked, animateContentHeight: animateContentHeight,
                    content: { close in panel(ticket, close) }
                )
                .presentationBackground(.clear)
                .interactiveDismissDisabled(true)
            }
    }

    private func withoutSystemTransition(_ update: () -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction, update)
    }
}

// Only sheets which report their actual chrome and scrolling body opt into fitting.
enum FloatingSheetHeight {
    static let resizeAnimation = Animation.smooth(duration: 0.30)

    static func resolve(fullHeight: CGFloat, available: CGFloat, fraction: CGFloat, measuredContent: CGFloat) -> CGFloat
    {
        let maximum = max(1, min(fullHeight * 0.94, available - 16))
        let preferred =
            measuredContent.isFinite && measuredContent > 0
            ? max(144, ceil(measuredContent)) : fullHeight * fraction
        return max(1, min(preferred, maximum))
    }
}

private struct FloatingSheetContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value += nextValue()
    }
}

extension View {
    // Apply to each non-overlapping header, footer, or ScrollView *content*,
    // not the scrolling viewport, so long localized content remains scrollable.
    func floatingSheetHeightContribution() -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: FloatingSheetContentHeightKey.self, value: proxy.size.height)
            }
        }
    }
}

// Form/List size is owned by the platform rather than by a stack we can
// measure directly. Use its scroll geometry when available.
private struct FloatingSheetFormHeight: ViewModifier {
    @State private var height: CGFloat = 0

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    let total = geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom
                    return max(0, ceil(total))
                } action: { _, value in
                    height = value
                }
                .preference(key: FloatingSheetContentHeightKey.self, value: height)
        } else {
            content
        }
    }
}

extension View {
    func floatingSheetFormHeightContribution() -> some View {
        modifier(FloatingSheetFormHeight())
    }
}

enum FloatingSheetDragPolicy {
    static func canBegin(velocity: CGPoint, scrollOffset: CGFloat?) -> Bool {
        velocity.y > 0 && velocity.y > abs(velocity.x) * 1.2 && (scrollOffset.map { $0 <= 2 } ?? true)
    }

    static func shouldDismiss(offset: CGFloat, velocity: CGFloat, height: CGFloat) -> Bool {
        let threshold = min(96, max(50, height * 0.15))
        if velocity < -200 { return false }
        return offset >= threshold || (offset >= 12 && velocity >= 550 && offset + velocity * 0.12 >= threshold)
    }
}

private struct FloatingSheetPan: UIViewRepresentable {
    let enabled: Bool
    let onDrag: (CGFloat) -> Void
    let onRelease: (CGFloat, CGFloat) -> Void
    let onCancel: () -> Void

    final class Marker: UIView {
        var windowChanged: ((UIWindow?) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            windowChanged?(window)
        }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: FloatingSheetPan
        weak var marker: Marker?
        weak var scroll: UIScrollView?
        private weak var pan: UIPanGestureRecognizer?

        init(_ parent: FloatingSheetPan) { self.parent = parent }

        func install(on window: UIWindow?) {
            if pan?.view === window { return }
            uninstall()
            guard let window else { return }
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            recognizer.delegate = self
            recognizer.maximumNumberOfTouches = 1
            recognizer.cancelsTouchesInView = true
            recognizer.isEnabled = parent.enabled
            window.addGestureRecognizer(recognizer)
            pan = recognizer
        }
        func update(_ next: FloatingSheetPan) {
            parent = next
            if pan?.isEnabled != next.enabled { pan?.isEnabled = next.enabled }
        }
        func uninstall() {
            if let pan { pan.view?.removeGestureRecognizer(pan) }
            pan = nil
            scroll = nil
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            scroll = nil
            guard parent.enabled, let marker, let window = marker.window,
                marker.bounds.contains(touch.location(in: marker))
            else { return false }
            guard let touched = touch.view ?? window.hitTest(touch.location(in: window), with: nil) else {
                return false
            }
            guard var host = window.rootViewController else { return false }
            while let presented = host.presentedViewController, !presented.isBeingDismissed { host = presented }
            guard marker.isDescendant(of: host.view),
                touched.isDescendant(of: host.view) || touched === host.view
            else { return false }
            var hit: UIView? = touched
            while let view = hit, view !== window {
                if view is UIPickerView || view is UITextView || view is UITextField || view is UISlider
                    || view is UISwitch || view is UIStepper || view is UISegmentedControl
                {
                    return false
                }
                if scroll == nil, let candidate = view as? UIScrollView, candidate.isScrollEnabled {
                    scroll = candidate
                }
                hit = view.superview
            }
            return true
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.enabled, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let offset = scroll.map { $0.contentOffset.y + $0.adjustedContentInset.top }
            return FloatingSheetDragPolicy.canBegin(velocity: pan.velocity(in: pan.view), scrollOffset: offset)
        }
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            parent.enabled && otherGestureRecognizer === scroll?.panGestureRecognizer
        }

        @objc private func handle(_ recognizer: UIPanGestureRecognizer) {
            let offset = max(0, recognizer.translation(in: recognizer.view).y)
            switch recognizer.state {
            case .began, .changed:
                if parent.enabled { parent.onDrag(offset) }
            case .ended:
                if parent.enabled {
                    parent.onRelease(offset, recognizer.velocity(in: recognizer.view).y)
                } else {
                    parent.onCancel()
                }
                scroll = nil
            case .cancelled, .failed:
                parent.onCancel()
                scroll = nil
            default: break
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.isUserInteractionEnabled = false
        marker.backgroundColor = .clear
        context.coordinator.marker = marker
        marker.windowChanged = { [weak coordinator = context.coordinator] in coordinator?.install(on: $0) }
        return marker
    }
    func updateUIView(_ view: Marker, context: Context) {
        context.coordinator.update(self)
        context.coordinator.install(on: view.window)
    }
    static func dismantleUIView(_ view: Marker, coordinator: Coordinator) {
        view.windowChanged = nil
        coordinator.uninstall()
    }
}

private struct FloatingSheetHost<Content: View>: View {
    let fraction: CGFloat
    let fitContent: Bool
    let onClose: () -> Void
    var dismissLocked: Binding<Bool>? = nil
    var animateContentHeight = false
    @ViewBuilder let content: (FloatingSheetClose) -> Content
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var visible = false
    @State private var closing = false
    @State private var fullHeight: CGFloat = 0
    @State private var dragOffset: CGFloat = 0
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let height = FloatingSheetHeight.resolve(
                fullHeight: max(fullHeight, geometry.size.height),
                available: geometry.size.height, fraction: typeSize.isAccessibilitySize ? 0.94 : fraction,
                measuredContent: fitContent ? contentHeight : 0)
            let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
            let canDrag = visible && !closing && !reduceMotion && dismissLocked?.wrappedValue != true
            ZStack(alignment: .bottom) {
                Group {
                    if reduceTransparency || contrast == .increased {
                        palette.background.opacity(0.94)
                    } else {
                        // A single stationary, translucent backdrop fades as a whole.
                        // There is no moving cut-out, gap or second frost boundary.
                        Rectangle().fill(.ultraThinMaterial).opacity(0.42)
                    }
                }
                .opacity(visible ? 1 - min(1, dragOffset / max(1, height)) : 0)
                .contentShape(Rectangle())
                .onTapGesture { if dismissLocked?.wrappedValue != true { close() } }
                .ignoresSafeArea(.container)
                content(FloatingSheetClose(action: close, finish: { callback in close(after: callback) }))
                    .frame(maxWidth: 560)
                    .frame(height: height)
                    .clipShape(shape)
                    .interactiveSheetGlass(in: shape)
                    .contentShape(shape)
                    .background {
                        FloatingSheetPan(
                            enabled: canDrag, onDrag: { track(min($0, height + 20)) },
                            onRelease: { offset, velocity in
                                guard canDrag else {
                                    cancelDrag()
                                    return
                                }
                                track(min(offset, height + 20))
                                if FloatingSheetDragPolicy.shouldDismiss(
                                    offset: offset, velocity: velocity, height: height)
                                {
                                    close()
                                } else {
                                    cancelDrag()
                                }
                            }, onCancel: cancelDrag)
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                    .offset(y: visible || reduceMotion ? dragOffset : height + 20)
                    .opacity(reduceMotion && !visible ? 0 : 1)
                    .allowsHitTesting(visible && !closing)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape) { if dismissLocked?.wrappedValue != true { close() } }
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                fullHeight = max(fullHeight, $0)
            }
            .onPreferenceChange(FloatingSheetContentHeightKey.self) { value in
                guard fitContent else { return }
                guard animateContentHeight else {
                    contentHeight = value
                    return
                }
                guard value.isFinite, value > 0, contentHeight != value else { return }
                if visible && !closing && !reduceMotion && dragOffset == 0 && contentHeight > 0 {
                    withAnimation(FloatingSheetHeight.resizeAnimation) { contentHeight = value }
                } else {
                    contentHeight = value
                }
            }
            .onChange(of: dismissLocked?.wrappedValue) { _, locked in
                if locked == true && !closing { cancelDrag() }
            }
        }
        .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
        .task {
            await Task.yield()
            guard !Task.isCancelled, !visible, !closing else { return }
            AppHaptics.impact(.soft)
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .timingCurve(0.20, 0.75, 0.20, 1, duration: 0.32)) {
                visible = true
            }
        }
    }

    private func track(_ offset: CGFloat) {
        guard visible, !closing, dismissLocked?.wrappedValue != true, !reduceMotion else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { dragOffset = max(0, offset) }
    }

    private func cancelDrag() {
        guard !closing, dragOffset != 0 else { return }
        withAnimation(reduceMotion ? nil : .interactiveSpring(response: 0.26, dampingFraction: 0.88)) { dragOffset = 0 }
    }

    private func close() { close(after: {}) }
    private func close(after: @escaping () -> Void) {
        guard !closing else { return }
        closing = true
        if visible { AppHaptics.impact(.soft) }
        withAnimation(
            reduceMotion ? .easeOut(duration: 0.12) : .timingCurve(0.25, 0.65, 0.50, 1, duration: 0.23),
            completionCriteria: .logicallyComplete
        ) {
            visible = false
        } completion: {
            onClose()
            after()
        }
    }
}

struct FloatingSheetHeader: View {
    let title: Text
    let close: FloatingSheetClose
    var closeID: String? = nil
    var onClose: (() -> Void)? = nil
    var closeEnabled = true
    @Environment(\.readerPalette) private var palette
    var body: some View {
        HStack {
            title.appFont(.title2, weight: .bold).accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                if let onClose { onClose() } else { close() }
            } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .readerControlSurface(in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!closeEnabled)
            .accessibilityLabel(Text("Close"))
            .accessibilityIdentifier(closeID ?? "floatingSheet.close")
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .contentShape(Rectangle())
        .fixedSize(horizontal: false, vertical: true)
        .floatingSheetHeightContribution()
    }
}

struct WidgetGallerySelection: Equatable {
    var lockScreen = false
    var page = 0

    mutating func setLockScreen(_ next: Bool) {
        guard next != lockScreen else { return }
        page = 0
        lockScreen = next
    }

    static func showsUpgrade(_ kind: HadithlyWidgetKind, entitled: Bool) -> Bool {
        kind != .daily && !entitled
    }
}

/// Gallery-only example from the already materialized public Daily widget
/// payload. It never represents a reading position or enters WidgetKit storage.
enum WidgetGalleryResumeExample {
    static func snapshot(
        daily: WidgetDailySnapshot?, resume: WidgetContinueSnapshot?,
        projection: DailyWidgetProjection, now: Date
    ) -> WidgetContinueSnapshot? {
        guard resume?.visibleExcerpt(at: now) == nil, let daily,
            projection.matches(daily), !WidgetRefreshPolicy.isStale(daily, now: now),
            let target = daily.readerTarget, !target.canonicalId.isEmpty,
            target.reference.kind == "provider", !target.reference.provider.isEmpty,
            target.reference.collectionSlug == daily.collectionSlug,
            target.reference.providerHadithId == daily.providerHadithId,
            !daily.reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !daily.sourceScope.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            daily.translationVisible || daily.arabicVisible
        else { return nil }
        let expires = WidgetRefreshPolicy.nextRefresh(after: daily, now: now)
        guard now < expires,
            let excerpt = WidgetContinueExcerpt(
                text: daily.translationVisible ? daily.text : daily.arabicText,
                language: daily.translationVisible ? daily.locale : "ar",
                isAI: daily.translationVisible && daily.isAI,
                authenticityMark: daily.authenticityMark, expiresAt: expires
            )
        else { return nil }
        return WidgetContinueSnapshot(
            reference: daily.reference, progressFraction: nil,
            progressOrdinal: nil, progressTotal: nil, locale: daily.locale, updatedAt: daily.updatedAt,
            excerpt: excerpt)
    }

    // This non-account example is bundled only into the explicit owner QA
    // app. Its availability is independent of Clerk loading, unlike the
    // actual resume and activity snapshots.
    static func permitsOwnerSample(functionalPreview: Bool, ownerLocalCapability: Bool) -> Bool {
        functionalPreview && ownerLocalCapability
    }

    static func ownerSample(
        _ sample: ReaderAppearanceSample?, resume: WidgetContinueSnapshot?,
        projection: DailyWidgetProjection, allowed: Bool, now: Date
    ) -> WidgetContinueSnapshot? {
        guard allowed, resume?.visibleExcerpt(at: now) == nil, let sample,
            sample.source.licenseScope == "Fawaz Hadith API: classical Arabic source · owner-local acceptance only"
        else { return nil }
        let translation = projection.translationVisible ? sample.translation(locale: projection.locale) : nil
        let text: String
        let language: String
        if let translation, translation.kind == .source {
            text = translation.displayText(locale: projection.locale)
            language = projection.locale
        } else if projection.arabicVisible {
            text = sample.arabic
            language = "ar"
        } else {
            return nil
        }
        guard
            let excerpt = WidgetContinueExcerpt(
                text: text, language: language, isAI: false,
                authenticityMark: nil, expiresAt: now.addingTimeInterval(60))
        else { return nil }
        let reference =
            LibraryEditionGroup.collectionDisplayTitle(for: "bukhari", original: "Sahih al-Bukhari")
            + " · " + 1.formatted(.number.locale(Locale(identifier: projection.locale)))
        return WidgetContinueSnapshot(
            reference: reference, progressFraction: nil,
            progressOrdinal: nil, progressTotal: nil, locale: projection.locale, updatedAt: now, excerpt: excerpt)
    }
}

enum WidgetGalleryLayout {
    static func faceSize(for family: WidgetFamily) -> CGSize {
        switch family {
        case .systemSmall: .init(width: 170, height: 170)
        case .systemMedium: .init(width: 364, height: 170)
        case .systemLarge: .init(width: 364, height: 382)
        case .systemExtraLarge: .init(width: 670, height: 382)
        case .accessoryCircular: .init(width: 72, height: 72)
        case .accessoryRectangular: .init(width: 172, height: 72)
        case .accessoryInline: .init(width: 220, height: 27)
        default: .init(width: 170, height: 170)
        }
    }

    static func stageHeight(
        for pages: [HadithlyWidgetKind.Page], width: CGFloat,
        lockScreen: Bool, exampleHeight: CGFloat
    ) -> CGFloat {
        let surround: CGFloat = lockScreen ? 0 : 4
        let tallest =
            pages.map { page in
                let face = faceSize(for: page.family)
                let size = CGSize(width: face.width + surround, height: face.height + surround)
                let scale = min(1, max(0, width) / size.width)
                let label =
                    page.kind == .resume && page.family != .accessoryInline
                        && page.family != .accessoryCircular ? max(0, exampleHeight) : 0
                return size.height * scale + label
            }.max() ?? 0
        // Center all supported families on the exact tallest real face.
        // Four points either side are just enough to avoid clipping the rim.
        return ceil(tallest + 8)
    }

    /// Center the entire face + its optional Preview label, not just the face.
    static func faceCenterY(stageHeight: CGFloat, faceHeight: CGFloat, labelHeight: CGFloat) -> CGFloat {
        let half = max(0, faceHeight) / 2
        let label = max(0, labelHeight)
        return max(half + label, min(stageHeight - half, (stageHeight + label) / 2))
    }
}

/// Renders the real native widget faces, at their supported aspect ratios,
/// using the same scoped snapshot models as the installed widgets. The labeled
/// Continue example may display the verified public Daily excerpt, never made-up
/// reading positions, time or completion records.
struct ProfileWidgetGallery: View {
    let owner: ReadingActivityScope?
    let canOffer: Bool
    let verifiedPlanExpiry: Double?
    let close: FloatingSheetClose
    let openOffer: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk: Clerk?
    @Environment(ReadingActivity.self) private var activity: ReadingActivity?
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var previewLabelHeight: CGFloat = 24
    @State private var selection = WidgetGallerySelection()
    private var lockScreen: Bool { selection.lockScreen }
    private var page: Int { selection.page }

    private var pages: [HadithlyWidgetKind.Page] {
        HadithlyWidgetKind.galleryPages(lockScreen: lockScreen, tablet: UIDevice.current.userInterfaceIdiom == .pad)
    }
    private var scope: ReadingActivityScope? { currentReadingActivityScope(clerk) }
    private var privateAccess: Bool {
        guard let owner, owner == scope else { return false }
        return environment.permitsReadingActivity(owner)
    }
    private var appearanceEntitled: Bool {
        privateAccess && environment.canCustomizeReadingWidgets
            && (verifiedPlanExpiry.map { $0.isFinite && $0 > Date.now.timeIntervalSince1970 * 1000 } ?? false)
    }
    private var displayedAppearance: ReadingWidgetAppearance { environment.currentWidgetAppearance }
    private var showsUpgrade: Bool {
        selectedPage.map { WidgetGallerySelection.showsUpgrade($0.kind, entitled: appearanceEntitled) } ?? false
    }

    private var selectedPage: HadithlyWidgetKind.Page? {
        pages.indices.contains(page) ? pages[page] : nil
    }

    private var activitySnapshot: WidgetReadingSnapshot? {
        guard privateAccess, let owner, let activity else { return nil }
        var snapshot = activity.widgetSnapshot(scope: owner, locale: locale.identifier)
        snapshot?.appearance = displayedAppearance
        return snapshot
    }

    private var continueSnapshot: WidgetContinueSnapshot? {
        let library = environment.library
        guard privateAccess, library.isActionCurrent(library.actionScope) else { return nil }
        let guest = owner == .guest ? GuestReaderEntry.position(in: environment) : nil
        let destination = ContinueWidgetRoute.destination(
            from: library.progress, guest: guest,
            unavailable: library.unavailableTargets)
        let summaries =
            environment.widgetProgress.progressScope == library.actionScope
            ? environment.widgetProgress.progressSummaries : [:]
        return ContinueWidgetRoute.snapshot(
            for: destination, locale: locale.identifier, summaries: summaries,
            renderedExcerpt: library.continueWidgetExcerpt,
            readingLanguage: environment.preferences.preferences.translationLocale,
            showsArabic: environment.preferences.preferences.arabicVisible,
            showsTranslation: environment.preferences.preferences.translationVisible)
    }

    var body: some View {
        let actualDaily = WidgetSnapshotStore.daily()
        let actualResume = continueSnapshot
        let actualActivity = activitySnapshot
        let prefs = environment.preferences.preferences
        let projection = DailyWidgetProjection(
            locale: prefs.translationLocale, timezone: TimeZone.current.identifier,
            arabicVisible: prefs.arabicVisible, translationVisible: prefs.translationVisible)
        let now = Date.now
        let publicExample =
            privateAccess
            ? WidgetGalleryResumeExample.snapshot(
                daily: actualDaily, resume: actualResume, projection: projection, now: now) : nil
        let ownerExampleAllowed = WidgetGalleryResumeExample.permitsOwnerSample(
            functionalPreview: AppMode.isFunctionalLocalPreview,
            ownerLocalCapability: LayeredContentClient.hasConfiguredOwnerLocalCapability(
                for: URL(string: environment.config.convexURL)))
        // The example contains no account or resume data and is never written
        // to WidgetKit storage. Do not strand guest previews while Clerk loads.
        let example =
            publicExample
            ?? WidgetGalleryResumeExample.ownerSample(
                ownerExampleAllowed ? ReaderAppearanceSample.local : nil, resume: actualResume,
                projection: projection, allowed: ownerExampleAllowed, now: now)
        VStack(spacing: 0) {
            FloatingSheetHeader(title: Text("Widgets"), close: close, closeID: "profile.widgets.close")
            WidgetGallerySurfacePicker(
                lockScreen: Binding(
                    get: { selection.lockScreen },
                    set: { next in
                        guard next != selection.lockScreen else { return }
                        AppHaptics.selection()
                        withAnimation(reduceMotion ? nil : FloatingSheetHeight.resizeAnimation) {
                            selection.setLockScreen(next)
                        }
                    })
            )
            .padding(.horizontal, 22)
            .padding(.bottom, Theme.Spacing.md)
            .floatingSheetHeightContribution()

            GeometryReader { geometry in
                ScrollView {
                    gallery(
                        daily: actualDaily, resume: actualResume, example: example, activity: actualActivity,
                        width: max(0, min(560, geometry.size.width) - Theme.Spacing.lg * 2)
                    )
                    .floatingSheetHeightContribution()
                }
                .scrollBounceBehavior(.basedOnSize)
                .sheetTopEdgeBlur()
            }
        }
        .foregroundStyle(palette.textPrimary)
        .appSelectionFeedback(trigger: selection) { old, new in
            old.lockScreen == new.lockScreen && old.page != new.page
        }
        .onChange(of: scope) { _, next in
            if owner != next { close() }
        }
    }

    private func gallery(
        daily: WidgetDailySnapshot?, resume: WidgetContinueSnapshot?, example: WidgetContinueSnapshot?,
        activity: WidgetReadingSnapshot?,
        width: CGFloat
    ) -> some View {
        let height = WidgetGalleryLayout.stageHeight(
            for: pages, width: width, lockScreen: lockScreen,
            exampleHeight: example != nil ? previewLabelHeight : 0)
        let reserveUpgrade = !appearanceEntitled && pages.contains { $0.kind != .daily }
        return VStack(spacing: Theme.Spacing.sm) {
            ZStack(alignment: .topLeading) {
                ForEach(HadithlyWidgetKind.allCases, id: \.self) { kind in
                    WidgetGalleryHeading(kind: kind)
                        .opacity(selectedPage?.kind == kind ? 1 : 0)
                        .accessibilityHidden(selectedPage?.kind != kind)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selectedPage?.kind)
            .padding(.horizontal, 22)

            if reserveUpgrade && !lockScreen {
                // Keep the action/stage geometry stable through free and paid
                // pages without showing an upgrade action on a free widget.
                upgradeAction
                    .opacity(showsUpgrade ? 1 : 0)
                    .allowsHitTesting(showsUpgrade)
                    .accessibilityHidden(!showsUpgrade)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 22)
            }

            TabView(selection: $selection.page) {
                ForEach(Array(pages.enumerated()), id: \.element) { index, entry in
                    WidgetGalleryCanvas(
                        entry: entry, daily: daily, resume: resume, example: example, activity: activity,
                        appearance: displayedAppearance, showsScenery: environment.currentWidgetShowsScenery,
                        lockScreen: lockScreen
                    )
                    .padding(.horizontal, Theme.Spacing.lg)
                    .accessibilityIdentifier("profile.widgets.face.\(index)")
                    .accessibilityHidden(index != page)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .id(lockScreen)
            .transition(.opacity)
            .frame(height: height)
            .accessibilityIdentifier("profile.widgets.gallery")

            if lockScreen && reserveUpgrade {
                // Compact Lock Screen faces sit immediately under the heading.
                // Use the indicator's footer row for the paid action instead
                // of reserving a second blank control row above the face.
                ViewThatFits(in: .horizontal) {
                    ZStack {
                        HStack(spacing: Theme.Spacing.sm) {
                            upgradeAction
                                .fixedSize(horizontal: true, vertical: false)
                                .opacity(showsUpgrade ? 1 : 0)
                                .allowsHitTesting(showsUpgrade)
                                .accessibilityHidden(!showsUpgrade)
                            Spacer(minLength: 0)
                            pageIndicator.opacity(showsUpgrade ? 1 : 0)
                        }
                        if !showsUpgrade { pageIndicator }
                    }
                    VStack(spacing: Theme.Spacing.xs) {
                        pageIndicator
                        upgradeAction
                            .opacity(showsUpgrade ? 1 : 0)
                            .allowsHitTesting(showsUpgrade)
                            .accessibilityHidden(!showsUpgrade)
                    }
                }
                .frame(minHeight: 44)
                .padding(.horizontal, 22)
            } else {
                pageIndicator
            }
        }
        .padding(.bottom, Theme.Spacing.lg)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private var pageIndicator: some View {
        HStack(spacing: 5) {
            ForEach(pages.indices, id: \.self) { index in
                Capsule().fill(palette.textPrimary.opacity(index == page ? 0.95 : 0.16))
                    .frame(width: index == page ? 14 : 5, height: 5)
            }
        }
        .fixedSize()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: page)
        .accessibilityHidden(true)
        .padding(.vertical, Theme.Spacing.xs)
    }

    private var upgradeAction: some View {
        Button(action: openOffer) {
            HStack(spacing: Theme.Spacing.xs) {
                Text("See plans")
                Text("Hadithly+")
                    .fontWeight(.semibold)
                Image(systemName: "chevron.forward")
                    .font(.caption2.weight(.semibold))
            }
            .appFont(.footnote, weight: .semibold)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .foregroundStyle(palette.background)
            .background(palette.textPrimary, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!canOffer || !privateAccess)
        .accessibilityIdentifier("profile.widgets.seePlus")
    }

}

private struct WidgetGallerySurfacePicker: View {
    @Binding var lockScreen: Bool

    var body: some View {
        Picker("Widgets", selection: $lockScreen) {
            Text("Home Screen").tag(false)
            Text("Lock Screen").tag(true)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("profile.widgets.surface")
    }
}

private struct WidgetGalleryHeading: View {
    let kind: HadithlyWidgetKind
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette

    private var title: String {
        switch kind {
        case .daily: WidgetCopy.text(.dailyTitle, locale: locale.identifier)
        case .resume: WidgetCopy.text(.continueTitle, locale: locale.identifier)
        case .goal: ReadingWidgetCopy.text(.goal, locale: locale.identifier)
        case .weeklyGoal: ReadingWidgetCopy.text(.weeklyGoal, locale: locale.identifier)
        case .consistency: ReadingWidgetCopy.text(.consistency, locale: locale.identifier)
        }
    }

    private var detail: String {
        switch kind {
        case .daily: WidgetCopy.text(.dailyGalleryDescription, locale: locale.identifier)
        case .resume: WidgetCopy.text(.continueGalleryDescription, locale: locale.identifier)
        case .goal: ReadingWidgetCopy.text(.goalDescription, locale: locale.identifier)
        case .weeklyGoal: ReadingWidgetCopy.text(.weeklyGoalDescription, locale: locale.identifier)
        case .consistency: ReadingWidgetCopy.text(.consistencyDescription, locale: locale.identifier)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title).appFont(.title2, weight: .bold)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("profile.widgets.page.title")
            Text(detail).appFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WidgetGalleryCanvas: View {
    let entry: HadithlyWidgetKind.Page
    let daily: WidgetDailySnapshot?
    let resume: WidgetContinueSnapshot?
    let example: WidgetContinueSnapshot?
    let activity: WidgetReadingSnapshot?
    let appearance: ReadingWidgetAppearance
    let showsScenery: Bool
    let lockScreen: Bool
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette

    @ScaledMetric(relativeTo: .caption) private var previewLabelHeight: CGFloat = 24

    private var usesExample: Bool {
        entry.kind == .resume && example != nil && entry.family != .accessoryInline
            && entry.family != .accessoryCircular
    }

    private var faceSize: CGSize { WidgetGalleryLayout.faceSize(for: entry.family) }

    var body: some View {
        GeometryReader { geometry in
            let surround: CGFloat = lockScreen ? 0 : 4
            let size = CGSize(width: faceSize.width + surround, height: faceSize.height + surround)
            let labelSpace = usesExample ? previewLabelHeight : 0
            let scale = min(
                1, max(0.01, min(geometry.size.width / size.width, (geometry.size.height - labelSpace) / size.height)))
            let halfHeight = size.height * scale / 2
            let centerY = WidgetGalleryLayout.faceCenterY(
                stageHeight: geometry.size.height, faceHeight: size.height * scale, labelHeight: labelSpace)
            if usesExample {
                Text("Preview").appFont(.caption, weight: .medium)
                    .foregroundStyle(palette.textSecondary)
                    .frame(height: previewLabelHeight)
                    .position(x: geometry.size.width / 2, y: centerY - halfHeight - labelSpace / 2)
                    .accessibilityIdentifier("profile.widgets.example")
            }
            galleryFace
                .scaleEffect(scale)
                .position(x: geometry.size.width / 2, y: centerY)
        }
        // The actual page, including the space around a small widget, is a
        // swipe target. The faces contain no interactive destinations here.
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var galleryFace: some View {
        if lockScreen {
            renderedFace
        } else {
            // The liquid glass surround belongs to this in-app gallery, not
            // to the installed WidgetKit artwork. Keep the real face intact.
            renderedFace
                .padding(2)
                .readerControlSurface(in: RoundedRectangle(cornerRadius: 27))
        }
    }

    private var renderedFace: some View {
        face
            .padding(lockScreen ? 0 : 15)
            .frame(width: faceSize.width, height: faceSize.height)
            .foregroundStyle(
                lockScreen ? palette.textPrimary : appearance.widgetForeground(dark: palette.isDark || showsScenery)
            )
            .environment(\.colorScheme, !lockScreen && showsScenery ? .dark : (palette.isDark ? .dark : .light))
            .background {
                if !lockScreen { appearance.widgetBackground(dark: palette.isDark, showsScenery: showsScenery) }
            }
            .clipShape(RoundedRectangle(cornerRadius: lockScreen ? 8 : 25))
    }

    @ViewBuilder private var face: some View {
        switch entry.kind {
        case .daily:
            if let daily {
                DailyWidgetReading(snapshot: daily, family: entry.family)
                    .environment(\.locale, Locale(identifier: daily.locale))
                    .environment(\.layoutDirection, localeDirection(daily.locale))
            } else {
                empty(WidgetCopy.text(.dailyEmpty, locale: locale.identifier))
            }
        case .resume:
            if usesExample, let example {
                ContinueWidgetReading(snapshot: example, family: entry.family)
                    .environment(\.locale, Locale(identifier: example.locale))
                    .environment(\.layoutDirection, localeDirection(example.locale))
            } else if let resume, resume.isUnavailable == true {
                empty(WidgetContinueSnapshot.unavailableMessage(locale: resume.locale))
            } else if let resume {
                ContinueWidgetReading(snapshot: resume, family: entry.family)
                    .environment(\.locale, Locale(identifier: resume.locale))
                    .environment(\.layoutDirection, localeDirection(resume.locale))
            } else {
                empty(WidgetCopy.text(.continueEmpty, locale: locale.identifier))
            }
        case .goal, .weeklyGoal, .consistency:
            if let destination = entry.kind.activityDestination {
                ReadingActivityWidgetFace(
                    snapshot: activity, date: .now, destination: destination,
                    family: entry.family,
                    accent: lockScreen
                        ? palette.textPrimary : appearance.widgetAccent(dark: palette.isDark || showsScenery),
                    weekly: entry.kind == .weeklyGoal)
            }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.subheadline)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .minimumScaleFactor(0.7).lineLimit(lockScreen ? 3 : nil)
    }

    private func localeDirection(_ identifier: String) -> LayoutDirection {
        Locale.Language(identifier: identifier).characterDirection == .rightToLeft ? .rightToLeft : .leftToRight
    }
}
