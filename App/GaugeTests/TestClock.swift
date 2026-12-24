import Foundation
import GaugeCore
import GaugeTestSupport
import Testing

@testable import Gauge

/// A clock that only goes on when a test says so, however busy the Mac is.
@MainActor
final class TestClock {
    private var now: TimeInterval = 0
    /// Never in a run loop, so they fire from here only.
    private var timers: [(due: TimeInterval, timer: Timer)] = []
    private var timersMade = 0

    /// Lets `mac` go by this clock.
    func set(in mac: inout SettingsWindowSizer.Mac) {
        mac.now = { [unowned self] in now }
        mac.timer = { [unowned self] delay, work in
            let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated(work) }
            timers.append((now + delay, timer))
            timersMade += 1
            // One without a delay is due in the next turn, without any time going by.
            if delay <= 0 { MainRunLoop.perform { [weak self] in self?.fireWhatIsDue() } }
            return timer
        }
    }

    /// Goes on by `seconds`, and returns when what became due has happened.
    func advance(by seconds: TimeInterval) async {
        // What was put off to the run loop's next turn belongs to the time before.
        await runLoopTurn()
        now += seconds
        fireWhatIsDue()
        await runLoopTurn()
    }

    private func fireWhatIsDue() {
        let due = timers.filter { $0.due <= now }.map(\.timer)
        timers.removeAll { $0.due <= now }
        for timer in due where timer.isValid { timer.fire() }
    }

    /// Returns once a timer has been asked for, and then none for 25 turns of the main thread, which take
    /// longer on a busy Mac just as what asks for them does.
    func isLeftAlone() async throws {
        #expect(await waitUntil { timersMade > 0 })
        var (seen, turns) = (timersMade, 0)
        while turns < 25 {
            try await Task.sleep(for: .milliseconds(20))
            turns = timersMade == seen ? turns + 1 : 0
            seen = timersMade
        }
    }

    private func runLoopTurn() async {
        await withCheckedContinuation { done in MainRunLoop.perform { done.resume() } }
    }
}
