import Foundation
import SwiftUI
import WidgetKit

private struct WidgetEntry<Snapshot: Codable & Equatable>: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?
}

private struct DailyProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry<WidgetDailySnapshot> { .init(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (WidgetEntry<WidgetDailySnapshot>) -> Void) {
        completion(.init(date: .now, snapshot: WidgetSnapshotStore.daily()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry<WidgetDailySnapshot>>) -> Void) {
        let entry = WidgetEntry(date: .now, snapshot: WidgetSnapshotStore.daily())
        completion(Timeline(entries: [entry], policy: .after(WidgetRefreshPolicy.nextRefresh(after: entry.snapshot))))
    }
}

private struct ContinueProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry<WidgetContinueSnapshot> { .init(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (WidgetEntry<WidgetContinueSnapshot>) -> Void) {
        completion(.init(date: .now, snapshot: WidgetSnapshotStore.continue()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry<WidgetContinueSnapshot>>) -> Void)
    {
        let entry = WidgetEntry(date: .now, snapshot: WidgetSnapshotStore.continue())
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(60 * 60))))
    }
}

struct DailyHadithWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DailyHadithWidget", provider: DailyProvider()) { entry in
            DailyWidgetView(entry: entry)
        }
        .configurationDisplayName(Text(verbatim: WidgetCopy.text(.dailyTitle, locale: WidgetSnapshotStore.uiLocale())))
        .description(Text(verbatim: WidgetCopy.text(.dailyGalleryDescription, locale: WidgetSnapshotStore.uiLocale())))
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryInline, .accessoryRectangular, .accessoryCircular,
        ])
    }
}

