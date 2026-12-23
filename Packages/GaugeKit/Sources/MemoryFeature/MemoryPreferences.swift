import Foundation
import GaugeCore
import Observation

/// Memory's options, stored in `UserDefaults`.
///
/// Keys never change once shipped: `memory.inactiveIsFree`, and `memory.topProcessCount` and
/// `memory.groupsProcesses` of the process list. 1.7.0 also saved `memory.processMemory`; processes
/// now always show their footprint, and the saved value is left as it is.
@MainActor
@Observable
final class MemoryPreferences {
    private static let inactiveIsFreeKey = "memory.inactiveIsFree"

    /// How many processes the dropdown lists, and whether by app.
    let processes: ProcessListPreferences

    /// Whether app memory the system hasn't used recently counts as free in used and free
    /// memory. Off by default, matching Activity Monitor's Memory Used.
    var countsInactiveAsFree: Bool {
        didSet {
            defaults.set(countsInactiveAsFree, forKey: Self.inactiveIsFreeKey)
            onChange?()
        }
    }

    /// Called after every stored change, the process list's included, once the new value is
    /// readable. The owning monitor sets it to apply options that affect sampling.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options from `defaults`, falling back to the defaults for missing or invalid values.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        processes = ProcessListPreferences(prefix: "memory", defaults: defaults)
        countsInactiveAsFree = defaults.flag(forKey: Self.inactiveIsFreeKey, default: false)
        processes.onChange = { [weak self] in self?.onChange?() }
    }
}
