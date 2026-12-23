import Foundation
import SystemKit
import Testing

@testable import KeepAwakeFeature

/// Pins when the Mac is kept awake and, above all, when that ends.
@MainActor @Suite struct KeepAwakeModelTests {
    // MARK: Time

    @Test func isOffAndWatchesNothingUntilTurnedOn() throws {
        let test = try Harness()
        #expect(!test.model.isOn)
        #expect(test.isIdle)
        test.clock.advance(by: .minutes(600))
        #expect(test.clock.runCount == 0)
        #expect(test.sleep.requests.isEmpty)
    }

    @Test(arguments: [
        (KeepAwakeDuration.thirtyMinutes, 30), (.oneHour, 60), (.twoHours, 120), (.fiveHours, 300),
    ])
    func endsWhenItsTimeRunsOut(duration: KeepAwakeDuration, minutes: Int) throws {
        let test = try Harness()
        test.model.turnOn(duration)
        #expect(test.sleep.heldKinds == [.system])
        #expect(test.model.timeLeft == .minutes(minutes))
        test.clock.advance(by: .minutes(minutes) - .seconds(1))
        #expect(test.model.isOn)
        #expect(test.model.timeLeft == .minutes(1))
        test.clock.advance(by: .seconds(1))
        #expect(!test.model.isOn)
        #expect(test.model.timeLeft == nil)
        #expect(test.model.notice == nil)
        #expect(test.isIdle)
    }

    /// It wakes up once a minute, for the time shown, and no more.
    @Test func updatesOnceAMinute() throws {
        let test = try Harness()
        test.model.turnOn(.thirtyMinutes)
        test.clock.advance(by: .seconds(59))
        #expect(test.model.timeLeft == .minutes(30))
        test.clock.advance(by: .seconds(1))
        #expect(test.model.timeLeft == .minutes(29))
        test.clock.advance(by: .minutes(9))
        #expect(test.model.timeLeft == .minutes(20))
        #expect(test.clock.runCount == 10)
        #expect(test.clock.pendingCount == 1)
    }

    @Test func untilTurnedOffNeverEndsByItselfAndNeedsNoTimer() throws {
        let test = try Harness()
        test.model.turnOn(.untilTurnedOff)
        #expect(test.model.timeLeft == nil)
        #expect(test.clock.pendingCount == 0)
        test.clock.advance(by: .minutes(60 * 24 * 30))
        #expect(test.model.isOn)
        test.model.turnOff()
        #expect(test.isIdle)
    }

    // MARK: Sleep

    /// The lid can still be closed. macOS reports waking before the overdue timer runs.
    @Test func aTimeThatRanOutDuringSleepEndsOnWaking() throws {
        let test = try Harness()
        test.model.turnOn(.oneHour)
        test.clock.sleep(for: .minutes(600))
        #expect(test.model.isOn)
        test.clock.wake()
        #expect(!test.model.isOn)
        #expect(test.isIdle)
    }

    /// The same when the overdue timer runs first.
    @Test func aTimeThatRanOutDuringSleepEndsWhenItsTimerRunsLate() throws {
        let test = try Harness()
        test.model.turnOn(.oneHour)
        test.clock.sleep(for: .minutes(600))
        test.clock.advance(by: .zero)
        #expect(!test.model.isOn)
        #expect(test.isIdle)
    }

    /// Time asleep counts, and waking shows what is left at once.
    @Test func aShorterSleepCountsTowardsTheTime() throws {
        let test = try Harness()
        test.model.turnOn(.oneHour)
        test.clock.sleep(for: .minutes(45))
        test.clock.wake()
        #expect(test.model.timeLeft == .minutes(15))
        #expect(test.clock.pendingCount == 1)
        test.clock.advance(by: .minutes(15))
        #expect(test.isIdle)
    }

    /// The shortcut, pressed before Gauge noticed the time ran out during sleep, turns it on.
    @Test func togglingAfterTheTimeRanOutDuringSleepTurnsItOn() throws {
        let test = try Harness()
        test.model.turnOn(.oneHour)
        test.clock.sleep(for: .minutes(90))
        test.model.toggle()
        #expect(test.model.duration == .untilTurnedOff)
        #expect(test.sleep.mostHeld == 1)
    }

    // MARK: Battery

    @Test func endsWhenTheBatteryReachesTheLimit() throws {
        let test = try Harness(battery: .inUse(22))
        test.model.turnOn(.untilTurnedOff)
        test.power.set(.inUse(21))
        #expect(test.model.isOn)
        test.power.set(.inUse(20))
        #expect(!test.model.isOn)
        #expect(test.model.notice == .stoppedForBattery(percent: 20))
        #expect(test.isIdle)
    }

    @Test func doesNotStartOnABatteryAlreadyBelowTheLimit() throws {
        let test = try Harness(battery: .inUse(15))
        test.model.turnOn(.oneHour)
        #expect(!test.model.isOn)
        #expect(test.model.notice == .batteryTooLow(percent: 15))
        #expect(test.sleep.requests.isEmpty)
        #expect(test.isIdle)
        // Plugged in, it starts, and what it said is gone.
        test.power.set(.pluggedIn(15))
        test.model.turnOn(.oneHour)
        #expect(test.model.isOn)
        #expect(test.model.notice == nil)
    }

    @Test func unpluggingBelowTheLimitEndsIt() throws {
        let test = try Harness(battery: .pluggedIn(15))
        test.model.turnOn(.fiveHours)
        #expect(test.model.isOn)
        test.power.set(.inUse(15))
        #expect(!test.model.isOn)
        #expect(test.model.notice == .stoppedForBattery(percent: 15))
        #expect(test.isIdle)
    }

