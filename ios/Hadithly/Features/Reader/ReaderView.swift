import ClerkConvex
import CryptoKit
import ClerkKit
import ConvexMobile
import SwiftUI
import UIKit
import os

/// The reader: a quiet dark page. Chrome (top bar, floating pills) hides on
/// tap; swiping turns pages. No edge-swipe back — closing is an explicit
/// action that returns to the Library tab.
struct ReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.readerSystemDark) private var deviceSystemDark
    @State private var observedDeviceDark: Bool?
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection

    let collectionSlug: String
    let collectionName: String
    var openVolumeId: String?
    var openHadithNumber: String?
    var openPosition: ReadingPosition?
    var targetSource: ReaderTargetSource = .collection

    private var reduceMotion: Bool {
#if DEBUG
        if ProcessInfo.processInfo.environment["PAGING_EDGES"] == "1",
           ProcessInfo.processInfo.environment["PAGING_EDGES_REDUCE_MOTION"] == "1" { return true }
#endif
        return systemReduceMotion
    }

    private var fastFadeEnabled: Bool {
environment.readerExperience.pageTransition == .fastFade
    }

    private var curlPrototypeEnabled: Bool {
#if DEBUG
        ProcessInfo.processInfo.environment["PAGING_CURL"] == "1"
#else
        false
#endif
    }

    private var nativeCurlProbeEnabled: Bool {
#if DEBUG
        if ProcessInfo.processInfo.environment["PAGING_NATIVE_CURL"] == "1" { return !reduceMotion }
#endif
        return environment.readerExperience.pageTransition == .curl && !reduceMotion
    }

    private var nativeCurlUsesBackside: Bool {
#if DEBUG
        if ProcessInfo.processInfo.environment["PAGING_NATIVE_DOUBLE"] == "1" { return true }
#endif
        return environment.readerExperience.pageTransition == .curl
    }

#if DEBUG
    private var fixturePreferences: ReaderPreferences?

    static func fixture(model: ReaderModel, preferences: ReaderPreferences? = nil) -> ReaderView {
        var view = ReaderView(collectionSlug: model.collectionSlug, collectionName: model.collectionName)
        view._model = State(initialValue: model)
        view.fixturePreferences = preferences
        return view
    }
#endif

    private var readingPreferences: ReaderPreferences {
#if DEBUG
        if let fixturePreferences { return fixturePreferences }
#endif
        return environment.preferences.preferences
    }

    @State private var model: ReaderModel?
    @State private var showIndex = false
    @State private var showPageJump = false
    @State private var showSettings = false
    @State private var settingsLayoutChanged = false
    @State private var nativeCurlGestureRevision: Int?
    @State private var showReaderMenu = false
    @State private var showSearch = false
    @State private var showSavedShortcut = false
    @State private var showBookmarkPlacement = false
    @State private var showQuotaPaywall = false
    @State private var hadithModalPresented = false
    @State private var idleTouchActivity = ReaderIdleTouchActivity()
    @State private var orientation = ReaderOrientation()
    @State private var readerSafeInsets: UIEdgeInsets?
    @State private var cornerOrientation: UIInterfaceOrientation?
    @State private var chromeActivity = 0
    @State private var switchControlEnabled = UIAccessibility.isSwitchControlRunning
    @State private var pageDragOffset: CGFloat = 0
    @State private var pageSettling = false
    @State private var fadeTurn: ReaderPageTurn?
    @State private var fadeProgress: Double = 0
    @State private var horizontalDragging = false
    @State private var frozenPrevious: ReaderModel.RenderedPageContext?
    @State private var frozenNext: ReaderModel.RenderedPageContext?
    @State private var stripFrozen = false
    @State private var gestureInvalidated = false
    @State private var frozenOrigin: ReaderModel.RenderedPageContext?
    @State private var frozenOriginRevision = 0
    @State private var curlViewportSnapshot: ReaderViewportSnapshot?
    @State private var readerUndoNotice: SavedUndoNotice?
    @State private var scrollProgress = ReaderScrollProgress()
    @State private var progressPillsHeights: [String: CGFloat] = [:]
    private var progressLayoutID: String { "\(uiLocale.identifier)|\(dynamicTypeSize)|\(Int(dragViewportWidth))" }
    private var progressPillsHeight: CGFloat { progressPillsHeights[progressLayoutID] ?? 30 }
    /// Latest viewport width, for the drag-settle target. Written from the
    /// GeometryReader; the gesture may outlive any single body evaluation.
    @State private var dragViewportWidth: CGFloat = 0

    private var pagingPolicy: ReaderPagingPolicy {
        ReaderPagingPolicy(preferences: environment.preferences.preferences)
    }

    private var readerTheme: ReaderTheme {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PAGING_JUMP_DARK"] == "1" { return .dark }
        #endif
        return readingPreferences.theme
    }

    private var palettePreferences: ReaderPreferences {
        var preferences = readingPreferences
        #if DEBUG
        if ProcessInfo.processInfo.environment["PAGING_JUMP_DARK"] == "1" {
            preferences.readerTheme = .dark
            preferences.usesSeparateReaderTheme = true
            preferences.localAppearance = nil
        }
        #endif
        return preferences
    }

    private var deviceScheme: ColorScheme {
        (observedDeviceDark ?? deviceSystemDark ?? (systemColorScheme == .dark)) ? .dark : .light
    }

    private var palette: ReaderPalette {
        ReaderPalette.resolved(palettePreferences, systemDark: deviceScheme == .dark)
    }

    private var liveWindowSafeInsets: UIEdgeInsets? {
        if let insets = orientation.windowSafeInsets { return insets }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
        return scene?.keyWindow?.safeAreaInsets
    }

    // Status-bar changes can alter the live window insets while the page
    // is still in the same orientation. Reserve the same space in both modes.
    private var windowSafeAreaInsets: UIEdgeInsets { readerSafeInsets ?? liveWindowSafeInsets ?? .zero }
    private var pageTopInset: CGFloat { windowSafeAreaInsets.top + 8 + progressPillsHeight + 12 }

    private var horizontalSafeInset: CGFloat {
        let insets = windowSafeAreaInsets
        return max(insets.left, insets.right)
    }

    /// Chrome fade+scale (round 7, ~200ms ease-out): applied ONLY to the
    /// overlay chrome layers — the page underneath never animates. Nil
    /// under Reduce Motion so the chrome snaps.
    private var chromeAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.2)
    }

    private var readerModalPresented: Bool {
        showIndex || showPageJump || showSettings || showSearch || showSavedShortcut
            || showBookmarkPlacement || showQuotaPaywall || hadithModalPresented
    }

    private func chromeIdleID(_ model: ReaderModel) -> Int? {
        guard model.chromeVisible, scenePhase == .active, !readerModalPresented,
              !voiceOverEnabled, !switchControlEnabled else { return nil }
        return chromeActivity
    }

    private var arabicFontSizeBinding: Binding<Double> {
        Binding(
            get: { environment.preferences.preferences.arabicFontSize },
            set: { environment.preferences.setArabicFontSize($0) }
        )
    }

    var body: some View {
#if DEBUG
        let _ = ReaderRenderProbe.recordRoot()
#endif
        Group {
            if let model {
                readerContent(model)
            } else {
                openingView()
            }
        }
        .background(palette.background.ignoresSafeArea())
        .background {
            ReaderOrientationBoundary(orientation: orientation) {
                readerSafeInsets = liveWindowSafeInsets
                _ = model?.restorePositionAfterViewportResize()
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
#if DEBUG
        .overlay(alignment: .topLeading) {
            if AutomationContext.allows("-IsolatedReaderFixture") {
                Text(environment.readerExperience.pageTransition.rawValue)
                    .accessibilityIdentifier("paging.fixtureTransition")
                    .allowsHitTesting(false)
            }
            if ProcessInfo.processInfo.environment["PAGING_DEVICE_SCHEME"] == "1" {
                Text(deviceScheme == .dark ? "dark" : "light")
                    .accessibilityIdentifier("reader.deviceScheme")
            }
            if ProcessInfo.processInfo.environment["READER_PERFORMANCE_PROBE"] == "1" {
                ReaderPerformanceProbe(progress: scrollProgress)
            }
            if ReaderScrollProfile.enabled, let model {
                ReaderProfileMetadata(model: model, preferences: environment.preferences.preferences)
            }
        }
#endif
        .nativeAppearanceBoundary(statusHidden: model.map { !$0.chromeVisible })
        .environment(\.presentSavedUndo) { notice in
            withAnimation(chromeAnimation) { readerUndoNotice = notice }
        }
        .environment(\.readerTheme, readerTheme)
        .environment(\.readerPalette, palette)
        .environment(\.readerLocalAppearance, palettePreferences.localAppearance)
        .environment(\.readerSystemDark, deviceScheme == .dark)
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: palettePreferences, systemDark: deviceScheme == .dark))
        .task(id: scenePhase == .active && palettePreferences.localAppearance?.appearance == .device) {
            guard scenePhase == .active, palettePreferences.localAppearance?.appearance == .device else {
                observedDeviceDark = nil
                return
            }
            while !Task.isCancelled {
                let dark: Bool?
                switch UIScreen.main.traitCollection.userInterfaceStyle {
                case .dark: dark = true
                case .light: dark = false
                default: dark = nil
                }
                if observedDeviceDark != dark { observedDeviceDark = dark }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .task {
            if model == nil {
                model = ReaderModel(
                    convex: environment.convex,
                    collectionSlug: collectionSlug,
                    collectionName: collectionName,
                    language: environment.preferences.preferences.translationLocale,
                    isSignedIn: { clerk.session != nil },
                    library: environment.library,
                    openVolumeId: openVolumeId,
                    openHadithNumber: openHadithNumber,
                    openPosition: openPosition,
                    targetSource: targetSource,
                    currentPreferences: { environment.preferences.preferences },
                    widthClass: horizontalSizeClass == .regular ? .regular : .compact,
                    pageStore: environment.readerPages
                )
                model?.automaticTranslationEnabled = { environment.readerExperience.automaticallyTranslates }
                model?.offlineStore = environment.offline
                model?.analytics = environment.analytics
                model?.beginMeasurement()
                model?.offlineLocale = environment.preferences.preferences.translationLocale
                model?.offlineProbeBaseURL = URL(string: environment.config.convexURL)
                model?.start()
            }
        }
        .onDisappear {
            model?.endMeasurement()
            model?.saveCurrentProgress()
            model?.stop()
        }
        .onChange(of: clerk.user?.id) { _, _ in
            model?.clearRecentPositions(restartLoading: true)
            model?.resetTranslationRequestsForAccount()
            showQuotaPaywall = false
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                if readerSafeInsets == nil { readerSafeInsets = liveWindowSafeInsets }
            } else {
                model?.endViewportInteractions()
                model?.saveCurrentProgress()
            }
        }
        .sheet(isPresented: $showIndex, onDismiss: {
#if DEBUG
            model?.navigationTraceForUITest?("dismissed")
#endif
        }) {
            readerSheet {
                if let model {
                    CollectionOutlineSheet(
                        model: model,
                        arabicVisible: environment.preferences.preferences.arabicVisible,
                        translationVisible: environment.preferences.preferences.translationVisible
                    )
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.hidden)
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            readerSheet {
                if let model {
                    ReaderSettingsSheet(onLanguage: model.setLanguage)
                }
            }
        }
        .sheet(isPresented: $showPageJump) {
            readerSheet {
                if let model, let volume = model.selectedVolumeId {
                    ReaderJumpSheet(model: model, volumeId: volume, pageIndex: model.pageIndex)
                        .presentationDetents([.height(400)])
                        .presentationDragIndicator(.hidden)
                }
            }
        }
        .sheet(isPresented: $showSearch) {
            readerSheet {
                if let model {
                    ReaderSearchSheet(
                        collectionSlug: model.collectionSlug,
                        collectionName: model.collectionName,
                        search: { text in await model.searchEnglish(text: text) },
                        onOpen: { result in
                            showSearch = false
                            model.jumpToReference(result.providerHadithId)
                        }
                    )
                    // Search opens at medium with large available.
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.hidden)
                }
            }
        }
        .sheet(isPresented: $showSavedShortcut) {
            readerSheet {
                ReaderSavedShortcutSheet(
                    onOpen: { ref in
                        showSavedShortcut = false
                        if let number = ref.hadithNumber, !number.isEmpty {
                            model?.jumpToHadith(volumeId: ref.volumeId, hadithNumber: number)
                        }
                    },
                    onEdit: {
                        showSavedShortcut = false
                        model?.saveCurrentProgress()
                        model?.clearRecentPositions()
                        dismiss()
                        NotificationCenter.default.post(name: .hadithlyOpenSavedTab, object: nil)
                    }
                )
                // Bookmarks & Notes opens at medium with large available.
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
            }
        }
        // Bookmark placement is a centered modal dialog (round 7), rendered
        // as an overlay in readingView — not a bottom sheet.
        .sheet(isPresented: $showQuotaPaywall) {
            readerSheet {
                QuotaPaywallView {
                    Task {
                        try? await Task.sleep(for: .seconds(1))
                        model?.retryTranslationsAfterPurchase()
                    }
                }
                .presentationDetents([.large])
            }
        }
        .readerBrightnessScope()
    }

    @ViewBuilder
    private func readerContent(_ model: ReaderModel) -> some View {
        switch model.phase {
        case .loadingOutline:
            openingView()
        case .failed(let failure):
            openingView(recovery: (failure, model.retryOpening))
        case .reading:
            readingView(model)
        }
    }

    private func openingView(recovery: (failure: ReaderModel.OpeningFailure, retry: () -> Void)? = nil) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                if let index = ReaderModels.collections.firstIndex(where: { $0.slug == collectionSlug }) {
                    CollectionCover(position: index + 1)
                        .frame(width: 62, height: 94)
                }
                Text(verbatim: collectionName)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("reader.opening.collection")
                if let recovery {
                    Text(openingErrorTitle(recovery.failure))
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                        .accessibilityIdentifier("reader.opening.error")
                    if recovery.failure == .connection {
                        Text("Check your connection and try again.")
                            .font(.footnote)
                            .foregroundStyle(palette.textSecondary)
                    }
                } else {
                    Text("Loading…")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("reader.loading")
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { openingActions(retry: recovery?.retry) }
                    VStack(spacing: 8) { openingActions(retry: recovery?.retry) }
                }
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
    }

    private func openingErrorTitle(_ failure: ReaderModel.OpeningFailure) -> LocalizedStringKey {
        switch failure {
        case .connection: "Can't reach Hadithly"
        case .outline: "Couldn't load the collection contents"
        case .page: "Couldn't load the reading page"
        case .emptyOutline: "This collection has no volumes available"
        case .emptyPage: "There are no hadiths available on this page"
        }
    }

    @ViewBuilder
    private func openingActions(retry: (() -> Void)?) -> some View {
        openingButton("Close", action: { dismiss() })
            .accessibilityIdentifier("reader.opening.close")
        if let retry {
            openingButton("Retry", action: retry)
                .accessibilityIdentifier("reader.opening.retry")
        }
    }

    private func openingButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Text("Close").hidden()
                Text("Retry").hidden()
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(palette.onInteractive)
            .frame(minWidth: 76, minHeight: 30)
        }
        .modifier(ReaderProminentPillStyle())
        .tint(palette.interactive)
        .clipShape(Capsule())
        .frame(minHeight: 44)
    }

    private func readingView(_ model: ReaderModel) -> some View {
        GeometryReader { viewport in
            ZStack {
                palette.background.ignoresSafeArea()

                if nativeCurlProbeEnabled, let current = model.renderedCurrentPage() {
                    nativeCurlPage(model, current: current)
                } else {
                    pageStrip(model, viewportWidth: viewport.size.width)
                }

                ZStack {
                    if model.chromeVisible {
                        ReaderGlassGroup {
                            chromeOverlay(model, topInset: windowSafeAreaInsets.top, bottomInset: windowSafeAreaInsets.bottom)
                                .frame(width: viewport.size.width)
                        }
                        .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.98)))
                        .zIndex(1)
                    } else {
                        ReaderFocusedProgressObserver(progress: scrollProgress, palette: palette, topInset: windowSafeAreaInsets.top)
                            .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.92)))
                            .allowsHitTesting(false)
                    }
                }
                .animation(chromeAnimation, value: model.chromeVisible)

                ReaderUnfocusedProgressPills(
                    pageNumber: model.pageIndex + 1, pageFill: 0,
                    volumeNumber: ReaderProgressBars.volumePosition(selectedVolumeId: model.selectedVolumeId, volumes: model.volumes),
                    volumeCount: model.volumes.count, volumeFill: 0, palette: palette
                )
                .frame(width: viewport.size.width)
                .hidden().allowsHitTesting(false).accessibilityHidden(true)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: ReaderProgressHeaderHeightKey.self, value: [progressLayoutID: proxy.size.height])
                })

                // Bookmark placement (round 7): a centered modal dialog
                // over a dimmed backdrop, not a bottom sheet. Same options
                // and actions; backdrop tap cancels.
                if showBookmarkPlacement, let hadith = positionedHadith(model) {
                    ReaderBookmarkPlacementDialog(
                        pageFirst: model.currentPageHadiths.first,
                        positioned: hadith,
                        onChoose: { target in
                            model.toggleBookmark(target)
                            showBookmarkPlacement = false
                        },
                        onCancel: { showBookmarkPlacement = false }
                    )
                }
            }
        }
        .onPreferenceChange(ReaderProgressHeaderHeightKey.self) { heights in
            for (context, height) in heights {
                let reserved = height.rounded(.up)
                if reserved > (progressPillsHeights[context] ?? 30) {
                    progressPillsHeights[context] = reserved
                }
            }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if let notice = readerUndoNotice {
                    SavedUndoBanner(notice: notice, onExpire: {
                        if readerUndoNotice?.id == notice.id { readerUndoNotice = nil }
                    })
                } else if environment.readerExperience.showsActionHint {
                    HStack(spacing: 12) {
                        Text("Touch and hold a hadith to bookmark, add a note or share.").font(.caption)
                        Button { environment.readerExperience.dismissActionHint() } label: {
                            Image(systemName: "xmark").frame(width: 32, height: 32)
                        }.accessibilityLabel("Dismiss hint")
                    }
                    .foregroundStyle(palette.textPrimary)
                    .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 8)
                    .readerControlSurface(in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 24)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: InterfaceMotion.travel)))
                    .accessibilityIdentifier("reader.actionHint")
                }
            }
            .padding(.bottom, windowSafeAreaInsets.bottom + (model.chromeVisible ? 88 : 16))
            .animation(chromeAnimation, value: environment.readerExperience.showsActionHint)
            .animation(chromeAnimation, value: readerUndoNotice?.id)
        }
        .task {
            environment.readerExperience.offerActionHint()
            do { try await Task.sleep(for: .seconds(7)) } catch { return }
            withAnimation(chromeAnimation) { environment.readerExperience.dismissActionHint() }
        }
        .overlay(alignment: .top) {
            if let pending = model.pendingTurn {
                HStack(spacing: 12) {
                    if pending.status == .loading {
                        ProgressView()
                        Text("Loading page")
                    } else {
                        Button("Retry") { model.retryPendingTurn() }
                    }
                    Button("Cancel") { model.cancelPendingTurn() }
                }
                .padding(12)
                .background(.regularMaterial, in: Capsule())
                .padding(.top, windowSafeAreaInsets.top + 8)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("reader.pendingTurn")
            }
        }
        .overlay(alignment: .topTrailing) {
            if cornerOrientation != nil && !readerModalPresented {
                Button(action: orientation.toggleLock) {
                    Image(systemName: orientation.controlImage)
                        .font(.title3)
                        .foregroundStyle(orientation.isLocked ? palette.interactive : palette.textSecondary)
                        .frame(width: 48, height: 48)
                        .readerControlSurface(in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey(orientation.controlLabel)))
                .accessibilityIdentifier("reader.corner.orientation")
                .padding(.top, windowSafeAreaInsets.top + progressPillsHeight + 16)
                .padding(.trailing, horizontalSafeInset + 16)
            }
        }
        .onChange(of: orientation.interfaceOrientation) { old, new in
            guard new != .unknown else { return }
            readerSafeInsets = liveWindowSafeInsets
            if old != .unknown { cornerOrientation = new }
        }
        .task(id: cornerOrientation) {
            guard let shown = cornerOrientation else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            if cornerOrientation == shown { cornerOrientation = nil }
        }
        .overlay {
            if nativeCurlProbeEnabled {
                WindowSwipeRecognizer(
                    pageDirection: pagingPolicy.pageDirection,
                    isEnabled: { !readerModalPresented },
                    onTurn: { turn in
                        guard nativeCurlGestureRevision == model.navigationRevision,
                              model.renderedNeighbor(turn) == nil else { return }
                        turnPage(model, turn: turn)
                    },
                    onProgress: { offset in
                        if offset != 0 && nativeCurlGestureRevision == nil {
                            nativeCurlGestureRevision = model.navigationRevision
                        }
                    },
                    onRelease: { _ in nativeCurlGestureRevision = nil },
                    onTouchActivity: { active in idleTouchActivity.record(active) }
                )
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            } else {
                WindowSwipeRecognizer(
                    pageDirection: pagingPolicy.pageDirection,
                    isEnabled: { !readerModalPresented },
                    onTurn: { _ in },
                    onProgress: { dragProgress(model, offset: $0) },
                    onRelease: { turn in
#if DEBUG
                        model.navigationTraceForUITest?(turn == nil ? "drag-cancel" : "drag-turn")
#endif
                        dragReleased(model, turn: turn)
                    },
                    onTouchActivity: { active in idleTouchActivity.record(active) }
                )
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
        }
        .accessibilityAction(named: "Previous page") {
            turnPage(model, turn: .previous)
        }
        .accessibilityAction(named: "Next page") {
            turnPage(model, turn: .next)
        }
        // The visual reader has no permanent controls, so VoiceOver needs an
        // equally direct way to reveal close, contents, and type controls.
        .accessibilityAction(
            named: Text(LocalizedStringKey(model.chromeVisible ? "Hide reader controls" : "Show reader controls"))
        ) {
            toggleChrome(model)
        }
        .onPreferenceChange(ReaderHadithModalKey.self) { hadithModalPresented = $0 }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.switchControlStatusDidChangeNotification)) { _ in
            switchControlEnabled = UIAccessibility.isSwitchControlRunning
        }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.elementFocusedNotification)) { _ in
            chromeActivity += 1
        }
        .task(id: chromeIdleID(model)) {
            guard let idleID = chromeIdleID(model) else { return }
            let startedAt = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                let remaining = idleTouchActivity.remaining(at: ProcessInfo.processInfo.systemUptime, startedAt: startedAt)
                if let remaining, remaining <= 0 {
                    if chromeIdleID(model) == idleID { model.collapseToFocused() }
                    return
                }
                do { try await Task.sleep(for: .seconds(remaining ?? 0.1)) } catch { return }
            }
        }
        // A layout-affecting preference change (font, size, visibility,
        // translation locale) invalidates the raw offset; the semantic
        // anchor restores the exact position against the new signature.
        .onChange(of: environment.readerExperience.automaticallyTranslates) { _, _ in
            model.refreshAutomaticTranslationPreference()
        }
        .onChange(of: environment.preferences.preferences.layoutProjection) { _, _ in
            if showSettings { settingsLayoutChanged = true }
            else { model.reanchorAfterLayoutChange() }
        }
        .onChange(of: showSettings) { wasShowing, isShowing in
            if wasShowing && !isShowing && settingsLayoutChanged {
                settingsLayoutChanged = false
                model.reanchorAfterLayoutChange()
            }
        }
        // The reader deliberately owns the whole display in both modes.
        // Safe-area insets must never reserve an empty band above or below
        // the page; status and reader chrome are overlays on that content.
        .ignoresSafeArea()
        // The status bar hides with focused chrome. The page itself remains
        // full-bleed in both states, so this system-chrome change never
        // resizes or repositions reading content.
        .statusBarHidden(!model.chromeVisible)
    }

    /// A sheet is presented in a new hosting hierarchy, so it must receive
    /// the reader palette explicitly. Without this bridge every reader sheet
    /// falls back to the environment's dark default even when the page is
    /// Light or Paper.
    @ViewBuilder
    private func readerSheet<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .nativeAppearanceBoundary()
            .environment(\.readerTheme, readerTheme)
            .environment(\.readerPalette, palette)
            .environment(\.readerLocalAppearance, palettePreferences.localAppearance)
            .environment(\.readerSystemDark, deviceScheme == .dark)
            .preferredColorScheme(ReaderPalette.preferredColorScheme(for: palettePreferences, systemDark: deviceScheme == .dark))
            .presentationBackground(palette.background)
    }

    // MARK: - Axis-locked drag paging (R6 round 3, note 1)

    /// Whether a logical turn has a drag target: a loaded neighbor page or
    /// a cross-volume jump. Directions without a target clamp at rest.
    private func stripTargets(_ model: ReaderModel) -> (previous: Bool, next: Bool) {
        let atLoadedPage = model.pages.indices.contains(model.pageIndex)
            && !model.pages[model.pageIndex].isPlaceholder
        let previous = model.hasPreviousPage || (atLoadedPage && model.previousVolume != nil)
        let next = model.hasNextPage || (atLoadedPage && model.nextVolume != nil)
        return (previous, next)
    }

    /// The three-page strip: the loaded previous/current/next pages
    /// rendered together so the neighbor is visible mid-gesture, with
    /// cancel-back when the finger releases short. An unprepared target
    /// keeps the outgoing strip still; the pending cue owns loading. Every slot
    /// keeps its volume/page identity across turns and uses the same layout
    /// before and after handoff. Each slot applies the model's landing;
    /// only the active page captures progress and acknowledges commands.
    private func clearFrozenStrip() {
        fadeTurn = nil
        fadeProgress = 0
        stripFrozen = false
        frozenPrevious = nil
        frozenNext = nil
        frozenOrigin = nil
    }

    private func frozenOriginIsCurrent(_ model: ReaderModel) -> Bool {
        guard stripFrozen, let frozenOrigin else { return false }
        return model.pageGeneration == frozenOrigin.generation
            && model.navigationRevision == frozenOriginRevision
            && model.isCommitted(frozenOrigin)
    }

    private func nativeCurlPage(_ model: ReaderModel, current: ReaderModel.RenderedPageContext) -> some View {
        NativeReaderCurl(
            current: current, previous: model.renderedNeighbor(.previous), next: model.renderedNeighbor(.next),
            direction: pagingPolicy.pageDirection, navigationRevision: model.navigationRevision,
            enabled: !readerModalPresented,
            backside: nativeCurlUsesBackside
                ? (ReaderPalette.isDark(palettePreferences, systemScheme: deviceScheme) ? palette.surface : palette.background)
                : nil,
            content: { context in
                AnyView(
                    ReaderPageView(
                        model: model, context: context,
                        arabicFontSize: readingPreferences.arabicFontSize,
                        preferences: readingPreferences,
                        topContentInset: pageTopInset,
                        horizontalSafeInset: horizontalSafeInset,
                        viewportIsResizing: { orientation.isResizing || showSettings },
                        palette: palette,
                        onTurn: { turnPage(model, turn: $0) },
                        onTap: { toggleChrome(model) },
                        onShowPaywall: { showQuotaPaywall = true },
                        edgeTapsTurnPage: true,
                        onScrollFraction: model.isCommitted(context) ? { scrollProgress.fraction = $0 } : nil
                    )
                    .background(palette.background.ignoresSafeArea())
                    .environment(environment)
                    .environment(clerk)
                    .environment(\.locale, uiLocale)
                    .environment(\.layoutDirection, layoutDirection)
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
                    .environment(\.readerTheme, readerTheme)
                    .environment(\.readerPalette, palette)
                    .environment(\.readerLocalAppearance, palettePreferences.localAppearance)
                    .environment(\.readerSystemDark, deviceScheme == .dark)
                    .environment(\.presentSavedUndo) { notice in
                        withAnimation(chromeAnimation) { readerUndoNotice = notice }
                    }
                )
            },
            onTransition: {
#if DEBUG
                model.navigationTraceForUITest?("drag-start")
#endif
            },
            onUnpreparedTurn: { turnPage(model, turn: $0) },
            commit: { destination, revision, originID in
                guard model.navigationRevision == revision, model.renderedCurrentPage()?.id == originID else { return false }
                return model.commitRenderedPage(destination)
            }
        )
        .ignoresSafeArea(edges: [.top, .bottom])
    }

    private func pageStrip(_ model: ReaderModel, viewportWidth: CGFloat) -> some View {
        let targets = stripTargets(model)
        let slots = ReaderDragStrip.slots(hasPrevious: targets.previous, hasNext: targets.next, pageDirection: pagingPolicy.pageDirection)
        let useFrozenStrip = frozenOriginIsCurrent(model)
        let fading = fastFadeEnabled && !curlPrototypeEnabled && !reduceMotion && useFrozenStrip
        let curling = curlPrototypeEnabled && !reduceMotion && useFrozenStrip
        let curlTurn = pageDragOffset > 0 ? slots.left : pageDragOffset < 0 ? slots.right : nil
        let previous = useFrozenStrip ? frozenPrevious : model.renderedNeighbor(.previous)
        let next = useFrozenStrip ? frozenNext : model.renderedNeighbor(.next)
        let current = useFrozenStrip ? frozenOrigin : model.renderedCurrentPage()
        func slot(_ turn: ReaderPageTurn) -> ReaderStripPage {
            let context = turn == .previous ? previous : next
            return ReaderStripPage(id: context?.id ?? "missing:\(turn)", context: context, turn: turn)
        }
        let center = ReaderStripPage(id: current?.id ?? "missing:current", context: current, turn: nil)
        let strip = [slots.left.map(slot), center, slots.right.map(slot)].compactMap { $0 }
        return HStack(spacing: 0) {
            ForEach(strip) { page in
                let sliding = !fading && !curling && !reduceMotion && useFrozenStrip && pageDragOffset != 0
                let moving = sliding && ReaderSlideGeometry.isMovingSheet(page.turn, offset: pageDragOffset, slots: slots)
                let progress = min(abs(pageDragOffset) / max(viewportWidth, 1), 1)
                let turn = pageDragOffset > 0 ? slots.left : slots.right
                let sheetDistance = turn == .previous ? max(viewportWidth - abs(pageDragOffset), 0) : abs(pageDragOffset)
                let treatment = min(sheetDistance / max(viewportWidth, 1) * 2, 1)
                let underlayTreatment = min(progress * 2, 1)
                let cornerRadius = moving ? min(sheetDistance, 56) : 0
                let dark = ReaderPalette.isDark(palettePreferences, systemScheme: deviceScheme)
                Group {
                    if let context = page.context {
                        let active = model.isCommitted(context)
                        ReaderPageView(
                            model: model, context: context,
                            arabicFontSize: readingPreferences.arabicFontSize,
                            preferences: readingPreferences,
                            topContentInset: pageTopInset,
                            horizontalSafeInset: horizontalSafeInset,
                            viewportIsResizing: { orientation.isResizing || showSettings },
                            palette: palette,
                            onTurn: { turnPage(model, turn: $0) },
                            onTap: { toggleChrome(model) },
                            onShowPaywall: { showQuotaPaywall = true },
                            onScrollFraction: active ? { scrollProgress.fraction = $0 } : nil,
                            onViewportSnapshot: active && curlPrototypeEnabled ? { snapshot in
                                if curlViewportSnapshot != snapshot { curlViewportSnapshot = snapshot }
                            } : nil
                        )
                        .scrollDisabled(!active || horizontalDragging || pageSettling)
                        .allowsHitTesting(active && !pageSettling)
                        .accessibilityHidden(!active)
                    } else {
                        Color.clear.accessibilityHidden(true)
                    }
                }
                .frame(width: viewportWidth)
                .background {
                    palette.background.overlay(Color.white.opacity(moving && dark ? 0.13 * treatment : 0))
                }
                .overlay {
                    if sliding && !moving {
                        palette.background.opacity(0.18 * underlayTreatment).allowsHitTesting(false)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                .overlay {
                    if moving {
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .strokeBorder(palette.textPrimary.opacity(0.12 * treatment), lineWidth: 0.5)
                            .allowsHitTesting(false)
                    }
                }
                .shadow(color: .black.opacity(moving ? 0.24 * treatment : 0), radius: 8)
                .modifier(ReaderCurlSurface(turn: curling ? curlTurn : nil, page: page.turn,
                                            offset: pageDragOffset, width: viewportWidth) { ready in
                    if let context = page.context {
                        ReaderPageView(
                            model: model, context: context,
                            arabicFontSize: readingPreferences.arabicFontSize,
                            preferences: readingPreferences,
                            topContentInset: pageTopInset,
                            horizontalSafeInset: horizontalSafeInset,
                            viewportIsResizing: { orientation.isResizing || showSettings }, palette: palette,
                            onTurn: { _ in }, onTap: {}, onShowPaywall: {},
                            isVisualCopy: true,
                            visualSnapshot: page.turn == nil ? curlViewportSnapshot : nil,
                            onVisualReady: ready
                        )
                        .scrollDisabled(true)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .background(palette.background)
                    }
                })
                .offset(x: (fading || curling) ? fadeAdjustment(page.turn, slots: slots, width: viewportWidth) : useFrozenStrip && !reduceMotion ? ReaderSlideGeometry.adjustment(for: page.turn, offset: pageDragOffset, width: viewportWidth, slots: slots) : 0)
                .opacity(fading && page.turn != nil ? (page.turn == fadeTurn ? fadeProgress : 0) : 1)
                .zIndex(fading ? (page.turn == fadeTurn && fadeTurn != nil ? 2 : page.turn == nil ? 1 : 0) : curling ? ((curlTurn == .next && page.turn == nil) || (curlTurn == .previous && page.turn == .previous) ? 2 : 1) : !reduceMotion && page.turn == .previous ? 2 : page.turn == nil ? 1 : 0)
            }
        }
        .offset(x: (slots.left == nil ? 0 : -viewportWidth) + (useFrozenStrip ? pageDragOffset : 0))
        .transaction { transaction in
            if stripFrozen && !useFrozenStrip { transaction.animation = nil; transaction.disablesAnimations = true }
        }
        .ignoresSafeArea(edges: [.top, .bottom])
        .frame(width: viewportWidth, alignment: .leading)
        .clipped()
        .contentShape(Rectangle())
        .onChange(of: viewportWidth, initial: true) { _, width in dragViewportWidth = width }
        .onChange(of: useFrozenStrip) { _, valid in
            if !valid && stripFrozen {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    clearFrozenStrip()
                    pageDragOffset = 0
                    horizontalDragging = false
                    gestureInvalidated = !pageSettling
                }
            }
        }
    }

    private func fadeAdjustment(_ page: ReaderPageTurn?, slots: (left: ReaderPageTurn?, right: ReaderPageTurn?), width: CGFloat) -> CGFloat {
        let position: CGFloat = page == nil ? 0 : page == slots.left ? -width : width
        return -position - pageDragOffset
    }

    /// Gesture-driven progress: clamped to the available drag targets so a
    /// swipe with no neighbor goes nowhere. Any horizontal movement locks
    /// the vertical scroll out until release (axis lock, vice versa).
    private func dragProgress(_ model: ReaderModel, offset: CGFloat) {
        guard !pageSettling, !gestureInvalidated else { return }
        let targets = stripTargets(model)
        let slots = ReaderDragStrip.slots(hasPrevious: targets.previous, hasNext: targets.next, pageDirection: pagingPolicy.pageDirection)
        if !stripFrozen && offset != 0 {
            frozenPrevious = model.renderedNeighbor(.previous)
            frozenNext = model.renderedNeighbor(.next)
            frozenOrigin = model.renderedCurrentPage()
            frozenOriginRevision = model.navigationRevision
            stripFrozen = true
        }
        let direction = offset > 0 ? slots.left : slots.right
        let loaded = direction.map { $0 == .previous ? frozenPrevious != nil : frozenNext != nil } ?? false
        pageDragOffset = loaded ? offset : 0
        let dragging = abs(offset) > 8
        if dragging && !horizontalDragging {
#if DEBUG
            model.navigationTraceForUITest?("drag-start")
#endif
            model.cancelPendingTurn()
            frozenOriginRevision = model.navigationRevision
        }
        if dragging != horizontalDragging {
            horizontalDragging = dragging
        }
    }

    /// Release: a loaded turn first animates the strip onto the fully
    /// revealed neighbor, then swaps the page index with the offset reset —
    /// the incoming page is pixel-identical to the neighbor just shown, so
    /// the swap is invisible and nothing ever flickers. Anything short
    /// springs back in place. No haptic: page settle is silent (round 5).
    private func dragReleased(_ model: ReaderModel, turn: ReaderPageTurn?) {
        if gestureInvalidated {
            gestureInvalidated = false
            return
        }
        guard !pageSettling else { return }
        guard frozenOriginIsCurrent(model) else {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                pageDragOffset = 0
                horizontalDragging = false
                clearFrozenStrip()
            }
            return
        }
        guard let turn else {
            horizontalDragging = false
            if pageDragOffset != 0, !reduceMotion {
                pageSettling = true
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: InterfaceMotion.step)) {
                    pageDragOffset = 0
                } completion: {
                    clearFrozenStrip()
                    pageSettling = false
                }
            } else {
                pageDragOffset = 0
                clearFrozenStrip()
            }
            return
        }
        let destination = turn == .previous ? frozenPrevious : frozenNext
        let loadedNeighbor = destination != nil
        if !loadedNeighbor {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                pageDragOffset = 0
                horizontalDragging = false
                clearFrozenStrip()
                turnPage(model, turn: turn)
            }
            return
        }
        let slots = ReaderDragStrip.slots(
            hasPrevious: stripTargets(model).previous,
            hasNext: stripTargets(model).next,
            pageDirection: pagingPolicy.pageDirection
        )
        let width = max(1, dragViewportWidth)
        let originVolume = model.selectedVolumeId
        let originIndex = model.pageIndex
        let originGeneration = model.pageGeneration
        let originRevision = model.navigationRevision
        let originPageKey = model.pages.indices.contains(originIndex) ? model.pages[originIndex].pageKey : nil
        let originContentVersion = model.pages.indices.contains(originIndex) ? model.pages[originIndex].contentVersion : nil
        if !reduceMotion,
           let target = ReaderDragStrip.commitDragOffset(viewportWidth: width, turn: turn, slots: slots) {
            pageSettling = true
            let fastFade = fastFadeEnabled && !curlPrototypeEnabled
            if fastFade { fadeTurn = turn }
            withAnimation(fastFade ? .easeOut(duration: 0.18) : .timingCurve(0.22, 1, 0.36, 1, duration: InterfaceMotion.step)) {
                if fastFade { fadeProgress = 1 } else { pageDragOffset = target }
            } completion: {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if model.selectedVolumeId == originVolume, model.pageIndex == originIndex,
                       model.pageGeneration == originGeneration, model.navigationRevision == originRevision,
                       model.pages.indices.contains(originIndex),
                       model.pages[originIndex].pageKey == originPageKey,
                       model.pages[originIndex].contentVersion == originContentVersion {
                        if let destination { _ = model.commitRenderedPage(destination) }
                    }
                    pageDragOffset = 0
                    horizontalDragging = false
                    pageSettling = false
                    clearFrozenStrip()
                }
            }
        } else {
            pageDragOffset = 0
            horizontalDragging = false
            if let destination { _ = model.commitRenderedPage(destination) }
            clearFrozenStrip()
        }
    }

    /// Toggling the chrome flips the model; only the overlay chrome layers
    /// animate (fade + slight scale via chromeAnimation), so the page never
    /// moves, shifts, or re-lays-out. (VoiceOver uses the same path through
    /// the accessibility action, without the tap haptic.)
    private func toggleChrome(_ model: ReaderModel) {
#if DEBUG
        model.navigationTraceForUITest?("chrome-tap")
#endif
        if !model.chromeVisible { showReaderMenu = false }
        model.chromeVisible.toggle()
    }

    private func turnPage(_ model: ReaderModel, turn: ReaderPageTurn) {
        if fastFadeEnabled, !curlPrototypeEnabled, !reduceMotion, !pageSettling,
           let origin = model.renderedCurrentPage(), model.renderedNeighbor(turn) != nil {
            frozenOrigin = origin
            frozenPrevious = model.renderedNeighbor(.previous)
            frozenNext = model.renderedNeighbor(.next)
            frozenOriginRevision = model.navigationRevision
            stripFrozen = true
            pageDragOffset = 0
            dragReleased(model, turn: turn)
            return
        }
        if turn == .next {
            if model.hasNextPage {
                if let volume = model.selectedVolumeId { model.requestTurn(.page(volume, model.pageIndex + 1)) }
            } else if let next = model.nextVolume {
                // An outward swipe past the last page advances to the next
                // volume's first page — the same jump path as the pills.
                model.switchToVolume(next.volumeId, edge: .first)
            }
        } else {
            if model.hasPreviousPage {
                if let volume = model.selectedVolumeId { model.requestTurn(.page(volume, model.pageIndex - 1)) }
            } else if let previous = model.previousVolume {
                // Before the first page goes to the previous volume's last
                // page — the same jump path as the pills.
                model.switchToVolume(previous.volumeId, edge: .last)
            }
        }
    }

    private func chromeOverlay(
        _ model: ReaderModel,
        topInset: CGFloat,
        bottomInset: CGFloat
    ) -> some View {
        VStack(spacing: 0) {
            // Unfocused (Sajda `208 page` + `11 juz` style): TWO pills side
            // by side, bold number + lighter suffix. The Page pill fills by
            // intra-page scroll; the Volume pill fills by page fraction
            // within the volume. Neutral, never green, never mid-screen.
            ReaderProgressPillsObserver(
                progress: scrollProgress,
                pageIndex: model.pageIndex,
                totalPages: model.totalPages,
                volumeNumber: ReaderProgressBars.volumePosition(selectedVolumeId: model.selectedVolumeId, volumes: model.volumes),
                volumeCount: model.volumes.count,
                palette: palette,
                onOpen: model.pages.indices.contains(model.pageIndex) && !model.pages[model.pageIndex].isPlaceholder ? { showPageJump = true } : nil
            )
            .background(GeometryReader { proxy in
                Color.clear.preference(key: ReaderProgressHeaderHeightKey.self, value: [progressLayoutID: proxy.size.height])
            })
            .padding(.top, topInset + 8)
            Spacer()
            if showReaderMenu {
                ReaderMenuStack(
                    bookmarked: positionedHadith(model).map { model.isBookmarked($0) } ?? false,
                    positionedReference: positionedHadith(model)?.referenceDisplay ?? "",
                    palette: palette,
                    orientation: orientation,
                    onContents: {
                        ReaderHapticDispatcher.trigger(.menuItemTap)
                        showReaderMenu = false
                        showIndex = true
                    },
                    onSaved: {
                        ReaderHapticDispatcher.trigger(.menuItemTap)
                        showReaderMenu = false
                        showSavedShortcut = true
                    },
                    onSettings: {
                        ReaderHapticDispatcher.trigger(.menuItemTap)
                        showReaderMenu = false
                        showSettings = true
                    },
                    onBookmark: { menuBookmark(model) },
                    onSearch: {
                        ReaderHapticDispatcher.trigger(.menuItemTap)
                        showReaderMenu = false
                        showSearch = true
                    }
                )
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            HStack {
                ReaderBottomCircles(
                    menuOpen: showReaderMenu,
                    palette: palette,
                    onClose: { model.saveCurrentProgress(); model.clearRecentPositions(); dismiss() },
                    onMenu: {
                        ReaderHapticDispatcher.trigger(.menuToggle)
                        withAnimation(chromeAnimation) { showReaderMenu.toggle() }
                    }
                )
            }
            .padding(.horizontal, 24)
            .padding(.bottom, bottomInset + 16)
        }
        .padding(.horizontal, horizontalSafeInset)
    }

    /// The menu bookmark acts on the positioned (R2 anchor) hadith: when it
    /// is already bookmarked the button removes it (the model plays the
    /// remove haptic); otherwise the placement sheet opens with a tap
    /// haptic and the model plays add/remove on choice.
    private func menuBookmark(_ model: ReaderModel) {
        guard positionedHadith(model) != nil else { return }
        if positionedHadith(model).map({ model.isBookmarked($0) }) == true,
           let hadith = positionedHadith(model) {
            model.toggleBookmark(hadith)
        } else {
            ReaderHapticDispatcher.trigger(.menuItemTap)
            // The menu closes first so its cards never ghost behind the
            // modal's dimmed backdrop.
            showReaderMenu = false
            showBookmarkPlacement = true
        }
    }

    private func positionedHadith(_ model: ReaderModel) -> ReaderHadith? {
        model.positionedHadith()
    }
}

