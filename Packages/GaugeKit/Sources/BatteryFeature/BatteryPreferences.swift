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
/// `battery.airPodsAsOneItem`, `battery.topProcessCount` and `battery.groupsProcesses`.
/// Copies `DiskPreferences`, and CPU's two process options.
@MainActor
@Observable
final class BatteryPreferences {
    /// The row counts the "Energy use" picker offers; 0 hides the tile.
    static let topProcessCountChoices = [0, 3, 5, 10]

    private enum Key {
        static let menuBarValue = "battery.menuBarValue"
        static let looksPerPowerState = "battery.lookPerPowerState"
        static let airPodsAsOneItem = "battery.airPodsAsOneItem"
        static let topProcessCount = "battery.topProcessCount"
        static let groupsProcesses = "battery.groupsProcesses"
        static func style(_ state: BatteryPowerState) -> String { "battery.style.\(state.rawValue)" }
    }

    private static let defaultTopProcessCount = 5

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

    /// Whether an AirPods item shows the earbuds over the case. Off by default: the item
    /// shows the lower earbud, as before.
    var airPodsAsOneItem: Bool {
        didSet { defaults.set(airPodsAsOneItem, forKey: Key.airPodsAsOneItem) }
    }

    /// Whether the Energy Use tile lists each app once, with its helpers added in. On by default.
    var groupsProcesses: Bool {
        didSet {
            defaults.set(groupsProcesses, forKey: Key.groupsProcesses)
            onChange?()
        }
    }

    /// How many rows the Energy Use tile lists; 0 hides the tile and stops its readings.
    /// Values outside ``topProcessCountChoices`` are ignored.
    var topProcessCount: Int {
        get { storedTopProcessCount }
        set {
            guard Self.topProcessCountChoices.contains(newValue) else { return }
            storedTopProcessCount = newValue
            defaults.set(newValue, forKey: Key.topProcessCount)
            onChange?()
        }
    }

    /// Called after a change to the Energy Use tile's options, once the new value is readable.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    /// Backing storage, so ``topProcessCount`` validates before anything is stored.
    private var storedTopProcessCount: Int
    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options from `defaults`, falling back to the defaults for missing or invalid values.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        menuBarValue =
            defaults.string(forKey: Key.menuBarValue).flatMap(BatteryMenuBarValue.init(rawValue:)) ?? .charge
        looksPerPowerState = defaults.flag(forKey: Key.looksPerPowerState, default: false)
        airPodsAsOneItem = defaults.flag(forKey: Key.airPodsAsOneItem, default: false)
        groupsProcesses = defaults.flag(forKey: Key.groupsProcesses, default: true)
        let storedCount = defaults.object(forKey: Key.topProcessCount) as? Int
        storedTopProcessCount =
            storedCount.flatMap { Self.topProcessCountChoices.contains($0) ? $0 : nil } ?? Self.defaultTopProcessCount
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
