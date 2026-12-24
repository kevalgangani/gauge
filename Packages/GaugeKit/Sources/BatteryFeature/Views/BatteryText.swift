import Foundation
import SystemKit

/// The power figure in the Power section: its row label and formatted value.
struct BatteryRate: Equatable {
    /// "Charging at", "Discharging at" or "Battery power", already localized.
    let label: String
    /// The power in watts without a sign, for example "12.3 W", or "—" when unknown.
    let value: String
}

/// The Battery dropdown's text, kept pure so tests can check it without rendering views.
enum BatteryText {
    /// Below this many watts either way the battery counts as idle.
    static let idleWatts = 0.05
    private static let placeholder = "—"

    /// What the battery is doing, under the charge.
    static func stateName(_ state: ChargingState) -> String {
        switch state {
        case .charging: String(localized: "Charging", bundle: .module)
        case .discharging: String(localized: "On battery", bundle: .module)
        case .notCharging: String(localized: "Not charging", bundle: .module)
        case .charged: String(localized: "Fully charged", bundle: .module)
        }
    }

    /// What stands for the state while the charge is low.
    static var lowBattery: String { String(localized: "Low battery", bundle: .module) }

    /// The line under ``stateName(_:)``: the time until full or empty, or that it is plugged in.
    static func stateDetail(_ state: ChargingState, minutes: Int?) -> String {
        switch state {
        case .charging, .discharging:
            guard let minutes else { return String(localized: "Calculating…", bundle: .module) }
            let time = duration(minutes: minutes)
            return state == .charging
                ? String(localized: "Full in \(time)", bundle: .module)
                : String(localized: "\(time) left", bundle: .module)
        case .notCharging, .charged:
            return String(localized: "Plugged in", bundle: .module)
        }
    }

    /// A capacity as the battery's makers give it, for example "7,905 mAh".
    static func capacity(milliampHours: Int) -> String {
        Measurement(value: Double(milliampHours), unit: UnitElectricCharge.milliampereHours)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided))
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
        case .serviceRecommended: String(localized: "Service recommended", bundle: .module)
        }
    }

    /// The rate row: label from the direction of flow, value in watts.
    static func rate(watts: Double?) -> BatteryRate {
        let label = String(localized: rateLabel(watts: watts))
        guard let watts else { return BatteryRate(label: label, value: placeholder) }
        return BatteryRate(label: label, value: abs(watts) < idleWatts ? power(0) : power(abs(watts)))
    }

    /// The rate row's label: "Charging" into the battery, "Discharging" out of it,
    /// "Battery power" when idle or unknown.
    static func rateLabel(watts: Double?) -> LocalizedStringResource {
        guard let watts, abs(watts) >= idleWatts else {
            return LocalizedStringResource("Battery power", bundle: .batteryFeature)
        }
        return watts > 0
            ? LocalizedStringResource("Charging at", bundle: .batteryFeature)
            : LocalizedStringResource("Discharging at", bundle: .batteryFeature)
    }

    /// Where the power comes from: "96 W adapter", macOS's name for one that gives no watts,
    /// or "Battery".
    static func source(isOnACPower: Bool, adapter: PowerAdapterDetails?) -> String {
        guard isOnACPower else { return String(localized: "Battery", bundle: .module) }
        if let watts = adapter?.watts {
            return String(localized: "\(power(Double(watts))) adapter", bundle: .module)
        }
        return adapter?.name ?? String(localized: "Power adapter", bundle: .module)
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

    /// An app's or process's power in the Energy use section, for example "12.3 W" or "0.07 W":
    /// two decimals below 10 W, where most apps are. Too little to show reads "< 0.01 W", as
    /// every row listed uses some.
    static func energyUse(watts: Double) -> String {
        guard watts >= leastEnergyUse else {
            return String(localized: "< \(power(leastEnergyUse, decimals: 2...2))", bundle: .module)
        }
        return power(watts, decimals: watts < 9.995 ? 2...2 : 1...1)
    }

    /// The least power the Energy use section tells apart, in watts.
    private static let leastEnergyUse = 0.01

    private static func power(_ watts: Double, decimals: ClosedRange<Int>) -> String {
        Measurement(value: watts, unit: UnitPower.watts).formatted(
            .measurement(
                width: .abbreviated, usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(decimals))))
    }
}