private struct ReaderHadithModalKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

@Observable
private final class ReaderScrollProgress {
    var fraction: Double = 1
}

private struct ReaderFocusedProgressObserver: View {
    let progress: ReaderScrollProgress
    let palette: ReaderPalette
    let topInset: CGFloat
    var body: some View {
        ReaderFocusedProgressBar(fraction: progress.fraction, palette: palette, topInset: topInset)
    }
}

private struct ReaderProgressPillsObserver: View {
    let progress: ReaderScrollProgress
    let pageIndex: Int
    let totalPages: Int?
    let volumeNumber: Int?
    let volumeCount: Int
    let palette: ReaderPalette
    let onOpen: (() -> Void)?
    var body: some View {
        ReaderUnfocusedProgressPills(pageNumber: pageIndex + 1,
            pageFill: ReaderProgressBars.pagePillFillFraction(progress.fraction),
            volumeNumber: volumeNumber, volumeCount: volumeCount,
            volumeFill: ReaderProgressBars.volumePillFillFraction(pageIndex: pageIndex, totalPages: totalPages, intraPageFraction: progress.fraction),
            palette: palette, onOpen: onOpen)
    }
}

#if DEBUG
private struct ReaderProfileInput: Equatable {
    let preferences: ReaderPreferences
    let items: [ReaderHadith]
    let loadedTranslations: [String: String]
    let pageKey: String?
    let contentVersion: String?
    let pageIndex: Int
    let volumeId: String?
    let automaticGenerationEnabled: Bool
}

private struct ReaderProfileMetadata: View {
    let model: ReaderModel
    let preferences: ReaderPreferences
    @State private var snapshot = ""

    private var profileInput: ReaderProfileInput {
        let page = model.pages.indices.contains(model.pageIndex) ? model.pages[model.pageIndex] : nil
        var layoutPreferences = preferences
        layoutPreferences.updatedAt = 0
        return ReaderProfileInput(preferences: layoutPreferences, items: page?.items ?? [],
            loadedTranslations: model.translations.compactMapValues { state -> String? in
                if case .loaded(let value) = state { return value.translation }; return nil
            }, pageKey: page?.pageKey, contentVersion: page?.contentVersion,
            pageIndex: model.pageIndex, volumeId: model.selectedVolumeId,
            automaticGenerationEnabled: model.automaticTranslationEnabled())
    }

    var body: some View {
        Text(verbatim: snapshot)
            .font(.system(size: 1))
            .foregroundStyle(.clear)
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityIdentifier("reader.profile.metadata")
            .task(id: profileInput) {
                guard model.pages.indices.contains(model.pageIndex) else { return }
                let page = model.pages[model.pageIndex]
                let texts = page.items.map { hadith -> String in
                    let translation: String
                    if case .loaded(let value) = model.translations[hadith.internalId] { translation = value.translation }
                    else { translation = hadith.englishText ?? "" }
                    return hadith.providerHadithId + "\u{0}" + hadith.arabicText + "\u{0}" + translation
                }.joined(separator: "\u{0}")
                var displayPreferences = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences))) as? [String: Any] ?? [:]
                displayPreferences.removeValue(forKey: "updatedAt")
                let fields: [String: Any] = [
                    "collection": model.collectionSlug,
                    "volume": model.selectedVolumeId ?? "",
                    "pageIndex": model.pageIndex,
                    "pageKey": page.pageKey ?? "",
                    "contentVersion": page.contentVersion ?? "",
                    "hadiths": page.items.map(\.providerHadithId),
                    "textSHA256": SHA256.hash(data: Data(texts.utf8)).map { String(format: "%02x", $0) }.joined(),
                    "textBytes": texts.utf8.count,
                    "automaticGenerationEnabled": model.automaticTranslationEnabled(),
                    "preferences": displayPreferences,
                    "thermalState": ProcessInfo.processInfo.thermalState.rawValue,
                    "lowPowerMode": ProcessInfo.processInfo.isLowPowerModeEnabled,
                    "maximumFramesPerSecond": UIScreen.main.maximumFramesPerSecond,
                ]
                if let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]),
                   let value = String(data: data, encoding: .utf8) { snapshot = value }
            }
    }
}

