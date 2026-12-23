import Foundation
import GaugeCore
import SystemKit
import Testing

@testable import KeepAwakeFeature

/// Stops a fake's work or observation.
@MainActor private struct FakeTask: KeepAwakeTask {
    let onCancel: @MainActor () -> Void
    func cancel() { onCancel() }
}

/// A clock whose time moves only when the test says so, awake or asleep.
@MainActor final class FakeClock: KeepAwakeClock {
    private(set) var now: ContinuousClock.Instant
    /// One reading with ``now``: two would start the wall clock a moment before 9:23, shown as 9:22.
    private let start: ContinuousClock.Instant
    /// The wall clock: 9:23 on 1 January 1970 (UTC) when made, moving with ``now``.
    var date: Date { Date(timeIntervalSince1970: (9 * 60 + 23) * 60) + (now - start) / .seconds(1) + dateOffset }
    /// How far the wall clock has been set forward; ``now`` doesn't move with it.
    var dateOffset: TimeInterval = 0

    init() {
        start = ContinuousClock.now
        now = start
    }
    private var due: [Int: (at: ContinuousClock.Instant, action: @MainActor () -> Void)] = [:]
    private var wakeActions: [Int: @MainActor () -> Void] = [:]
    private var lastID = 0
    /// How many pieces of work came due and ran.
    private(set) var runCount = 0

    /// How many pieces of work wait to run, and how many observe waking.
    var pendingCount: Int { due.count }
    var wakeObserverCount: Int { wakeActions.count }

    func schedule(at instant: ContinuousClock.Instant, _ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask {
        lastID += 1
        let id = lastID
        due[id] = (instant, action)
        return FakeTask { [weak self] in self?.due[id] = nil }
    }

    func onWake(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask {
        lastID += 1
        let id = lastID
        wakeActions[id] = action
        return FakeTask { [weak self] in self?.wakeActions[id] = nil }
    }

    /// Moves the time on by `duration` with the Mac awake, running what comes due on the way.
    func advance(by duration: Duration) {
        let target = now + duration
        while let next = due.filter({ $0.value.at <= target }).min(by: { $0.value.at < $1.value.at }) {
            now = max(now, next.value.at)
            run(next.key)
        }
        now = target
    }

    /// Moves the time on by `duration` with the Mac asleep: nothing runs.
    func sleep(for duration: Duration) {
        now += duration
    }

    /// Tells that the Mac woke, before any overdue work runs.
    func wake() {
        for action in wakeActions.values { action() }
    }

    private func run(_ id: Int) {
        runCount += 1
        due.removeValue(forKey: id)?.action()
    }
}

/// Counts the requests held instead of keeping the Mac awake.
@MainActor final class FakeSleepPreventer: SleepPreventing {
    struct Refused: Error {}

    private struct Held: SleepPrevention {
        let onRelease: @MainActor () -> Void
        func release() { onRelease() }
    }

    /// Whether every request is refused.
    var refuses = false
    /// What is held now, and the most ever held at once.
    private(set) var held: [Int: PowerAssertionKind] = [:]
    private(set) var mostHeld = 0
    /// Every request made, in order.
    private(set) var requests: [PowerAssertionKind] = []

    var heldKinds: [PowerAssertionKind] { Array(held.values) }

    func prevent(_ kind: PowerAssertionKind) throws -> any SleepPrevention {
        if refuses { throw Refused() }
        requests.append(kind)
        let id = requests.count
        held[id] = kind
        mostHeld = max(mostHeld, held.count)
        return Held { [weak self] in self?.held[id] = nil }
    }
}

/// A battery the test charges, drains, plugs in and unplugs.
@MainActor final class FakePower: KeepAwakePower {
    private var level: KeepAwakeBattery?
    private var actions: [Int: @MainActor () -> Void] = [:]
    private var lastID = 0
    private(set) var readCount = 0

    /// How many observe the power source.
    var observerCount: Int { actions.count }

    init(_ level: KeepAwakeBattery?) {
        self.level = level
    }

    func battery() -> KeepAwakeBattery? {
        readCount += 1
        return level
    }

    func onChange(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask {
        lastID += 1
        let id = lastID
        actions[id] = action
        return FakeTask { [weak self] in self?.actions[id] = nil }
    }

    /// Changes the battery without a report.
    func drainSilently(to level: KeepAwakeBattery) {
        self.level = level
    }

    /// Changes the battery and reports it, as macOS does.
    func set(_ level: KeepAwakeBattery?) {
        self.level = level
        for action in actions.values { action() }
    }
}

/// Empty defaults. Every test shares one stable suite, as a new one each leaves a file in
/// ~/Library/Preferences; they run on the main actor without pausing, so never at the same time.
@MainActor func emptyDefaults() throws -> UserDefaults {
    let name = "test.gauge.KeepAwake"
    let defaults = try #require(UserDefaults(suiteName: name))
    defaults.removePersistentDomain(forName: name)
    return defaults
}

/// A Keep Awake module on fakes, with its item shown, and options of its own.
@MainActor final class Harness {
    let clock = FakeClock()
    let sleep = FakeSleepPreventer()
    let power: FakePower
    let preferences: KeepAwakePreferences
    let notifications = NotificationCenter()
    let monitor: KeepAwakeMonitor
    let sampler = Sampler(interval: .seconds(60))
    var model: KeepAwakeModel { monitor.model }

    init(battery: KeepAwakeBattery? = .pluggedIn(80), isStarted: Bool = true) throws {
        power = FakePower(battery)
        preferences = KeepAwakePreferences(defaults: try emptyDefaults())
        monitor = KeepAwakeMonitor(
            preferences: preferences, sleep: sleep, power: power, clock: clock, notificationCenter: notifications)
        if isStarted { monitor.start(sampler: sampler) }
    }

    /// Whether nothing is held, watched or scheduled.
    var isIdle: Bool {
        sleep.held.isEmpty && clock.pendingCount == 0 && clock.wakeObserverCount == 0 && power.observerCount == 0
    }
}

extension KeepAwakeBattery {
    static func pluggedIn(_ percent: Int) -> KeepAwakeBattery { KeepAwakeBattery(percent: percent, isInUse: false) }
    static func inUse(_ percent: Int) -> KeepAwakeBattery { KeepAwakeBattery(percent: percent, isInUse: true) }
}

extension Duration {
    static func minutes(_ count: Int) -> Duration { .seconds(count * 60) }
}
