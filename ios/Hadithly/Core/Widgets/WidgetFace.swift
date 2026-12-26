// Same rendering components serve the actual widget extension and the in-app
// gallery. The extension keeps privacy redaction, widget URLs and system
// surfaces; the gallery supplies an authorized current snapshot and family.
import SwiftUI
import WidgetKit

enum HadithlyWidgetKind: String, CaseIterable {
    case daily, resume, goal, consistency, weeklyGoal

    var supportedFamilies: [WidgetFamily] {
        switch self {
        case .daily:
            [.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryRectangular, .accessoryCircular]
        case .resume:
            [.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryRectangular, .accessoryCircular]
        case .goal, .weeklyGoal:
            [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular]
        case .consistency:
            [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular]
        }
    }

    var activityDestination: ReadingWidgetDestination? {
        switch self {
        case .goal, .weeklyGoal: .goal
        case .consistency: .consistency
        default: nil
        }
    }

    struct Page: Hashable {
        let kind: HadithlyWidgetKind
        let family: WidgetFamily
    }

    static func galleryPages(lockScreen: Bool, tablet: Bool) -> [Page] {
        allCases.flatMap { kind in
            kind.supportedFamilies.filter { family in
                switch family {
                case .accessoryInline, .accessoryRectangular, .accessoryCircular: lockScreen
                case .systemExtraLarge: !lockScreen && tablet
                default: !lockScreen
                }
            }.map { Page(kind: kind, family: $0) }
        }
    }
}

extension ReadingWidgetAppearance {
    /// The exact palettes are shared by gallery and WidgetKit. Each scene has
    /// its own quiet top and rich base, with high-contrast text in both modes.
    private func rgb(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(red: red, green: green, blue: blue)
    }

    func widgetAccent(dark: Bool) -> Color {
        switch canonical {
        case .neutral: .primary
        case .wadiRum: dark ? rgb(1, 0.69, 0.52) : rgb(0.55, 0.24, 0.12)
        case .ergChebbi, .gold: dark ? rgb(0.99, 0.81, 0.49) : rgb(0.53, 0.32, 0.08)
        case .alAhsa: dark ? rgb(0.66, 0.89, 0.68) : rgb(0.16, 0.40, 0.22)
        case .petra: dark ? rgb(1, 0.72, 0.75) : rgb(0.52, 0.20, 0.29)
        case .sinai: dark ? rgb(0.78, 0.82, 1) : rgb(0.30, 0.30, 0.53)
        case .musandam, .teal: dark ? rgb(0.60, 0.90, 0.89) : rgb(0.12, 0.39, 0.42)
        }
    }

    func widgetSurface(dark: Bool) -> Color {
        switch canonical {
        case .neutral: dark ? rgb(0.13, 0.13, 0.14) : rgb(0.96, 0.96, 0.97)
        case .wadiRum: dark ? rgb(0.48, 0.16, 0.075) : rgb(1, 0.83, 0.72)
        case .ergChebbi, .gold: dark ? rgb(0.44, 0.28, 0.10) : rgb(0.99, 0.87, 0.67)
        case .alAhsa: dark ? rgb(0.15, 0.37, 0.22) : rgb(0.80, 0.92, 0.78)
        case .petra: dark ? rgb(0.45, 0.16, 0.24) : rgb(0.98, 0.82, 0.85)
        case .sinai: dark ? rgb(0.27, 0.27, 0.41) : rgb(0.85, 0.87, 0.98)
        case .musandam, .teal: dark ? rgb(0.10, 0.33, 0.37) : rgb(0.76, 0.93, 0.92)
        }
    }

    func widgetForeground(dark: Bool) -> Color {
        canonical == .neutral ? .primary : dark ? .white : rgb(0.10, 0.10, 0.11)
    }

    private var sceneryAsset: String? {
        switch canonical {
        case .neutral: nil
        case .wadiRum: "WidgetSceneWadiRum"
        case .ergChebbi, .gold: "WidgetSceneErgChebbi"
        case .alAhsa: "WidgetSceneAlAhsa"
        case .petra: "WidgetScenePetra"
        case .sinai: "WidgetSceneSinai"
        case .musandam, .teal: "WidgetSceneMusandamCoast"
        }
    }