private struct ReaderPerformanceProbe: View {
    let progress: ReaderScrollProgress
    var body: some View {
        Text("\(ReaderRenderProbe.rootEvaluations):\(progress.fraction)")
            .font(.caption2).accessibilityIdentifier("reader.performance.root").allowsHitTesting(false)
    }
}
#endif

#if DEBUG
private enum ReaderRenderProbe {
    static var rootEvaluations = 0
    static func recordRoot() { if AutomationContext.isActive { rootEvaluations += 1 } }
}
#endif

private struct ReaderChromeCircle: View {
    let image: String
    let label: String
    let palette: ReaderPalette
    let action: () -> Void

    init(_ image: String, label: String, palette: ReaderPalette, action: @escaping () -> Void) {
        self.image = image
        self.label = label
        self.palette = palette
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: image)
                .font(.title3.weight(.medium))
                .foregroundStyle(palette.textPrimary)
                .frame(width: 52, height: 52)
                .readerControlSurface(in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(label)))
    }
}

/// The two bottom circles (R6 round 3): back is a chevron-left circle, the
/// menu circle toggles the stack. Factored out so the UI fixture renders
/// the production row.
struct ReaderBottomCircles: View {
    let menuOpen: Bool
    let palette: ReaderPalette
    let onClose: () -> Void
    let onMenu: () -> Void

    var body: some View {
        HStack {
            ReaderChromeCircle("chevron.left", label: "Close reader", palette: palette, action: onClose)
                .accessibilityIdentifier("reader.close")
            Spacer()
            ReaderChromeCircle(
                menuOpen ? "xmark" : "line.3.horizontal",
                label: menuOpen ? "Close reader menu" : "Open reader menu",
                palette: palette,
                action: onMenu
            )
            .accessibilityIdentifier("reader.menu")
        }
    }
}

/// The bottom menu stack (R6 round 3, Sajda order, no excess): Contents,
/// Bookmarks & Notes, Settings, then a bottom row of Bookmark plus
/// functional Search. Anchored bottom-right like the Sajda menu — inset
/// from the leading edge at roughly the trailing two-thirds width, tighter
/// padding and heights. The bookmark button keeps default contrast when
/// active: ONLY its icon turns amber, never the whole card.
private extension ReaderOrientation {
    var controlImage: String { isLocked ? "lock.rotation" : "rotate.right" }
    var controlLabel: String { isLocked ? "Unlock orientation" : "Lock orientation" }
}

private struct ReaderMenuStack: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var textSize
    let bookmarked: Bool
    let positionedReference: String
    let palette: ReaderPalette
    var orientation: ReaderOrientation? = nil
    let onContents: () -> Void
    let onSaved: () -> Void
    let onSettings: () -> Void
    let onBookmark: () -> Void
    let onSearch: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Group {
                if textSize.isAccessibilitySize || verticalSizeClass == .compact {
                    ScrollView { menuContent }.scrollIndicators(.hidden)
                } else {
                    menuContent
                }
            }.frame(maxWidth: textSize.isAccessibilitySize ? .infinity : 280)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.menuStack")
    }

    private var menuContent: some View {
        VStack(spacing: 6) {
                menuCard(title: "Contents", subtitle: "Volumes and chapters", image: "list.bullet", action: onContents)
                    .accessibilityIdentifier("reader.menu.contents")
                menuCard(
                    title: "Bookmarks & Notes",
                    subtitle: "Your private saved reading",
                    image: "bookmark",
                    action: onSaved
                )
                .accessibilityIdentifier("reader.menu.saved")
                menuCard(title: "Settings", subtitle: "Type, appearance, and text", image: "textformat.size", action: onSettings)
                    .accessibilityIdentifier("reader.menu.settings")
                HStack(spacing: 8) {
                    menuIconButton(
                        image: bookmarked ? "bookmark.fill" : "bookmark",
                        tint: bookmarked ? Theme.bookmark : palette.textSecondary,
                        label: bookmarked ? "Remove bookmark for positioned hadith" : "Bookmark positioned hadith",
                        identifier: "reader.menu.bookmark",
                        action: onBookmark
                    )
                    if let orientation {
                        menuIconButton(
                            image: orientation.controlImage,
                            tint: orientation.isLocked ? palette.interactive : palette.textSecondary,
                            label: orientation.controlLabel,
                            identifier: "reader.menu.orientation",
                            action: orientation.toggleLock
                        )
                    }
                    menuIconButton(
                        image: "magnifyingglass",
                        tint: palette.textSecondary,
                        label: "Search",
                        identifier: "reader.menu.search",
                        action: onSearch
                    )
                }
            }
    }

    /// One equal-size icon-only menu button for the bottom row.
    private func menuIconButton(
        image: String,
        tint: Color,
        label: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: image)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: 56)
                .readerControlSurface(in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(Text(LocalizedStringKey(label)))
        .accessibilityIdentifier(identifier)
    }

    private func menuCard(title: String, subtitle: String, image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title)).font(.headline).foregroundStyle(palette.textPrimary).fixedSize(horizontal: false, vertical: true)
                    Text(LocalizedStringKey(subtitle)).font(.caption).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: image).font(.title3).foregroundStyle(palette.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .readerControlSurface(in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Progress (R6 round 3, note 6)

/// Focused: ONE thin narrow progress capsule just below the notch —
/// 88×4pt, centered, neutral. Always rendered in focused mode: the track
/// uses the secondary text color (visible on all four reader themes) and
/// the fill never collapses below a 10pt nub, so the capsule stays visible
/// even at zero scroll. Non-interactive and skipped by assistive tech.
private struct ReaderFocusedProgressBar: View {
    let fraction: Double
    let palette: ReaderPalette
    /// The full-bleed reader passes its system inset so this chrome sits
    /// below the Dynamic Island while text remains underneath it.
    var topInset: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Fixed bar size: ~1/4 of a phone width, 4pt thick.
    static let barWidth: CGFloat = 88
    static let barHeight: CGFloat = 4
    /// Minimum fill width so the capsule reads at zero scroll.
    static let minFillWidth: CGFloat = 10

    private var clampedFraction: Double { min(1, max(0, fraction)) }

    var body: some View {
        VStack {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.textSecondary.opacity(0.55))
                Capsule()
                    .fill(palette.textPrimary.opacity(0.95))
                    .frame(width: max(Self.minFillWidth, Self.barWidth * clampedFraction))
                    // The fill glides to the new fraction on a page switch
                    // (~250ms ease-out, snap under Reduce Motion) instead
                    // of jumping instantly.
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: clampedFraction)
            }
            .frame(width: Self.barWidth, height: Self.barHeight)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, topInset + 6)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .accessibilityIdentifier("reader.focusedProgress")
    }
}

/// Unfocused: TWO pills side by side (Sajda `208 page` + `11 juz` style —
/// bold number, lighter suffix). The Page pill fills by intra-page scroll;
/// the Volume pill fills by page fraction within the volume. Neutral —
/// no green, no full-width, never mid-screen. The container carries the
/// accessible position; the pills themselves stay silent.
private struct ReaderUnfocusedProgressPills: View {
    @Environment(\.locale) private var locale
    let pageNumber: Int
    /// Intra-page scroll fraction (0 top, 1 bottom) behind the Page pill.
    let pageFill: Double
    /// 1-based volume position behind the Volume pill. Nil hides it.
    let volumeNumber: Int?
    let volumeCount: Int
    /// Page fraction within the volume behind the Volume pill.
    let volumeFill: Double?
    let palette: ReaderPalette
    var onOpen: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { pills }.fixedSize(horizontal: true, vertical: false)
            VStack(spacing: 8) { pills }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.unfocusedProgress")
    }

    @ViewBuilder private var pills: some View {
        progressPill(number: pageNumber.formatted(.number.locale(locale)), suffix: AppLocalization.string("page", locale: locale), fill: pageFill,
                     label: AppLocalization.format("Page %1$@", locale: locale, pageNumber.formatted(.number.locale(locale))), identifier: "reader.jump.openPage")
        if let volumeNumber {
            progressPill(number: volumeNumber.formatted(.number.locale(locale)), suffix: AppLocalization.string("volume", locale: locale), fill: volumeFill ?? 0,
                         label: AppLocalization.format("Volume %1$@ of %2$@", locale: locale, volumeNumber.formatted(.number.locale(locale)), volumeCount.formatted(.number.locale(locale))), identifier: "reader.jump.openVolume")
        }
    }

    @ViewBuilder private func progressPill(number: String, suffix: String, fill: Double, label: String, identifier: String) -> some View {
        if let onOpen {
            Button(action: onOpen) { pillContent(number: number, suffix: suffix, fill: fill) }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
        } else {
            pillContent(number: number, suffix: suffix, fill: fill).accessibilityHidden(true)
        }
    }

    private func pillContent(number: String, suffix: String, fill: Double) -> some View {
        let clamped = min(1, max(0, fill))
        return HStack(spacing: 4) {
            Text(number).font(.caption.weight(.bold)).foregroundStyle(palette.textPrimary).fixedSize(horizontal: false, vertical: true)
            Text(suffix).font(.caption).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(minWidth: 104, minHeight: 30)
        .background(GeometryReader { proxy in
            Capsule()
                .fill(palette.textSecondary.opacity(0.35))
                .frame(width: proxy.size.width * clamped, height: proxy.size.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: clamped)
        })
        .clipShape(Capsule())
        .readerControlSurface(in: Capsule())
    }
}

// MARK: - One reader page

private struct ReaderProgressHeaderHeightKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: max)
    }
}

private struct ReaderAnchorFramesKey: PreferenceKey {
    static var defaultValue: [String: ReaderAnchorFrame] = [:]

    static func reduce(value: inout [String: ReaderAnchorFrame], nextValue: () -> [String: ReaderAnchorFrame]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

/// Scroll offset snapshot for the focused progress bar: the content height
/// and the content-top offset in the page coordinate space.
private struct ReaderScrollState: Equatable {
    let contentHeight: CGFloat
    let minY: CGFloat
}

private struct ReaderScrollStateKey: PreferenceKey {
    static var defaultValue: ReaderScrollState? = nil

    static func reduce(value: inout ReaderScrollState?, nextValue: () -> ReaderScrollState?) {
        value = nextValue() ?? value
    }
}

private final class ReaderActiveScrollProfile {
    private var interval: OSSignpostID?

    func setActive(_ active: Bool) {
        if active, interval == nil {
            interval = ReaderScrollProfile.beginAnimation("ReaderActiveScroll")
        } else if !active, let interval {
            ReaderScrollProfile.end("ReaderActiveScroll", interval)
            self.interval = nil
        }
    }
}

private struct ReaderScrollActivityModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var profile: ReaderActiveScrollProfile?
    let onActivityChanged: (Bool) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollPhaseChange { _, phase in
                onActivityChanged(phase != .idle)
                profile?.setActive(phase == .interacting || phase == .decelerating)
            }
            .onAppear {
                if ReaderScrollProfile.enabled, profile == nil { profile = ReaderActiveScrollProfile() }
            }
            .onDisappear {
                profile?.setActive(false)
                onActivityChanged(false)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    profile?.setActive(false)
                    onActivityChanged(false)
                }
            }
        } else {
            content
        }
    }
}

@MainActor
private final class ReaderLiveAnchorFrames {
    var contentFrames: [String: ReaderAnchorFrame] = [:]
    var scrollState: ReaderScrollState?
    var viewportSize: CGSize?
    weak var scrollView: UIScrollView?

    var value: [String: ReaderAnchorFrame] {
        guard let scrollState else { return [:] }
        return contentFrames.mapValues {
            ReaderAnchorFrame(minY: $0.minY + scrollState.minY, height: $0.height)
        }
    }
}

private struct ReaderScrollLocator: UIViewRepresentable {
    let onResolve: (UIScrollView) -> Void

    final class Locator: UIView {
        var onResolve: ((UIScrollView) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                var ancestor = self.superview
                while let view = ancestor {
                    if let scroll = view as? UIScrollView { self.onResolve?(scroll); return }
                    ancestor = view.superview
                }
            }
        }
    }

    func makeUIView(context: Context) -> Locator {
        let view = Locator(); view.onResolve = onResolve
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: Locator, context: Context) { view.onResolve = onResolve }
}

private struct ReaderViewportTracking: ViewModifier {
    let onChange: (ReaderScrollState) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: ReaderScrollState.self) { geometry in
                ReaderScrollState(contentHeight: geometry.contentSize.height, minY: -geometry.contentOffset.y)
            } action: { _, state in
                onChange(state)
            }
        } else {
            content
        }
    }
}

private struct ReaderCurlSurface<Backside: View>: ViewModifier {
    let turn: ReaderPageTurn?
    let page: ReaderPageTurn?
    let offset: CGFloat
    let width: CGFloat
    @ViewBuilder var backside: (@escaping () -> Void) -> Backside
    @State private var backsideReady = false

    func body(content: Content) -> some View {
        let top = (turn == .next && page == nil) || (turn == .previous && page == .previous)
        let fraction = min(1, max(0, abs(offset) / max(1, width)))
        let visible = top ? (turn == .next ? 1 - fraction : fraction) : 1
        let fromLeft = turn == .next ? offset < 0 : offset > 0
        if top {
            content
                .overlay {
                    if fraction > 0 && fraction < 1 {
                        GeometryReader { geometry in
                            let edge = fromLeft ? geometry.size.width * visible : geometry.size.width * (1 - visible)
                            let band = min(26, geometry.size.width * min(fraction, 1 - fraction) * 0.7)
                            backside { backsideReady = true }
                                .scaleEffect(x: -1, y: 1)
                                .offset(x: 2 * edge - geometry.size.width)
                                .mask(alignment: .topLeading) {
                                    Rectangle().frame(width: band).offset(x: fromLeft ? edge - band : edge)
                                }
                                .opacity(backsideReady ? 1 : 0)
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .overlay {
                    if fraction > 0 && fraction < 1 {
                        GeometryReader { geometry in
                            let edge = fromLeft ? geometry.size.width * visible : geometry.size.width * (1 - visible)
                            let band = min(26, geometry.size.width * min(fraction, 1 - fraction) * 0.7)
                            Rectangle()
                                .fill(LinearGradient(colors: fromLeft ? [.clear, .white.opacity(0.15), .black.opacity(0.32)] : [.black.opacity(0.32), .white.opacity(0.15), .clear], startPoint: .leading, endPoint: .trailing))
                                .frame(width: band)
                                .position(x: fromLeft ? edge - band / 2 : edge + band / 2, y: geometry.size.height / 2)
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .clipShape(ReaderCurlShape(visible: visible, fromLeft: fromLeft))
                .onChange(of: turn) { _, _ in backsideReady = false }
        } else {
            content
        }
    }
}

private struct ReaderCurlShape: Shape {
    var visible: CGFloat
    let fromLeft: Bool
    var animatableData: CGFloat {
        get { visible }
        set { visible = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard visible > 0 else { return Path() }
        guard visible < 1 else { return Path(rect) }
        let edge = fromLeft ? rect.width * visible : rect.width * (1 - visible)
        let curve = min(12, rect.width * min(visible, 1 - visible) * 0.1)
        var path = Path()
        if fromLeft {
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: edge, y: 0))
            path.addCurve(to: CGPoint(x: edge, y: rect.height), control1: CGPoint(x: edge - curve, y: rect.height / 3), control2: CGPoint(x: edge - curve, y: rect.height * 2 / 3))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
        } else {
            path.move(to: CGPoint(x: rect.width, y: 0))
            path.addLine(to: CGPoint(x: edge, y: 0))
            path.addCurve(to: CGPoint(x: edge, y: rect.height), control1: CGPoint(x: edge + curve, y: rect.height / 3), control2: CGPoint(x: edge + curve, y: rect.height * 2 / 3))
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        }
        path.closeSubpath()
        return path
    }
}

private struct ReaderStripPage: Identifiable {
    let id: String
    let context: ReaderModel.RenderedPageContext?
    let turn: ReaderPageTurn?
}

struct ReaderPageView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    let model: ReaderModel
    let context: ReaderModel.RenderedPageContext
    private var hadiths: [ReaderHadith] { context.payload.items }
    private var currentPageIndex: Int { context.index }
    private var verticalLanding: ReaderVerticalLandingRequest? {
        if isVisualCopy && model.isCommitted(context) { return nil }
        return isActive ? model.verticalLanding : context.landing
    }
    private var isActive: Bool { !isVisualCopy && model.isCommitted(context) }
    let arabicFontSize: Double
    let preferences: ReaderPreferences
    let topContentInset: CGFloat
    var horizontalSafeInset: CGFloat = 0
    var viewportIsResizing: () -> Bool = { false }
    let palette: ReaderPalette
    let onTurn: (ReaderPageTurn) -> Void
    /// Direct page tap only. Buttons and long-press context actions keep
    /// their own gestures; vertical scrolls and horizontal paging do not
    /// invoke this closure.
    let onTap: () -> Void
    let onShowPaywall: () -> Void
    var edgeTapsTurnPage = false
    /// When set, the page reports its vertical scroll fraction (0 top, 1
    /// bottom) for the focused progress bar. Only the centered strip page
    /// passes this; neighbor slots stay silent.
    var onScrollFraction: ((Double) -> Void)? = nil
    var onViewportSnapshot: ((ReaderViewportSnapshot) -> Void)? = nil
    var isVisualCopy = false
    var visualSnapshot: ReaderViewportSnapshot? = nil
    var onVisualReady: (() -> Void)? = nil

    @State private var initialLanding: ReaderVerticalLandingRequest?
    @State private var initializedLanding = false
#if DEBUG
    @State private var debugViewport = ""
    @State private var debugContinueViewport = ""
#endif
    @State private var appliedLandingToken: Int?
    @State private var appliedLandingLayout: ReaderViewportLayout?
    @State private var viewportMotionID = UUID()
    @State private var liveAnchorFrames = ReaderLiveAnchorFrames()
    @State private var inspectedEntry = false
    @State private var chapterOpenings: Set<Int> = []

    private func chapterAnchor(_ hadith: ReaderHadith) -> some View {
        GeometryReader { geometry in
            let frame: CGRect = geometry.frame(in: .named("reader.content"))
            Color.clear.preference(key: ReaderAnchorFramesKey.self,
                value: ["chapter." + hadith.internalId: ReaderAnchorFrame(minY: frame.minY, height: frame.height)])
        }
    }

    /// The selected volume backing this page, for the volume-start header.
    private var selectedVolume: OutlineVolume? { context.volume }

    private var volumeCornerText: String? {
        let title = localizedVolumeCornerTitle(context.volume.title, preferences: preferences, locale: locale)
        if let range = context.range {
            return range.first == range.last ? "\(title): \(range.first)" : "\(title): \(range.first)–\(range.last)"
        }
        return title
    }

    /// Fixed header slot (round 7): the corner label (other pages) or the
    /// volume-start header (first page) reserves its space synchronously,
    /// so the page appears with its header already laid out — zero layout
    /// shift when the text arrives. Placeholders use the same fonts but
    /// carry no identifiers, so element queries only ever match real
    /// content (the corner never exists on page 0 and vice versa).
    @ViewBuilder
    private var headerSlot: some View {
        if ReaderVolumeHeader.showsHeader(pageIndex: currentPageIndex) {
            if let volume = selectedVolume {
                ReaderVolumeHeaderView(
                    volume: volume,
                    palette: palette,
                    arabicVisible: preferences.arabicVisible,
                    translationVisible: preferences.translationVisible,
                    volumeNumber: context.volumeNumber,
                    typeScale: preferences.headingTypeScale
                )
            } else {
                ReaderVolumeHeaderPlaceholder(typeScale: preferences.headingTypeScale)
            }
        } else {
            ReaderVolumeCornerLabel(text: volumeCornerText, palette: palette, typeScale: preferences.headingTypeScale)
        }
    }

    /// One hadith row with its scroll-anchor tracking. Factored out so the
    /// chapter group (header + first hadith) and plain hadiths share it.
    private func hadithRow(_ hadith: ReaderHadith) -> some View {
        HadithBlock(
            model: model,
            hadith: hadith,
            translationState: model.translations[hadith.internalId],
            language: model.language,
            arabicFontSize: arabicFontSize,
            preferences: preferences,
            palette: palette,
            onRetry: { model.retryTranslation(for: hadith) },
            onShowPaywall: onShowPaywall,
            isActivePage: isActive
        )
        .id(hadith.internalId)
        .background(GeometryReader { geometry in
            let frame = geometry.frame(in: .named("reader.content"))
            Color.clear.preference(
                key: ReaderAnchorFramesKey.self,
                value: [
                    hadith.internalId: ReaderAnchorFrame(
                        minY: frame.minY,
                        height: frame.height
                    ),
                ]
            )
        })
    }

    private func framesInReadingArea(_ frames: [String: ReaderAnchorFrame]) -> [String: ReaderAnchorFrame] {
        frames.mapValues { ReaderAnchorFrame(minY: $0.minY - topContentInset, height: $0.height) }
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                let renderedTexts = hadiths.flatMap { hadith -> [String] in
                    let translation: [String]
                    switch model.translations[hadith.internalId] {
                    case .loaded(let value): translation = ["loaded", value.translation] + value.glossaryNotes
                    case .loading: translation = ["loading"]
                    case .failed(let failure): translation = ["failed", String(describing: failure)]
                    case .none: translation = ["idle"]
                    }
                    return [hadith.arabicText, hadith.englishText ?? "",
                        hadith.narrator ?? "", hadith.narratorAr ?? "", hadith.chapterName ?? "", hadith.referenceDisplay,
                        String(describing: model.translationAllowances[hadith.internalId])] + translation
                }
                let layout = ReaderViewportLayout(projection: preferences.layoutProjection + "|\(topContentInset)|\(horizontalSafeInset)|\(dynamicTypeSize)|\(locale.identifier)|\(preferences.uiLocale)",
                    width: viewport.size.width, height: viewport.size.height,
                    texts: renderedTexts + [selectedVolume?.title ?? "", selectedVolume?.firstChapterTitle ?? ""])
                let handleFrames: ([String: ReaderAnchorFrame]) -> Void = { frames in
                    guard initializedLanding, !viewportIsResizing() else { return }
                    let previousSize = liveAnchorFrames.viewportSize
                    liveAnchorFrames.viewportSize = viewport.size
                    if isActive, let previousSize, previousSize != viewport.size,
                       model.restorePositionAfterViewportResize() { return }
                    let interval = ReaderScrollProfile.begin("ReaderAnchorGeometry")
                    defer { ReaderScrollProfile.end("ReaderAnchorGeometry", interval) }
                    if isVisualCopy, let snapshot = visualSnapshot, snapshot.layout == layout,
                       !frames.isEmpty, let scroll = liveAnchorFrames.scrollView,
                       scroll.contentSize.height > 0, liveAnchorFrames.scrollState != nil {
                        if abs(scroll.contentOffset.y - snapshot.offsetY) > 0.5 {
                            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: snapshot.offsetY), animated: false)
                        }
                        DispatchQueue.main.async { onVisualReady?() }
                    } else if isVisualCopy, visualSnapshot == nil, !model.isCommitted(context), !frames.isEmpty {
                        DispatchQueue.main.async { onVisualReady?() }
                    }
                    let readingHeight = max(1, viewport.size.height - topContentInset)
                    let readingFrames = framesInReadingArea(frames)
                    let activePage = ReaderVerticalLandingPage(
                        volumeId: context.volume.volumeId,
                        pageIndex: currentPageIndex
                    )
                    let candidate = verticalLanding ?? initialLanding
                    let landingRequest = candidate.flatMap {
                        $0.sessionGeneration == nil || $0.sessionGeneration == model.recentSessionGeneration ? $0 : nil
                    }
                    if let landing = landingRequest,
                       landing.page == activePage,
                       appliedLandingToken != landing.id || appliedLandingLayout != layout {
                        if let snapshot = landing.viewport, snapshot.layout == layout {
                            guard !frames.isEmpty, let scroll = liveAnchorFrames.scrollView,
                                  scroll.contentSize.height > 0, liveAnchorFrames.scrollState != nil else { return }
                            appliedLandingToken = landing.id
                            appliedLandingLayout = layout
                            initialLanding = nil
                            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: snapshot.offsetY), animated: false)
                            if isActive {
                                DispatchQueue.main.async { if isActive { model.acknowledgeVerticalLanding(landing) } }
                            }
                            return
                        }
                        switch landing.landing {
                        case .header:
                            appliedLandingToken = landing.id
                            appliedLandingLayout = layout
                            initialLanding = nil
                            proxy.scrollTo("reader.page.top.\(currentPageIndex)", anchor: .top)
                            DispatchQueue.main.async {
                                guard isActive else { return }
                                model.acknowledgeVerticalLanding(landing)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                    guard isActive else { return }
                                    model.observeVisibleContent(hadiths: hadiths, frames: framesInReadingArea(liveAnchorFrames.value), viewport: readingHeight)
                                    if !inspectedEntry { inspectedEntry = true
                                        model.inspectInitialTarget(hadiths: hadiths, frames: framesInReadingArea(liveAnchorFrames.value), viewport: readingHeight)
                                    }
                                }
                            }
                            return
                        case .semantic(let providerHadithId, let normalizedOffset):
                            guard let targetIndex = hadiths.firstIndex(where: { $0.providerHadithId == providerHadithId }),
                                  let frame = frames[hadiths[targetIndex].internalId],
                                  let scroll = liveAnchorFrames.scrollView,
                                  scroll.contentSize.height > 0, liveAnchorFrames.scrollState != nil
                            else { return }
                            let target = hadiths[targetIndex]
                            appliedLandingToken = landing.id
                            appliedLandingLayout = layout
                            initialLanding = nil
                            if normalizedOffset == 0, chapterOpenings.contains(targetIndex) {
                                proxy.scrollTo("reader.chapter.\(target.internalId)", anchor: .top)
                            } else {
                                let targetY = topContentInset - CGFloat(normalizedOffset) * frame.height
                                let offset = scroll.contentOffset.y + frame.minY - targetY
                                let minimum = -scroll.adjustedContentInset.top
                                let maximum = max(minimum, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
                                scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x,
                                    y: min(maximum, max(minimum, offset))), animated: false)
                            }
                            DispatchQueue.main.async {
                                guard isActive else { return }
                                model.acknowledgeVerticalLanding(landing)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                    guard isActive else { return }
                                    model.observeVisibleContent(hadiths: hadiths, frames: framesInReadingArea(liveAnchorFrames.value), viewport: readingHeight)
                                    if !inspectedEntry { inspectedEntry = true
                                        model.inspectInitialTarget(hadiths: hadiths, frames: framesInReadingArea(liveAnchorFrames.value), viewport: readingHeight)
                                    }
                                }
                            }
                            return
                        }
                    }

                    guard isActive else { return }
                    if let landing = landingRequest, appliedLandingToken == landing.id {
                        DispatchQueue.main.async { if isActive { model.acknowledgeVerticalLanding(landing) } }
                        return
                    }
                    if isActive {
                        model.observeVisibleContent(hadiths: hadiths, frames: readingFrames, viewport: readingHeight)
                    }
                    let indexed = hadiths.enumerated().compactMap { index, hadith in
                        readingFrames[hadith.internalId].map { (index, $0) }
                    }
                    guard let leading = indexed.first(where: { $0.1.minY + $0.1.height > 0 }) ?? indexed.first else { return }
