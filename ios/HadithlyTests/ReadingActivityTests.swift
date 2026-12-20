import Foundation
import XCTest

@testable import Hadithly

final class ReadingActivityTests: XCTestCase {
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
