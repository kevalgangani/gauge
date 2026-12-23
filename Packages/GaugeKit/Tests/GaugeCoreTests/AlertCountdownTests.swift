import GaugeCore
import Testing

/// Pins when an alert is due: after 30 seconds past the limit, awake and without a gap, once,
/// and again only after a return to normal and 30 minutes.
@Suite struct AlertCountdownTests {
    private var countdown = AlertCountdown()
    private var now = AlertTime.now

    private mutating func wait(_ duration: Duration) {
        now.awake += duration
        now.total += duration
    }

    private mutating func sleep(_ duration: Duration) {
        now.total += duration
    }

    /// Feeds one reading a second for `seconds` and returns how many of them were due.
    private mutating func dueCount(past isPast: Bool, limit: Double = 0.9, seconds: Int) -> Int {
        var count = 0
        for _ in 0..<seconds {
            wait(.seconds(1))
            if countdown.update(isPast: isPast, limit: limit, at: now) { count += 1 }
        }
        return count
    }

    /// Stays past the limit until the first alert is due, and sends it.
    private mutating func sendFirst() {
        #expect(dueCount(past: true, seconds: 30) == 0)
        #expect(dueCount(past: true, seconds: 1) == 1)
        countdown.sent(at: now)
    }

    @Test mutating func isDueAfterThirtySecondsPastTheLimit() {
        var due: [Bool] = []
        // Still due after the first time, until it was sent.
        for step: Duration in [.zero, .milliseconds(29_999), .milliseconds(1), .seconds(1)] {
            wait(step)
            due.append(countdown.update(isPast: true, limit: 0.9, at: now))
        }
        #expect(due == [false, false, true, true])
    }

    @Test mutating func aReturnToNormalStartsOver() {
        #expect(dueCount(past: true, seconds: 29) == 0)
        #expect(dueCount(past: false, seconds: 1) == 0)
        #expect(dueCount(past: true, seconds: 30) == 0)
        #expect(dueCount(past: true, seconds: 1) == 1)
    }

    @Test mutating func isSentOnceHoweverLongItLasts() {
        sendFirst()
        #expect(dueCount(past: true, seconds: 2 * 60 * 60) == 0)
    }

    @Test mutating func repeatsOnlyThirtyMinutesAfterTheLast() {
        sendFirst()
        #expect(dueCount(past: false, seconds: 10) == 0)
        // Past again for all of the 30 minutes: due as they end, not 30 seconds in.
        #expect(dueCount(past: true, seconds: 30 * 60 - 11) == 0)
        #expect(dueCount(past: true, seconds: 1) == 1)
    }

    @Test mutating func aRepeatAlsoNeedsThirtySeconds() {
        sendFirst()
        #expect(dueCount(past: false, seconds: 60 * 60) == 0)
        #expect(dueCount(past: true, seconds: 30) == 0)
        #expect(dueCount(past: true, seconds: 1) == 1)
    }

    @Test mutating func sleepDoesNotCountTowardsTheThirtySeconds() {
        #expect(dueCount(past: true, seconds: 20) == 0)
        sleep(.seconds(8 * 60 * 60))
        #expect(dueCount(past: true, seconds: 10) == 0)
        #expect(dueCount(past: true, seconds: 1) == 1)
    }

    /// The 30 minutes are about how often the user is told, so sleep counts.
    @Test mutating func sleepCountsTowardsTheThirtyMinutes() {
        sendFirst()
        #expect(dueCount(past: false, seconds: 1) == 0)
        sleep(.seconds(30 * 60))
        #expect(dueCount(past: true, seconds: 31) == 1)
    }

    /// A gap restarts the 30 seconds and says nothing about a return to normal.
    @Test mutating func aGapRestartsTheTimeButIsNoReturn() {
        #expect(dueCount(past: true, seconds: 29) == 0)
        countdown.interrupt()
        #expect(dueCount(past: true, seconds: 30) == 0)
        #expect(dueCount(past: true, seconds: 1) == 1)
        countdown.sent(at: now)
        countdown.interrupt()
        #expect(dueCount(past: true, seconds: 60 * 60) == 0)
    }

    @Test mutating func aMovedLimitRestartsTheTime() {
        #expect(dueCount(past: true, limit: 0.9, seconds: 29) == 0)
        #expect(dueCount(past: true, limit: 0.85, seconds: 30) == 0)
        #expect(dueCount(past: true, limit: 0.85, seconds: 1) == 1)
        countdown.sent(at: now)
        // Still past the new limit all along: no second alert for it.
        #expect(dueCount(past: true, limit: 0.8, seconds: 60 * 60) == 0)
    }

    /// Turning an alert off and on lets it be sent again, but not within the 30 minutes.
    @Test mutating func startingOverKeepsTheRepeatLimit() {
        sendFirst()
        countdown.reset()
        #expect(dueCount(past: true, seconds: 30 * 60 - 1) == 0)
        #expect(dueCount(past: true, seconds: 1) == 1)
    }

    /// One macOS refused doesn't count as sent: it comes due again 30 seconds later.
    @Test mutating func aFailedAlertIsTriedAgain() {
        sendFirst()
        countdown.sendFailed()
        #expect(dueCount(past: true, seconds: 30) == 0)
        #expect(dueCount(past: true, seconds: 1) == 1)
        countdown.sent(at: now)
        #expect(dueCount(past: false, seconds: 30 * 60) == 0)
        #expect(dueCount(past: true, seconds: 31) == 1)
        // A repeat that failed leaves the time of the one before it.
        countdown.sent(at: now)
        countdown.sendFailed()
        #expect(dueCount(past: true, seconds: 31) == 1)
    }

    @Test mutating func sleepIsToldFromWaiting() {
        let start = now
        wait(.seconds(60))
        #expect(!now.sleptSince(start))
        sleep(.seconds(1))
        #expect(now.sleptSince(start))
    }
}
