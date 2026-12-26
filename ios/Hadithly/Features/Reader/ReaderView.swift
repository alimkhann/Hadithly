import AVFoundation
import ClerkConvex
import ClerkKit
import ConvexMobile
import CryptoKit
import SwiftUI
import UIKit
import os

struct ReaderTurnWitness {
    weak var scene: UIWindowScene?
    let generation: Int
    let bindingRevision: Int
    let originID: String
}

@MainActor @Observable
final class ReaderSceneryMotion {
    nonisolated static let defaultDim = 0.35

    nonisolated static func displayDim(isReader: Bool, appDim: Double, readerDim: Double) -> Double {
        let value = isReader ? readerDim : appDim
        return value.isFinite ? min(1, max(0, value)) : (isReader ? defaultDim : 0)
    }

    nonisolated static let travelLimit: CGFloat = 280
    nonisolated static let retainedScrollLimit: CGFloat = 1400

    @ObservationIgnored private var recent: [String] = []
    private var offsets: [String: CGFloat] = [:]

    func record(_ offset: CGFloat, pageID: String) {
        guard offset.isFinite else { return }
        let actual = min(Self.retainedScrollLimit, max(0, offset)).rounded(.toNearestOrAwayFromZero)
        guard offsets[pageID] != actual else { return }
        offsets[pageID] = actual
        recent.removeAll { $0 == pageID }
        recent.append(pageID)
        if recent.count > 3 { offsets.removeValue(forKey: recent.removeFirst()) }
    }

    func offset(for pageID: String?) -> CGFloat { pageID.flatMap { offsets[$0] } ?? 0 }
}

struct ReaderSceneryParallax {
    static let heightFraction: CGFloat = 0.56
    static let visibility: Double = 0.52

    static func height(_ viewport: CGFloat) -> CGFloat { min(640, max(0, viewport) * heightFraction) }

    let translation: CGFloat
    let overscan: CGFloat
    let headerTranslation: CGFloat

    init(offset: CGFloat, height: CGFloat, stationary: Bool) {
        let extent = max(0, height)
        overscan = min(extent * 0.45, ReaderSceneryMotion.travelLimit * 0.48)
        let scrolled = offset.isFinite ? max(0, offset) : 0
        translation = stationary ? 0 : -min(overscan, scrolled * 0.48)
        let progress = min(1, max(0, (scrolled - overscan / 0.48) / max(1, extent * 1.6)))
        headerTranslation = stationary ? 0 : -extent * progress * progress * (3 - 2 * progress)
    }
}

struct ReaderScenicBackground: View {
    let offset: CGFloat
    let stationary: Bool
    @Environment(\.readerPalette) private var palette

