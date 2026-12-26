import Foundation
import SwiftUI
import WidgetKit

private struct WidgetEntry<Snapshot: Codable & Equatable>: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?
    var appearance: ReadingWidgetAppearance = .neutral
    var showsScenery = false
    var premium = false

    static func live(date: Date, snapshot: Snapshot?) -> Self {
        let style = WidgetSnapshotStore.widgetStyle(at: date)
        return .init(
            date: date, snapshot: snapshot, appearance: style.appearance,
            showsScenery: style.showsScenery, premium: WidgetSnapshotStore.hasPremiumWidgets(at: date))
    }
}

private struct DailyProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry<WidgetDailySnapshot> { .init(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (WidgetEntry<WidgetDailySnapshot>) -> Void) {
        completion(.live(date: .now, snapshot: WidgetSnapshotStore.daily()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry<WidgetDailySnapshot>>) -> Void) {
        let now = Date.now
        let snapshot = WidgetSnapshotStore.daily()
        let next = WidgetRefreshPolicy.nextRefresh(after: snapshot)
        completion(Timeline(entries: [WidgetEntry.live(date: now, snapshot: snapshot)], policy: .after(next)))
    }
}

private struct ContinueProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry<WidgetContinueSnapshot> { .init(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (WidgetEntry<WidgetContinueSnapshot>) -> Void) {
        completion(.live(date: .now, snapshot: WidgetSnapshotStore.continue()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry<WidgetContinueSnapshot>>) -> Void)
    {
        let now = Date.now
        let snapshot = WidgetSnapshotStore.continue()
        let next = now.addingTimeInterval(60 * 60)
        var dates = [now]
        if let expiry = WidgetSnapshotStore.premiumExpiration(after: now), expiry <= next {
            dates.append(expiry)
        }
        if let expiry = snapshot?.excerpt?.expiresAt, expiry > now, expiry <= next {
            dates.append(expiry)
        }
        let entries = Set(dates).sorted().map { WidgetEntry.live(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

struct DailyHadithWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DailyHadithWidget", provider: DailyProvider()) { entry in
            DailyWidgetView(entry: entry)
        }
        .configurationDisplayName(Text(verbatim: WidgetCopy.text(.dailyTitle, locale: WidgetSnapshotStore.uiLocale())))
        .description(Text(verbatim: WidgetCopy.text(.dailyGalleryDescription, locale: WidgetSnapshotStore.uiLocale())))
        .supportedFamilies(HadithlyWidgetKind.daily.supportedFamilies)
    }
}

private struct DailyWidgetView: View {
    let entry: WidgetEntry<WidgetDailySnapshot>
    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redactionReasons
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var colorScheme
    private var appearance: ReadingWidgetAppearance {
        family.isHadithlyAccessory || renderingMode != .fullColor ? .neutral : entry.appearance
    }

    private var locale: String { entry.snapshot?.locale ?? WidgetSnapshotStore.uiLocale() }

