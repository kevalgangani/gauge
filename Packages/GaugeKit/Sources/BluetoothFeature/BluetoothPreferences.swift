import Foundation
import GaugeCore
import Observation

/// The Bluetooth options, stored in `UserDefaults`.
@MainActor
@Observable
final class BluetoothPreferences {
    /// The key 1.7.0 saved the option under, as part of Battery.
    private static let airPodsKey = "battery.airPodsAsOneItem"

    /// Whether an AirPods item shows the earbuds over the case. Off by default: the item
    /// shows the lower earbud.
    var airPodsAsOneItem: Bool {
        didSet { defaults.set(airPodsAsOneItem, forKey: Self.airPodsKey) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options from `defaults`.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        airPodsAsOneItem = defaults.flag(forKey: Self.airPodsKey, default: false)
    }
}