    var body: some View {
        GeometryReader { viewport in
            let height = ReaderSceneryParallax.height(viewport.size.height)
            let parallax = ReaderSceneryParallax(
                offset: offset, height: height,
                stationary: stationary || ProcessInfo.processInfo.isLowPowerModeEnabled)
            WadiRumBackdrop(unshaded: true, isReader: true)
                .frame(width: viewport.size.width, height: height + parallax.overscan)
                .offset(y: parallax.translation)
                .frame(width: viewport.size.width, height: height, alignment: .top)
                .clipped()
                .compositingGroup()
                .mask {
                    LinearGradient(
                        stops: homeSceneryMaskStops(visibility: ReaderSceneryParallax.visibility),
                        startPoint: .top, endPoint: .bottom)
                }
                .offset(y: parallax.headerTranslation)
                .transaction { $0.animation = nil }
        }
        .background(palette.background)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ReaderPageScenery: View {
    let motion: ReaderSceneryMotion
    let pageID: String?
    let stationary: Bool

    var body: some View {
        ReaderScenicBackground(offset: motion.offset(for: pageID), stationary: stationary)
    }
}

/// The reader: a quiet dark page. Chrome (top bar, floating pills) hides on
/// tap; swiping turns pages. No edge-swipe back — closing is an explicit
/// action that returns to the Library tab.
struct ReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk: Clerk?
    @Environment(ReadingActivity.self) private var guestActivity: ReadingActivity?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.readerSystemDark) private var deviceSystemDark
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.readerOpeningCoverGeometry) private var openingCoverGeometry
    @Environment(\.openSavedReader) private var openSavedReader

    let collectionSlug: String
    let collectionName: String
    var openVolumeId: String?
    var openHadithNumber: String?
    var openPosition: ReadingPosition?
    var targetSource: ReaderTargetSource = .collection
    var reviewedLanding: ReviewedReferenceLanding?
    var installedTopicLanding: InstalledPublisherTopics.Landing?
    var guestPosition: GuestLayeredReadingPosition?
    var dailyTarget: DailyReaderTarget?
    var savedHadithId: String?
    var firstReadingAnchor: ReadingPositionAnchor?
    var savedReferenceProvider: String?

    private var reduceMotion: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PAGING_EDGES"] == "1",
            ProcessInfo.processInfo.environment["PAGING_EDGES_REDUCE_MOTION"] == "1"
        {
            return true
        }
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
        if AutomationContext.isActive, ProcessInfo.processInfo.environment["READER_SCENIC_SCROLL"] == "1" {
            return ProcessInfo.processInfo.environment["PAGING_NATIVE_CURL"] == "1" && !reduceMotion
        }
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
    private var fixtureSpeechLanguages: Set<String>?

    static func fixture(
        model: ReaderModel, preferences: ReaderPreferences? = nil, speechLanguages: Set<String>? = nil
    ) -> ReaderView {
        var view = ReaderView(collectionSlug: model.collectionSlug, collectionName: model.collectionName)
        view._model = State(initialValue: model)
        view.fixturePreferences = preferences
        view.fixtureSpeechLanguages = speechLanguages
        switch NativeFinishingFixtureView.readerScreen {
        case "reader-menu": view._showReaderMenu = State(initialValue: true)
        case "reader-contents": view._showIndex = State(initialValue: true)
        case "reader-jump": view._showPageJump = State(initialValue: true)
        case "reader-settings", "reader-arabic", "reader-translation", "reader-appearance":
            view._showSettings = State(initialValue: true)
        case "reader-saved": view._showSavedShortcut = State(initialValue: true)
        case "reader-search": view._showSearch = State(initialValue: true)
        case "reader-bookmark": view._showBookmarkPlacement = State(initialValue: true)
        default: break
        }
        return view
    }
    #endif

    static func localPreview(model: ReaderModel) -> ReaderView {
        var view = ReaderView(collectionSlug: model.collectionSlug, collectionName: model.collectionName)
        view._model = State(initialValue: model)
        return view
    }

    private var readingPreferences: ReaderPreferences {
        #if DEBUG
        if let fixturePreferences { return fixturePreferences }
        #endif
        var values = environment.preferences.preferences
        if let model {
            values.translationLocale = model.language
            values.arabicVisible = model.readingChannels.arabic
            values.translationVisible = model.readingChannels.translation
        }
        return values
    }

    @State private var model: ReaderModel?
    @State private var sceneryMotion = ReaderSceneryMotion()
    @AppStorage("scenery.reader.image") private var readerSceneryImage = true
    @AppStorage("scenery.app.image") private var appSceneryImage = true
    @State private var speechVoiceTags = Set<String>()

    private func refreshSpeechVoices() {
        let tags = SpeechTrack.nativeVoiceTags
        #if DEBUG
        if let fixtureSpeechLanguages {
            speechVoiceTags = Set(
                tags.filter {
                    fixtureSpeechLanguages.contains($0.split(separator: "-").first.map(String.init) ?? $0)
                })
            return
        }
        #endif
        speechVoiceTags = tags
    }
    @State private var showIndex = false
    @State private var showPageJump = false
    @State private var showSettings = false
    @State private var settingsLayoutChanged = false
    @State private var nativeCurlGestureRevision: Int?
    @State private var nativeTurnRequest: NativeReaderTurn?
    @State private var windowTurnWitness: ReaderTurnWitness?
    @State private var showReaderMenu = false
    @State private var showSearch = false
    @State private var showSavedShortcut = false
    @State private var showSavedOpenError = false
    @State private var showBookmarkPlacement = false
    @State private var showQuotaPaywall = false
    @State private var hadithModalPresented = false
    @State private var guestReadingPausedForMenu = false
    @State private var guestTurnReceiptGeneration = 0
    @State private var activityRevisionAtOpen: Int?
    @State private var orientation = ReaderOrientation()
    @State private var readerSafeInsets: UIEdgeInsets?
    @State private var cornerOrientation: UIInterfaceOrientation?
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
        (deviceSystemDark ?? (systemColorScheme == .dark)) ? .dark : .light
    }

    private var palette: ReaderPalette {
        ReaderPalette.resolved(palettePreferences, systemDark: deviceScheme == .dark)
    }

    private var preferredReaderScheme: ColorScheme? {
        ReaderPalette.preferredColorScheme(for: palettePreferences, systemDark: deviceScheme == .dark)
    }

    private var liveWindowSafeInsets: UIEdgeInsets? {
        if let insets = orientation.windowSafeInsets { return insets }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene =
            scenes.first { $0.activationState == .foregroundActive }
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
        .nativeAppearanceBoundary(preferredScheme: preferredReaderScheme, statusHidden: model.map { !$0.chromeVisible })
        .environment(\.presentSavedUndo) { notice in
            withAnimation(chromeAnimation) { readerUndoNotice = notice }
        }
        .environment(\.readerTheme, readerTheme)
        .environment(\.readerSpeechVoiceTags, speechVoiceTags)
        .environment(\.readerPalette, palette)
        .environment(\.readerLocalAppearance, palettePreferences.localAppearance)
        .environment(\.readerSystemDark, deviceScheme == .dark)
        .preferredColorScheme(preferredReaderScheme)
        .task {
            activityRevisionAtOpen = boundActivityRevision
            if let model, model.isLocalPreview {
                model.start()
                return
            }
            if model == nil {
                model = ReaderModel(
                    convex: environment.convex,
                    collectionSlug: collectionSlug,
                    collectionName: collectionName,
                    language: environment.preferences.preferences.translationLocale,
                    isSignedIn: { clerk?.session != nil },
                    library: environment.library,
                    openVolumeId: openVolumeId,
                    openHadithNumber: openHadithNumber,
                    openPosition: openPosition,
                    targetSource: targetSource,
                    currentPreferences: { environment.preferences.readerSnapshot },
                    setReadingLanguage: environment.preferences.setTranslationLocale,
                    widthClass: horizontalSizeClass == .regular ? .regular : .compact,
                    pageStore: collectionSlug == DevelopmentContent.slug
                        || environment.offline.isPublishedCollection(collectionSlug)
                        ? nil : environment.readerPages
                )
                model?.reviewedLanding = reviewedLanding
                model?.installedTopicLanding = installedTopicLanding
                model?.guestPosition = guestPosition
                model?.dailyTarget = dailyTarget
                model?.firstReadingAnchor = firstReadingAnchor
                model?.savedHadithId = savedHadithId
                model?.savedReferenceProvider = savedReferenceProvider
                model?.updateReadingBinding(currentLibrarySession())
                model?.offlineStore = environment.offline
                model?.analytics = environment.analytics
                model?.beginMeasurement()
                model?.offlineLocale = environment.preferences.preferences.translationLocale
                model?.offlineProbeBaseURL = URL(string: environment.config.convexURL)
                model?.start()
            }
        }
        .onDisappear {
            invalidateGuestTurnReceipts()
            model?.endMeasurement()
            model?.saveCurrentProgress()
            model?.stop()
        }
        .onChange(of: clerk?.user?.id) { _, _ in
            model?.clearRecentPositions(restartLoading: true)
            model?.resetTranslationRequestsForAccount()
            model?.configurePublishedProfile(subject: currentLibrarySession()?.subject)
            showQuotaPaywall = false
        }
        .onChange(of: currentLibrarySession()) { _, session in
            model?.updateReadingBinding(session)
            model?.recheckPublishedAccount()
            model?.refreshLayeredAuthorization()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)
        ) { _ in
            if scenePhase == .active { refreshSpeechVoices() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                refreshSpeechVoices()
                model?.recheckPublishedAccount()
                if readerSafeInsets == nil { readerSafeInsets = liveWindowSafeInsets }
                model?.refreshLayeredAuthorization()
            } else {
                invalidateGuestTurnReceipts()
                speechVoiceTags = []
                model?.privateTranslation.close()
                model?.endViewportInteractions()
                model?.saveCurrentProgress()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScene.willDeactivateNotification)) { notification in
            // The native notification precedes a new SwiftUI Environment snapshot.
            guard let scene = notification.object as? UIWindowScene, scene === orientation.windowScene else { return }
            invalidateGuestTurnReceipts()
        }
        .onChange(of: readingActivityRevision) { _, _ in
            invalidateGuestTurnReceipts()
            guestReadingPausedForMenu = false
        }
        .onChange(of: model?.phase) { _, phase in
            if case .failed = phase {
                showIndex = false
                showSettings = false
                showPageJump = false
                showSearch = false
            }
        }
        .sheet(
            isPresented: $showIndex,
            onDismiss: {
                #if DEBUG
                model?.navigationTraceForUITest?("dismissed")
                #endif
            }
        ) {
            readerSheet {
                if let model, model.phase == .reading {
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
            readerSheet(
                paletteOverride: ReaderPalette.resolvedApp(palettePreferences, systemDark: deviceScheme == .dark)
            ) {
                if let model, model.phase == .reading {
                    ReaderSettingsSheet(
                        onLanguage: model.setLanguage, publishedLocales: model.publishedTranslationLocales,
                        reader: model
                    )
                    .task { await model.loadLayeredLocales() }
                }
            }
        }
        .sheet(isPresented: $showPageJump) {
            readerSheet {
                if let model, let volume = model.selectedVolumeId {
                    ReaderJumpSheet(model: model, volumeId: volume, pageIndex: model.activePageIndex)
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
                        searchesFawazNumbers: model.isLocalPreview,
                        layeredCoverage: model.isLayeredReading ? { await model.searchCoverage() } : nil,
                        meaning: model.canSearchMeaning
                            ? { text in
                                await model.searchMeaning(
                                    text, locale: uiLocale.language.languageCode?.identifier ?? "")
                            } : nil,
                        search: { text in try await model.searchReader(text: text) },
                        onOpen: { result in
                            if await model.openSearchResult(result) { showSearch = false }
                        }
                    )
                    .id(model.layeredSearchRevision)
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
                        guard let openSavedReader, let number = ref.hadithNumber,
                            !number.isEmpty, !ref.hadithId.isEmpty
                        else {
                            showSavedOpenError = true
                            return
                        }
                        model?.saveCurrentProgress()
                        showSavedShortcut = false
                        openSavedReader(ref)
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
                .alert("Could not open this collection", isPresented: $showSavedOpenError) {
                    Button("OK", role: .cancel) {}
                }
            }
        }
        // Bookmark placement is a centered modal dialog (round 7), rendered
        // as an overlay in readingView — not a bottom sheet.
        .fullScreenCover(isPresented: $showQuotaPaywall) {
            QuotaPaywallView(isReaderSheet: true) {
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    model?.retryTranslationsAfterPurchase()
                }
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
                .task(id: model.selectedVolumeId) {
                    if let volume = model.selectedVolumeId { await model.loadLayeredVolumeTitle(volume) }
                }
        }
    }

    private func openingView(recovery: (failure: ReaderModel.OpeningFailure, retry: () -> Void)? = nil) -> some View {
        GeometryReader { viewport in
            ScrollView {
                openingContent(viewport: viewport.size, recovery: recovery)
                    .padding(Theme.Spacing.xl)
                    .frame(maxWidth: .infinity, minHeight: viewport.size.height)
            }
        }
    }

    private func openingContent(
        viewport: CGSize, recovery: (failure: ReaderModel.OpeningFailure, retry: () -> Void)?
    ) -> some View {
        let measuredSize = openingCoverGeometry?.fittedSize(in: viewport)
        let coverWidth = measuredSize?.width ?? max(0, min(82, viewport.width - 2 * Theme.Spacing.xl))
        return VStack(spacing: Theme.Spacing.lg) {
            CollectionCover.catalog(slug: collectionSlug, boardOnly: openingCoverGeometry?.boardOnly ?? false)
                .frame(width: coverWidth, height: measuredSize?.height)
            Text(verbatim: LibraryEditionGroup.collectionDisplayTitle(for: collectionSlug, original: collectionName))
                .appFont(.title2, weight: .semibold)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("reader.opening.collection")
            if let recovery {
                Text(openingErrorTitle(recovery.failure))
                    .appFont(.headline)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityIdentifier("reader.opening.error")
                if recovery.failure == .connection {
                    Text("Check your connection and try again.")
                        .appFont(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
            } else {
                Text("Loading…")
                    .appFont(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("reader.loading")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.sm) { openingActions(retry: recovery?.retry) }
                VStack(spacing: Theme.Spacing.sm) { openingActions(retry: recovery?.retry) }
            }
        }
        .multilineTextAlignment(.center)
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
            .appFont(.subheadline, weight: .semibold)
            .foregroundStyle(palette.onInteractive)
            .frame(minWidth: 76, minHeight: 30)
        }
        .modifier(ReaderProminentPillStyle())
        .tint(palette.interactive)
        .clipShape(Capsule())
        .frame(minHeight: 44)
    }

    @ViewBuilder private func readingPageSurface(for pageID: String? = nil) -> some View {
        if reduceTransparency || !(palettePreferences.usesSeparateReaderTheme ? readerSceneryImage : appSceneryImage) {
            palette.background
        } else {
            ReaderPageScenery(
                motion: sceneryMotion, pageID: pageID,
                stationary: reduceMotion || voiceOverEnabled || dynamicTypeSize.isAccessibilitySize)
        }
    }

    private func applyScrollChromeIntent(_ visible: Bool, to model: ReaderModel) {
        guard scenePhase == .active, !readerModalPresented, !showReaderMenu, !pageSettling,
            !horizontalDragging, !voiceOverEnabled, !switchControlEnabled, !orientation.isResizing,
            model.verticalLanding == nil, model.chromeVisible != visible
        else { return }
        model.chromeVisible = visible
    }

    private func recordSceneryScroll(_ offset: CGFloat, for context: ReaderModel.RenderedPageContext) {
        guard palettePreferences.usesSeparateReaderTheme ? readerSceneryImage : appSceneryImage,
            !reduceTransparency, !reduceMotion, !voiceOverEnabled, !dynamicTypeSize.isAccessibilitySize,
            scenePhase == .active, !ProcessInfo.processInfo.isLowPowerModeEnabled
        else { return }
        sceneryMotion.record(offset, pageID: context.id)
    }

    private var boundActivityRevision: Int? {
        guard let scope = currentReadingActivityScope(clerk), let activity = guestActivity, activity.isBound(to: scope)
        else { return nil }
        return activity.bindingRevision
    }

    private var readingActivityRevision: Int? {
        guard let revision = boundActivityRevision, revision == activityRevisionAtOpen else { return nil }
        return revision
    }

    private var guestReadingAuthorized: Bool { readingActivityRevision != nil }

    private func guestReadingEligible(_ model: ReaderModel) -> Bool {
        guestReadingAuthorized && scenePhase == .active && !readerModalPresented && !showReaderMenu
            && !model.isLocalPreview && !model.currentPageHadiths.isEmpty
    }

    private func countsGuestReading(_ model: ReaderModel) -> Bool {
        !guestReadingPausedForMenu && guestReadingEligible(model)
    }

    private func invalidateGuestTurnReceipts() {
        guestTurnReceiptGeneration += 1
        windowTurnWitness = nil
    }

    private func pauseGuestReadingForMenu(_ model: ReaderModel) {
        guard guestReadingEligible(model) else { return }
        invalidateGuestTurnReceipts()
        guard !guestReadingPausedForMenu else { return }
        guestReadingPausedForMenu = true
        guestActivity?.readerVisible(false)
    }

    private func recordGuestPageInput(_ model: ReaderModel) {
        guard guestReadingEligible(model) else { return }
        if guestReadingPausedForMenu {
            guestReadingPausedForMenu = false
            guestActivity?.readerVisible(true)
        }
        guestActivity?.interact()
    }

    private func guestTurnWitness(_ model: ReaderModel) -> ReaderTurnWitness? {
        guard guestReadingEligible(model), let bindingRevision = readingActivityRevision,
            let scene = orientation.windowScene,
            scene.activationState == .foregroundActive,
            let originID = model.renderedCurrentPage()?.id
        else { return nil }
        return ReaderTurnWitness(
            scene: scene, generation: guestTurnReceiptGeneration, bindingRevision: bindingRevision, originID: originID)
    }

    private func recordGuestTurn(_ witness: ReaderTurnWitness?, in model: ReaderModel) {
        guard let witness, let scene = witness.scene, orientation.windowScene === scene,
            scene.activationState == .foregroundActive,
            guestTurnReceiptGeneration == witness.generation,
            readingActivityRevision == witness.bindingRevision,
            let destination = model.renderedCurrentPage(), destination.id != witness.originID
        else { return }
        recordGuestPageInput(model)
    }

    @discardableResult
    private func commitGuestAwarePage(
        _ destination: ReaderModel.RenderedPageContext, in model: ReaderModel, witness: ReaderTurnWitness?
    ) -> Bool {
        guard model.commitRenderedPage(destination) else { return false }
        recordGuestTurn(witness, in: model)
        return true
    }

    private func unpreparedGuestTurnReceipt(
        _ model: ReaderModel, target: ReaderModel.TurnTarget, witness: ReaderTurnWitness?
    ) -> (() -> Void)? {
        guard let witness, guestReadingPausedForMenu else { return nil }
        return { [weak model] in
            guard guestReadingPausedForMenu, let model, let destination = model.renderedCurrentPage() else { return }
            switch target {
            case .page(let volume, let index):
                guard destination.volume.volumeId == volume, destination.index == index else { return }
            case .volumeEdge(let volume, let edge):
                let index = edge == .first ? 0 : destination.payload.totalPages - 1
                guard destination.volume.volumeId == volume, destination.index == index else { return }
            case .jump:
                return
            }
            recordGuestTurn(witness, in: model)
        }
    }

    private func readingViewport(_ model: ReaderModel) -> some View {
        GeometryReader { viewport in
            ZStack {
                palette.background.ignoresSafeArea()

                if nativeCurlProbeEnabled, let current = model.renderedCurrentPage() {
                    nativeCurlPage(model, current: current)
                } else {
                    pageStrip(model, viewportWidth: viewport.size.width)
                }

                ZStack {
                    if model.chromeVisible || model.speechPassage != nil {
                        ReaderGlassGroup {
                            chromeOverlay(
                                model, topInset: windowSafeAreaInsets.top, bottomInset: windowSafeAreaInsets.bottom
                            )
                            .frame(width: viewport.size.width)
                        }
                        .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.98)))
                        .zIndex(1)
                    } else {
                        ReaderFocusedProgressObserver(
                            progress: scrollProgress, palette: palette, topInset: windowSafeAreaInsets.top
                        )
                        .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.92)))
                        .allowsHitTesting(false)
                    }
                }
                .animation(chromeAnimation, value: model.chromeVisible)

                ReaderUnfocusedProgressPills(
                    pageNumber: model.currentPageNumber, pageFill: 0,
                    volumeNumber: ReaderProgressBars.volumePosition(
                        selectedVolumeId: model.selectedVolumeId, volumes: model.volumes),
                    volumeCount: model.volumes.count, volumeFill: 0, palette: palette,
                    sourceBookLabel: model.currentSourceBookLabel,
                    sourceDivisionKey: model.sourceDivisionKey,
                    isPartialEdition: model.isReadingPartialEdition
                )
                .frame(width: viewport.size.width)
                .hidden().allowsHitTesting(false).accessibilityHidden(true)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: ReaderProgressHeaderHeightKey.self, value: [progressLayoutID: proxy.size.height])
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
                #if DEBUG
                if AutomationContext.isActive && ProcessInfo.processInfo.environment["READER_SCENIC_SCROLL"] == "1" {
                    let pose = ReaderSceneryParallax(
                        offset: sceneryMotion.offset(for: model.renderedCurrentPage()?.id),
                        height: ReaderSceneryParallax.height(viewport.size.height),
                        stationary: reduceMotion || voiceOverEnabled || dynamicTypeSize.isAccessibilitySize)
                    VStack {
                        Spacer()
                        Text(
                            String(
                                format: "%.1f|%.1f|%.1f", pose.translation, pose.headerTranslation,
                                ReaderSceneryParallax.height(viewport.size.height))
                        )
                        .font(.caption2)
                        .accessibilityIdentifier("reader.scenicPose")
                    }
                    .allowsHitTesting(false)
                }
                #endif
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
    }

    @ViewBuilder
    private func pendingTurnControl(_ model: ReaderModel) -> some View {
        if let pending = model.pendingTurn, pending.status != .presenting {
            HStack(spacing: Theme.Spacing.md) {
                if pending.status == .loading {
                    ProgressView()
                    Text("Loading page")
                } else {
                    Button("Retry") { model.retryPendingTurn() }
                }
                Button("Cancel") { model.cancelPendingTurn() }
            }
            .padding(Theme.Spacing.md)
            .readerControlSurface(in: Capsule())
            .padding(.top, windowSafeAreaInsets.top + 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("reader.pendingTurn")
        }
    }

    private func readingView(_ model: ReaderModel) -> some View {
        readingViewport(model)
            .overlay(alignment: .bottom) {
                VStack(spacing: Theme.Spacing.sm) {
                    if let notice = readerUndoNotice {
                        SavedUndoBanner(
                            notice: notice,
                            onExpire: {
                                if readerUndoNotice?.id == notice.id { readerUndoNotice = nil }
                            })
                    } else if !showReaderMenu, !readerModalPresented,
                        !model.isLocalPreview, environment.readerExperience.showsActionHint
                    {
                        HStack(spacing: Theme.Spacing.md) {
                            Text("Touch and hold a hadith to bookmark, add a note or share.").appFont(.caption)
                            Button {
                                environment.readerExperience.dismissActionHint()
                            } label: {
                                Image(systemName: "xmark").frame(width: 32, height: 32)
                            }.accessibilityLabel("Dismiss hint")
                        }
                        .foregroundStyle(palette.textPrimary)
                        .padding(.leading, Theme.Spacing.lg).padding(.trailing, Theme.Spacing.sm).padding(
                            .vertical, Theme.Spacing.sm
                        )
                        .readerControlSurface(in: Theme.Shape.control)
                        .padding(.horizontal, Theme.Spacing.xl)
                        .transition(
                            reduceMotion ? .opacity : .opacity.combined(with: .offset(y: InterfaceMotion.travel))
                        )
                        .accessibilityIdentifier("reader.actionHint")
                    }
                }
                .padding(.bottom, windowSafeAreaInsets.bottom + (model.chromeVisible ? 88 : 16))
                .animation(chromeAnimation, value: environment.readerExperience.showsActionHint)
                .animation(chromeAnimation, value: readerUndoNotice?.id)
            }
            .task {
                guard !model.isLocalPreview else { return }
                #if DEBUG
                if NativeFinishingFixtureView.readerScreen != nil { return }
                #endif
                environment.readerExperience.offerActionHint()
                do { try await Task.sleep(for: .seconds(7)) } catch { return }
                withAnimation(chromeAnimation) { environment.readerExperience.dismissActionHint() }
            }
            .overlay(alignment: .top) { pendingTurnControl(model) }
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
                                model.renderedNeighbor(turn) == nil
                            else { return }
                            turnPage(model, turn: turn, witness: windowTurnWitness)
                        },
                        onProgress: { offset in
                            if offset != 0 && nativeCurlGestureRevision == nil {
                                nativeCurlGestureRevision = model.navigationRevision
                            }
                        },
                        onRelease: { _ in
                            nativeCurlGestureRevision = nil
                            windowTurnWitness = nil
                        },
                        onBegin: { windowTurnWitness = guestTurnWitness(model) },
                        onTouchActivity: { _ in
                            if countsGuestReading(model) { guestActivity?.interact() }
                        }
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
                            let witness = windowTurnWitness
                            windowTurnWitness = nil
                            dragReleased(model, turn: turn, witness: witness)
                        },
                        onBegin: { windowTurnWitness = guestTurnWitness(model) },
                        onTouchActivity: { _ in
                            if countsGuestReading(model) { guestActivity?.interact() }
                        }
                    )
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
                }
            }
            .accessibilityAction(named: "Previous page") {
                recordGuestPageInput(model)
                turnPage(model, turn: .previous)
            }
            .accessibilityAction(named: "Next page") {
                recordGuestPageInput(model)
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
            .onChange(of: countsGuestReading(model) ? readingActivityRevision : nil, initial: true) { _, revision in
                let expected = countsGuestReading(model) ? readingActivityRevision : nil
                if revision == expected, let opened = activityRevisionAtOpen, boundActivityRevision == opened {
                    guestActivity?.readerVisible(revision != nil)
                }
            }
            .task(
                id: countsGuestReading(model) && guestActivity?.progress.trackingEnabled == true
                    ? readingActivityRevision : nil
            ) {
                guard countsGuestReading(model), let revision = readingActivityRevision,
                    guestActivity?.progress.trackingEnabled == true
                else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(15)) } catch { return }
                    guard readingActivityRevision == revision, countsGuestReading(model) else { return }
                    guestActivity?.checkpoint()
                }
            }
            .onDisappear {
                invalidateGuestTurnReceipts()
                if let opened = activityRevisionAtOpen, boundActivityRevision == opened {
                    guestActivity?.readerVisible(false)
                }
            }
            .onChange(of: scenePhase == .active && !readerModalPresented && !showReaderMenu, initial: true) {
                _, active in
                model.setOpenedTranslationVisible(active)
            }
            .onDisappear { model.setOpenedTranslationVisible(false) }
            .onReceive(
                NotificationCenter.default.publisher(for: UIAccessibility.switchControlStatusDidChangeNotification)
            ) { _ in
                switchControlEnabled = UIAccessibility.isSwitchControlRunning
            }
            // A layout-affecting preference change (font, size, visibility,
            // translation locale) invalidates the raw offset; the semantic
            // anchor restores the exact position against the new signature.
            .onChange(of: environment.preferences.preferences.translationLocale) { _, code in
                model.setLanguage(code)
            }
            .onChange(of: environment.preferences.preferences.layoutProjection) { _, _ in
                if showSettings { settingsLayoutChanged = true } else { model.reanchorAfterLayoutChange() }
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
    private func readerSheet<Content: View>(
        paletteOverride: ReaderPalette? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        let sheetPalette = paletteOverride ?? palette
        let sheetScheme: ColorScheme? =
            paletteOverride.map { $0.isDark ? .dark : .light } ?? preferredReaderScheme
        content()
            .nativeAppearanceBoundary(preferredScheme: sheetScheme)
            .environment(\.readerTheme, readerTheme)
            .environment(\.readerPalette, sheetPalette)
            .environment(\.readerLocalAppearance, palettePreferences.localAppearance)
            .environment(\.readerSystemDark, deviceScheme == .dark)
            .preferredColorScheme(sheetScheme)
            .presentationBackground { ReaderSheetMaterial().environment(\.readerPalette, sheetPalette) }
    }

    // MARK: - Axis-locked drag paging (R6 round 3, note 1)

    /// Whether a logical turn has a drag target: a loaded neighbor page or
    /// a cross-volume jump. Directions without a target clamp at rest.
    private func stripTargets(_ model: ReaderModel) -> (previous: Bool, next: Bool) {
        let atLoadedPage =
            model.pages.indices.contains(model.pageIndex)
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
                ? (ReaderPalette.isDark(palettePreferences, systemScheme: deviceScheme)
                    ? palette.surface : palette.background)
                : nil,
            programmaticTurn: nativeTurnRequest,
            content: { context in
                let active = model.isCommitted(context)
                return AnyView(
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
                        scrollProgress: active ? scrollProgress : nil,
                        onGuestMenuHold: { pauseGuestReadingForMenu(model) },
                        onGuestPageInput: { recordGuestPageInput(model) },
                        onSceneryOffset: { recordSceneryScroll($0, for: context) },
                        onScrollChromeIntent: { applyScrollChromeIntent($0, to: model) }
                    )
                    .scrollDisabled(!active || pageSettling)
                    .background { readingPageSurface(for: context.id).ignoresSafeArea() }
                    .allowsHitTesting(active && !pageSettling)
                    .accessibilityHidden(!active)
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
            makeTurnWitness: { guestTurnWitness(model) },
            onUnpreparedTurn: { turn, witness in turnPage(model, turn: turn, witness: witness) },
            commit: { destination, revision, originID, witness in
                guard model.navigationRevision == revision, model.renderedCurrentPage()?.id == originID else {
                    return false
                }
                return commitGuestAwarePage(destination, in: model, witness: witness)
            }
        )
        .ignoresSafeArea(edges: [.top, .bottom])
    }

    private func pageStrip(_ model: ReaderModel, viewportWidth: CGFloat) -> some View {
        let targets = stripTargets(model)
        let slots = ReaderDragStrip.slots(
            hasPrevious: targets.previous, hasNext: targets.next, pageDirection: pagingPolicy.pageDirection)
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
                let moving =
                    sliding && ReaderSlideGeometry.isMovingSheet(page.turn, offset: pageDragOffset, slots: slots)
                let progress = min(abs(pageDragOffset) / max(viewportWidth, 1), 1)
                let turn = pageDragOffset > 0 ? slots.left : slots.right
                let sheetDistance =
                    turn == .previous ? max(viewportWidth - abs(pageDragOffset), 0) : abs(pageDragOffset)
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
                            scrollProgress: active ? scrollProgress : nil,
                            onViewportSnapshot: active && curlPrototypeEnabled
                                ? { snapshot in
                                    if curlViewportSnapshot != snapshot { curlViewportSnapshot = snapshot }
                                } : nil,
                            onGuestMenuHold: { pauseGuestReadingForMenu(model) },
                            onGuestPageInput: { recordGuestPageInput(model) },
                            onSceneryOffset: { recordSceneryScroll($0, for: context) },
                            onScrollChromeIntent: { applyScrollChromeIntent($0, to: model) }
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
                    readingPageSurface(for: page.context?.id).overlay(
                        Color.white.opacity(moving && dark ? 0.13 * treatment : 0))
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
                .modifier(
                    ReaderCurlSurface(
                        turn: curling ? curlTurn : nil, page: page.turn,
                        offset: pageDragOffset, width: viewportWidth
                    ) { ready in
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
                            .background { readingPageSurface(for: context.id) }
                        }
                    }
                )
                .offset(
                    x: (fading || curling)
                        ? fadeAdjustment(page.turn, slots: slots, width: viewportWidth)
                        : useFrozenStrip && !reduceMotion
                            ? ReaderSlideGeometry.adjustment(
                                for: page.turn, offset: pageDragOffset, width: viewportWidth, slots: slots) : 0
                )
                .opacity(fading && page.turn != nil ? (page.turn == fadeTurn ? fadeProgress : 0) : 1)
                .zIndex(
                    fading
                        ? (page.turn == fadeTurn && fadeTurn != nil ? 2 : page.turn == nil ? 1 : 0)
                        : curling
                            ? ((curlTurn == .next && page.turn == nil)
                                || (curlTurn == .previous && page.turn == .previous) ? 2 : 1)
                            : !reduceMotion && page.turn == .previous ? 2 : page.turn == nil ? 1 : 0)
            }
        }
        .offset(x: (slots.left == nil ? 0 : -viewportWidth) + (useFrozenStrip ? pageDragOffset : 0))
        .transaction { transaction in
            if stripFrozen && !useFrozenStrip {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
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

    private func fadeAdjustment(
        _ page: ReaderPageTurn?, slots: (left: ReaderPageTurn?, right: ReaderPageTurn?), width: CGFloat
    ) -> CGFloat {
        let position: CGFloat = page == nil ? 0 : page == slots.left ? -width : width
        return -position - pageDragOffset
    }

    /// Gesture-driven progress: clamped to the available drag targets so a
    /// swipe with no neighbor goes nowhere. Any horizontal movement locks
    /// the vertical scroll out until release (axis lock, vice versa).
    private func dragProgress(_ model: ReaderModel, offset: CGFloat) {
        guard !pageSettling, !gestureInvalidated else { return }
        let targets = stripTargets(model)
        let slots = ReaderDragStrip.slots(
            hasPrevious: targets.previous, hasNext: targets.next, pageDirection: pagingPolicy.pageDirection)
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
    private func dragReleased(
        _ model: ReaderModel, turn: ReaderPageTurn?, witness: ReaderTurnWitness? = nil,
        deferredCommit: (() -> Bool)? = nil, deferredCancel: (() -> Void)? = nil
    ) {
        if gestureInvalidated && deferredCommit == nil {
            gestureInvalidated = false
            return
        }
        guard !pageSettling else {
            deferredCancel?()
            return
        }
        guard frozenOriginIsCurrent(model) else {
            deferredCancel?()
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
                turnPage(model, turn: turn, witness: witness)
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
        let originContentVersion =
            model.pages.indices.contains(originIndex) ? model.pages[originIndex].contentVersion : nil
        if !reduceMotion,
            let target = ReaderDragStrip.commitDragOffset(viewportWidth: width, turn: turn, slots: slots)
        {
            pageSettling = true
            let fastFade = fastFadeEnabled && !curlPrototypeEnabled
            if fastFade { fadeTurn = turn }
            withAnimation(
                fastFade ? .easeOut(duration: 0.18) : .timingCurve(0.22, 1, 0.36, 1, duration: InterfaceMotion.step)
            ) {
                if fastFade { fadeProgress = 1 } else { pageDragOffset = target }
            } completion: {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if model.selectedVolumeId == originVolume, model.pageIndex == originIndex,
                        model.pageGeneration == originGeneration, model.navigationRevision == originRevision,
                        model.pages.indices.contains(originIndex),
                        model.pages[originIndex].pageKey == originPageKey,
                        model.pages[originIndex].contentVersion == originContentVersion
                    {
                        if let deferredCommit {
                            _ = deferredCommit()
                        } else if let destination {
                            commitGuestAwarePage(destination, in: model, witness: witness)
                        }
                    } else {
                        deferredCancel?()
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
            if let deferredCommit {
                _ = deferredCommit()
            } else if let destination {
                commitGuestAwarePage(destination, in: model, witness: witness)
            }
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

    private func presentTurn(
        _ model: ReaderModel, turn: ReaderPageTurn,
        destination: ReaderModel.RenderedPageContext, witness: ReaderTurnWitness? = nil,
        deferredCommit: (() -> Bool)? = nil, deferredCancel: (() -> Void)? = nil
    ) {
        guard !pageSettling, !readerModalPresented, let origin = model.renderedCurrentPage() else {
            deferredCancel?()
            return
        }
        if reduceMotion {
            if let deferredCommit {
                _ = deferredCommit()
            } else {
                commitGuestAwarePage(destination, in: model, witness: witness)
            }
            return
        }
        #if DEBUG
        model.navigationTraceForUITest?("turn-animation")
        #endif
        if nativeCurlProbeEnabled {
            let id = UUID()
            let revision = model.navigationRevision
            pageSettling = true
            nativeTurnRequest = NativeReaderTurn(id: id, turn: turn, destination: destination) { finished in
                guard nativeTurnRequest?.id == id else {
                    deferredCancel?()
                    return false
                }
                defer {
                    nativeTurnRequest = nil
                    pageSettling = false
                }
                guard finished, model.navigationRevision == revision, model.renderedCurrentPage()?.id == origin.id
                else {
                    deferredCancel?()
                    return false
                }
                if let deferredCommit { return deferredCommit() }
                return commitGuestAwarePage(destination, in: model, witness: witness)
            }
            return
        }
        gestureInvalidated = false
        frozenOrigin = origin
        frozenPrevious = turn == .previous ? destination : model.renderedNeighbor(.previous)
        frozenNext = turn == .next ? destination : model.renderedNeighbor(.next)
        frozenOriginRevision = model.navigationRevision
        stripFrozen = true
        pageDragOffset = 0
        dragReleased(
            model, turn: turn, witness: witness,
            deferredCommit: deferredCommit, deferredCancel: deferredCancel)
    }

    private func turnPage(
        _ model: ReaderModel, turn: ReaderPageTurn, witness: ReaderTurnWitness? = nil
    ) {
        guard !pageSettling, !readerModalPresented else { return }
        if let destination = model.renderedNeighbor(turn), model.renderedCurrentPage() != nil {
            if model.pendingTurn != nil { model.cancelPendingTurn() }
            presentTurn(model, turn: turn, destination: destination, witness: witness)
            return
        }
        let presentation: ReaderModel.TurnPresentation? =
            reduceMotion
            ? nil
            : { [weak model] destination, commit, cancel in
                guard let model else {
                    cancel()
                    return
                }
                presentTurn(
                    model, turn: turn, destination: destination, witness: witness,
                    deferredCommit: commit, deferredCancel: cancel)
            }
        func receipt(_ target: ReaderModel.TurnTarget) -> (() -> Void)? {
            unpreparedGuestTurnReceipt(model, target: target, witness: witness)
        }
        if turn == .next {
            if model.hasNextPage {
                if let volume = model.selectedVolumeId {
                    let target: ReaderModel.TurnTarget = .page(volume, model.nextTurnIndex)
                    model.requestTurn(target, onCommit: receipt(target), presentation: presentation)
                }
            } else if let next = model.nextVolume {
                model.switchToVolume(
                    next.volumeId, edge: .first,
                    onCommit: receipt(.volumeEdge(next.volumeId, .first)), presentation: presentation)
            }
        } else {
            if model.hasPreviousPage {
                if let volume = model.selectedVolumeId {
                    let target: ReaderModel.TurnTarget = .page(volume, model.previousTurnIndex)
                    model.requestTurn(target, onCommit: receipt(target), presentation: presentation)
                }
            } else if let previous = model.previousVolume {
                model.switchToVolume(
                    previous.volumeId, edge: .last,
                    onCommit: receipt(.volumeEdge(previous.volumeId, .last)), presentation: presentation)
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
                pageIndex: model.activePageIndex,
                compactPageID: model.compactPageID,
                totalPages: model.totalPages,
                volumeNumber: ReaderProgressBars.volumePosition(
                    selectedVolumeId: model.selectedVolumeId, volumes: model.volumes),
                volumeCount: model.volumes.count,
                palette: palette,
                sourceBookLabel: model.currentSourceBookLabel,
                sourceDivisionKey: model.sourceDivisionKey,
                isPartialEdition: model.isReadingPartialEdition,
                onOpen: model.pages.indices.contains(model.pageIndex) && !model.pages[model.pageIndex].isPlaceholder
                    ? { showPageJump = true } : nil
            )
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: ReaderProgressHeaderHeightKey.self, value: [progressLayoutID: proxy.size.height])
                }
            )
            .padding(.top, topInset + 8)
            Spacer()
            if showReaderMenu {
                ReaderMenuStack(
                    bookmarked: positionedHadith(model).map { model.isBookmarked($0) } ?? false,
                    positionedReference: positionedHadith(model).map(ReaderSourceLabel.headerText(for:)) ?? "",
                    palette: palette,
                    orientation: orientation,
                    showsPersonalActions: !model.isLocalPreview,
                    readingLanguage: SupportedLanguages.language(for: model.language).name,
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
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.bottom, Theme.Spacing.md)
            }
            HStack {
                ReaderBottomCircles(
                    menuOpen: showReaderMenu,
                    palette: palette,
                    onClose: {
                        invalidateGuestTurnReceipts()
                        model.saveCurrentProgress()
                        model.clearRecentPositions()
                        dismiss()
                    },
                    onMenu: {
                        ReaderHapticDispatcher.trigger(.menuToggle)
                        withAnimation(chromeAnimation) { showReaderMenu.toggle() }
                    }
                )
            }
            .overlay {
                if model.speechPassage != nil {
                    ReaderSpeechDock(model: model, preferences: readingPreferences)
                        .padding(.horizontal, 60)
                }
            }
            .padding(.horizontal, model.speechPassage == nil ? Theme.Spacing.xl : Theme.Spacing.md)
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
            let hadith = positionedHadith(model)
        {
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
final class ReaderScrollProgress {
    var fraction: Double = 1
    private var leading: (id: String, fraction: Double)?

    func measurePage(id: String, frame: ReaderAnchorFrame, viewportHeight: CGFloat) {
        let raw = ReaderProgressBars.scrollFraction(
            contentHeight: frame.height, viewportHeight: viewportHeight, scrolled: -frame.minY)
        leading = (id, (raw * 200).rounded() / 200)
    }

    func pageFraction(for id: String?) -> Double {
        guard let id, let leading, id == leading.id else { return fraction }
        return leading.fraction
    }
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
    let compactPageID: String?
    let totalPages: Int?
    let volumeNumber: Int?
    let volumeCount: Int
    let palette: ReaderPalette
    var sourceBookLabel: String?
    var sourceDivisionKey: String = "Book"
    let isPartialEdition: Bool
    let onOpen: (() -> Void)?
    var body: some View {
        let pageFraction = progress.pageFraction(for: compactPageID)
        ReaderUnfocusedProgressPills(
            pageNumber: pageIndex + 1,
            pageFill: ReaderProgressBars.pagePillFillFraction(pageFraction),
            volumeNumber: volumeNumber, volumeCount: volumeCount,
            volumeFill: ReaderProgressBars.volumePillFillFraction(
                pageIndex: pageIndex, totalPages: totalPages, intraPageFraction: pageFraction),
            palette: palette, sourceBookLabel: sourceBookLabel, sourceDivisionKey: sourceDivisionKey,
            isPartialEdition: isPartialEdition, onOpen: onOpen)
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
}

private struct ReaderProfileMetadata: View {
    let model: ReaderModel
    let preferences: ReaderPreferences
    @State private var snapshot = ""

    private var profileInput: ReaderProfileInput {
        let page = model.pages.indices.contains(model.pageIndex) ? model.pages[model.pageIndex] : nil
        var layoutPreferences = preferences
        layoutPreferences.updatedAt = 0
        return ReaderProfileInput(
            preferences: layoutPreferences, items: page?.items ?? [],
            loadedTranslations: model.translations.compactMapValues { state -> String? in
                if case .loaded(let value) = state { return value.translation }
                return nil
            }, pageKey: page?.pageKey, contentVersion: page?.contentVersion,
            pageIndex: model.pageIndex, volumeId: model.selectedVolumeId)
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
                    if case .loaded(let value) = model.translations[hadith.internalId] {
                        translation = value.translation
                    } else {
                        translation = hadith.englishText ?? ""
                    }
                    return hadith.providerHadithId + "\u{0}" + hadith.arabicText + "\u{0}" + translation
                }.joined(separator: "\u{0}")
                var displayPreferences =
                    (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences))) as? [String: Any]
                    ?? [:]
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
                    "automaticGenerationEnabled": false,
                    "preferences": displayPreferences,
                    "thermalState": ProcessInfo.processInfo.thermalState.rawValue,
                    "lowPowerMode": ProcessInfo.processInfo.isLowPowerModeEnabled,
                    "maximumFramesPerSecond": UIScreen.main.maximumFramesPerSecond,
                ]
                if let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]),
                    let value = String(data: data, encoding: .utf8)
                {
                    snapshot = value
                }
            }
    }
}

private struct ReaderPerformanceProbe: View {
    let progress: ReaderScrollProgress
    var body: some View {
        Text("\(ReaderRenderProbe.rootEvaluations):\(progress.fraction)")
            .appFont(.caption2).accessibilityIdentifier("reader.performance.root").allowsHitTesting(false)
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
extension ReaderOrientation {
    fileprivate var controlImage: String { isLocked ? "lock.rotation" : "rotate.right" }
    fileprivate var controlLabel: String { isLocked ? "Unlock orientation" : "Lock orientation" }
}

struct ReaderMenuStack: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var textSize
    let bookmarked: Bool
    let positionedReference: String
    let palette: ReaderPalette
    var orientation: ReaderOrientation? = nil
    var showsPersonalActions = true
    let readingLanguage: String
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
        VStack(spacing: Theme.Spacing.sm) {
            menuCard(title: "Contents", image: "list.bullet", action: onContents)
                .accessibilityIdentifier("reader.menu.contents")
            if showsPersonalActions {
                menuCard(
                    title: "Bookmarks & Notes",
                    image: "bookmark",
                    action: onSaved
                )
                .accessibilityIdentifier("reader.menu.saved")
            }
            menuCard(title: "Settings", subtitle: readingLanguage, image: "textformat.size", action: onSettings)
                .accessibilityLabel("Settings")
                .accessibilityValue(Text(verbatim: readingLanguage))
                .accessibilityIdentifier("reader.menu.settings")
            HStack(spacing: Theme.Spacing.sm) {
                if showsPersonalActions {
                    menuIconButton(
                        image: bookmarked ? "bookmark.fill" : "bookmark",
                        tint: bookmarked ? palette.bookmark : palette.textSecondary,
                        label: bookmarked ? "Remove bookmark for positioned hadith" : "Bookmark positioned hadith",
                        identifier: "reader.menu.bookmark",
                        action: onBookmark
                    )
                }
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
                    image: "magnifyingglass", tint: palette.textSecondary, label: "Search",
                    identifier: "reader.menu.search", action: onSearch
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
                .readerControlSurface(in: Theme.Shape.panel)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(Text(LocalizedStringKey(label)))
        .accessibilityIdentifier(identifier)
    }

    private func menuCard(
        title: String, subtitle: String? = nil, image: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title)).appFont(.headline).foregroundStyle(palette.textPrimary).fixedSize(
                        horizontal: false, vertical: true)
                    if let subtitle {
                        Text(verbatim: subtitle).appFont(.caption).foregroundStyle(palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Image(systemName: image).font(.title3).foregroundStyle(palette.textSecondary)
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.md)
            .frame(maxWidth: .infinity, minHeight: 52)
            .readerControlSurface(in: Theme.Shape.panel)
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
struct ReaderFocusedProgressBar: View {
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
    @Environment(\.colorScheme) private var colorScheme
    let pageNumber: Int
    /// Intra-page scroll fraction (0 top, 1 bottom) behind the Page pill.
    let pageFill: Double
    /// 1-based volume position behind the Volume pill. Nil hides it.
    let volumeNumber: Int?
    let volumeCount: Int
    /// Page fraction within the volume behind the Volume pill.
    let volumeFill: Double?
    let palette: ReaderPalette
    var sourceBookLabel: String?
    var sourceDivisionKey: String = "Book"
    var isPartialEdition = false
    var onOpen: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.sm) { pills }.fixedSize(horizontal: true, vertical: false)
                VStack(spacing: Theme.Spacing.sm) { pills }
            }
            if isPartialEdition {
                Label("Partial edition", systemImage: "book.closed")
                    .appFont(.caption, weight: .semibold)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityIdentifier("reader.partialEdition")
            }
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.unfocusedProgress")
    }

    @ViewBuilder private var pills: some View {
        progressPill(
            number: pageNumber.formatted(.number.locale(locale)),
            suffix: AppLocalization.string("page", locale: locale), fill: pageFill,
            label: AppLocalization.format("Page %1$@", locale: locale, pageNumber.formatted(.number.locale(locale))),
            identifier: "reader.jump.openPage")
        if let sourceBookLabel {
            let introduction = sourceBookLabel == "Introduction"
            let suffix = AppLocalization.string(introduction ? "Introduction" : sourceDivisionKey, locale: locale)
            progressPill(
                number: introduction ? "" : sourceBookLabel,
                suffix: suffix,
                fill: volumeFill ?? 0,
                label: introduction ? suffix : "\(suffix) \(sourceBookLabel)",
                identifier: "reader.jump.openVolume"
            )
        } else if let volumeNumber {
            progressPill(
                number: volumeNumber.formatted(.number.locale(locale)),
                suffix: AppLocalization.string("volume", locale: locale), fill: volumeFill ?? 0,
                label: AppLocalization.format(
                    "Volume %1$@ of %2$@", locale: locale, volumeNumber.formatted(.number.locale(locale)),
                    volumeCount.formatted(.number.locale(locale))), identifier: "reader.jump.openVolume")
        }
    }

    @ViewBuilder private func progressPill(
        number: String, suffix: String, fill: Double, label: String, identifier: String
    ) -> some View {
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
        return HStack(spacing: Theme.Spacing.xs) {
            Text(number).appFont(.caption, weight: .bold).foregroundStyle(palette.textPrimary).fixedSize(
                horizontal: false, vertical: true)
            // The progress fill can brighten dark glass under the caption; keep the smaller text readable.
            Text(suffix).appFont(.caption).foregroundStyle(
                colorScheme == .dark ? palette.textPrimary : palette.textSecondary
            )
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.sm)
        .frame(minWidth: 104, minHeight: 30)
        .background(
            GeometryReader { proxy in
                Capsule()
                    .fill(palette.textSecondary.opacity(0.35))
                    .frame(width: proxy.size.width * clamped, height: proxy.size.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: clamped)
            }
        )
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
    let sceneryOffset: CGFloat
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
    let onUserInput: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollPhaseChange { _, phase in
                onActivityChanged(phase != .idle)
                if phase == .interacting { onUserInput() }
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
    var chromeIntent = ReaderChromeScrollIntent()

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
                    if let scroll = view as? UIScrollView {
                        self.onResolve?(scroll)
                        return
                    }
                    ancestor = view.superview
                }
            }
        }
    }

    func makeUIView(context: Context) -> Locator {
        let view = Locator()
        view.onResolve = onResolve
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
                ReaderScrollState(
                    contentHeight: geometry.contentSize.height, minY: -geometry.contentOffset.y,
                    sceneryOffset: max(0, geometry.contentOffset.y + geometry.contentInsets.top))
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
                                .fill(
                                    LinearGradient(
                                        colors: fromLeft
                                            ? [.clear, .white.opacity(0.15), .black.opacity(0.32)]
                                            : [.black.opacity(0.32), .white.opacity(0.15), .clear],
                                        startPoint: .leading, endPoint: .trailing)
                                )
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
            path.addCurve(
                to: CGPoint(x: edge, y: rect.height), control1: CGPoint(x: edge - curve, y: rect.height / 3),
                control2: CGPoint(x: edge - curve, y: rect.height * 2 / 3))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
        } else {
            path.move(to: CGPoint(x: rect.width, y: 0))
            path.addLine(to: CGPoint(x: edge, y: 0))
            path.addCurve(
                to: CGPoint(x: edge, y: rect.height), control1: CGPoint(x: edge + curve, y: rect.height / 3),
                control2: CGPoint(x: edge + curve, y: rect.height * 2 / 3))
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

extension ReaderViewportLayout {
    fileprivate var admissionRevision: String { "\(projection)|\(width)|\(height)" }
}

private struct ReaderOriginSize: PreferenceKey {
    static let defaultValue = CGSize.zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let size = nextValue()
        if size != .zero { value = size }
    }
}

struct ReaderSizingPublication {
    let main: PublishedReadingOutcome?
    let fallback: Bool

    @MainActor var translation: ReaderModel.TranslationState? {
        guard case .available(let block) = main else { return nil }
        return .loaded(block.text)
    }
}

private struct ReaderSizingRequest: Equatable {
    let demand: ReaderPassageWindow.Demand
    let layout: ReaderPassageWindow.Layout
    let viewport: ReaderViewportLayout
}

private struct ReaderSizingRow {
    let probe: ReaderPassageWindow.Probe
    let hadith: ReaderHadith
    let publication: ReaderSizingPublication
    let result: AsyncStream<ReaderPassageWindow.Measurement>.Continuation
}

struct ReaderPageView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    let model: ReaderModel
    let context: ReaderModel.RenderedPageContext
    private var hadiths: [ReaderHadith] {
        model.isCommitted(context) ? model.currentPageHadiths : context.payload.items
    }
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
    var scrollProgress: ReaderScrollProgress? = nil
    var onViewportSnapshot: ((ReaderViewportSnapshot) -> Void)? = nil
    var isVisualCopy = false
    var visualSnapshot: ReaderViewportSnapshot? = nil
    var onVisualReady: (() -> Void)? = nil
    var onGuestMenuHold: () -> Void = {}
    var onGuestPageInput: () -> Void = {}
    var onSceneryOffset: ((CGFloat) -> Void)? = nil
    var onScrollChromeIntent: ((Bool) -> Void)? = nil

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
    @State private var liveSizingRequest: ReaderSizingRequest?
    @State private var sizingRow: ReaderSizingRow?

    private func chapterAnchor(_ hadith: ReaderHadith) -> some View {
        GeometryReader { geometry in
            let frame: CGRect = geometry.frame(in: .named("reader.content"))
            Color.clear.preference(
                key: ReaderAnchorFramesKey.self,
                value: ["chapter." + hadith.internalId: ReaderAnchorFrame(minY: frame.minY, height: frame.height)])
        }
    }

    /// The selected volume backing this page, for the volume-start header.
    private var selectedVolume: OutlineVolume? { context.volume }

    private var collectionTitle: String? {
        fawazWrapperTitle(context.payload.items.first, volumes: model.volumes)
    }

    private var openingCollectionTitle: String? {
        if model.usesNumericSections, context.volumeNumber == 1 {
            return LibraryEditionGroup.collectionDisplayTitle(for: model.collectionSlug, original: model.collectionName)
        }
        return collectionTitle.map {
            LibraryEditionGroup.collectionDisplayTitle(for: model.collectionSlug, original: $0)
        }
    }

    private var headingLocale: Locale {
        ReaderVolumeTitle.headingLocale(
            arabicVisible: preferences.arabicVisible, translationVisible: preferences.translationVisible,
            translationLocale: preferences.translationLocale, fallback: locale)
    }

    private var volumeCornerText: String? {
        let title =
            collectionTitle
            ?? (model.usesSourceBookLabels
                ? ReaderVolumeHeaderTitle.sectionTitle(volume: context.volume, locale: headingLocale)
                    ?? "\(AppLocalization.string(model.sourceDivisionKey, locale: headingLocale)) \(model.sourceBookLabel(context.volume))"
                : localizedVolumeCornerTitle(
                    context.volume.title.isEmpty
                        ? context.volumeNumber.map { "Volume \($0)" } ?? ""
                        : context.volume.title,
                    preferences: preferences, locale: locale))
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
                    translationLocale: preferences.translationLocale,
                    collectionTitle: openingCollectionTitle,
                    volumeNumber: openingCollectionTitle == nil ? context.volumeNumber : nil,
                    sourceBookID: model.usesSourceBookLabels ? model.sourceBookLabel(volume) : nil,
                    usesNumericSections: model.usesNumericSections,
                    sourceDivisionKey: model.sourceDivisionKey,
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
        let committed = model.isCommitted(context)
        let publication =
            committed || !model.isLayeredReading
            ? nil : model.preparedReadingPublication(for: hadith, in: context) ?? .init(main: nil, fallback: false)
        return HadithBlock(
            model: model,
            hadith: hadith,
            translationState: publication.map { $0.translation } ?? model.translations[hadith.internalId],
            language: model.language,
            arabicFontSize: arabicFontSize,
            preferences: preferences,
            palette: palette,
            onRetry: { model.retryTranslation(for: hadith) },
            onShowPaywall: onShowPaywall,
            isActivePage: isActive,
            sizingPublication: publication,
            onGuestMenuHold: onGuestMenuHold
        )
        .id(hadith.internalId)
        .background(
            GeometryReader { geometry in
                let frame = geometry.frame(in: .named("reader.content"))
                if isActive, model.isLayeredReading, context.payload.items.first == hadith {
                    Color.clear.preference(key: ReaderOriginSize.self, value: geometry.size)
                }
                Color.clear.preference(
                    key: ReaderAnchorFramesKey.self,
                    value: [
                        hadith.internalId: ReaderAnchorFrame(
                            minY: frame.minY,
                            height: frame.height
                        )
                    ]
                )
            })
    }

    private func publishedChapterTitle(for hadith: ReaderHadith) -> String? {
        if model.isCommitted(context) { return model.displayedTranslation(for: hadith)?.chapterTitle }
        if case .available(let block)? = model.preparedReadingPublication(for: hadith, in: context)?.main {
            return block.chapterTitle
        }
        return nil
    }

    private func chapterHeader(for hadith: ReaderHadith, publishedTitle: String?) -> some View {
        let localized = preferences.translationVisible ? publishedTitle : nil
        let arabic =
            localized != nil
            ? hadith.chapterName
            : ReaderChapterLine.arabicTitle(
                forChapterId: hadith.chapterId, in: model.volumes, volumeId: context.volume.volumeId)
        return ReaderChapterHeader(
            title: ReaderChapterLine.displayTitle(
                title: localized ?? hadith.chapterName ?? "", arabicTitle: arabic,
                arabicVisible: preferences.arabicVisible,
                translationVisible: preferences.translationVisible && model.language != "ar"),
            arabicTitle: arabic, arabicVisible: preferences.arabicVisible, palette: palette,
            typeScale: preferences.headingTypeScale, arabicTypeScale: preferences.arabicTypeScale)
    }

    private func measureRow(_ candidate: ReaderSizingRow) -> some View {
        let opensChapter = ReaderChapterBoundaries.openingIndices(in: hadiths + [candidate.hadith])
            .contains(hadiths.count)
        let publishedTitle: String? =
            if case .available(let block)? = candidate.publication.main, block.locale == model.language,
                block.expiresAt > Date.now.timeIntervalSince1970 * 1000
            {
                block.chapterTitle
            } else { nil }

        return VStack(spacing: Theme.Spacing.md) {
            if opensChapter {
                chapterHeader(for: candidate.hadith, publishedTitle: publishedTitle)
            }
            HadithBlock(
                model: model, hadith: candidate.hadith, translationState: candidate.publication.translation,
                language: model.language, arabicFontSize: arabicFontSize, preferences: preferences, palette: palette,
                onRetry: {}, onShowPaywall: {}, isActivePage: true, sizingPublication: candidate.publication
            )
        }
        .padding(.top, Theme.Spacing.xl)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: { size in
            candidate.result.yield(candidate.probe.measured(width: size.width, height: size.height))
            candidate.result.finish()
        }
        .frame(width: candidate.probe.layout.width)
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .id(candidate.probe.id)
    }

    private func sizeContinuation(_ request: ReaderSizingRequest) async {
        guard !Task.isCancelled, liveSizingRequest == request else { return }
        await model.extendReading(
            request.demand, in: context, layout: request.layout,
            currentLayout: {
                guard self.isActive, !self.viewportIsResizing(), self.liveSizingRequest == request else { return nil }
                return request.layout
            },
            measure: { probe, row, main, fallback in
                let (sizes, result) = AsyncStream<ReaderPassageWindow.Measurement>.makeStream()
                self.sizingRow = ReaderSizingRow(
                    probe: probe, hadith: row, publication: .init(main: main, fallback: fallback), result: result)
                defer {
                    result.finish()
                    if self.sizingRow?.probe.id == probe.id { self.sizingRow = nil }
                }
                for await size in sizes { return size }
                return nil
            }
        )
    }

    @ViewBuilder
    private func continuationMonitor(origin: CGSize, viewport: ReaderViewportLayout) -> some View {
        if isActive, model.isLayeredReading, !viewportIsResizing() {
            GeometryReader { content in
                let layout = ReaderPassageWindow.Layout(
                    originRowHeight: origin.height, contentHeight: content.size.height,
                    viewportHeight: viewport.height - topContentInset, width: origin.width,
                    revision: viewport.admissionRevision)
                let reflow = model.reflowRequest(in: context, revision: layout.revision)
                let demand = model.continuationDemand(
                    in: context, layout: layout,
                    channels: .init(arabic: preferences.arabicVisible, translation: preferences.translationVisible))
                let request = demand.map { ReaderSizingRequest(demand: $0, layout: layout, viewport: viewport) }
                Color.clear
                    .overlay {
                        if let candidate = sizingRow, let request, request == liveSizingRequest,
                            candidate.probe.demand == request.demand, candidate.probe.layout == request.layout
                        {
                            measureRow(candidate)
                        }
                    }
                    .onChange(of: request, initial: true) { _, next in liveSizingRequest = next }
                    .task(id: liveSizingRequest) {
                        guard let request = liveSizingRequest else { return }
                        await sizeContinuation(request)
                    }
                    .task(id: reflow) {
                        guard let reflow, viewport.width > 0, layout.viewportHeight > 0 else { return }
                        do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                        guard !Task.isCancelled, isActive, !viewportIsResizing() else { return }
                        model.reflow(reflow, in: context)
                    }
                    .onDisappear { liveSizingRequest = nil }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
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
                    let explanation: [String]
                    if preferences.showsPublisherExplanation,
                        case .loaded(let value) = model.translations[hadith.internalId]
                    {
                        explanation = [
                            value.layeredPublisherDetails?.explanation ?? "", value.layeredDisplayCredit ?? "",
                        ]
                    } else {
                        explanation = []
                    }
                    return [
                        hadith.arabicText, hadith.englishText ?? "",
                        hadith.narrator ?? "", hadith.narratorAr ?? "", hadith.chapterName ?? "",
                        hadith.referenceDisplay,
                        String(describing: model.translationAllowances[hadith.internalId]),
                    ] + translation + explanation
                }
                let layout = ReaderViewportLayout(
                    projection: preferences.layoutProjection
                        + "|\(topContentInset)|\(horizontalSafeInset)|\(dynamicTypeSize)|\(locale.identifier)|\(preferences.uiLocale)",
                    width: viewport.size.width, height: viewport.size.height,
                    texts: renderedTexts + [selectedVolume?.title ?? "", selectedVolume?.firstChapterTitle ?? ""])
                let handleFrames: ([String: ReaderAnchorFrame]) -> Void = { frames in
                    guard initializedLanding, !viewportIsResizing() else { return }
                    let previousSize = liveAnchorFrames.viewportSize
                    liveAnchorFrames.viewportSize = viewport.size
                    if isActive, let previousSize, previousSize != viewport.size,
                        model.restorePositionAfterViewportResize()
                    {
                        return
                    }
                    let interval = ReaderScrollProfile.begin("ReaderAnchorGeometry")
                    defer { ReaderScrollProfile.end("ReaderAnchorGeometry", interval) }
                    if isVisualCopy, let snapshot = visualSnapshot, snapshot.layout == layout,
                        !frames.isEmpty, let scroll = liveAnchorFrames.scrollView,
                        scroll.contentSize.height > 0, liveAnchorFrames.scrollState != nil
                    {
                        if abs(scroll.contentOffset.y - snapshot.offsetY) > 0.5 {
                            scroll.setContentOffset(
                                CGPoint(x: scroll.contentOffset.x, y: snapshot.offsetY), animated: false)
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
                        appliedLandingToken != landing.id || appliedLandingLayout != layout
                    {
                        if let saved = landing.guestViewport, model.translationLayoutSettled {
                            if saved.fingerprint == layout.fingerprint {
                                guard !frames.isEmpty, let scroll = liveAnchorFrames.scrollView,
                                    scroll.contentSize.height > 0, liveAnchorFrames.scrollState != nil
                                else { return }
                                appliedLandingToken = landing.id
                                appliedLandingLayout = layout
                                initialLanding = nil
                                let minimum = -scroll.adjustedContentInset.top
                                let maximum = max(
                                    minimum,
                                    scroll.contentSize.height - scroll.bounds.height
                                        + scroll.adjustedContentInset.bottom)
                                scroll.setContentOffset(
                                    CGPoint(
                                        x: scroll.contentOffset.x,
                                        y: min(maximum, max(minimum, saved.offsetY))), animated: false)
                                if isActive {
                                    DispatchQueue.main.async {
                                        if isActive { model.acknowledgeVerticalLanding(landing) }
                                    }
                                }
                                return
                            }
                        } else if landing.guestViewport != nil {
                            // A new page can move while the matching published text is still being laid out.
                            return
                        }
                        if let snapshot = landing.viewport, snapshot.layout == layout {
                            guard !frames.isEmpty, let scroll = liveAnchorFrames.scrollView,
                                scroll.contentSize.height > 0, liveAnchorFrames.scrollState != nil
                            else { return }
                            appliedLandingToken = landing.id
                            appliedLandingLayout = layout
                            initialLanding = nil
                            scroll.setContentOffset(
                                CGPoint(x: scroll.contentOffset.x, y: snapshot.offsetY), animated: false)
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
                                    model.observeVisibleContent(
                                        hadiths: hadiths, frames: framesInReadingArea(liveAnchorFrames.value),
                                        viewport: readingHeight)
                                    if !inspectedEntry {
                                        inspectedEntry = true
                                        model.inspectInitialTarget(
                                            hadiths: hadiths, frames: framesInReadingArea(liveAnchorFrames.value),
                                            viewport: readingHeight)
                                    }
                                }
                            }
                            return
                        case .semantic(let providerHadithId, let normalizedOffset):
                            guard
                                let targetIndex = hadiths.firstIndex(where: {
                                    if let canonicalId = landing.canonicalId { return $0.canonicalId == canonicalId }
                                    return $0.providerHadithId == providerHadithId
                                }),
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
                                let maximum = max(
                                    minimum,
                                    scroll.contentSize.height - scroll.bounds.height
                                        + scroll.adjustedContentInset.bottom)
                                scroll.setContentOffset(
                                    CGPoint(
                                        x: scroll.contentOffset.x,
                                        y: min(maximum, max(minimum, offset))), animated: false)
                            }
                            DispatchQueue.main.async {
                                guard isActive else { return }
                                model.acknowledgeVerticalLanding(landing)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                    guard isActive else { return }
                                    model.observeVisibleContent(
                                        hadiths: hadiths, frames: framesInReadingArea(liveAnchorFrames.value),
                                        viewport: readingHeight)
                                    if !inspectedEntry {
                                        inspectedEntry = true
                                        model.inspectInitialTarget(
                                            hadiths: hadiths, frames: framesInReadingArea(liveAnchorFrames.value),
                                            viewport: readingHeight)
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
                    guard !model.needsReflow(in: context, revision: layout.admissionRevision) else { return }
                    model.observeVisibleContent(hadiths: hadiths, frames: readingFrames, viewport: readingHeight)
                    let indexed = hadiths.enumerated().compactMap { index, hadith in
                        readingFrames[hadith.internalId].map { (index, $0) }
                    }
                    guard let leading = indexed.first(where: { $0.1.minY + $0.1.height > 0 }) ?? indexed.first else {
                        return
                    }
                    #if DEBUG
                    if ProcessInfo.processInfo.environment["PAGING_RECENT"] == "1" {
                        let diagnostic = "\(leading.1.minY)|\(leading.1.height)"
                        if diagnostic != debugViewport { DispatchQueue.main.async { debugViewport = diagnostic } }
                    }
                    if ProcessInfo.processInfo.environment["PAGING_CONTINUE"] == "1" {
                        let diagnostic =
                            "\(hadiths[leading.0].providerHadithId)|\(leading.1.minY)|\(leading.1.height)|\(readingHeight)|\(topContentInset)"
                        if diagnostic != debugContinueViewport {
                            DispatchQueue.main.async { debugContinueViewport = diagnostic }
                        }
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
                        viewport: liveAnchorFrames.scrollView.map {
                            ReaderViewportSnapshot(layout: layout, offsetY: $0.contentOffset.y)
                        }
                    )
                    if let id = model.compactPageID, id == hadiths[leading.0].internalId {
                        scrollProgress?.measurePage(id: id, frame: leading.1, viewportHeight: readingHeight)
                    }

                }
                let trackChrome: (Bool) -> Void = { allowUserScroll in
                    guard isActive, let scroll = liveAnchorFrames.scrollView, let onScrollChromeIntent else {
                        liveAnchorFrames.chromeIntent.reset()
                        return
                    }
                    let inset = scroll.adjustedContentInset
                    let extent = max(0, scroll.contentSize.height + inset.top + inset.bottom - scroll.bounds.height)
                    if let show = liveAnchorFrames.chromeIntent.update(
                        offset: scroll.contentOffset.y + inset.top, extent: extent,
                        userScrolling: allowUserScroll && (scroll.isDragging || scroll.isDecelerating)
                            && model.verticalLanding == nil && !viewportIsResizing(),
                        chromeVisible: model.chromeVisible)
                    {
                        onScrollChromeIntent(show)
                    }
                }
                let handleScrollState: (ReaderScrollState) -> Void = { state in
                    liveAnchorFrames.scrollState = state
                    handleFrames(liveAnchorFrames.value)
                    trackChrome(true)
                    guard isActive else { return }
                    let scrolled = max(0, topContentInset - state.minY)
                    onSceneryOffset?(state.sceneryOffset)
                    guard let scrollProgress else { return }
                    let raw = ReaderProgressBars.scrollFraction(
                        contentHeight: state.contentHeight,
                        viewportHeight: max(1, viewport.size.height - topContentInset),
                        scrolled: scrolled
                    )
                    scrollProgress.fraction = (raw * 200).rounded() / 200
                }
                ScrollView {
                    if hadiths.isEmpty {
                        ArticleLoadingView(title: "Loading page")
                            .accessibilityIdentifier("reader.pageLoading")
                    } else {
                        VStack(spacing: Theme.Spacing.xl) {
                            headerSlot.id("reader.page.top.\(currentPageIndex)")
                            ForEach(Array(hadiths.enumerated()), id: \.element.internalId) { index, hadith in
                                if chapterOpenings.contains(index) {
                                    VStack(spacing: Theme.Spacing.md) {
                                        chapterHeader(
                                            for: hadith,
                                            publishedTitle: publishedChapterTitle(for: hadith))
                                        hadithRow(hadith)
                                    }
                                    .background(chapterAnchor(hadith))
                                    .id("reader.chapter.\(hadith.internalId)")
                                } else {
                                    hadithRow(hadith)
                                }
                            }

                            ReaderVolumePills(
                                policy: ReaderPagingPolicy(preferences: preferences),
                                state: isActive
                                    ? model.pillState
                                    : ReaderPagePills.state(
                                        pageIndex: context.index, hasPreviousPage: context.index > 0,
                                        hasNextPage: context.index + 1 < context.payload.totalPages,
                                        atLoadedPage: true, volumes: model.volumes,
                                        selectedVolumeId: context.volume.volumeId,
                                        skipEmptyVolumes: model.isLayeredReading),
                                palette: palette,
                                onFollow: { pill in
                                    guard isActive else { return }
                                    onGuestPageInput()
                                    onTurn(pill.turn)
                                },
                                arabicVisible: preferences.arabicVisible,
                                translationVisible: preferences.translationVisible,
                                translationLocale: preferences.translationLocale
                            )
                            .padding(.top, Theme.Spacing.sm)
                        }
                        .padding(.horizontal, Theme.Spacing.lg + horizontalSafeInset)
                        .padding(.top, 20)
                        .padding(.bottom, 80)
                        .backgroundPreferenceValue(ReaderOriginSize.self) { origin in
                            continuationMonitor(origin: origin, viewport: layout)
                        }
                        .coordinateSpace(name: "reader.content")
                        .background(
                            ReaderScrollLocator {
                                liveAnchorFrames.scrollView = $0
                                handleFrames(liveAnchorFrames.value)
                                trackChrome(false)
                            }
                        )
                        .background {
                            if #unavailable(iOS 18) {
                                GeometryReader { content in
                                    Color.clear.preference(
                                        key: ReaderScrollStateKey.self,
                                        value: ReaderScrollState(
                                            contentHeight: content.size.height,
                                            minY: content.frame(in: .named("reader.page")).minY,
                                            sceneryOffset: max(
                                                0, topContentInset - content.frame(in: .named("reader.page")).minY)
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
                        initialLanding =
                            isVisualCopy && model.isCommitted(context)
                            ? nil
                            : isActive
                                ? (model.recentLandingForPage(currentPageIndex) ?? context.landing) : context.landing
                        initializedLanding = true
                    }
                    handleFrames(liveAnchorFrames.value)
                }
                .onChange(of: model.speechPassage, initial: true) { _, id in
                    if isActive, let id, hadiths.contains(where: { $0.internalId == id }) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
                .onChange(of: model.recentSessionGeneration) { _, _ in
                    initialLanding = nil
                    handleFrames(liveAnchorFrames.value)
                }
                .onChange(of: verticalLanding?.id) { _, _ in handleFrames(liveAnchorFrames.value) }
                .onChange(of: visualSnapshot) { _, _ in handleFrames(liveAnchorFrames.value) }
                .onChange(of: isActive) { _, active in
                    liveAnchorFrames.chromeIntent.reset()
                    handleFrames(liveAnchorFrames.value)
                    trackChrome(false)
                    if active, let state = liveAnchorFrames.scrollState {
                        onSceneryOffset?(state.sceneryOffset)
                    }
                }
                .onChange(of: layout) { _, _ in
                    DispatchQueue.main.async { handleFrames(liveAnchorFrames.value) }
                }
                .modifier(
                    ReaderScrollActivityModifier(
                        onActivityChanged: { active in
                            guard isActive else { return }
                            if !active {
                                liveAnchorFrames.chromeIntent.finishGesture()
                                trackChrome(false)
                            }
                            model.setViewportActive(active, id: viewportMotionID)
                        },
                        onUserInput: { if isActive { onGuestPageInput() } }
                    ))

            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { point in
                guard isActive else { return }
                onGuestPageInput()
                let edge = point.x <= viewport.size.width * 0.12 || point.x >= viewport.size.width * 0.88
                let verticalRange = point.y >= viewport.size.height * 0.15 && point.y <= viewport.size.height * 0.85
                if !edgeTapsTurnPage || !edge || !verticalRange { onTap() }
            }
        }
        .onChange(
            of: ReaderPassageWindow.Channels(
                arabic: preferences.arabicVisible, translation: preferences.translationVisible)
        ) { _, _ in
            if isActive { model.refreshReadingChannels() }
        }
        .onAppear { chapterOpenings = ReaderChapterBoundaries.openingIndices(in: hadiths) }
        .onChange(of: hadiths) { _, updated in
            chapterOpenings = ReaderChapterBoundaries.openingIndices(in: updated)
        }
        .accessibilityIdentifier("reader.page")
        #if DEBUG
        .overlay(alignment: .bottomLeading) {
            if ProcessInfo.processInfo.environment["PAGING_RECENT"] == "1", isActive {
                Text(debugViewport).appFont(.caption2).accessibilityIdentifier("paging.viewport").allowsHitTesting(
                    false)
            }
            if ProcessInfo.processInfo.environment["PAGING_CONTINUE"] == "1", isActive {
                Text(debugContinueViewport).appFont(.caption2).accessibilityIdentifier("paging.continueViewport")
                .allowsHitTesting(false)
            }
        }
        #endif
    }
}

extension ReaderPreferences {
    var arabicTypeScale: Double { arabicFontSize / ReaderPreferences().arabicFontSize }
    var translationTypeScale: Double { translationFontSize / ReaderPreferences().translationFontSize }
    var headingTypeScale: Double { translationVisible ? translationTypeScale : arabicTypeScale }
}

/// Page-top corner label (R6 slice A): the localized volume title at the
/// leading top corner, quiet secondary style, with the `: first–last`
/// hadith-number range appended only when the volume is fully cached and
/// the range is computable (`ReaderVolumeRange`).
struct ReaderVolumeCornerLabel: View {
    @ScaledMetric(relativeTo: .caption2) private var captionSize = 11.0
    let text: String?
    let palette: ReaderPalette
    var typeScale = 1.0

    var body: some View {
        Text(text ?? " ")
            .appFont(scaledSize: captionSize * typeScale, weight: .medium)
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
struct ReaderVolumeHeaderView: View {
    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .caption2) private var eyebrowSize = 11.0
    @ScaledMetric(relativeTo: .title2) private var titleSize = 22.0
    @ScaledMetric(relativeTo: .footnote) private var countSize = 13.0
    let volume: OutlineVolume
    let palette: ReaderPalette
    var arabicVisible: Bool = true
    var translationVisible: Bool = true
    var translationLocale: String? = nil
    var collectionTitle: String? = nil
    /// 1-based position in outline order for the quiet eyebrow. Nil hides it.
    var volumeNumber: Int? = nil
    var sourceBookID: String?
    var usesNumericSections = false
    var sourceDivisionKey: String = "Book"
    var typeScale = 1.0

    private var prefs: ReaderPreferences {
        var preferences = ReaderPreferences()
        preferences.arabicVisible = arabicVisible
        preferences.translationVisible = translationVisible
        preferences.translationLocale = translationLocale ?? locale.identifier
        return preferences
    }

    private var headingLocale: Locale {
        ReaderVolumeTitle.headingLocale(
            arabicVisible: arabicVisible, translationVisible: translationVisible,
            translationLocale: translationLocale, fallback: locale)
    }

    private var title: String {
        if let collectionTitle { return collectionTitle }
        if usesNumericSections, let sourceBookID {
            return ReaderVolumeHeaderTitle.sectionTitle(volume: volume, locale: headingLocale)
                ?? "\(AppLocalization.string(sourceDivisionKey, locale: headingLocale)) \(sourceBookID)"
        }
        return localizedVolumeTitle(
            ReaderVolumeHeaderTitle.actualTitle(
                volume: volume,
                arabicVisible: arabicVisible,
                translationVisible: translationVisible
            ),
            preferences: prefs, locale: locale
        )
    }

    private var eyebrow: String? {
        if let sourceBookID {
            let sourceBook = "\(AppLocalization.string(sourceDivisionKey, locale: headingLocale)) \(sourceBookID)"
            return title == sourceBook ? nil : sourceBook
        }
        return volumeNumber.map { AppLocalization.format("Volume %lld", locale: headingLocale, $0) }
    }

    private var arabicSubtitle: String? {
        guard collectionTitle == nil, arabicVisible, translationVisible,
            ReaderVolumeHeaderTitle.sectionTitle(volume: volume, locale: headingLocale) == nil
        else { return nil }
        let original = volume.firstChapterArabicTitle ?? volume.chapters?.first?.arabicTitle
        guard let original, !original.isEmpty, original != title else { return nil }
        return original
    }

    private var passageCount: String {
        AppLocalization.format("%lld hadiths", locale: locale, volume.hadithCount)
    }

    private var headerAccessibilityLabel: String {
        if sourceBookID != nil, let eyebrow { return "\(eyebrow), \(title), \(passageCount)" }
        return "\(title), \(passageCount)"
    }

    var body: some View {
        VStack(spacing: 6) {
            if let eyebrow {
                Text(eyebrow)
                    .appFont(scaledSize: eyebrowSize * typeScale, weight: .semibold)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
            Text(title)
                .appFont(scaledSize: titleSize * typeScale, weight: .semibold)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
            if let arabicSubtitle {
                Text(arabicSubtitle)
                    .appFont(scaledSize: countSize * typeScale, weight: .medium)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            Text(passageCount)
                .appFont(scaledSize: countSize * typeScale)
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.sm)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: headerAccessibilityLabel))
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
                .appFont(scaledSize: eyebrowSize * typeScale, weight: .semibold)
            Text(verbatim: " ")
                .appFont(scaledSize: titleSize * typeScale, weight: .semibold)
            Text(verbatim: " ")
                .appFont(scaledSize: countSize * typeScale)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.sm)
        .accessibilityHidden(true)
    }
}

func localizedVolumeTitle(_ title: String, preferences: ReaderPreferences, locale: Locale) -> String {
    let headingLocale = ReaderVolumeTitle.headingLocale(
        arabicVisible: preferences.arabicVisible, translationVisible: preferences.translationVisible,
        translationLocale: preferences.translationLocale, fallback: locale)
    return ReaderVolumeTitle.cornerTitle(title) { number in
        AppLocalization.format("Volume %lld", locale: headingLocale, number)
    }
}

func localizedVolumeCornerTitle(_ title: String, preferences: ReaderPreferences, locale: Locale) -> String {
    localizedVolumeTitle(title, preferences: preferences, locale: locale)
}

/// The quiet, name-only chapter line (R6 slice A). Never the word
/// "Chapter", never invented: rendered only for source-provided chapter
/// transitions. Near-body size in the primary text color; the Arabic
/// title stays a smaller secondary second line only when it differs.
/// Generous space above (from the page spacing plus its own top padding),
/// tight gap to the first hadith below (from the chapter group's spacing).
struct ReaderChapterHeader: View {
    @ScaledMetric(relativeTo: .callout) private var titleSize = 16.0
    @ScaledMetric(relativeTo: .caption) private var subtitleSize = 12.0
    let title: String
    let arabicTitle: String?
    let arabicVisible: Bool
    let palette: ReaderPalette
    var typeScale = 1.0
    var arabicTypeScale = 1.0

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Text(title)
                .appFont(scaledSize: titleSize * typeScale, weight: .semibold)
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
                    .foregroundStyle(palette.textSecondary)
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
    var translationLocale: String? = nil

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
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
                    .appFont(.caption, weight: .medium)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                if turn == .next {
                    chevron(turn)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, Theme.Spacing.xs)
            .readerControlSurface(in: Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, minHeight: 48)
        .accessibilityLabel(
            Text(
                verbatim: AppLocalization.format(
                    turn == .previous ? "Previous page, %1$@" : "Next page, %1$@", locale: locale, label
                ))
        )
        .accessibilityIdentifier(
            turn == .previous ? "reader.previousPage" : "reader.nextPage"
        )
    }

    private var pillPreferences: ReaderPreferences {
        var preferences = ReaderPreferences()
        preferences.arabicVisible = arabicVisible
        preferences.translationVisible = translationVisible
        preferences.translationLocale = translationLocale ?? locale.identifier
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
                ReaderJustifiedText(
                    text: text, font: .arabic(font), size: size * textScale, bold: false,
                    lineSpacing: Theme.readerArabicLineSpacing(size, spacing: spacing), tracking: 0,
                    wordSpacing: wordSpacing,
                    color: color, rightToLeft: true)
            } else {
                readerWordSpacedText(text, tracking: 0, wordSpacing: wordSpacing)
            }
        }
        .font(Theme.arabic(size, font))
        .lineSpacing(Theme.readerArabicLineSpacing(size, spacing: spacing))
        .multilineTextAlignment(.leading)
        .foregroundStyle(color)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, CGFloat(margin))
        .environment(\.layoutDirection, .rightToLeft)
        .accessibilityIdentifier("reader.arabic")
    }
}

struct HadithBlock: View {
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
    var sizingPublication: ReaderSizingPublication? = nil
    var onGuestMenuHold: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceFeedbackMotion
    @ScaledMetric(relativeTo: .caption) private var narratorSize = 12.0
    @State private var pendingInk = false
    @State private var expiredRetryAt: Double?
    @State private var isEditingNote = false
    @State private var isSharing = false
    @State private var isSubmittingTranslation = false
    @State private var correctionSelection: (target: CuratedCorrectionTarget, content: String)?
    @State private var reportedTranslation: TranslationReportSelection?
    @State private var showingSource = false
    @State private var showingComparison = false
    @State private var choosingComparison = false
    @AccessibilityFocusState(for: .voiceOver) private var isSourceButtonFocused: Bool
    @State private var showingPrivateTranslation = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openTranslationFeedback) private var openTranslationFeedback
    @Environment(\.locale) private var locale
    @State private var pendingSavedRemoval: String?
    @Environment(\.presentSavedUndo) private var presentSavedUndo
    @State private var undoNotice: SavedUndoNotice?

    @ViewBuilder
    private func narratorView(arabic: Bool) -> some View {
        if let line = ReaderNarratorLine.text(
            narrator: language == "en" ? hadith.narrator : nil,
            narratorAr: hadith.narratorAr,
            arabicVisible: arabic,
            translationVisible: !arabic
        ) {
            let scale = arabic ? preferences.arabicTypeScale : preferences.translationTypeScale
            Text(verbatim: line)
                .font(.system(size: narratorSize * scale))
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, arabic || LocaleFallback.isRTL(language) ? .rightToLeft : .leftToRight)
                .accessibilityIdentifier(arabic ? "reader.narrator.arabic" : "reader.narrator")
        }
    }

    @ViewBuilder
    var body: some View {
        if sizingPublication != nil {
            rowContents
        } else {
            interactiveRow
        }
    }

    private var showsOriginal: Bool {
        model.showsArabicText(for: hadith, language: language, preferences: preferences, outcome: displayedMain)
    }

    private var showsSelectedText: Bool {
        language != "ar" && (preferences.translationVisible || model.showsSearchTranslation(hadith.canonicalId))
    }

    private var rowContents: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            headerRow

            if preferences.arabicVisible, model.isLocalPreview, hadith.arabicText.isEmpty {
                Text("No Arabic text in this Fawaz edition.")
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("fawaz.arabic.missing")
            } else if showsOriginal {
                narratorView(arabic: true)
                ReaderArabicText(
                    text: hadith.arabicText, size: arabicFontSize, font: preferences.arabicFont,
                    color: palette.textPrimary, spacing: preferences.localTypography.arabicSpacing,
                    margin: preferences.localTypography.arabicMargin,
                    justified: preferences.localTypography.arabicJustified,
                    wordSpacing: preferences.localTypography.arabicWordSpacing)
            }

            if showsSelectedText {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    narratorView(arabic: false)
                    translationSection
                }
                .environment(\.layoutDirection, LocaleFallback.isRTL(language) ? .rightToLeft : .leftToRight)
            }
        }
    }

    private var interactiveRow: some View {
        rowContents
            .background {
                if isActivePage && model.speechHighlight == hadith.internalId {
                    Theme.Shape.control.fill(palette.interactiveSoft).padding(-Theme.Spacing.md)
                }
            }
            // R5 context menu unchanged: the only sighted path to actions is
            // long-press. VoiceOver custom actions on the header are the
            // screen-reader equivalent (see headerRow).
            .contextMenu {
                if !model.isLocalPreview {
                    Text(verbatim: ReaderSourceLabel.headerText(for: hadith))
                    hadithMenuContents
                }
            }
            // The open tick fires only when the menu actually presents (after
            // the 0.5s hold): a touch-down that becomes a swipe or scroll must
            // never tick.
            .onLongPressGesture(minimumDuration: 0.5) {
                guard !model.isLocalPreview else { return }
                if isActivePage { onGuestMenuHold() }
                environment.readerExperience.dismissActionHint()
                ReaderHapticDispatcher.trigger(.contextMenuOpen)
            }
            .overlay(alignment: .bottom) {
                if presentSavedUndo == nil, let undoNotice {
                    SavedUndoBanner(notice: undoNotice, onExpire: { self.undoNotice = nil })
                }
            }
            .confirmationDialog(
                "Remove saved item?",
                isPresented: Binding(get: { pendingSavedRemoval != nil }, set: { if !$0 { pendingSavedRemoval = nil } })
            ) {
                Button("Remove", role: .destructive) { performPendingRemoval(disableFutureConfirmation: false) }
                Button("Remove and don't ask again", role: .destructive) {
                    performPendingRemoval(disableFutureConfirmation: true)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You can undo this action for five seconds from the message at the bottom.")
            }
            .preference(
                key: ReaderHadithModalKey.self,
                value: showingSource || isEditingNote || isSharing || pendingSavedRemoval != nil
                    || isSubmittingTranslation || reportedTranslation != nil || showingPrivateTranslation
                    || choosingComparison
            )
            .sheet(isPresented: $showingPrivateTranslation, onDismiss: model.privateTranslation.close) {
                PrivateTranslationSheet(
                    model: model, hadith: hadith, initialLocale: model.defaultPrivateTranslationLocale()
                )
                .presentationDetents([.medium, .large])
            }
            .onChange(of: model.publishedProfile.comparison) { _, choice in
                if choice == nil { showingComparison = false }
            }
            .sheet(isPresented: $showingSource, onDismiss: { isSourceButtonFocused = true }) {
                HadithSourceSheet(
                    hadith: hadith, translation: activeTranslation, translationEdition: activeSourceEdition
                )
                .environment(\.readerPalette, palette)
                .environment(\.readerTheme, preferences.theme)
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
                    existingTranslation: correctionSelection == nil ? activeTranslation : nil,
                    initialContent: correctionSelection?.content ?? displayedTranslation ?? "",
                    correction: correctionSelection?.target
                )
                .presentationDetents([.large])
            }
            .sheet(item: $reportedTranslation) { report in
                TranslationReportSheet(
                    referenceDisplay: ReaderSourceLabel.headerText(for: hadith),
                    sendReport: report.submit
                )
                .presentationDetents([.medium])
            }
    }

    private var headerRow: some View {
        let claim = hadith.authenticity
        let kind = ReaderGradeKind.forHadith(hadith)
        let gradeLabel: String
        if let grades = hadith.layeredGrades {
            switch grades.count {
            case 0:
                gradeLabel = String(localized: "No assessment supplied", table: "ReaderContents", locale: locale)
            case 1: gradeLabel = [grades[0].authority, grades[0].label].filter { !$0.isEmpty }.joined(separator: ": ")
            default:
                let summary = String(localized: "Multiple assessments", table: "ReaderContents", locale: locale)
                gradeLabel =
                    kind == .unverified
                    ? summary : summary + ", " + AppLocalization.string(kind.accessibilityName, locale: locale)
            }
        } else {
            gradeLabel =
                claim.claimScope == "collection"
                ? AppLocalization.authenticity(
                    scope: claim.claimScope, grade: claim.normalizedGrade, sourceName: claim.sourceName, locale: locale)
                : AppLocalization.string(kind.accessibilityName, locale: locale)
        }
        let bookmarked = model.isBookmarked(hadith)
        let favorited = model.isFavorite(hadith)
        let hasNote = model.noteContent(for: hadith) != nil
        return HStack(spacing: Theme.Spacing.sm) {
            Button {
                showingSource = true
            } label: {
                HStack(spacing: Theme.Spacing.sm) {
                    Circle()
                        .fill(ReaderGradeDot.color(for: kind, palette: palette))
                        .frame(width: 8, height: 8)
                    Text(
                        verbatim: LibraryEditionGroup.collectionDisplayReference(
                            for: hadith.collectionSlug, original: hadith.collectionName,
                            reference: ReaderSourceLabel.headerText(for: hadith))
                    )
                    .appFont(.caption, weight: .semibold)
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("reader.hadithLabel")
            .accessibilityFocused($isSourceButtonFocused)
            .accessibilityLabel(
                "\(ReaderSourceLabel.headerText(for: hadith)), \(gradeLabel)"
            )
            .accessibilityHint("Shows source details")
            .accessibilityActions {
                if !model.isLocalPreview {
                    Button(
                        LocalizedStringKey(bookmarked ? "Remove bookmark" : "Add bookmark"),
                        action: requestBookmarkToggle)
                    Button(
                        LocalizedStringKey(favorited ? "Remove favorite" : "Add to favorites"),
                        action: requestFavoriteToggle)
                    Button(LocalizedStringKey(hasNote ? "Edit note" : "Add note")) { isEditingNote = true }
                    speechAction
                    Button("Copy", action: copyHadith)
                    if let url = ReaderShare.canonicalURL(for: hadith) {
                        Button("Share") { shareHadith(url) }
                    }
                    if canOpenComparison, !showingComparison {
                        Button(action: openComparison) {
                            Text("Compare translation", tableName: "ReaderContents")
                        }
                    }
                    if offersPrivateTranslation {
                        Button("Private AI options", action: showPrivateTranslation)
                    }
                    if canSuggestTranslation { Button("Suggest a translation", action: suggestTranslation) }
                }
            }
            .confirmationDialog(
                LocalizedStringKey("Compare translation"), isPresented: $choosingComparison, titleVisibility: .visible
            ) {
                ForEach(model.publishedComparisonChoices) { choice in
                    Button {
                        model.comparePublished(.init(choice))
                        showingComparison = true
                    } label: {
                        Text(verbatim: "\(SupportedLanguages.language(for: choice.locale).name) · \(choice.publisher)")
                    }
                    .accessibilityIdentifier("reader.comparison.\(choice.locale).\(choice.editionId)")
                }
            }
            .modifier(
                HadithReportAction(action: model.isLocalPreview ? nil : translationReportAction)
            )
            Spacer(minLength: 0)
            ForEach(
                ReaderSavedMarkers.visible(bookmarked: bookmarked, favorited: favorited, hasNote: hasNote), id: \.self
            ) { marker in
                switch marker {
                case .bookmark:
                    Image(systemName: "bookmark.fill")
                        .font(.caption2)
                        .foregroundStyle(palette.bookmark)
                        .accessibilityIdentifier("reader.savedBookmark")
                        .accessibilityLabel("Bookmarked")
                case .favorite:
                    Image(systemName: "heart.fill")
                        .font(.caption2)
                        .foregroundStyle(palette.favorite)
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
            if let mark = translationProvenance {
                Text(verbatim: mark.label)
                    .appFont(.caption, weight: .medium)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize()
                    .accessibilityLabel(Text(verbatim: mark.accessibility))
                    .accessibilityIdentifier("reader.translationProvenance")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var translationProvenance: (label: String, accessibility: String)? {
        guard showsSelectedText else { return nil }
        func publisher(_ name: String) -> (String, String)? {
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return (ReaderProvenance.publisherMark(name), name)
        }
        func shared(_ kind: String) -> (String, String)? {
            kind == "gemini_ai"
                ? ("AI", String(localized: "AI translation"))
                : kind == "community" ? ("C", String(localized: "Community")) : nil
        }
        if model.isLocalPreview, let activeTranslation, !activeTranslation.translation.isEmpty {
            return activeTranslation.source == "official"
                ? publisher(activeTranslation.layeredPublisher ?? "Fawaz Hadith API") : shared(activeTranslation.source)
        }
        if hadith.provider == "layered" {
            if let translation = activeTranslation, !translation.translation.isEmpty {
                if translation.source == "official",
                    let name = translation.layeredPublisher ?? activeSourceEdition?.publisher
                {
                    return publisher(name)
                }
                return shared(translation.source)
            }
            if case .result(let result) = model.openedTranslation(for: hadith), !result.content.isEmpty {
                if let source = result.shared { return shared(source.kind) }
                return ("AI", String(localized: "AI translation"))
            }
            return nil
        }
        if let editions = hadith.sourceEditions {
            if let edition = editions[language]?.first, let text = edition.text, !text.isEmpty {
                return publisher(edition.source.publisher)
            }
            if let source = visibleSharedTranslation { return shared(source.kind) }
            if model.curatedTranslations[hadith.internalId]?.generationAvailable == true,
                let draft = model.curatedGeneration[hadith.internalId]?.result,
                draft.expiresAt > Date.now.timeIntervalSince1970 * 1000, !draft.content.isEmpty
            {
                return ("AI", String(localized: "AI translation"))
            }
            return nil
        }
        if language == "en", activeTranslation?.source != "official", let text = hadith.englishText, !text.isEmpty {
            switch hadith.provider {
            case "sunnah_now": return publisher("Sunnah.now")
            case "sunnah_com": return publisher("Sunnah.com")
            case "fawaz_private": return publisher("Fawaz Hadith API")
            default: return nil
            }
        }
        guard let translation = activeTranslation, !translation.translation.isEmpty else { return nil }
        return translation.source == "official" ? publisher(translation.sourceLabel) : shared(translation.source)
    }

    private var canOpenComparison: Bool {
        hadith.provider == "layered" && preferences.translationVisible
            && (model.publishedProfile.comparison != nil || !model.publishedComparisonChoices.isEmpty)
    }

    private func openComparison() {
        if model.publishedProfile.comparison == nil {
            choosingComparison = true
        } else {
            showingComparison = true
        }
    }

    private var canCompare: Bool {
        hadith.provider == "layered" && preferences.translationVisible
            && model.comparisonOutcomes[hadith.internalId] != nil
    }

    private var offersPrivateTranslation: Bool {
        isActivePage && model.offersPrivateTranslation(for: hadith)
    }

    private func showPrivateTranslation() {
        model.privateTranslation.open()
        showingPrivateTranslation = true
    }

    private func shareHadith(_ url: URL) {
        guard
            let scene = UIApplication.shared.connectedScenes.first(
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

        speechAction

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

        if canOpenComparison, !showingComparison {
            Button(action: openComparison) {
                Label {
                    Text("Compare translation", tableName: "ReaderContents")
                } icon: {
                    Image(systemName: "text.bubble")
                }
            }
            .accessibilityIdentifier("reader.compareTranslation")
        }

        if offersPrivateTranslation {
            Button(action: showPrivateTranslation) {
                Label("Private AI options", systemImage: "sparkles")
            }
            .accessibilityIdentifier("reader.privateAI.menu")
        }

        if let action = translationReportAction {
            Button(action: action) {
                Label("Report translation", systemImage: "flag")
            }
            .accessibilityIdentifier("reader.reportTranslation")
        }

        if canSuggestTranslation {
            Button(action: suggestTranslation) {
                Label("Suggest a translation", systemImage: "text.bubble")
            }
            .accessibilityIdentifier("reader.suggestTranslation")
        }
    }

    private func copyHadith() {
        guard !model.isLocalPreview else { return }
        let opened: LayeredGenerationUpdate.Result? =
            if case .result(let result) = model.openedTranslation(for: hadith) {
                result
            } else { nil }
        let translation = ReaderShare.visibleTranslation(
            for: hadith, language: language, visible: showsSelectedText, loaded: activeTranslation,
            curated: model.curatedTranslations[hadith.internalId],
            draft: model.curatedGeneration[hadith.internalId]?.result, opened: opened,
            now: Date.now.timeIntervalSince1970 * 1000, locale: locale
        )
        UIPasteboard.general.string = ReaderShare.copyText(
            for: hadith, arabicVisible: showsOriginal, translationVisible: showsSelectedText,
            translationText: translation?.text, translationIsAI: translation?.isAI == true,
            locale: locale, translationEdition: translation?.source
        )
    }

    private func requestBookmarkToggle() {
        if model.isBookmarked(hadith), environment.savedSafety.confirmsRemoval {
            pendingSavedRemoval = "bookmark"
        } else {
            removeOrAddBookmark()
        }
    }

    private func requestFavoriteToggle() {
        if model.isFavorite(hadith), environment.savedSafety.confirmsRemoval {
            pendingSavedRemoval = "favorite"
        } else {
            removeOrAddFavorite()
        }
    }

    private func performPendingRemoval(disableFutureConfirmation: Bool) {
        if disableFutureConfirmation { environment.savedSafety.confirmsRemoval = false }
        if pendingSavedRemoval == "bookmark" {
            removeOrAddBookmark()
        } else if pendingSavedRemoval == "favorite" {
            removeOrAddFavorite()
        }
        pendingSavedRemoval = nil
    }

    private func showUndo(_ notice: SavedUndoNotice) {
        if let presentSavedUndo { presentSavedUndo(notice) } else { undoNotice = notice }
    }

    private func removeOrAddBookmark() {
        let wasSaved = model.isBookmarked(hadith)
        let createdAt = model.savedItem(for: hadith)?.bookmarkCreatedAt
        model.toggleBookmark(hadith)
        if wasSaved, let createdAt {
            showUndo(
                SavedUndoNotice(message: "Bookmark removed") {
                    model.restoreBookmark(hadith, createdAt: createdAt)
                    undoNotice = nil
                })
        }
    }

    private func removeOrAddFavorite() {
        let wasSaved = model.isFavorite(hadith)
        let createdAt = model.savedItem(for: hadith)?.favoriteCreatedAt
        model.toggleFavorite(hadith)
        if wasSaved, let createdAt {
            showUndo(
                SavedUndoNotice(message: "Favorite removed") {
                    model.restoreFavorite(hadith, createdAt: createdAt)
                    undoNotice = nil
                })
        }
    }

    @ViewBuilder
    private var translationSection: some View {
        if model.isLocalPreview {
            if let translation = activeTranslation {
                translationText(translation.translation, storedTranslation: translation)
            } else if language != "ar" {
                switch translationState {
                case .loading?:
                    ProgressView().accessibilityLabel("Loading Fawaz translation")
                case .failed?:
                    Text("The local translation could not be read.").foregroundStyle(palette.textSecondary)
                    Button("Try again", action: model.retryLocalTranslations)
                default:
                    let missingEdition = model.publishedTranslationLocales?.contains(language) == false
                    let message =
                        missingEdition
                        ? "This Fawaz collection has no edition in this language."
                        : "No translation in this Fawaz edition at this number."
                    Text(LocalizedStringKey(message))
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("fawaz.translation.missing")
                }
            }
            if let source = model.localTranslationSources[hadith.internalId], language != "ar" {
                Text(verbatim: source).appFont(.caption).foregroundStyle(palette.textSecondary)
            }
        } else if hadith.provider == "layered" {
            if let translation = activeTranslation {
                translationText(translation.translation, storedTranslation: translation)
                    .accessibilityIdentifier("reader.publishedText")
                if preferences.showsPublisherExplanation,
                    case .available(let primary) = displayedMain,
                    let explanation = primary.publisherExplanation(
                        for: translation, locale: language, now: Date.now.timeIntervalSince1970 * 1000)
                {
                    Text(verbatim: explanation)
                        .appFont(.callout)
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Theme.Spacing.md)
                        .background(palette.surface, in: Theme.Shape.control)
                        .environment(\.layoutDirection, LocaleFallback.isRTL(language) ? .rightToLeft : .leftToRight)
                        .accessibilityIdentifier("reader.publisherExplanation")
                }
                if sizingPublication?.fallback ?? model.fallbackPassages.contains(hadith.internalId) {
                    Text("Fallback edition for this passage").appFont(.caption)
                }
            } else if language != "ar" {
                if case .result(let result) = model.openedTranslation(for: hadith) {
                    translationText(result.content)
                    Group {
                        if let shared = result.shared {
                            (shared.kind == "gemini_ai" ? Text(verbatim: "Hadithly AI") : Text("Community"))
                        } else {
                            Text(verbatim: "Hadithly AI · \(String(localized: "Private AI translation"))")
                        }
                    }
                    .appFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("reader.openedTranslationSource")
                } else if case .unavailable(let reason) = displayedMain {
                    Text(
                        LocalizedStringKey(
                            reason == .missingText || reason == .unavailable
                                ? "No translation yet" : reason.label)
                    )
                    .foregroundStyle(palette.textSecondary)
                } else {
                    ProgressView().accessibilityLabel("Loading translation")
                }
            }
            if showingComparison, canCompare, let comparison = model.comparisonOutcomes[hadith.internalId] {
                DisclosureGroup(isExpanded: $showingComparison) {
                    switch comparison {
                    case .available(let block):
                        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                            translationText(block.text.translation, storedTranslation: block.text)
                                .accessibilityIdentifier("reader.comparisonText")
                            Text(
                                verbatim: [
                                    block.locale.uppercased(),
                                    block.text.layeredDisplayCredit ?? block.text.sourceLabel,
                                    block.text.layeredPrimaryNumber,
                                ]
                                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                            ).appFont(.caption)
                                .accessibilityIdentifier("reader.comparisonPublisher")
                        }.environment(
                            \.layoutDirection, LocaleFallback.isRTL(block.locale) ? .rightToLeft : .leftToRight)
                    case .unavailable(let reason):
                        Text(LocalizedStringKey(reason.label)).foregroundStyle(palette.textSecondary)
                    }
                } label: {
                    Text("Compare translation", tableName: "ReaderContents")
                        .frame(minHeight: 44)
                }
            }
        } else if let editions = hadith.sourceEditions {
            if let edition = editions[language]?.first, let translation = edition.text {
                translationText(translation)
                Text(edition.source.label)
                    .appFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("reader.publisherEdition")
            } else if language != "ar" {
                let state = model.curatedTranslations[hadith.internalId]
                if let shared = state?.translation, shared.locale == language,
                    shared.validUntil > Date.now.timeIntervalSince1970 * 1000
                {
                    translationText(shared.content)
                    (shared.kind == "gemini_ai" ? Text(verbatim: "Hadithly AI") : Text("Community"))
                        .appFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("reader.sharedTranslationSource")
                } else {
                    curatedGenerationSection(state)
                }
            }
        } else if activeTranslation?.source != "official", language == "en", let english = hadith.englishText,
            !english.isEmpty
        {
            translationText(english)
        } else {
            let retryAt = translationRetryAt
            let now = Date(
                timeIntervalSince1970: max(
                    Date().timeIntervalSince1970,
                    expiredRetryAt == retryAt ? (retryAt ?? 0) / 1000 : 0
                ))
            let ready = activeTranslation != nil
            ZStack(alignment: .topLeading) {
                if let translation = activeTranslation {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        ReaderStoredTranslationView(
                            text: translation.translation,
                            translation: translation,
                            palette: palette,
                            fontSize: preferences.translationFontSize,
                            font: preferences.translationFont,
                            bold: preferences.localTypography.translationBold,
                            spacing: preferences.localTypography.translationSpacing,
                            margin: preferences.localTypography.translationMargin,
                            tracking: preferences.localTypography.translationTracking,
                            wordSpacing: preferences.localTypography.translationWordSpacing,
                            justified: preferences.localTypography.translationJustified,
                            ink: .init(
                                requested: pendingInk && !translation.cached && isActivePage,
                                active: isActivePage,
                                consume: { pendingInk = false }
                            )
                        )
                        .id(translation.translation)
                        if translation.source == "gemini_ai" {
                            HStack(spacing: Theme.Spacing.sm) {
                                Text(verbatim: "Hadithly AI")
                                    .foregroundStyle(palette.textSecondary)
                                if translation.groundingUsed && !translation.citations.isEmpty {
                                    Button {
                                        showingSource = true
                                    } label: {
                                        HStack {
                                            Text("Sources")
                                            Text(translation.citations.count, format: .number).monospacedDigit()
                                        }
                                        .frame(minHeight: 44)
                                    }
                                    .accessibilityIdentifier("reader.translationSources")
                                }
                            }
                            .appFont(.caption)
                        }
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
            .environment(
                \.layoutDirection,
                LocaleFallback.isRTL(ready ? preferences.translationLocale : preferences.uiLocale)
                    ? .rightToLeft : .leftToRight
            )
            .onChange(of: translationAnnouncement(at: now)) { previous, status in
                guard isActivePage, !ready || previous != nil, let status, UIAccessibility.isVoiceOverRunning else {
                    return
                }
                var announcement = AttributedString(status)
                announcement.accessibilitySpeechAnnouncementPriority = .low
                AccessibilityNotification.Announcement(announcement).post()
            }
        }
    }

    @ViewBuilder
    private func curatedGenerationSection(_ state: CuratedTranslationState?) -> some View {
        let id = hadith.internalId
        let update = model.curatedGeneration[id]
        let expiry = update?.result?.expiresAt ?? 0
        let tick = Date(timeIntervalSince1970: expiry / 1000)
        TimelineView(.explicit([tick])) { context in
            curatedGenerationContent(state, update: update, now: max(context.date, Date()))
        }
    }

    @ViewBuilder
    private func curatedGenerationContent(
        _ state: CuratedTranslationState?, update: CuratedGenerationUpdate?, now: Date
    ) -> some View {
        let id = hadith.internalId
        if state?.generationAvailable == true, let draft = update?.result,
            draft.expiresAt > now.timeIntervalSince1970 * 1000
        {
            translationText(draft.content)
            Text(verbatim: "Hadithly AI")
                .appFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .accessibilityIdentifier("reader.privateTranslationSource")
            if let url = draft.comparison?.sourceUrl, url.scheme == "https" {
                Link("Sources", destination: url)
                    .appFont(.caption)
                    .accessibilityIdentifier("reader.privateTranslationCitation")
            }
        } else if state?.generationAvailable == true {
            if case .failed = translationState {
                translationStatus(at: Date())
            } else if model.startingCuratedGeneration.contains(id) || update?.phase == .queued
                || update?.phase == .verifyingSource || update?.phase == .generating
            {
                let progress: LocalizedStringKey =
                    switch update?.phase {
                    case .generating: "Translating"
                    case .verifyingSource: "Verifying source"
                    default: "Loading…"
                    }
                Text(progress)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("reader.translationLoading")
                if update != nil {
                    translationAction("Cancel", id: "reader.cancelPrivateTranslation") {
                        model.cancelCuratedGeneration(for: hadith)
                    }
                }
            } else {
                Text(
                    LocalizedStringKey(
                        update?.phase == .failed ? "Translation temporarily unavailable" : "No translation yet")
                )
                .foregroundStyle(palette.textSecondary)
                translationAction("Translate", id: "reader.generateTranslation", action: onRetry)
            }
        } else {
            Text(curatedTranslationStatus(state?.state)).foregroundStyle(palette.textSecondary)
        }
    }

    private func curatedTranslationStatus(_ state: CuratedTranslationState.State?) -> LocalizedStringKey {
        switch state {
        case .checking: "Loading…"
        case .offline: "Offline"
        case .unavailable, .publisher, .shared: "Translation temporarily unavailable"
        case .missing, nil: "No translation yet"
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
        return
            "\(translationStatusIcon(at: now))|\(waiting)|\(String(describing: translationAllowance))|\(translationRetryAt ?? 0)"
    }

    private func translationStatusIcon(at now: Date) -> String {
        switch translationState {
        case .failed(.quotaExceeded): "hourglass"
        case .failed(.requiresSignIn): "person.crop.circle"
        case .loading: "character.bubble"
        case .failed:
            translationStatusTitle(at: now) == "Translation temporarily unavailable"
                ? "clock" : "exclamationmark.circle"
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
        return VStack(spacing: Theme.Spacing.sm) {
            Image(systemName: translationStatusIcon(at: now))
                .font(.title3)
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
            Group {
                if isPreparingTranslation {
                    TranslationShimmerText(
                        active: isActivePage, color: palette.textSecondary, highlight: palette.textPrimary)
                } else {
                    Text(LocalizedStringKey(translationStatusTitle(at: now)))
                }
            }
            .appFont(.subheadline, weight: .medium)
            .accessibilityIdentifier(isPreparingTranslation ? "reader.translationLoading" : "reader.translationTitle")
            if case .failed(.requiresSignIn) = translationState {
                Text("Sign in from Settings to translate this hadith.")
                    .appFont(.footnote).foregroundStyle(palette.textSecondary)
            }
            if case .failed(.quotaExceeded) = translationState {
                Text("Existing translations are still available.")
                    .appFont(.footnote).foregroundStyle(palette.textSecondary)
            }

            if let allowance = translationAllowance {
                Text(
                    String(
                        format: AppLocalization.string("%1$@ of %2$@ translations left", locale: locale),
                        Int(allowance.remaining).formatted(.number.locale(locale)),
                        Int(allowance.limit).formatted(.number.locale(locale)))
                )
                .appFont(.caption).foregroundStyle(palette.textSecondary)
                .accessibilityIdentifier("reader.translationAllowance")
            }
            if waiting, let retryAt = translationRetryAt {
                Text(
                    String(
                        format: AppLocalization.string("Try again %@", locale: locale),
                        Date(timeIntervalSince1970: retryAt / 1000).formatted(
                            Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale)))
                )
                .appFont(.caption).foregroundStyle(palette.textSecondary)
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
        .padding(.vertical, Theme.Spacing.lg)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.translationStatus")
    }

    private func translationAction(
        _ title: LocalizedStringKey, id: String, enabled: Bool = true, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title).appFont(.subheadline, weight: .medium)
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .tint(palette.interactive)
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }

    private func translationText(_ text: String, storedTranslation: ReaderTranslation? = nil) -> some View {
        ReaderStoredTranslationView(
            text: text, translation: storedTranslation, palette: palette, fontSize: preferences.translationFontSize,
            font: preferences.translationFont, bold: preferences.localTypography.translationBold,
            spacing: preferences.localTypography.translationSpacing,
            margin: preferences.localTypography.translationMargin,
            tracking: preferences.localTypography.translationTracking,
            wordSpacing: preferences.localTypography.translationWordSpacing,
            justified: preferences.localTypography.translationJustified)
    }

    private func glossaryNotes(_ notes: [String]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            ForEach(notes, id: \.self) { note in
                Text("· \(note)")
                    .appFont(.caption2)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var displayedMain: PublishedReadingOutcome? {
        if let sizingPublication { return sizingPublication.main }
        return model.mainOutcomes[hadith.internalId]
    }

    @ViewBuilder
    private var speechAction: some View {
        if isActivePage, !model.speechTracks(for: hadith, preferences: preferences).isEmpty {
            Button {
                model.chromeVisible = true
                model.speechPassage = hadith.internalId
            } label: {
                Label("Play", systemImage: "play.fill")
            }
            .accessibilityIdentifier("reader.speech")
        }
    }

    private var activeTranslation: ReaderTranslation? {
        guard case .loaded(let translation) = translationState else { return nil }
        return translation
    }

    private var activeSourceEdition: LayeredLocalePage.Coverage? {
        guard case .available(let primary) = model.mainOutcomes[hadith.internalId],
            activeTranslation?.translationId.utf8.elementsEqual(primary.text.translationId.utf8) == true
        else { return nil }
        let matching = model.publishedChoices.filter { $0.manifestSHA256 == primary.digest }
        return matching.count == 1 ? matching.first : nil
    }

    private var visibleSharedTranslation: CuratedTranslationState.Shared? {
        guard let editions = hadith.sourceEditions, preferences.translationVisible, language != "ar",
            editions[language]?.first?.text == nil,
            let shared = model.curatedTranslations[hadith.internalId]?.translation, shared.locale == language,
            shared.validUntil > Date.now.timeIntervalSince1970 * 1000
        else { return nil }
        return shared
    }

    private var canSuggestTranslation: Bool {
        hadith.provider != "layered" && (hadith.sourceEditions == nil || visibleSharedTranslation != nil)
    }

    private func suggestTranslation() {
        if hadith.sourceEditions != nil {
            guard let shared = visibleSharedTranslation,
                let target = model.correctionTarget(for: hadith, translation: shared)
            else { return }
            correctionSelection = (target, shared.content)
        }
        isSubmittingTranslation = true
    }

    private var translationReportAction: (() -> Void)? {
        // Community/shared revision reports already have their own moderation
        // contract. Keep that exact report path, not a second duplicate action.
        if model.canContribute, visibleSharedTranslation != nil, let old = reportableTranslation {
            return { reportedTranslation = old }
        }
        if let openTranslationFeedback, let context = supportTranslationContext {
            return { openTranslationFeedback(context) }
        }
        if model.canContribute, let old = reportableTranslation { return { reportedTranslation = old } }
        return nil
    }

    private var supportTranslationContext: TranslationFeedbackContext? {
        guard !model.isLocalPreview, showsSelectedText, language != "ar" else { return nil }
        let reference = hadith.readingReference
        func manual(_ source: String, locale: String) -> TranslationFeedbackContext? {
            let collection = hadith.collectionName + (source.isEmpty ? "" : " · " + source)
            let target = FeedbackTranslationTarget.manual(
                collection: collection, reference: reference, language: locale)
            guard target.isValid else { return nil }
            return .init(
                target: target, collectionLabel: hadith.collectionName, referenceLabel: reference, sourceLabel: source)
        }
        if hadith.provider == "layered" {
            if let translation = activeTranslation,
                case .available(let primary) = displayedMain,
                primary.text.translationId == translation.translationId,
                primary.text.translation == translation.translation,
                primary.expiresAt > Date.now.timeIntervalSince1970 * 1000,
                let arabicDigest = hadith.arabicManifestDigest
            {
                let target = FeedbackTranslationTarget.layered(
                    collectionId: hadith.collectionSlug,
                    canonicalId: hadith.canonicalId, language: primary.locale,
                    arabicManifestSHA256: arabicDigest, translationManifestSHA256: primary.digest)
                if target.isValid {
                    return .init(
                        target: target, collectionLabel: hadith.collectionName, referenceLabel: reference,
                        sourceLabel: translation.layeredCreditLine)
                }
            }
            if let translation = activeTranslation, !translation.translation.isEmpty {
                return manual(translation.layeredCreditLine, locale: language)
            }
            if case .result(let result) = model.openedTranslation(for: hadith), !result.content.isEmpty {
                return manual(
                    result.shared.map { $0.kind == "gemini_ai" ? "Hadithly AI" : "Community" } ?? "Hadithly AI",
                    locale: language)
            }
            return nil
        }
        if let publisher = hadith.sourceEditions?[language]?.first, let text = publisher.text, !text.isEmpty {
            return manual(publisher.source.label, locale: language)
        }
        if hadith.sourceEditions != nil {
            if let shared = visibleSharedTranslation, !shared.content.isEmpty {
                return manual(shared.kind == "gemini_ai" ? "Hadithly AI" : "Community", locale: shared.locale)
            }
            return nil
        }
        if language == "en", activeTranslation?.source != "official", let english = hadith.englishText, !english.isEmpty
        {
            return manual(hadith.authenticity.sourceName, locale: language)
        }
        guard let translation = activeTranslation, !translation.translation.isEmpty else { return nil }
        let target = FeedbackTranslationTarget.legacy(translationId: translation.translationId, language: language)
        if target.isValid {
            return .init(
                target: target, collectionLabel: hadith.collectionName, referenceLabel: reference,
                sourceLabel: translation.sourceLabel)
        }
        return manual(translation.sourceLabel, locale: language)
    }

    private var reportableTranslation: TranslationReportSelection? {
        guard model.canContribute, hadith.provider != "layered", showsSelectedText else { return nil }
        if hadith.sourceEditions != nil {
            guard let shared = visibleSharedTranslation, !shared.content.isEmpty,
                shared.validUntil > Date.now.timeIntervalSince1970 * 1000,
                let submit = model.sharedTranslationReport(for: hadith, translation: shared)
            else { return nil }
            return TranslationReportSelection(id: shared.revisionId, submit: submit)
        }
        guard let activeTranslation, !activeTranslation.translation.isEmpty,
            FeedbackTranslationTarget.legacy(translationId: activeTranslation.translationId, language: language).isValid
        else { return nil }
        return TranslationReportSelection(id: activeTranslation.translationId) { reason in
            try await model.reportTranslation(activeTranslation, reason: reason)
        }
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
                            let progress =
                                context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                            let position = direction == .rightToLeft ? 1 - progress : progress
                            LinearGradient(
                                colors: [.clear, highlight.opacity(0.65), .clear], startPoint: .leading,
                                endPoint: .trailing
                            )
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

private struct TranslationReportSelection: Identifiable {
    let id: String
    let submit: (String) async throws -> Void
}

/// Exposes the same report action to VoiceOver as the hadith menu.
private struct HadithReportAction: ViewModifier {
    let action: (() -> Void)?

    func body(content: Content) -> some View {
        if let action {
            content.accessibilityAction(named: "Report translation") { action() }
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(\.readerTheme) private var readerTheme
    @Environment(\.readerLocalAppearance) private var readerLocalAppearance
    @Environment(\.readerSystemDark) private var readerSystemDark
    @Environment(\.dismiss) private var dismiss

    let hadith: ReaderHadith
    var translation: ReaderTranslation? = nil
    var translationEdition: LayeredLocalePage.Coverage? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Text(verbatim: ReaderSourceLabel.headerText(for: hadith))
                        .appFont(.title3, weight: .semibold)
                        .foregroundStyle(palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("reader.sourceSheet.reference")
                    if let digest = hadith.arabicManifestDigest,
                        let caption = ReadingTopics.catalog(for: digest)?.caption(
                            id: hadith.canonicalId, language: locale.language.languageCode?.identifier ?? "en")
                    {
                        Text(verbatim: caption)
                            .appFont(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                            .accessibilityIdentifier("reader.sourceSheet.topics")
                    }
                    Text("Grade", tableName: "ReaderContents")
                        .appFont(.headline).accessibilityAddTraits(.isHeader)
                    if let grades = hadith.layeredGrades, grades.count > 1 {
                        DisclosureGroup {
                            assessments(grades)
                        } label: {
                            Text("Multiple assessments", tableName: "ReaderContents")
                                .frame(minHeight: 44)
                        }
                        .tint(palette.interactive)
                    } else if let grades = hadith.layeredGrades, !grades.isEmpty {
                        assessments(grades)
                    } else if hadith.layeredGrades != nil {
                        Text("No assessment supplied", tableName: "ReaderContents")
                            .foregroundStyle(palette.textSecondary)
                            .accessibilityIdentifier("reader.sourceSheet.noAssessment")
                    } else {
                        Text(
                            AppLocalization.authenticity(
                                scope: hadith.authenticity.claimScope, grade: hadith.authenticity.normalizedGrade,
                                sourceName: hadith.authenticity.sourceName, locale: locale)
                        )
                        .appFont(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("reader.sourceSheet.scope")
                    }
                    sectionTitle("la2.source")
                    if hadith.layeredArabicEdition == nil {
                        Text(verbatim: hadith.authenticity.sourceName)
                            .appFont(.subheadline)
                            .foregroundStyle(palette.textPrimary)
                            .accessibilityIdentifier("reader.sourceSheet.name")
                    }
                    if hadith.provider == "fawaz_private" {
                        Text(verbatim: hadith.referenceDisplay).appFont(.subheadline)
                        Text(verbatim: hadith.authenticity.sourceLabel)
                            .appFont(.footnote).foregroundStyle(palette.textSecondary)
                    }
                    if hadith.layeredGrades?.isEmpty != false, let url = sourceURL {
                        ReaderSourceWebsiteLink(url: url, purpose: .legacy)
                            .accessibilityIdentifier("reader.sourceSheet.url")
                    }
                    if let details = hadith.layeredPublisherDetails {
                        publisherCredit(details, omitGrade: repeatsPublisherGrade)
                        if let citation = publisherCitation(
                            details.sourceUrl, excluding: hadith.layeredArabicEdition?.sourceUrl,
                            gradeSources: hadith.layeredGrades?.map(\.sourceUrl) ?? [])
                        {
                            layeredSourceCitation(citation, purpose: .legacy)
                                .accessibilityIdentifier("reader.sourceSheet.publisherURL")
                        }
                    }
                    if let edition = hadith.layeredArabicEdition {
                        Text(verbatim: edition.publisher)
                            .appFont(.footnote).foregroundStyle(palette.textSecondary)
                            .accessibilityIdentifier("reader.arabicEdition")
                        layeredSourceCitation(edition.sourceUrl, purpose: .edition)
                            .accessibilityIdentifier("reader.sourceSheet.editionURL")
                    }
                    if let translation {
                        sectionTitle("Translation")
                        if let details = translation.layeredPublisherDetails {
                            publisherCredit(details, omitAttribution: translation.layeredDisplayCredit != nil)
                            if let citation = publisherCitation(
                                details.sourceUrl, excluding: translation.sourceReferenceUrl)
                            {
                                layeredSourceCitation(citation, purpose: .translation)
                                    .accessibilityIdentifier("reader.sourceSheet.translationPublisherURL")
                            }
                        }
                        if translation.source == "fawaz_private" {
                            Text(verbatim: translation.sourceLabel).foregroundStyle(palette.textSecondary)
                        } else if translation.source == "official", let credit = translation.layeredDisplayCredit,
                            translation.citations.isEmpty, let reference = translation.sourceReferenceUrl
                        {
                            Text(verbatim: credit)
                                .appFont(.subheadline).foregroundStyle(palette.textPrimary)
                                .accessibilityIdentifier(translationCreditID)
                            layeredSourceCitation(reference, purpose: .translation)
                                .accessibilityIdentifier("reader.sourceSheet.translationURL")
                        } else {
                            TranslationSourceDetails(
                                translation: translation, showsTranslation: false, showsReferenceHost: true)
                        }
                        if let license = translation.layeredLicenseLabel, !license.isEmpty {
                            Text(verbatim: license).appFont(.footnote)
                        }
                    }
                    let originalReference = ReaderSourceLabel.text(for: hadith)
                    let translatedReference = translation?.layeredSourceReference ?? ""
                    if hadith.provider == "layered",
                        originalReference != ReaderSourceLabel.headerText(for: hadith) || !translatedReference.isEmpty
                    {
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                                Text(verbatim: originalReference)
                                if !translatedReference.isEmpty {
                                    Text("Translation source").appFont(.caption, weight: .bold)
                                    Text(verbatim: translatedReference)
                                }
                            }
                            .appFont(.footnote)
                            .foregroundStyle(palette.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } label: {
                            Text("Shows source details").frame(minHeight: 44)
                        }
                        .tint(palette.interactive)
                        .accessibilityIdentifier("reader.sourceSheet.editionDetails")
                    }
                    let original = AppLocalization.string("la2.source", locale: locale)
                    let translated = AppLocalization.string("Translation source", locale: locale)
                    if let details = hadith.layeredPublisherDetails {
                        publisherReference(details, scope: original)
                    }
                    if let details = translation?.layeredPublisherDetails {
                        publisherReference(details, scope: translated)
                    }
                    if let details = hadith.layeredPublisherDetails {
                        publisherNotes(details, scope: original, tag: "reader.sourceSheet.arabicNotes")
                    }
                    if let details = translation?.layeredPublisherDetails {
                        publisherNotes(details, scope: translated, tag: "reader.sourceSheet.translationNotes")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.lg)
            }
            .sheetTopEdgeBlur()
            .navigationTitle("Sources")
            .appBarTypography()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(palette.interactive)
                }
            }
        }
        .preferredColorScheme(
            ReaderPalette.preferredColorScheme(
                for: readerTheme, localAppearance: readerLocalAppearance, systemDark: readerSystemDark)
        )
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationBackground { ReaderSheetMaterial() }
        .accessibilityIdentifier("reader.sourceSheet")
    }

    private var repeatsPublisherGrade: Bool {
        guard hadith.provider == "layered", !hadith.canonicalId.isEmpty,
            let edition = hadith.layeredArabicEdition, let details = hadith.layeredPublisherDetails,
            !edition.publisher.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !details.gradeLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let citation = details.sourceUrl, LayeredContent.isSourceURL(citation)
        else { return false }
        return hadith.layeredGrades?.contains { grade in
            grade.label.utf8.elementsEqual(details.gradeLabel.utf8)
                && grade.authority.utf8.elementsEqual(edition.publisher.utf8)
                && grade.sourceUrl.utf8.elementsEqual(citation.utf8)
        } == true
    }

    private func publisherCitation(_ source: String?, excluding reference: String?, gradeSources: [String] = [])
        -> String?
    {
        guard let source, LayeredContent.isSourceURL(source),
            reference?.utf8.elementsEqual(source.utf8) != true,
            !gradeSources.contains(where: { $0.utf8.elementsEqual(source.utf8) })
        else { return nil }
        return source
    }

    private func commentary(_ details: LayeredPublisherDetails) -> [String] {
        let metadata = [details.gradeLabel, details.attribution, details.reference].compactMap { $0 }
        let count = metadata.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        return Array(details.sourceLines.dropFirst(count))
    }

    private var translationCreditID: String {
        guard let edition = translationEdition else { return "reader.publisherEdition" }
        return "reader.publisherEdition.\(edition.editionId).\(edition.revision)"
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Divider().overlay(palette.divider)
            Text(title).appFont(.headline).accessibilityAddTraits(.isHeader)
        }
        .foregroundStyle(palette.textPrimary)
    }

    @ViewBuilder
    private func assessments(_ grades: [LayeredPassage.Grade]) -> some View {
        ForEach(Array(grades.enumerated()), id: \.offset) { index, grade in
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(verbatim: grade.authority).appFont(.headline).foregroundStyle(palette.textPrimary)
                Text(verbatim: grade.label).appFont(.subheadline).foregroundStyle(palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("reader.sourceSheet.grade.\(index)")
            if hadith.layeredArabicEdition?.sourceUrl.utf8.elementsEqual(grade.sourceUrl.utf8) != true {
                layeredSourceCitation(
                    grade.sourceUrl,
                    purpose: .grade(authority: grade.authority, assessment: grade.label)
                )
                .accessibilityIdentifier("reader.sourceSheet.gradeURL.\(index)")
            }
        }
    }

    @ViewBuilder
    private func layeredSourceCitation(_ source: String, purpose: ReaderSourceWebsiteLink.Purpose) -> some View {
        if LayeredContent.isSourceURL(source), let url = URL(string: source) {
            ReaderSourceWebsiteLink(url: url, purpose: purpose)
        }
    }

    private func publisherCredit(
        _ details: LayeredPublisherDetails, omitGrade: Bool = false, omitAttribution: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if !omitGrade, !details.gradeLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(verbatim: details.gradeLabel)
            }
            if !omitAttribution, !details.attribution.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(verbatim: details.attribution)
            }
        }
        .appFont(.subheadline)
        .foregroundStyle(palette.textPrimary)
        .tint(palette.interactive)
        .accessibilityIdentifier("reader.publisherDetails")
    }

    @ViewBuilder
    private func publisherReference(_ details: LayeredPublisherDetails, scope: String) -> some View {
        let lines = [details.title, details.reference].compactMap { $0 }.filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text(verbatim: scope).appFont(.headline).accessibilityAddTraits(.isHeader)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line).appFont(.subheadline)
                }
            }
            .foregroundStyle(palette.textPrimary)
        }
    }

    @ViewBuilder
    private func publisherNotes(_ details: LayeredPublisherDetails, scope: String, tag: String) -> some View {
        let notes = commentary(details)
        if !notes.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    ForEach(Array(notes.enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line).appFont(.subheadline).foregroundStyle(palette.textPrimary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Text(
                    verbatim: AppLocalization.format(
                        "%@: %@", locale: locale, AppLocalization.string("Read more", locale: locale), scope)
                )
                .appFont(.subheadline).foregroundStyle(palette.interactive)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44, alignment: .leading)
            }
            .tint(palette.interactive)
            .accessibilityIdentifier(tag)
        }
    }

    private var sourceURL: URL? {
        let raw = hadith.authenticity.sourceUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        if hadith.layeredGrades != nil {
            guard LayeredContent.isSourceURL(raw),
                hadith.layeredArabicEdition?.sourceUrl.utf8.elementsEqual(raw.utf8) != true,
                hadith.layeredPublisherDetails?.sourceUrl?.utf8.elementsEqual(raw.utf8) != true
            else { return nil }
        }
        return URL(string: raw)
    }
}

// MARK: - Note editor

struct NoteEditorSheet: View {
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
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                TextEditor(text: $content)
                    .focused($isFocused)
                    .appFont(.body)
                    .foregroundStyle(palette.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(Theme.Spacing.sm)
                    .frame(minHeight: 160)
                    .background { ReaderSheetRow() }
                    .clipShape(Theme.Shape.control)
                if saveFailed { Text("Try again").appFont(.footnote).foregroundStyle(palette.destructive) }
            }
            .padding(Theme.Spacing.lg)
            .navigationTitle("Note")
            .appBarTypography()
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
                        guard isScopeCurrent(editingScope) else {
                            dismiss()
                            return
                        }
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
        .presentationBackground { ReaderSheetMaterial() }
        .preferredColorScheme(
            ReaderPalette.preferredColorScheme(
                for: readerTheme, localAppearance: readerLocalAppearance, systemDark: readerSystemDark))
    }
}

extension ReaderTranslation: Identifiable {
    var id: String { translationId }
}

/// A window-level pan recognizer that turns reader pages. SwiftUI gesture
/// arbitration between a vertical ScrollView and horizontal swipe never
/// resolves reliably, so the recognizer observes all touches simultaneously
/// (never canceling them) and only reacts to horizontal-dominant drags.
/// Vertical scrolling inside a page is untouched.
struct WindowSwipeRecognizer: UIViewRepresentable {
    var pageDirection: HorizontalDirection
    var isEnabled: () -> Bool
    var onTurn: (ReaderPageTurn) -> Void
    var onProgress: (CGFloat) -> Void = { _ in }
    var onRelease: ((ReaderPageTurn?) -> Void)? = nil
    var onBegin: (() -> Void)? = nil
    var onTouchActivity: ((Bool) -> Void)? = nil

    func makeCoordinator() -> ReaderPagingPanHandler {
        ReaderPagingPanHandler(
            pageDirection: pageDirection,
            isEnabled: isEnabled,
            onTurn: onTurn,
            onProgress: onProgress,
            onRelease: onRelease,
            onBegin: onBegin,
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
        context.coordinator.onBegin = onBegin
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
final class ReaderPagingHostView: UIView {
    var onWindowAvailable: ((UIWindow) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window { onWindowAvailable?(window) }
    }
}