#if DEBUG
                    if ProcessInfo.processInfo.environment["PAGING_RECENT"] == "1" {
                        let diagnostic = "\(leading.1.minY)|\(leading.1.height)"
                        if diagnostic != debugViewport { DispatchQueue.main.async { debugViewport = diagnostic } }
                    }
                    if ProcessInfo.processInfo.environment["PAGING_CONTINUE"] == "1" {
                        let diagnostic = "\(hadiths[leading.0].providerHadithId)|\(leading.1.minY)|\(leading.1.height)|\(readingHeight)|\(topContentInset)"
                        if diagnostic != debugContinueViewport { DispatchQueue.main.async { debugContinueViewport = diagnostic } }
                    }
#endif
                    if let scroll = liveAnchorFrames.scrollView, let onViewportSnapshot {
                        let snapshot = ReaderViewportSnapshot(layout: layout, offsetY: scroll.contentOffset.y)
                        DispatchQueue.main.async { onViewportSnapshot(snapshot) }
                    }
                    model.captureStableScroll(
                        hadiths: hadiths,
                        leadingIndex: leading.0,
                        rawPageOffset: max(0, -leading.1.minY),
                        normalizedOffset: max(0, -leading.1.minY) / max(1, leading.1.height),
                        atHeader: liveAnchorFrames.scrollState.map { topContentInset - $0.minY <= 1 } ?? false,
                        viewport: liveAnchorFrames.scrollView.map { ReaderViewportSnapshot(layout: layout, offsetY: $0.contentOffset.y) }
                    )

                }
                let handleScrollState: (ReaderScrollState) -> Void = { state in
                    liveAnchorFrames.scrollState = state
                    handleFrames(liveAnchorFrames.value)
                    guard isActive, let onScrollFraction else { return }
                    let scrolled = max(0, topContentInset - state.minY)
                    let raw = ReaderProgressBars.scrollFraction(
                        contentHeight: state.contentHeight,
                        viewportHeight: max(1, viewport.size.height - topContentInset),
                        scrolled: scrolled
                    )
                    onScrollFraction((raw * 200).rounded() / 200)
                }
                ScrollView {
                    if hadiths.isEmpty {
                        ArticleLoadingView(title: "Loading page")
                            .accessibilityIdentifier("reader.pageLoading")
                    } else {
                        // Slice A (R6): whitespace separates hadiths — no divider
                        // hairlines. The corner label yields to the volume
                        // header on the volume's first page. Rhythm: 28pt
                        // between hadiths, generous space above chapter
                        // lines (28 + 12 top padding), tight 12pt from a
                        // chapter line to its first hadith.
                        VStack(spacing: 28) {
                            headerSlot.id("reader.page.top.\(currentPageIndex)")
                            ForEach(Array(hadiths.enumerated()), id: \.element.internalId) { index, hadith in
                                if chapterOpenings.contains(index) {
                                    VStack(spacing: 12) {
                                        ReaderChapterHeader(
                                            title: ReaderChapterLine.displayTitle(
                                                title: hadith.chapterName ?? "",
                                                arabicTitle: ReaderChapterLine.arabicTitle(
                                                    forChapterId: hadith.chapterId,
                                                    in: model.volumes,
                                                    volumeId: context.volume.volumeId
                                                ),
                                                arabicVisible: preferences.arabicVisible,
                                                translationVisible: preferences.translationVisible
                                            ),
                                            arabicTitle: ReaderChapterLine.arabicTitle(
                                                forChapterId: hadith.chapterId,
                                                in: model.volumes,
                                                volumeId: context.volume.volumeId
                                            ),
                                            arabicVisible: preferences.arabicVisible,
                                            palette: palette,
                                            typeScale: preferences.headingTypeScale,
                                            arabicTypeScale: preferences.arabicTypeScale
                                        )
                                        hadithRow(hadith)
                                    }
                                    .background(chapterAnchor(hadith))
                                    .id("reader.chapter.\(hadith.internalId)")
                                    .padding(.top, 12)
                                } else {
                                    hadithRow(hadith)
                                }
                            }

                            ReaderVolumePills(
                                policy: ReaderPagingPolicy(preferences: preferences),
                                state: ReaderPagePills.state(pageIndex: context.index,
                                    hasPreviousPage: context.index > 0,
                                    hasNextPage: context.index + 1 < context.payload.totalPages,
                                    atLoadedPage: true, volumes: model.volumes,
                                    selectedVolumeId: context.volume.volumeId),
                                palette: palette,
                                onFollow: { model.followPill($0) },
                                arabicVisible: preferences.arabicVisible,
                                translationVisible: preferences.translationVisible
                            )
                            .padding(.top, 8)
                        }
                        .padding(.horizontal, 22 + horizontalSafeInset)
                        .padding(.top, 20)
                        .padding(.bottom, 80)
                        .coordinateSpace(name: "reader.content")
                        .background(ReaderScrollLocator {
                            liveAnchorFrames.scrollView = $0
                            handleFrames(liveAnchorFrames.value)
                        })
                        .background {
                            if #unavailable(iOS 18) {
                                GeometryReader { content in
                                    Color.clear.preference(
                                        key: ReaderScrollStateKey.self,
                                        value: ReaderScrollState(
                                            contentHeight: content.size.height,
                                            minY: content.frame(in: .named("reader.page")).minY
                                        )
                                    )
                                }
                            }
                        }
                    }
                }
                .contentMargins(.top, topContentInset, for: .scrollContent)
                .scrollIndicators(.hidden)
                .coordinateSpace(name: "reader.page")
                .modifier(ReaderViewportTracking(onChange: handleScrollState))
                .onPreferenceChange(ReaderScrollStateKey.self) { state in
                    if let state { handleScrollState(state) }
                }
                .onPreferenceChange(ReaderAnchorFramesKey.self) { frames in
                    liveAnchorFrames.contentFrames = frames
                    handleFrames(liveAnchorFrames.value)
                }
                .onAppear {
                    if !initializedLanding {
                        initialLanding = isVisualCopy && model.isCommitted(context) ? nil :
                            isActive ? (model.recentLandingForPage(currentPageIndex) ?? context.landing) : context.landing
                        initializedLanding = true
                    }
                    handleFrames(liveAnchorFrames.value)
                }
                .onChange(of: model.recentSessionGeneration) { _, _ in
                    initialLanding = nil
                    handleFrames(liveAnchorFrames.value)
                }
                .onChange(of: verticalLanding?.id) { _, _ in handleFrames(liveAnchorFrames.value) }
                .onChange(of: visualSnapshot) { _, _ in handleFrames(liveAnchorFrames.value) }
                .onChange(of: isActive) { _, _ in handleFrames(liveAnchorFrames.value) }
                .onChange(of: layout) { _, _ in
                    DispatchQueue.main.async { handleFrames(liveAnchorFrames.value) }
                }
                .modifier(ReaderScrollActivityModifier(onActivityChanged: { active in
                    guard isActive else { return }
                    model.setViewportActive(active, id: viewportMotionID)
                }))

            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { point in
                let edge = point.x <= viewport.size.width * 0.12 || point.x >= viewport.size.width * 0.88
                let verticalRange = point.y >= viewport.size.height * 0.15 && point.y <= viewport.size.height * 0.85
                if !edgeTapsTurnPage || !edge || !verticalRange { onTap() }
            }
        }
        .onAppear { chapterOpenings = ReaderChapterBoundaries.openingIndices(in: hadiths) }
        .onChange(of: hadiths) { _, updated in
            chapterOpenings = ReaderChapterBoundaries.openingIndices(in: updated)
        }
        .accessibilityIdentifier("reader.page")
#if DEBUG
        .overlay(alignment: .bottomLeading) {
            if ProcessInfo.processInfo.environment["PAGING_RECENT"] == "1", isActive {
                Text(debugViewport).font(.caption2).accessibilityIdentifier("paging.viewport").allowsHitTesting(false)
            }
            if ProcessInfo.processInfo.environment["PAGING_CONTINUE"] == "1", isActive {
                Text(debugContinueViewport).font(.caption2).accessibilityIdentifier("paging.continueViewport").allowsHitTesting(false)
            }
        }
#endif
    }
}

private extension ReaderPreferences {
    var arabicTypeScale: Double { arabicFontSize / ReaderPreferences().arabicFontSize }
    var translationTypeScale: Double { translationFontSize / ReaderPreferences().translationFontSize }
    var headingTypeScale: Double { translationVisible ? translationTypeScale : arabicTypeScale }
}

/// Page-top corner label (R6 slice A): the localized volume title at the
/// leading top corner, quiet secondary style, with the `: first–last`
/// hadith-number range appended only when the volume is fully cached and
/// the range is computable (`ReaderVolumeRange`).
private struct ReaderVolumeCornerLabel: View {
    @ScaledMetric(relativeTo: .caption2) private var captionSize = 11.0
    let text: String?
    let palette: ReaderPalette
    var typeScale = 1.0

    var body: some View {
        Text(text ?? " ")
            .font(.system(size: captionSize * typeScale, weight: .medium))
            // Single line always: appending the `: first–last` range once
            // the volume is fully cached must not change the slot height.
            .lineLimit(1)
            .foregroundStyle(palette.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(text == nil)
            .accessibilityIdentifier("reader.volumeCorner")
    }
}

/// Volume-start header (R6 slice A): the ACTUAL volume name as the big
/// centered title (`firstChapterTitle`, else the first source-provided
/// chapter title, else the outline title) with a small quiet "Volume N"
/// eyebrow above it and the localized count line beneath. First page of a
/// volume only; the corner label yields to it there. The eyebrow is hidden
/// from assistive tech so the header label keeps its stable
/// "<title>, <count> hadiths" shape.
private struct ReaderVolumeHeaderView: View {
    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .caption2) private var eyebrowSize = 11.0
    @ScaledMetric(relativeTo: .title2) private var titleSize = 22.0
    @ScaledMetric(relativeTo: .footnote) private var countSize = 13.0
    let volume: OutlineVolume
    let palette: ReaderPalette
    var arabicVisible: Bool = true
    var translationVisible: Bool = true
    /// 1-based position in outline order for the quiet eyebrow. Nil hides it.
    var volumeNumber: Int? = nil
    var typeScale = 1.0

    private var prefs: ReaderPreferences {
        var preferences = ReaderPreferences()
        preferences.arabicVisible = arabicVisible
        preferences.translationVisible = translationVisible
        return preferences
    }

    private var title: String {
        localizedVolumeTitle(
            ReaderVolumeHeaderTitle.actualTitle(
                volume: volume,
                arabicVisible: arabicVisible,
                translationVisible: translationVisible
            ),
            preferences: prefs, locale: locale
        )
    }

