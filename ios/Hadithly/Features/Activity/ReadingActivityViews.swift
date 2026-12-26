import ClerkKit
import SwiftUI

private func activityText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "ReadingActivity")
}

private func readingTime(_ millis: Int64, locale: Locale) -> String {
    let units: Set<Duration.UnitsFormatStyle.Unit> =
        (1..<60_000).contains(millis) ? [.seconds] : [.hours, .minutes]
    return Duration.milliseconds(millis).formatted(
        .units(allowed: units, width: .abbreviated, fractionalPart: .hide(rounded: .down)).locale(locale)
    )
}

private struct ReadingToday: View {
    let progress: ReadingProgress
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var summary: String {
        let elapsed = readingTime(progress.todayMillis, locale: locale)
        guard progress.targetMinutes > 0 else { return elapsed }
        let target = readingTime(Int64(progress.targetMinutes) * 60_000, locale: locale)
        return "\(elapsed) / \(target)"
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            if progress.targetMinutes > 0 {
                let fraction = min(1, CGFloat(progress.todayMillis) / (CGFloat(progress.targetMinutes) * 60_000))
                ZStack {
                    Circle().stroke(palette.interactiveSoft, lineWidth: 4)
                    Circle().trim(from: 0, to: fraction)
                        .stroke(palette.interactive, style: .init(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if progress.completedToday {
                        Image(systemName: "checkmark").font(.body.bold()).foregroundStyle(palette.interactive)
                    }
                }
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: progress.completedToday)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if progress.completedToday {
                    activityText("goal_met")
                } else if progress.goal != nil && progress.targetMinutes == 0 {
                    activityText("rest")
                } else {
                    activityText("today")
                }
                Text(summary)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .monospacedDigit()
            }
            .font(.subheadline)
            .foregroundStyle(palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

enum ReadingGoalEditPart { case both, minutes, weekdays }

struct ReadingGoalEditor: View {
    @Binding var minutes: Int
    @Binding var weekdays: Int
    var onboardingStyle = false
    let part: ReadingGoalEditPart
    @Binding var keyboardActive: Bool
    @Environment(\.readerPalette) private var palette
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale

    init(
        minutes: Binding<Int>, weekdays: Binding<Int>, onboardingStyle: Bool = false,
        keyboardActive: Binding<Bool> = .constant(false), part: ReadingGoalEditPart = .both
    ) {
        _minutes = minutes
        _weekdays = weekdays
        self.onboardingStyle = onboardingStyle
        self.part = part
        _keyboardActive = keyboardActive
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if part != .weekdays {
                if onboardingStyle {
                    OnboardingMinuteGoalInput(minutes: $minutes, keyboardActive: $keyboardActive)
                } else {
                    Stepper(value: $minutes, in: 1...1440) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            activityText("minutes").font(.headline)
                            Text(readingTime(Int64(minutes) * 60_000, locale: locale))
                                .font(.title.bold()).monospacedDigit()
                        }
                    }
                    .accessibilityIdentifier("onboarding.readingMinutes")
                    if part == .both { Divider() }
                }
            }
            if part != .minutes {
                HStack {
                    activityText("weekdays").font(.headline)
                    Spacer(minLength: Theme.Spacing.xs)
                    Text("\(weekdays.nonzeroBitCount) / 7")
                        .monospacedDigit().accessibilityIdentifier("onboarding.weeklyGoal")
                }
                if typeSize.isAccessibilitySize {
                    ForEach(0..<7, id: \.self) { index in
                        dayButton((calendar.firstWeekday - 1 + index) % 7, expanded: true)
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        dayRow(0..<7)
                        VStack(spacing: Theme.Spacing.xs) {
                            dayRow(0..<4)
                            dayRow(4..<7)
                        }
                    }
                }
            }
            if part == .both {
                activityText("purpose").font(.footnote).foregroundStyle(palette.textSecondary)
            }
        }
        .foregroundStyle(palette.textPrimary)
    }

    private func dayRow(_ indices: Range<Int>) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            ForEach(indices, id: \.self) { index in
                dayButton((calendar.firstWeekday - 1 + index) % 7)
                    .frame(minWidth: 44, maxWidth: .infinity)
            }
        }
        .frame(minWidth: CGFloat(indices.count * 48 - 4))
    }

    private func dayButton(_ sundayIndex: Int, expanded: Bool = false) -> some View {
        let bit = 1 << ((sundayIndex + 6) % 7)
        let selected = weekdays & bit != 0
        var local = calendar
        local.locale = locale
        return Button {
            AppHaptics.selection()
            weekdays ^= bit
        } label: {
            if onboardingStyle && !expanded {
                Text(local.veryShortStandaloneWeekdaySymbols[sundayIndex])
                    .appFont(.headline)
                    .foregroundStyle(selected ? .black : palette.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .modifier(OnboardingGoalGlass(shape: Circle(), selected: selected))
                    .contentShape(Circle())
            } else {
                let layout = expanded ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    Text(
                        expanded
                            ? local.standaloneWeekdaySymbols[sundayIndex]
                            : local.veryShortStandaloneWeekdaySymbols[sundayIndex]
                    )
                    .font(.headline).fixedSize(horizontal: false, vertical: true)
                    if expanded { Spacer(minLength: Theme.Spacing.xs) }
                    Image(systemName: "checkmark")
                        .font(.caption.bold())
                        .opacity(selected ? 1 : 0)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, expanded ? Theme.Spacing.md : 0)
                .padding(.vertical, Theme.Spacing.xs)
                .foregroundStyle(selected ? palette.onInteractive : palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background { Theme.Shape.control.fill(selected ? palette.interactive : palette.interactiveSoft) }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(local.standaloneWeekdaySymbols[sundayIndex]))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("onboarding.day.\(sundayIndex)")
    }
}

enum ReadingActivityMode {
    case combined, history, goals, tracking

    var showsHistory: Bool { self == .combined || self == .history }
    var showsGoals: Bool { self == .combined || self == .goals }
    var showsTracking: Bool { self == .combined || self == .goals || self == .tracking }
}

struct ReadingActivitySheet: View {
    let activity: ReadingActivity
    let canEdit: () -> Bool
    let onDismiss: () -> Void
    var onSeePlus: (() -> Void)? = nil
    var mode: ReadingActivityMode = .combined
    var floatingClose: FloatingSheetClose? = nil

    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @Environment(Clerk.self) private var clerk: Clerk?
    @State private var trendRange: ReadingTrendRange = .week
    #if DEBUG
    @AppStorage(DebugPlan.key) private var debugPlan = DebugPlan.account
    #endif
    private var hasTrends: Bool {
        guard canEdit() else { return false }
        let confirmed = environment?.purchases.hasProEntitlement == true
        let current = currentReadingActivityScope(clerk)
        #if DEBUG
        return ReadingTrendEntitlement.permitsPreview(
            plan: debugPlan, localPreview: AppMode.isFunctionalLocalPreview,
            confirmed: confirmed, bound: activity.boundScope, current: current)
        #else
        return ReadingTrendEntitlement.permits(confirmed: confirmed, bound: activity.boundScope, current: current)
        #endif
    }

    private var progress: ReadingProgress { activity.progress }
    private var storageUnavailable: Bool { activity.storageUnavailable }

    private func updateGoal(_ goal: ReadingGoal?) -> Bool {
        guard canEdit() else { return false }
        activity.setGoal(goal)
        return !storageUnavailable && progress.goal == goal
    }

    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @State private var editing = false
    @State private var editPart: ReadingGoalEditPart = .both
    @State private var minutes = 5
    @State private var weekdays = 127
    @State private var confirmingReset = false
    @State private var saveFailed = false

    private var screenTitle: Text {
        if editing {
            switch editPart {
            case .both: activityText("goal")
            case .minutes: activityText("minutes")
            case .weekdays: activityText("weekdays")
            }
        } else if mode == .goals {
            activityText("home_title")
        } else if mode == .tracking {
            activityText("track")
        } else {
            activityText("activity")
        }
    }

    var body: some View {
        if let floatingClose {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    screenTitle.appFont(.title2, weight: .bold).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if editing {
                        Button("Cancel") {
                            saveFailed = false
                            editing = false
                        }
                        .font(.subheadline.weight(.semibold))
                        .accessibilityIdentifier("activity.cancelEdit")
                    } else {
                        Button {
                            onDismiss()
                        } label: {
                            Image(systemName: "xmark").font(.body.weight(.semibold))
                                .frame(width: 44, height: 44)
                                .readerControlSurface(in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Done"))
                        .accessibilityIdentifier("activity.close")
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
                .floatingSheetHeightContribution()
                formContent
                    .floatingSheetFormHeightContribution()
                if editing {
                    Button {
                        saveFailed = !updateGoal(ReadingGoal(minutes: minutes, weekdays: weekdays))
                        if !saveFailed { editing = false }
                    } label: {
                        Text("Save").appFont(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(palette.onInteractive)
                            .background(palette.interactive, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(weekdays == 0 || storageUnavailable)
                    .accessibilityIdentifier("activity.saveGoal")
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .floatingSheetHeightContribution()
                }
            }
            .foregroundStyle(palette.textPrimary)
            .tint(palette.interactive)
        } else {
            NavigationStack {
                formContent
                    .navigationTitle(screenTitle)
                    .navigationBarTitleDisplayMode(mode == .combined || editing ? .inline : .large)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button {
                                if editing {
                                    saveFailed = false
                                    editing = false
                                } else {
                                    onDismiss()
                                }
                            } label: {
                                if editing { Text("Cancel") } else { Text("Done") }
                            }
                            .accessibilityIdentifier(editing ? "activity.cancelEdit" : "activity.close")
                        }
                        if editing {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Save") {
                                    saveFailed = !updateGoal(ReadingGoal(minutes: minutes, weekdays: weekdays))
                                    if !saveFailed { editing = false }
                                }
                                .disabled(weekdays == 0 || storageUnavailable)
                                .accessibilityIdentifier("activity.saveGoal")
                            }
                        }
                    }
            }.tint(palette.interactive)
        }
    }

    private var formContent: some View {
        Form {
            if activity.resetPending {
                Section {
                    activityText("storage_error").foregroundStyle(palette.destructive)
                        .accessibilityIdentifier("activity.resetPending")
                    Button("Retry") { confirmingReset = true }
                        .accessibilityIdentifier("activity.retryReset")
                } header: {
                    activityText("reset")
                }
                .listRowBackground(palette.surface)
            } else if activity.optOutPending {
                Section {
                    activityText("opt_out_pending").foregroundStyle(palette.destructive)
                        .accessibilityIdentifier("activity.optOutPending")
                    Button("Retry") {
                        if canEdit() { activity.setTracking(false) }
                    }
                    .accessibilityIdentifier("activity.retryOptOut")
                }
                .listRowBackground(palette.surface)
            } else if storageUnavailable || saveFailed {
                Section {
                    activityText("storage_error").foregroundStyle(palette.destructive)
                        .accessibilityIdentifier("activity.storageError")
                }.listRowBackground(palette.surface)
            }
            if editing {
                Section {
                    ReadingGoalEditor(
                        minutes: $minutes, weekdays: $weekdays,
                        onboardingStyle: floatingClose != nil || mode == .goals, part: editPart)
                }
                .listRowBackground(mode == .goals ? Color.clear : palette.surface)
            } else {
                if !storageUnavailable {
                    if mode.showsHistory {
                        if progress.trackingEnabled || progress.totalMillis > 0 {
                            summary
                        } else {
                            Section {
                                activityText("no_reading").foregroundStyle(palette.textSecondary)
                            }
                            .listRowBackground(palette.surface)
                        }
                        if !activity.resetPending && !activity.optOutPending && (hasTrends || onSeePlus != nil) {
                            trendsSection
                        }
                    }
                    if mode.showsGoals { controls }
                    if mode == .tracking { trackingControls }
                } else if progress.trackingEnabled {
                    Section { trackingToggle }.listRowBackground(palette.surface)
                }
                if mode.showsTracking && !activity.resetPending
                    && (storageUnavailable || progress.trackingEnabled || progress.totalMillis > 0)
                {
                    resetControl
                }
            }
        }
        .accessibilityIdentifier(
            mode == .history
                ? "activity.history"
                : mode == .goals
                    ? "activity.goals" : mode == .tracking ? "activity.trackingSettings" : "activity.combined"
        )
        .scrollContentBackground(.hidden)
        .sheetTopEdgeBlur()
        .background(floatingClose == nil ? palette.background : Color.clear)
        .foregroundStyle(palette.textPrimary)
        .alert(activityText("reset"), isPresented: $confirmingReset) {
            Button(role: .destructive) {
                saveFailed = false
                if canEdit() { _ = activity.reset() }
            } label: {
                activityText("reset")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            activityText("reset_detail")
        }
    }

    private var summary: some View {
        Section {
            if mode == .history {
                VStack(alignment: .leading, spacing: 5) {
                    activityText("all").appFont(.subheadline).foregroundStyle(palette.textSecondary)
                    duration(progress.totalMillis)
                        .appFont(.largeTitle, weight: .semibold, monospacedDigits: true)
                    HStack(spacing: 4) {
                        Image(systemName: "calendar").accessibilityHidden(true)
                        Text(progress.daysRead, format: .number.locale(locale))
                        activityText("days_read")
                    }.appFont(.subheadline).foregroundStyle(palette.textSecondary)
                }
                .padding(.vertical, 9)
                .accessibilityElement(children: .combine)
                if progress.goal != nil {
                    LabeledContent {
                        Text(progress.recordStreak, format: .number.locale(locale))
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            activityText("record")
                            activityText("streak").appFont(.caption).foregroundStyle(palette.textSecondary)
                        }
                    }
                }
            } else {
                if progress.trackingEnabled { ReadingToday(progress: progress) }
                LabeledContent {
                    duration(progress.weekMillis)
                } label: {
                    activityText("week")
                }
                ActivityWeek(progress: progress)
                if progress.weekGoalDays > 0 {
                    LabeledContent {
                        Text("\(progress.weekCompletedDays) / \(progress.weekGoalDays)")
                    } label: {
                        activityText("goal_days")
                    }
                }
                if progress.goal != nil {
                    LabeledContent {
                        Text(progress.streak, format: .number)
                    } label: {
                        activityText("streak")
                    }
                }
                LabeledContent {
                    duration(progress.totalMillis)
                } label: {
                    activityText("all")
                }
                LabeledContent {
                    Text(progress.daysRead, format: .number)
                } label: {
                    activityText("days_read")
                }
            }
        }
        .listRowBackground(palette.surface)
    }

    private var trendsSection: some View {
        Section {
            if hasTrends, let trends = progress.trends {
                Picker(selection: $trendRange) {
                    activityText("trend_7_days").tag(ReadingTrendRange.week)
                    activityText("trend_30_days").tag(ReadingTrendRange.month)
                } label: {
                    activityText("trend_period")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("activity.trendRange")
                let result = trends.comparison(trendRange)
                let maximum = max(result.recent.millis, result.previous.millis, 1)
                ReadingTrendChart(days: result.recentDays)
                    .accessibilityIdentifier("activity.trendChart")
                TrendPeriodRow(
                    label: trendRange == .week ? "trend_last_7" : "trend_last_30",
                    summary: result.recent, maximum: maximum, recent: true
                )
                .accessibilityIdentifier("activity.trendRecent")
                TrendPeriodRow(
                    label: trendRange == .week ? "trend_previous_7" : "trend_previous_30",
                    summary: result.previous, maximum: maximum, recent: false
                )
                .accessibilityIdentifier("activity.trendPrevious")
            } else if hasTrends {
                activityText("no_reading").foregroundStyle(palette.textSecondary)
            } else if let onSeePlus {
                Button(action: onSeePlus) {
                    HStack(alignment: .center, spacing: Theme.Spacing.md) {
                        Image(systemName: "chart.bar.xaxis").foregroundStyle(palette.textPrimary)
                            .accessibilityHidden(true)
                        activityText("trend_unlock").foregroundStyle(palette.textPrimary)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
                            .foregroundStyle(palette.textSecondary).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("activity.trendUnlock")
            }
        } header: {
            activityText("trend_title")
        } footer: {
            if hasTrends { activityText("trend_local") }
        }
        .listRowBackground(palette.surface)
    }

    private func duration(_ millis: Int64) -> some View {
        Text(readingTime(millis, locale: locale)).monospacedDigit()
    }

    private var trackingToggle: some View {
        Toggle(
            isOn: Binding(
                get: { progress.trackingEnabled },
                set: { enabled in
                    if canEdit() { activity.setTracking(enabled) }
                })
        ) {
            activityText("track")
        }
        .toggleStyle(SettingsToggleStyle())
        .accessibilityIdentifier("activity.tracking")
    }

    private func startEditing(_ part: ReadingGoalEditPart) {
        guard canEdit() else { return }
        minutes = progress.goal?.minutes ?? 5
        weekdays = progress.goal?.weekdays ?? 127
        editPart = progress.goal == nil ? .both : part
        saveFailed = false
        editing = true
    }

    @ViewBuilder private var controls: some View {
        if mode == .goals, let goal = progress.goal {
            Section {
                Button {
                    startEditing(.minutes)
                } label: {
                    HStack(spacing: 12) {
                        Label {
                            activityText("minutes")
                        } icon: {
                            Image(systemName: "target")
                        }
                        Spacer()
                        duration(Int64(goal.minutes) * 60_000).foregroundStyle(palette.textSecondary)
                        Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(
                            palette.textSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("activity.editGoal")
                Button {
                    startEditing(.weekdays)
                } label: {
                    HStack(spacing: 12) {
                        Label {
                            activityText("weekdays")
                        } icon: {
                            Image(systemName: "calendar")
                        }
                        Spacer()
                        Text("\(goal.weekdays.nonzeroBitCount) / 7").monospacedDigit().foregroundStyle(
                            palette.textSecondary)
                        Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(
                            palette.textSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("activity.editWeekdays")
                Button {
                    saveFailed = !updateGoal(nil)
                } label: {
                    activityText("remove")
                }
            }
            .listRowBackground(palette.surface)
            Section {
                trackingToggle
                DisclosureGroup("How reading time works") {
                    activityText("purpose").appFont(.footnote)
                        .foregroundStyle(palette.textSecondary)
                        .padding(.vertical, Theme.Spacing.xs)
                }
                .accessibilityIdentifier("activity.trackingDetails")
            } footer: {
                if case .localAccount? = activity.boundScope {
                    activityText("local_account")
                } else {
                    activityText("guest")
                }
            }
            .listRowBackground(palette.surface)
        } else {
            Section {
                trackingToggle
                Button {
                    startEditing(.both)
                } label: {
                    if progress.goal == nil { activityText("set") } else { activityText("edit") }
                }
                .accessibilityIdentifier("activity.editGoal")
                if progress.goal != nil {
                    Button {
                        saveFailed = !updateGoal(nil)
                    } label: {
                        activityText("remove")
                    }
                }
            } footer: {
                activityDisclosure
            }
            .listRowBackground(palette.surface)
        }
    }

    private var trackingControls: some View {
        Section {
            trackingToggle
            DisclosureGroup("How reading time works") {
                activityText("purpose").appFont(.footnote).foregroundStyle(palette.textSecondary)
            }
            .accessibilityIdentifier("activity.trackingDetails")
        } footer: {
            if case .localAccount? = activity.boundScope {
                activityText("local_account")
            } else {
                activityText("guest")
            }
        }
        .listRowBackground(palette.surface)
    }

    private var activityDisclosure: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            activityText("purpose")
            if case .localAccount? = activity.boundScope {
                activityText("local_account")
            } else {
                activityText("guest")
            }
        }
    }

    private var resetControl: some View {
        Section {
            Button(role: .destructive) {
                confirmingReset = true
            } label: {
                activityText("reset").foregroundStyle(palette.destructive)
            }
            .accessibilityIdentifier("activity.reset")
        }
        .listRowBackground(palette.surface)
    }

}

private struct ReadingTrendChart: View {
    let days: [ReadingTrendDay]
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale

    var body: some View {
        let highest = max(1, days.map(\.millis).max() ?? 0)
        GeometryReader { proxy in
            HStack(alignment: .bottom, spacing: days.count > 7 ? 2 : 6) {
                ForEach(days) { day in
                    Rectangle()
                        .fill(day.millis > 0 ? palette.interactive : palette.textSecondary.opacity(0.22))
                        .frame(height: max(1, proxy.size.height * CGFloat(day.millis) / CGFloat(highest)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .accessibilityLabel(Text(ReadingDay.identifier(day.epochDay)))
                        .accessibilityValue(Text(readingTime(day.millis, locale: locale)))
                }
            }
        }
        .frame(height: 92)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(activityText("reading_time"))
        .padding(.vertical, 6)
    }
}

private struct TrendPeriodRow: View {
    let label: LocalizedStringKey
    let summary: ReadingPeriodSummary
    let maximum: Int64
    let recent: Bool
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            activityText(label).appFont(.subheadline, weight: .medium)
            HStack(alignment: .firstTextBaseline) {
                Text(readingTime(summary.millis, locale: locale))
                    .appFont(.title2, weight: .semibold, monospacedDigits: true)
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    Text(summary.daysRead, format: .number.locale(locale))
                    activityText("days_read")
                }.appFont(.caption).foregroundStyle(palette.textSecondary)
            }
            GeometryReader { geometry in
                Capsule().fill(palette.textPrimary.opacity(0.09))
                    .overlay(alignment: .leading) {
                        Capsule().fill(recent ? palette.interactive : palette.textSecondary)
                            .frame(width: geometry.size.width * CGFloat(summary.millis) / CGFloat(maximum))
                    }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .padding(.vertical, 4)
    }
}

private struct ActivityWeek: View {
    let progress: ReadingProgress
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale

    @Environment(\.dynamicTypeSize) private var typeSize

    private var dayNames: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        return calendar
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            listedDays
        } else {
            ViewThatFits(in: .horizontal) {
                chart
                listedDays
            }
        }
    }

    private var listedDays: some View {
        let calendar = dayNames
        return VStack(spacing: Theme.Spacing.sm) {
            ForEach(Array(progress.days.enumerated()), id: \.element.day) { index, day in
                LabeledContent {
                    Text(readingTime(day.millis, locale: locale))
                    if day.completed {
                        Image(systemName: "checkmark").accessibilityLabel(activityText("goal_met"))
                    }
                } label: {
                    Text(calendar.standaloneWeekdaySymbols[(index + 1) % 7])
                }
            }
        }
    }

    private var chart: some View {
        let maximum = max(1, progress.days.map(\.millis).max() ?? 0)
        let calendar = dayNames
        return HStack(alignment: .bottom, spacing: Theme.Spacing.xs) {
            ForEach(Array(progress.days.enumerated()), id: \.element.day) { index, day in
                let symbol = (index + 1) % 7
                VStack(spacing: Theme.Spacing.sm) {
                    ZStack(alignment: .bottom) {
                        Capsule().fill(palette.interactiveSoft).frame(height: 44)
                        if day.millis > 0 {
                            Capsule().fill(palette.interactive)
                                .frame(height: max(4, 44 * CGFloat(day.millis) / CGFloat(maximum)))
                        }
                        if day.completed {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(palette.onInteractive, palette.interactive)
                        }
                    }
                    .frame(maxWidth: 24)
                    Text(calendar.veryShortStandaloneWeekdaySymbols[symbol])
                        .font(.caption.bold()).fixedSize().foregroundStyle(palette.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(calendar.standaloneWeekdaySymbols[symbol]))
                .accessibilityValue(
                    day.completed
                        ? Text("\(readingTime(day.millis, locale: locale)), \(activityText("goal_met"))")
                        : Text(readingTime(day.millis, locale: locale)))
            }
        }
    }
}

#if DEBUG
/// Isolated UI review only. Exercises the real reading ledger with a fixed
/// clock and temporary local scope; it never touches the owner's data store.
struct ReadingActivityAuditFixture: View {
    @State private var activity: ReadingActivity?
    @State private var fixtureRoot: URL?

    var body: some View {
        Group {
            if let activity {
                ReadingActivitySheet(activity: activity, canEdit: { true }, onDismiss: {})
            } else {
                ProgressView()
            }
        }
        .task {
            guard activity == nil else { return }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(
                "reading-audit-" + UUID().uuidString)
            fixtureRoot = root
            let monday = 18_000 - ReadingDay.mondayIndex(18_000)
            let firstWall = Int64(monday) * 86_400_000 + 12 * 3_600_000
            var stamp = ReadingMoment(wall: firstWall, uptime: 0, zone: .gmt)
            let sample = ReadingActivity(root: root) { stamp }
            sample.bind(scope: .localAccount(.init(id: "audit-session", subject: "audit-account")))
            sample.setGoal(.init(minutes: 10, weekdays: 31))
            // Deliberately simulated activity for visual QA; real storage,
            // session boundaries, idle sampling, and summary projection.
            for (index, minutes) in [8, 12, 0, 15, 4].enumerated() {
                let dayWall = firstWall + Int64(index) * 86_400_000
                stamp = ReadingMoment(wall: dayWall, uptime: dayWall - firstWall, zone: .gmt)
                if minutes > 0 {
                    sample.readerVisible(true)
                    for _ in 0..<minutes {
                        stamp = ReadingMoment(wall: stamp.wall + 60_000, uptime: stamp.uptime + 60_000, zone: .gmt)
                        sample.checkpoint()
                        sample.interact()
                    }
                    sample.readerVisible(false)
                }
                sample.checkpoint()
            }
            activity = sample
        }
        .onDisappear {
            activity?.unbind()
            if let fixtureRoot { try? FileManager.default.removeItem(at: fixtureRoot) }
            activity = nil
            fixtureRoot = nil
        }
    }
}
#endif
