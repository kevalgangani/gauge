import Foundation

/// One world clock of the dropdown.
struct ClockRow: Identifiable, Equatable, Sendable {
    let id: String
    /// The city.
    let name: String
    /// "Local time", or how far the city is from it.
    let detail: String
    let time: String

    /// The local city, then each chosen city, as they read at `date`.
    @MainActor static func rows(at date: Date, preferences: ClockPreferences, place: ClockPlace) -> [ClockRow] {
        func row(_ city: ClockCity, id: String, detail: String) -> ClockRow {
            let time = WorldClock.timeText(
                date, showsSeconds: preferences.showsSeconds, timeZone: city.timeZone, calendar: place.calendar,
                locale: place.locale)
            return ClockRow(id: id, name: city.name, detail: detail, time: time)
        }
        let local = row(
            ClockMonitor.localCity(place), id: ClockMonitor.localItemID,
            detail: String(localized: "Local time", bundle: .module, locale: place.locale))
        return [local]
            + ClockCity.known(preferences.cities, locale: place.locale).map { city in
                row(
                    city, id: ClockMonitor.cityItemID(city),
                    detail: WorldClock.offsetAndDayText(
                        of: city.timeZone, from: place.timeZone, at: date, locale: place.locale))
            }
    }
}
