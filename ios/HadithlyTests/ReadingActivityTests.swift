import Foundation
import XCTest

@testable import Hadithly

final class ReadingActivityTests: XCTestCase {
    func testGoalReminderDefaultsOnWithoutOverwritingExplicitOff() {
        let fresh = GoalReminderPreferences(data: Data())
        XCTAssertTrue(fresh.enabled)
        XCTAssertFalse(fresh.smart)
        XCTAssertEqual(fresh.fallbackMinute, 1200)
        let optedOut = GoalReminderPreferences(enabled: false, time: "18:15", smart: true)
        XCTAssertEqual(GoalReminderPreferences(data: optedOut.data), optedOut)
        XCTAssertFalse(GoalReminderPreferences(data: Data("invalid".utf8)).enabled)
        XCTAssertNil(GoalReminderPlan(preferences: fresh, progress: nil, locale: "en", now: .now, calendar: .current))
    }

    func testGoalReminderUsesStableReadingPatternsAndManualFallback() {
        XCTAssertNil(GoalReminderTiming.habitMinute(onsets: [1080, 1090, 1075]))
        XCTAssertNil(GoalReminderTiming.habitMinute(onsets: [180, 420, 660, 900, 1140]))
        XCTAssertEqual(GoalReminderTiming.habitMinute(onsets: [1080, 1085, 1075, 1090, 120]), 1055)
        let fallback = GoalReminderPreferences(enabled: true, time: "19:15", smart: true)
        XCTAssertEqual(GoalReminderPreferences(data: fallback.data), fallback)
        XCTAssertEqual(fallback.fallbackMinute, 1155)
        XCTAssertEqual(GoalReminderPreferences(time: "27:99").fallbackMinute, 1200)
    }

