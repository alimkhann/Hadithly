import SwiftUI
import WidgetKit
import Foundation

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
    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry<WidgetContinueSnapshot>>) -> Void) {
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
            } else if let snapshot = entry.snapshot {
                Link(destination: canonicalURL(snapshot)) {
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

    private func canonicalURL(_ snapshot: WidgetDailySnapshot) -> URL {
        URL(string: "https://hadithly.app/hadith/\(snapshot.collectionSlug)/\(snapshot.providerHadithId)")!
    }

    private func layoutDirection(for locale: String) -> LayoutDirection {
        Locale.Language(identifier: locale).characterDirection == .rightToLeft
            ? .rightToLeft : .leftToRight
    }

    private func accessibilityLabel(for snapshot: WidgetDailySnapshot) -> String {
        var label = "\(WidgetCopy.text(.dailyTitle, locale: snapshot.locale)), \(snapshot.reference), \(snapshot.sourceScope)"
        if snapshot.isAI { label += ", \(WidgetCopy.text(.dailyAI, locale: snapshot.locale))" }
        if WidgetRefreshPolicy.isStale(snapshot) { label += ", \(WidgetCopy.text(.dailyStale, locale: snapshot.locale))" }
        return label
    }
}

private enum WidgetLayout {
    static let tight: CGFloat = 4
    static let regular: CGFloat = 8
}

private struct DailyWidgetReading: View {
    let snapshot: WidgetDailySnapshot
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .systemSmall:
            homeReading(previewLines: 3, referenceFont: .headline, spacing: WidgetLayout.tight)
        case .systemMedium:
            homeReading(previewLines: 5, referenceFont: .title3, spacing: WidgetLayout.regular)
        case .systemLarge:
            largeReading
        case .systemExtraLarge:
            largeReading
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
            homeReading(previewLines: 3, referenceFont: .headline, spacing: WidgetLayout.tight)
        }
    }

    private func homeReading(previewLines: Int, referenceFont: Font, spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(WidgetCopy.text(.dailyTitle, locale: snapshot.locale).uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(snapshot.reference).font(referenceFont).lineLimit(1)
            if snapshot.arabicVisible && snapshot.translationVisible {
                Text(snapshot.arabicText).font(.caption).lineLimit(1).multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
                Text(snapshot.text).font(.subheadline).lineLimit(max(1, previewLines - 1)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(snapshot.translationVisible ? snapshot.text : snapshot.arabicText)
                    .font(.subheadline)
                    .lineLimit(previewLines)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(metadata).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var largeReading: some View {
        VStack(alignment: .leading, spacing: WidgetLayout.regular) {
            Text(WidgetCopy.text(.dailyTitle, locale: snapshot.locale).uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(snapshot.reference).font(.title3).lineLimit(1)
            if snapshot.arabicVisible && snapshot.translationVisible {
                Text(snapshot.arabicText).font(.body).multilineTextAlignment(.trailing).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                Text(snapshot.text).font(.subheadline).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Text(snapshot.arabicVisible ? snapshot.arabicText : snapshot.text)
                    .font(snapshot.arabicVisible ? .body : .subheadline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: snapshot.arabicVisible ? .topTrailing : .topLeading)
            }
            Text(metadata).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var metadata: String {
        var parts = [snapshot.sourceScope]
        if snapshot.isAI { parts.append(WidgetCopy.text(.dailyAI, locale: snapshot.locale)) }
        if snapshot.isOffline { parts.append(WidgetCopy.text(.dailyOffline, locale: snapshot.locale)) }
        if WidgetRefreshPolicy.isStale(snapshot) { parts.append(WidgetCopy.text(.dailyStale, locale: snapshot.locale)) }
        return parts.joined(separator: " · ")
    }

    private var accessoryContext: String {
        var parts = [snapshot.sourceScope]
        if snapshot.isAI { parts.append("AI") }
        if WidgetRefreshPolicy.isStale(snapshot) { parts.append("Update") }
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
        .configurationDisplayName(Text(verbatim: WidgetCopy.text(.continueTitle, locale: WidgetSnapshotStore.uiLocale())))
        .description(Text(verbatim: WidgetCopy.text(.continueGalleryDescription, locale: WidgetSnapshotStore.uiLocale())))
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
        entry.snapshot?.presentation ?? ContinueWidgetPresentation(reference: "", progressFraction: nil, progressOrdinal: nil, progressTotal: nil, locale: WidgetSnapshotStore.uiLocale())
    }

    var body: some View {
        Group {
        if redactionReasons.contains(.privacy) {
            Text(copy.localizedLockMessage)
                .font(.subheadline)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .accessibilityLabel(copy.localizedLockMessage)
        } else if let snapshot = entry.snapshot {
            Link(destination: URL(string: "com.hadithly.app://continue")!) {
                ContinueWidgetReading(snapshot: snapshot, family: family)
                    .environment(\.locale, Locale(identifier: snapshot.locale))
                    .environment(\.layoutDirection, layoutDirection(for: snapshot.locale))
            }
            .accessibilityLabel("\(copy.title), \(copy.reference), \(copy.progressLabel)")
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

private struct ContinueWidgetReading: View {
    let snapshot: WidgetContinueSnapshot
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .systemSmall:
            home(spacing: WidgetLayout.tight)
        case .systemMedium:
            home(spacing: WidgetLayout.regular)
        case .systemLarge:
            largeHome
        case .systemExtraLarge:
            largeHome
        case .accessoryInline:
            Text(snapshot.presentation.accessoryInlineText).lineLimit(1)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.presentation.resumeText).font(.headline).lineLimit(1)
                Text(lockProgress).font(.caption).lineLimit(1)
            }
        case .accessoryCircular:
            progressGauge(size: 20)
                .accessibilityLabel(snapshot.presentation.title)
        default:
            home(spacing: WidgetLayout.tight)
        }
    }

    private func home(spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(snapshot.presentation.title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(snapshot.presentation.reference)
                .font(family == .systemSmall ? .subheadline.weight(.semibold) : .headline)
                .lineLimit(2)
            if family == .systemSmall {
                Text(snapshot.presentation.progressLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else {
                HStack(spacing: WidgetLayout.regular) {
                    progressGauge(size: 32)
                    Text(snapshot.presentation.progressLabel).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if WidgetRefreshPolicy.isStale(snapshot.updatedAt) {
                Text(snapshot.presentation.staleMessage).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var largeHome: some View {
        VStack(alignment: .leading, spacing: WidgetLayout.regular) {
            Text(snapshot.presentation.title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(snapshot.presentation.reference).font(.title3).lineLimit(2)
            Spacer(minLength: 0)
            HStack(spacing: WidgetLayout.regular) {
                progressGauge(size: 32)
                Text(snapshot.presentation.progressLabel).font(.caption).foregroundStyle(.secondary)
            }
            if WidgetRefreshPolicy.isStale(snapshot.updatedAt) {
                Text(snapshot.presentation.staleMessage).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func progressGauge(size: CGFloat) -> some View {
        let gauge = WidgetProgressGaugeValue(fraction: snapshot.progressFraction)
        if let value = gauge.value {
            if family == .accessoryCircular {
                nativeGauge(value: value)
                    .accessibilityLabel("\(gauge.percent ?? 0) percent read")
            } else {
                nativeGauge(value: value)
                    .scaleEffect(0.52)
                    .frame(width: size, height: size)
                    .accessibilityLabel("\(gauge.percent ?? 0) percent read")
            }
        } else {
            Image(systemName: "book.closed")
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
    }

    private func nativeGauge(value: Double) -> some View {
        Gauge(value: value, in: 0...1) { EmptyView() } currentValueLabel: {
            Image(systemName: "book.closed.fill")
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .controlSize(.small)
    }

    private var lockProgress: String {
        guard let fraction = snapshot.progressFraction else { return snapshot.presentation.resumeText }
        return "\(Int((fraction * 100).rounded()))%"
    }
}


@main
struct HadithlyWidgets: WidgetBundle {
    var body: some Widget { DailyHadithWidget(); ContinueReadingWidget() }
}
