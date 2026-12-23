import Foundation
import GaugeCore
import Observation

/// The CPU dropdown's options, stored in `UserDefaults`.
///
/// Keys never change once shipped: `cpu.showCores`, `cpu.topProcessCount`, `cpu.groupCores` and
/// `cpu.groupsProcesses`.
///
/// This is the pattern Plan 2 features copy: a `@MainActor @Observable` class with
/// injected `UserDefaults`, owned by the monitor, passed to the detail and settings views.
/// Views observe it directly; the monitor reacts to changes through ``onChange``.
@MainActor
@Observable
final class CPUPreferences {
    /// The process counts the "Top processes" picker offers; 0 hides the tile.
    static let topProcessCountChoices = [0, 3, 5, 10]

    private enum Key {
        static let showCores = "cpu.showCores"
        static let topProcessCount = "cpu.topProcessCount"
        static let groupCores = "cpu.groupCores"
        static let groupsProcesses = "cpu.groupsProcesses"
    }

    private static let defaultTopProcessCount = 5

    /// Whether the dropdown shows the Cores tile.
    var showCores: Bool {
        didSet {
            defaults.set(showCores, forKey: Key.showCores)
            onChange?()
        }
    }

    /// Whether the Cores tile labels its performance and efficiency cores as two groups.
    var groupsCoresByKind: Bool {
        didSet {
            defaults.set(groupsCoresByKind, forKey: Key.groupCores)
            onChange?()
        }
    }

    /// Whether the Top Processes tile lists each app once, with its helpers added in. On by default.
    var groupsProcesses: Bool {
        didSet {
            defaults.set(groupsProcesses, forKey: Key.groupsProcesses)
            onChange?()
        }
    }

    /// How many rows the Top Processes tile lists; 0 hides the tile and stops
    /// process sampling. Values outside ``topProcessCountChoices`` are ignored.
    var topProcessCount: Int {
        get { storedTopProcessCount }
        set {
            guard Self.topProcessCountChoices.contains(newValue) else { return }
            storedTopProcessCount = newValue
            defaults.set(newValue, forKey: Key.topProcessCount)
            onChange?()
        }
    }

    /// Called after every stored change, once the new value is readable. The owning
    /// monitor sets it to apply options that affect sampling; views just observe.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    /// Backing storage, so `topProcessCount` validates before anything is stored.
    private var storedTopProcessCount: Int
    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options from `defaults`, falling back to the defaults for missing or invalid values.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.showCores = defaults.flag(forKey: Key.showCores, default: true)
        self.groupsCoresByKind = defaults.flag(forKey: Key.groupCores, default: false)
        self.groupsProcesses = defaults.flag(forKey: Key.groupsProcesses, default: true)
        let storedCount = defaults.object(forKey: Key.topProcessCount) as? Int
        self.storedTopProcessCount =
            storedCount.flatMap { Self.topProcessCountChoices.contains($0) ? $0 : nil }
            ?? Self.defaultTopProcessCount
    }
}
