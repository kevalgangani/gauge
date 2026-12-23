import Foundation
import GaugeCore
import GaugeTestSupport
import Testing

@testable import ClockFeature

/// A Clock in Los Angeles at 9:41 on 23 December 2026, with isolated settings.
@MainActor struct ClockHarness {
    let store = TestDefaults()
    let clock: FakeClock
    let preferences: ClockPreferences
    let monitor: ClockMonitor

    init(cities: [String] = []) throws {
        let zone = try ClockFixtures.zone("America/Los_Angeles")
        clock = FakeClock(now: try ClockFixtures.date(2026, 12, 23, 9, 41, 12, in: zone))
        preferences = ClockPreferences(defaults: store.defaults)
        preferences.cities = cities
        let locale = Locale(identifier: "en_US")
        monitor = ClockMonitor(
            preferences: preferences,
            ticker: ClockTicker(
                clock: clock, notificationCenter: NotificationCenter(), workspaceCenter: NotificationCenter()),
            place: ClockPlace(timeZone: zone, calendar: ClockFixtures.calendar(zone), locale: locale),
            settings: SettingsStore(defaults: store.defaults))
    }

    /// The world clocks as the dropdown would list them now.
    var rows: [ClockRow] { ClockRow.rows(at: monitor.model.now, preferences: preferences, place: monitor.place) }
}
