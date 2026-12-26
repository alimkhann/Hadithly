import Foundation

struct ReadingGoal: Codable, Equatable {
    let minutes: Int
    let weekdays: Int

    var isValid: Bool { (1...1440).contains(minutes) && (1...127).contains(weekdays) }

    func target(on day: Int) -> Int {
        weekdays & (1 << ReadingDay.mondayIndex(day)) != 0 ? minutes : 0
    }
}

struct ReadingDay: Equatable {
    let day: String
    let millis: Int64
    let targetMinutes: Int
    var completed: Bool { targetMinutes > 0 && millis >= Int64(targetMinutes) * 60_000 }

    static func mondayIndex(_ day: Int) -> Int {
        ((day + 3) % 7 + 7) % 7
    }

    static func identifier(_ day: Int) -> String {
        Date(timeIntervalSince1970: TimeInterval(day) * 86_400).ISO8601Format(.iso8601.year().month().day())
    }
}

struct ReadingProgress: Equatable {
    let trackingEnabled: Bool
    let goal: ReadingGoal?
    let today: String
    let todayMillis: Int64
    let targetMinutes: Int
    let days: [ReadingDay]
    let streak: Int
    let recordStreak: Int
    let totalMillis: Int64
    let daysRead: Int
    var historyStartDay: String? = nil
    var trends: ReadingTrends? = nil
    var smartReminderMinute: Int? = nil

    var completedToday: Bool { targetMinutes > 0 && todayMillis >= Int64(targetMinutes) * 60_000 }
    var weekMillis: Int64 { days.reduce(0) { $0 + $1.millis } }
    var weekGoalDays: Int { days.filter { $0.targetMinutes > 0 }.count }
    var weekCompletedDays: Int { days.filter(\.completed).count }
}

/// Equal completed-day windows deliberately exclude today's partial reading.
enum ReadingTrendRange: Int, CaseIterable {
    case week = 7
    case month = 30
}

struct ReadingPeriodSummary: Equatable {
    let millis: Int64
    let daysRead: Int
}

struct ReadingTrendDay: Equatable, Identifiable {
    let epochDay: Int
    let millis: Int64
    var id: Int { epochDay }
}

struct ReadingPeriodComparison: Equatable {
    let recent: ReadingPeriodSummary
    let previous: ReadingPeriodSummary
    let recentDays: [ReadingTrendDay]
}

struct ReadingTrends: Equatable {
    let week: ReadingPeriodComparison
    let month: ReadingPeriodComparison

    func comparison(_ range: ReadingTrendRange) -> ReadingPeriodComparison {
        range == .week ? week : month
    }

    init(totals: [Int: Int64], today: Int) {
        func compare(_ days: Int) -> ReadingPeriodComparison {
            func summary(_ start: Int, _ end: Int) -> ReadingPeriodSummary {
                let recorded = (start..<end).map { max(0, totals[$0] ?? 0) }
                return .init(millis: recorded.reduce(0, +), daysRead: recorded.filter { $0 > 0 }.count)
            }
            return .init(
                recent: summary(today - days, today),
                previous: summary(today - 2 * days, today - days),
                recentDays: ((today - days)..<today).map {
                    ReadingTrendDay(epochDay: $0, millis: max(0, totals[$0] ?? 0))
                })
        }
        week = compare(7)
        month = compare(30)
    }
}

struct ReadingInterval: Codable, Equatable {
    let day: Int
    let start: Int64
    var end: Int64
}

struct ReadingLedger: Codable {
    var trackingEnabled = false
    private(set) var goal: ReadingGoal?
    private var goals: [Int: ReadingGoal] = [:]
    private(set) var intervals: [ReadingInterval] = []
    private var localOnlyMillis: [Int: Int64] = [:]

    mutating func changeGoal(_ value: ReadingGoal?, on day: Int) {
        goal = value?.isValid == true ? value : nil
        if goal != nil { trackingEnabled = true }
        goals = goals.filter { $0.key < day }
        goals[day] = goal ?? ReadingGoal(minutes: 0, weekdays: 0)
    }

