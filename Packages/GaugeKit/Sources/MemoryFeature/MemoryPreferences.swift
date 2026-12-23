import Foundation
import GaugeCore
import Observation

/// Which measure of a process's memory the Top Processes tile shows and ranks by.
enum ProcessMemory: String, CaseIterable, Sendable {
    /// The physical footprint, as Activity Monitor's Memory column shows.
    case footprint
    /// The resident size, as Activity Monitor's Real Memory column shows.
    case resident

    /// The bytes of `amount` by this measure.
    func bytes(of amount: ProcessMemoryAmount) -> UInt64 {
        switch self {
        case .footprint: amount.footprint
        case .resident: amount.resident
        }
    }
}

/// The Memory dropdown's options, stored in `UserDefaults`.
///
/// Keys never change once shipped: `memory.topProcessCount`, `memory.inactiveIsFree`,
/// `memory.processMemory` and `memory.groupsProcesses`. Copies `CPUPreferences`.
@MainActor
@Observable
final class MemoryPreferences {
    /// The process counts the "Top processes" picker offers; 0 hides the tile.
    static let topProcessCountChoices = [0, 3, 5, 10]

    private enum Key {
        static let topProcessCount = "memory.topProcessCount"
        static let inactiveIsFree = "memory.inactiveIsFree"
        static let processMemory = "memory.processMemory"
        static let groupsProcesses = "memory.groupsProcesses"
    }

    private static let defaultTopProcessCount = 5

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

    /// Whether app memory the system hasn't used recently counts as free in used and free
    /// memory. Off by default, matching Activity Monitor's Memory Used.
    var countsInactiveAsFree: Bool {
        didSet {
            defaults.set(countsInactiveAsFree, forKey: Key.inactiveIsFree)
            onChange?()
        }
    }

    /// Which memory the Top Processes tile shows: the footprint by default.
    var processMemory: ProcessMemory {
        didSet {
            defaults.set(processMemory.rawValue, forKey: Key.processMemory)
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
        let storedCount = defaults.object(forKey: Key.topProcessCount) as? Int
        self.storedTopProcessCount =
            storedCount.flatMap { Self.topProcessCountChoices.contains($0) ? $0 : nil }
            ?? Self.defaultTopProcessCount
        self.countsInactiveAsFree = defaults.flag(forKey: Key.inactiveIsFree, default: false)
        self.groupsProcesses = defaults.flag(forKey: Key.groupsProcesses, default: true)
        self.processMemory =
            defaults.string(forKey: Key.processMemory).flatMap(ProcessMemory.init(rawValue:)) ?? .footprint
    }
}
