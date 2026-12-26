import SwiftUI
import WidgetKit

private struct ReadingActivityEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetReadingSnapshot?
    var appearance: ReadingWidgetAppearance = .neutral
    var showsScenery = false
    var premium = false

    static func live(date: Date, snapshot: WidgetReadingSnapshot?) -> Self {
        let style = WidgetSnapshotStore.widgetStyle(at: date)
        return .init(
            date: date, snapshot: snapshot, appearance: style.appearance,
            showsScenery: style.showsScenery, premium: WidgetSnapshotStore.hasPremiumWidgets(at: date))
    }
}

private struct ReadingActivityProvider: TimelineProvider {
    func placeholder(in context: Context) -> ReadingActivityEntry {
        .init(date: .now, snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (ReadingActivityEntry) -> Void) {
        completion(.live(date: .now, snapshot: WidgetSnapshotStore.readingActivity()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ReadingActivityEntry>) -> Void) {
        let now = Date.now
        let tomorrow = WidgetReadingSnapshot.nextMidnight(after: now)
        let snapshot = WidgetSnapshotStore.readingActivity()
        var dates = [now, tomorrow]
        if let expiry = WidgetSnapshotStore.premiumExpiration(after: now), expiry < tomorrow {
            dates.insert(expiry, at: 1)
        }
        let entries = dates.map { ReadingActivityEntry.live(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(tomorrow.addingTimeInterval(60))))
    }
}

struct DailyReadingGoalWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DailyReadingGoalWidget", provider: ReadingActivityProvider()) { entry in
            ReadingActivityWidgetView(entry: entry, destination: .goal)
        }
        .configurationDisplayName(Text(verbatim: ReadingWidgetCopy.text(.goal, locale: WidgetSnapshotStore.uiLocale())))
        .description(Text(verbatim: ReadingWidgetCopy.text(.goalDescription, locale: WidgetSnapshotStore.uiLocale())))
        .supportedFamilies(HadithlyWidgetKind.goal.supportedFamilies)
    }
}

struct WeeklyReadingGoalWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeeklyReadingGoalWidget", provider: ReadingActivityProvider()) { entry in
            ReadingActivityWidgetView(entry: entry, destination: .goal, weekly: true)
        }
        .configurationDisplayName(
            Text(verbatim: ReadingWidgetCopy.text(.weeklyGoal, locale: WidgetSnapshotStore.uiLocale()))
        )
        .description(
            Text(verbatim: ReadingWidgetCopy.text(.weeklyGoalDescription, locale: WidgetSnapshotStore.uiLocale()))
        )
        .supportedFamilies(HadithlyWidgetKind.weeklyGoal.supportedFamilies)
    }
}

struct ReadingConsistencyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ReadingConsistencyWidget", provider: ReadingActivityProvider()) { entry in
            ReadingActivityWidgetView(entry: entry, destination: .consistency)
        }
        .configurationDisplayName(
            Text(verbatim: ReadingWidgetCopy.text(.consistency, locale: WidgetSnapshotStore.uiLocale()))
        )
        .description(
            Text(verbatim: ReadingWidgetCopy.text(.consistencyDescription, locale: WidgetSnapshotStore.uiLocale()))
        )
        .supportedFamilies(HadithlyWidgetKind.consistency.supportedFamilies)
    }
}

private struct ReadingActivityWidgetView: View {
    let entry: ReadingActivityEntry
    let destination: ReadingWidgetDestination
    var weekly = false
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.redactionReasons) private var redaction
    private var locale: String { entry.snapshot?.locale ?? WidgetSnapshotStore.uiLocale() }
    private var accessory: Bool { family == .accessoryCircular || family == .accessoryRectangular }
    private func text(_ key: ReadingWidgetCopy.Key) -> String { ReadingWidgetCopy.text(key, locale: locale) }
    private var title: String { text(weekly ? .weeklyGoal : destination == .goal ? .goal : .consistency) }
    private var appearance: ReadingWidgetAppearance {
        // Lock Screen and tinted Home variants use the system's own palette.
        accessory || renderingMode != .fullColor ? .neutral : entry.appearance
    }

    private var accent: Color { appearance.widgetAccent(dark: colorScheme == .dark || entry.showsScenery) }

    var body: some View {
        Group {
            if !entry.premium {
                PremiumWidgetLockedFace(family: family, locale: WidgetSnapshotStore.uiLocale())
            } else if redaction.contains(.privacy) {
                Label(title, systemImage: destination == .goal ? "target" : "calendar")
                    .font(.caption).lineLimit(2)
            } else {
                ReadingActivityWidgetFace(
                    snapshot: entry.snapshot, date: entry.date, destination: destination,
                    family: family, accent: accent, weekly: weekly)
            }
        }
        .environment(\.locale, Locale(identifier: locale))
        .environment(
            \.layoutDirection,
            Locale.Language(identifier: locale).characterDirection == .rightToLeft ? .rightToLeft : .leftToRight
        )
        .privacySensitive()
        .widgetURL(entry.premium ? destination.url : PremiumWidgetLockedFace.url)
        .foregroundStyle(appearance.widgetForeground(dark: colorScheme == .dark || entry.showsScenery))
        .environment(\.colorScheme, entry.showsScenery && appearance != .neutral ? .dark : colorScheme)
        .containerBackground(for: .widget) {
            appearance.widgetBackground(
                dark: colorScheme == .dark, showsScenery: entry.showsScenery && appearance != .neutral)
        }
    }
}