    mutating func recordMeasured(_ interval: ReadingInterval, clockChanged: Bool) {
        let repeatedClock = intervals.reversed().contains { $0.start < interval.end && interval.start < $0.end }
        if clockChanged || repeatedClock {
            localOnlyMillis[interval.day, default: 0] += interval.end - interval.start
        } else {
            include(interval)
        }
    }

    mutating func include(_ interval: ReadingInterval) {
        guard interval.end > interval.start else { return }
        if let last = intervals.last, last.day == interval.day, interval.start >= last.start,
            interval.start <= last.end
        {
            intervals[intervals.count - 1].end = max(last.end, interval.end)
        } else if let last = intervals.last,
            interval.start < last.end
                || (last.day != interval.day
                    && intervals.contains(where: { $0.day == interval.day && $0.end >= interval.start }))
        {
            let sameDay = intervals.filter { $0.day == interval.day } + [interval]
            intervals.removeAll { $0.day == interval.day }
            var merged: [ReadingInterval] = []
            for candidate in sameDay.sorted(by: { $0.start < $1.start }) {
                if let tail = merged.last, tail.end >= candidate.start {
                    merged[merged.count - 1].end = max(tail.end, candidate.end)
                } else {
                    merged.append(candidate)
                }
            }
            intervals.append(contentsOf: merged)
            intervals.sort { ($0.start, $0.day) < ($1.start, $1.day) }
        } else {
            intervals.append(interval)
        }
    }

    func habitualReminderMinute(today: Int, zone: TimeZone) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let recent = intervals.filter { $0.day >= today - 14 && $0.day < today }
        let onsets = Dictionary(grouping: recent, by: \.day).compactMap { day, intervals -> Int? in
            guard intervals.reduce(Int64(0), { $0 + max(0, $1.end - $1.start) }) >= 120_000,
                let onset = intervals.filter({ $0.end - $0.start >= 30_000 }).map(\.start).min()
            else { return nil }
            let date = Date(timeIntervalSince1970: Double(onset) / 1000)
            let localDay = Int(floor(Double(onset + Int64(zone.secondsFromGMT(for: date)) * 1000) / 86_400_000))
            guard localDay == day else { return nil }
            return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        }
        return GoalReminderTiming.habitMinute(onsets: onsets)
    }

    private func measuredTotals() -> [Int: Int64] {
        var totals = localOnlyMillis
        var coveredUntil = Int64.min
        for interval in intervals {
            let start = max(coveredUntil, interval.start)
            if interval.end > start {
                totals[interval.day, default: 0] += interval.end - start
                coveredUntil = interval.end
            }
        }
        return totals
    }

    private func goalForDay(_ day: Int, today: Int) -> ReadingGoal? {
        if day >= today { return goal }
        guard let start = goals.keys.filter({ $0 <= day }).max(),
            let previous = goals[start], previous.isValid
        else { return nil }
        return previous
    }

    func calendarMonth(_ index: Int, today: Int) -> ReadingCalendarMonth? {
        guard let start = ReadingCalendarMonth.start(index), let next = ReadingCalendarMonth.start(index + 1) else {
            return nil
        }
        let totals = measuredTotals()
        return ReadingCalendarMonth(
            index: index, today: today,
            days: (start..<next).map { day in
                ReadingCalendarDay(
                    epochDay: day, millis: day <= today ? totals[day] ?? 0 : 0,
                    targetMinutes: day <= today ? goalForDay(day, today: today)?.target(on: day) ?? 0 : 0)
            })
    }

    func progress(on today: Int) -> ReadingProgress {
        let totals = measuredTotals()
        func goalForDay(_ day: Int) -> ReadingGoal? { self.goalForDay(day, today: today) }
        let monday = today - ReadingDay.mondayIndex(today)
        let days = (monday..<(monday + 7)).map { day in
            ReadingDay(
                day: ReadingDay.identifier(day), millis: totals[day] ?? 0,
                targetMinutes: goalForDay(day)?.target(on: day) ?? 0)
        }
        let current = days[today - monday]
        var streak = current.completed ? 1 : 0
        var day = today - 1
        while goal != nil, let prior = goalForDay(day) {
            let target = prior.target(on: day)
            if target > 0 {
                guard (totals[day] ?? 0) >= Int64(target) * 60_000 else { break }
                streak += 1
            }
            day -= 1
        }
        let goalChanges = goals.keys.sorted()
        func brokeStreak(after previous: Int, before next: Int) -> Bool {
            var start = previous + 1
            guard start < next else { return false }
            let stops = goalChanges.filter { $0 > start && $0 < next } + [next]
            for stop in stops {
                guard let plan = goalForDay(start) else { return true }
                if stop >= start + 7 || (start..<stop).contains(where: { plan.target(on: $0) > 0 }) { return true }
                start = stop
            }
            return false
        }
        var best = 0
        var run = 0
        var previous: Int?
        for day in totals.keys.sorted() where day <= today {
            guard let target = goalForDay(day)?.target(on: day), target > 0,
                (totals[day] ?? 0) >= Int64(target) * 60_000
            else { continue }
            run = previous.map { brokeStreak(after: $0, before: day) ? 1 : run + 1 } ?? 1
            best = max(best, run)
            previous = day
        }
        return ReadingProgress(
            trackingEnabled: trackingEnabled, goal: goal, today: current.day,
            todayMillis: current.millis, targetMinutes: current.targetMinutes, days: days,
            streak: streak, recordStreak: best, totalMillis: totals.values.reduce(0, +), daysRead: totals.count,
            historyStartDay: (Array(totals.keys) + Array(goals.keys)).filter { $0 <= today }.min().map(
                ReadingDay.identifier),
            trends: ReadingTrends(totals: totals, today: today))
    }
}

