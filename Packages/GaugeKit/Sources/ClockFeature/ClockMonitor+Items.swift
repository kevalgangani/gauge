import GaugeCore
import GaugeUI
import SwiftUI

/// The menu bar items: the local time, then one per world clock.
extension ClockMonitor {
    /// The local time's item id.
    static let localItemID = "clock"

    /// A world clock's item id.
    static func cityItemID(key: String) -> String { "clock.city.\(key)" }

    /// The local time, drawn as text in the chosen format unless the user picks another style.
    var localItem: MenuBarItem {
        item(
            id: Self.localItemID, title: LocalizedStringResource("Local time", bundle: .clockFeature),
            styles: [.text, .stack, .value], isOnByDefault: true,
            reading: { [model, preferences, place] in
                Self.reading(
                    at: model.now, city: Self.localCity(place), format: preferences.format,
                    seconds: preferences.showsSeconds, place: place)
            })
    }

    /// A world clock, drawn as its city over its time unless the user picks another style.
    func item(for city: ClockCity) -> MenuBarItem {
        item(
            id: Self.cityItemID(key: preferences.itemKey(of: city.id)), title: .verbatim(city.name),
            styles: [.stack, .text, .value],
            isOnByDefault: false,
            reading: { [model, preferences, place] in
                Self.reading(at: model.now, city: city, format: .time, seconds: preferences.showsSeconds, place: place)
            })
    }

    private func item(
        id: String, title: LocalizedStringResource, styles: [MenuBarStyle], isOnByDefault: Bool,
        reading: @escaping @MainActor () -> MenuBarReading
    ) -> MenuBarItem {
        MenuBarItem(
            id: id, title: title, caption: title, symbolName: Self.symbolName, tint: Self.tint,
            defaultEnabled: isOnByDefault, supportedStyles: styles, dimsWhenPaused: false, reading: reading)
    }

    /// The city of the local time zone.
    static func localCity(_ place: ClockPlace) -> ClockCity {
        let identifier = place.timeZone.identifier
        return ClockCity.known([identifier], locale: place.locale).first
            ?? ClockCity(id: identifier, name: identifier, timeZone: place.timeZone)
    }

    /// The time in `city` in `format`, and for the Stack style the city over the time alone.
    /// The pair has no symbols, so no other style draws it.
    static func reading(
        at date: Date, city: ClockCity, format: ClockFormat, seconds: Bool, place: ClockPlace
    ) -> MenuBarReading {
        func text(_ format: ClockFormat) -> String {
            WorldClock.timeText(
                date, format: format, showsSeconds: seconds, timeZone: city.timeZone, calendar: place.calendar,
                locale: place.locale)
        }
        let value = text(format)
        let pair = MenuBarPair(
            top: .init(
                symbol: "", label: LocalizedStringResource("City", bundle: .clockFeature), valueText: city.name,
                fraction: nil),
            bottom: .init(
                symbol: "", label: LocalizedStringResource("Time", bundle: .clockFeature), valueText: text(.time),
                fraction: nil))
        return MenuBarReading(
            valueText: value, fraction: nil, warningValue: nil, pair: pair, spokenValue: value)
    }
}
