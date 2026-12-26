import ClerkKit
import ConvexMobile
import SwiftUI
import UIKit

struct DailyTranslation: Codable, Equatable {
    let text: String
    let language: String
    let source: String
    let sourceLabel: String
    let isAI: Bool
}

struct DailyHadith: Codable, Identifiable, Equatable {
    let _id: String
    let provider: String
    let canonicalId: String
    let providerHadithId: String
    let collectionSlug: String
    let collectionName: String
    let volumeId: String?
    let arabicText: String
    let englishText: String?
    let translation: DailyTranslation?
    let referenceDisplay: String
    let authenticity: ReaderAuthenticity
    var readerTarget: DailyReaderTarget? = nil
    var readingReference: String? = nil

    var id: String { _id }
    var ref: HadithRef {
        HadithRef(
            hadithId: _id, collectionSlug: collectionSlug, collectionName: collectionName,
            volumeId: volumeId, hadithNumber: providerHadithId, arabicText: arabicText,
            englishText: englishText, referenceDisplay: referenceDisplay, provider: provider)
    }
    var readerHadith: ReaderHadith {
        ReaderHadith(_id: _id, provider: provider, canonicalId: canonicalId, providerHadithId: providerHadithId,
                     collectionSlug: collectionSlug, volumeId: volumeId, chapterId: nil, arabicText: arabicText,
                     englishText: englishText, narrator: nil, referenceDisplay: referenceDisplay,
                     collectionName: collectionName, chapterName: nil, authenticity: authenticity)
    }
}

/// Home is a preview, not a second reader: long readings expand into a bounded
/// native scroller instead of pushing the Library out of reach.
enum TodayContentPolicy {
    static let collapsedCharacterLimit = 680
    static let expandedScrollHeight: CGFloat = 420
    static func needsCollapsedPreview(arabic: String, translation: String?) -> Bool {
        arabic.count + (translation?.count ?? 0) > collapsedCharacterLimit
    }
}

/// Daily reading is a public action and doesn't depend on the account socket.
private enum DailyHadithTransport {
    private struct Reply: Decodable {
        let status: String
        let value: DailyHadith?
    }

    static func fetch(endpoint: URL, locale: String, timezone: String) async throws -> DailyHadith? {
        var request = URLRequest(url: endpoint.appendingPathComponent("api/action"), timeoutInterval: 6)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "path": "actions/daily:getDailyHadith",
            "format": "json",
            "args": ["timezone": timezone, "translationLocale": locale],
        ])
        let bytes = try await URLSessionOfflineTransport.fetchBounded(request, limit: 512 * 1024, exactLength: false)
        let reply = try JSONDecoder().decode(Reply.self, from: bytes)
        guard reply.status == "success" else { throw URLError(.badServerResponse) }
        return reply.value
    }
}

private struct CachedDailyHadith: Codable { let hadith: DailyHadith }
private enum DailyHadithCache {
    private static func key(locale: String, timezone: String) -> String {
        let formatter = DateFormatter(); formatter.timeZone = TimeZone(identifier: timezone)
        formatter.dateFormat = "yyyy-MM-dd"
        return "today.daily-hadith.cache.v1.\(formatter.string(from: .now)).\(timezone).\(locale)"
    }
    static func load(locale: String, timezone: String) -> DailyHadith? {
        guard let data = UserDefaults.standard.data(forKey: key(locale: locale, timezone: timezone)) else { return nil }
        return try? JSONDecoder().decode(CachedDailyHadith.self, from: data).hadith
    }
    static func save(_ hadith: DailyHadith, locale: String, timezone: String) {
        guard let data = try? JSONEncoder().encode(CachedDailyHadith(hadith: hadith)) else { return }
        UserDefaults.standard.set(data, forKey: key(locale: locale, timezone: timezone))
    }
}

struct TodayGreetingText: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    let name: String?
    @Environment(\.locale) private var locale
    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(greetingContent)
        #else
        return greetingContent
        #endif
    }

    @ViewBuilder
    var greetingContent: some View {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(
                AppLocalization.format(
                    "As-salamu alaykum, %@", locale: locale, name.trimmingCharacters(in: .whitespacesAndNewlines)))
        } else {
            Text("As-salamu alaykum")
        }
    }
}

private struct DailyPassageColumn: LayoutValueKey {
    static let defaultValue = false
}

private struct TodayColumns: Layout {
    let fold: ClosedRange<CGFloat>?
    let minimumReadingWidth: CGFloat

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let gap = Theme.Spacing.xxl
        let leadingEnd = (fold?.lowerBound ?? width / 2) - gap / 2
        let trailingStart = (fold?.upperBound ?? width / 2) + gap / 2
        let paired = min(leadingEnd, width - trailingStart) >= minimumReadingWidth
        var nextRow: CGFloat = 0
        return subviews.map { child in
            let isDaily = paired && child[DailyPassageColumn.self]
            let x = isDaily ? trailingStart : 0
            let available = !paired ? width : (isDaily ? width - x : leadingEnd)
            let height = child.sizeThatFits(.init(width: available, height: nil)).height
            let frame = CGRect(x: x, y: isDaily ? 0 : nextRow, width: available, height: height)
            if !isDaily { nextRow = frame.maxY + Theme.Spacing.xl }
            return frame
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let height = frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, rect) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            view.place(
                at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                anchor: .topLeading, proposal: ProposedViewSize(rect.size))
        }
    }
}

enum HomeReadingRecord: Equatable {
    case library(ProgressEntry, HadithRef)
    case guest(GuestLayeredReadingPosition)

    var slug: String {
        switch self {
        case .library(let entry, _): entry.collectionSlug
        case .guest(let receipt): receipt.collection
        }
    }

    var name: String {
        switch self {
        case .library(_, let hadith):
            LibraryEditionGroup.collectionDisplayTitle(for: hadith.collectionSlug, original: hadith.collectionName)
        case .guest(let receipt):
            LibraryEditionGroup.collectionDisplayTitle(for: receipt.collection, original: receipt.collectionName)
        }
    }

    var updatedAt: Date {
        switch self {
        case .library(let entry, _): entry.updatedAt
        case .guest(let receipt): Date(timeIntervalSince1970: receipt.updatedAt / 1_000)
        }
    }

    var reference: String {
        switch self {
        case .library(_, let hadith): hadith.referenceDisplay
        case .guest(let receipt): receipt.reference
        }
    }

    var target: ReaderOpenTarget {
        let source = ReaderEntrySource.continueReading(slug)
        switch self {
        case .library(let entry, let hadith): return .resume(entry, hadith: hadith, entrySource: source)
        case .guest(let receipt): return .resumeGuest(receipt, entrySource: source)
        }
    }
}

enum HomeReadingHistory {
    static let recommendations = ["bukhari", "muslim", "abu-dawood"]

    static func workID(for slug: String) -> String {
        switch slug {
        case "fawaz-bukhari": "bukhari"
        case "fawaz-muslim": "muslim"
        case "fawaz-abudawud": "abu-dawood"
        default: LibraryEditionGroup.workID(for: slug)
        }
    }

    static func coverPosition(for slug: String) -> Int {
        ReaderModels.collections.firstIndex { $0.slug == workID(for: slug) }.map { $0 + 1 } ?? 0
    }

    static func recent(entries: [ProgressEntry], guest: [GuestLayeredReadingPosition]) -> [HomeReadingRecord] {
        let account = ContinueWidgetRoute.exactLibraryEntries(from: entries).compactMap { entry in
            entry.hadith.map { HomeReadingRecord.library(entry, $0) }
        }
        let candidates = account + guest.filter(\.isValid).map(HomeReadingRecord.guest)
        var seen = Set<String>()
        return Array(
            candidates.sorted {
                if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
                if $0.slug != $1.slug { return $0.slug < $1.slug }
                if case .library = $0, case .guest = $1 { return true }
                return false
            }.filter { seen.insert(workID(for: $0.slug)).inserted }.prefix(3))
    }
}