    var body: some View {
        VStack(spacing: 6) {
            if let volumeNumber {
                Text(AppLocalization.format("Volume %lld", locale: locale, volumeNumber))
                    .font(.system(size: eyebrowSize * typeScale, weight: .semibold))
                    .foregroundStyle(palette.textSecondary.opacity(0.8))
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.system(size: titleSize * typeScale, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
            Text(AppLocalization.format("%lld hadiths", locale: locale, volume.hadithCount))
                .font(.system(size: countSize * typeScale))
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(title), \(AppLocalization.format("%lld hadiths", locale: locale, volume.hadithCount))"))
        .accessibilityIdentifier("reader.volumeHeader")
    }
}

/// Identifier-free stand-in with the exact font stack of
/// ReaderVolumeHeaderView, so the first-page slot keeps its height before
/// the volume arrives. Hidden from assistive tech and element queries.
private struct ReaderVolumeHeaderPlaceholder: View {
    @ScaledMetric(relativeTo: .caption2) private var eyebrowSize = 11.0
    @ScaledMetric(relativeTo: .title2) private var titleSize = 22.0
    @ScaledMetric(relativeTo: .footnote) private var countSize = 13.0
    let typeScale: Double

    var body: some View {
        VStack(spacing: 6) {
            Text(verbatim: " ")
                .font(.system(size: eyebrowSize * typeScale, weight: .semibold))
            Text(verbatim: " ")
                .font(.system(size: titleSize * typeScale, weight: .semibold))
            Text(verbatim: " ")
                .font(.system(size: countSize * typeScale))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .accessibilityHidden(true)
    }
}

/// Volume titles follow the visible layers (R6 round 3): Arabic-only mode
/// renders the localized volume name (`Volume %lld`) instead of the
/// backend English title; every other mode keeps the outline title.
func localizedVolumeTitle(_ title: String, preferences: ReaderPreferences, locale: Locale) -> String {
    ReaderVolumeTitle.displayTitle(
        title: title,
        arabicVisible: preferences.arabicVisible,
        translationVisible: preferences.translationVisible
    ) { number in
        AppLocalization.format("Volume %lld", locale: locale, number)
    }
}

func localizedVolumeCornerTitle(_ title: String, preferences: ReaderPreferences, locale: Locale) -> String {
    let cornerLocale = preferences.translationVisible ? Locale(identifier: preferences.translationLocale) : locale
    return ReaderVolumeTitle.cornerTitle(title) { number in
        AppLocalization.format("Volume %lld", locale: cornerLocale, number)
    }
}

/// The quiet, name-only chapter line (R6 slice A). Never the word
/// "Chapter", never invented: rendered only for source-provided chapter
/// transitions. Near-body size in the primary text color; the Arabic
/// title stays a smaller secondary second line only when it differs.
/// Generous space above (from the page spacing plus its own top padding),
/// tight gap to the first hadith below (from the chapter group's spacing).
private struct ReaderChapterHeader: View {
    @ScaledMetric(relativeTo: .callout) private var titleSize = 16.0
    @ScaledMetric(relativeTo: .caption) private var subtitleSize = 12.0
    let title: String
    let arabicTitle: String?
    let arabicVisible: Bool
    let palette: ReaderPalette
    var typeScale = 1.0
    var arabicTypeScale = 1.0

    var body: some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: titleSize * typeScale, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle = ReaderChapterLine.arabicSubtitle(
                title: title,
                arabicTitle: arabicTitle,
                arabicVisible: arabicVisible
            ) {
                Text(subtitle)
                    .font(.system(size: subtitleSize * arabicTypeScale))
                    .foregroundStyle(palette.textSecondary.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .environment(\.layoutDirection, .rightToLeft)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("reader.chapterHeader")
    }

    private var accessibilityText: String {
        if let subtitle = ReaderChapterLine.arabicSubtitle(
            title: title,
            arabicTitle: arabicTitle,
            arabicVisible: arabicVisible
        ) {
            return "\(title), \(subtitle)"
        }
        return title
    }
}

/// End-of-page navigation (R6 round 2): TWO bottom pills in the Sajda
/// `209 Page` style — LEFT is the previous page (`‹ Page 4`), RIGHT is the
/// next page (`Page 6 ›`). Each pill carries one snug internal chevron
/// pointing the logical way with a 44pt target. The stack keeps the
/// ambient layout direction, so in RTL the previous pill sits on the
/// right with mirrored chevrons while the labels stay logical. At a
/// volume edge the outward pill names the neighboring volume's full
/// title and jumps across; the absolute ends show no outward pill.
struct ReaderVolumePills: View {
    @Environment(\.locale) private var locale
    let policy: ReaderPagingPolicy
    let state: ReaderPagePills.State
    let palette: ReaderPalette
    let onFollow: (ReaderPagePills.Pill) -> Void
    /// Visible layers for the neighbor-volume titles: Arabic-only mode
    /// renders the localized volume name. Defaults keep the outline title.
    var arabicVisible: Bool = true
    var translationVisible: Bool = true

    var body: some View {
        HStack(spacing: 12) {
            if let previous = state.previous {
                pagePill(previous)
            } else {
                // Keeps the next pill pinned to the trailing edge when the
                // previous pill is absent at the absolute start.
                Color.clear.frame(maxWidth: .infinity)
            }
            if let next = state.next {
                pagePill(next)
            } else {
                Color.clear.frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.pagePills")
        .environment(
            \.layoutDirection,
            policy.pageDirection == .rtl ? .rightToLeft : .leftToRight
        )
    }

    private func pagePill(_ pill: ReaderPagePills.Pill) -> some View {
        let turn = pill.turn
        let label: String
        switch pill.target {
        case .page(let index):
            label = AppLocalization.format("Page %1$@", locale: locale, (index + 1).formatted(.number.locale(locale)))
        case .volumeFirst, .volumeLast:
            label = localizedVolumeTitle(pill.label, preferences: pillPreferences, locale: locale)
        }
        return Button {
            onFollow(pill)
        } label: {
            HStack(spacing: 2) {
                if turn == .previous {
                    chevron(turn)
                }
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                if turn == .next {
                    chevron(turn)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .readerControlSurface(in: Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, minHeight: 48)
        .accessibilityLabel(Text(verbatim: AppLocalization.format(
            turn == .previous ? "Previous page, %1$@" : "Next page, %1$@", locale: locale, label
        )))
        .accessibilityIdentifier(
            turn == .previous ? "reader.previousPage" : "reader.nextPage"
        )
    }

    private var pillPreferences: ReaderPreferences {
        var preferences = ReaderPreferences()
        preferences.arabicVisible = arabicVisible
        preferences.translationVisible = translationVisible
        return preferences
    }

    private func chevron(_ turn: ReaderPageTurn) -> some View {
        Image(systemName: ReaderPagePills.chevronImage(for: turn, pageDirection: policy.pageDirection))
            .font(.caption.weight(.semibold))
            .foregroundStyle(palette.textSecondary)
            .frame(width: 24, height: 44)
    }
}

// MARK: - One hadith

struct ReaderArabicText: View {
    let text: String
    let size: Double
    let font: ArabicFont
    let color: Color
    var spacing = 0
    var margin = 0
    var justified = false
    var wordSpacing = 0
    @ScaledMetric(relativeTo: .body) private var textScale = 1.0

    var body: some View {
        Group {
            if justified {
                ReaderJustifiedText(text: text, font: .arabic(font), size: size * textScale, bold: false, lineSpacing: size * 0.75 * (1 + Double(spacing) / 100), tracking: 0, wordSpacing: wordSpacing, color: color, rightToLeft: true)
            } else {
                readerWordSpacedText(text, tracking: 0, wordSpacing: wordSpacing)
            }
        }
            .font(Theme.arabic(size, font))
            .lineSpacing(size * 0.75 * (1 + Double(spacing) / 100))
            .multilineTextAlignment(.leading)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, CGFloat(margin))
            .environment(\.layoutDirection, .rightToLeft)
            .accessibilityIdentifier("reader.arabic")
    }
}

private struct HadithBlock: View {
    let model: ReaderModel
    let hadith: ReaderHadith
    let translationState: ReaderModel.TranslationState?
    let language: String
    let arabicFontSize: Double
    let preferences: ReaderPreferences
    let palette: ReaderPalette
    let onRetry: () -> Void
    let onShowPaywall: () -> Void
    var isActivePage = true

    @Environment(\.accessibilityReduceMotion) private var reduceFeedbackMotion
    @ScaledMetric(relativeTo: .caption) private var narratorSize = 12.0
    @State private var pendingInk = false
    @State private var expiredRetryAt: Double?
    @State private var isEditingNote = false
    @State private var isSharing = false
    @State private var isSubmittingTranslation = false
    @State private var reportedTranslation: ReaderTranslation?
    @State private var showingSource = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.locale) private var locale
    @State private var pendingSavedRemoval: String?
    @Environment(\.presentSavedUndo) private var presentSavedUndo
    @State private var undoNotice: SavedUndoNotice?

    /// Round-2 narrator placement for these preferences: above the Arabic
    /// block in Arabic-only mode, beside the translation otherwise.
    private var narratorPlacement: ReaderNarratorPlacement {
        ReaderNarratorPlacement.placement(
            arabicVisible: preferences.arabicVisible,
            translationVisible: preferences.translationVisible
        )
    }

    /// The narrator line in every visibility mode. Arabic-only mode shows
    /// the provider Arabic narrator (`narratorAr`), RTL-aligned between the
    /// header and the Arabic block, and hides when it is absent. Mixed and
    /// translation-only modes keep the English narrator line beside the
    /// translation.
    @ViewBuilder
    private func narratorView(arabicAligned: Bool) -> some View {
        if let line = ReaderNarratorLine.text(
            narrator: hadith.narrator,
            narratorAr: hadith.narratorAr,
            arabicVisible: preferences.arabicVisible,
            translationVisible: preferences.translationVisible
        ) {
            Text(line)
                .font(.system(size: narratorSize * (arabicAligned ? preferences.arabicTypeScale : preferences.translationTypeScale)))
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(arabicAligned ? .trailing : .leading)
                .frame(
                    maxWidth: .infinity,
                    alignment: arabicAligned ? .trailing : .leading
                )
                .environment(
                    \.layoutDirection,
                    arabicAligned || LocaleFallback.isRTL(preferences.translationLocale)
                        ? .rightToLeft : .leftToRight
                )
                .accessibilityIdentifier("reader.narrator")
        }
    }

    var body: some View {
        // Slice A (R6) with the round-2 narrator correction: a quiet block.
        // One header per hadith at the top — the grade dot, the bracketed
        // `[Collection – n]` label, and the saved-state mini markers —
        // tappable for the source sheet. The narrator shows in every mode:
        // in Arabic-only mode it sits between the header and the Arabic
        // block, aligned to the Arabic direction; otherwise it keeps its
        // leading-edge line beside the translation. There is no bottom
        // label, no bare-number marker, no overflow button, and no
        // dividers.
        VStack(alignment: .leading, spacing: 14) {
            headerRow

            if narratorPlacement == .aboveArabic {
                narratorView(arabicAligned: true)
            }

            if preferences.arabicVisible {
                ReaderArabicText(text: hadith.arabicText, size: arabicFontSize, font: preferences.arabicFont, color: palette.textPrimary, spacing: preferences.localTypography.arabicSpacing, margin: preferences.localTypography.arabicMargin, justified: preferences.localTypography.arabicJustified, wordSpacing: preferences.localTypography.arabicWordSpacing)
            }

            if narratorPlacement == .belowArabic {
                narratorView(arabicAligned: false)
            }

            if preferences.translationVisible {
                VStack(alignment: .leading, spacing: 8) {
                    translationSection

                }
                .environment(
                    \.layoutDirection,
                    LocaleFallback.isRTL(preferences.translationLocale) ? .rightToLeft : .leftToRight
                )
            }
        }
        // R5 context menu unchanged: the only sighted path to actions is
        // long-press. VoiceOver custom actions on the header are the
        // screen-reader equivalent (see headerRow).
        .contextMenu {
            Text(hadith.referenceDisplay)
            hadithMenuContents
        }
        // The open tick fires only when the menu actually presents (after
        // the 0.5s hold): a touch-down that becomes a swipe or scroll must
        // never tick.
        .onLongPressGesture(minimumDuration: 0.5) {
            environment.readerExperience.dismissActionHint()
            ReaderHapticDispatcher.trigger(.contextMenuOpen)
        }
        .overlay(alignment: .bottom) { if presentSavedUndo == nil, let undoNotice { SavedUndoBanner(notice: undoNotice, onExpire: { self.undoNotice = nil }) } }
        .confirmationDialog("Remove saved item?", isPresented: Binding(get: { pendingSavedRemoval != nil }, set: { if !$0 { pendingSavedRemoval = nil } })) {
            Button("Remove", role: .destructive) { performPendingRemoval(disableFutureConfirmation: false) }
            Button("Remove and don't ask again", role: .destructive) { performPendingRemoval(disableFutureConfirmation: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can undo this action for five seconds from the message at the bottom.")
        }
        .preference(key: ReaderHadithModalKey.self, value: showingSource || isEditingNote
            || isSharing || pendingSavedRemoval != nil || isSubmittingTranslation || reportedTranslation != nil)
        .sheet(isPresented: $showingSource) {
            HadithSourceSheet(hadith: hadith, translation: activeTranslation)
                .environment(\.readerPalette, palette)
                .environment(\.readerTheme, preferences.theme)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $isEditingNote) {
            NoteEditorSheet(
                initialContent: model.noteContent(for: hadith),
                initialScope: model.libraryActionScope,
                isScopeCurrent: model.isLibraryActionCurrent,
                onSave: { content in
                    let saved = model.saveNote(hadith, content: content)
                    if saved { isEditingNote = false }
                    return saved
                }
            )
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $isSubmittingTranslation) {
            TranslationSubmissionSheet(
                model: model,
                hadith: hadith,
                existingTranslation: activeTranslation,
                initialContent: displayedTranslation ?? ""
            )
            .presentationDetents([.large])
        }
        .sheet(item: $reportedTranslation) { translation in
            TranslationReportSheet(
                model: model,
                translation: translation,
                referenceDisplay: hadith.referenceDisplay
            )
            .presentationDetents([.medium])
        }
    }

    /// One header per hadith at the top: the grade dot, the bracketed
    /// `[Collection – n]` label, and the saved-state mini markers (amber
    /// bookmark when bookmarked, pink heart when favorited, green note when
    /// a note exists). Tapping opens the source sheet; copy/share payloads
    /// keep the full source line unchanged (`ReaderShare`). The markers are
    /// non-interactive indicators — actions remain the long-press context
    /// menu, the VoiceOver custom actions below, and the bottom menu.
    ///
    /// The seven R5 actions live here as VoiceOver custom actions: the
    /// screen-reader equivalent of the long-press menu. Share presents the
    /// system share sheet programmatically with the same canonical URL the
    /// menu's ShareLink carries.
    private var headerRow: some View {
        let kind = ReaderGradeKind(normalizedGrade: hadith.authenticity.normalizedGrade)
        let bookmarked = model.isBookmarked(hadith)
        let favorited = model.isFavorite(hadith)
        let hasNote = model.noteContent(for: hadith) != nil
        return HStack(spacing: 7) {
            Button {
                showingSource = true
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(ReaderGradeDot.color(for: kind, palette: palette))
                        .frame(width: 8, height: 8)
                    Text(ReaderSourceLabel.headerText(for: hadith))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("reader.hadithLabel")
            .accessibilityLabel("\(ReaderSourceLabel.text(for: hadith)), \(AppLocalization.string(kind.accessibilityName, locale: locale))")
            .accessibilityHint("Shows source details")
            .accessibilityAction(named: Text(LocalizedStringKey(bookmarked ? "Remove bookmark" : "Add bookmark"))) {
                requestBookmarkToggle()
            }
            .accessibilityAction(named: Text(LocalizedStringKey(favorited ? "Remove favorite" : "Add to favorites"))) {
                requestFavoriteToggle()
            }
            .accessibilityAction(named: Text(LocalizedStringKey(model.noteContent(for: hadith) != nil ? "Edit note" : "Add note"))) {
                isEditingNote = true
            }
            .accessibilityAction(named: "Copy") {
                copyHadith()
            }
            .accessibilityAction(named: "Share") {
                shareHadith()
            }
            .accessibilityAction(named: "Suggest a translation") {
                isSubmittingTranslation = true
            }
            .modifier(HadithReportAction(
                translation: activeTranslation,
                reportedTranslation: $reportedTranslation
            ))
            ForEach(ReaderSavedMarkers.visible(bookmarked: bookmarked, favorited: favorited, hasNote: hasNote), id: \.self) { marker in
                switch marker {
                case .bookmark:
                    Image(systemName: "bookmark.fill")
                        .font(.caption2)
                        .foregroundStyle(Color(red: 0.96, green: 0.62, blue: 0.04))
                        .accessibilityIdentifier("reader.savedBookmark")
                        .accessibilityLabel("Bookmarked")
                case .favorite:
                    Image(systemName: "heart.fill")
                        .font(.caption2)
                        .foregroundStyle(.pink)
                        .accessibilityIdentifier("reader.savedFavorite")
                        .accessibilityLabel("Favorited")
                case .note:
                    Image(systemName: "square.and.pencil")
                        .font(.caption2)
                        .foregroundStyle(.green)
                        .accessibilityIdentifier("reader.savedNote")
                        .accessibilityLabel("Has note")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func shareHadith() {
        guard let url = ReaderShare.canonicalURL(for: hadith) else { return }
        guard let scene = UIApplication.shared.connectedScenes.first(
            where: { $0.activationState == .foregroundActive }
        ) as? UIWindowScene,
        let presenter = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
        else { return }
        var top = presenter
        while let presented = top.presentedViewController { top = presented }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(
                x: top.view.bounds.midX,
                y: top.view.bounds.midY,
                width: 0,
                height: 0
            )
            popover.permittedArrowDirections = []
        }
        isSharing = true
        activity.completionWithItemsHandler = { _, _, _, _ in isSharing = false }
        top.present(activity, animated: true)
    }

    /// One code path for the long-press context menu and the overflow Menu:
    /// bookmark and favorite toggle with state-reflecting labels, note adds
    /// or edits, copy takes the visible text, share sends only the canonical
    /// URL, and the secondary contributions stay below a divider. Report
    /// appears only when a loaded non-English translation exists — the same
    /// gating the old inline row used.
    @ViewBuilder
    private var hadithMenuContents: some View {
        Button {
            requestBookmarkToggle()
        } label: {
            Label(
                LocalizedStringKey(model.isBookmarked(hadith) ? "Remove bookmark" : "Add bookmark"),
                systemImage: model.isBookmarked(hadith) ? "bookmark.fill" : "bookmark"
            )
        }
        .accessibilityIdentifier("reader.bookmark")

        Button {
            requestFavoriteToggle()
        } label: {
            Label(
                LocalizedStringKey(model.isFavorite(hadith) ? "Remove favorite" : "Add to favorites"),
                systemImage: model.isFavorite(hadith) ? "heart.fill" : "heart"
            )
        }
        .accessibilityIdentifier("reader.favorite")

        Button {
            isEditingNote = true
        } label: {
            Label(
                LocalizedStringKey(model.noteContent(for: hadith) != nil ? "Edit note" : "Add note"),
                systemImage: "square.and.pencil"
            )
        }
        .accessibilityIdentifier("reader.note")

        Button {
            copyHadith()
        } label: {
            Label("Copy", systemImage: "doc.on.doc")
        }
        .accessibilityIdentifier("reader.copy")

        if let url = ReaderShare.canonicalURL(for: hadith) {
            ShareLink(item: url) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("reader.share")
        }

        Divider()

        if let translation = activeTranslation {
            Button {
                reportedTranslation = translation
            } label: {
                Label("Report translation", systemImage: "flag")
            }
            .accessibilityIdentifier("reader.reportTranslation")
        }

        Button {
            isSubmittingTranslation = true
        } label: {
            Label("Suggest a translation", systemImage: "text.bubble")
        }
        .accessibilityIdentifier("reader.suggestTranslation")
    }

    private func copyHadith() {
        UIPasteboard.general.string = ReaderShare.copyText(
            for: hadith,
            arabicVisible: preferences.arabicVisible,
            translationVisible: preferences.translationVisible,
            translationText: displayedTranslation,
            translationIsAI: activeTranslation?.source == "gemini_ai",
            locale: locale
        )
    }

    private func requestBookmarkToggle() {
        if model.isBookmarked(hadith), environment.savedSafety.confirmsRemoval { pendingSavedRemoval = "bookmark" }
        else { removeOrAddBookmark() }
    }

    private func requestFavoriteToggle() {
        if model.isFavorite(hadith), environment.savedSafety.confirmsRemoval { pendingSavedRemoval = "favorite" }
        else { removeOrAddFavorite() }
    }

    private func performPendingRemoval(disableFutureConfirmation: Bool) {
        if disableFutureConfirmation { environment.savedSafety.confirmsRemoval = false }
        if pendingSavedRemoval == "bookmark" { removeOrAddBookmark() }
        else if pendingSavedRemoval == "favorite" { removeOrAddFavorite() }
        pendingSavedRemoval = nil
    }

    private func showUndo(_ notice: SavedUndoNotice) {
        if let presentSavedUndo { presentSavedUndo(notice) } else { undoNotice = notice }
    }

    private func removeOrAddBookmark() {
        let wasSaved = model.isBookmarked(hadith)
        let createdAt = model.savedItem(for: hadith)?.bookmarkCreatedAt
        model.toggleBookmark(hadith)
        if wasSaved, let createdAt { showUndo(SavedUndoNotice(message: "Bookmark removed") { model.restoreBookmark(hadith, createdAt: createdAt); undoNotice = nil }) }
    }

    private func removeOrAddFavorite() {
        let wasSaved = model.isFavorite(hadith)
        let createdAt = model.savedItem(for: hadith)?.favoriteCreatedAt
        model.toggleFavorite(hadith)
        if wasSaved, let createdAt { showUndo(SavedUndoNotice(message: "Favorite removed") { model.restoreFavorite(hadith, createdAt: createdAt); undoNotice = nil }) }
    }

    @ViewBuilder
    private var translationSection: some View {
        if activeTranslation == nil, language == "en", let english = hadith.englishText, !english.isEmpty {
            translationText(english)
        } else {
            let retryAt = translationRetryAt
            let now = Date(timeIntervalSince1970: max(
                Date().timeIntervalSince1970,
                expiredRetryAt == retryAt ? (retryAt ?? 0) / 1000 : 0
            ))
            let ready = activeTranslation != nil
            ZStack(alignment: .topLeading) {
                if let translation = activeTranslation {
                    VStack(alignment: .leading, spacing: 8) {
                        ReaderStoredTranslationView(
                            text: translation.translation,
                            translation: translation,
                            palette: palette,
                            fontSize: preferences.translationFontSize,
                            font: preferences.translationFont,
                            bold: preferences.localTypography.translationBold,
                            spacing: preferences.localTypography.translationSpacing,
                            margin: preferences.localTypography.translationMargin, tracking: preferences.localTypography.translationTracking, wordSpacing: preferences.localTypography.translationWordSpacing, justified: preferences.localTypography.translationJustified,
                            ink: .init(
                                requested: pendingInk && !translation.cached && isActivePage,
                                active: isActivePage,
                                consume: { pendingInk = false }
                            )
                        )
                        .id(translation.translation)
                        if !translation.glossaryNotes.isEmpty { glossaryNotes(translation.glossaryNotes) }
                    }
                    .transition(.opacity)
                } else {
                    translationStatus(at: now)
                        .id(translationFeedbackKey(at: now))
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(reduceFeedbackMotion ? nil : .easeInOut(duration: 0.22), value: translationFeedbackKey(at: now))
            .task(id: retryAt) {
                guard let retryAt else { return }
                let delay = retryAt / 1000 - Date().timeIntervalSince1970
                guard delay > 0 else { return }
                do {
                    try await Task.sleep(for: .seconds(delay))
                    expiredRetryAt = retryAt
                } catch { return }
            }
            .onChange(of: isPreparingTranslation, initial: true) { _, loading in
                if loading || !ready { pendingInk = loading }
            }
            .environment(\.layoutDirection, LocaleFallback.isRTL(ready ? preferences.translationLocale : preferences.uiLocale) ? .rightToLeft : .leftToRight)
            .onChange(of: translationAnnouncement(at: now)) { previous, status in
                guard isActivePage, !ready || previous != nil, let status, UIAccessibility.isVoiceOverRunning else { return }
                var announcement = AttributedString(status)
                announcement.accessibilitySpeechAnnouncementPriority = .low
                AccessibilityNotification.Announcement(announcement).post()
            }
        }
    }

    private func translationAnnouncement(at now: Date) -> String? {
        switch translationState {
        case .loaded:
            return AppLocalization.string("Translation ready", locale: locale)
        case .failed(.requiresSignIn):
            return AppLocalization.string("Sign in from Settings to translate this hadith.", locale: locale)
        case .none:
            return nil
        default:
            return AppLocalization.string(translationStatusTitle(at: now), locale: locale)
        }
    }

    private func translationStatusTitle(at now: Date) -> String {
        switch translationState {
        case .loading: "Translating"
        case .failed(.quotaExceeded): "Translation allowance used"
        case .failed(.failed(let message)):
            (translationRetryAt.map { $0 > now.timeIntervalSince1970 * 1000 }
                ?? (message.contains("AI_RATE_LIMITED") || message.contains("AI_GENERATION_BUSY")))
                ? "Translation temporarily unavailable" : "Translation couldn’t finish"
        default: "No translation yet"
        }
    }

    private func translationFeedbackKey(at now: Date) -> String {
        guard activeTranslation == nil else { return "ready" }
        let waiting = translationRetryAt.map { $0 > now.timeIntervalSince1970 * 1000 } ?? false
        return "\(translationStatusIcon(at: now))|\(waiting)|\(String(describing: translationAllowance))|\(translationRetryAt ?? 0)"
    }

    private func translationStatusIcon(at now: Date) -> String {
        switch translationState {
        case .failed(.quotaExceeded): "hourglass"
        case .failed(.requiresSignIn): "person.crop.circle"
        case .loading: "character.bubble"
        case .failed:
            translationStatusTitle(at: now) == "Translation temporarily unavailable" ? "clock" : "exclamationmark.circle"
        default: "text.bubble"
        }
    }

    private var isPreparingTranslation: Bool {
        if case .loading = translationState { return true }
        return false
    }

    private var translationAllowance: TranslationAllowance? { model.translationAllowances[hadith.internalId] }

    private var translationRetryAt: Double? {
        switch translationState {
        case .failed(.quotaExceeded): translationAllowance?.retryAt
        case .failed(let failure): failure.retryAt
        default: nil
        }
    }

    private func translationStatus(at now: Date) -> some View {
        let waiting = translationRetryAt.map { $0 > now.timeIntervalSince1970 * 1000 } ?? false
        return VStack(spacing: 8) {
            Image(systemName: translationStatusIcon(at: now))
                .font(.title3)
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
            Group {
                if isPreparingTranslation {
                    TranslationShimmerText(active: isActivePage, color: palette.textSecondary, highlight: palette.textPrimary)
                } else {
                    Text(LocalizedStringKey(translationStatusTitle(at: now)))
                }
            }
            .font(.subheadline.weight(.medium))
            .accessibilityIdentifier(isPreparingTranslation ? "reader.translationLoading" : "reader.translationTitle")
            if case .failed(.requiresSignIn) = translationState {
                Text("Sign in from Settings to translate this hadith.")
                    .font(.footnote).foregroundStyle(palette.textSecondary)
            }
            if case .failed(.quotaExceeded) = translationState {
                Text("Existing translations are still available.")
                    .font(.footnote).foregroundStyle(palette.textSecondary)
            }

            if let allowance = translationAllowance {
                Text(String(format: AppLocalization.string("%1$@ of %2$@ translations left", locale: locale), Int(allowance.remaining).formatted(.number.locale(locale)), Int(allowance.limit).formatted(.number.locale(locale))))
                    .font(.caption).foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("reader.translationAllowance")
            }
            if waiting, let retryAt = translationRetryAt {
                Text(String(format: AppLocalization.string("Try again %@", locale: locale), Date(timeIntervalSince1970: retryAt / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))))
                    .font(.caption).foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("reader.translationRetryAt")
            }

            switch translationState {
            case .none:
                translationAction("Translate", id: "reader.generateTranslation", action: onRetry)
            case .failed(.quotaExceeded):
                if !waiting, translationRetryAt != nil {
                    translationAction("Try again", id: "reader.retryTranslation", action: onRetry)
                } else if translationAllowance == nil || translationAllowance?.limit == 5 {
                    translationAction("See plans", id: "reader.quotaPaywall", action: onShowPaywall)
                } else if translationRetryAt == nil {
                    translationAction("Try again", id: "reader.retryTranslation", action: onRetry)
                }
            case .failed(.failed):
                translationAction("Try again", id: "reader.retryTranslation", enabled: !waiting, action: onRetry)
            default: EmptyView()
            }
        }
        .foregroundStyle(palette.textPrimary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.translationStatus")
    }

    private func translationAction(_ title: LocalizedStringKey, id: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium))
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .tint(palette.interactive)
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }

    private func translationText(_ text: String, storedTranslation: ReaderTranslation? = nil) -> some View {
        ReaderStoredTranslationView(text: text, translation: storedTranslation, palette: palette, fontSize: preferences.translationFontSize, font: preferences.translationFont, bold: preferences.localTypography.translationBold, spacing: preferences.localTypography.translationSpacing, margin: preferences.localTypography.translationMargin, tracking: preferences.localTypography.translationTracking, wordSpacing: preferences.localTypography.translationWordSpacing, justified: preferences.localTypography.translationJustified)
    }

    private func glossaryNotes(_ notes: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(notes, id: \.self) { note in
                Text("· \(note)")
                    .font(.caption2)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var activeTranslation: ReaderTranslation? {
        guard case .loaded(let translation) = translationState else { return nil }
        return translation
    }

    private var displayedTranslation: String? {
        if language == "en" {
            return activeTranslation?.translation ?? hadith.englishText
        }
        return activeTranslation?.translation
    }
}

private struct TranslationShimmerText: View {
    let active: Bool
    let color: Color
    let highlight: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        Text("Translating")
            .foregroundStyle(color)
            .overlay {
                if active && !reduceMotion && scenePhase == .active {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                        GeometryReader { geometry in
                            let progress = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                            let position = direction == .rightToLeft ? 1 - progress : progress
                            LinearGradient(colors: [.clear, highlight.opacity(0.65), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: geometry.size.width * 0.5)
                                .offset(x: geometry.size.width * (position * 1.5 - 0.5))
                        }
                    }
                    .mask(Text("Translating"))
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                }
            }
    }
}

/// Conditionally exposes the Report custom action on the source label:
/// VoiceOver must not advertise Report when no loaded non-English
/// translation exists to report.
private struct HadithReportAction: ViewModifier {
    let translation: ReaderTranslation?
    @Binding var reportedTranslation: ReaderTranslation?

    func body(content: Content) -> some View {
        if let translation {
            content.accessibilityAction(named: "Report translation") {
                reportedTranslation = translation
            }
        } else {
            content
        }
    }
}

// MARK: - Source sheet

/// The small source sheet behind the grade-dot label (R6 slice A): source
/// name, scope/grade text, and the source URL when present. The source
/// name left the page but stays one tap away; copy/share keep the full
/// source line unchanged.
struct HadithSourceSheet: View {
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(\.readerTheme) private var readerTheme
    @Environment(\.readerLocalAppearance) private var readerLocalAppearance
    @Environment(\.readerSystemDark) private var readerSystemDark
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    let hadith: ReaderHadith
    var translation: ReaderTranslation? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(hadith.authenticity.sourceName)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityIdentifier("reader.sourceSheet.name")
                Text(AppLocalization.authenticity(scope: hadith.authenticity.claimScope, grade: hadith.authenticity.normalizedGrade, sourceName: hadith.authenticity.sourceName, locale: locale))
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("reader.sourceSheet.scope")
                if let url = sourceURL {
                    Button {
                        openURL(url)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "link")
                                .font(.caption)
                            Text(url.host ?? hadith.authenticity.sourceUrl)
                                .font(.footnote)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .foregroundStyle(palette.interactive)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("reader.sourceSheet.url")
                }
                if let translation {
                    Divider().overlay(palette.divider).padding(.vertical, 8)
                    Text("Translation sources").font(.headline).foregroundStyle(palette.textPrimary)
                    TranslationSourceDetails(translation: translation, showsTranslation: false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            }
            .background(palette.background)
            .navigationTitle(ReaderSourceLabel.text(for: hadith))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(palette.interactive)
                }
            }
        }
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: readerTheme, localAppearance: readerLocalAppearance, systemDark: readerSystemDark))
        .accessibilityIdentifier("reader.sourceSheet")
    }

    private var sourceURL: URL? {
        let raw = hadith.authenticity.sourceUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        return URL(string: raw)
    }
}

// MARK: - Note editor

private struct NoteEditorSheet: View {
    let initialContent: String?
    let initialScope: UUID?
    let isScopeCurrent: (UUID?) -> Bool
    let onSave: (String) -> Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.readerPalette) private var palette
    @Environment(\.readerTheme) private var readerTheme
    @Environment(\.readerLocalAppearance) private var readerLocalAppearance
    @Environment(\.readerSystemDark) private var readerSystemDark
    @State private var content: String = ""
    @State private var saveFailed = false
    @State private var editingScope: UUID?
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $content)
                    .focused($isFocused)
                    .font(.body)
                    .foregroundStyle(palette.textPrimary)
                    .scrollContentBackground(.hidden)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .frame(minHeight: 160)
                    .padding(1)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                if saveFailed { Text("Try again").font(.footnote).foregroundStyle(Theme.destructive) }
            }
            .padding(16)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(palette.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        guard isScopeCurrent(editingScope) else { dismiss(); return }
                        if onSave(trimmed) { dismiss() } else { saveFailed = true }
                    }
                    .foregroundStyle(palette.interactive)
                    .accessibilityIdentifier("note.save")
                }
            }
            .onAppear {
                content = initialContent ?? ""
                editingScope = initialScope
                isFocused = true
            }
            .onChange(of: initialScope) { _, value in if editingScope != value { dismiss() } }
        }
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: readerTheme, localAppearance: readerLocalAppearance, systemDark: readerSystemDark))
    }
}

extension ReaderTranslation: Identifiable {
    var id: String { translationId }
}

#if DEBUG
/// R5 contents fixture: renders the real CollectionOutlineSheet against a
/// seeded outline (one volume with source-provided chapters, one without)
/// with no network. Launch with `-R5ContentsFixture`. Chapter rows, the
/// jump field, and its inline validation error all render; well-formed
/// jumps and chapter taps dismiss the sheet (the landing itself travels the
/// backend-backed R2 target path, proven live elsewhere).
struct ReaderContentsTestFixtureView: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var model: ReaderModel
    @State private var showSheet = true

