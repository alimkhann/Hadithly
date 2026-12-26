import CryptoKit
import Foundation
import Observation

struct ReadingMoment {
    let wall: Int64
    let uptime: Int64
    let zone: TimeZone

    static func current() -> ReadingMoment {
        ReadingMoment(
            wall: Int64(Date.now.timeIntervalSince1970 * 1000),
            uptime: Int64(ProcessInfo.processInfo.systemUptime * 1000), zone: .current)
    }

    func day(at instant: Int64) -> Int {
        let date = Date(timeIntervalSince1970: Double(instant) / 1000)
        let offset = Int64(zone.secondsFromGMT(for: date)) * 1000
        return Int(floor(Double(instant + offset) / 86_400_000))
    }

    func record(_ elapsed: Int64, clockChanged: Bool, into ledger: inout ReadingLedger) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var start = wall
        while start < wall + elapsed {
            let date = Date(timeIntervalSince1970: Double(start) / 1000)
            guard let end = calendar.dateInterval(of: .day, for: date)?.end else { return }
            let limit = min(wall + elapsed, Int64((end.timeIntervalSince1970 * 1000).rounded()))
            guard limit > start else { return }
            ledger.recordMeasured(
                ReadingInterval(day: day(at: start), start: start, end: limit), clockChanged: clockChanged)
            start = limit
        }
    }
}

enum ReadingActivityScope: Equatable {
    case guest
    case localAccount(LibrarySyncSession)

    var storageAccount: String? {
        switch self {
        case .guest: nil
        case .localAccount(let session): Self.accountStorageKey(session.subject)
        }
    }

    static func accountStorageKey(_ subject: String) -> String { "local:\(subject)" }

    /// Release and debug use the same local account policy. Unknown, pending
    /// or inconsistent authentication is never treated as a guest.
    static func verified(
        loaded: Bool, privateFixture: Bool, activeSession: LibrarySyncSession?,
        publishedSessionID: String?, publishedUserSubject: String?
    ) -> Self? {
        guard loaded, !privateFixture else { return nil }
        if activeSession == nil, publishedSessionID == nil, publishedUserSubject == nil { return .guest }
        guard let activeSession, !activeSession.id.isEmpty, !activeSession.subject.isEmpty,
            publishedSessionID == activeSession.id, publishedUserSubject == activeSession.subject
        else { return nil }
        return .localAccount(activeSession)
    }
}

enum ReadingTrendEntitlement {
    static func permits(confirmed: Bool, bound: ReadingActivityScope?, current: ReadingActivityScope?) -> Bool {
        guard confirmed, let current, case .localAccount = current else { return false }
        return bound == current
    }
    #if DEBUG
    /// Local preview changes visibility only. It never grants a store
    /// entitlement, performs a purchase, or exposes another owner's ledger.
    static func permitsPreview(
        plan: DebugPlan, localPreview: Bool, confirmed: Bool,
        bound: ReadingActivityScope?, current: ReadingActivityScope?
    ) -> Bool {
        guard localPreview, plan != .account else {
            return permits(confirmed: confirmed, bound: bound, current: current)
        }
        guard let current, bound == current else { return false }
        return plan == .pro || plan == .trial
    }
    #endif
}