struct ReadingCalendarDay: Equatable, Identifiable {
    let epochDay: Int
    let millis: Int64
    let targetMinutes: Int
    var id: Int { epochDay }
    var completed: Bool { targetMinutes > 0 && millis >= Int64(targetMinutes) * 60_000 }
    var date: Date { Date(timeIntervalSince1970: TimeInterval(epochDay) * 86_400) }
}

struct ReadingCalendarMonth: Equatable {
    let index: Int
    let today: Int
    let days: [ReadingCalendarDay]
    var daysRead: Int { days.filter { $0.millis > 0 }.count }
    var totalMillis: Int64 { days.reduce(0) { $0 + $1.millis } }
    static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }
    static func index(for day: String) -> Int? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...9999).contains(parts[0]), (1...12).contains(parts[1]) else { return nil }
        return parts[0] * 12 + parts[1] - 1
    }
    static func start(_ index: Int) -> Int? {
        guard (12..<(10_000 * 12)).contains(index),
            let date = gregorian.date(from: DateComponents(year: index / 12, month: index % 12 + 1, day: 1))
        else { return nil }
        return Int(date.timeIntervalSince1970 / 86_400)
    }
    func leadingDays(locale: Locale) -> Int {
        guard let first = days.first else { return 0 }
        var local = Self.gregorian
        local.locale = locale
        return (local.component(.weekday, from: first.date) - local.firstWeekday + 7) % 7
    }
}

/// Only a verified account creation date or an actual local ledger event can
/// establish the milestone. A calendar may contain earlier real activity; the
/// milestone never removes or disguises that data.
struct ReadingCalendarTimeline {
    let latest: Int
    let historyStart: String?
    let milestoneDay: Int?
    let obscurePrejoin: Bool

    var milestoneMonth: Int? {
        milestoneDay.flatMap { ReadingCalendarMonth.index(for: ReadingDay.identifier($0)) }
    }

    var months: ClosedRange<Int> {
        let historyMonth = historyStart.flatMap(ReadingCalendarMonth.index)
        let earliest = [latest, historyMonth, milestoneMonth].compactMap { $0 }.min() ?? latest
        return max(12, earliest - 2)...min(119_999, latest + 1)
    }

    static func localDay(for identifier: String) -> Int? {
        guard let index = ReadingCalendarMonth.index(for: identifier),
            let start = ReadingCalendarMonth.start(index),
            let day = identifier.split(separator: "-").last.flatMap({ Int($0) }),
            let next = ReadingCalendarMonth.start(index + 1),
            (1...(next - start)).contains(day)
        else { return nil }
        return start + day - 1
    }