    var body: some View {
        ZStack {
            if redactionReasons.contains(.privacy) {
                Text(WidgetCopy.text(.dailyLocked, locale: locale))
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .accessibilityLabel(WidgetCopy.text(.dailyLocked, locale: locale))
            } else if let snapshot = entry.snapshot, let url = canonicalURL(snapshot) {
                Link(destination: url) {
                    DailyWidgetReading(snapshot: snapshot, family: family)
                        .environment(\.locale, Locale(identifier: snapshot.locale))
                        .environment(\.layoutDirection, layoutDirection(for: snapshot.locale))
                }
                .accessibilityLabel(accessibilityLabel(for: snapshot))
                .privacySensitive()
            } else {
                Text(WidgetCopy.text(.dailyEmpty, locale: locale))
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(appearance.widgetForeground(dark: colorScheme == .dark || entry.showsScenery))
        .environment(\.colorScheme, entry.showsScenery && appearance != .neutral ? .dark : colorScheme)
        .containerBackground(for: .widget) {
            appearance.widgetBackground(
                dark: colorScheme == .dark, showsScenery: entry.showsScenery && appearance != .neutral)
        }
    }

    private func canonicalURL(_ snapshot: WidgetDailySnapshot) -> URL? {
        let target =
            snapshot.readerTarget
            ?? .legacy(
                collectionSlug: snapshot.collectionSlug, providerHadithId: snapshot.providerHadithId)
        return target.widgetURL
    }

    private func layoutDirection(for locale: String) -> LayoutDirection {
        Locale.Language(identifier: locale).characterDirection == .rightToLeft
            ? .rightToLeft : .leftToRight
    }

    private func accessibilityLabel(for snapshot: WidgetDailySnapshot) -> String {
        var label =
            "\(WidgetCopy.text(.dailyTitle, locale: snapshot.locale)), \(snapshot.reference), \(snapshot.sourceScope)"
        if snapshot.isAI { label += ", \(WidgetCopy.text(.dailyAI, locale: snapshot.locale))" }
        if snapshot.isOffline { label += ", \(WidgetCopy.text(.dailyOffline, locale: snapshot.locale))" }
        if WidgetRefreshPolicy.isStale(snapshot) {
            label += ", \(WidgetCopy.text(.dailyStale, locale: snapshot.locale))"
        }
        return label
    }
}

struct ContinueReadingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ContinueReadingWidget", provider: ContinueProvider()) { entry in
            ContinueWidgetView(entry: entry)
        }
        .configurationDisplayName(
            Text(verbatim: WidgetCopy.text(.continueTitle, locale: WidgetSnapshotStore.uiLocale()))
        )
        .description(
            Text(verbatim: WidgetCopy.text(.continueGalleryDescription, locale: WidgetSnapshotStore.uiLocale()))
        )
        .supportedFamilies(HadithlyWidgetKind.resume.supportedFamilies)
    }
}

private struct ContinueWidgetView: View {
    let entry: WidgetEntry<WidgetContinueSnapshot>
    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redactionReasons
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var colorScheme
    private var appearance: ReadingWidgetAppearance {
        family.isHadithlyAccessory || renderingMode != .fullColor ? .neutral : entry.appearance
    }

    private var copy: ContinueWidgetPresentation {
        entry.snapshot?.presentation
            ?? ContinueWidgetPresentation(
                reference: "", progressFraction: nil, progressOrdinal: nil, progressTotal: nil,
                locale: WidgetSnapshotStore.uiLocale())
    }

    var body: some View {
        Group {
            if !entry.premium {
                PremiumWidgetLockedFace(family: family, locale: WidgetSnapshotStore.uiLocale())
                    .widgetURL(PremiumWidgetLockedFace.url)
            } else if redactionReasons.contains(.privacy) {
                Text(copy.localizedLockMessage)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .accessibilityLabel(copy.localizedLockMessage)
            } else if let snapshot = entry.snapshot, snapshot.isUnavailable == true {
                Text(WidgetContinueSnapshot.unavailableMessage(locale: snapshot.locale))
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else if let snapshot = entry.snapshot {
                Link(destination: URL(string: "com.hadithly.app://continue")!) {
                    ContinueWidgetReading(snapshot: snapshot, family: family, date: entry.date)
                        .environment(\.locale, Locale(identifier: snapshot.locale))
                        .environment(\.layoutDirection, layoutDirection(for: snapshot.locale))
                }
                .accessibilityLabel(
                    [
                        copy.title, copy.reference, copy.progressLabel(for: family),
                        snapshot.visibleExcerpt(at: entry.date)?.text,
                        snapshot.visibleExcerpt(at: entry.date)?.isAI == true
                            ? WidgetCopy.text(.dailyAI, locale: snapshot.locale) : nil,
                        WidgetRefreshPolicy.isStale(snapshot.updatedAt) ? copy.staleMessage : nil,
                    ]
                    .compactMap { $0 }.joined(separator: ", ")
                )
                .privacySensitive()
            } else {
                Text(copy.localizedEmptyMessage)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(appearance.widgetForeground(dark: colorScheme == .dark || entry.showsScenery))
        .environment(\.colorScheme, entry.showsScenery && appearance != .neutral ? .dark : colorScheme)
        .containerBackground(for: .widget) {
            appearance.widgetBackground(
                dark: colorScheme == .dark, showsScenery: entry.showsScenery && appearance != .neutral)
        }
    }

    private func layoutDirection(for locale: String) -> LayoutDirection {
        Locale.Language(identifier: locale).characterDirection == .rightToLeft
            ? .rightToLeft : .leftToRight
    }
}

@main
struct HadithlyWidgets: WidgetBundle {
    var body: some Widget {
        DailyHadithWidget()
        ContinueReadingWidget()
        DailyReadingGoalWidget()
        WeeklyReadingGoalWidget()
        ReadingConsistencyWidget()
    }
}
