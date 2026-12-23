import Foundation
import GaugeCore
import Observation

/// The battery's power state, which picks its look when ``BatteryPreferences/looksPerPowerState``
/// is on. Stored raw values never change.
enum BatteryPowerState: String, CaseIterable, Sendable {
    /// On external power and charging.
    case charging
    /// Running on the battery.
    case onBattery
    /// On external power and full, or holding its charge.
    case charged

    /// The state for the adapter and charging flags.
    init(isOnACPower: Bool, isCharging: Bool) {
        self = isOnACPower ? (isCharging ? .charging : .charged) : .onBattery
    }

    /// The style the battery item takes in `state`: the one chosen for it while the option
    /// `isOn`, otherwise `nil`, leaving each instance its own style. Also `nil` for a state
    /// with no style chosen, or while the state is unknown.
    static func style(
        for state: BatteryPowerState?, isOn: Bool, styles: [BatteryPowerState: MenuBarStyle]
    ) -> MenuBarStyle? {
        guard isOn, let state else { return nil }
        return styles[state]
    }
}

/// The value the Battery item shows in the menu bar. Stored raw values never change.
enum BatteryMenuBarValue: String, CaseIterable, Sendable {
    /// The charge, as before.
    case charge
    /// The time to empty on battery and to full while charging; the charge while macOS has
    /// no estimate.
    case timeRemaining
}

/// The Battery options, stored in `UserDefaults`.
///
/// Keys never change once shipped: `battery.menuBarValue`, `battery.lookPerPowerState`,
/// `battery.style.charging`, `battery.style.onBattery`, `battery.style.charged`,
/// `battery.topProcessCount` and `battery.groupsProcesses`.
@MainActor
@Observable
final class BatteryPreferences {
    private enum Key {
        static let menuBarValue = "battery.menuBarValue"
        static let looksPerPowerState = "battery.lookPerPowerState"
        static func style(_ state: BatteryPowerState) -> String { "battery.style.\(state.rawValue)" }
    }

    /// The energy list's row count and grouping, under `battery.topProcessCount` and
    /// `battery.groupsProcesses`.
    let processes: ProcessListPreferences

    /// What the Battery item shows in the menu bar: the charge by default.
    var menuBarValue: BatteryMenuBarValue {
        didSet { defaults.set(menuBarValue.rawValue, forKey: Key.menuBarValue) }
    }

    /// Whether the battery item takes the style chosen for each power state. Off by default.
    var looksPerPowerState: Bool {
        didSet { defaults.set(looksPerPowerState, forKey: Key.looksPerPowerState) }
    }

    /// The style chosen for each power state; a state never set is missing.
    private(set) var styles: [BatteryPowerState: MenuBarStyle]

    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options from `defaults`, falling back to the defaults for missing or invalid values.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        processes = ProcessListPreferences(prefix: "battery", defaults: defaults)
        menuBarValue =
            defaults.string(forKey: Key.menuBarValue).flatMap(BatteryMenuBarValue.init(rawValue:)) ?? .charge
        looksPerPowerState = defaults.flag(forKey: Key.looksPerPowerState, default: false)
        var styles: [BatteryPowerState: MenuBarStyle] = [:]
        for state in BatteryPowerState.allCases {
            styles[state] = defaults.string(forKey: Key.style(state)).flatMap(MenuBarStyle.init(rawValue:))
        }
        self.styles = styles
    }

    /// Chooses the style the battery item takes in `state`.
    func setStyle(_ style: MenuBarStyle, for state: BatteryPowerState) {
        styles[state] = style
        defaults.set(style.rawValue, forKey: Key.style(state))
    }
}