    init() {
        let sparse = ProcessInfo.processInfo.environment["R5_SPARSE_VOLUMES"] == "1"
        let mixed = ProcessInfo.processInfo.environment["R5_MIXED_LABELS"] == "1"
        let provider = ClerkConvexAuthProvider()
        let convex = ConvexClientWithAuth(
            deploymentUrl: "https://example.invalid",
            authProvider: provider
        )
        let seeded = ReaderModel(
            convex: convex,
            collectionSlug: "bukhari",
            collectionName: "Sahih al-Bukhari",
            language: "en",
            isSignedIn: { false }
        )
        seeded.seedForUITest(
            volumes: [
                OutlineVolume(
                    volumeId: "1",
                    title: "Volume 1",
                    firstChapterTitle: mixed ? "Revelation الوحي (57) and the beginning of the message in a long volume title" : "Revelation",
                    hadithCount: 7,
                    chapters: [
                        OutlineChapter(
                            chapterId: "1",
                            title: mixed ? "The first revelation (57) بدء الوحي and the opening chapter of the collection" : "Revelation",
                            arabicTitle: mixed ? "كتاب بدء الوحي (Bukhari 57) وكيف بدأ نزول الوحي" : "كتاب بدء الوحي",
                            hadithCount: 5,
                            firstProviderHadithId: "1"
                        ),
                        OutlineChapter(
                            chapterId: "2",
                            title: "Belief",
                            hadithCount: 2,
                            firstProviderHadithId: "6"
                        ),
                    ]
                ),
                OutlineVolume(
                    volumeId: sparse ? "3" : "2",
                    title: sparse ? "Volume 3" : "Volume 2",
                    firstChapterTitle: sparse ? "Prayer" : nil,
                    hadithCount: 51
                ),
            ] + (sparse ? [OutlineVolume(volumeId: "7", title: "Volume 7", hadithCount: 12)] : []),
            selectedVolumeId: "1"
        )
        _model = State(initialValue: seeded)
    }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            if showSheet {
                Text("Sheet open")
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("r5.sheetOpen")
            } else {
                Text("Sheet dismissed")
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("r5.dismissed")
            }
        }
        .environment(\.readerPalette, palette)
        .environment(\.readerTheme, ReaderTheme.dark)
        .sheet(isPresented: $showSheet) {
            let arabicOnly = ProcessInfo.processInfo.environment["R5_ARABIC_ONLY"] == "1"
            let testLocale = ProcessInfo.processInfo.environment["R5_LOCALE"].map { Locale(identifier: $0) }
            CollectionOutlineSheet(model: model, arabicVisible: true, translationVisible: !arabicOnly)
                .environment(\.locale, testLocale ?? (arabicOnly ? Locale(identifier: "ar") : locale))
                .environment(\.layoutDirection, testLocale.map { LocaleFallback.isRTL($0.identifier) ? LayoutDirection.rightToLeft : .leftToRight } ?? (arabicOnly ? .rightToLeft : layoutDirection))
        }
    }
}
#endif

#if DEBUG
/// Deterministic fixture for the R3 paging tests and the R4 typography,
/// theme, and visibility screenshot and accessibility matrix. R3_* variables
/// keep their paging meaning; R4_* variables select the reader chrome to
/// render: theme, font, size, and whether the revealed chrome shows.
struct ReaderPagingTestFixtureView: View {
    @State private var pageIndex: Int
    private let preferences: ReaderPreferences
    private let longContent: Bool
    private let pageCount = 3
    private let palette: ReaderPalette
    private let showChrome: Bool

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        var preferences = ReaderPreferences()
        preferences.translationLocale = environment["R3_TRANSLATION_LOCALE"] ?? "en"
        preferences.arabicVisible = environment["R3_ARABIC_VISIBLE"] != "false"
        preferences.translationVisible = environment["R3_TRANSLATION_VISIBLE"] != "false"
        preferences.readingDirection = ReadingDirection(
            rawValue: environment["R3_READING_DIRECTION"] ?? "auto"
        ) ?? .auto
        let fixtureTheme = ReaderTheme(rawValue: environment["R4_THEME"] ?? "") ?? .dark
        preferences.appTheme = fixtureTheme
        preferences.readerTheme = fixtureTheme
        preferences.arabicFont = ArabicFont(decoding: environment["R4_FONT"])
        if let size = Double(environment["R4_SIZE"] ?? "") {
            preferences.arabicFontSize = size
        }
        self.preferences = preferences
        longContent = environment["R3_LONG_CONTENT"] == "true"
        showChrome = environment["R4_CHROME"] == "true"
        palette = ReaderPalette.resolved(
            preferences.theme,
            systemDark: environment["R4_SYSTEM_DARK"] != "light"
        )
        _pageIndex = State(initialValue: Int(environment["R3_INITIAL_PAGE"] ?? "1") ?? 1)
    }

    private var policy: ReaderPagingPolicy {
        ReaderPagingPolicy(preferences: preferences)
    }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 24) {
                    if showChrome {
                        Text("Page \(pageIndex + 1) of \(pageCount)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(palette.surface.opacity(0.96))
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(palette.divider, lineWidth: 1))
                            .accessibilityIdentifier("r4.progressPill")
                    } else if let fraction = compactProgress {
                        ReaderFocusedProgressBar(fraction: fraction, palette: palette)
                            .accessibilityIdentifier("r4.compactProgress")
                    }

                    Text("Page \(pageIndex + 1)")
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                        .accessibilityIdentifier("r3.page")

                    ReaderChapterHeader(
                        title: "Kitab al-Iman",
                        arabicTitle: nil,
                        arabicVisible: preferences.arabicVisible,
                        palette: palette
                    )
                        .accessibilityIdentifier("r4.chapterHeader")

                    if preferences.arabicVisible {
                        Text("إنما الأعمال بالنيات")
                            .font(Theme.arabic(preferences.arabicFontSize, preferences.arabicFont))
                            .lineSpacing(preferences.arabicFontSize * 0.75)
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .environment(\.layoutDirection, .rightToLeft)
                            .accessibilityIdentifier("r3.arabic")
                    }

                    if preferences.translationVisible {
                        Text(
                            LocaleFallback.isRTL(preferences.translationLocale)
                                ? "اعمال کا دار و مدار نیتوں پر ہے"
                                : "Actions are judged by intentions."
                        )
                        .font(.body)
                        .foregroundStyle(palette.textPrimary)
                        .environment(
                            \.layoutDirection,
                            LocaleFallback.isRTL(preferences.translationLocale) ? .rightToLeft : .leftToRight
                        )
                        .accessibilityIdentifier("r3.translation")
                    }

                    if longContent {
                        ForEach(0..<80, id: \.self) { line in
                            Text("Long page line \(line)")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(palette.textPrimary)
                                .accessibilityIdentifier("r3.long.\(line)")
                        }
                    }

                    Text("End of page")
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("r3.end")

                    ReaderVolumePills(
                        policy: policy,
                        state: ReaderPagePills.state(
                            pageIndex: pageIndex,
                            hasPreviousPage: pageIndex > 0,
                            hasNextPage: pageIndex < pageCount - 1,
                            atLoadedPage: true,
                            volumes: [],
                            selectedVolumeId: nil
                        ),
                        palette: palette,
                        onFollow: { turnPage($0.turn) }
                    )
                }
                .padding(22)
            }
            .id(pageIndex)
            .accessibilityIdentifier("r3.scroll")
        }
        .environment(\.readerPalette, palette)
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: preferences.theme))
        .overlay {
            WindowSwipeRecognizer(
                pageDirection: policy.pageDirection,
                isEnabled: { true },
                onTurn: turnPage
            )
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .accessibilityAction(named: "Previous page") { turnPage(.previous) }
        .accessibilityAction(named: "Next page") { turnPage(.next) }
        .accessibilityIdentifier("r3.surface")
    }

    private var compactProgress: Double? {
        Double(pageIndex + 1) / Double(pageCount)
    }

    private func turnPage(_ turn: ReaderPageTurn) {
        guard let destination = policy.destination(
            from: pageIndex,
            pageCount: pageCount,
            turn: turn
        ) else { return }
        pageIndex = destination
    }
}
#endif

#if DEBUG
/// Deterministic round-3 fixture: the menu stack, search sheet, saved
/// shortcut, and bookmark placement with no network. Launch with
/// `-R6Round3Fixture` and `R6_SCREEN=menu|search|saved|placement`.
/// - search: `R6_SEARCH_STUB=results` returns two canned Sunnah.now rows
///   after typing; anything else renders the quiet empty state.
/// - menu: `R6_MENU_BOOKMARKED=true` renders the filled amber bookmark.
/// - saved: an in-memory guest library seeds one bookmark (two months
///   ago) and one note (just now) for the shortcut rows.
/// Tapping a search result or shortcut row records the navigation target
/// in `r6.opened` instead of opening a network reader.
struct ReaderR6Round3FixtureView: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @State private var openedReference: String?
    private let screen: String
    private let searchStub: String
    private let menuBookmarked: Bool
    private let library: UserLibraryModel

    init(screen: String? = nil) {
        let environment = ProcessInfo.processInfo.environment
        self.screen = screen ?? environment["R6_SCREEN"] ?? "menu"
        searchStub = environment["R6_SEARCH_STUB"] ?? "empty"
        menuBookmarked = environment["R6_MENU_BOOKMARKED"] == "true"
        let store = GuestDataStore(inMemory: true)
        let twoMonthsAgo = Calendar.current.date(byAdding: .month, value: -2, to: .now) ?? .now
        store.addBookmark(draft: GuestBookmarkDraft(
            hadithId: "saved-57",
            createdAt: twoMonthsAgo,
            collectionName: "Sahih al-Bukhari",
            referenceDisplay: "Sahih al-Bukhari · Hadith 57",
            volumeId: "2",
            hadithNumber: "57"
        ))
        store.saveNote(
            hadithId: "saved-59",
            content: "Fixture note",
            collectionName: "Sahih al-Bukhari",
            referenceDisplay: "Sahih al-Bukhari · Hadith 59",
            volumeId: "2",
            hadithNumber: "59"
        )
        let library = UserLibraryModel(guestData: store)
        library.refresh()
        self.library = library
    }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            VStack {
                switch screen {
                case "search":
                    ReaderSearchSheet(
                        collectionSlug: "bukhari",
                        collectionName: "Sahih al-Bukhari",
                        search: searchStubResults,
                        onOpen: { openedReference = $0.referenceDisplay }
                    )
                case "saved":
                    ReaderSavedShortcutSheet(
                        onOpen: { openedReference = $0.referenceDisplay },
                        onEdit: { openedReference = "EDIT_SAVED" }
                    )
                case "placement":
                    placementScreen
                default:
                    menuScreen
                }
                if let openedReference {
                    Text(openedReference)
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("r6.opened")
                }
            }
        }
        .environment(\.readerPalette, palette)
        .environment(library)
        .environment(\.locale, ProcessInfo.processInfo.environment["R6_LOCALE"].map { Locale(identifier: $0) } ?? locale)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("r6.screen")
    }

    private var menuScreen: some View {
        VStack(spacing: 8) {
            ReaderMenuStack(
                bookmarked: menuBookmarked,
                positionedReference: "Sahih al-Bukhari · Hadith 57",
                palette: palette,
                onContents: { openedReference = "CONTENTS" },
                onSaved: { openedReference = "SAVED" },
                onSettings: { openedReference = "SETTINGS" },
                onBookmark: { openedReference = "BOOKMARK" },
                onSearch: { openedReference = "SEARCH" }
            )
            .padding(.horizontal, 20)
            ReaderBottomCircles(
                menuOpen: true,
                palette: palette,
                onClose: { openedReference = "CLOSE" },
                onMenu: { openedReference = "MENU" }
            )
            .padding(.horizontal, 24)
        }
    }

    private var placementScreen: some View {
        ReaderBookmarkPlacementDialog(
            pageFirst: nil,
            positioned: ReaderR6Round3FixtureHadith.hadith57,
            onChoose: { openedReference = $0.referenceDisplay },
            onCancel: { openedReference = "CANCEL" }
        )
    }

    private func searchStubResults(_ text: String) async -> [EnglishSearchResult] {
        guard searchStub == "results" else { return [] }
        return [
            EnglishSearchResult(
                hadithId: "row-57",
                canonicalId: "sunnah_now:bukhari:57",
                collectionSlug: "bukhari",
                providerHadithId: "57",
                referenceDisplay: "Sahih al-Bukhari · Hadith 57",
                snippet: "Prepared English search example: \(text)."
            ),
            EnglishSearchResult(
                hadithId: "row-58",
                canonicalId: "sunnah_now:bukhari:58",
                collectionSlug: "bukhari",
                providerHadithId: "58",
                referenceDisplay: "Sahih al-Bukhari · Hadith 58",
                snippet: "Another prepared English search example: \(text)."
            ),
        ]
    }
}

/// One fixture hadith for the placement screen (same shape as the R6A
/// page fixture, backend-owned Sunnah.now source truth).
enum ReaderR6Round3FixtureHadith {
    static var hadith57: ReaderHadith {
        ReaderHadith(
            _id: "fixture-57",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:57",
            providerHadithId: "57",
            collectionSlug: "bukhari",
            volumeId: "2",
            chapterId: nil,
            arabicText: "نَصّ الحديث الأول",
            englishText: "Deeds are judged by intentions.",
            narrator: "Narrated by Umar ibn al-Khattab",
            narratorAr: "عن عمر بن الخطاب رضي الله عنه",
            referenceDisplay: "Sahih al-Bukhari · Hadith 57",
            collectionName: "Sahih al-Bukhari",
            chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "collection_scope",
                normalizedGrade: "sahih",
                claimScope: "collection",
                sourceLabel: "Documented Sahih collection",
                sourceName: "Sunnah.now",
                sourceUrl: "https://sunnah.now",
                verificationMethod: "manual_collection_mapping"
            )
        )
    }
}
#endif

#if DEBUG
/// Deterministic slice-A fixture: the quiet page with no network. Launch
/// with `-R6AReaderFixture`. Three volumes in outline order: Volume 1
/// (one page, hadith 55), Volume 2 (two pages — 57/58 then 59 — with the
/// volume header, a sahih block, a quiet name-only chapter line with its
/// Arabic subtitle, a daif block with no source URL, the corner label
/// with its fully-cached range, and a hasan block), and Volume 3 (one
/// page, hadith 61). The two bottom pills and the window swipe turn pages
/// and cross volumes through the production pill state. The first visit
/// to another volume shows the reader loading state for
/// `R6A_VOLUME_DELAY` seconds (default 0.6). All blocks, headers, and
/// pills are the real production views.
///
/// Environment overrides (all default to the fully-loaded mixed page):
/// - `R6A_ARABIC_VISIBLE=false` hides the Arabic layer.
/// - `R6A_TRANSLATION_VISIBLE=false` hides the translation layer (the
///   narrator stays: it shows in every mode).
/// - `R6A_FULL_CACHE=false` leaves the volume partially cached, so the
///   corner label stays title-only.
/// - `R6A_START_VOLUME=1` starts on Volume 1 (default 2).
/// - `R6A_INITIAL_PAGE=1` starts on the second page (corner label).
/// - `R6A_PAGE_DIRECTION=rtl` mirrors the pills and swipe (default ltr).
/// - `R6A_VOLUME_DELAY=1.5` stretches the cross-volume loading state.
struct ReaderR6ATestFixtureView: View {
    @State private var model: ReaderModel
    @State private var selectedVolumeId: String
    @State private var pageIndex: Int
    @State private var loadingVolumeId: String?
    @State private var visitedVolumes: Set<String>
    @State private var productionFixtureReady = false
    @State private var showQuotaPaywallFixture = false

    private let preferences: ReaderPreferences
    private let palette: ReaderPalette
    private let policy: ReaderPagingPolicy
    private let fullyCached: Bool
    private let volumeDelay: Double

    private var inkFixture: String? { ProcessInfo.processInfo.environment["INK_FIXTURE"] }

    private var volumes: [OutlineVolume] {
        [
            OutlineVolume(volumeId: "1", title: "Volume 1", hadithCount: 1),
            OutlineVolume(
                volumeId: "2",
                title: "Volume 2",
                hadithCount: 3,
                chapters: [
                    OutlineChapter(
                        chapterId: "42",
                        title: "Belief",
                        arabicTitle: "كتاب الإيمان",
                        hadithCount: 2,
                        firstProviderHadithId: "58"
                    ),
                ]
            ),
            OutlineVolume(volumeId: "3", title: "Volume 3", hadithCount: 1),
        ]
    }

    private var selectedVolume: OutlineVolume {
        volumes.first { $0.volumeId == selectedVolumeId } ?? volumes[1]
    }

    /// Pages per volume, in outline order.
    private var volumeHadiths: [String: [[ReaderHadith]]] {
        if let inkFixture {
            let primary = inkFixture == "long" ? Self.inkHadith(long: true) : Self.inkHadith(long: false)
            return ["2": inkFixture == "feedback" ? [[primary], [Self.inkHadith(long: true)]] : [[primary, hadith58, hadith59]]]
        }
        return [
            "1": [[hadith55]],
            "2": [[hadith57, hadith58], [hadith59]],
            "3": [[hadith61]],
        ]
    }

    private var pageCount: Int {
        volumeHadiths[selectedVolumeId]?.count ?? 1
    }

    private var currentHadiths: [ReaderHadith] {
        guard let pages = volumeHadiths[selectedVolumeId],
              pages.indices.contains(pageIndex)
        else { return [] }
        return pages[pageIndex]
    }

    private var pillState: ReaderPagePills.State {
        ReaderPagePills.state(
            pageIndex: pageIndex,
            hasPreviousPage: pageIndex > 0,
            hasNextPage: pageIndex < pageCount - 1,
            atLoadedPage: loadingVolumeId == nil,
            volumes: volumes,
            selectedVolumeId: selectedVolumeId
        )
    }

    init() {
        let environment = ProcessInfo.processInfo.environment
        var preferences = ReaderPreferences()
        let theme = ReaderTheme(rawValue: environment["POLISH_THEME"] ?? "dark") ?? .dark
        preferences.appTheme = theme
        preferences.readerTheme = theme
        self.palette = ReaderPalette.resolved(theme, systemDark: true)
        preferences.arabicVisible = environment["R6A_ARABIC_VISIBLE"] != "false"
        preferences.translationVisible = environment["R6A_TRANSLATION_VISIBLE"] != "false"
        preferences.uiLocale = environment["Q1_UI_LOCALE"] ?? environment["FINISH_LOCALE"] ?? "en"
        self.preferences = preferences
        fullyCached = environment["R6A_FULL_CACHE"] != "false"
        volumeDelay = Double(environment["R6A_VOLUME_DELAY"] ?? "") ?? 0.6
        policy = ReaderPagingPolicy(
            pageDirection: environment["R6A_PAGE_DIRECTION"] == "rtl" ? .rtl : .ltr
        )
        let startVolume = environment["R6A_START_VOLUME"] ?? "2"
        _selectedVolumeId = State(initialValue: ["1", "2", "3"].contains(startVolume) ? startVolume : "2")
        _pageIndex = State(initialValue: max(0, Int(environment["R6A_INITIAL_PAGE"] ?? "0") ?? 0))
        _loadingVolumeId = State(
            initialValue: environment["R6A_LOADING_FIXTURE"] == "true" ? startVolume : nil
        )
        _visitedVolumes = State(initialValue: [startVolume])
        let provider = ClerkConvexAuthProvider()
        let convex = ConvexClientWithAuth(
            deploymentUrl: "https://example.invalid",
            authProvider: provider
        )
        let fixtureLibrary: UserLibraryModel?
        if environment["READER_UNDO_PROBE"] == "1" {
            let fixtureStore = GuestDataStore(inMemory: true)
            fixtureStore.addBookmark(draft: .init(hadithId: "fixture-57", createdAt: .now, collectionName: "Sahih al-Bukhari", referenceDisplay: "Bukhari – 57", volumeId: "2", hadithNumber: "57"))
            let library = UserLibraryModel(guestData: fixtureStore)
            library.refresh()
            fixtureLibrary = library
        } else { fixtureLibrary = nil }
        let seeded = ReaderModel(
            convex: convex,
            collectionSlug: "bukhari",
            collectionName: "Sahih al-Bukhari",
            language: environment["Q1_LANGUAGE"] ?? "en",
            isSignedIn: { false }, library: fixtureLibrary
        )
        if fixtureLibrary == nil {
        seeded.seedSavedStateForUITest(
            bookmarkedIds: ["fixture-57"],
            favoritedIds: ["fixture-59"]
        )
        seeded.seedNotesForUITest(notedIds: ["fixture-59"])
        }
        switch environment["Q1_STATE"] {
        case "loading", "feedback":
            seeded.seedQ1TranslationForUITest(id: "sunnah_now:bukhari:57", state: .loading, allowance: nil)
        case "quota-unknown":
            seeded.seedQ1TranslationForUITest(id: "sunnah_now:bukhari:57", state: .failed(.quotaExceeded), allowance: nil)
        case "quota":
            seeded.seedQ1TranslationForUITest(id: "sunnah_now:bukhari:57", state: .failed(.quotaExceeded),
                allowance: TranslationAllowance(limit: 5, remaining: 0, retryAt: Date().timeIntervalSince1970 * 1000 + 60_000))
        case "rate":
            seeded.seedQ1TranslationForUITest(id: "sunnah_now:bukhari:57", state: .failed(.failed("AI_RATE_LIMITED")), allowance: nil)
        case "cooldown":
            let retryAt = Int(Date().timeIntervalSince1970 * 1000 + 60_000)
            seeded.seedQ1TranslationForUITest(id: "sunnah_now:bukhari:57", state: .failed(.failed("AI_GENERATION_BUSY retryAt: \(retryAt)")),
                allowance: TranslationAllowance(limit: 5, remaining: 3, retryAt: nil))
        case "paid-quota":
            seeded.seedQ1TranslationForUITest(id: "sunnah_now:bukhari:57", state: .failed(.quotaExceeded),
                allowance: TranslationAllowance(limit: 100, remaining: 0, retryAt: Date().timeIntervalSince1970 * 1000 + 60_000))
        case "quota-ready":
            seeded.seedQ1TranslationForUITest(id: "sunnah_now:bukhari:57", state: .failed(.quotaExceeded),
                allowance: TranslationAllowance(limit: 5, remaining: 0, retryAt: Date().timeIntervalSince1970 * 1000 - 60_000))
        case "sources":
            seeded.seedQ1TranslationForUITest(id: "sunnah_now:bukhari:57", state: .loaded(ReaderTranslation(
                translationId: "fixture-sources", translation: "Prepared sourced translation", confidence: nil, riskFlags: [], glossaryNotes: [],
                source: "gemini_ai", sourceLabel: "AI translation", aiModel: "Prepared model", groundingUsed: true,
                citations: [ReaderCitation(url: "https://example.org/reference", title: "Prepared reference", domain: "example.org")], sourceReferenceUrl: nil, cached: true)), allowance: nil)
        case "cached":
            seeded.seedQ1TranslationForUITest(id: "sunnah_now:bukhari:57", state: .loaded(ReaderTranslation(
                translationId: "fixture-cache", translation: "Cached exact-locale text", confidence: nil, riskFlags: [], glossaryNotes: [],
                source: "official", sourceLabel: "Official", aiModel: nil, groundingUsed: false, citations: [], sourceReferenceUrl: nil, cached: true)), allowance: TranslationAllowance(limit: 5, remaining: 3, retryAt: nil))
        default: break
        }

        if let mode = environment["INK_FIXTURE"] {
            var attempts: [String: Int] = [:]
            seeded.translationFixture = { hadith in
                let attempt = attempts[hadith.internalId, default: 0] + 1
                attempts[hadith.internalId] = attempt
                try await Task.sleep(for: .milliseconds(1_100))
                if mode == "feedback", hadith.providerHadithId == "3" {
                    switch attempt {
                    case 1: return (.failed(.failed("Fixture failure")), nil)
                    case 2:
                        let retryAt = Int(Date().timeIntervalSince1970 * 1000 + 14_000)
                        return (.failed(.failed("AI_RATE_LIMITED retryAt: \(retryAt)")), nil)
                    default:
                        return (.failed(.quotaExceeded), .init(limit: 5, remaining: 0, retryAt: Date().timeIntervalSince1970 * 1000 + 86_400_000))
                    }
                }
                let text = hadith.providerHadithId == "3" ? Self.revelation : Self.intentions
                return (.loaded(.init(translationId: "ink-" + hadith.providerHadithId,
                    translation: text, confidence: nil, riskFlags: [], glossaryNotes: [], source: "gemini_ai",
                    sourceLabel: "Fixture", aiModel: nil, groundingUsed: false, citations: [],
                    sourceReferenceUrl: nil, cached: false)), nil)
            }
        }

        seeded.seedForUITest(
            volumes: [
                OutlineVolume(
                    volumeId: "2",
                    title: "Volume 2",
                    hadithCount: 3,
                    chapters: [
                        OutlineChapter(
                            chapterId: "42",
                            title: "Belief",
                            arabicTitle: "كتاب الإيمان",
                            hadithCount: 2,
                            firstProviderHadithId: "58"
                        ),
                    ]
                ),
            ],
            selectedVolumeId: "2"
        )
        _model = State(initialValue: seeded)
    }

