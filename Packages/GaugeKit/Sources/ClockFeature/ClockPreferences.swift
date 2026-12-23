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
/// `clock.cityItemKeys` (for a city that took another's place, its zone to that city's key),
/// `clock.format`, `clock.showsSeconds`, `clock.firstWeekday` (1 is Sunday, 7 Saturday, 0
/// the system's), `clock.overviewStyle` and `clock.cityStyle`.
@MainActor
@Observable
final class ClockPreferences {
    private enum Key {
        static let cities = "clock.cities"
        static let cityItemKeys = "clock.cityItemKeys"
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

    /// The item key of each city whose own isn't its zone; see ``itemKey(of:)``.
    private var cityItemKeys: [String: String] {
        didSet { defaults.set(cityItemKeys, forKey: Key.cityItemKeys) }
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
        cityItemKeys = defaults.dictionary(forKey: Key.cityItemKeys) as? [String: String] ?? [:]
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

    /// What a city's menu bar item is named by. It is the zone, unless the city took another's
    /// place, or its zone's key is in use by one that did.
    func itemKey(of zone: String) -> String { cityItemKeys[zone] ?? zone }

    /// Adds the city of `zone` at the end; `false` when it is already listed.
    @discardableResult func add(city zone: String) -> Bool {
        guard !isListed(zone) else { return false }
        let taken = Set(cities.map { itemKey(of: $0) })
        var key = zone
        var number = 2
        while taken.contains(key) {
            key = "\(zone)~\(number)"
            number += 1
        }
        setItemKey(key, of: zone)
        cities.append(zone)
        return true
    }

    /// Puts `new` where `old` is. It takes over `old`'s item key, so the menu bar item keeps its
    /// switch, style and place. `false` when `old` isn't listed or `new` already is.
    @discardableResult func replace(city old: String, with new: String) -> Bool {
        guard let index = cities.firstIndex(of: old), !isListed(new) else { return false }
        let key = itemKey(of: old)
        cityItemKeys[old] = nil
        setItemKey(key, of: new)
        cities[index] = new
        return true
    }

    /// Takes the city of `zone` off the list, under whichever name of the zone it is saved.
    func remove(city zone: String) {
        let key = ClockCity.zoneKey(zone)
        let listed = cities.filter { ClockCity.zoneKey($0) == key }
        for saved in listed { cityItemKeys[saved] = nil }
        cities.removeAll { listed.contains($0) }
    }

    /// Puts the city of `zone` at `index` among the cities this macOS knows, which are the ones
    /// with a row. A saved zone it doesn't know keeps its place.
    func move(city zone: String, to index: Int) {
        var shown = cities.filter { TimeZone(identifier: $0) != nil }
        guard let from = shown.firstIndex(of: zone) else { return }
        shown.remove(at: from)
        shown.insert(zone, at: min(max(index, 0), shown.count))
        var next = shown.makeIterator()
        cities = cities.map { TimeZone(identifier: $0) == nil ? $0 : next.next() ?? $0 }
    }

    /// Whether the city is in the list, under this name of its zone or another.
    private func isListed(_ zone: String) -> Bool {
        let key = ClockCity.zoneKey(zone)
        return cities.contains { ClockCity.zoneKey($0) == key }
    }

    /// The day weeks start on: the chosen one, else that of `calendar`.
    func chosenFirstWeekday(in calendar: Calendar) -> Int {
        firstWeekday == 0 ? calendar.firstWeekday : firstWeekday
    }

    /// Choosing the day `calendar` starts on follows the system again.
    func chooseFirstWeekday(_ day: Int, in calendar: Calendar) {
        firstWeekday = day == calendar.firstWeekday ? 0 : day
    }

    private func setItemKey(_ key: String, of zone: String) {
        cityItemKeys[zone] = key == zone ? nil : key
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        onChange?()
    }
}
