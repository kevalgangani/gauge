import AppKit
import Testing

@testable import ClockFeature

/// A clock the test moves by hand, keeping the one timer the ticker asks for.
@MainActor
private final class FakeClock: ClockScheduling {
    final class Scheduled: ClockTimer {
        let date: Date
        let tolerance: TimeInterval
        let action: @MainActor () -> Void
        var isCancelled = false

        init(date: Date, tolerance: TimeInterval, action: @escaping @MainActor () -> Void) {
            self.date = date
            self.tolerance = tolerance
            self.action = action
        }

        func cancel() { isCancelled = true }
    }

    var now: Date
    private(set) var timers: [Scheduled] = []
    var pending: [Scheduled] { timers.filter { !$0.isCancelled } }

    init(now: Date) { self.now = now }

    func schedule(at date: Date, tolerance: TimeInterval, _ action: @escaping @MainActor () -> Void) -> any ClockTimer {
        let timer = Scheduled(date: date, tolerance: tolerance, action: action)
        timers.append(timer)
        return timer
    }

    /// Moves to the pending timer's time, `early` seconds short of it, and fires it.
    func fire(early: TimeInterval = 0) throws {
        let timer = try #require(pending.first)
        now = timer.date - early
        timer.cancel()
        timer.action()
    }
}

@Suite @MainActor struct ClockTickerTests {
    private let notifications = NotificationCenter()
    private let workspace = NotificationCenter()

    /// 9:41:12 on 23 December 2026, UTC.
    private func start() throws -> Date {
        try ClockFixtures.date(2026, 12, 23, 9, 41, 12, in: try ClockFixtures.zone("GMT"))
    }

    private func time(_ hour: Int, _ minute: Int, _ second: Int = 0) throws -> Date {
        try ClockFixtures.date(2026, 12, 23, hour, minute, second, in: try ClockFixtures.zone("GMT"))
    }

    private func ticker(_ clock: FakeClock) -> ClockTicker {
        ClockTicker(clock: clock, notificationCenter: notifications, workspaceCenter: workspace)
    }

    @Test func theNextFireIsTheNextWholeMinuteOrSecond() throws {
        #expect(ClockTicker.nextFire(after: try start(), showsSeconds: false) == (try time(9, 42)))
        #expect(ClockTicker.nextFire(after: try time(9, 42), showsSeconds: false) == (try time(9, 43)))
        #expect(ClockTicker.nextFire(after: try start() + 0.4, showsSeconds: true) == (try time(9, 41, 13)))
    }

    @Test func startingTicksAtOnceAndThenOnEachMinute() throws {
        let clock = FakeClock(now: try start())
        let ticker = ticker(clock)
        var ticks: [Date] = []
        ticker.start { ticks.append($0) }
        #expect(ticks == [try start()])
        #expect(clock.pending.map(\.date) == [try time(9, 42)])
        #expect(clock.pending.map(\.tolerance) == [0.5])
        try clock.fire()
        #expect(ticks.last == (try time(9, 42)))
        #expect(clock.pending.map(\.date) == [try time(9, 43)])
    }

    @Test func aTimerThatFiresAHairEarlyShowsTheMinuteItWasFor() throws {
        let clock = FakeClock(now: try start())
        let ticker = ticker(clock)
        var ticks: [Date] = []
        ticker.start { ticks.append($0) }
        try clock.fire(early: 0.002)
        #expect(ticks.last == (try time(9, 42)))
        #expect(clock.pending.map(\.date) == [try time(9, 43)])
    }

    @Test func secondsTickOnlyWhileTheyShow() throws {
        let clock = FakeClock(now: try start())
        let ticker = ticker(clock)
        ticker.start { _ in }
        ticker.showsSeconds = true
        #expect(clock.pending.map(\.date) == [try time(9, 41, 13)])
        #expect(clock.pending.map(\.tolerance) == [0.05])
        ticker.showsSeconds = false
        #expect(clock.pending.map(\.date) == [try time(9, 42)])
    }

    @Test func wakingAndChangingTheClockOrTimeZoneTickAgain() throws {
        let clock = FakeClock(now: try start())
        let ticker = ticker(clock)
        var ticks: [Date] = []
        ticker.start { ticks.append($0) }
        func expectTick(at now: Date, after name: Notification.Name, on center: NotificationCenter) {
            clock.now = now
            center.post(name: name, object: nil)
            #expect(ticks.last == now)
            #expect(clock.pending.map(\.date) == [ClockTicker.nextFire(after: now, showsSeconds: false)])
        }
        expectTick(at: try time(11, 5, 30), after: NSWorkspace.didWakeNotification, on: workspace)
        expectTick(at: try time(8, 0, 1), after: .NSSystemClockDidChange, on: notifications)
        expectTick(at: try time(8, 0, 2), after: .NSSystemTimeZoneDidChange, on: notifications)
        #expect(ticks.count == 4)
    }

    @Test func stoppingCancelsTheTimerAndStopsListening() throws {
        let clock = FakeClock(now: try start())
        let ticker = ticker(clock)
        var ticks = 0
        ticker.start { _ in ticks += 1 }
        ticker.stop()
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        notifications.post(name: .NSSystemClockDidChange, object: nil)
        ticker.showsSeconds = true
        #expect(ticks == 1)
        #expect(clock.pending.isEmpty)
    }

    @Test func startingAgainLeavesOneTimerAndOneListener() throws {
        let clock = FakeClock(now: try start())
        let ticker = ticker(clock)
        var ticks = 0
        ticker.start { _ in ticks += 1 }
        ticker.start { _ in ticks += 1 }
        #expect(clock.pending.count == 1)
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        #expect(ticks == 3)
    }
}
