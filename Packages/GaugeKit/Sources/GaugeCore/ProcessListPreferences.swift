import Foundation
import Observation

/// The options of a module's process list, stored in `UserDefaults`: how many rows it has and
/// whether it lists apps or single processes.
///
/// Every module with such a list has its own, told apart by the prefix. Keys never change once
/// shipped: `<prefix>.topProcessCount` and `<prefix>.groupsProcesses`, for example
/// `cpu.topProcessCount`.
@MainActor
@Observable
public final class ProcessListPreferences {
    /// The row counts Settings offers; 0 hides the list.
    public static let countChoices = [0, 3, 5, 10]

    /// How many rows the list has; 0 hides it, so the module can stop reading processes.
    /// Values outside ``countChoices`` are ignored.
    public var topProcessCount: Int {
        get { storedCount }
        set {
            guard Self.countChoices.contains(newValue) else { return }
            storedCount = newValue
            defaults.set(newValue, forKey: countKey)
            onChange?()
        }
    }

    /// Whether the list shows each app once, with its helpers added in. On by default.
    public var groupsProcesses: Bool {
        didSet {
            defaults.set(groupsProcesses, forKey: groupsKey)
            onChange?()
        }
    }

    /// Called after every stored change, once the new value is readable. The module's monitor
    /// sets it; views just observe.
    @ObservationIgnored public var onChange: (@MainActor () -> Void)?

    /// Backing storage, so ``topProcessCount`` is checked before anything is stored.
    private var storedCount: Int
    @ObservationIgnored private let countKey: String
    @ObservationIgnored private let groupsKey: String
    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options stored under `prefix`, the module's id such as "cpu". A count that is
    /// missing, or isn't one of ``countChoices``, reads as `defaultCount`.
    public init(prefix: String, defaultCount: Int = 5, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        countKey = "\(prefix).topProcessCount"
        groupsKey = "\(prefix).groupsProcesses"
        let saved = defaults.object(forKey: countKey) as? Int
        storedCount = saved.flatMap { Self.countChoices.contains($0) ? $0 : nil } ?? defaultCount
        groupsProcesses = defaults.flag(forKey: groupsKey, default: true)
    }
}
