import Foundation
import GaugeCore
import Observation

/// The Sensors dropdown's options, stored in `UserDefaults`.
///
/// Keys never change once shipped: `sensors.hiddenGroups` (an array of category raw
/// values). `sensors.showFans` is retired, since the Dropdown tab shows and hides the
/// fans; don't reuse it.
@MainActor
@Observable
final class SensorsPreferences {
    private enum Key {
        static let hiddenGroups = "sensors.hiddenGroups"
    }

    /// The categories the Temperatures tile leaves out.
    var hiddenGroups: Set<SensorCategory> {
        didSet { defaults.set(hiddenGroups.map(\.rawValue).sorted(), forKey: Key.hiddenGroups) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options from `defaults`: every group shown unless stored otherwise. Unknown
    /// category names are ignored.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.stringArray(forKey: Key.hiddenGroups) ?? []
        self.hiddenGroups = Set(stored.compactMap(SensorCategory.init(rawValue:)))
    }
}