private struct HomeBookCard: Identifiable {
    let id: String
    let slug: String
    let name: String
    var reference: String?
    var progress: ContinueReadingProgress?
    var progressPending = false
    var record: HomeReadingRecord?

    var coverPosition: Int {
        HomeReadingHistory.coverPosition(for: slug)
    }
}

private struct HomeBookCenter: Equatable, Sendable {
    let slot: Int
    let distance: CGFloat
}

private struct HomeBookCenterKey: PreferenceKey {
    static let defaultValue: HomeBookCenter? = nil

    static func reduce(value: inout HomeBookCenter?, nextValue: () -> HomeBookCenter?) {
        guard let next = nextValue() else { return }
        if let value, next.distance >= value.distance { return }
        value = next
    }
}

private enum HomeReadingLayout {
    static func shelfHeight(_ typeSize: DynamicTypeSize) -> CGFloat {
        typeSize.isAccessibilitySize ? 240 : 222
    }
    static func coverWidth(_ size: CGSize) -> CGFloat { min(size.width * 0.43, size.height * 0.65) }
    static let progressWidth: CGFloat = 190
    static let progressHeight: CGFloat = 4
}

/// Both concrete headings determine the same reserved height. A loading
/// session must not guess whether this account has started a collection.
private struct HomeReadingHeadline: View {
    let title: LocalizedStringKey?

    private func heading(_ value: LocalizedStringKey) -> some View {
        Text(value)
            .appFont(.headline, weight: .semibold)
            .multilineTextAlignment(.center)
    }

    var body: some View {
        ZStack {
            heading("Start reading").hidden()
            heading("Continue reading").hidden()
            if let title {
                heading(title)
                    .foregroundStyle(Theme.textPrimary)
                    .shadow(color: Theme.background.opacity(0.65), radius: 4, y: 1)
                    .accessibilityAddTraits(.isHeader)
            } else {
                Capsule().frame(width: 110, height: 12)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct HomeReadingMetadata: View {
    let card: HomeBookCard?
    var loading = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale

    private var lines: Int { typeSize.isAccessibilitySize ? 2 : 1 }

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            ZStack {
                Color.clear.frame(width: HomeReadingLayout.progressWidth, height: HomeReadingLayout.progressHeight)
                if loading {
                    Capsule().frame(width: HomeReadingLayout.progressWidth, height: HomeReadingLayout.progressHeight)
                } else if let progress = card?.progress {
                    ProgressView(value: progress.fraction)
                        .tint(Theme.accent)
                        .frame(width: HomeReadingLayout.progressWidth, height: HomeReadingLayout.progressHeight)
                        .accessibilityHidden(true)
                } else if card?.progressPending == true {
                    ContentSkeleton(kind: .progressLine, label: "Loading reading progress")
                }
            }
            ZStack {
                Text(verbatim: card?.name ?? "Collection")
                    .appFont(.subheadline, weight: .semibold)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(lines, reservesSpace: true)
                    .opacity(loading || card == nil ? 0 : 1)
                    .accessibilityHidden(loading || card == nil)
                if loading { Capsule().frame(width: 126, height: 12) }
            }
            ZStack {
                let reference = card?.progress?.label(locale: locale) ?? card?.reference
                Text(verbatim: reference ?? "Reference")
                    .appFont(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(lines, reservesSpace: true)
                    .opacity(reference == nil ? 0 : 1)
                    .accessibilityHidden(reference == nil)
                if loading { Capsule().frame(width: 96, height: 9) }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct HomeReadingCarouselSkeleton: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            HomeReadingHeadline(title: nil)
            VStack(spacing: Theme.Spacing.sm) {
                GeometryReader { viewport in
                    let width = HomeReadingLayout.coverWidth(viewport.size)
                    let height = min(viewport.size.height, width / 0.66)
                    HStack(spacing: Theme.Spacing.md) {
                        ForEach(-1...1, id: \.self) { offset in
                            RoundedRectangle(cornerRadius: 5)
                                .frame(width: width, height: height)
                                .scaleEffect(
                                    WelcomeStrip.scale(
                                        offset: CGFloat(offset) * (width + Theme.Spacing.md),
                                        stride: width + Theme.Spacing.md, reduced: reducedMotion || voiceOver))
                        }
                    }
                    .frame(width: viewport.size.width, height: viewport.size.height)
                    .clipped()
                }
                .frame(height: HomeReadingLayout.shelfHeight(typeSize))
                .padding(.horizontal, -Theme.Spacing.lg)
                HomeReadingMetadata(card: nil, loading: true)
            }
        }
        .foregroundStyle(palette.surfaceElevated)
        .modifier(ShimmerSweep())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading reading progress")
        .accessibilityIdentifier("today.continueLoading")
    }
}

private struct HomeBookCarousel: View {
    let cards: [HomeBookCard]
    let looping: Bool
    let namespace: Namespace.ID
    let open: (HomeBookCard, ReaderEntrySource) -> Void
    @State private var position: Int?
    @State private var actualCenter: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale

    init(
        cards: [HomeBookCard], looping: Bool, namespace: Namespace.ID,
        open: @escaping (HomeBookCard, ReaderEntrySource) -> Void
    ) {
        self.cards = cards
        self.looping = looping
        self.namespace = namespace
        self.open = open
        _position = State(initialValue: looping ? cards.count * 50 : 0)
    }

    private var loops: Bool { looping && !voiceOver && cards.count > 1 }
    private var count: Int { cards.count * (loops ? 101 : 1) }
    private var centered: Int { loops ? cards.count * 50 : 0 }
    private var selected: HomeBookCard? {
        guard !cards.isEmpty else { return nil }
        return cards[max(0, actualCenter ?? position ?? centered) % cards.count]
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            GeometryReader { viewport in
                let width = HomeReadingLayout.coverWidth(viewport.size)
                let center = viewport.frame(in: .global).midX
                let stride = width + Theme.Spacing.md
                let reduced = reduceMotion || voiceOver
                ScrollViewReader { scroll in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: Theme.Spacing.md) {
                            ForEach(0..<count, id: \.self) { slot in
                                let card = cards[slot % cards.count]
                                let source: ReaderEntrySource =
                                    looping
                                    ? .homeRecommendation(card.slug, slot: slot) : .continueReading(card.slug)
                                Button {
                                    open(card, source)
                                } label: {
                                    CollectionCover.catalog(slug: card.slug)
                                        .readerEntrySource(source, in: namespace) { frame in
                                            WelcomeStrip.scale(
                                                offset: frame.frame(in: .global).midX - center,
                                                stride: stride, reduced: reduced)
                                        }
                                        .frame(width: width, height: viewport.size.height)
                                        .visualEffect { cover, frame in
                                            let offset = frame.frame(in: .global).midX - center
                                            return cover.scaleEffect(
                                                WelcomeStrip.scale(
                                                    offset: offset, stride: stride,
                                                    reduced: reduced))
                                        }
                                }
                                .buttonStyle(QuietPressStyle())
                                .accessibilityLabel(Text(verbatim: card.name))
                                .accessibilityValue(
                                    Text(verbatim: card.progress?.label(locale: locale) ?? card.reference ?? "")
                                )
                                .accessibilityIdentifier(
                                    (looping ? "today.startCard." : "today.continueCard.") + card.slug
                                )
                                .background {
                                    GeometryReader { frame in
                                        Color.clear.preference(
                                            key: HomeBookCenterKey.self,
                                            value: .init(
                                                slot: slot, distance: abs(frame.frame(in: .global).midX - center)))
                                    }
                                }
                                .id(slot)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollPosition(id: $position, anchor: .center)
                    .contentMargins(.horizontal, max(0, (viewport.size.width - width) / 2), for: .scrollContent)
                    .scrollIndicators(.hidden)
                    .modifier(WelcomeSnap(enabled: true))
                    .modifier(HomeBookLoopRebase(position: $position, count: cards.count, looping: loops))
                    .onPreferenceChange(HomeBookCenterKey.self) { center in
                        if actualCenter != center?.slot { actualCenter = center?.slot }
                    }
                    .task(id: centered) {
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        var transaction = Transaction(animation: nil)
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            position = centered
                            scroll.scrollTo(centered, anchor: .center)
                        }
                    }
                }
            }
            .frame(height: HomeReadingLayout.shelfHeight(typeSize))
            .padding(.horizontal, -Theme.Spacing.lg)
            HomeReadingMetadata(card: selected)
        }
        .onChange(of: cards.map(\.id)) { _, _ in position = centered }
        .onChange(of: voiceOver) { _, _ in position = centered }
    }
}

private struct HomeBookLoopRebase: ViewModifier {
    @Binding var position: Int?
    let count: Int
    let looping: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { _, phase in
                guard phase == .idle, looping, count > 1, let current = position,
                    current < count * 2 || current >= count * 99
                else { return }
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { position = count * 50 + current % count }
            }
        } else {
            content
        }
    }
}

private struct HomeGoalRing: View {
    let progress: ReadingProgress
    let palette: ReaderPalette
    let action: () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var minutes: Int64 { max(0, progress.todayMillis / 60_000) }
    private var target: Int { max(0, progress.targetMinutes) }
    private var fraction: CGFloat {
        target > 0 ? min(1, max(0, CGFloat(progress.todayMillis) / (CGFloat(target) * 60_000))) : 0
    }

