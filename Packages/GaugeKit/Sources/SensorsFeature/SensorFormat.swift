import Foundation
import GaugeCore
import SystemKit

/// Formats sensor values for the dropdown and history.
enum SensorFormat {
    /// What a missing or non-finite value shows.
    static let placeholder = "—"

    /// The whole number of `celsius` in `unit` with a degree sign and no unit letter, for the middle
    /// of the ring: "62°". It rounds as ``Formatters/temperature(celsius:unit:locale:)`` does.
    static func degrees(celsius: Double, unit: TemperatureUnit, locale: Locale = .autoupdatingCurrent) -> String {
        guard celsius.isFinite else { return placeholder }
        let number = Formatters.convert(celsius: celsius, to: unit)
            .formatted(.number.precision(.fractionLength(0)).locale(locale))
        return String(localized: "\(number)°", bundle: .module, locale: locale)
    }

    /// A fan speed in whole rpm, for example "1,340 rpm"; non-finite input gives "—".
    static func rpm(_ rpm: Double, locale: Locale = .autoupdatingCurrent) -> String {
        guard rpm.isFinite else { return placeholder }
        let number = rpmNumber(rpm, locale: locale)
        return String(localized: "\(number) rpm", bundle: .module, locale: locale)
    }

    /// A fan speed as a whole number without its unit, for example "1,505"; non-finite gives "—".
    static func rpmNumber(_ rpm: Double, locale: Locale = .autoupdatingCurrent) -> String {
        guard rpm.isFinite else { return placeholder }
        return rpm.formatted(.number.precision(.fractionLength(0)).locale(locale))
    }

    /// The speeds `fan` turns between, for example "1,350 to 5,777 rpm".
    static func range(_ fan: FanReading, locale: Locale = .autoupdatingCurrent) -> String {
        let lowest = rpmNumber(fan.minimumRPM, locale: locale)
        let highest = rpmNumber(fan.maximumRPM, locale: locale)
        return String(localized: "\(lowest) to \(highest) rpm", bundle: .module, locale: locale)
    }

    /// The range of every fan, when they all say the same; `nil` otherwise, or without a fan.
    static func sharedRange(_ fans: [FanReading], locale: Locale = .autoupdatingCurrent) -> String? {
        let ranges = Set(fans.map { range($0, locale: locale) })
        return ranges.count == 1 ? ranges.first : nil
    }
}
