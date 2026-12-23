import Foundation
import GaugeCore
import Observation

/// The charge at which Keep Awake stops on battery power, in percent. Raw values are saved and
/// never change.
enum KeepAwakeBatteryLimit: Int, CaseIterable, Sendable {
    case ten = 10
    case twenty = 20
    case thirty = 30
    /// It doesn't stop for the battery.
    case never = 0

    /// Whether `battery` is in use and down to the limit.
    func isReached(by battery: KeepAwakeBattery) -> Bool {
        self != .never && battery.isInUse && battery.percent <= rawValue
    }
}

/// Keep Awake's options, saved in `UserDefaults`.
///
/// Keys never change once shipped: `keepAwake.keepsDisplayOn` and `keepAwake.batteryLimit`.
@MainActor
@Observable
final class KeepAwakePreferences {
    private enum Key {
        static let keepsDisplayOn = "keepAwake.keepsDisplayOn"
        static let batteryLimit = "keepAwake.batteryLimit"
    }

    /// Whether the display is kept on too. Off by default: it turns off as usual.
    var keepsDisplayOn: Bool {
        didSet {
            guard keepsDisplayOn != oldValue else { return }
            defaults.set(keepsDisplayOn, forKey: Key.keepsDisplayOn)
            onChange?()
        }
    }

    /// The charge at which it stops on battery power; 20% by default.
    var batteryLimit: KeepAwakeBatteryLimit {
        didSet {
            guard batteryLimit != oldValue else { return }
            defaults.set(batteryLimit.rawValue, forKey: Key.batteryLimit)
            onChange?()
        }
    }

    /// Called after an option changes.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options from `defaults`; a missing or unknown value reads as the default.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        keepsDisplayOn = defaults.flag(forKey: Key.keepsDisplayOn, default: false)
        let saved = defaults.object(forKey: Key.batteryLimit) == nil ? nil : defaults.integer(forKey: Key.batteryLimit)
        batteryLimit = saved.flatMap(KeepAwakeBatteryLimit.init(rawValue:)) ?? .twenty
    }
}