    var body: some View {
        let button = Button(action: action) {
            ZStack(alignment: .bottom) {
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(palette.interactiveSoft, style: .init(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle()
                    .trim(from: 0, to: 0.75 * fraction)
                    .stroke(palette.interactive, style: .init(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .opacity(fraction > 0 ? 1 : 0)
                VStack(spacing: 0) {
                    Text(verbatim: minutes.formatted(.number.locale(locale)))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText())
                    Text(verbatim: target.formatted(.number.locale(locale)))
                        .font(.system(size: 8, weight: .medium).monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                }
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.42)
                .frame(width: 22)
                .padding(.bottom, 2)
            }
            .frame(width: 31, height: 31)
            .frame(width: 36, height: 36)
            .padding(Theme.Spacing.xs)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("home_title", tableName: "ReadingActivity"))
        .accessibilityValue(
            Text(
                verbatim: [
                    String(localized: "today", table: "ReadingActivity", locale: locale) + ": " + duration(minutes),
                    String(localized: "goal", table: "ReadingActivity", locale: locale) + ": "
                        + duration(Int64(target)),
                ].joined(separator: ", "))
        )
        .accessibilityIdentifier("today.readingGoalRing")
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: fraction)

        if #available(iOS 26.0, *) {
            button.glassEffect(.regular.interactive(), in: Circle())
        } else {
            button.background(.regularMaterial, in: Circle())
        }
    }

    private func duration(_ minutes: Int64) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.minutes], width: .wide).locale(locale))
    }
}

private struct HomeReadingGoalsScroll: ViewModifier {
    let request: Int
    let offset: CGFloat?
    let spread: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.modifier(HomeReadingGoalsScrollPosition(request: request, offset: offset, spread: spread))
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct HomeReadingGoalsScrollPosition: ViewModifier {
    let request: Int
    let offset: CGFloat?
    let spread: Bool
    @State private var position = ScrollPosition(edge: .top)
    @State private var handledRequest = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onChange(of: request) { _, _ in scrollIfRequested() }
            .onChange(of: offset) { _, _ in scrollIfRequested() }
    }

    private func scrollIfRequested() {
        guard handledRequest != request, let offset, offset.isFinite else { return }
        handledRequest = request
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
            position.scrollTo(y: max(0, offset))
        }
    }
}

private struct ActivityWidgetRequestKey: EnvironmentKey {
    static let defaultValue: Binding<ReadingWidgetDestination?>? = nil
}
extension EnvironmentValues {
    var activityWidgetRequest: Binding<ReadingWidgetDestination?>? {
        get { self[ActivityWidgetRequestKey.self] }
        set { self[ActivityWidgetRequestKey.self] = newValue }
    }
}

private struct DailyShortcutRequestKey: EnvironmentKey { static let defaultValue: Binding<UUID?>? = nil }
extension EnvironmentValues {
    var dailyShortcutRequest: Binding<UUID?>? {
        get { self[DailyShortcutRequestKey.self] }
        set { self[DailyShortcutRequestKey.self] = newValue }
    }
}

/// A single short acknowledgement precedes the existing offer route. The
/// account captured at touch-down is revalidated before performing the action.
enum HomePlusMotionPolicy {
    static let tapDuration: Double = 0.30
    static let revealHold: Double = 0.10
    static let dismissDuration: Double = 0.17

    // The template image is 420 × 55, with 51 visible rows.
    static let visibleWordmarkRatio: CGFloat = 51 / 420
    static let idleSweepDuration: Double = 0.65
    static let idleRest: Double = 8

    static func isVisible(scope: ReadingActivityScope?, confirmedPlus: Bool, privatePreview: Bool) -> Bool {
        scope != nil && !confirmedPlus && !privatePreview
    }

    static func permits(
        requested: ReadingActivityScope, current: ReadingActivityScope?,
        confirmedPlus: Bool, homeVisible: Bool
    ) -> Bool {
        requested == current && !confirmedPlus && homeVisible
    }

    static func allowsMotion(reduced: Bool, lowPower: Bool, homeVisible: Bool) -> Bool {
        !reduced && !lowPower && homeVisible
    }

    static func reversesOnReturn(
        opened: ReadingActivityScope?, current: ReadingActivityScope?, member: Bool,
        headerOnscreen: Bool, motionAllowed: Bool
    ) -> Bool {
        opened != nil && opened == current && !member && headerOnscreen && motionAllowed
    }
}

