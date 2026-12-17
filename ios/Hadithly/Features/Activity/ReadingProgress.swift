import Foundation

struct ReadingGoal: Codable, Equatable {
    let minutes: Int
    let weekdays: Int

    var isValid: Bool { (1...60).contains(minutes) && (1...127).contains(weekdays) }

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
    let totalMillis: Int64
    let daysRead: Int

    var completedToday: Bool { targetMinutes > 0 && todayMillis >= Int64(targetMinutes) * 60_000 }
    var weekMillis: Int64 { days.reduce(0) { $0 + $1.millis } }
    var weekGoalDays: Int { days.filter { $0.targetMinutes > 0 }.count }
    var weekCompletedDays: Int { days.filter(\.completed).count }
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

    func progress(on today: Int) -> ReadingProgress {
        var totals = localOnlyMillis
        var coveredUntil = Int64.min
        for interval in intervals {
            let start = max(coveredUntil, interval.start)
            if interval.end > start {
                totals[interval.day, default: 0] += interval.end - start
                coveredUntil = interval.end
            }
        }
        func goalForDay(_ day: Int) -> ReadingGoal? {
            if day >= today { return goal }
            guard let start = goals.keys.filter({ $0 <= day }).max(),
                let previous = goals[start], previous.isValid
            else { return nil }
            return previous
        }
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
        return ReadingProgress(
            trackingEnabled: trackingEnabled, goal: goal, today: current.day,
            todayMillis: current.millis, targetMinutes: current.targetMinutes, days: days,
            streak: streak, totalMillis: totals.values.reduce(0, +), daysRead: totals.count)
    }
}
