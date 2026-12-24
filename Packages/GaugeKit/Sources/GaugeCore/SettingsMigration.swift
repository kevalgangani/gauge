import Foundation

/// Carries settings saved by 1.7.0 over to the modules of the redesign. It runs once, before
/// anything reads its settings.
///
/// It only adds keys, so going back to 1.7.0 keeps working, apart from two it changes:
/// `dropdown.cpu.hidden`, and `combined.entries`, from which it takes the readings of volumes
/// that were no longer in the menu bar. A key that already has a value is otherwise never
/// replaced, and data that doesn't read is left as it is.
///
/// The keys are written out here because they describe what 1.7.0 saved, which stays the same
/// whatever the features become.
public enum SettingsMigration {
    /// The version the settings are at once ``run(_:)`` has finished.
    public static let current = 1

    private static let versionKey = "settings.version"
    private static let devicePrefix = "battery.device."
    private static let volumePrefix = "disk.volume."

    /// The 1.7.0 module of each Combined reading whose item id doesn't start with its module's id.
    /// A `fans` reading on a Mac without fans still counts for Sensors: the settings don't say.
    private static let moduleIDByItemID = ["temperature": "sensors", "fans": "sensors"]

    /// Migrates `defaults`, unless they are already at ``current``.
    public static func run(_ defaults: UserDefaults) {
        run(defaults, upTo: current)
    }

    /// Runs the steps of each version after the saved one, up to `target`.
    static func run(_ defaults: UserDefaults, upTo target: Int) {
        let version = defaults.integer(forKey: versionKey)
        guard version < target else { return }
        if version < 1 { migrateFrom170(defaults) }
        defaults.set(target, forKey: versionKey)
    }

    private static func migrateFrom170(_ defaults: UserDefaults) {
        copy("module.cpu.enabled", to: "module.gpu.enabled", in: defaults)
        copy("module.battery.enabled", to: "module.bluetooth.enabled", in: defaults)
        copy("dropdown.cpu.color.gpu", to: "dropdown.gpu.color.gpu", in: defaults)
        hideCoresSection(in: defaults)
        saveCombinedDropdown(in: defaults)
        removeReadingsOfRemovedVolumes(in: defaults)
    }

    /// 1.7.0 showed nothing for a reading of a volume taken out of the menu bar. Every volume is
    /// an item now, so such a reading would come back.
    private static func removeReadingsOfRemovedVolumes(in defaults: UserDefaults) {
        let key = "combined.entries"
        guard let entries = defaults.stringArray(forKey: key) else { return }
        let kept = entries.filter { id in
            guard let itemID = CombinedEntry(id: id)?.templateID, itemID.hasPrefix(volumePrefix) else { return true }
            return existed(itemID, in: defaults)
        }
        guard kept != entries else { return }
        defaults.set(kept, forKey: key)
        // 1.7.0 drew no Combined item then. With none left it would be given starter readings.
        if kept.isEmpty { defaults.set(true, forKey: "combined.keepsNoReadings") }
    }

    /// Copies the value as it is, so the new key reads exactly as the old one does. A value given
    /// as a launch argument for one run is read too, so a debug run with one saves it.
    private static func copy(_ source: String, to target: String, in defaults: UserDefaults) {
        guard defaults.object(forKey: target) == nil, let value = defaults.object(forKey: source) else { return }
        defaults.set(value, forKey: target)
    }

    /// Turns a switched-off "Show cores" into a hidden Cores section.
    private static func hideCoresSection(in defaults: UserDefaults) {
        let hiddenKey = "dropdown.cpu.hidden"
        let orderKey = "dropdown.cpu.sections"
        let section = "cores"
        guard !defaults.flag(forKey: "cpu.showCores", default: true) else { return }
        let hidden = defaults.stringArray(forKey: hiddenKey)
        guard hidden != nil || defaults.object(forKey: hiddenKey) == nil else { return }
        if hidden?.contains(section) != true {
            defaults.set((hidden ?? []) + [section], forKey: hiddenKey)
        }
        // `DropdownLayout` hides only sections that are in the saved order. Saving this one alone
        // leaves every other section where it is by default.
        if defaults.object(forKey: orderKey) == nil {
            defaults.set([section], forKey: orderKey)
        }
    }

    /// Saves the modules 1.7.0 stacked in the Combined dropdown, when the user never chose them
    /// and a reading now belongs to another module. Otherwise the list keeps following the
    /// readings, as in 1.7.0.
    private static func saveCombinedDropdown(in defaults: UserDefaults) {
        let dropdownKey = "combined.dropdown"
        guard defaults.flag(forKey: "combined.enabled", default: false),
            defaults.object(forKey: dropdownKey) == nil
        else { return }
        let itemIDs = (defaults.stringArray(forKey: "combined.entries") ?? [])
            .compactMap { CombinedEntry(id: $0)?.templateID }
            .filter { existed($0, in: defaults) }
        // The GPU and Bluetooth devices are the items that left their module.
        guard itemIDs.contains(where: { $0 == "cpu.gpu" || $0.hasPrefix(devicePrefix) }) else { return }
        var modules: [String] = []
        for itemID in itemIDs {
            let module = moduleIDByItemID[itemID] ?? String(itemID.prefix { $0 != "." })
            if !modules.contains(module) { modules.append(module) }
        }
        defaults.set(modules, forKey: dropdownKey)
    }

    /// Whether 1.7.0 had the item of a Combined reading. A volume's or device's item existed only
    /// while it was in the menu bar, but its reading stayed in Combined after it was removed.
    private static func existed(_ itemID: String, in defaults: UserDefaults) -> Bool {
        guard itemID.hasPrefix(volumePrefix) || itemID.hasPrefix(devicePrefix) else { return true }
        return defaults.flag(forKey: "item.\(itemID).enabled", default: false)
    }
}