    @Test func unpluggingAboveTheLimitDoesNotEndIt() throws {
        let test = try Harness(battery: .pluggedIn(60))
        test.model.turnOn(.fiveHours)
        test.power.set(.inUse(60))
        #expect(test.model.isOn)
        #expect(test.sleep.requests == [.system])
    }

    @Test func pluggedInTheLevelDoesNotMatter() throws {
        let test = try Harness(battery: .pluggedIn(25))
        test.model.turnOn(.untilTurnedOff)
        test.power.set(.pluggedIn(3))
        #expect(test.model.isOn)
    }

    @Test func neverMeansNoLimit() throws {
        let test = try Harness(battery: .inUse(2))
        test.preferences.batteryLimit = .never
        test.model.turnOn(.untilTurnedOff)
        test.power.set(.inUse(0))
        #expect(test.model.isOn)
    }

    @Test func aMacWithoutABatteryHasNoLimit() throws {
        let test = try Harness(battery: nil)
        #expect(!test.model.hasBattery)
        test.model.turnOn(.oneHour)
        #expect(test.model.isOn)
    }

    @Test func raisingTheLimitAboveTheLevelEndsItAtOnce() throws {
        let test = try Harness(battery: .inUse(25))
        test.model.turnOn(.oneHour)
        test.preferences.batteryLimit = .ten
        #expect(test.model.isOn)
        test.preferences.batteryLimit = .thirty
        #expect(!test.model.isOn)
        #expect(test.model.notice == .stoppedForBattery(percent: 25))
        #expect(test.isIdle)
    }

    /// The Mac slept on battery power, which drained: macOS may report it only later.
    @Test func wakingChecksTheBattery() throws {
        let test = try Harness(battery: .inUse(40))
        test.model.turnOn(.untilTurnedOff)
        test.power.drainSilently(to: .inUse(12))
        test.clock.wake()
        #expect(test.model.notice == .stoppedForBattery(percent: 12))
    }

    // MARK: One request

    @Test func choosingANewTimeRestartsItOnTheSameRequest() throws {
        let test = try Harness()
        test.model.turnOn(.thirtyMinutes)
        test.clock.advance(by: .minutes(20))
        test.model.turnOn(.twoHours)
        #expect(test.model.duration == .twoHours)
        #expect(test.model.timeLeft == .minutes(120))
        #expect(test.sleep.requests == [.system])
        // The first time's end passes without ending it.
        test.clock.advance(by: .minutes(119))
        #expect(test.model.isOn)
        #expect(test.clock.pendingCount == 1)
        #expect(test.power.observerCount == 1)
        test.clock.advance(by: .minutes(1))
        #expect(test.isIdle)
    }

    @Test func choosingUntilTurnedOffDropsTheEnd() throws {
        let test = try Harness()
        test.model.turnOn(.thirtyMinutes)
        test.model.turnOn(.untilTurnedOff)
        #expect(test.clock.pendingCount == 0)
        test.clock.advance(by: .minutes(60))
        #expect(test.model.isOn)
        #expect(test.sleep.requests == [.system])
    }

    @Test func keepingTheDisplayOnSwapsTheRequestAndNeverHoldsTwo() throws {
        let test = try Harness()
        test.model.turnOn(.oneHour)
        test.clock.advance(by: .minutes(10))
        test.preferences.keepsDisplayOn = true
        #expect(test.sleep.heldKinds == [.display])
        test.preferences.keepsDisplayOn = false
        #expect(test.sleep.heldKinds == [.system])
        #expect(test.sleep.requests == [.system, .display, .system])
        #expect(test.sleep.mostHeld == 1)
        // The time goes on as it was.
        #expect(test.model.timeLeft == .minutes(50))
    }

    @Test func changingOptionsWhileOffAsksForNothing() throws {
        let test = try Harness()
        test.preferences.keepsDisplayOn = true
        test.preferences.batteryLimit = .thirty
        #expect(test.sleep.requests.isEmpty)
        #expect(test.isIdle)
        test.model.turnOn(.oneHour)
        #expect(test.sleep.heldKinds == [.display])
    }

    @Test func aRefusedRequestLeavesItOffAndSaysSo() throws {
        let test = try Harness()
        test.sleep.refuses = true
        test.model.turnOn(.oneHour)
        #expect(!test.model.isOn)
        #expect(test.model.timeLeft == nil)
        #expect(test.model.notice == .refused)
        #expect(test.isIdle)
        test.sleep.refuses = false
        test.model.turnOn(.oneHour)
        #expect(test.model.isOn)
        #expect(test.model.notice == nil)
    }

    /// The first request was given up for the second, which macOS refused: it isn't on.
    @Test func aRequestRefusedWhileOnTurnsItOff() throws {
        let test = try Harness()
        test.model.turnOn(.oneHour)
        test.sleep.refuses = true
        test.preferences.keepsDisplayOn = true
        #expect(!test.model.isOn)
        #expect(test.model.notice == .refused)
        #expect(test.isIdle)
    }

    @Test func minutesAreRoundedUp() {
        #expect(KeepAwakeModel.minutes(roundingUp: .seconds(60)) == 1)
        #expect(KeepAwakeModel.minutes(roundingUp: .seconds(60) + .nanoseconds(1)) == 2)
        #expect(KeepAwakeModel.minutes(roundingUp: .milliseconds(1)) == 1)
    }
}
