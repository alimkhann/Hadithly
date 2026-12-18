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

struct ReadingGoalEditor: View {
    @Binding var minutes: Int
    @Binding var weekdays: Int
    @Environment(\.readerPalette) private var palette
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Stepper(value: $minutes, in: 1...60) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    activityText("minutes").font(.headline)
                    Text(minutes, format: .number)
                        .font(.title.bold()).monospacedDigit()
                }
            }
            .accessibilityIdentifier("onboarding.readingMinutes")
            Divider()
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
            activityText("purpose").font(.footnote).foregroundStyle(palette.textSecondary)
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
            weekdays ^= bit
        } label: {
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
        .buttonStyle(.plain)
        .accessibilityLabel(Text(local.standaloneWeekdaySymbols[sundayIndex]))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("onboarding.day.\(sundayIndex)")
    }
}

struct ReadingActivitySheet: View {
    let activity: ReadingActivity
    let canEdit: () -> Bool
    let onDismiss: () -> Void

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
    @State private var minutes = 5
    @State private var weekdays = 127
    @State private var confirmingReset = false
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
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
                    Section { ReadingGoalEditor(minutes: $minutes, weekdays: $weekdays) }
                } else {
                    if !storageUnavailable {
                        if progress.trackingEnabled || progress.totalMillis > 0 { summary }
                        controls
                    } else if progress.trackingEnabled {
                        Section { trackingToggle }.listRowBackground(palette.surface)
                    }
                    if !activity.resetPending
                        && (storageUnavailable || progress.trackingEnabled || progress.totalMillis > 0)
                    {
                        resetControl
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.background)
            .foregroundStyle(palette.textPrimary)
            .navigationTitle(editing ? activityText("goal") : activityText("activity"))
            .navigationBarTitleDisplayMode(.inline)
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
        .tint(palette.interactive)
    }

    private var summary: some View {
        Section {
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
        .accessibilityIdentifier("activity.tracking")
    }

    @ViewBuilder private var controls: some View {
        Section {
            trackingToggle
            Button {
                minutes = progress.goal?.minutes ?? 5
                weekdays = progress.goal?.weekdays ?? 127
                saveFailed = false
                editing = true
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
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                activityText("purpose")
                activityText("guest")
            }
        }
        .listRowBackground(palette.surface)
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