    func testGoalReminderSkipsCompletedAndConsumedDaysAndHandlesDST() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: 0)))
        let today = Int(
            floor((now.timeIntervalSince1970 + Double(calendar.timeZone.secondsFromGMT(for: now))) / 86_400))
        var ledger = ReadingLedger()
        ledger.changeGoal(ReadingGoal(minutes: 5, weekdays: 64), on: today)
        var progress = ledger.progress(on: today)
        let manual = GoalReminderPreferences(enabled: true, time: "02:30")
        let plan = try XCTUnwrap(
            GoalReminderPlan(preferences: manual, progress: progress, locale: "en", now: now, calendar: calendar))
        let due = try XCTUnwrap(plan.dates(after: now, calendar: calendar, horizon: 8).first)
        XCTAssertEqual(calendar.component(.hour, from: due), 3)
        XCTAssertEqual(calendar.component(.minute, from: due), 30)
        let consumed = plan.dates(after: now, calendar: calendar, consumedDay: plan.today, horizon: 8)
        XCTAssertEqual(consumed.count, 1)
        XCTAssertEqual(calendar.component(.day, from: consumed[0]), 21)
        let start = Int64(now.timeIntervalSince1970 * 1000)
        ledger.include(.init(day: today, start: start, end: start + 300_000))
        progress = ledger.progress(on: today)
        XCTAssertTrue(progress.completedToday)
        let completed = try XCTUnwrap(
            GoalReminderPlan(preferences: manual, progress: progress, locale: "en", now: now, calendar: calendar))
        XCTAssertEqual(completed.dates(after: now, calendar: calendar, horizon: 8), consumed)
        XCTAssertNil(
            GoalReminderPlan(
                preferences: .init(enabled: false), progress: progress, locale: "en", now: now, calendar: calendar))
        progress.smartReminderMinute = 270
        let smart = try XCTUnwrap(
            GoalReminderPlan(
                preferences: .init(enabled: true, time: "20:00", smart: true),
                progress: progress, locale: "en", now: now, calendar: calendar))
        XCTAssertEqual(smart.minute, 1200)
    }

    func testReadingTrendsUseEqualCompletedDaysAndDeduplicatedLedgerTotals() throws {
        let today = 20_000
        var ledger = ReadingLedger()
        func record(_ offset: Int, _ duration: Int64, start: Int64 = 0) {
            let day = today + offset
            let wall = Int64(day) * 86_400_000 + start
            ledger.include(.init(day: day, start: wall, end: wall + duration))
        }
        record(-61, 1_000_000)
        record(-60, 300_000)
        record(-31, 90_000)
        record(-30, 240_000)
        record(-14, 180_000)
        let changedClock = Int64(today - 8) * 86_400_000
        ledger.recordMeasured(
            .init(day: today - 8, start: changedClock, end: changedClock + 30_000), clockChanged: true)
        record(-7, 60_000)
        record(-1, 120_000)
        record(-1, 120_000, start: 60_000)
        record(0, 600_000)
        record(1, 900_000)
        let trends = try XCTUnwrap(ledger.progress(on: today).trends)
        XCTAssertEqual(trends.week.recent, .init(millis: 240_000, daysRead: 2))
        XCTAssertEqual(trends.week.previous, .init(millis: 210_000, daysRead: 2))
        XCTAssertEqual(trends.month.recent, .init(millis: 690_000, daysRead: 5))
        XCTAssertEqual(trends.month.previous, .init(millis: 390_000, daysRead: 2))
        XCTAssertEqual(trends.week.recentDays.count, 7)
        XCTAssertEqual(trends.month.recentDays.count, 30)
        XCTAssertEqual(trends.week.recentDays.map(\.millis).reduce(0, +), trends.week.recent.millis)
        XCTAssertEqual(trends.month.recentDays.last?.epochDay, today - 1)
        let empty = ReadingTrends(totals: [:], today: today)
        XCTAssertEqual(empty.week.recent, .init(millis: 0, daysRead: 0))
        XCTAssertEqual(empty.month.previous, .init(millis: 0, daysRead: 0))
    }

    func testReadingTrendsRequireConfirmedEntitlementAndExactBoundAccount() {
        let a = ReadingActivityScope.localAccount(.init(id: "a1", subject: "A"))
        let renewed = ReadingActivityScope.localAccount(.init(id: "a2", subject: "A"))
        let b = ReadingActivityScope.localAccount(.init(id: "b1", subject: "B"))
        XCTAssertTrue(ReadingTrendEntitlement.permits(confirmed: true, bound: a, current: a))
        XCTAssertFalse(ReadingTrendEntitlement.permits(confirmed: false, bound: a, current: a))
        XCTAssertFalse(ReadingTrendEntitlement.permits(confirmed: true, bound: a, current: renewed))
        XCTAssertFalse(ReadingTrendEntitlement.permits(confirmed: true, bound: a, current: b))
        XCTAssertFalse(ReadingTrendEntitlement.permits(confirmed: true, bound: .guest, current: .guest))
        XCTAssertFalse(ReadingTrendEntitlement.permits(confirmed: true, bound: a, current: nil))
    }

    #if DEBUG
    func testLocalTrendPreviewIsScopedAndNeverOverridesReleaseEntitlement() {
        let a = ReadingActivityScope.localAccount(.init(id: "a1", subject: "A"))
        let b = ReadingActivityScope.localAccount(.init(id: "b1", subject: "B"))
        XCTAssertTrue(
            ReadingTrendEntitlement.permitsPreview(
                plan: .pro, localPreview: true, confirmed: false, bound: a, current: a))
        XCTAssertTrue(
            ReadingTrendEntitlement.permitsPreview(
                plan: .pro, localPreview: true, confirmed: false, bound: .guest, current: .guest))
        XCTAssertFalse(
            ReadingTrendEntitlement.permitsPreview(
                plan: .pro, localPreview: true, confirmed: false, bound: a, current: b))
        XCTAssertFalse(
            ReadingTrendEntitlement.permitsPreview(
                plan: .pro, localPreview: true, confirmed: false, bound: a, current: nil))
        XCTAssertFalse(
            ReadingTrendEntitlement.permitsPreview(
                plan: .pro, localPreview: false, confirmed: false, bound: a, current: a))
        XCTAssertFalse(
            ReadingTrendEntitlement.permitsPreview(
                plan: .free, localPreview: true, confirmed: true, bound: a, current: a))
        XCTAssertTrue(
            ReadingTrendEntitlement.permitsPreview(
                plan: .account, localPreview: true, confirmed: true, bound: a, current: a))
    }
    #endif

    @MainActor func testWidgetProjectionRequiresConsentAndExactScope() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var now = ReadingMoment(wall: 1_704_067_200_000, uptime: 0, zone: .gmt)
        let activity = ReadingActivity(root: root) { now }
        let account = ReadingActivityScope.localAccount(.init(id: "s1", subject: "A"))
        let other = ReadingActivityScope.localAccount(.init(id: "s2", subject: "B"))
        var invalidations = 0
        activity.invalidateWidgetSnapshot = { invalidations += 1 }
        activity.bind(scope: account)
        XCTAssertNil(activity.widgetSnapshot(scope: account, locale: "ru"))
        activity.setGoal(.init(minutes: 1, weekdays: 127))
        activity.readerVisible(true)
        now.advance(65_000)
        activity.checkpoint()
        let snapshot = try XCTUnwrap(activity.widgetSnapshot(scope: account, locale: "ru"))
        XCTAssertEqual(snapshot.locale, "ru")
        XCTAssertEqual(snapshot.days.first(where: { $0.epochDay == snapshot.today })?.minutes, 1)
        XCTAssertTrue(snapshot.days.first(where: { $0.epochDay == snapshot.today })?.completed == true)
        XCTAssertNil(activity.widgetSnapshot(scope: other, locale: "ru"))
        activity.bind(scope: other)
        XCTAssertEqual(invalidations, 1)
        XCTAssertNil(activity.widgetSnapshot(scope: account, locale: "ru"))
        XCTAssertNil(activity.widgetSnapshot(scope: other, locale: "ru"))
        activity.bind(scope: account)
        XCTAssertNotNil(activity.widgetSnapshot(scope: account, locale: "ru"))
        activity.setTracking(false)
        XCTAssertNil(activity.widgetSnapshot(scope: account, locale: "ru"))
    }

    func testCalendarShowsExactHistoricGoalAndMeasuredTimeWithoutFutureRecords() throws {
        let index = try XCTUnwrap(ReadingCalendarMonth.index(for: "2024-02-01"))
        let first = try XCTUnwrap(ReadingCalendarMonth.start(index))
        var ledger = ReadingLedger()
        ledger.changeGoal(ReadingGoal(minutes: 5, weekdays: 127), on: first + 1)
        // A measured interval on each exact civil day. Later goal changes must not
        // retroactively make earlier reading complete.
        ledger.include(.init(day: first + 1, start: 1_000, end: 121_000))
        ledger.changeGoal(ReadingGoal(minutes: 2, weekdays: 127), on: first + 3)
        ledger.include(.init(day: first + 4, start: 200_000, end: 320_000))
        ledger.include(.init(day: first + 20, start: 400_000, end: 800_000))
        let month = try XCTUnwrap(ledger.calendarMonth(index, today: first + 5))
        XCTAssertEqual(month.days.count, 29)
        XCTAssertEqual(month.daysRead, 2)
        XCTAssertEqual(month.totalMillis, 240_000)
        XCTAssertEqual(month.days[1].targetMinutes, 5)
        XCTAssertFalse(month.days[1].completed)
        XCTAssertTrue(month.days[4].completed)
        XCTAssertEqual(month.days[20].millis, 0)
        XCTAssertEqual(month.days[20].targetMinutes, 0)
        XCTAssertEqual(ledger.progress(on: first + 5).historyStartDay, "2024-02-02")
        XCTAssertEqual(month.leadingDays(locale: Locale(identifier: "en_US")), 4)
        XCTAssertEqual(month.leadingDays(locale: Locale(identifier: "ru_RU")), 3)
    }

    func testCalendarTimelineAlwaysIncludesNextMonthAndNeverHidesRealHistory() throws {
        let join = try XCTUnwrap(ReadingCalendarTimeline.localDay(for: "2026-12-19"))
        let latest = try XCTUnwrap(ReadingCalendarMonth.index(for: "2026-12-26"))
        let november = try XCTUnwrap(ReadingCalendarMonth.index(for: "2026-11-01"))
        let timeline = ReadingCalendarTimeline(
            latest: latest, historyStart: "2026-11-04",
            milestoneDay: join, obscurePrejoin: true)
        XCTAssertEqual(timeline.months.upperBound, latest + 1)
        XCTAssertLessThanOrEqual(timeline.months.lowerBound, november - 1)
        XCTAssertEqual(timeline.milestoneMonth, latest)
        XCTAssertTrue(timeline.obscures(.init(epochDay: join - 1, millis: 0, targetMinutes: 0)))
        XCTAssertFalse(timeline.obscures(.init(epochDay: join - 1, millis: 60_000, targetMinutes: 0)))
        XCTAssertFalse(timeline.obscures(.init(epochDay: join - 1, millis: 0, targetMinutes: 5)))
        XCTAssertFalse(timeline.obscures(.init(epochDay: join, millis: 0, targetMinutes: 0)))
        let guest = ReadingCalendarTimeline(
            latest: latest, historyStart: "2026-12-19",
            milestoneDay: join, obscurePrejoin: false)
        XCTAssertFalse(guest.obscures(.init(epochDay: join - 1, millis: 0, targetMinutes: 0)))
        XCTAssertNil(ReadingCalendarTimeline.localDay(for: "2026-02-30"))
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let local = try XCTUnwrap(TimeZone(secondsFromGMT: 5 * 3600))
        let midnight = Date(timeIntervalSince1970: Double(join) * 86_400)
        let created = midnight.addingTimeInterval(-3600)
        XCTAssertEqual(ReadingCalendarTimeline.verifiedCreatedDay(created, now: midnight, zone: utc), join - 1)
        XCTAssertEqual(ReadingCalendarTimeline.verifiedCreatedDay(created, now: midnight, zone: local), join)
        XCTAssertNil(
            ReadingCalendarTimeline.verifiedCreatedDay(midnight.addingTimeInterval(1), now: midnight, zone: utc))
    }

    @MainActor
    func testCalendarRefusesPriorScopeRevisionAfterSwitch() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let activity = ReadingActivity(root: root)
        activity.bind(scope: .guest)
        let revision = activity.bindingRevision
        let index = try XCTUnwrap(ReadingCalendarMonth.index(for: activity.progress.today))
        XCTAssertNotNil(activity.calendarMonth(index, scope: .guest, revision: revision))
        activity.bind(scope: .localAccount(LibrarySyncSession(id: "session", subject: "account")))
        XCTAssertNil(activity.calendarMonth(index, scope: .guest, revision: revision))
    }

    @MainActor
    func testOptInIdleBackgroundRestartAndResetAreScoped() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var now = ReadingMoment(wall: 1_704_067_200_000, uptime: 0, zone: .gmt)
        let reader = ReadingActivity(root: root) { now }
        reader.bind(account: nil)
        reader.readerVisible(true)
        now.advance(60_000)
        reader.checkpoint()
        XCTAssertEqual(reader.progress.totalMillis, 0)
        reader.setGoal(ReadingGoal(minutes: 1, weekdays: 127))
        reader.readerVisible(true)
        now.advance(65_000)
        reader.checkpoint()
        XCTAssertTrue(reader.progress.completedToday)
        reader.readerVisible(true)
        now.advance(90_000)
        reader.checkpoint()
        XCTAssertEqual(reader.progress.todayMillis, 90_000)
        reader.interact()
        now.advance(2_000)
        reader.readerVisible(false)
        now.advance(50_000)
        reader.interact()
        reader.checkpoint()
        XCTAssertEqual(reader.progress.totalMillis, 92_000)

        reader.bind(account: "A")
        XCTAssertFalse(reader.progress.trackingEnabled)
        reader.setTracking(true)
        reader.readerVisible(true)
        now.advance(14_000)
        reader.bind(account: "B")
        XCTAssertEqual(reader.progress.totalMillis, 0)
        reader.bind(account: "A")
        XCTAssertEqual(reader.progress.totalMillis, 14_000)
        reader.reset()
        reader.bind(account: nil)
        XCTAssertEqual(reader.progress.todayMillis, 92_000)
        reader.readerVisible(true)
        now.advance(15_000)
        reader.checkpoint()
        now.advance(60_000)
        let reopened = ReadingActivity(root: root) { now }
        reopened.bind(account: nil)
        reopened.checkpoint()
        XCTAssertEqual(reopened.progress.todayMillis, 107_000)
        reopened.bind(account: "A")
        XCTAssertEqual(reopened.progress.totalMillis, 0)
        XCTAssertFalse(reopened.progress.trackingEnabled)
    }
    @MainActor
    func testUnresolvedAccountCannotActAsGuestAndLateDeletionPreservesCurrentScope() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let reader = ReadingActivity(root: root)
        reader.setTracking(true)
        XCTAssertFalse(reader.progress.trackingEnabled)
        reader.bind(account: nil)
        reader.setGoal(ReadingGoal(minutes: 15, weekdays: 127))
        reader.unbind()
        XCTAssertFalse(reader.progress.trackingEnabled)
        reader.bind(account: "local:A")
        reader.setTracking(true)
        reader.bind(account: "dev:A")
        XCTAssertFalse(reader.progress.trackingEnabled)
        reader.setGoal(ReadingGoal(minutes: 4, weekdays: 127))
        XCTAssertTrue(reader.delete(account: "local:A"))
        XCTAssertEqual(reader.progress.goal?.minutes, 4)
        reader.bind(account: "local:A")
        XCTAssertFalse(reader.progress.trackingEnabled)
        XCTAssertTrue(reader.delete(account: "local:A"))
        reader.bind(account: nil)
        XCTAssertEqual(reader.progress.goal?.minutes, 15)
    }

    func testReleaseReadingActivityScopeRequiresVerifiedActiveIdentity() {
        let a = LibrarySyncSession(id: "session-a", subject: "A")
        func scope(
            _ session: LibrarySyncSession?, _ id: String?, _ subject: String?,
            loaded: Bool = true, fixture: Bool = false
        ) -> ReadingActivityScope? {
            .verified(
                loaded: loaded, privateFixture: fixture, activeSession: session,
                publishedSessionID: id, publishedUserSubject: subject)
        }
        XCTAssertEqual(scope(nil, nil, nil), .guest)
        XCTAssertEqual(scope(a, "session-a", "A"), .localAccount(a))
        XCTAssertNil(scope(a, "session-b", "A"))
        XCTAssertNil(scope(a, "session-a", "B"))
        XCTAssertNil(scope(nil, "pending-session", "A"))
        XCTAssertNil(scope(nil, nil, "A"))
        XCTAssertNil(scope(a, "session-a", "A", loaded: false))
        XCTAssertNil(scope(a, "session-a", "A", fixture: true))
    }

    @MainActor
    func testExplicitOnboardingGoalCommitsOnlyToCurrentVerifiedAudience() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let activity = ReadingActivity(root: root)
        let a = LibrarySyncSession(id: "session-a", subject: "A")
        let b = LibrarySyncSession(id: "session-b", subject: "B")
        let laterA = LibrarySyncSession(id: "session-a2", subject: "A")
        let guestGoal = ReadingGoal(minutes: 5, weekdays: 127)
        let accountGoal = ReadingGoal(minutes: 15, weekdays: 31)

        XCTAssertTrue(activity.commitOnboardingGoal(guestGoal, audience: .guest, verifiedScope: .guest))
        XCTAssertTrue(
            activity.commitOnboardingGoal(accountGoal, audience: .account(a), verifiedScope: .localAccount(a)))
        XCTAssertEqual(activity.progress.goal, accountGoal)
        XCTAssertTrue(activity.progress.trackingEnabled)
        XCTAssertFalse(activity.commitOnboardingGoal(guestGoal, audience: .guest, verifiedScope: .localAccount(a)))
        XCTAssertFalse(activity.commitOnboardingGoal(guestGoal, audience: .account(b), verifiedScope: .localAccount(a)))
        XCTAssertFalse(
            activity.commitOnboardingGoal(guestGoal, audience: .account(a), verifiedScope: .localAccount(laterA)))
        XCTAssertFalse(activity.commitOnboardingGoal(guestGoal, audience: .account(a), verifiedScope: nil))
        XCTAssertFalse(
            activity.commitOnboardingGoal(
                .init(minutes: 0, weekdays: 127), audience: .account(a), verifiedScope: .localAccount(a)))
        XCTAssertFalse(
            activity.commitOnboardingGoal(
                .init(minutes: 5, weekdays: 0), audience: .account(a), verifiedScope: .localAccount(a)))
        XCTAssertEqual(activity.progress.goal, accountGoal)
        activity.unbind()
        activity.bind(scope: .guest)
        XCTAssertEqual(activity.progress.goal, guestGoal)
        activity.bind(scope: .localAccount(b))
        XCTAssertNil(activity.progress.goal)
        activity.bind(scope: .localAccount(laterA))
        XCTAssertEqual(activity.progress.goal, accountGoal)
    }

    @MainActor
    func testLocalAccountGoalAndReadingStayScopedAcrossABAAndDeletion() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var now = ReadingMoment(wall: 1_704_067_200_000, uptime: 0, zone: .gmt)
        let activity = ReadingActivity(root: root) { now }
        let guest = ReadingActivityScope.guest
        let a = ReadingActivityScope.localAccount(.init(id: "a-session", subject: "A"))
        let b = ReadingActivityScope.localAccount(.init(id: "b-session", subject: "B"))
        activity.bind(scope: guest)
        activity.setGoal(.init(minutes: 5, weekdays: 127))
        activity.bind(scope: a)
        XCTAssertTrue(activity.isBound(to: a))
        XCTAssertNil(activity.progress.goal)
        activity.setGoal(.init(minutes: 10, weekdays: 31))
        activity.readerVisible(true)
        now.advance(12_000)
        let originalRevision = activity.bindingRevision
        activity.bind(scope: b)
        XCTAssertTrue(activity.isBound(to: b))
        XCTAssertFalse(activity.isBound(to: a))
        XCTAssertEqual(activity.progress.todayMillis, 0)
        activity.setGoal(.init(minutes: 20, weekdays: 127))
        activity.bind(scope: a)
        XCTAssertTrue(activity.isBound(to: a))
        XCTAssertNotEqual(activity.bindingRevision, originalRevision)
        XCTAssertEqual(activity.progress.goal, .init(minutes: 10, weekdays: 31))
        XCTAssertEqual(activity.progress.todayMillis, 12_000)
        let changedSession = ReadingActivityScope.localAccount(.init(id: "a-new-session", subject: "A"))
        let oldRevision = activity.bindingRevision
        activity.bind(scope: changedSession)
        XCTAssertFalse(activity.isBound(to: a))
        XCTAssertNotEqual(activity.bindingRevision, oldRevision)
        XCTAssertEqual(activity.progress.todayMillis, 12_000)
        XCTAssertTrue(activity.delete(account: ReadingActivityScope.accountStorageKey("B")))
        XCTAssertEqual(activity.progress.goal?.minutes, 10)
        activity.setGoal(nil)
        XCTAssertNil(activity.progress.goal)
        XCTAssertTrue(activity.progress.trackingEnabled)
        XCTAssertEqual(activity.progress.todayMillis, 12_000)
        activity.bind(scope: b)
        XCTAssertNil(activity.progress.goal)
        activity.bind(scope: a)
        XCTAssertNil(activity.progress.goal)
        XCTAssertEqual(activity.progress.todayMillis, 12_000)
        activity.bind(scope: guest)
        XCTAssertEqual(activity.progress.goal?.minutes, 5)
    }

    func testRecordStreakUsesHistoricalScheduledDaysAndRealReading() {
        var ledger = ReadingLedger()
        let monday = 18_000 - ReadingDay.mondayIndex(18_000)
        ledger.changeGoal(.init(minutes: 1, weekdays: 0b0010101), on: monday)
        for day in [monday, monday + 2, monday + 4, monday + 9] {
            let start = Int64(day) * 86_400_000
            ledger.include(.init(day: day, start: start, end: start + 60_000))
        }
        let progress = ledger.progress(on: monday + 9)
        XCTAssertEqual(progress.streak, 1)
        XCTAssertEqual(progress.recordStreak, 3)
        XCTAssertEqual(progress.daysRead, 4)
    }

    @MainActor
    func testClockRollbackRetainsMeasuredTimeLocallyAndEarlierDateSupersedesFuturePlan() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var now = ReadingMoment(wall: 0, uptime: 0, zone: .gmt)
        let reader = ReadingActivity(root: root) { now }
        reader.bind(account: nil)
        reader.setTracking(true)
        reader.readerVisible(true)
        now = ReadingMoment(wall: 5_000, uptime: 15_000, zone: .gmt)
        reader.checkpoint()
        now.advance(15_000)
        reader.checkpoint()
        XCTAssertEqual(reader.progress.totalMillis, 30_000)
        reader.unbind()
        reader.bind(account: nil)
        XCTAssertEqual(reader.progress.todayMillis, 30_000)
        var ledger = ReadingLedger()
        ledger.changeGoal(ReadingGoal(minutes: 60, weekdays: 127), on: 19727)
        ledger.changeGoal(ReadingGoal(minutes: 1, weekdays: 127), on: 19726)
        ledger.include(ReadingInterval(day: 19727, start: 0, end: 60_000))
        XCTAssertTrue(ledger.progress(on: 19727).completedToday)
        XCTAssertEqual(ledger.progress(on: 19728).streak, 1)
    }

    @MainActor
    func testFailedGoalEditPreservesHistoryButFailedOptOutPreventsTracking() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? files.removeItem(at: root)
        }
        var now = ReadingMoment(wall: 0, uptime: 0, zone: .gmt)
        let reader = ReadingActivity(root: root) { now }
        reader.bind(account: nil)
        reader.setGoal(ReadingGoal(minutes: 5, weekdays: 127))
        reader.readerVisible(true)
        now.advance(15_000)
        reader.unbind()
        reader.bind(account: nil)
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        reader.setGoal(ReadingGoal(minutes: 10, weekdays: 127))
        XCTAssertTrue(reader.storageUnavailable)
        reader.bind(account: nil)
        XCTAssertFalse(reader.storageUnavailable)
        XCTAssertEqual(reader.progress.goal?.minutes, 5)
        XCTAssertEqual(reader.progress.totalMillis, 15_000)
        reader.setTracking(false)
        XCTAssertTrue(reader.storageUnavailable)
        XCTAssertFalse(reader.reset())
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        let reopened = ReadingActivity(root: root)
        reopened.bind(account: nil)
        XCTAssertTrue(reopened.storageUnavailable)
        XCTAssertFalse(reopened.progress.trackingEnabled)
        XCTAssertTrue(reopened.reset())
        XCTAssertFalse(reopened.storageUnavailable)
    }

    @MainActor
    func testOptOutAfterFailedGoalEditKeepsCommittedHistory() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? files.removeItem(at: root)
        }
        var now = ReadingMoment(wall: 0, uptime: 0, zone: .gmt)
        let reader = ReadingActivity(root: root) { now }
        reader.bind(account: nil)
        reader.setGoal(ReadingGoal(minutes: 5, weekdays: 127))
        reader.readerVisible(true)
        now.advance(15_000)
        reader.unbind()
        reader.bind(account: nil)

        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        reader.setGoal(ReadingGoal(minutes: 10, weekdays: 127))
        XCTAssertTrue(reader.storageUnavailable)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        reader.setTracking(false)

        let reopened = ReadingActivity(root: root) { now }
        reopened.bind(account: nil)
        XCTAssertFalse(reopened.storageUnavailable)
        XCTAssertFalse(reopened.progress.trackingEnabled)
        XCTAssertNil(reopened.progress.goal)
        XCTAssertEqual(reopened.progress.totalMillis, 15_000)
    }

    @MainActor
    func testFailedRevocationDoesNotResumeBeforeExplicitRetry() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let marker = root.appendingPathComponent("guest.committed")
        defer {
            try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: marker.path)
            try? files.removeItem(at: root)
        }
        var now = ReadingMoment(wall: 0, uptime: 0, zone: .gmt)
        let reader = ReadingActivity(root: root) { now }
        reader.bind(account: nil)
        reader.setGoal(ReadingGoal(minutes: 5, weekdays: 127))
        reader.readerVisible(true)
        now.advance(15_000)
        reader.unbind()
        reader.bind(account: nil)
        try files.setAttributes([.posixPermissions: 0o400], ofItemAtPath: marker.path)
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        reader.setTracking(false)
        XCTAssertTrue(reader.storageUnavailable)
        XCTAssertTrue(reader.optOutPending)
        XCTAssertFalse(reader.progress.trackingEnabled)

        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: marker.path)
        reader.unbind()
        reader.bind(account: nil)
        XCTAssertTrue(reader.storageUnavailable)
        XCTAssertTrue(reader.optOutPending)
        XCTAssertFalse(reader.progress.trackingEnabled)
        reader.readerVisible(true)
        reader.interact()
        now.advance(30_000)
        reader.checkpoint()
        XCTAssertFalse(reader.progress.trackingEnabled)
        XCTAssertLessThanOrEqual(reader.progress.totalMillis, 15_000)

        reader.setTracking(false)
        XCTAssertFalse(reader.storageUnavailable)
        XCTAssertFalse(reader.optOutPending)
        let reopened = ReadingActivity(root: root) { now }
        reopened.bind(account: nil)
        XCTAssertFalse(reopened.storageUnavailable)
        XCTAssertFalse(reopened.progress.trackingEnabled)
        XCTAssertNil(reopened.progress.goal)
        XCTAssertEqual(reopened.progress.totalMillis, 15_000)
    }

    @MainActor
    func testFailedGuestResetQuarantinesActivityThroughAuthLossUntilResetRetry() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let ledger = root.appendingPathComponent("guest")
        let marker = ledger.appendingPathExtension("committed")
        defer {
            try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: marker.path)
            try? files.removeItem(at: root)
        }
        var now = ReadingMoment(wall: 0, uptime: 0, zone: .gmt)
        let reader = ReadingActivity(root: root) { now }
        reader.bind(account: nil)
        reader.setGoal(ReadingGoal(minutes: 5, weekdays: 127))
        reader.readerVisible(true)
        now.advance(15_000)
        reader.unbind()
        reader.bind(account: nil)
        XCTAssertEqual(reader.progress.totalMillis, 15_000)

        try files.setAttributes([.posixPermissions: 0o400], ofItemAtPath: marker.path)
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        XCTAssertFalse(reader.reset())
        XCTAssertTrue(reader.storageUnavailable)
        XCTAssertTrue(reader.resetPending)
        XCTAssertFalse(reader.optOutPending)
        XCTAssertFalse(reader.progress.trackingEnabled)
        reader.unbind()

        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: marker.path)
        reader.bind(account: nil)
        XCTAssertTrue(reader.storageUnavailable)
        XCTAssertTrue(reader.resetPending)
        XCTAssertFalse(reader.optOutPending)
        XCTAssertFalse(reader.progress.trackingEnabled)
        XCTAssertNil(reader.progress.goal)
        reader.setTracking(false)
        reader.setTracking(true)
        reader.setGoal(ReadingGoal(minutes: 10, weekdays: 127))
        reader.readerVisible(true)
        reader.interact()
        now.advance(30_000)
        reader.checkpoint()
        XCTAssertTrue(reader.storageUnavailable)
        XCTAssertTrue(reader.resetPending)
        XCTAssertFalse(reader.optOutPending)
        XCTAssertFalse(reader.progress.trackingEnabled)
        XCTAssertEqual(reader.progress.totalMillis, 0)
        XCTAssertEqual(try Data(contentsOf: marker), Data([1]))

        XCTAssertTrue(reader.reset())
        XCTAssertFalse(reader.storageUnavailable)
        XCTAssertFalse(reader.resetPending)
        XCTAssertFalse(files.fileExists(atPath: ledger.path))
        XCTAssertFalse(files.fileExists(atPath: marker.path))
        let reopened = ReadingActivity(root: root) { now }
        reopened.bind(account: nil)
        XCTAssertFalse(reopened.storageUnavailable)
        XCTAssertFalse(reopened.progress.trackingEnabled)
        XCTAssertNil(reopened.progress.goal)
        XCTAssertEqual(reopened.progress.totalMillis, 0)
    }

    func testDuplicateAndOverlappingDeviceTimeIsOrderIndependentAcrossLocalDayLabels() {
        let first = ReadingInterval(day: 19723, start: 0, end: 6)
        let second = ReadingInterval(day: 19724, start: 3, end: 9)
        let third = ReadingInterval(day: 19723, start: 5, end: 10)
        for order in [[first, second, third], [second, third, first], [third, first, second]] {
            var ledger = ReadingLedger()
            for span in order + order { ledger.include(span) }
            let progress = ledger.progress(on: 19723)
            XCTAssertEqual(progress.todayMillis, 10)
            XCTAssertEqual(progress.totalMillis, 10)
            XCTAssertEqual(progress.daysRead, 1)
        }
    }

    func testWeekStreakSkipsRestDaysKeepsYesterdayAndBreaksAfterMiss() throws {
        let persistedDailyGoal = """
            {"trackingEnabled":true,"goal":{"minutes":1,"weekdays":21},
            "goals":{"19723":{"minutes":1,"weekdays":21}},"intervals":[],"localOnlyMillis":{}}
            """
        var ledger = try JSONDecoder().decode(ReadingLedger.self, from: Data(persistedDailyGoal.utf8))
        ledger.include(ReadingInterval(day: 19723, start: 0, end: 60_000))
        ledger.changeGoal(ReadingGoal(minutes: 2, weekdays: 0b10101), on: 19725)
        XCTAssertEqual(ledger.progress(on: 19725).streak, 1)
        ledger.include(ReadingInterval(day: 19725, start: 200_000, end: 320_000))
        let friday = ledger.progress(on: 19727)
        XCTAssertEqual(friday.today, "2024-01-05")
        XCTAssertEqual(friday.weekGoalDays, 3)
        XCTAssertEqual(friday.weekCompletedDays, 2)
        XCTAssertEqual(friday.streak, 2)
        XCTAssertEqual(ledger.progress(on: 19728).streak, 0)
        let monday = ledger.progress(on: 19730)
        XCTAssertEqual(monday.weekMillis, 0)
        XCTAssertEqual(monday.weekCompletedDays, 0)
        XCTAssertEqual(monday.weekGoalDays, 3)
        XCTAssertEqual(monday.totalMillis, 180_000)
    }

    @MainActor
    func testLocalMidnightDSTClockAndZoneChangeCannotInventMinutes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var now = ReadingMoment(wall: 1_704_067_200_000 - 12_000, uptime: 0, zone: .gmt)
        let reader = ReadingActivity(root: root) { now }
        reader.bind(account: nil)
        reader.setTracking(true)
        reader.readerVisible(true)
        now.advance(25_000)
        reader.checkpoint()
        XCTAssertEqual(reader.progress.todayMillis, 13_000)
        XCTAssertEqual(reader.progress.totalMillis, 25_000)
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        now = ReadingMoment(wall: 1_710_053_995_000, uptime: 26_000, zone: zone)
        reader.checkpoint()
        now.advance(10_000)
        reader.checkpoint()
        XCTAssertEqual(reader.progress.todayMillis, 10_000)
        XCTAssertEqual(reader.progress.totalMillis, 36_000)
        now = ReadingMoment(wall: 1_704_067_200_000, uptime: 37_000, zone: .gmt)
        reader.checkpoint()
        XCTAssertEqual(reader.progress.todayMillis, 14_000)
        XCTAssertEqual(reader.progress.totalMillis, 37_000)
        reader.setTracking(false)
        let persisted = try Data(contentsOf: root.appendingPathComponent("guest"))
        XCTAssertFalse(try JSONDecoder().decode(ReadingLedger.self, from: persisted).trackingEnabled)
        now.advance(50_000)
        reader.checkpoint()
        XCTAssertEqual(reader.progress.totalMillis, 37_000)
        reader.reset()
    }

}

extension ReadingMoment {
    fileprivate mutating func advance(_ millis: Int64) {
        self = ReadingMoment(wall: wall + millis, uptime: uptime + millis, zone: zone)
    }
}
