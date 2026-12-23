import Foundation
import GaugeCore
import SystemKit
import Testing

@testable import KeepAwakeFeature

/// Pins the saved options, the words and times, and the real clock.
@MainActor @Suite struct KeepAwakeSupportTests {
    // MARK: Options

    @Test func optionsStartAtTheirDefaultsAndAreSaved() throws {
        let defaults = try emptyDefaults()
        let preferences = KeepAwakePreferences(defaults: defaults)
        #expect(!preferences.keepsDisplayOn)
        #expect(preferences.batteryLimit == .twenty)
        preferences.keepsDisplayOn = true
        preferences.batteryLimit = .never
        #expect(defaults.bool(forKey: "keepAwake.keepsDisplayOn"))
        #expect(defaults.object(forKey: "keepAwake.batteryLimit") as? Int == 0)
        let reloaded = KeepAwakePreferences(defaults: defaults)
        #expect(reloaded.keepsDisplayOn)
        #expect(reloaded.batteryLimit == .never)
    }

    @Test func anUnknownLimitReadsAsTheDefault() throws {
        let defaults = try emptyDefaults()
        defaults.set(55, forKey: "keepAwake.batteryLimit")
        #expect(KeepAwakePreferences(defaults: defaults).batteryLimit == .twenty)
    }

    @Test func savedLimitsNeverChange() {
        #expect(KeepAwakeBatteryLimit.allCases.map(\.rawValue) == [10, 20, 30, 0])
    }

    // MARK: Battery

    @Test func theBatteryIsReadFromThePowerSource() throws {
        let status = PowerSourceStatus(
            currentCapacity: 401, maxCapacity: 1000, isOnACPower: false, isCharging: false, isCharged: false,
            minutesToEmpty: nil, minutesToFull: nil, healthCondition: nil)
        #expect(KeepAwakeBattery(status) == .inUse(40))
        let unknown = PowerSourceStatus(
            currentCapacity: 0, maxCapacity: 0, isOnACPower: false, isCharging: false, isCharged: false,
            minutesToEmpty: nil, minutesToFull: nil, healthCondition: nil)
        #expect(KeepAwakeBattery(unknown) == nil)
    }

    // MARK: Words and times

    @Test func timesReadAsHoursAndMinutes() {
        let english = Locale(identifier: "en_US")
        #expect(KeepAwakeText.time(.minutes(300), locale: english) == "5:00")
        #expect(KeepAwakeText.time(.minutes(65), locale: english) == "1:05")
        #expect(KeepAwakeText.time(.minutes(1), locale: english) == "0:01")
        #expect(KeepAwakeText.spokenTime(.minutes(65), locale: english) == "1 hour, 5 minutes left")
    }

    /// A time left isn't a time of day: a zone half an hour off doesn't shift it.
    @Test func theTimeZoneDoesNotShiftTheTimeLeft() throws {
        let zone = NSTimeZone.default
        defer { NSTimeZone.default = zone }
        for name in ["Asia/Kolkata", "Pacific/Chatham", "America/Los_Angeles"] {
            NSTimeZone.default = try #require(TimeZone(identifier: name))
            #expect(KeepAwakeText.time(.minutes(90), locale: Locale(identifier: "en_US")) == "1:30")
        }
    }

    @Test func noticesNameTheLevel() {
        #expect(KeepAwakeText.notice(.stoppedForBattery(percent: 20)).contains(Formatters.percent(0.2)))
        #expect(KeepAwakeText.notice(.batteryTooLow(percent: 7)).contains(Formatters.percent(0.07)))
        #expect(!KeepAwakeText.notice(.refused).isEmpty)
    }

    // MARK: The real clock

    /// It is the continuous clock, which setting the Mac's clock doesn't move and which goes on
    /// during sleep.
    @Test func theRealClockIsTheContinuousClock() {
        let before = ContinuousClock.now
        let now = SystemKeepAwakeClock().now
        #expect(before <= now && now <= ContinuousClock.now)
    }

    /// Which of two pieces of work runs first isn't pinned: with both instants past by the time
    /// the main actor is free, they resume in either order.
    @Test func theRealClockRunsWorkOnTimeAndNotOnceCancelled() async throws {
        let clock = SystemKeepAwakeClock()
        var ran: [String] = []
        // Overdue by an hour, as after a sleep: waiting that long again would miss the deadline.
        _ = clock.schedule(at: clock.now - .seconds(3600)) { ran.append("overdue") }
        let instant = clock.now + .milliseconds(100)
        var ranAt: ContinuousClock.Instant?
        _ = clock.schedule(at: instant) {
            ranAt = clock.now
            ran.append("due")
        }
        clock.schedule(at: clock.now + .milliseconds(20)) { ran.append("cancelled") }.cancel()
        let deadline = ContinuousClock.now + .seconds(5)
        while ran.count < 2, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        // A little longer, for the cancelled one to show if it was going to.
        try await Task.sleep(for: .milliseconds(50))
        #expect(ran.sorted() == ["due", "overdue"])
        #expect(try #require(ranAt) >= instant)
    }
}