private struct DailyWidgetView: View {
    let entry: WidgetEntry<WidgetDailySnapshot>
    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redactionReasons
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
        .containerBackground(.fill.tertiary, for: .widget)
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

private enum WidgetLayout {
    static let tight: CGFloat = 4
}

private struct DailyWidgetReading: View {
    let snapshot: WidgetDailySnapshot
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(WidgetCopy.text(.dailyTitle, locale: snapshot.locale)).lineLimit(1)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(shortReference).font(.headline).lineLimit(1)
                Text(WidgetCopy.text(.dailyTitle, locale: snapshot.locale)).font(.caption).lineLimit(1)
            }
        case .accessoryCircular:
            ZStack(alignment: .topTrailing) {
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 34, weight: .medium))
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(-2)
            }
            .accessibilityLabel(WidgetCopy.text(.dailyTitle, locale: snapshot.locale))
        default:
            homeReading
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private var homeReading: some View {
        let small = family == .systemSmall
        let large = family == .systemLarge || family == .systemExtraLarge
        return VStack(alignment: .leading, spacing: WidgetLayout.tight) {
            if small || typeSize.isAccessibilitySize || large {
                if large || !typeSize.isAccessibilitySize {
                    dailyLabel
                }
                reference
            } else {
                HStack(spacing: WidgetLayout.tight) {
                    dailyLabel
                    Spacer(minLength: 0)
                    reference
                }
            }
            if !small && !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if snapshot.arabicVisible
                && (!snapshot.translationVisible || large || !small && !typeSize.isAccessibilitySize)
            {
                Text(snapshot.arabicText)
                    .font(large ? .title3 : .body)
                    .lineLimit(large ? 4 : snapshot.translationVisible ? 1 : 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .rightToLeft)
            }
            if snapshot.translationVisible {
                Text(snapshot.text)
                    .font(large ? .body : .subheadline)
                    .lineLimit(large ? 6 : small ? 2 : 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            Text(
                small && typeSize.isAccessibilitySize && snapshot.isAI
                    ? WidgetCopy.text(.dailyAI, locale: snapshot.locale) : metadata
            )
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(small ? 2 : 3)
            .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var dailyLabel: some View {
        Label(WidgetCopy.text(.dailyTitle, locale: snapshot.locale), systemImage: "sun.max")
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private var reference: some View {
        Text(snapshot.reference)
            .font(family == .systemSmall ? .subheadline.weight(.semibold) : .headline)
            .lineLimit(family == .systemSmall ? 2 : 1)
            .truncationMode(.middle)
            .layoutPriority(2)
    }

    private var metadata: String {
        var parts = [String]()
        if snapshot.isAI { parts.append(WidgetCopy.text(.dailyAI, locale: snapshot.locale)) }
        parts.append(snapshot.sourceScope)
        if snapshot.isOffline { parts.append(WidgetCopy.text(.dailyOffline, locale: snapshot.locale)) }
        if WidgetRefreshPolicy.isStale(snapshot) { parts.append(WidgetCopy.text(.dailyStale, locale: snapshot.locale)) }
        return parts.joined(separator: " · ")
    }

    private var shortReference: String {
        "\(snapshot.collectionSlug.capitalized) · \(snapshot.providerHadithId)"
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
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .systemExtraLarge,
            .accessoryInline, .accessoryRectangular, .accessoryCircular,
        ])
    }
}

private struct ContinueWidgetView: View {
    let entry: WidgetEntry<WidgetContinueSnapshot>
    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redactionReasons

    private var copy: ContinueWidgetPresentation {
        entry.snapshot?.presentation
            ?? ContinueWidgetPresentation(
                reference: "", progressFraction: nil, progressOrdinal: nil, progressTotal: nil,
                locale: WidgetSnapshotStore.uiLocale())
    }

    var body: some View {
        Group {
            if redactionReasons.contains(.privacy) {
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
                    ContinueWidgetReading(snapshot: snapshot, family: family)
                        .environment(\.locale, Locale(identifier: snapshot.locale))
                        .environment(\.layoutDirection, layoutDirection(for: snapshot.locale))
                }
                .accessibilityLabel(
                    [
                        copy.title, copy.reference, copy.progressLabel,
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
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func layoutDirection(for locale: String) -> LayoutDirection {
        Locale.Language(identifier: locale).characterDirection == .rightToLeft
            ? .rightToLeft : .leftToRight
    }
}

private struct WidgetLeaves: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for index in 0..<21 {
            let t = CGFloat(index) / 20
            path.move(to: CGPoint(x: rect.minX, y: rect.height * (0.65 + 0.35 * t)))
            path.addCurve(
                to: CGPoint(x: rect.maxX, y: rect.height * t),
                control1: CGPoint(x: rect.width * 0.42, y: rect.height * (0.55 + 0.55 * t)),
                control2: CGPoint(x: rect.width * (0.64 - 0.3 * t), y: rect.height * (0.03 + 0.58 * t))
            )
        }
        return path
    }
}

private struct ContinueWidgetReading: View {
    let snapshot: WidgetContinueSnapshot
    let family: WidgetFamily
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(snapshot.presentation.accessoryInlineText).lineLimit(1)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.presentation.resumeText).font(.headline).lineLimit(1)
                Text(lockProgress).font(.caption).lineLimit(1)
            }
        case .accessoryCircular:
            progressGauge
                .accessibilityLabel(snapshot.presentation.title)
        default:
            home
        }
    }

    private var home: some View {
        let copy = snapshot.presentation
        let small = family == .systemSmall
        let large = family == .systemLarge || family == .systemExtraLarge
        let stale = WidgetRefreshPolicy.isStale(snapshot.updatedAt)
        return VStack(alignment: .leading, spacing: WidgetLayout.tight) {
            if !small || !typeSize.isAccessibilitySize {
                HStack(spacing: WidgetLayout.tight) {
                    Text(copy.title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "bookmark.fill")
                        .font(.subheadline)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
            }
            Text(copy.reference)
                .font(small ? .subheadline.bold() : large ? .title.bold() : .title2.bold())
                .lineLimit(small ? 3 : 2)
                .truncationMode(.middle)
                .layoutPriority(2)
            if large && !typeSize.isAccessibilitySize {
                Spacer(minLength: 0)
                WidgetLeaves()
                    .stroke(.primary.opacity(0.35), lineWidth: 0.8)
                    .frame(maxHeight: 92)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            Text(copy.progressLabel)
                .font(small ? .caption.monospacedDigit() : .subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if stale {
                Text(copy.staleMessage)
                    .font(.caption2)
                    .lineLimit(2)
                    .foregroundStyle(.secondary)
                    .layoutPriority(1)
            }
            Spacer(minLength: 0)
            if let fraction = copy.progressFraction, fraction.isFinite, !small || !typeSize.isAccessibilitySize {
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .tint(.primary)
                    .padding(.vertical, WidgetLayout.tight)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var progressGauge: some View {
        if let value = WidgetProgressGaugeValue(fraction: snapshot.progressFraction).value {
            Gauge(value: value, in: 0...1) {
                EmptyView()
            } currentValueLabel: {
                Image(systemName: "book.closed.fill")
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .controlSize(.small)
        } else {
            Image(systemName: "book.closed").foregroundStyle(.secondary)
        }
    }

    private var lockProgress: String {
        guard let fraction = snapshot.presentation.progressFraction, fraction.isFinite else {
            return snapshot.presentation.resumeText
        }
        return fraction.formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: snapshot.locale)))
    }
}

@main
struct HadithlyWidgets: WidgetBundle {
    var body: some Widget {
        DailyHadithWidget()
        ContinueReadingWidget()
    }
}