@MainActor
@Observable
final class ReadingActivity {
    private(set) var progress: ReadingProgress
    private(set) var storageUnavailable = false
    @ObservationIgnored private var ledger = ReadingLedger()
    @ObservationIgnored private var habitCache: (day: Int, zone: String, minute: Int?)?
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var lastSample: ReadingMoment?
    @ObservationIgnored private var idleAt: Int64 = 0
    @ObservationIgnored private var generation = 0
    private(set) var isBound = false
    private(set) var boundScope: ReadingActivityScope?
    private(set) var bindingRevision = 0
    @ObservationIgnored private var account: String?
    @ObservationIgnored private var file: URL
    @ObservationIgnored private var pendingOptOuts: [URL: ReadingLedger] = [:]
    private var pendingResets: Set<URL> = []
    var optOutPending: Bool { isBound && pendingOptOuts[file] != nil }
    var resetPending: Bool { isBound && pendingResets.contains(file) }
    @ObservationIgnored var invalidateWidgetSnapshot: (() -> Void)?
    private let now: () -> ReadingMoment
    private let root: URL
    private static let storage = DispatchQueue(label: "app.hadithly.private-reading", qos: .utility)
    #if os(iOS)
    private nonisolated static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtection]
    #else
    private nonisolated static let writeOptions: Data.WritingOptions = .atomic
    #endif

    init(
        root: URL = .applicationSupportDirectory.appendingPathComponent("ReadingActivity"),
        now: @escaping () -> ReadingMoment = ReadingMoment.current
    ) {
        self.now = now
        self.root = root
        file = root.appendingPathComponent("guest")
        let moment = now()
        progress = ReadingLedger().progress(on: moment.day(at: moment.wall))
    }

    func unbind() {
        invalidateWidgetSnapshot?()
        readerVisible(false)
        generation += 1
        bindingRevision += 1
        boundScope = nil
        account = nil
        isBound = false
        ledger = ReadingLedger()
        storageUnavailable = false
        refresh(now())
    }

    func bind(scope: ReadingActivityScope) {
        if boundScope != scope, isBound { unbind() }
        bind(account: scope.storageAccount)
        if isBound { boundScope = scope }
    }

    func isBound(to scope: ReadingActivityScope) -> Bool {
        isBound && boundScope == scope
    }

    func bind(account: String?) {
        guard account?.isEmpty != true else {
            unbind()
            return
        }
        guard !isBound || self.account != account || storageUnavailable else { return }
        readerVisible(false)
        generation += 1
        bindingRevision += 1
        boundScope = nil
        isBound = true
        self.account = account
        file = root.appendingPathComponent(account.map { Self.key($0) } ?? "guest")
        load()
    }

    func setTracking(_ enabled: Bool) {
        guard isBound, !resetPending else { return }
        if !enabled { invalidateWidgetSnapshot?() }
        let stamp = now()
        if let pendingOptOut = pendingOptOuts[file] {
            guard !enabled else { return }
            ledger = pendingOptOut
            persist(stamp, change: .consent)
            return
        }
        guard enabled != ledger.trackingEnabled, !storageUnavailable || !enabled else { return }
        sample(stamp)
        ledger.trackingEnabled = enabled
        if !enabled { ledger.changeGoal(nil, on: stamp.day(at: stamp.wall)) }
        restart(stamp)
        persist(stamp, change: .consent)
    }

    func setGoal(_ goal: ReadingGoal?) {
        guard isBound, !storageUnavailable else { return }
        let stamp = now()
        sample(stamp)
        let wasTracking = ledger.trackingEnabled
        guard wasTracking || goal?.isValid == true else { return }
        ledger.changeGoal(goal, on: stamp.day(at: stamp.wall))
        if !wasTracking { restart(stamp) }
        persist(stamp, change: wasTracking ? .goal : .consent)
    }

    /// Apply an explicitly chosen onboarding goal only to the same identity
    /// which accepted it. A missing/deleting scope and invalid plan are no-ops.
    @discardableResult
    func commitOnboardingGoal(
        _ goal: ReadingGoal, audience: AutomaticTranslationAudience, verifiedScope: ReadingActivityScope?
    ) -> Bool {
        guard goal.isValid, let verifiedScope else { return false }
        switch audience {
        case .guest: guard verifiedScope == .guest else { return false }
        case .account(let expected): guard verifiedScope == .localAccount(expected) else { return false }
        }
        bind(scope: verifiedScope)
        guard !storageUnavailable else { return false }
        if progress.goal != goal || !progress.trackingEnabled { setGoal(goal) }
        return !storageUnavailable && progress.goal == goal && progress.trackingEnabled
    }

    func readerVisible(_ isVisible: Bool) {
        guard isBound, visible != isVisible else { return }
        if !isVisible { checkpoint() }
        visible = isVisible
        restart(now())
    }

    func interact() {
        guard visible, ledger.trackingEnabled, !storageUnavailable else { return }
        let stamp = now()
        if lastSample == nil || stamp.uptime >= idleAt {
            if sample(stamp) { persist(stamp) }
            restart(stamp)
        } else {
            idleAt = stamp.uptime + 90_000
        }
    }

    func widgetSnapshot(scope: ReadingActivityScope, locale: String) -> WidgetReadingSnapshot? {
        guard isBound(to: scope), !storageUnavailable, !resetPending, !optOutPending, progress.trackingEnabled else {
            return nil
        }
        let stamp = now()
        let day = stamp.day(at: stamp.wall)
        let month = WidgetReadingSnapshot.monthIndex(day)
        guard let history = ledger.calendarMonth(month, today: day) else { return nil }
        let weekStart = WidgetReadingSnapshot.weekStart(day)
        let previousWeekDays =
            WidgetReadingSnapshot.monthIndex(weekStart) != month
            ? ledger.calendarMonth(month - 1, today: day)?.days.filter { $0.epochDay >= weekStart } ?? [] : []
        return WidgetReadingSnapshot(
            locale: locale, today: day, month: month,
            goalMinutes: progress.goal?.minutes ?? 0, weekdays: progress.goal?.weekdays ?? 0,
            days: (previousWeekDays + history.days).map {
                .init(
                    epochDay: $0.epochDay, minutes: Int(max(0, $0.millis) / 60_000),
                    didRead: $0.millis > 0, targetMinutes: $0.targetMinutes, completed: $0.completed)
            })
    }

    func calendarMonth(_ index: Int, scope: ReadingActivityScope, revision: Int) -> ReadingCalendarMonth? {
        guard isBound(to: scope), bindingRevision == revision, !storageUnavailable else { return nil }
        let stamp = now()
        return ledger.calendarMonth(index, today: stamp.day(at: stamp.wall))
    }

    func checkpoint() {
        let stamp = now()
        if sample(stamp) {
            persist(stamp)
        } else if progress.today != ReadingDay.identifier(stamp.day(at: stamp.wall)) {
            refresh(stamp)
        }
    }

    @discardableResult
    func reset() -> Bool {
        guard isBound else { return false }
        invalidateWidgetSnapshot?()
        generation += 1
        bindingRevision += 1
        lastSample = nil
        let erased = erase(file)
        pendingOptOuts.removeValue(forKey: file)
        if erased {
            pendingResets.remove(file)
        } else {
            pendingResets.insert(file)
        }
        storageUnavailable = !erased
        ledger = ReadingLedger()
        refresh(now())
        return !storageUnavailable
    }

    @discardableResult
    func delete(account: String) -> Bool {
        guard !account.isEmpty else { return false }
        if isBound && self.account == account {
            return reset()
        }
        let destination = root.appendingPathComponent(Self.key(account))
        guard erase(destination) else { return false }
        pendingOptOuts.removeValue(forKey: destination)
        pendingResets.remove(destination)
        return true
    }

    private nonisolated static func invalidate(_ destination: URL) throws {
        let marker = destination.appendingPathExtension("committed")
        do { try FileManager.default.removeItem(at: marker) } catch CocoaError.fileNoSuchFile { return } catch {
            try Data().write(to: marker)
        }
    }

    private func erase(_ destination: URL) -> Bool {
        Self.storage.sync {
            do {
                try Self.invalidate(destination)
                do { try FileManager.default.removeItem(at: destination) } catch CocoaError.fileNoSuchFile {
                    return true
                }
                return true
            } catch { return false }
        }
    }

    private func restart(_ stamp: ReadingMoment) {
        lastSample = visible && ledger.trackingEnabled && !storageUnavailable ? stamp : nil
        idleAt = stamp.uptime + 90_000
    }

    @discardableResult
    private func sample(_ stamp: ReadingMoment) -> Bool {
        guard let previous = lastSample else { return false }
        let elapsed = min(idleAt, stamp.uptime) - previous.uptime
        let expected = previous.wall + (stamp.uptime - previous.uptime)
        let clockChanged = abs(stamp.wall - expected) >= 1000
        if elapsed > 0 { previous.record(elapsed, clockChanged: clockChanged, into: &ledger) }
        let anchor = clockChanged ? stamp.wall : expected
        lastSample =
            stamp.uptime >= idleAt || elapsed < 0
            ? nil : ReadingMoment(wall: anchor, uptime: stamp.uptime, zone: stamp.zone)
        return elapsed > 0
    }

    private static func key(_ account: String) -> String {
        SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func load() {
        habitCache = nil
        if resetPending || optOutPending {
            ledger = ReadingLedger()
            storageUnavailable = true
            refresh(now())
            return
        }
        do {
            ledger = try Self.storage.sync {
                let data: Data
                do { data = try Data(contentsOf: file) } catch CocoaError.fileReadNoSuchFile { return ReadingLedger() }
                guard try Data(contentsOf: file.appendingPathExtension("committed")) == Data([1])
                else { throw CocoaError(.fileReadCorruptFile) }
                return try JSONDecoder().decode(ReadingLedger.self, from: data)
            }
            storageUnavailable = false
        } catch {
            ledger = ReadingLedger()
            storageUnavailable = true
        }
        refresh(now())
    }

    private func refresh(_ stamp: ReadingMoment) {
        let day = stamp.day(at: stamp.wall)
        var next = ledger.progress(on: day)
        if next.trackingEnabled, next.goal?.isValid == true {
            if let cached = habitCache, cached.day == day, cached.zone == stamp.zone.identifier {
                next.smartReminderMinute = cached.minute
            } else {
                let minute = ledger.habitualReminderMinute(today: day, zone: stamp.zone)
                habitCache = (day, stamp.zone.identifier, minute)
                next.smartReminderMinute = minute
            }
        } else {
            habitCache = nil
        }
        progress = next
    }

    private enum Change: Sendable { case checkpoint, goal, consent }

    private func persist(_ stamp: ReadingMoment, change: Change = .checkpoint) {
        let destination = file
        let snapshot = ledger
        let revoking = change == .consent && !snapshot.trackingEnabled
        generation += 1
        let revision = generation
        let write: @Sendable () throws -> Void = {
            if change == .consent {
                if revoking { try Self.invalidate(destination) }
                var directory = destination.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var flags = URLResourceValues()
                flags.isExcludedFromBackup = true
                try directory.setResourceValues(flags)
            }
            try JSONEncoder().encode(snapshot).write(to: destination, options: Self.writeOptions)
            if change == .consent {
                try Data([1]).write(
                    to: destination.appendingPathExtension("committed"), options: Self.writeOptions)
            }
        }
        if change != .checkpoint {
            do {
                try Self.storage.sync(execute: write)
                if revoking { pendingOptOuts.removeValue(forKey: destination) }
                storageUnavailable = false
            } catch {
                if revoking { pendingOptOuts[destination] = snapshot }
                lastSample = nil
                if change == .goal {
                    load()
                } else {
                    ledger = ReadingLedger()
                }
                storageUnavailable = true
            }
            refresh(stamp)
            return
        }
        refresh(stamp)
        Self.storage.async { [weak self] in
            do { try write() } catch {
                Task { @MainActor [weak self] in
                    guard let self, self.generation == revision else { return }
                    self.lastSample = nil
                    self.storageUnavailable = true
                }
            }
        }
    }
}