private struct HomePlusWordmark: View {
    let wordmarkWidth: CGFloat
    let scene: ReaderPreset
    let sceneDark: Bool
    let scope: ReadingActivityScope?
    let homeVisible: Bool
    let member: Bool
    let onOpen: (ReadingActivityScope) -> Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.layoutDirection) private var direction
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var reveal: CGFloat = 0
    @State private var ripple: CGFloat = 0
    @State private var idleShine: CGFloat = -1.5
    @State private var idleScale: CGFloat = 1
    @State private var tapping = false
    @State private var pressScale: CGFloat = 1
    @State private var openedScope: ReadingActivityScope?
    @State private var headerOnscreen = true
    @State private var measuredMarkWidth: CGFloat?
    @State private var tapTask: Task<Void, Never>?

    private var pigment: Color { PaywallAccent.pigment(for: scene, dark: sceneDark) }
    private var highlight: Color { pigment.opacity(0.90) }
    private var plusHeight: CGFloat {
        (measuredMarkWidth ?? wordmarkWidth) * HomePlusMotionPolicy.visibleWordmarkRatio
    }
    private var requestedOpen: Bool { openedScope != nil }
    private var motionAllowed: Bool {
        HomePlusMotionPolicy.allowsMotion(reduced: reduced, lowPower: lowPower, homeVisible: homeVisible)
    }
    private var idleAllowed: Bool {
        motionAllowed && headerOnscreen && scope != nil && !member && !tapping && !requestedOpen && !opaque
    }

    var body: some View {
        HStack(spacing: 2) {
            mark
                .frame(maxWidth: wordmarkWidth)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: {
                    measuredMarkWidth = $0
                }
                .layoutPriority(1)
                .accessibilityLabel(Text("Home"))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("today.homeHeading")
            if scope != nil { plusButton }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.frame(in: .scrollView(axis: .vertical)).maxY > 0
        } action: {
            headerOnscreen = $0
        }
        .task(id: idleAllowed) { await idleLoop() }
        .onChange(of: headerOnscreen) { _, visible in if !visible && !requestedOpen { resetTap() } }
        .onChange(of: homeVisible) { _, visible in
            if visible { settleReturningHome() } else if !requestedOpen { resetTap() }
        }
        .onAppear { if homeVisible { settleReturningHome() } }
        .onChange(of: scope) { _, _ in resetTap() }
        .onChange(of: reduced) { _, value in if value && tapping { resetTap() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            if lowPower && tapping { resetTap() }
        }
        .onDisappear { if !requestedOpen { resetTap() } }
    }

    private var glyph: some View {
        Image("HadithlyWordmark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
    }

    private var mark: some View {
        glyph.foregroundStyle(member ? pigment.opacity(0.92) : Theme.textPrimary)
            .overlay {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    let isRTL = direction == .rightToLeft
                    // First the nearest letters become pigment, then the far
                    // edge. All pigment is masked to the real wordmark.
                    let sweepDirection: CGFloat = isRTL ? -1 : 1
                    glyph
                        .foregroundStyle(
                            LinearGradient(
                                colors: [highlight, pigment, highlight, pigment],
                                startPoint: .top, endPoint: .bottom)
                        )
                        .mask {
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .white, location: 0.15),
                                    .init(color: .white, location: 1),
                                ],
                                startPoint: isRTL ? .trailing : .leading,
                                endPoint: isRTL ? .leading : .trailing
                            )
                            .frame(width: width * 1.5)
                            .frame(maxWidth: .infinity)
                            .offset(x: sweepDirection * width * 1.3 * (1 - reveal))
                        }
                }
                .opacity(min(1, Double(reveal * 4)))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }

    private var plusGlyph: some View {
        // A rounded, substantial cross, matching the visible cap-height of
        // the artwork itself (not its transparent image bounds).
        let thickness = plusHeight * 0.28
        return Path { path in
            let inset = thickness / 2
            let center = plusHeight / 2
            path.move(to: CGPoint(x: center, y: inset))
            path.addLine(to: CGPoint(x: center, y: plusHeight - inset))
            path.move(to: CGPoint(x: inset, y: center))
            path.addLine(to: CGPoint(x: plusHeight - inset, y: center))
        }
        .stroke(style: StrokeStyle(lineWidth: thickness, lineCap: .round, lineJoin: .round))
        .frame(width: plusHeight, height: plusHeight)
    }

    private var plusButton: some View {
        Button(action: press) {
            ZStack {
                // The tap echo expands from the cross itself; no enclosing
                // badge or visible circular background.
                plusGlyph
                    .foregroundStyle(highlight)
                    .scaleEffect(1 + 0.9 * ripple)
                    .opacity(tapping || requestedOpen ? Double(1 - ripple) * 0.44 : 0)
                    .allowsHitTesting(false)

                ZStack {
                    if opaque || member {
                        plusGlyph.foregroundStyle(pigment)
                    } else {
                        LinearGradient(
                            stops: [
                                .init(color: highlight, location: 0),
                                .init(color: pigment, location: 0.44),
                                .init(color: highlight, location: 0.62),
                                .init(color: pigment, location: 1),
                            ],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                        .overlay {
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [.clear, .white.opacity(0.8), .clear],
                                        startPoint: .leading, endPoint: .trailing)
                                )
                                .frame(width: plusHeight * 0.65, height: plusHeight * 1.7)
                                .rotationEffect(.degrees(17))
                                .offset(x: plusHeight * idleShine)
                        }
                        .frame(width: plusHeight, height: plusHeight)
                        .mask { plusGlyph }
                    }
                }
                .scaleEffect(idleScale * pressScale)
            }
            .padding(.leading, 3)
            .frame(width: max(44, plusHeight + 6), height: max(44, plusHeight + 6), alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(homeVisible && !tapping && !requestedOpen)
        .accessibilityLabel(Text(verbatim: "Hadithly+"))
        .accessibilityHint(member ? Text("Manage subscription") : Text("See plans"))
        .accessibilityIdentifier("today.plus")
    }

    @MainActor private func press() {
        guard !tapping, !requestedOpen, homeVisible, let scope else { return }
        AppHaptics.impact(.soft)
        if !motionAllowed || member {
            _ = onOpen(scope)
            return
        }
        tapping = true
        withAnimation(.easeOut(duration: 0.10)) { pressScale = 0.94 }
        ripple = 0
        tapTask?.cancel()
        tapTask = Task { @MainActor in
            // One display interval establishes the initial cross before its
            // scale/fade begins; the wordmark stays anchored throughout.
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: HomePlusMotionPolicy.tapDuration)) {
                reveal = 1
                ripple = 1
                pressScale = 1
            }
            do {
                try await Task.sleep(for: .seconds(HomePlusMotionPolicy.tapDuration + HomePlusMotionPolicy.revealHold))
            } catch { return }
            guard !Task.isCancelled, self.scope == scope, homeVisible else {
                resetTap()
                return
            }
            openedScope = scope
            tapping = false
            if !onOpen(scope) { resetTap() }
        }
    }

    @MainActor private func settleReturningHome() {
        guard requestedOpen else { return }
        let reverse = HomePlusMotionPolicy.reversesOnReturn(
            opened: openedScope, current: scope, member: member,
            headerOnscreen: headerOnscreen, motionAllowed: motionAllowed)
        resetTap(reverse: reverse)
    }

    @MainActor private func resetTap(reverse: Bool = false) {
        tapTask?.cancel()
        tapTask = nil
        tapping = false
        openedScope = nil
        pressScale = 1
        ripple = 0
        withAnimation(reverse ? .easeOut(duration: HomePlusMotionPolicy.dismissDuration) : nil) { reveal = 0 }
    }

    @MainActor private func idleLoop() async {
        defer {
            idleShine = -1.5
            idleScale = 1
        }
        guard idleAllowed else { return }
        do {
            try await Task.sleep(for: .seconds(1.5))
            while !Task.isCancelled {
                idleShine = -1.5
                withAnimation(.easeInOut(duration: HomePlusMotionPolicy.idleSweepDuration)) { idleShine = 1.5 }
                withAnimation(.easeOut(duration: 0.25)) { idleScale = 1.025 }
                try await Task.sleep(for: .seconds(0.28))
                withAnimation(.easeOut(duration: 0.37)) { idleScale = 1 }
                try await Task.sleep(for: .seconds(HomePlusMotionPolicy.idleRest))
            }
        } catch { return }
    }
}

