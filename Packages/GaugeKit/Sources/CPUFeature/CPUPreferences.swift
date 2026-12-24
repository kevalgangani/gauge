import Foundation
import GaugeCore
import Observation

/// The CPU dropdown's options, stored in `UserDefaults` under the keys of 1.7.0: `cpu.groupCores`,
/// and `cpu.topProcessCount` and `cpu.groupsProcesses` in ``processes``.
///
/// The monitor owns them and passes them to the dropdown and to the rows in Settings, which observe
/// them. Whether the Cores section shows is in the dropdown's customization; 1.7.0's
/// `cpu.showCores` was carried over to it.
@MainActor
@Observable
final class CPUPreferences {
    private static let groupCoresKey = "cpu.groupCores"

    /// The options of the process list.
    let processes: ProcessListPreferences

    /// Whether each kind of core has a row of its own under the bars, instead of one line for both.
    /// Off until turned on.
    var groupsCoresByKind: Bool {
        didSet { defaults.set(groupsCoresByKind, forKey: Self.groupCoresKey) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options from `defaults`.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        processes = ProcessListPreferences(prefix: "cpu", defaults: defaults)
        groupsCoresByKind = defaults.flag(forKey: Self.groupCoresKey, default: false)
    }
}
