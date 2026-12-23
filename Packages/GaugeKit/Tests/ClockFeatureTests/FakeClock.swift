import Foundation
import Testing

@testable import ClockFeature

/// A clock the test moves by hand, keeping the one timer the ticker asks for.
@MainActor
final class FakeClock: ClockScheduling {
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