struct TodayView: View {
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @ObservedObject private var livePreview = LivePreviewObserver.shared
    #endif
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.homeHandoffLayoutReady) private var homeHandoffLayoutReady
    @Environment(ReadingActivity.self) private var readingActivity: ReadingActivity?
    private enum HomeAnchor { case readingGoals, daily, consistency, content, bottom }
    @Environment(\.dailyShortcutRequest) private var dailyShortcutRequest
    @Environment(\.activityWidgetRequest) private var activityWidgetRequest
    @State private var readingGoalsOffset: CGFloat?
    @State private var readingGoalsScrollRequest = 0
    @State private var fold: ClosedRange<CGFloat>?
    @ScaledMetric(relativeTo: .body) private var minimumReadingWidth: CGFloat = 250

    private func dashboard(in viewport: GeometryProxy) -> some View {
        let regular = widthClass == .regular
        let spread = ReadingStage.showsSpread(
            size: viewport.size, regularWidth: regular,
            accessibility: typeSize.isAccessibilitySize,
            division: viewport.verticalReadingDivision)
        let portrait = regular && !spread
        let measure = ReadingStage.column - 2 * Theme.Spacing.xl
        let layout =
            spread
            ? AnyLayout(TodayColumns(fold: fold, minimumReadingWidth: minimumReadingWidth))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: portrait ? Theme.Spacing.xxl : Theme.Spacing.xl))
        return ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: portrait ? Theme.Spacing.xl : TabHeading.contentGap) {
                    header {
                        if #available(iOS 18.0, *) {
                            readingGoalsScrollRequest += 1
                        } else {
                            withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.35)) {
                                scroll.scrollTo(HomeAnchor.readingGoals, anchor: .top)
                            }
                        }
                    }.modifier(HomeHandoffBeat(index: 0))
                    continueReadingSection
                    layout {
                        dailySection
                            .id(HomeAnchor.daily)
                            .modifier(HomeHandoffBeat(index: 2))
                            .layoutValue(key: DailyPassageColumn.self, value: true)
                        HomeReadingGoalsCard(onKeepReading: keepReading)
                            .modifier(HomeHandoffBeat(index: 3))
                            .id(HomeAnchor.readingGoals)
                            .onGeometryChange(for: CGFloat.self) {
                                $0.frame(in: .named(HomeAnchor.content)).minY
                            } action: { offset in
                                readingGoalsOffset = offset
                            }
                    }
                    .onGeometryChange(for: ClosedRange<CGFloat>?.self) { proxy in
                        proxy.verticalReadingDivision
                    } action: {
                        fold = $0
                    }
                    HomeReadingCalendarCard()
                        .id(HomeAnchor.consistency)
                        .modifier(HomeHandoffBeat(index: 4))
                    Color.clear.frame(height: 0).id(HomeAnchor.bottom).accessibilityHidden(true)
                }
                .frame(maxWidth: portrait ? measure : 1_160)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.bottom, Theme.Spacing.lg)
                .coordinateSpace(name: HomeAnchor.content)
            }
            .modifier(
                HomeReadingGoalsScroll(request: readingGoalsScrollRequest, offset: readingGoalsOffset, spread: spread)
            )
            .contentMargins(.top, portrait ? Theme.Spacing.xl : TabHeading.topInset, for: .scrollContent)
            .scenicHeader()
            .task(id: activityWidgetRequest?.wrappedValue) {
                guard let binding = activityWidgetRequest, let destination = binding.wrappedValue else { return }
                await Task.yield()
                guard !Task.isCancelled, binding.wrappedValue == destination else { return }
                binding.wrappedValue = nil
                withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.35)) {
                    scroll.scrollTo(
                        destination == .goal ? HomeAnchor.readingGoals : HomeAnchor.consistency, anchor: .top)
                }
            }
            .task(id: dailyShortcutRequest?.wrappedValue) {
                guard let binding = dailyShortcutRequest, let request = binding.wrappedValue else { return }
                await Task.yield()
                guard !Task.isCancelled, binding.wrappedValue == request else { return }
                binding.wrappedValue = nil
                withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.35)) {
                    scroll.scrollTo(HomeAnchor.daily, anchor: .top)
                }
            }
        }
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: { size in
            if size.width > 0, size.height > 0, let readiness = homeHandoffLayoutReady,
                !readiness.wrappedValue
            {
                readiness.wrappedValue = true
            }
        }
    }

    let readerEntry: ReaderEntryPresentation
    let openSettings: () -> Void
    var homePlusScope: ReadingActivityScope? = nil
    var homePlusVisible = false
    var appearancePreviewOnly = false
    var openPlus: (ReadingActivityScope) -> Bool = { _ in false }
    @Environment(\.locale) private var locale
    @Environment(AppEnvironment.self) private var environment
    @Environment(Clerk.self) private var clerk: Clerk?
    #if FAWAZ_PREVIEW
    @Environment(FawazPreviewSession.self) private var preview
    #endif
    @Environment(UserLibraryModel.self) private var library
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var undoNotice: SavedUndoNotice?
    @State private var dailyHadith: DailyHadith?
    @State private var isLoadingDaily = true
    @State private var dailyRequest = UUID()
    @State private var loadFailed = false
    @State private var isOffline = false
    @State private var noteTarget: DailyHadith?
    @State private var showingDailySource = false
    @ScaledMetric(relativeTo: .title2) private var wordmarkWidth: CGFloat = 142
    @State private var readingRouteTask: Task<Void, Never>?
    @State private var showReadingRouteUnavailable = false

    #if DEBUG
    private var previewState: String?
    @State private var previewRequests = 0
    init(
        readerEntry: ReaderEntryPresentation, openSettings: @escaping () -> Void = {}, previewState: String? = nil,
        homePlusScope: ReadingActivityScope? = nil, homePlusVisible: Bool = false,
        appearancePreviewOnly: Bool = false,
        openPlus: @escaping (ReadingActivityScope) -> Bool = { _ in false }
    ) {
        self.readerEntry = readerEntry
        self.openSettings = openSettings
        self.previewState = previewState
        self.homePlusScope = homePlusScope
        self.homePlusVisible = homePlusVisible
        self.appearancePreviewOnly = appearancePreviewOnly
        self.openPlus = openPlus
    }
    #endif

    private var preferences: ReaderPreferences { environment.preferences.preferences }
    private var readerPalette: ReaderPalette {
        ReaderPalette.resolvedApp(preferences, systemDark: systemColorScheme == .dark)
    }

    private var guestContinues: [GuestLayeredReadingPosition] {
        guard clerk?.session == nil else { return [] }
        return GuestReaderEntry.positions(in: environment)
    }

    private var recentReading: [HomeReadingRecord] {
        #if DEBUG
        if previewState == "wadi" {
            let sample = NativeFinishingFixtureView.wadiDaily
            let entry = ProgressEntry(
                collectionSlug: sample.collectionSlug, hadith: sample.ref,
                updatedAt: Date(timeIntervalSince1970: 0))
            return [.library(entry, sample.ref)]
        }
        #endif
        guard !AppMode.isPrivatePreview, environment.offline.usesAuthoritativeReaderCatalog else {
            return HomeReadingHistory.recent(entries: library.progress, guest: guestContinues)
        }
        let admitted = Set(shelfCollections.map(\.slug))
        return HomeReadingHistory.recent(
            entries: library.progress.filter { admitted.contains($0.collectionSlug) },
            guest: guestContinues.filter { admitted.contains($0.collection) })

    }

    private var recommendations: [HomeBookCard] {
        let visible = LibraryEditionGroup.visible(shelfCollections)
        return HomeReadingHistory.recommendations.compactMap { slug in
            guard
                AppMode.isPrivatePreview || !environment.offline.usesAuthoritativeReaderCatalog
                    || visible.contains(where: { $0.id == slug })
            else { return nil }
            return recommendationCard(slug)
        }
    }

    private func recommendationCard(_ slug: String) -> HomeBookCard? {
        ReaderModels.collections.first { $0.slug == slug }.map {
            HomeBookCard(id: slug, slug: slug, name: slug == "abu-dawood" ? "Sunan Abu Dawud" : $0.name)
        }
    }

    private var isFixtureReadingLoading: Bool {
        #if DEBUG
        previewState == "reading-loading" && AutomationContext.allows("-NativePolishFixture")
        #else
        false
        #endif
    }

    private var fixtureRecommendationCards: [HomeBookCard]? {
        #if DEBUG
        guard previewState == "reading-ready", AutomationContext.allows("-NativePolishFixture") else { return nil }
        return HomeReadingHistory.recommendations.compactMap(recommendationCard)
        #else
        return nil
        #endif
    }

    private var recentCards: [HomeBookCard] {
        recentReading.map { record in
            let progress: ContinueReadingProgress?
            let progressPending: Bool
            switch record {
            case .library(let entry, let hadith):
                progress = continueProgress(entry, hadith: hadith)
                progressPending =
                    progress == nil && hadith.provider == "sunnah_now" && environment.widgetProgress.isLoading
            case .guest:
                progress = nil
                progressPending = false
            }
            return HomeBookCard(
                id: HomeReadingHistory.workID(for: record.slug), slug: record.slug,
                name: record.name, reference: record.reference, progress: progress,
                progressPending: progressPending, record: record)
        }
    }

    var body: some View {
        #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
        return AnyView(renderedContent)
        #else
        return renderedContent
        #endif
    }

    @ViewBuilder private var renderedContent: some View {
        if appearancePreviewOnly {
            VStack(alignment: .leading, spacing: TabHeading.contentGap) {
                header(onReadingGoals: {})
                continueReadingSection
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, TabHeading.topInset)
            .padding(.bottom, Theme.Spacing.sm)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            todayContent
        }
    }

    var todayContent: some View {
        GeometryReader { viewport in
            dashboard(in: viewport)
        }
        .safeAreaInset(edge: .bottom) {
            if let notice = undoNotice {
                SavedUndoBanner(notice: notice, onExpire: { if undoNotice?.id == notice.id { undoNotice = nil } })
            }
        }
        .environment(\.presentSavedUndo) { notice in
            withAnimation(reducedMotion ? nil : .easeOut(duration: InterfaceMotion.step)) { undoNotice = notice }
        }
        .appTabTitle("Home")
        .task(id: "\(preferences.translationLocale)|\(preferences.arabicVisible)|\(preferences.translationVisible)") {
            if AppMode.isPrivatePreview {
                isLoadingDaily = false
                return
            }
            library.refresh()
#if DEBUG
            if previewState != nil { await loadDailyHadith(); return }
#endif
            ReaderPrefetch.warmEntry(convex: environment.convex,
                                     target: ReaderPrefetchTargets.entryTarget(progress: library.continueReading), pages: environment.readerPages)
            await loadDailyHadith()
        }
        .onDisappear { readingRouteTask?.cancel() }
        .refreshable {
            if environment.offline.usesAuthoritativeReaderCatalog { await environment.offline.refreshContentCatalog() }
            await loadDailyHadith()
        }
        .alert("Could not open this collection", isPresented: $showReadingRouteUnavailable) {
            Button("OK", role: .cancel) {}
        }
        .sheet(item: $noteTarget) { hadith in
            TodayNoteEditor(
                initialContent: library.notes.first(where: { $0.hadith?.hadithId == hadith._id })?.noteContent,
                onSave: { content in library.saveNote(hadith.ref, content: content); noteTarget = nil }
            )
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showingDailySource) {
            if let dailyHadith {
                HadithSourceSheet(hadith: dailyHadith.readerHadith)
                    .environment(\.readerPalette, readerPalette)
                    .environment(\.readerTheme, preferences.appTheme)
                    .presentationDetents([.medium])
            }
        }
    }

    private func header(onReadingGoals: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.md) {
                HomePlusWordmark(
                    wordmarkWidth: wordmarkWidth,
                    scene: preferences.appScenery(systemDark: systemColorScheme == .dark),
                    sceneDark: readerPalette.isDark,
                    scope: homePlusScope, homeVisible: homePlusVisible, member: environment.purchases.hasProEntitlement,
                    onOpen: openPlus)
                HStack(spacing: Theme.Spacing.sm) {
                    if let activity = readingActivity, let scope = currentReadingActivityScope(clerk),
                        activity.isBound(to: scope), !activity.storageUnavailable
                    {
                        HomeGoalRing(progress: activity.progress, palette: readerPalette, action: onReadingGoals)
                    }
                    profileButton
                }
            }
            TimelineView(.everyMinute) { context in
                Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide).locale(locale))
                    .appFont(.subheadline)
                    .foregroundStyle(Theme.textPrimary.opacity(0.92))
                    .accessibilityIdentifier("today.date")
            }
        }
        .shadow(color: Theme.background.opacity(0.40), radius: 4, y: 1)
    }

    @ViewBuilder private var profileButton: some View {
        let button = Button {
            readingRouteTask?.cancel()
            openSettings()
        } label: {
            let owner = currentLibrarySession()
            let user =
                clerk?.session?.status == .active && clerk?.session?.id == owner?.id
                    && clerk?.session?.user?.id == owner?.subject ? clerk?.session?.user : nil
            ProfileAvatarContent(user: user, style: ProfileAvatarStyle.current(user), diameter: 36)
                .padding(Theme.Spacing.xs)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Profile"))
        .accessibilityIdentifier("today.settings")

        let avatar = Group {
            if #available(iOS 26.0, *) {
                button.glassEffect(.regular.interactive(), in: Circle())
            } else {
                button.background(.regularMaterial, in: Circle())
            }
        }
        if #available(iOS 18, *), !reducedMotion {
            avatar.matchedTransitionSource(id: ProfileEntrySource.avatar, in: readerEntry.namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: 22))
            }
        } else {
            avatar
        }
    }

    @ViewBuilder private var continueReadingSection: some View {
        let scope = library.actionScope
        let records = recentCards
        let unavailable = ContinueWidgetRoute.destination(
            from: library.progress, guest: guestContinues.first, unavailable: library.unavailableTargets)
        VStack(spacing: Theme.Spacing.sm) {
            if isFixtureReadingLoading {
                HomeReadingCarouselSkeleton()
            } else if let cards = fixtureRecommendationCards {
                HomeReadingHeadline(title: "Start reading")
                HomeBookCarousel(cards: cards, looping: true, namespace: readerEntry.namespace) { _, _ in }
            } else if case .unavailable = unavailable {
                HomeReadingHeadline(title: "Continue reading")
                homeShell {
                    Text(WidgetContinueSnapshot.unavailableMessage(locale: preferences.uiLocale))
                        .foregroundStyle(readerPalette.textSecondary)
                        .accessibilityIdentifier("today.continueUnavailable")
                }
            } else if !records.isEmpty {
                HomeReadingHeadline(title: "Continue reading")
                HomeBookCarousel(cards: records, looping: false, namespace: readerEntry.namespace) { card, _ in
                    guard library.isActionCurrent(scope), let record = card.record,
                        let current = recentReading.first(where: { $0.slug == record.slug })
                    else { return }
                    readingRouteTask?.cancel()
                    readerEntry.open(current.target)
                }
            } else if !AppMode.isPrivatePreview && library.positionsLoadState == .loading {
                HomeReadingCarouselSkeleton()
            } else if !AppMode.isPrivatePreview
                && (library.positionsLoadState == .failed || hasUnreadableGuestHistory || !library.progress.isEmpty)
            {
                HomeReadingHeadline(title: "Continue reading")
                homeShell {
                    Text(WidgetContinueSnapshot.unavailableMessage(locale: preferences.uiLocale))
                        .foregroundStyle(readerPalette.textSecondary)
                        .accessibilityIdentifier("today.continueUnavailable")
                }
            } else if !recommendations.isEmpty {
                HomeReadingHeadline(title: "Start reading")
                HomeBookCarousel(cards: recommendations, looping: true, namespace: readerEntry.namespace) {
                    card, source in
                    guard library.isActionCurrent(scope) else { return }
                    openRecommendation(card.slug, source: source)
                }
            } else if environment.offline.usesAuthoritativeReaderCatalog && shelfCollections.isEmpty {
                homeShell {
                    VStack(spacing: Theme.Spacing.sm) {
                        Text("No collections available").foregroundStyle(Theme.textSecondary)
                        Button("Try again") { Task { await environment.offline.refreshContentCatalog() } }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .modifier(HomeHandoffBeat(index: 1))
    }

    private var hasUnreadableGuestHistory: Bool {
        clerk?.session == nil && currentLibrarySession() == nil && !environment.offline.guestLayeredPositions.isEmpty
    }

    private func keepReading() {
        let scope = library.actionScope
        guard library.isActionCurrent(scope) else { return }
        if let record = recentReading.first {
            readingRouteTask?.cancel()
            readerEntry.open(record.target)
        } else if !library.unavailableTargets.isEmpty || hasUnreadableGuestHistory || !library.progress.isEmpty
            || (!AppMode.isPrivatePreview && library.positionsLoadState != .ready)
        {
            showReadingRouteUnavailable = true
        } else if let recommendation = recommendations.first {
            openRecommendation(recommendation.slug)
        } else {
            showReadingRouteUnavailable = true
        }
    }

    private func openRecommendation(_ work: String, source: ReaderEntrySource? = nil) {
        readingRouteTask?.cancel()
        let scope = library.actionScope
        readingRouteTask = Task {
            @MainActor func group() -> LibraryEditionGroup? {
                #if FAWAZ_PREVIEW
                let aliases = ["bukhari": "fawaz-bukhari", "muslim": "fawaz-muslim", "abu-dawood": "fawaz-abudawud"]
                let groups = LibraryEditionGroup.visible(shelfCollections, groupEditions: false)
                return groups.first { $0.id == aliases[work] }
                #else
                let groups = LibraryEditionGroup.visible(shelfCollections)
                return groups.first { $0.id == work || $0.routeSlugs.contains(work) }
                #endif
            }
            let edition = await LibraryFreshOpen.resolve(group: group, environment: environment, library: library)
            guard !Task.isCancelled, library.isActionCurrent(scope) else { return }
            guard let edition else {
                showReadingRouteUnavailable = true
                return
            }
            readerEntry.open(ReaderOpenTarget(slug: edition.slug, name: edition.name, entrySource: source))
        }
    }

    private func continueProgress(_ entry: ProgressEntry, hadith: HadithRef) -> ContinueReadingProgress? {
        let anchor = entry.position?.anchor
        guard hadith.collectionSlug == entry.collectionSlug,
            (anchor?.collectionSlug ?? hadith.collectionSlug) == entry.collectionSlug,
            (anchor?.provider ?? hadith.provider) == "sunnah_now"
        else { return nil }
        return .init(
            ordinal: anchor?.providerHadithId ?? hadith.hadithNumber,
            total: environment.widgetProgress.progressSummaries[entry.collectionSlug]?.totalHadiths)
    }

    private var dailySection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            sectionTitle("Daily hadith").accessibilityIdentifier("today.dailyHeading")
            if let hadith = dailyHadith {
                DailyHadithCard(
                    hadith: hadith, preferences: preferences, palette: readerPalette, offline: isOffline,
                    isBookmarked: library.isBookmarked(hadithId: hadith._id),
                    isFavorited: library.isFavorite(hadithId: hadith._id),
                    hasNote: library.notes.contains(where: { $0.hadith?.hadithId == hadith._id }),
                    onOpen: { openDaily(hadith) },
                    onBookmark: { library.toggleBookmark(hadith.ref) },
                    onFavorite: { library.toggleFavorite(hadith.ref) },
                    onNote: {
                        readingRouteTask?.cancel()
                        noteTarget = hadith
                    },
                    onCopy: { copy(hadith) },
                    onSuggest: { openDaily(hadith, entrySource: nil) },
                    onSource: {
                        readingRouteTask?.cancel()
                        showingDailySource = true
                    }
                )
                .readerEntrySource(.daily, in: readerEntry.namespace)
                .accessibilityIdentifier("today.dailyCard")
                .transition(.opacity)
            } else if isLoadingDaily {
                homeShell {
                    ContentSkeleton(
                        kind: .daily, label: "Bringing today's hadith…",
                        arabicVisible: preferences.arabicVisible,
                        translationVisible: preferences.translationVisible,
                        translationRTL: LocaleFallback.isRTL(preferences.translationLocale)
                    )
                    .accessibilityIdentifier("today.dailyLoading")
                }
            } else if loadFailed {
                homeShell {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text("Today's hadith could not load").appFont(.subheadline, weight: .medium)
                        Button("Try again") { Task { await loadDailyHadith() } }
                            .appFont(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
            } else {
                homeShell {
                    QuietEmptyState(
                        title: "Your daily reading", message: "Today’s hadith is not available yet.", symbol: "book")
                }
            }
        }
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.reveal), value: dailyHadith?.id)
        .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.reveal), value: isLoadingDaily)
    }

    private var shelfCollections: [(slug: String, name: String)] {
        #if FAWAZ_PREVIEW
        preview.collections
        #else
        LibraryEditionGroup.readerRows(
            admitted: environment.offline.curatedCollections,
            authoritativeCatalog: environment.offline.usesAuthoritativeReaderCatalog)
        #endif
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .appFont(.headline, weight: .semibold)
            .foregroundStyle(Theme.textPrimary)
            .shadow(color: Theme.background.opacity(0.65), radius: 4, y: 1)
    }
    private func homeShell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content().frame(maxWidth: .infinity, alignment: .leading).padding(Theme.Spacing.lg)
            .background { DashboardGlass() }
    }
    private func openDaily(_ hadith: DailyHadith, entrySource: ReaderEntrySource? = .daily) {
        readingRouteTask?.cancel()
        let exact =
            hadith.readerTarget
            ?? DailyReaderTarget(
                canonicalId: hadith.canonicalId,
                reference: .init(
                    provider: hadith.provider, collectionSlug: hadith.collectionSlug,
                    providerHadithId: hadith.providerHadithId))
        guard exact.matches(hadith.readerHadith) else { return }
        readerEntry.open(
            ReaderOpenTarget(
                slug: hadith.collectionSlug, name: hadith.collectionName, volumeId: hadith.volumeId,
                hadithNumber: hadith.providerHadithId, source: .today, entrySource: entrySource, dailyTarget: exact))
    }

    private func copy(_ hadith: DailyHadith) {
        var parts: [String] = []
        if preferences.arabicVisible { parts.append(hadith.arabicText) }
        if preferences.translationVisible, let text = hadith.translation?.text, !text.isEmpty { parts.append(text) }
        let source = CopyAttribution.line(collection: hadith.collectionName, id: hadith.providerHadithId, source: hadith.authenticity.sourceName, isAI: preferences.translationVisible && hadith.translation?.isAI == true, locale: locale)
        UIPasteboard.general.string = parts.isEmpty ? source : parts.joined(separator: "\n\n") + "\n\n\(source)"
    }
    private func loadDailyHadith() async {
        guard !AppMode.isPrivatePreview, !Task.isCancelled else { return }
#if DEBUG
        if let previewState {
            previewRequests += 1
            if previewState == "loading" && previewRequests == 1 { isLoadingDaily = true; return }
            isLoadingDaily = false
            loadFailed = previewState == "failure" && previewRequests == 1
            dailyHadith =
                !loadFailed && previewState != "empty"
                ? (previewState == "wadi" ? NativeFinishingFixtureView.wadiDaily : NativePolishFixtureView.dailyExample)
                : nil
            return
        }
        #endif
        let request = UUID()
        dailyRequest = request
        let translationLocale = preferences.translationLocale
        let timezone = TimeZone.current.identifier
        let widgetObservation = environment.observeDailyWidgetProjection()
        let cached = DailyHadithCache.load(locale: translationLocale, timezone: timezone)
        dailyHadith = cached
        isOffline = cached != nil
        loadFailed = false
        isLoadingDaily = cached == nil

        // A stalled SDK action must not hold the Home UI in its loading state.
        // The request identity also fences late results after a locale change/retry.
        let watchdog = Task { @MainActor in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled, dailyRequest == request else { return }
            dailyRequest = UUID()
            isLoadingDaily = false
            loadFailed = dailyHadith == nil
        }
        defer {
            watchdog.cancel()
            if dailyRequest == request { isLoadingDaily = false }
        }
        do {
            guard environment.hasConfiguredBackend,
                let endpoint = URL(string: environment.config.convexURL)
            else { throw URLError(.notConnectedToInternet) }
            let result = try await DailyHadithTransport.fetch(
                endpoint: endpoint, locale: translationLocale, timezone: timezone)
            guard !Task.isCancelled, dailyRequest == request else { return }
            dailyHadith = result
            if let result {
                DailyHadithCache.save(result, locale: translationLocale, timezone: timezone)
            }
            loadFailed = false
            isOffline = false
            isLoadingDaily = false
            environment.startDailyWidgetRefresh(after: widgetObservation)
        } catch {
            guard !Task.isCancelled, dailyRequest == request else { return }
            if cached != nil {
                environment.markDailyWidgetOffline(after: widgetObservation)
            } else {
                loadFailed = true
            }
        }
    }
}