    static func verifiedCreatedDay(_ date: Date?, now: Date, zone: TimeZone) -> Int? {
        guard let date, date.timeIntervalSince1970 > 0, date <= now else { return nil }
        let seconds = date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))
        return Int(floor(seconds / 86_400))
    }

    func obscures(_ day: ReadingCalendarDay) -> Bool {
        guard obscurePrejoin, let milestoneDay else { return false }
        return day.epochDay < milestoneDay && day.millis == 0 && day.targetMinutes == 0
    }

    func obscures(_ month: ReadingCalendarMonth) -> Bool {
        !month.days.isEmpty && month.days.allSatisfy(obscures)
    }
}

struct GoalReminderPreferences: Codable, Equatable {
    static let storageKey = "notifications.goalReminder.v1"
    var enabled = true
    var time = "20:00"
    var smart = false

    init(enabled: Bool = true, time: String = "20:00", smart: Bool = false) {
        self.enabled = enabled
        self.time = time
        self.smart = smart
    }

    init(data: Data) {
        // An absent preference enables reminders, but corrupt persisted data must not opt anyone in.
        self = data.isEmpty ? Self() : ((try? JSONDecoder().decode(Self.self, from: data)) ?? Self(enabled: false))
    }

    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    var fallbackMinute: Int {
        let pieces = time.split(separator: ":", omittingEmptySubsequences: false)
        guard pieces.count == 2, let hour = Int(pieces[0]), let minute = Int(pieces[1]),
            (0..<24).contains(hour), (0..<60).contains(minute)
        else { return 20 * 60 }
        return hour * 60 + minute
    }
}

enum GoalReminderTiming {
    static func habitMinute(onsets: [Int]) -> Int? {
        guard onsets.count >= 4 else { return nil }
        func delta(_ minute: Int, _ anchor: Int) -> Int {
            ((minute - anchor + 2160) % 1440) - 720
        }
        let clusters = onsets.sorted().map { anchor in
            (anchor, onsets.map { delta($0, anchor) }.filter { abs($0) <= 90 }.sorted())
        }
        guard let best = clusters.max(by: { $0.1.count < $1.1.count }),
            best.1.count >= 4, best.1.count * 5 >= onsets.count * 3
        else { return nil }
        let median = (best.0 + best.1[best.1.count / 2] + 1440) % 1440
        return max(0, median - 30) / 5 * 5
    }
}

struct GoalReminderPlan: Equatable {
    let weekdays: Int
    let minute: Int
    let today: String
    let completedToday: Bool
    let timezone: String
    let locale: String

    init?(
        preferences: GoalReminderPreferences, progress: ReadingProgress?, locale: String,
        now: Date, calendar: Calendar
    ) {
        guard preferences.enabled, let progress, progress.trackingEnabled,
            let goal = progress.goal, goal.isValid
        else { return nil }
        weekdays = goal.weekdays
        let learned = progress.smartReminderMinute.flatMap { (360..<1320).contains($0) ? $0 : nil }
        minute = preferences.smart ? learned ?? preferences.fallbackMinute : preferences.fallbackMinute
        today = Self.dayKey(now, calendar: calendar)
        completedToday = progress.today == today && progress.completedToday
        timezone = calendar.timeZone.identifier
        self.locale = locale
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let date = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
    }

    func dates(after now: Date, calendar: Calendar, consumedDay: String? = nil, horizon: Int = 28) -> [Date] {
        let start = calendar.startOfDay(for: now)
        return (0..<max(0, horizon)).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            let index = (calendar.component(.weekday, from: day) + 5) % 7
            let key = Self.dayKey(day, calendar: calendar)
            guard weekdays & (1 << index) != 0, key != consumedDay,
                !(key == today && completedToday),
                let time = calendar.nextDate(
                    after: day.addingTimeInterval(-1),
                    matching: DateComponents(hour: minute / 60, minute: minute % 60, second: 0),
                    matchingPolicy: .nextTimePreservingSmallerComponents, repeatedTimePolicy: .first,
                    direction: .forward),
                calendar.isDate(time, inSameDayAs: day), time > now
            else { return nil }
            return time
        }
    }
}
