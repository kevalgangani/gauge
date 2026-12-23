import Foundation
import GaugeCore
import Observation

/// What the menu bar shows of the local time. Raw values are saved and never change.
enum ClockFormat: String, CaseIterable, Sendable {
    case time, dayAndTime, dateAndTime
}

/// What tops the dropdown. Raw values are saved and never change.
enum ClockOverviewStyle: String, CaseIterable, Sendable {
    case face, ring
}

/// How the dropdown lists the world clocks. Raw values are saved and never change.
enum ClockCityStyle: String, CaseIterable, Sendable {
    case bars, faces
}

/// The Clock's options, saved in `UserDefaults`.
///
/// Keys never change once shipped: `clock.cities` (time zone identifiers, in order),
/// `clock.format`, `clock.showsSeconds`, `clock.firstWeekday` (1 is Sunday, 7 Saturday, 0
/// the system's), `clock.overviewStyle` and `clock.cityStyle`.
@MainActor
@Observable
final class ClockPreferences {
    private enum Key {
        static let cities = "clock.cities"
        static let format = "clock.format"
        static let showsSeconds = "clock.showsSeconds"
        static let firstWeekday = "clock.firstWeekday"
        static let overviewStyle = "clock.overviewStyle"
        static let cityStyle = "clock.cityStyle"
    }

    private static let firstWeekdays = 0...7

    /// The world clocks' time zone identifiers, in order. It can hold identifiers this macOS
    /// doesn't know; ``ClockCity/known(_:locale:)`` skips those and they stay saved.
    var cities: [String] {
        didSet { save(cities, Key.cities) }
    }

    /// What the local time's menu bar item shows.
    var format: ClockFormat {
        didSet { save(format.rawValue, Key.format) }
    }

    /// Whether times show seconds. Off by default.
    var showsSeconds: Bool {
        didSet { save(showsSeconds, Key.showsSeconds) }
    }

    /// The weekday the calendar's weeks start on, or 0 for the system's.
    var firstWeekday: Int {
        didSet { save(firstWeekday, Key.firstWeekday) }
    }

    /// What tops the dropdown.
    var overviewStyle: ClockOverviewStyle {
        didSet { save(overviewStyle.rawValue, Key.overviewStyle) }
    }

    /// How the dropdown lists the world clocks.
    var cityStyle: ClockCityStyle {
        didSet { save(cityStyle.rawValue, Key.cityStyle) }
    }

    /// Called after every stored change.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options from `defaults`; a missing or unknown value reads as the default.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        cities = defaults.stringArray(forKey: Key.cities) ?? []
        format = defaults.string(forKey: Key.format).flatMap(ClockFormat.init(rawValue:)) ?? .time
        showsSeconds = defaults.flag(forKey: Key.showsSeconds, default: false)
        let weekday = defaults.integer(forKey: Key.firstWeekday)
        firstWeekday = Self.firstWeekdays.contains(weekday) ? weekday : 0
        overviewStyle = defaults.string(forKey: Key.overviewStyle).flatMap(ClockOverviewStyle.init) ?? .face
        cityStyle = defaults.string(forKey: Key.cityStyle).flatMap(ClockCityStyle.init) ?? .bars
    }

    /// The calendar of `place`, in its time zone, with its weeks starting on the chosen day.
    func calendar(in place: ClockPlace) -> Calendar {
        var calendar = place.calendar
        calendar.timeZone = place.timeZone
        if firstWeekday != 0 { calendar.firstWeekday = firstWeekday }
        return calendar
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        onChange?()
    }
}