    private static func inkHadith(long: Bool) -> ReaderHadith {
        let number = long ? "3" : "1"
        return ReaderHadith(_id: "ink-" + number, provider: "sunnah_now", canonicalId: "sunnah_now:bukhari:" + number,
            providerHadithId: number, collectionSlug: "bukhari", volumeId: "2", chapterId: nil,
            arabicText: long
                ? "أَوَّلُ مَا بُدِئَ بِهِ رَسُولُ اللَّهِ ﷺ مِنَ الْوَحْيِ الرُّؤْيَا الصَّالِحَةُ فِي النَّوْمِ، فَكَانَ لاَ يَرَى رُؤْيَا إِلاَّ جَاءَتْ مِثْلَ فَلَقِ الصُّبْحِ."
                : "سَمِعْتُ رَسُولَ اللَّهِ ﷺ يَقُولُ: إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ، وَإِنَّمَا لِكُلِّ امْرِئٍ مَا نَوَى، فَمَنْ كَانَتْ هِجْرَتُهُ إِلَى دُنْيَا يُصِيبُهَا، أَوْ إِلَى امْرَأَةٍ يَنْكِحُهَا، فَهِجْرَتُهُ إِلَى مَا هَاجَرَ إِلَيْهِ.",
            englishText: nil, narrator: long ? "Narrated by Aisha" : "Narrated by Umar ibn al-Khattab",
            referenceDisplay: "Sahih al-Bukhari · Hadith " + number, collectionName: "Sahih al-Bukhari", chapterName: nil,
            authenticity: .init(kind: "collection_scope", normalizedGrade: "sahih", claimScope: "collection",
                sourceLabel: "Reader fixture", sourceName: "Sahih al-Bukhari", sourceUrl: "", verificationMethod: "fixture"))
    }

    private static let intentions = """
        I heard the Messenger of God say that actions are judged by intentions, and every person will have what they intended. If someone set out to gain something of this world, or to marry a woman, then their journey was for the purpose for which they set out.
        """

    private static let revelation = """
        Aisha related that revelation first came to the Messenger of God as true dreams. Each dream came to pass as clearly as daybreak. He grew fond of solitude and would spend several nights at a time in worship in the cave of Hira. He took provisions with him and returned to Khadija for more.

        The truth came to him while he was in the cave. The angel told him to read. He answered that he could not read. The angel held him tightly until he could bear no more, then released him and told him to read again. This happened three times. The angel then told him to read in the name of his Lord who created, who created the human being from a clinging form, and whose generosity is beyond measure.

        He returned to Khadija trembling and asked her to cover him. They covered him until his fear subsided. He told her what had happened and said he feared for himself. She reassured him that God would never disgrace him. He kept ties with his relatives, helped those who were burdened, cared for guests, and stood with people in hardship.

        Khadija took him to her cousin Waraqa ibn Nawfal, who had become a Christian and had grown old and blind. Waraqa listened to what had happened and said that this was the same messenger God had sent to Moses. He wished he were young and could be alive when the Messenger's people drove him out. The Messenger asked whether they really would drive him out. Waraqa said that anyone who had brought a message like his had faced hostility. If he lived to see that day, he would give him his full support. Waraqa died soon afterward, and revelation paused for a time.
        """

    private var hadith57: ReaderHadith {
        ReaderHadith(
            _id: "fixture-57",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:57",
            providerHadithId: "57",
            collectionSlug: "bukhari",
            volumeId: "2",
            chapterId: nil,
            arabicText: ProcessInfo.processInfo.environment["READER_PERFORMANCE_PROBE"] == "1" ? String(repeating: "نَصّ الحديث الأول ", count: 180) : "نَصّ الحديث الأول",
            englishText: "Deeds are judged by intentions.",
            narrator: "Narrated by Umar ibn al-Khattab",
            narratorAr: "عن عمر بن الخطاب رضي الله عنه",
            referenceDisplay: "Sahih al-Bukhari · Hadith 57",
            collectionName: "Sahih al-Bukhari",
            chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "collection_scope",
                normalizedGrade: "sahih",
                claimScope: "collection",
                sourceLabel: "Documented Sahih collection",
                sourceName: "Sunnah.now",
                sourceUrl: "https://sunnah.now/bukhari/about",
                verificationMethod: "manual_collection_mapping"
            )
        )
    }

    private var hadith58: ReaderHadith {
        ReaderHadith(
            _id: "fixture-58",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:58",
            providerHadithId: "58",
            collectionSlug: "bukhari",
            volumeId: "2",
            chapterId: "42",
            arabicText: "نَصّ الحديث الثاني",
            englishText: "None of you truly believes until he loves for his brother what he loves for himself.",
            narrator: nil,
            referenceDisplay: "Sahih al-Bukhari · Hadith 58",
            collectionName: "Sahih al-Bukhari",
            chapterName: "Belief",
            authenticity: ReaderAuthenticity(
                kind: "hadith_grade",
                normalizedGrade: "daif",
                claimScope: "hadith",
                sourceLabel: "Source-provided grade",
                sourceName: "Sunnah.now",
                sourceUrl: "",
                verificationMethod: "source_provided"
            )
        )
    }

    private var hadith59: ReaderHadith {
        ReaderHadith(
            _id: "fixture-59",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:59",
            providerHadithId: "59",
            collectionSlug: "bukhari",
            volumeId: "2",
            chapterId: "42",
            arabicText: "نَصّ الحديث الثالث",
            englishText: "Purity is half of faith.",
            narrator: "Narrated by Anas",
            referenceDisplay: "Sahih al-Bukhari · Hadith 59",
            collectionName: "Sahih al-Bukhari",
            chapterName: "Belief",
            authenticity: ReaderAuthenticity(
                kind: "hadith_grade",
                normalizedGrade: "hasan",
                claimScope: "hadith",
                sourceLabel: "Source-provided grade",
                sourceName: "Sunnah.now",
                sourceUrl: "https://sunnah.now/bukhari/59",
                verificationMethod: "source_provided"
            )
        )
    }

    private var hadith55: ReaderHadith {
        ReaderHadith(
            _id: "fixture-55",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:55",
            providerHadithId: "55",
            collectionSlug: "bukhari",
            volumeId: "1",
            chapterId: nil,
            arabicText: "نَصّ الحديث في المجلد الأول",
            englishText: "The reward of deeds depends upon the intentions.",
            narrator: "Narrated by Aisha",
            referenceDisplay: "Sahih al-Bukhari · Hadith 55",
            collectionName: "Sahih al-Bukhari",
            chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "collection_scope",
                normalizedGrade: "sahih",
                claimScope: "collection",
                sourceLabel: "Documented Sahih collection",
                sourceName: "Sunnah.now",
                sourceUrl: "https://sunnah.now/bukhari/about",
                verificationMethod: "manual_collection_mapping"
            )
        )
    }

    private var hadith61: ReaderHadith {
        ReaderHadith(
            _id: "fixture-61",
            provider: "sunnah_now",
            canonicalId: "sunnah_now:bukhari:61",
            providerHadithId: "61",
            collectionSlug: "bukhari",
            volumeId: "3",
            chapterId: nil,
            arabicText: "نَصّ الحديث في المجلد الثالث",
            englishText: "Make things easy and do not make them difficult.",
            narrator: "Narrated by Anas bin Malik",
            referenceDisplay: "Sahih al-Bukhari · Hadith 61",
            collectionName: "Sahih al-Bukhari",
            chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "collection_scope",
                normalizedGrade: "hasan",
                claimScope: "collection",
                sourceLabel: "Documented Sahih collection",
                sourceName: "Sunnah.now",
                sourceUrl: "https://sunnah.now/bukhari/about",
                verificationMethod: "manual_collection_mapping"
            )
        )
    }

    /// Volume pages for the corner label, through the production rule.
    /// Fully cached by default (the real `: first–last` range renders);
    /// `R6A_FULL_CACHE=false` leaves the last page open so the corner
    /// stays title-only.
    private func cachedPages(for volumeId: String) -> [ReaderPageResult] {
        let groups = volumeHadiths[volumeId] ?? []
        return groups.enumerated().map { index, hadiths in
            let isLast = index == groups.count - 1
            return ReaderPageResult(
                items: hadiths, page: index + 1, pageSize: 10,
                totalPages: groups.count, hasMore: isLast ? !fullyCached : true,
                contentVersion: nil, paginationVersion: nil, pageKey: nil
            )
        }
    }

    /// Follows one bottom pill: an in-volume page turn, or a cross-volume
    /// jump to the neighbor's first/last page. A first-visit volume shows
    /// the reader loading state for `volumeDelay` seconds, like the
    /// production fetch.
    private func follow(_ pill: ReaderPagePills.Pill) {
        switch pill.target {
        case .page(let index):
            guard volumeHadiths[selectedVolumeId]?.indices.contains(index) == true else { return }
            pageIndex = index
        case .volumeFirst(let volumeId):
            goToVolume(volumeId, edge: .first)
        case .volumeLast(let volumeId):
            goToVolume(volumeId, edge: .last)
        }
    }

    private func goToVolume(_ volumeId: String, edge: ReaderModel.VolumeEdge) {
        guard volumeId != selectedVolumeId else { return }
        guard visitedVolumes.contains(volumeId) else {
            loadingVolumeId = volumeId
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(volumeDelay))
                visitedVolumes.insert(volumeId)
                loadingVolumeId = nil
                selectedVolumeId = volumeId
                let count = volumeHadiths[volumeId]?.count ?? 1
                pageIndex = edge == .first ? 0 : max(0, count - 1)
            }
            return
        }
        selectedVolumeId = volumeId
        let count = volumeHadiths[volumeId]?.count ?? 1
        pageIndex = edge == .first ? 0 : max(0, count - 1)
    }

    private func turnPage(_ turn: ReaderPageTurn) {
        guard loadingVolumeId == nil else { return }
        let pill = turn == .previous ? pillState.previous : pillState.next
        guard let pill else { return }
        follow(pill)
    }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            if inkFixture != nil || ProcessInfo.processInfo.environment["PAGING_RENDER"] == "interactive" {
                if productionFixtureReady { ReaderView.fixture(model: model, preferences: inkFixture == nil ? nil : preferences) }
                else { Color.clear.task { model.seedPagesForUITest(cachedPages(for: selectedVolumeId)); productionFixtureReady = true } }
            } else if ProcessInfo.processInfo.environment["PAGING_RENDER"] != nil {
                ReaderPageView(model: model, context: .init(volume: selectedVolume, volumeNumber: volumes.firstIndex(where: { $0.volumeId == selectedVolumeId }).map { $0 + 1 }, index: 0,
                    payload: ReaderPageResult(items: currentHadiths, page: 1, pageSize: currentHadiths.count, totalPages: 2, hasMore: true, contentVersion: nil, paginationVersion: nil, pageKey: nil),
                    range: nil, landing: nil, generation: model.pageGeneration, storeGeneration: 0), arabicFontSize: 26, preferences: preferences,
                    topContentInset: 74,
                    palette: palette, onTurn: { _ in }, onTap: {}, onShowPaywall: {})
            } else if loadingVolumeId != nil {
                ArticleLoadingView(title: "Loading page")
                    .accessibilityIdentifier("reader.pageLoading")
            } else {
                ScrollView {
                    VStack(spacing: 28) {
                        if pageIndex == 0 {
                            ReaderVolumeHeaderView(
                                volume: selectedVolume,
                                palette: palette,
                                arabicVisible: preferences.arabicVisible,
                                translationVisible: preferences.translationVisible,
                                volumeNumber: volumes.firstIndex(where: { $0.volumeId == selectedVolume.volumeId }).map { $0 + 1 }
                            )
                        } else {
                            ReaderVolumeCornerLabel(
                                text: ReaderVolumeRange.cornerText(
                                    volumeTitle: selectedVolume.title,
                                    pages: cachedPages(for: selectedVolumeId)
                                ),
                                palette: palette
                            )
                        }
                        ForEach(currentHadiths, id: \.internalId) { hadith in
                            if let chapterName = hadith.chapterName, !chapterName.isEmpty {
                                VStack(spacing: 12) {
                                    ReaderChapterHeader(
                                        title: chapterName,
                                        arabicTitle: ReaderChapterLine.arabicTitle(
                                            forChapterId: hadith.chapterId,
                                            in: volumes,
                                            volumeId: selectedVolumeId
                                        ),
                                        arabicVisible: preferences.arabicVisible,
                                        palette: palette
                                    )
                                    block(hadith)
                                }
                                .padding(.top, 12)
                            } else {
                                block(hadith)
                            }
                        }
                        ReaderVolumePills(
                            policy: policy,
                            state: pillState,
                            palette: palette,
                            onFollow: follow,
                            arabicVisible: preferences.arabicVisible,
                            translationVisible: preferences.translationVisible
                        )
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 20)
                    .padding(.bottom, 80)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("r6a.page")
        .nativeAppearanceBoundary()
        .environment(\.readerPalette, palette)
        .environment(\.readerTheme, preferences.theme)
        .preferredColorScheme(ReaderPalette.preferredColorScheme(for: preferences.theme))
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            guard ProcessInfo.processInfo.environment["POLISH_INTERACTIVE"] == "1" else { return }
            model.seedQ1TranslationForUITest(id: "sunnah_now:bukhari:57", state: .loaded(ReaderTranslation(
                translationId: "visual-preview", translation: "Prepared translation preview.", confidence: nil,
                riskFlags: [], glossaryNotes: [], source: "ai", sourceLabel: "AI translation", aiModel: nil,
                groundingUsed: false, citations: [], sourceReferenceUrl: nil, cached: false)), allowance: nil)
        })
        .overlay {
            WindowSwipeRecognizer(
                pageDirection: policy.pageDirection,
                isEnabled: { ProcessInfo.processInfo.environment["PAGING_RENDER"] != "interactive" && loadingVolumeId == nil && !showQuotaPaywallFixture },
                onTurn: turnPage
            )
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) {
            if ProcessInfo.processInfo.environment["READER_SCROLL_REANCHOR"] == "1" {
                Button("Reanchor") { model.reanchorAfterLayoutChange() }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("reader.test.reanchor")
            }
        }
        .task {
            let environment = ProcessInfo.processInfo.environment
            guard environment["Q1_STATE"] == "feedback" else { return }
            let id = "sunnah_now:bukhari:57"
            let duration: Duration = .seconds(4)
            do {
                try await Task.sleep(for: duration)
                model.seedQ1TranslationForUITest(id: id, state: .loaded(ReaderTranslation(
                    translationId: "fixture-feedback", translation: "Actions are judged by intentions, and each person will have what they intended.",
                    confidence: nil, riskFlags: [], glossaryNotes: [], source: "official", sourceLabel: "Fixture",
                    aiModel: nil, groundingUsed: false, citations: [], sourceReferenceUrl: nil, cached: true
                )), allowance: nil)
                try await Task.sleep(for: duration)
                model.seedQ1TranslationForUITest(id: id, state: .failed(.failed("Fixture failure")), allowance: nil)
                try await Task.sleep(for: duration)
                let retryAt = Int(Date().timeIntervalSince1970 * 1000 + 60_000)
                model.seedQ1TranslationForUITest(id: id, state: .failed(.failed("AI_RATE_LIMITED retryAt: \(retryAt)")), allowance: nil)
                try await Task.sleep(for: duration)
                model.seedQ1TranslationForUITest(id: id, state: .failed(.quotaExceeded),
                    allowance: TranslationAllowance(limit: 5, remaining: 0, retryAt: Double(retryAt) + 86_400_000))
            } catch { return }
        }
        .sheet(isPresented: $showQuotaPaywallFixture) { QuotaPaywallView {} }
        .transformEnvironment(\.locale) { locale in
            if let code = ProcessInfo.processInfo.environment["Q1_UI_LOCALE"] { locale = Locale(identifier: code) }
        }
        .accessibilityAction(named: "Previous page") { turnPage(.previous) }
        .accessibilityAction(named: "Next page") { turnPage(.next) }
    }

    private func block(_ hadith: ReaderHadith) -> some View {
        HadithBlock(
            model: model,
            hadith: hadith,
            translationState: model.translations[hadith.internalId],
            language: model.language,
            arabicFontSize: 26,
            preferences: preferences,
            palette: palette,
            onRetry: { model.retryTranslation(for: hadith) },
            onShowPaywall: { showQuotaPaywallFixture = true }
        )
    }
}
#endif

/// A window-level pan recognizer that turns reader pages. SwiftUI gesture
/// arbitration between a vertical ScrollView and horizontal swipe never
/// resolves reliably, so the recognizer observes all touches simultaneously
/// (never canceling them) and only reacts to horizontal-dominant drags.
/// Vertical scrolling inside a page is untouched.
private struct WindowSwipeRecognizer: UIViewRepresentable {
    var pageDirection: HorizontalDirection
    var isEnabled: () -> Bool
    var onTurn: (ReaderPageTurn) -> Void
    var onProgress: (CGFloat) -> Void = { _ in }
    var onRelease: ((ReaderPageTurn?) -> Void)? = nil
    var onTouchActivity: ((Bool) -> Void)? = nil

    func makeCoordinator() -> ReaderPagingPanHandler {
        ReaderPagingPanHandler(
            pageDirection: pageDirection,
            isEnabled: isEnabled,
            onTurn: onTurn,
            onProgress: onProgress,
            onRelease: onRelease,
            onTouchActivity: onTouchActivity
        )
    }

    func makeUIView(context: Context) -> ReaderPagingHostView {
        let view = ReaderPagingHostView()
        view.isUserInteractionEnabled = false
        view.onWindowAvailable = { [weak handler = context.coordinator] window in
            handler?.installIfNeeded(on: window)
        }
        return view
    }

    func updateUIView(_ uiView: ReaderPagingHostView, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.pageDirection = pageDirection
        context.coordinator.onTurn = onTurn
        context.coordinator.onProgress = onProgress
        context.coordinator.onRelease = onRelease
        context.coordinator.onTouchActivity = onTouchActivity
        if let window = uiView.window { context.coordinator.installIfNeeded(on: window) }
    }

    static func dismantleUIView(_ uiView: ReaderPagingHostView, coordinator: ReaderPagingPanHandler) {
        uiView.onWindowAvailable = nil
        coordinator.uninstall()
    }
}

/// UIKit calls this after the representable actually joins a window. That is
/// the first reliable point to install the reader-wide recognizer, rather
/// than waiting for a later SwiftUI state change such as a pill tap.
private final class ReaderPagingHostView: UIView {
    var onWindowAvailable: ((UIWindow) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window { onWindowAvailable?(window) }
    }
}

#if DEBUG
struct ChromeCopyAuditFixture: View {
    @Environment(\.readerPalette) private var palette
    @State private var callbacks = 0
    @State private var open = false
    @State private var bookmarked = false
    var body: some View {
        VStack {
            ReaderMenuStack(bookmarked: bookmarked, positionedReference: "Original %lld %@ اسم", palette: palette,
                onContents: { callbacks += 1 }, onSaved: { callbacks += 1 }, onSettings: { callbacks += 1 },
                onBookmark: { bookmarked.toggle(); callbacks += 1 }, onSearch: { callbacks += 1 })
            ReaderBottomCircles(menuOpen: open, palette: palette, onClose: { callbacks += 1 }, onMenu: { open.toggle(); callbacks += 1 })
        }.padding(24)
        .overlay(alignment: .topTrailing) {
            Text(String(callbacks)).font(.caption2).accessibilityIdentifier("chromeAudit.callbacks").allowsHitTesting(false)
        }
    }
}
#endif

#if DEBUG
private struct ReaderOfflineFixtureTransport: OfflineDownloadTransport {
    let bytes: Data
    func download(from url: URL, resumingFrom offset: Int64, progress: @Sendable @escaping (Double) -> Void) async throws -> Data {
        progress(1)
        return bytes
    }
    func cancel() async {}
    func lastStatusCode() async -> Int { 200 }
}

@MainActor
struct ReaderOpeningFixture: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var reader: ReaderModel?
    @State private var connected = false
    @State private var requests: [String] = []
    let failure: String

    var body: some View {
        Button("Open saved position") {
            connected = failure == "none"
            if connected {
                environment.preferences.setSeparateReaderTheme(true)
                environment.preferences.setReaderTheme(.dark)
            }
            requests = []
            let page = ContentsNavigationFixture.page("57")
            let position = ReadingPosition(anchor: .init(provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "57"),
                contentVersion: page.contentVersion!, volumeId: "1", pageKey: page.pageKey!, displayPageIndex: 3,
                rawPageOffset: 60, normalizedOffset: 0.4, layoutSignature: "ls1:fixture", updatedAt: 1)
            let model = ReaderModel(convex: ConvexClientWithAuth(deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider()),
                collectionSlug: "bukhari", collectionName: "Bukhari", language: "en", isSignedIn: { false },
                openPosition: position, targetSource: .continueReading)
            model.outlineFetchForUITest = {
                requests.append("outline")
                if failure == "stall" {
                    try await Task.sleep(for: .seconds(6))
                    throw URLError(.timedOut)
                }
                if !connected && failure == "outline" { throw URLError(.notConnectedToInternet) }
                return CollectionOutlineResult(volumes: [.init(volumeId: "1", title: "Volume 1", hadithCount: 100)])
            }
            model.pageFetchForUITest = { index, volume, target in
                if let target { requests.append("\(volume):\(index):\(target)") }
                if !connected { throw URLError(.badServerResponse) }
                return ContentsNavigationFixture.page(target ?? "1")
            }
            model.searchForUITest = { _ in
                [EnglishSearchResult(hadithId: "fixture-58", canonicalId: "sunnah_now:bukhari:58", collectionSlug: "bukhari",
                    providerHadithId: "58", referenceDisplay: "Bukhari 58", snippet: "Show Mercy today. SHOW MERCY tomorrow.")]
            }
            reader = model
            model.start()
        }
        .accessibilityIdentifier("opening.source")
        .fullScreenCover(isPresented: Binding(get: { reader != nil }, set: { if !$0 { reader = nil } })) {
            if let reader {
                ReaderView.fixture(model: reader)
                    .interactiveDismissDisabled()
                    .overlay(alignment: .bottomTrailing) {
                        VStack {
                            Text(requests.joined(separator: "|")).accessibilityIdentifier("opening.requests")
                            if let position = reader.restoredPosition {
                                Text(verbatim: "\(reader.pageIndex):\(position.anchor.providerHadithId):\(position.normalizedOffset)")
                                    .accessibilityIdentifier("opening.position")
                            }
                            if !connected {
                                Button("Restore connection") { connected = true }
                                    .accessibilityIdentifier("opening.reconnect")
                            }
                        }.font(.caption2).padding(.bottom, 80)
                    }
            }
        }
    }
}

