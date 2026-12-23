import Foundation
import SystemKit

/// The power figure in the Power tile: its row label and formatted value.
struct BatteryRate: Equatable {
    /// "Charging", "Discharging" or "Battery Power", already localized.
    let label: String
    /// The power in watts without a sign, for example "12.3 W", or "—" when unknown.
    let value: String
}

/// The Battery dropdown's text, kept pure so tests can check it without rendering views.
enum BatteryText {
    /// Below this many watts either way the battery counts as idle.
    static let idleWatts = 0.05
    private static let placeholder = "—"

    /// The header's context line, for example "Charging · Full in 38 min".
    static func context(state: ChargingState, minutes: Int?) -> String {
        switch state {
        case .charging:
            guard let minutes else { return String(localized: "Charging", bundle: .module) }
            return String(localized: "Charging · Full in \(duration(minutes: minutes))", bundle: .module)
        case .discharging:
            guard let minutes else { return String(localized: "On Battery · Calculating…", bundle: .module) }
            return String(localized: "On Battery · \(duration(minutes: minutes)) left", bundle: .module)
        case .notCharging:
            return String(localized: "Plugged In · Not Charging", bundle: .module)
        case .charged:
            return String(localized: "Plugged In · Fully Charged", bundle: .module)
        }
    }

    /// A time estimate in hours and minutes, for example "38 min" or "3 hr, 12 min".
    static func duration(minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    /// A time estimate as a clock reads it, for the menu bar, for example "2:41".
    static func clock(minutes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        Duration.seconds(minutes * 60).formatted(.time(pattern: .hourMinute).locale(locale))
    }

    /// The widest estimate the menu bar usually shows, "10:00": it is as wide as any other
    /// with two digits of hours.
    static var widestClock: String { clock(minutes: 600) }

    /// What VoiceOver reads for a time estimate in the menu bar, for example "2 hours,
    /// 41 minutes left" or, while charging, "Full in 38 minutes".
    static func spokenTime(minutes: Int, isCharging: Bool) -> String {
        let time = Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        return isCharging
            ? String(localized: "Full in \(time)", bundle: .module) : String(localized: "\(time) left", bundle: .module)
    }

    /// The condition in System Settings' terms.
    static func condition(_ condition: BatteryCondition) -> String {
        switch condition {
        case .normal: String(localized: "Normal", bundle: .module)
        case .serviceRecommended: String(localized: "Service Recommended", bundle: .module)
        }
    }

    /// The rate row: label from the direction of flow, value in watts.
    static func rate(watts: Double?) -> BatteryRate {
        let label = String(localized: rateLabel(watts: watts))
        guard let watts else { return BatteryRate(label: label, value: placeholder) }
        return BatteryRate(label: label, value: abs(watts) < idleWatts ? power(0) : power(abs(watts)))
    }

    /// The rate row's label: "Charging" into the battery, "Discharging" out of it,
    /// "Battery Power" when idle or unknown.
    static func rateLabel(watts: Double?) -> LocalizedStringResource {
        guard let watts, abs(watts) >= idleWatts else {
            return LocalizedStringResource("Battery Power", bundle: .batteryFeature)
        }
        return watts > 0
            ? LocalizedStringResource("Charging", bundle: .batteryFeature)
            : LocalizedStringResource("Discharging", bundle: .batteryFeature)
    }

    /// The adapter's name, else its wattage, else "Not Connected".
    static func adapter(_ adapter: PowerAdapterDetails?) -> String {
        guard let adapter else { return String(localized: "Not Connected", bundle: .module) }
        if let name = adapter.name { return name }
        return adapter.watts.map { power(Double($0)) } ?? placeholder
    }

    /// "Power Adapter" on external power, "Battery" otherwise.
    static func powerSource(isOnACPower: Bool) -> String {
        isOnACPower
            ? String(localized: "Power Adapter", bundle: .module) : String(localized: "Battery", bundle: .module)
    }

    /// Signed watts with one decimal, for example "−7.5 W", for the history window.
    static func signedPower(_ watts: Double) -> String {
        guard watts.isFinite else { return placeholder }
        return Measurement(value: watts, unit: UnitPower.watts).formatted(
            .measurement(
                width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
    }

    /// Watts with at most one decimal, for example "12.3 W".
    static func power(_ watts: Double) -> String { power(watts, decimals: 0...1) }

    /// An app's or process's power in the Energy Use tile, for example "12.3 W" or "0.07 W":
    /// two decimals below 10 W, where most apps are. Too little to show reads "< 0.01 W", as
    /// every row listed uses some.
    static func energyUse(watts: Double) -> String {
        guard watts >= leastEnergyUse else {
            return String(localized: "< \(power(leastEnergyUse, decimals: 2...2))", bundle: .module)
        }
        return power(watts, decimals: watts < 9.995 ? 2...2 : 1...1)
    }

    /// The least power the Energy Use tile tells apart, in watts.
    private static let leastEnergyUse = 0.01

    private static func power(_ watts: Double, decimals: ClosedRange<Int>) -> String {
        Measurement(value: watts, unit: UnitPower.watts).formatted(
            .measurement(
                width: .abbreviated, usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(decimals))))
    }
}