    @ViewBuilder func widgetBackground(dark: Bool, showsScenery: Bool = false) -> some View {
        if showsScenery, let sceneryAsset {
            GeometryReader { geometry in
                Image(sceneryAsset)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .overlay {
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.64), location: 0),
                                .init(color: .black.opacity(0.42), location: 0.48),
                                .init(color: widgetSurface(dark: true).opacity(0.76), location: 1),
                            ], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
            }
            .background(.black)
        } else if canonical == .neutral {
            Rectangle().fill(.fill.tertiary)
        } else {
            let surface = widgetSurface(dark: dark)
            LinearGradient(
                stops: [
                    .init(color: dark ? rgb(0.065, 0.06, 0.065) : .white, location: 0),
                    .init(color: surface.opacity(dark ? 0.45 : 0.40), location: 0.46),
                    .init(color: surface, location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .background(dark ? Color.black : Color.white)
        }
    }
}

extension WidgetFamily {
    var isHadithlyAccessory: Bool {
        self == .accessoryInline || self == .accessoryCircular || self == .accessoryRectangular
    }
}

private enum WidgetLayout {
    static let tight: CGFloat = 4
}

private struct WidgetAuthenticityDot: View {
    let mark: String?
    @Environment(\.colorScheme) private var colorScheme
    private func rgb(_ hex: Int) -> Color {
        Color(
            red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    var body: some View {
        let color: Color? =
            switch mark {
            case "sahih": colorScheme == .dark ? rgb(0x34D399) : rgb(0x15803D)
            case "hasan": colorScheme == .dark ? rgb(0xFBBF24) : rgb(0xB45309)
            case "daif": colorScheme == .dark ? rgb(0xF87171) : rgb(0xB91C1C)
            default: nil
            }
        if let color { Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true) }
    }
}

struct DailyWidgetReading: View {
    let snapshot: WidgetDailySnapshot
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(WidgetCopy.text(.dailyTitle, locale: snapshot.locale), systemImage: "sun.max").lineLimit(1)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 3) {
                    Text(WidgetCopy.text(.dailyTitle, locale: snapshot.locale)).font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if snapshot.translationVisible && snapshot.isAI {
                        Image(systemName: "sparkles").font(.caption2.weight(.semibold))
                            .accessibilityLabel(WidgetCopy.text(.dailyAI, locale: snapshot.locale))
                    }
                }
                Text(snapshot.translationVisible ? snapshot.text : snapshot.arabicText)
                    .font(.caption).lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryCircular:
            Image(systemName: "sun.max").font(.system(size: 27, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { AccessoryWidgetBackground() }
                .accessibilityLabel(WidgetCopy.text(.dailyTitle, locale: snapshot.locale))
        default:
            homeReading
        }
    }

    private var homeReading: some View {
        let small = family == .systemSmall
        let large = family == .systemLarge || family == .systemExtraLarge
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 4) {
                dailyLabel
                Spacer(minLength: 0)
                if snapshot.translationVisible && snapshot.isAI {
                    Image(systemName: "sparkles").font(.caption.weight(.semibold))
                        .accessibilityLabel(WidgetCopy.text(.dailyAI, locale: snapshot.locale))
                }
            }
            reference
            if snapshot.arabicVisible && (!snapshot.translationVisible || large) {
                Text(snapshot.arabicText).font(large ? .title3 : .body)
                    .lineLimit(large ? 5 : small ? 5 : 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .rightToLeft)
            }
            if snapshot.translationVisible {
                Text(snapshot.text).font(large ? .body : .subheadline)
                    .lineLimit(large ? 9 : small ? 5 : 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            if !small {
                if snapshot.isOffline {
                    Text(WidgetCopy.text(.dailyOffline, locale: snapshot.locale)).font(.caption2).foregroundStyle(
                        .secondary)
                } else if WidgetRefreshPolicy.isStale(snapshot) {
                    Text(WidgetCopy.text(.dailyStale, locale: snapshot.locale)).font(.caption2).foregroundStyle(
                        .secondary)
                }
            }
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
        HStack(spacing: 4) {
            WidgetAuthenticityDot(mark: snapshot.authenticityMark)
            Text(snapshot.reference)
                .font(family == .systemSmall ? .subheadline.weight(.semibold) : .headline)
                .lineLimit(family == .systemSmall ? 2 : 1)
                .truncationMode(.middle)
                .layoutPriority(2)
        }
    }

}

struct ContinueWidgetReading: View {
    let snapshot: WidgetContinueSnapshot
    let family: WidgetFamily
    var date: Date = .now
    private var excerpt: WidgetContinueExcerpt? { snapshot.visibleExcerpt(at: date) }
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(snapshot.presentation.accessoryInlineText).lineLimit(1)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 3) {
                    WidgetAuthenticityDot(mark: excerpt?.authenticityMark)
                    Text(snapshot.presentation.reference).font(.caption.weight(.semibold)).lineLimit(1).truncationMode(
                        .middle)
                    Spacer(minLength: 0)
                    if excerpt?.isAI == true { Image(systemName: "sparkles").font(.caption2) }
                }
                Text(excerpt?.text ?? lockProgress).font(.caption).lineLimit(2)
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
        let large = family == .systemLarge
        let progressLabel = copy.progressLabel(for: family)
        let stale = WidgetRefreshPolicy.isStale(snapshot.updatedAt)
        return VStack(alignment: .leading, spacing: 5) {
            if !small || !typeSize.isAccessibilitySize {
                HStack(spacing: WidgetLayout.tight) {
                    Text(copy.title).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    if excerpt?.isAI == true {
                        Image(systemName: "sparkles").font(.caption.weight(.semibold))
                            .accessibilityLabel(WidgetCopy.text(.dailyAI, locale: snapshot.locale))
                    }
                }
            }
            HStack(spacing: 4) {
                WidgetAuthenticityDot(mark: excerpt?.authenticityMark)
                Text(copy.reference).font(small ? .subheadline.weight(.semibold) : .headline)
                    .lineLimit(small ? 2 : 1).truncationMode(.middle).layoutPriority(2)
            }
            if let excerpt {
                Text(excerpt.text)
                    .font(large ? .body : .subheadline)
                    .lineLimit(large ? 12 : small ? 4 : 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(
                        \.layoutDirection,
                        Locale.Language(identifier: excerpt.language).characterDirection == .rightToLeft
                            ? .rightToLeft : .leftToRight)
            } else if let progressLabel {
                Text(progressLabel)
                    .font(small ? .caption.monospacedDigit() : .subheadline.monospacedDigit())
                    .foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            if !small, excerpt != nil, let progressLabel {
                Text(progressLabel).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
            if !small, stale {
                Text(copy.staleMessage).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            if let fraction = copy.progressFraction, fraction.isFinite, !small || !typeSize.isAccessibilitySize {
                ProgressView(value: fraction).progressViewStyle(.linear).tint(.primary).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var progressGauge: some View {
        if let value = WidgetProgressGaugeValue(fraction: snapshot.progressFraction).value {
            Gauge(value: value, in: 0...1) {
                EmptyView()
            } currentValueLabel: {
                Text(lockProgress).font(.caption.weight(.semibold)).minimumScaleFactor(0.65).lineLimit(1)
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

struct ReadingActivityWidgetFace: View {
    let snapshot: WidgetReadingSnapshot?
    let date: Date
    let destination: ReadingWidgetDestination
    let family: WidgetFamily
    let accent: Color
    var weekly: Bool = false
    private var locale: String { snapshot?.locale ?? WidgetSnapshotStore.uiLocale() }
    private var accessory: Bool { family == .accessoryCircular || family == .accessoryRectangular }
    private func text(_ key: ReadingWidgetCopy.Key) -> String { ReadingWidgetCopy.text(key, locale: locale) }
    private var title: String { text(weekly ? .weeklyGoal : destination == .goal ? .goal : .consistency) }

    var body: some View {
        Group {
            if let snapshot, let today = snapshot.current(at: date) {
                if weekly {
                    weeklyGoal(snapshot)
                } else if destination == .goal {
                    goal(today)
                } else {
                    calendar(snapshot, today: today.epochDay)
                }
            } else if family == .accessoryCircular {
                Image(systemName: destination == .goal ? "target" : "calendar").font(.title2)
                    .accessibilityLabel(title)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    Text(text(.empty)).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func number(_ n: Int) -> String {
        n.formatted(.number.locale(Locale(identifier: locale)))
    }

    private func goal(_ day: WidgetReadingDay) -> some View {
        let value = day.targetMinutes > 0 ? min(1, Double(day.minutes) / Double(day.targetMinutes)) : 0
        let count = "\(number(day.minutes)) / \(number(day.targetMinutes)) \(text(.minute))"
        return Group {
            if family == .accessoryCircular {
                if day.targetMinutes > 0 {
                    Gauge(value: value) {
                        Text(text(.shortGoal)).lineLimit(1).minimumScaleFactor(0.7)
                    } currentValueLabel: {
                        Text(number(day.minutes)).font(.system(.headline, design: .rounded, weight: .semibold))
                    }.gaugeStyle(.accessoryCircular)
                } else {
                    Image(systemName: "book").font(.title2)
                }
            } else if family == .accessoryRectangular || family == .systemMedium {
                HStack(spacing: 10) {
                    if family == .systemMedium { ring(value, day: day).frame(width: 88, height: 88) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.headline).lineLimit(1)
                        Text(day.targetMinutes > 0 ? count : text(.noGoal)).font(.subheadline).lineLimit(2)
                        if family == .accessoryRectangular && day.targetMinutes > 0 {
                            ProgressView(value: value).tint(.primary)
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(2)
                    ring(value, day: day)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Text(day.targetMinutes > 0 ? "\(number(day.targetMinutes)) \(text(.minute))" : text(.noGoal))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(day.targetMinutes > 0 ? count : "\(number(day.minutes)) \(text(.minute)), \(text(.noGoal))")
    }

    private func weeklyGoal(_ snapshot: WidgetReadingSnapshot) -> some View {
        let days = snapshot.weekDays(at: date)
        let planned = days.filter { $0.targetMinutes > 0 }.count
        let completed = days.filter { $0.targetMinutes > 0 && $0.completed }.count
        let count = "\(number(completed))/\(number(planned))"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: locale)
        let letters = formatter.veryShortStandaloneWeekdaySymbols ?? formatter.veryShortWeekdaySymbols ?? []
        let names = formatter.standaloneWeekdaySymbols ?? formatter.weekdaySymbols ?? []
        return Group {
            if family == .accessoryCircular {
                if planned > 0 {
                    Gauge(value: Double(completed) / Double(planned)) {
                        Text(text(.shortWeek)).lineLimit(1).minimumScaleFactor(0.7)
                    } currentValueLabel: {
                        Text(count).font(.caption.weight(.semibold)).minimumScaleFactor(0.65).lineLimit(1)
                    }
                    .gaugeStyle(.accessoryCircular)
                    .accessibilityLabel(title)
                    .accessibilityValue(count)
                } else {
                    Image(systemName: "target").font(.title2).accessibilityLabel(title)
                }
            } else {
                VStack(alignment: .leading, spacing: accessory ? 4 : 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(title).font(accessory ? .caption.weight(.semibold) : .headline)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                        if planned > 0 {
                            Text(count).font(accessory ? .caption.weight(.semibold) : .title2.weight(.semibold))
                                .monospacedDigit().lineLimit(1).fixedSize()
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(title)
                    .accessibilityValue(planned > 0 ? count : "")

                    if planned > 0 {
                        HStack(spacing: accessory ? 2 : 4) {
                            ForEach(days) { day in
                                let index = day.weekdaySymbolIndex
                                let name = names.indices.contains(index) ? names[index] : ""
                                let letter = letters.indices.contains(index) ? letters[index] : String(name.prefix(1))
                                weeklyBar(day, letter: letter, name: name)
                            }
                        }
                    } else {
                        Text(text(.empty)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private func weeklyBar(_ day: WidgetReadingDay, letter: String, name: String) -> some View {
        VStack(spacing: 2) {
            Text(letter).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
                .foregroundStyle(day.targetMinutes > 0 ? .primary : .secondary)
                .padding(.top, accessory ? 2 : 5)
            GeometryReader { geometry in
                Rectangle()
                    .fill(accent)
                    .frame(height: geometry.size.height * CGFloat(day.goalFraction ?? 0))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .widgetAccentable()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.primary.opacity(day.targetMinutes > 0 ? 0.16 : 0.055))
        .clipShape(.rect(cornerRadius: accessory ? 3 : 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(
            day.targetMinutes > 0 ? "\(number(day.minutes)) / \(number(day.targetMinutes)) \(text(.minute))" : "")
    }

    private func ring(_ fraction: Double, day: WidgetReadingDay) -> some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.15), lineWidth: 7)
            if fraction > 0 {
                Circle().trim(from: 0, to: fraction)
                    .stroke(accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }
            VStack(spacing: 0) {
                Text(number(day.minutes)).font(.system(.title2, design: .rounded, weight: .semibold))
                    .minimumScaleFactor(0.6)
                Text(text(.minute)).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(4)
        .aspectRatio(1, contentMode: .fit)
    }

    private func calendar(_ snapshot: WidgetReadingSnapshot, today: Int) -> some View {
        let days = snapshot.monthDays(at: date)
        let columns = family == .accessoryRectangular || family == .systemMedium ? 11 : 7
        let count = days.filter(\.didRead).count
        return Group {
            if family == .accessoryCircular {
                consistencyRing(days: days, today: today, count: count)
            } else {
                VStack(alignment: .leading, spacing: accessory ? 2 : 6) {
                    HStack {
                        Text(title).font(accessory ? .caption.weight(.semibold) : .headline).lineLimit(1)
                        Spacer(minLength: 0)
                        if family == .systemMedium {
                            Text(date.formatted(.dateTime.month(.wide).locale(Locale(identifier: locale)))).font(
                                .caption)
                        }
                    }
                    GeometryReader { available in
                        let rows = max(1, Int(ceil(Double(days.count) / Double(columns))))
                        let cellHeight = max(
                            4,
                            min(
                                family == .systemSmall ? 20 : 14,
                                (available.size.height - CGFloat(rows - 1) * 3) / CGFloat(rows)))
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: columns), spacing: 3
                        ) {
                            ForEach(days) { day in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(
                                        (day.didRead ? accent : Color.primary).opacity(
                                            day.epochDay > today
                                                ? 0.04 : day.completed ? 0.9 : day.didRead ? 0.47 : 0.13)
                                    )
                                    .overlay {
                                        if day.epochDay == today {
                                            RoundedRectangle(cornerRadius: 3).strokeBorder(.primary, lineWidth: 1)
                                        }
                                    }
                                    .frame(height: accessory ? 8 : cellHeight)
                                    .widgetAccentable(day.didRead)
                            }
                        }
                    }
                    if !accessory { Text("\(number(count)) \(text(.days))").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(number(count)) \(text(.days))")
    }

    /// One tick per actual calendar day. Future days stay muted, and the
    /// centre shows days read this month (not a claimed or synthetic streak).
    private func consistencyRing(days: [WidgetReadingDay], today: Int, count: Int) -> some View {
        GeometryReader { proxy in
            let length = min(proxy.size.width, proxy.size.height)
            let radius = length * 0.41
            ZStack {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    Capsule()
                        .fill(Color.primary.opacity(day.didRead ? 1 : day.epochDay > today ? 0.08 : 0.25))
                        .frame(width: max(1.0, length * 0.033), height: max(3.0, length * 0.09))
                        .offset(y: -radius)
                        .rotationEffect(.degrees(Double(index) * 360 / Double(max(1, days.count))))
                        .widgetAccentable(day.didRead)
                }
                VStack(spacing: 1) {
                    Text(number(count))
                        .font(.system(size: length * 0.28, weight: .semibold, design: .rounded))
                        .minimumScaleFactor(0.65)
                    Text(text(.days))
                        .font(.system(size: max(7, length * 0.115), weight: .medium))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                .frame(width: length * 0.66)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct PremiumWidgetLockedFace: View {
    let family: WidgetFamily
    let locale: String

    var body: some View {
        Group {
            if family == .accessoryInline {
                Label("Hadithly+", systemImage: "lock.fill").lineLimit(1)
            } else if family == .accessoryCircular {
                VStack(spacing: 2) {
                    Image(systemName: "lock.fill").font(.title3)
                    Text(verbatim: "Plus").font(.caption2).lineLimit(1)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { AccessoryWidgetBackground() }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Image(systemName: "lock.fill").font(.headline)
                    Text(verbatim: "Hadithly+").font(.headline)
                    Text(ReadingWidgetCopy.text(.openHadithly, locale: locale))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }.accessibilityElement(children: .combine)
    }

    static let url = URL(string: "com.hadithly.app://plus")!
}