struct ContentsNavigationFixture: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showReader = true
    @State private var model: ReaderModel
    @State private var library: UserLibraryModel
    @State private var release: (() -> Void)?
    @State private var releaseTarget: (() -> Void)?
    @State private var requests = ""
    @State private var readerRevision = 0
    @State private var edgeReady = false
    @State private var offlineReady = false
    @State private var continuePosition: ReadingPosition?
    @State private var continueDiagnostic = "idle"
    @State private var continueClosed = "unclosed"
    @State private var continueStoreURL: URL?
    @State private var edgeStore: ReaderPageContentStore?
    @State private var fixtureOfflineStore: OfflineStore?

    init() {
        let convex = ConvexClientWithAuth(deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider())
        let isContinueFixture = ProcessInfo.processInfo.environment["PAGING_CONTINUE"] == "1"
        let storeURL = isContinueFixture ? FileManager.default.temporaryDirectory.appendingPathComponent("reader-continue-\(UUID().uuidString).sqlite") : nil
        _continueStoreURL = State(initialValue: storeURL)
        let library = UserLibraryModel(guestData: GuestDataStore(inMemory: !isContinueFixture, storeURL: storeURL))
        library.refresh()
        let isEdgeFixture = ProcessInfo.processInfo.environment["PAGING_EDGES"] == "1"
        let isOfflineFixture = ProcessInfo.processInfo.environment["PAGING_OFFLINE"] == "1"
        _fixtureOfflineStore = State(initialValue: isOfflineFixture ? Self.makeOfflineStore() : nil)
        let store: ReaderPageContentStore? = isEdgeFixture ? ReaderPageContentStore { request in
            Self.edgePage(volume: request.volume, index: request.index)
        } : nil
        _edgeStore = State(initialValue: store)
        let model = ReaderModel(convex: convex, collectionSlug: "bukhari", collectionName: "Original %@ مصدر", language: "en", isSignedIn: { false }, library: library, pageStore: store)
        _library = State(initialValue: library)
        if isContinueFixture {
            model.seedForUITest(volumes: [OutlineVolume(volumeId: "1", title: "Continue volume", hadithCount: 11)], selectedVolumeId: "1")
            model.seedPagesForUITest([Self.continuePage()])
        } else if isOfflineFixture {
            model.seedForUITest(volumes: [OutlineVolume(volumeId: "2", title: "Offline volume", hadithCount: 11)], selectedVolumeId: "2")
        } else if isEdgeFixture {
            model.seedForUITest(volumes: (1...3).map { OutlineVolume(volumeId: String($0), title: "Volume \($0)", hadithCount: 2) }, selectedVolumeId: "2")
            model.seedPagesForUITest([Self.edgePage(volume: "2", index: 0), Self.edgePage(volume: "2", index: 1)])
            model.pageIndex = 1
        } else {
            model.seedForUITest(volumes: [OutlineVolume(volumeId: "1", title: "Original %@ مصدر", hadithCount: 100)], selectedVolumeId: "1")
        }
        if isEdgeFixture || isOfflineFixture || isContinueFixture {
            // The task below prepares the selected fixture before enabling it.
        } else if ProcessInfo.processInfo.environment["PAGING_RECENT"] == "1" {
            let fixturePages = (1...3).map { number in
                let base = Self.page(String(number))
                let original = base.items[0]
                let long = ReaderHadith(_id: original.internalId, provider: original.provider,
                    canonicalId: original.canonicalId, providerHadithId: original.providerHadithId,
                    collectionSlug: original.collectionSlug, volumeId: original.volumeId, chapterId: nil,
                    arabicText: String(repeating: "نَصّ الحديث الأصلي ", count: 110),
                    englishText: String(repeating: "Original bilingual reading text. ", count: 90),
                    narrator: nil, referenceDisplay: original.referenceDisplay, collectionName: original.collectionName,
                    chapterName: nil, authenticity: original.authenticity)
                return ReaderPageResult(items: [long], page: number, pageSize: 1, totalPages: 3, hasMore: number < 3,
                    contentVersion: "cv1:paging", paginationVersion: 1, pageKey: "pg1:paging\(number)")
            }
            model.seedPagesForUITest(ProcessInfo.processInfo.environment["PAGING_PENDING"] == "1" ? [fixturePages[0]] : fixturePages)
            if ProcessInfo.processInfo.environment["PAGING_TRANSLATION_GROWTH"] == "1" {
                model.seedQ1TranslationForUITest(id: Self.page("1").items[0].internalId, state: .loaded(Self.growthTranslation(long: false)), allowance: nil)
            }
        } else if ProcessInfo.processInfo.environment["A5_CONTROLS_ONLY"] == "1" {
            model.seedPagesForUITest([Self.page("1"), Self.page("2"), Self.page("57")])
            model.pageIndex = 2
            model.chromeVisible = true
        } else {
            model.seedPagesForUITest([Self.page("1", more: true)])
        }
        _model = State(initialValue: model)
    }

    static func continuePage() -> ReaderPageResult {
        let tall = ProcessInfo.processInfo.environment["PAGING_CONTINUE_TALL"] == "1"
        let rows = (1...11).map { number in
            let original = page(String(number)).items[0]
            return ReaderHadith(_id: original.internalId, provider: original.provider, canonicalId: original.canonicalId,
                providerHadithId: original.providerHadithId, collectionSlug: original.collectionSlug, volumeId: "1", chapterId: nil,
                arabicText: number == 1 && tall ? String(repeating: "نص عربي طويل ", count: 140) : "نص عربي \(number)",
                englishText: "Continue fixture translation \(number).", narrator: nil, referenceDisplay: "Bukhari \(number)",
                collectionName: original.collectionName, chapterName: nil, authenticity: original.authenticity)
        }
        return ReaderPageResult(items: rows, page: 1, pageSize: rows.count, totalPages: 1, hasMore: false,
            contentVersion: "cv1:continue", paginationVersion: 1, pageKey: "pg1:continue")
    }

    static func growthTranslation(long: Bool) -> ReaderTranslation {
        ReaderTranslation(translationId: "fixture-growth", translation: long
            ? String(repeating: "Expanded private translation. ", count: 80) : "Short private translation.",
            confidence: nil, riskFlags: [], glossaryNotes: [], source: "official", sourceLabel: "Official",
            aiModel: nil, groundingUsed: false, citations: [], sourceReferenceUrl: nil, cached: true)
    }

    static func makeOfflineStore() -> OfflineStore {
        let version = String(repeating: "a", count: 64)
        let license = """
        {"sourceKey":"sunnah_now","sourceName":"Sunnah.now","sourceUrl":"https://sunnah.now", \
        "terms":{"kind":"verified","licenseName":"Sunnah.now early-access data grant", \
        "licenseUrl":"https://github.com/sunnah-now/database","permitsDisplay":true, \
        "permitsRedistribution":false,"permitsOfflineDistribution":true,"verifiedAt":1700000000000}}
        """
        let rows = (1...11).map { number in
            """
            {"canonicalId":"sunnah_now:bukhari:\(number)","provider":"sunnah_now","collectionSlug":"bukhari", \
            "providerHadithId":"\(number)","volumeId":"2","arabicText":"نص \(number)", \
            "referenceDisplay":"Sahih al-Bukhari · Hadith \(number)","collectionName":"Sahih al-Bukhari", \
            "authenticity":{"kind":"collection_scope","normalizedGrade":"sahih","claimScope":"collection", \
            "sourceLabel":"Documented Sahih collection","sourceName":"Sunnah.now", \
            "sourceUrl":"https://sunnah.now","verificationMethod":"manual_collection_mapping"}}
            """
        }.joined(separator: ",")
        let bytes = Data("""
            {"format":"hadithly-base-dump","schemaVersion":1,"collectionSlug":"bukhari", \
            "collectionName":"Sahih al-Bukhari","contentVersion":"od1:\(version)", \
            "generatedAt":1700000000000,"license":\(license),"hadiths":[\(rows)]}
            """.utf8)
        let manifestData = Data("""
            {"format":"hadithly-offline-manifest","schemaVersion":1,"kind":"base","collectionSlug":"bukhari", \
            "contentVersion":"od1:\(version)","byteSize":\(bytes.count), \
            "sha256":"\(OfflineDumpValidation.sha256Hex(bytes))","minAppVersion":"0.1.0", \
            "generatedAt":1700000000000,"license":\(license),"compatiblePacks":[], \
            "downloadUrl":"https://example.invalid/bukhari.json"}
            """.utf8)
        let manifest = try! JSONDecoder().decode(OfflineManifest.self, from: manifestData)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("reader-offline-fixture-\(UUID().uuidString)")
        let store = OfflineStore(rootURL: root, transport: ReaderOfflineFixtureTransport(bytes: bytes), appVersion: "0.1.0",
            manifestProvider: { _ in OfflineManifestsResponse(bases: [manifest], packs: []) })
        store.noteManifests(bases: [manifest])
        return store
    }

    static func edgePage(volume: String, index: Int) -> ReaderPageResult {
        let number = "\(volume)0\(index + 1)"
        let source = page(number).items[0]
        let hadith = ReaderHadith(_id: "edge-" + number, provider: source.provider,
            canonicalId: "sunnah_now:bukhari:" + number, providerHadithId: number,
            collectionSlug: "bukhari", volumeId: volume, chapterId: nil,
            arabicText: String(repeating: "نص تجريبي \(number) ", count: 25),
            englishText: String(repeating: "Controlled page \(number). ", count: 20), narrator: nil,
            referenceDisplay: "Bukhari \(number)", collectionName: source.collectionName,
            chapterName: nil, authenticity: source.authenticity)
        return ReaderPageResult(items: [hadith], page: index + 1, pageSize: 1, totalPages: 2,
            hasMore: index == 0, contentVersion: "cv1:edge-\(volume)-\(index)", paginationVersion: 1,
            pageKey: "pg1:edge-\(volume)-\(index)")
    }

    static func page(_ number: String, more: Bool = false, narrator: String? = nil) -> ReaderPageResult {
        let hadith = ReaderHadith(_id: "fixture-" + number, provider: "sunnah_now", canonicalId: "sunnah_now:bukhari:" + number, providerHadithId: number, collectionSlug: "bukhari", volumeId: "1", chapterId: nil, arabicText: "نص تجريبي %@", englishText: "Controlled original %@ text " + number, narrator: narrator, referenceDisplay: "Original %@ " + number, collectionName: "Original %@ مصدر", chapterName: nil, authenticity: ReaderAuthenticity(kind: "unknown", normalizedGrade: "unknown", claimScope: "hadith", sourceLabel: "Original %@", sourceName: "Fixture", sourceUrl: "", verificationMethod: "fixture"))
        return ReaderPageResult(items: [hadith], page: number == "57" ? 3 : number == "2" ? 2 : 1, pageSize: 1, totalPages: 3, hasMore: more, contentVersion: "cv1:contents-\(number)", paginationVersion: 1, pageKey: "pg1:contents-\(number)")
    }

    var body: some View {
        if ProcessInfo.processInfo.environment["PAGING_CONTINUE"] == "1" {
            Button("Continue fixture") {
                guard let storeURL = continueStoreURL else { return }
                let reopenedLibrary = UserLibraryModel(guestData: GuestDataStore(storeURL: storeURL))
                reopenedLibrary.refresh()
                if reopenedLibrary.progress(for: "bukhari")?.position == nil {
                    let probe = GuestDataStore(storeURL: storeURL)
                    let drafts = probe.progressDrafts()
                    continueDiagnostic = "no-position closed=\(continueClosed) disk=\(drafts.count)|\(drafts.first { $0.collectionSlug == "bukhari" }?.position != nil)"
                    return
                }
                guard let position = reopenedLibrary.progress(for: "bukhari")?.position else {
                    continueDiagnostic = "no-position closed=\(continueClosed)"
                    return
                }
                continueDiagnostic = String(format: "restored %.4f|%@|raw %.1f", position.normalizedOffset,
                    position.anchor.providerHadithId, position.rawPageOffset)
                continuePosition = position
                library = reopenedLibrary
                let convex = ConvexClientWithAuth(deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider())
                let reopened = ReaderModel(convex: convex, collectionSlug: "bukhari", collectionName: "Bukhari",
                    language: "en", isSignedIn: { false }, library: reopenedLibrary, openPosition: position, targetSource: .continueReading)
                reopened.seedForUITest(volumes: [OutlineVolume(volumeId: "1", title: "Continue volume", hadithCount: 11)], selectedVolumeId: "1")
                reopened.pageFetchForUITest = { _, _, _ in Self.continuePage() }
                model = reopened
                readerRevision += 1
                showReader = true
                Task { await reopened.startContinueForUITest() }
            }.accessibilityIdentifier("paging.continue")
            Text(verbatim: continueDiagnostic).accessibilityIdentifier("paging.continueDiagnostics")
            .onChange(of: showReader) { _, shown in
                guard !shown, continueDiagnostic == "idle", let storeURL = continueStoreURL else { return }
                let probe = GuestDataStore(storeURL: storeURL)
                let memory = library.progress(for: "bukhari")?.position
                let disk = probe.progressDrafts().first { $0.collectionSlug == "bukhari" }
                continueDiagnostic = "closed mem:\(memory != nil) disk:\(disk?.position != nil)" + (memory.map { String(format: " fraction %.4f raw %.1f", $0.normalizedOffset, $0.rawPageOffset) } ?? "")
            }
                .fullScreenCover(isPresented: $showReader) { reader.interactiveDismissDisabled() }
        } else if ProcessInfo.processInfo.environment["A5_CORE_SAVED"] == "1" {
            ReaderSavedShortcutSheet(onOpen: { ref in
                model.jumpToHadith(volumeId: ref.volumeId, hadithNumber: ref.hadithNumber ?? "57")
                showReader = true
            }, onEdit: {})
            .environment(library)
            .environment(\.locale, Locale(identifier: "en"))
            .fullScreenCover(isPresented: $showReader) { reader }
        } else if ProcessInfo.processInfo.environment["PAGING_OFFLINE"] == "1" {
            Color.clear.fullScreenCover(isPresented: $showReader) { reader.interactiveDismissDisabled() }
        } else if ProcessInfo.processInfo.environment["A5_RETURN"] == "1" {
            Text("Controlled reader return").accessibilityIdentifier("a5.returned")
                .fullScreenCover(isPresented: $showReader) { reader.interactiveDismissDisabled() }
        } else { reader }
    }

    private var reader: some View {
        ReaderView.fixture(model: model)
            .id(readerRevision)
            .environment(library)
            .environment(\.locale, Locale(identifier: ProcessInfo.processInfo.environment["A5_LOCALE"] ?? "en"))
            .environment(\.layoutDirection, LocaleFallback.isRTL(ProcessInfo.processInfo.environment["A5_LOCALE"] ?? "en") ? .rightToLeft : .leftToRight)
            .dynamicTypeSize(ProcessInfo.processInfo.environment["A5_LARGE_TEXT"] == "1" ? .accessibility5 : .large)
            .overlay(alignment: .bottomTrailing) {
                VStack {
                    if ProcessInfo.processInfo.environment["PAGING_RECENT"] == "1" {
                        Button("Recreate reader") { readerRevision += 1 }.accessibilityIdentifier("paging.recreate")
                        Button("Larger text") { environment.preferences.setArabicFontSize(40); environment.preferences.setTranslationFontSize(22) }
                            .accessibilityIdentifier("paging.grow")
                        if ProcessInfo.processInfo.environment["PAGING_JUSTIFY_TEST"] == "1" {
                            Button("Justify") {
                                let preferences = environment.preferences.preferences
                                if ProcessInfo.processInfo.environment["PAGING_ARABIC_JUSTIFY"] == "1" {
                                    environment.preferences.setArabicType(font: preferences.arabicFont, size: preferences.arabicFontSize, justified: true)
                                } else {
                                    environment.preferences.setTranslationType(font: preferences.translationFont, size: preferences.translationFontSize, justified: true)
                                }
                            }.accessibilityIdentifier("paging.justify")
                            Button("No justification") {
                                let preferences = environment.preferences.preferences
                                if ProcessInfo.processInfo.environment["PAGING_ARABIC_JUSTIFY"] == "1" {
                                    environment.preferences.setArabicType(font: preferences.arabicFont, size: preferences.arabicFontSize, justified: false)
                                } else {
                                    environment.preferences.setTranslationType(font: preferences.translationFont, size: preferences.translationFontSize, justified: false)
                                }
                            }.accessibilityIdentifier("paging.resetJustify")
                        }
                        if ProcessInfo.processInfo.environment["PAGING_FONT_TEST"] == "1" {
                            Button("Literata") { environment.preferences.setTranslationFont(.literata) }
                                .accessibilityIdentifier("paging.translationFont")
                            Button("System font") { environment.preferences.setTranslationFont(.system) }
                                .accessibilityIdentifier("paging.systemFont")
                            Button("Translation margins") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(font: preferences.translationFont, size: preferences.translationFontSize, margin: 24)
                            }.accessibilityIdentifier("paging.translationMargin")
                            Button("No margins") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(font: preferences.translationFont, size: preferences.translationFontSize, margin: 0)
                            }.accessibilityIdentifier("paging.resetTranslationMargin")
                            Button("Character spacing") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(font: preferences.translationFont, size: preferences.translationFontSize, tracking: 10)
                            }.accessibilityIdentifier("paging.translationTracking")
                            Button("No character spacing") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(font: preferences.translationFont, size: preferences.translationFontSize, tracking: 0)
                            }.accessibilityIdentifier("paging.resetTranslationTracking")
                            Button("Word spacing") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(font: preferences.translationFont, size: preferences.translationFontSize, wordSpacing: 40)
                            }.accessibilityIdentifier("paging.translationWordSpacing")
                            Button("No word spacing") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setTranslationType(font: preferences.translationFont, size: preferences.translationFontSize, wordSpacing: 0)
                            }.accessibilityIdentifier("paging.resetTranslationWordSpacing")
                            Button("Arabic margins") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setArabicType(font: preferences.arabicFont, size: preferences.arabicFontSize, margin: 24)
                            }.accessibilityIdentifier("paging.arabicMargin")
                            Button("No Arabic margins") {
                                let preferences = environment.preferences.preferences
                                environment.preferences.setArabicType(font: preferences.arabicFont, size: preferences.arabicFontSize, margin: 0)
                            }.accessibilityIdentifier("paging.resetArabicMargin")
                        }
                        if ProcessInfo.processInfo.environment["PAGING_TRANSLATION_GROWTH"] == "1" {
                            Button("Expand translation") {
                                model.seedQ1TranslationForUITest(id: Self.page("1").items[0].internalId, state: .loaded(Self.growthTranslation(long: true)), allowance: nil)
                            }.accessibilityIdentifier("paging.expandTranslation")
                        }
                    }
                    if let position = continuePosition {
                        Text("\(position.anchor.providerHadithId)|\(position.normalizedOffset)|\(position.rawPageOffset)|\(position.layoutSignature)")
                            .accessibilityIdentifier("paging.persisted")
                    }
                    Text(String(model.pageIndex)).accessibilityIdentifier("paging.page")
                    if ProcessInfo.processInfo.environment["PAGING_NATIVE_CURL_MISSING"] == "1" {
                        Text(model.renderedNeighbor(.next) == nil ? "missing" : "ready")
                            .accessibilityIdentifier("paging.nativeNext")
                    }
                    Text((edgeStore == nil || edgeReady) && (fixtureOfflineStore == nil || offlineReady) && model.verticalLanding == nil ? "ready" : "landing").accessibilityIdentifier("paging.ready")
                    if edgeStore != nil || fixtureOfflineStore != nil {
                        Text("\(model.selectedVolumeId ?? "-"):\(model.pageIndex)").accessibilityIdentifier("paging.location")
                        Text(model.chromeVisible ? "visible" : "hidden").accessibilityIdentifier("paging.chromeState")
                    }
                    Text(requests).accessibilityIdentifier("a5.requests")
                    if ProcessInfo.processInfo.environment["A5_CORE_SAVED"] == "1" {
                        Text(verbatim: "b:\(library.bookmarks.count)|f:\(library.favorites.count)|n:\(library.notes.count)|rows:\(library.savedItems.count)|note:\(library.notes.first?.noteContent ?? "")").accessibilityIdentifier("a5.savedState")
                    }
                    Text(verbatim: "loading:\(model.isLoadingPage)")
                        .accessibilityIdentifier("a5.loading")
                    if let releaseTarget { Button("Release target") { releaseTarget() }.accessibilityIdentifier("a5.releaseTarget") }
                    if let release {
                        if ProcessInfo.processInfo.environment["PAGING_PENDING"] == "1" {
                            Button("Release page") { release() }.accessibilityIdentifier("paging.release")
                        } else {
                            Button("Release old page") { release() }.accessibilityIdentifier("a5.release")
                        }
                    }
                }.font(.caption2).dynamicTypeSize(.large).padding(.bottom, 160)
            }
            .task {
                if ProcessInfo.processInfo.environment["PAGING_CONTINUE"] == "1" {
                    environment.preferences.setReadingDirection(.ltr)
                    environment.preferences.setTranslationLocale("en")
                    if ProcessInfo.processInfo.environment["PAGING_QUICK_SIZE"] == "1" {
                        environment.preferences.setArabicFontSize(26)
                        environment.preferences.setTranslationFontSize(16)
                        _ = environment.preferences.setVisibility(arabic: true, translation: true)
                    }
                    return
                }
                if let fixtureOfflineStore {
                    environment.preferences.setReadingDirection(.ltr)
                    model.pageFetchForUITest = { _, _, _ in
                        requests += "|live-fetch"
                        throw OfflineFetchTimeout.timedOut
                    }
                    guard fixtureOfflineStore.enqueue(slug: "bukhari", kind: "base", locale: nil) == .started else { return }
                    for _ in 0..<200 where fixtureOfflineStore.registry.record(for: "bukhari").activeBase == nil {
                        try? await Task.sleep(for: .milliseconds(10))
                    }
                    guard let first = fixtureOfflineStore.offlinePage(slug: "bukhari", volumeId: "2", page: 0, locale: nil),
                          first.totalPages == 2 else { return }
                    model.offlineStore = fixtureOfflineStore
                    model.seedPagesForUITest([first])
                    offlineReady = true
                    return
                }
                if let edgeStore {
                    if ProcessInfo.processInfo.environment["PAGING_DEVICE_SCHEME"] == "1" {
                        environment.preferences.setTheme(.light)
                        environment.preferences.selectReaderPreset(.paper)
                        environment.preferences.setReaderAppearance(.device)
                    }
                    model.navigationTraceForUITest = { event in
                        requests += "|" + event
                        guard event == "drag-start", ProcessInfo.processInfo.environment["PAGING_EDGES_INTERRUPT"] == "1" else { return }
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(100))
                            model.selectVolume("3")
                            requests += "|interrupt-select"
                        }
                    }
                    let rtl = ProcessInfo.processInfo.environment["PAGING_EDGES_RTL"] == "1"
                    environment.preferences.setReadingDirection(rtl ? .rtl : .ltr)
                    environment.preferences.setTranslationLocale("en")
                    for volume in ["1", "2", "3"] {
                        for index in 0...1 {
                            if volume == "3" && ProcessInfo.processInfo.environment["PAGING_NATIVE_CURL_MISSING"] == "1" { continue }
                            _ = try? await edgeStore.load(.init(collection: "bukhari", volume: volume, index: index))
                        }
                    }
                    model.notifyPreparedPagesForUITest()
                    if ProcessInfo.processInfo.environment["PAGING_JUMP"] == "1" { model.chromeVisible = true }
                    edgeReady = true
                    return
                }
                if ProcessInfo.processInfo.environment["PAGING_RECENT"] == "1" {
                    environment.preferences.setReadingDirection(.ltr)
                    environment.preferences.setTranslationLocale("en")
                    environment.preferences.setArabicFontSize(26)
                    environment.preferences.setTranslationFontSize(16)
                }
                model.navigationTraceForUITest = { requests += "|" + $0 }
                model.pageFetchForUITest = { _, _, target in
                    requests += target ?? "prefetch"
                    if let target {
                        return await withCheckedContinuation { continuation in
                            releaseTarget = { continuation.resume(returning: Self.page(target)); releaseTarget = nil }
                        }
                    }
                    return await withCheckedContinuation { continuation in
                        release = {
                            let base = Self.page("2")
                            let page = ProcessInfo.processInfo.environment["PAGING_PENDING"] == "1"
                                ? ReaderPageResult(items: base.items, page: 2, pageSize: 1, totalPages: 3, hasMore: true,
                                                   contentVersion: "cv1:paging", paginationVersion: 1, pageKey: "pg1:paging2")
                                : base
                            continuation.resume(returning: page)
                            release = nil
                        }
                    }
                }
                model.prefetchForwardIfNeeded()
            }
    }
}
#endif

#if DEBUG
@MainActor
struct ReaderTypeSizingFixture: View {
    @State private var preferences = ReaderPreferences()
    @State private var model: ReaderModel
    init() {
        let convex = ConvexClientWithAuth(deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider())
        let model = ReaderModel(convex: convex, collectionSlug: "bukhari", collectionName: "Controlled", language: "en", isSignedIn: { false })
        _model = State(initialValue: model)
    }
    var body: some View {
        VStack {
            ReaderVolumeHeaderView(volume: OutlineVolume(volumeId: "1", title: "Fixture volume", hadithCount: 1),
                                   palette: .dark, volumeNumber: 1, typeScale: preferences.headingTypeScale)
            ReaderVolumeCornerLabel(text: "Fixture volume", palette: .dark, typeScale: preferences.headingTypeScale)
            ReaderChapterHeader(title: "Fixture chapter", arabicTitle: nil, arabicVisible: false, palette: .dark,
                                typeScale: preferences.headingTypeScale)
            HadithBlock(model: model, hadith: ContentsNavigationFixture.page("57", narrator: "Narrated by the fixture").items[0],
                        translationState: nil, language: "en", arabicFontSize: 26, preferences: preferences,
                        palette: .dark, onRetry: {}, onShowPaywall: {})
            HStack {
                Button("14") { preferences.translationFontSize = 14 }.accessibilityIdentifier("a5.type.small")
                Button("22") { preferences.translationFontSize = 22 }.accessibilityIdentifier("a5.type.large")
                Text(String(preferences.translationFontSize)).accessibilityIdentifier("a5.type.value")
            }
        }.padding(22).background(Color.black)
            .onAppear { preferences.arabicVisible = false; preferences.translationFontSize = 14 }
    }
}
#endif
