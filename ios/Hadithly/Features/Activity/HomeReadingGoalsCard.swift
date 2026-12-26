import ClerkKit
import SwiftUI

struct HomeReadingGoalsCard: View {
    let onKeepReading: () -> Void
    @Environment(ReadingActivity.self) private var activity: ReadingActivity?
    @Environment(Clerk.self) private var clerk: Clerk?
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editor: GoalEditorPresentation?

    private struct GoalEditorPresentation: Identifiable {
        let revision: Int
        let scope: ReadingActivityScope
        var id: Int { revision }
    }

    private var currentRevision: Int? {
        guard let activity, let scope = currentReadingActivityScope(clerk), activity.isBound(to: scope) else {
            return nil
        }
        return activity.bindingRevision
    }

    var body: some View {
        if let activity, let revision = currentRevision {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                Text("home_title", tableName: "ReadingActivity")
                    .appFont(.title3, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home.readingGoals")
                VStack(spacing: Theme.Spacing.xl) {
                    if activity.storageUnavailable {
                        Text("storage_error", tableName: "ReadingActivity")
                            .appFont(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                    } else {
                        goalSummary(activity, revision: revision)
                    }
                    Button(action: onKeepReading) {
                        Text("keep_reading", tableName: "ReadingActivity")
                            .appFont(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(palette.onInteractive)
                            .background(palette.interactive, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.readingGoals.keepReading")
                    if !activity.storageUnavailable, activity.progress.trackingEnabled {
                        week(activity.progress)
                    }
                }
                .padding(Theme.Spacing.xl)
                .background { DashboardGlass() }
            }
            .foregroundStyle(palette.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .task(id: revision) {
                while currentRevision == revision && !Task.isCancelled {
                    activity.checkpoint()
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                }
            }
            .onChange(of: currentRevision) { _, _ in editor = nil }
            .floatingSheet(item: $editor, fraction: 0.66, fitContent: true) { selection, close in
                HomeReadingGoalSheet(
                    activity: activity, close: close,
                    canEdit: {
                        currentRevision == selection.revision && currentReadingActivityScope(clerk) == selection.scope
                    })
            }
        }
    }

    private func goalSummary(_ activity: ReadingActivity, revision: Int) -> some View {
        let progress = activity.progress
        let elapsed = Duration.seconds(max(0, progress.todayMillis / 1000))
            .formatted(.time(pattern: .minuteSecond).locale(locale))
        let goal = progress.goal
        let fraction =
            progress.targetMinutes > 0
            ? min(1, CGFloat(progress.todayMillis) / (CGFloat(progress.targetMinutes) * 60_000)) : 0
        return Button {
            guard currentRevision == revision, let scope = currentReadingActivityScope(clerk) else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { editor = GoalEditorPresentation(revision: revision, scope: scope) }
        } label: {
            VStack(spacing: Theme.Spacing.sm) {
                if progress.trackingEnabled {
                    let summary = VStack(spacing: Theme.Spacing.xs) {
                        Text("today", tableName: "ReadingActivity")
                            .appFont(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                        Text(verbatim: elapsed)
                            .appFont(.largeTitle, scaledSize: 48, weight: .medium)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .lineLimit(1).minimumScaleFactor(0.5)
                    }
                    if typeSize.isAccessibilitySize {
                        summary
                    } else {
                        ZStack(alignment: .bottom) {
                            HomeGoalArc().stroke(palette.interactiveSoft, style: .init(lineWidth: 5, lineCap: .round))
                            HomeGoalArc(fraction: fraction)
                                .stroke(palette.interactive, style: .init(lineWidth: 5, lineCap: .round))
                                .opacity(fraction > 0 ? 1 : 0)
                                .scaleEffect(x: direction == .rightToLeft ? -1 : 1)
                            summary.padding(.bottom, Theme.Spacing.xs)
                        }
                        .aspectRatio(2, contentMode: .fit)
                        .frame(maxWidth: 264)
                        .padding(.horizontal, 4)
                        .padding(.top, 4)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: fraction)
                    }
                    HStack(spacing: 5) {
                        if progress.completedToday {
                            Text("goal_met", tableName: "ReadingActivity")
                        } else if goal != nil && progress.targetMinutes == 0 {
                            Text("rest", tableName: "ReadingActivity")
                        } else if let goal {
                            Text("goal", tableName: "ReadingActivity")
                            Text(
                                verbatim: Duration.seconds(Int64(goal.minutes) * 60)
                                    .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale)))
                        } else {
                            Text("set", tableName: "ReadingActivity")
                        }
                        Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
                    }
                    .appFont(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                } else {
                    Text("set", tableName: "ReadingActivity")
                        .appFont(.title3, weight: .semibold)
                    Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.readingGoals.edit")
        .accessibilityHint(Text("edit", tableName: "ReadingActivity"))
    }

    private func week(_ progress: ReadingProgress) -> some View {
        var local = calendar
        local.locale = locale
        return VStack(spacing: Theme.Spacing.md) {
            ViewThatFits(in: .horizontal) {
                dayRow(progress.days, calendar: local, indices: 0..<7)
                VStack(spacing: Theme.Spacing.sm) {
                    dayRow(progress.days, calendar: local, indices: 0..<4)
                    dayRow(progress.days, calendar: local, indices: 4..<7)
                }
            }
            if progress.recordStreak > 0 {
                HStack(spacing: Theme.Spacing.xl) {
                    streakStat("streak", value: progress.streak)
                    streakStat("record", value: progress.recordStreak)
                }
            }
        }
    }

    private func dayRow(_ days: [ReadingDay], calendar: Calendar, indices: Range<Int>) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            ForEach(indices.filter { days.indices.contains($0) }, id: \.self) { index in
                let day = days[index]
                let sundayIndex = (index + 1) % 7
                let fill =
                    day.targetMinutes > 0
                    ? min(1, CGFloat(day.millis) / (CGFloat(day.targetMinutes) * 60_000)) : 0
                VStack(spacing: 4) {
                    ZStack {
                        Circle().fill(day.completed ? palette.interactive : .clear)
                        Circle().strokeBorder(palette.interactiveSoft, lineWidth: 1.5)
                        if !day.completed && fill > 0 {
                            Circle().trim(from: 0, to: fill)
                                .stroke(palette.interactive, style: .init(lineWidth: 1.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        Text(calendar.veryShortStandaloneWeekdaySymbols[sundayIndex])
                            .appFont(.caption, weight: .semibold)
                            .foregroundStyle(day.completed ? palette.onInteractive : palette.textPrimary)
                    }
                    .frame(width: 34, height: 34)
                }
                .frame(minWidth: 36, maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(calendar.standaloneWeekdaySymbols[sundayIndex]))
                .accessibilityValue(
                    Text(
                        verbatim: Duration.seconds(max(0, day.millis / 1000))
                            .formatted(.time(pattern: .minuteSecond).locale(locale)))
                )
                .accessibilityAddTraits(day.completed ? .isSelected : [])
            }
        }
        .frame(minWidth: CGFloat(indices.count * 36 + max(0, indices.count - 1) * 4))
    }

    private func streakStat(_ key: LocalizedStringKey, value: Int) -> some View {
        VStack(spacing: 3) {
            Text(value, format: .number).appFont(.title3, weight: .semibold).monospacedDigit()
            Text(key, tableName: "ReadingActivity").appFont(.caption).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct HomeGoalArc: Shape {
    var fraction: CGFloat = 1
    var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width / 2, rect.height) - 3
        guard radius > 0, fraction > 0 else { return Path() }
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.minY + radius + 3), radius: radius,
            startAngle: .degrees(180), endAngle: .degrees(180 + 180 * Double(min(1, fraction))), clockwise: false)
        return path
    }
}

private struct HomeReadingGoalSheet: View {
    let activity: ReadingActivity
    let close: FloatingSheetClose
    let canEdit: () -> Bool
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var minutes: Int
    @State private var weekdays: Int
    @State private var saveFailed = false
    @State private var keyboardActive = false
    init(activity: ReadingActivity, close: FloatingSheetClose, canEdit: @escaping () -> Bool) {
        self.activity = activity
        self.close = close
        self.canEdit = canEdit
        _minutes = State(initialValue: activity.progress.goal?.minutes ?? 5)
        _weekdays = State(initialValue: activity.progress.goal?.weekdays ?? 127)
    }

    var body: some View {
        VStack(spacing: 0) {
            FloatingSheetHeader(title: Text("goal", tableName: "ReadingActivity"), close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    ReadingGoalEditor(
                        minutes: $minutes, weekdays: $weekdays, onboardingStyle: true,
                        keyboardActive: $keyboardActive)
                    if saveFailed {
                        Text("storage_error", tableName: "ReadingActivity").foregroundStyle(palette.destructive)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .floatingSheetHeightContribution()
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .sheetTopEdgeBlur()
            Button {
                save(weekdays == 0 ? nil : ReadingGoal(minutes: minutes, weekdays: weekdays))
            } label: {
                Text("Save").appFont(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(palette.onInteractive)
                    .background(palette.interactive, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canEdit() || activity.storageUnavailable)
            .accessibilityIdentifier("home.readingGoals.save")
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .floatingSheetHeightContribution()
        }
        .foregroundStyle(palette.textPrimary)
    }

    private func save(_ goal: ReadingGoal?) {
        guard canEdit() else {
            close()
            return
        }
        activity.setGoal(goal)
        saveFailed = activity.storageUnavailable || activity.progress.goal != goal
        if !saveFailed { close() }
    }
}

struct HomeReadingCalendarCard: View {
    @Environment(ReadingActivity.self) private var activity: ReadingActivity?
    @Environment(Clerk.self) private var clerk: Clerk?
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened: CalendarTicket?

    private struct CalendarTicket: Identifiable, Equatable {
        let scope: ReadingActivityScope
        let revision: Int
        let month: Int
        var id: Int { revision }
    }

    private var scope: ReadingActivityScope? {
        guard let activity, let scope = currentReadingActivityScope(clerk), activity.isBound(to: scope),
            !activity.storageUnavailable
        else { return nil }
        return scope
    }

    var body: some View {
        if let activity, let scope,
            let month = ReadingCalendarMonth.index(for: activity.progress.today),
            let snapshot = activity.calendarMonth(month, scope: scope, revision: activity.bindingRevision)
        {
            let ticket = CalendarTicket(scope: scope, revision: activity.bindingRevision, month: month)
            Button {
                guard self.scope == scope, activity.bindingRevision == ticket.revision else { return }
                opened = ticket
            } label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                        Text("consistency", tableName: "ReadingActivity").appFont(.title3, weight: .semibold)
                            .foregroundStyle(palette.textPrimary)
                        Spacer(minLength: 6)
                        Text(calendarMonthTitle(snapshot, locale: locale, compact: true))
                            .appFont(.caption).foregroundStyle(palette.textSecondary)
                        Image(systemName: "chevron.forward")
                            .font(.caption.weight(.semibold)).foregroundStyle(palette.textSecondary)
                    }
                    ReadingCalendarGrid(month: snapshot, numbered: false)
                        .accessibilityHidden(true)
                    HStack(spacing: 5) {
                        Text(snapshot.daysRead, format: .number).appFont(.subheadline, weight: .medium)
                            .monospacedDigit().foregroundStyle(palette.textPrimary)
                        Text("days_read", tableName: "ReadingActivity")
                            .appFont(.subheadline).foregroundStyle(palette.textSecondary)
                    }
                }
                .padding(Theme.Spacing.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { DashboardGlass() }
                .contentShape(Rectangle())
            }
            .buttonStyle(CalendarCardPressStyle(reduceMotion: reduceMotion))
            .frame(maxWidth: 560, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("home.readingCalendar")
            .appSelectionFeedback(trigger: opened != nil) { _, new in new }
            .sheet(item: $opened) { selection in
                ReadingCalendarDetail(
                    activity: activity, scope: selection.scope, revision: selection.revision,
                    initialMonth: selection.month
                )
            }
            .onChange(of: scope) { _, _ in opened = nil }
            .onChange(of: activity.bindingRevision) { _, _ in opened = nil }
        }
    }

}

private struct CalendarCardPressStyle: ButtonStyle {
    let reduceMotion: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

private func calendarMonthTitle(_ month: ReadingCalendarMonth, locale: Locale, compact: Bool = false) -> String {
    guard let first = month.days.first else { return "" }
    let formatter = DateFormatter()
    formatter.calendar = ReadingCalendarMonth.gregorian
    formatter.timeZone = .gmt
    formatter.locale = locale
    formatter.setLocalizedDateFormatFromTemplate(compact ? "MMM" : "MMMM yyyy")
    return formatter.string(from: first.date)
}

private func calendarDuration(_ millis: Int64, locale: Locale) -> String {
    Duration.milliseconds(max(0, millis)).formatted(
        .units(
            allowed: [.hours, .minutes, .seconds], width: .abbreviated,
            maximumUnitCount: 2, fractionalPart: .hide(rounded: .down)
        ).locale(locale))
}

private struct ReadingCalendarGrid: View {
    let month: ReadingCalendarMonth
    let numbered: Bool
    var timeline: ReadingCalendarTimeline? = nil
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale

    private var localCalendar: Calendar {
        var value = ReadingCalendarMonth.gregorian
        value.locale = locale
        return value
    }

    var body: some View {
        let columns = numbered ? 7 : 11
        let gap: CGFloat = numbered ? 6 : 4
        let leading = numbered ? month.leadingDays(locale: locale) : 0
        let rows = Array(repeating: ReadingCalendarDay?.none, count: leading) + month.days.map(Optional.some)
        let trailing = (columns - rows.count % columns) % columns
        let entries = rows + Array(repeating: ReadingCalendarDay?.none, count: trailing)
        VStack(spacing: gap) {
            if numbered {
                HStack(spacing: gap) {
                    ForEach(0..<7, id: \.self) { index in
                        let day = (localCalendar.firstWeekday - 1 + index) % 7
                        Text(localCalendar.veryShortStandaloneWeekdaySymbols[day])
                            .appFont(.caption, weight: .medium).foregroundStyle(palette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(localCalendar.standaloneWeekdaySymbols[day])
                    }
                }.padding(.bottom, Theme.Spacing.xs)
            }
            ForEach(0..<(entries.count / columns), id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(0..<columns, id: \.self) { col in
                        if let day = entries[row * columns + col] {
                            tile(day)
                        } else {
                            Color.clear.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
                        }
                    }
                }
            }
        }
    }

    private func tile(_ day: ReadingCalendarDay) -> some View {
        let today = day.epochDay == month.today
        let obscured = timeline?.obscures(day) == true
        let future = day.epochDay > month.today
        let active = day.millis > 0 && !future
        let complete = day.completed && !future
        let fill =
            complete
            ? palette.interactive
            : active ? palette.interactive.opacity(0.40) : palette.textPrimary.opacity(future ? 0.035 : 0.09)
        let shape = RoundedRectangle(cornerRadius: numbered ? 9 : 5)
        let date = localCalendar.component(.day, from: day.date)
        let formatter = DateFormatter()
        let _ = configure(formatter)
        let measured =
            obscured
            ? String(localized: "before_activity", table: "ReadingActivity", locale: locale)
            : future
                ? String(localized: "future_date", table: "ReadingActivity", locale: locale)
                : active
                    ? calendarDuration(day.millis, locale: locale)
                    : String(localized: "no_reading", table: "ReadingActivity", locale: locale)
        return shape.fill(fill)
            .overlay {
                if today { shape.strokeBorder(complete ? palette.onInteractive : palette.interactive, lineWidth: 1.6) }
            }
            .overlay {
                if numbered || today {
                    Text(date, format: .number)
                        .appFont(numbered ? .body : .caption2, weight: today || complete ? .semibold : .medium)
                        .foregroundStyle(
                            complete
                                ? palette.onInteractive
                                : future ? palette.textSecondary.opacity(0.55) : palette.textPrimary
                        )
                        .minimumScaleFactor(0.6).lineLimit(1)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .blur(radius: obscured ? 2.5 : 0)
            .opacity(obscured ? 0.38 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(formatter.string(from: day.date)))
            .accessibilityValue(
                Text(
                    verbatim: measured
                        + (complete
                            ? ", " + String(localized: "goal_met", table: "ReadingActivity", locale: locale) : "")
                        + (today ? ", " + String(localized: "today", table: "ReadingActivity", locale: locale) : ""))
            )
            .accessibilityAddTraits(today ? .isSelected : [])
    }

    private func configure(_ formatter: DateFormatter) {
        formatter.calendar = localCalendar
        formatter.timeZone = .gmt
        formatter.locale = locale
        formatter.dateStyle = .full
    }
}

private struct ReadingCalendarDetail: View {
    let activity: ReadingActivity
    let scope: ReadingActivityScope
    let revision: Int
    @Environment(Clerk.self) private var clerk: Clerk?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var month: Int?
    @State private var positioned = false
    private let initialMonth: Int

    init(activity: ReadingActivity, scope: ReadingActivityScope, revision: Int, initialMonth: Int) {
        self.activity = activity
        self.scope = scope
        self.revision = revision
        self.initialMonth = initialMonth
        _month = State(initialValue: initialMonth)
    }

    private var current: Bool {
        currentReadingActivityScope(clerk) == scope && activity.isBound(to: scope)
            && activity.bindingRevision == revision && !activity.storageUnavailable
    }
    private var latest: Int { ReadingCalendarMonth.index(for: activity.progress.today) ?? initialMonth }
    private var milestone: Int? {
        switch scope {
        case .guest:
            return ReadingCalendarTimeline.localDay(for: activity.progress.historyStartDay ?? "")
        case .localAccount(let owner):
            guard current, let session = clerk?.session, session.id == owner.id,
                session.status == .active, let user = session.user, user.id == owner.subject
            else { return nil }
            return ReadingCalendarTimeline.verifiedCreatedDay(user.createdAt, now: Date(), zone: .current)
        }
    }
    private var timeline: ReadingCalendarTimeline {
        .init(
            latest: latest, historyStart: activity.progress.historyStartDay, milestoneDay: milestone,
            obscurePrejoin: !isGuest)
    }
    private var isGuest: Bool { scope == .guest }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    if current {
                        LazyVStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                            ForEach(Array(timeline.months), id: \.self) { index in
                                if let snapshot = activity.calendarMonth(index, scope: scope, revision: revision) {
                                    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                                        if snapshot.index == timeline.milestoneMonth, let milestone,
                                            let date = snapshot.days.first(where: { $0.epochDay == milestone })?.date
                                        {
                                            joinedBand(date)
                                        }
                                        monthSection(snapshot)
                                    }
                                    .id(index)
                                }
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, Theme.Spacing.lg)
                        .padding(.bottom, Theme.Spacing.xl)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                    }
                }
                .sheetTopEdgeBlur()
                .scrollPosition(id: $month, anchor: .top)
                .defaultScrollAnchor(.top)
                .task {
                    guard !positioned, current else { return }
                    await Task.yield()
                    proxy.scrollTo(initialMonth, anchor: .top)
                    positioned = true
                }
                .accessibilityAction(named: Text("previous_month", tableName: "ReadingActivity")) {
                    step(-1, proxy: proxy)
                }
                .accessibilityAction(named: Text("next_month", tableName: "ReadingActivity")) { step(1, proxy: proxy) }
                .navigationTitle(Text("consistency", tableName: "ReadingActivity"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "chevron.down").font(.headline)
                        }
                        .accessibilityLabel(Text("Done"))
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        monthButton(-1, proxy: proxy)
                        monthButton(1, proxy: proxy)
                    }
                }
            }
            .background(palette.background)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onChange(of: activity.bindingRevision) { _, _ in dismiss() }
        .onChange(of: current) { _, valid in if !valid { dismiss() } }
        .task(id: revision) {
            while current && !Task.isCancelled {
                activity.checkpoint()
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }

    private func monthSection(_ snapshot: ReadingCalendarMonth) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(calendarMonthTitle(snapshot, locale: locale))
                .appFont(snapshot.index == latest ? .largeTitle : .title2, weight: .semibold)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ReadingCalendarGrid(month: snapshot, numbered: true, timeline: timeline)
                .overlay {
                    if timeline.obscures(snapshot) {
                        Text("before_activity", tableName: "ReadingActivity")
                            .appFont(.subheadline, weight: .medium)
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, Theme.Spacing.sm)
                            .padding(.vertical, Theme.Spacing.xs)
                            .background(palette.background.opacity(0.9), in: Capsule())
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 28).onEnded { gesture in
                        let delta = gesture.translation
                        guard abs(delta.width) > max(60, abs(delta.height) * 1.5) else { return }
                        let next = (delta.width < 0) == (direction == .leftToRight) ? 1 : -1
                        // Vertical scrolling is primary; horizontally, advance
                        // exactly one month from the section being touched.
                        let target = snapshot.index + next
                        guard timeline.months.contains(target) else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) { month = target }
                        AppHaptics.selection()
                    })
            if snapshot.index <= latest && !timeline.obscures(snapshot) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.lg) {
                    statistic(String(snapshot.daysRead.formatted(.number.locale(locale))), key: "days_read")
                    statistic(calendarDuration(snapshot.totalMillis, locale: locale), key: "reading_time")
                }
            }
        }
    }

    private func joinedBand(_ date: Date) -> some View {
        let formatter = DateFormatter()
        let _ = {
            formatter.calendar = ReadingCalendarMonth.gregorian
            formatter.timeZone = .gmt
            formatter.locale = locale
            formatter.dateStyle = .long
        }()
        return VStack(spacing: 3) {
            Text(isGuest ? "activity_began" : "joined_hadithly", tableName: "ReadingActivity")
                .appFont(.headline, weight: .semibold)
                .foregroundStyle(palette.interactive)
            Text(formatter.string(from: date))
                .appFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .padding(.vertical, Theme.Spacing.md)
        .frame(maxWidth: .infinity)
        .background(palette.interactive.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("calendar.joined")
    }

    private func statistic(_ value: String, key: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            Text(value).appFont(.subheadline, weight: .semibold).foregroundStyle(palette.textPrimary).monospacedDigit()
            Text(key, tableName: "ReadingActivity").appFont(.caption).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func monthButton(_ delta: Int, proxy: ScrollViewProxy) -> some View {
        Button {
            step(delta, proxy: proxy)
        } label: {
            Image(systemName: delta < 0 ? "chevron.up" : "chevron.down")
                .font(.subheadline.weight(.semibold)).frame(minWidth: 40, minHeight: 44)
        }
        .foregroundStyle(palette.textPrimary)
        .disabled(!timeline.months.contains((month ?? initialMonth) + delta))
        .accessibilityLabel(
            Text(LocalizedStringKey(delta < 0 ? "previous_month" : "next_month"), tableName: "ReadingActivity")
        )
        .accessibilityIdentifier(delta < 0 ? "calendar.previousMonth" : "calendar.nextMonth")
    }

    private func step(_ delta: Int, proxy: ScrollViewProxy) {
        let next = (month ?? initialMonth) + delta
        guard current, timeline.months.contains(next) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) {
            month = next
            proxy.scrollTo(next, anchor: .top)
        }
        AppHaptics.selection()
    }
}
