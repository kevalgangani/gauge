import Foundation
import GaugeCore
import Observation

/// How the Disk dropdown shows read and write activity. Stored raw values never change.
enum DiskActivityMode: String, CaseIterable, Sendable {
    /// One read and one write rate for every drive together, as before.
    case total
    /// A read and write rate for each physical drive.
    case perDisk
}

/// The value the Disk item and the volume items show in the menu bar. Stored raw values
/// never change.
enum DiskMenuBarValue: String, CaseIterable, Sendable {
    /// How full the volume is, in percent, as before.
    case used
    /// The space left, such as "214 GB".
    case free
}

/// The Disk options, stored in `UserDefaults`.
///
/// Keys never change once shipped: `disk.menuBarValue`, `disk.countsPurgeableAsFree`,
/// `disk.activityMode`, `disk.knownVolumes` and `disk.knownImages`. Which volume sections are
/// shown (`disk.showRemovable`,
/// `disk.showNetwork`, `disk.showNotMounted`) is the dropdown's, in ``DiskDropdown``.
/// Copies `MemoryPreferences`.
@MainActor
@Observable
final class DiskPreferences {
    private enum Key {
        static let menuBarValue = "disk.menuBarValue"
        static let countsPurgeableAsFree = "disk.countsPurgeableAsFree"
        static let activityMode = "disk.activityMode"
        static let knownVolumes = "disk.knownVolumes"
        static let knownImages = "disk.knownImages"
    }

    /// What the Disk item and the volume items show in the menu bar: how full they are by default.
    var menuBarValue: DiskMenuBarValue {
        didSet { store(menuBarValue.rawValue, Key.menuBarValue) }
    }

    /// Whether purgeable space counts as free, as Finder counts it. On by default, as before.
    var countsPurgeableAsFree: Bool {
        didSet { store(countsPurgeableAsFree, Key.countsPurgeableAsFree) }
    }

    /// How the dropdown shows activity: in total by default.
    var activityMode: DiskActivityMode {
        didSet { store(activityMode.rawValue, Key.activityMode) }
    }

    /// The names of volumes seen with a UUID, by UUID, so a volume chosen for the menu bar
    /// can be named while it isn't mounted. Empty when unset or unreadable.
    var knownVolumes: [String: String] {
        didSet {
            guard let data = try? JSONEncoder().encode(knownVolumes) else { return }
            store(data, Key.knownVolumes)
        }
    }

    /// Which of the ``knownVolumes`` are disk images, by UUID, so one that is away still offers
    /// no limit.
    var knownImages: [String] {
        didSet { store(knownImages, Key.knownImages) }
    }

    /// Called after every stored change, once the new value is readable.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options from `defaults`, falling back to the defaults for missing or invalid values.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        menuBarValue = defaults.string(forKey: Key.menuBarValue).flatMap(DiskMenuBarValue.init(rawValue:)) ?? .used
        countsPurgeableAsFree = defaults.flag(forKey: Key.countsPurgeableAsFree, default: true)
        activityMode = defaults.string(forKey: Key.activityMode).flatMap(DiskActivityMode.init(rawValue:)) ?? .total
        knownVolumes = StoredJSON.dictionary(String.self, forKey: Key.knownVolumes, in: defaults)
        knownImages = defaults.stringArray(forKey: Key.knownImages) ?? []
    }

    private func store(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        onChange?()
    }
}