private struct DailyHadithCard: View {
    let hadith: DailyHadith; let preferences: ReaderPreferences; let palette: ReaderPalette
    let offline: Bool; let isBookmarked: Bool; let isFavorited: Bool; let hasNote: Bool
    let onOpen: () -> Void; let onBookmark: () -> Void; let onFavorite: () -> Void; let onNote: () -> Void; let onCopy: () -> Void; let onSuggest: () -> Void; let onSource: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var expanded = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(UserLibraryModel.self) private var library
    @Environment(\.presentSavedUndo) private var presentSavedUndo
    @State private var pendingRemoval: String?
    @State private var undoNotice: SavedUndoNotice?
    private func showUndo(_ notice: SavedUndoNotice) {
        if let presentSavedUndo { presentSavedUndo(notice) } else { undoNotice = notice }
    }
    private var shouldCollapse: Bool { TodayContentPolicy.needsCollapsedPreview(arabic: hadith.arabicText, translation: hadith.translation?.text) }

    var body: some View {
        Group { if expanded && shouldCollapse { ScrollView { readingUnit }.frame(maxHeight: TodayContentPolicy.expandedScrollHeight) } else { readingUnit } }
            .animation(reducedMotion ? nil : .easeInOut(duration: InterfaceMotion.step), value: expanded)
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.top, Theme.Spacing.xs)
        .padding(.bottom, Theme.Spacing.lg)
        .background { DashboardGlass() }
        .contentShape(Theme.Shape.panel).onTapGesture { onOpen() }.contextMenu { menuContents }
            .overlay(alignment: .bottom) { if presentSavedUndo == nil, let undoNotice { SavedUndoBanner(notice: undoNotice, onExpire: { self.undoNotice = nil }) } }
            .confirmationDialog("Remove saved item?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
                Button("Remove", role: .destructive) { performPendingRemoval(false) }
                Button("Remove and don't ask again", role: .destructive) { performPendingRemoval(true) }
                Button("Cancel", role: .cancel) {}
            }
            .accessibilityElement(children: .contain).accessibilityAction(named: "Open in reader") { onOpen() }
            .accessibilityAction(named: Text(LocalizedStringKey(isBookmarked ? "Remove bookmark" : "Add bookmark"))) { requestBookmark() }
            .accessibilityAction(named: Text(LocalizedStringKey(isFavorited ? "Remove favorite" : "Add to favorites"))) { requestFavorite() }
            .accessibilityAction(named: Text(LocalizedStringKey(hasNote ? "Edit note" : "Add note"))) { onNote() }
            .accessibilityAction(named: "Copy") { onCopy() }
    }
    private var readingUnit: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Button(action: onSource) {
                HStack(spacing: Theme.Spacing.sm) {
                    Circle()
                        .fill(
                            ReaderGradeDot.color(
                                for: ReaderGradeKind(normalizedGrade: hadith.authenticity.normalizedGrade),
                                palette: palette)
                        )
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(
                        LibraryEditionGroup.collectionDisplayReference(
                            for: hadith.collectionSlug, original: hadith.collectionName,
                            reference: hadith.readingReference ?? "")
                    ).appFont(.caption, weight: .semibold)
                        .foregroundStyle(palette.textPrimary)
                    Spacer(minLength: 0)
                    if offline {
                        Text("Offline").appFont(.caption2, weight: .medium).foregroundStyle(palette.textSecondary)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("today.authenticity")
            HadithReadingText(
                arabicText: hadith.arabicText,
                translation: hadith.translation?.text,
                translationLanguage: hadith.translation?.language,
                arabicVisible: preferences.arabicVisible,
                translationVisible: preferences.translationVisible,
                arabicFontSize: preferences.arabicFontSize,
                arabicFont: preferences.arabicFont,
                translationLineLimit: expanded || !shouldCollapse ? nil : 7,
                textColor: palette.textPrimary
            )
            if preferences.translationVisible && hadith.translation == nil {
                Text("No \(preferences.translationLocale) translation is available yet.").appFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            if shouldCollapse {
                Button {
                    expanded.toggle()
                } label: {
                    Text(LocalizedStringKey(expanded ? "Show less" : "Read more"))
                        .appFont(.caption, weight: .semibold)
                        .foregroundStyle(palette.interactive)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(QuietPressStyle())
                .accessibilityIdentifier("today.expand")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var menuContents: some View {
        Button(action: requestBookmark) { Label(LocalizedStringKey(isBookmarked ? "Remove bookmark" : "Add bookmark"), systemImage: isBookmarked ? "bookmark.fill" : "bookmark") }
        Button(action: requestFavorite) { Label(LocalizedStringKey(isFavorited ? "Remove favorite" : "Add to favorites"), systemImage: isFavorited ? "heart.fill" : "heart") }
        Button(action: onNote) { Label(LocalizedStringKey(hasNote ? "Edit note" : "Add note"), systemImage: "square.and.pencil") }
        Button(action: onCopy) { Label("Copy", systemImage: "doc.on.doc") }
        if let url = ReaderShare.canonicalURL(for: hadith.ref) {
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
        }
        Divider()
        Button(action: onSuggest) { Label("Suggest a translation", systemImage: "text.bubble") }
    }

    private func requestBookmark() { if isBookmarked && environment.savedSafety.confirmsRemoval { pendingRemoval = "bookmark" } else { toggleBookmark() } }
    private func requestFavorite() { if isFavorited && environment.savedSafety.confirmsRemoval { pendingRemoval = "favorite" } else { toggleFavorite() } }
    private func performPendingRemoval(_ disable: Bool) { if disable { environment.savedSafety.confirmsRemoval = false }; if pendingRemoval == "bookmark" { toggleBookmark() } else { toggleFavorite() }; pendingRemoval = nil }
    private func toggleBookmark() { let date = library.savedItems.first(where: { $0.hadithId == hadith._id })?.bookmarkCreatedAt; onBookmark(); if isBookmarked, let date { showUndo(SavedUndoNotice(message: "Bookmark removed") { library.restoreBookmark(hadith.ref, createdAt: date); undoNotice = nil }) } }
    private func toggleFavorite() { let date = library.savedItems.first(where: { $0.hadithId == hadith._id })?.favoriteCreatedAt; onFavorite(); if isFavorited, let date { showUndo(SavedUndoNotice(message: "Favorite removed") { library.restoreFavorite(hadith.ref, createdAt: date); undoNotice = nil }) } }
}

private struct TodayNoteEditor: View {
    let initialContent: String?; let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss; @State private var content = ""
    var body: some View {
        NavigationStack {
            TextEditor(text: $content).padding().navigationTitle("Note").appBarTypography().toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(content) } }
            }.onAppear { content = initialContent ?? "" }
        }
    }
}
