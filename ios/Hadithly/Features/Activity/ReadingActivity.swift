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

@MainActor
@Observable
final class ReadingActivity {
    private(set) var progress: ReadingProgress
    private(set) var storageUnavailable = false
    @ObservationIgnored private var ledger = ReadingLedger()
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var lastSample: ReadingMoment?
    @ObservationIgnored private var idleAt: Int64 = 0
    @ObservationIgnored private var generation = 0
    private(set) var isBound = false
    @ObservationIgnored private var account: String?
    @ObservationIgnored private var file: URL
    @ObservationIgnored private var pendingOptOuts: [URL: ReadingLedger] = [:]
    private var pendingResets: Set<URL> = []
    var optOutPending: Bool { isBound && pendingOptOuts[file] != nil }
    var resetPending: Bool { isBound && pendingResets.contains(file) }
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
        readerVisible(false)
        generation += 1
        account = nil
        isBound = false
        ledger = ReadingLedger()
        storageUnavailable = false
        refresh(now())
    }

    func bind(account: String?) {
        guard account?.isEmpty != true else {
            unbind()
            return
        }
        guard !isBound || self.account != account || storageUnavailable else { return }
        readerVisible(false)
        generation += 1
        isBound = true
        self.account = account
        file = root.appendingPathComponent(account.map { Self.key($0) } ?? "guest")
        load()
    }

    func setTracking(_ enabled: Bool) {
        guard isBound, !resetPending else { return }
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
        generation += 1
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
        progress = ledger.progress(on: stamp.day(at: stamp.wall))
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
