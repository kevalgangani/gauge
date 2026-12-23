import Foundation

/// Carries settings saved by 1.7.0 over to the modules of the redesign. It runs once, before
/// anything reads its settings.
///
/// It only adds keys, so going back to 1.7.0 keeps working; the one key it changes is
/// `dropdown.cpu.hidden`. A key that already has a value is never replaced, and data that doesn't
/// read is left as it is.
///
/// The keys are written out here because they describe what 1.7.0 saved, which stays the same
/// whatever the features become.
public enum SettingsMigration {
    /// The version the settings are at once ``run(_:)`` has finished.
    public static let current = 1

    private static let versionKey = "settings.version"

    /// The 1.7.0 module of each Combined reading whose item id doesn't start with its module's id.
    private static let moduleIDByItemID = ["temperature": "sensors", "fans": "sensors"]

    /// Migrates `defaults`, unless they are already at ``current``.
    public static func run(_ defaults: UserDefaults) {
        guard defaults.integer(forKey: versionKey) < current else { return }
        copy("module.cpu.enabled", to: "module.gpu.enabled", in: defaults)
        copy("module.battery.enabled", to: "module.bluetooth.enabled", in: defaults)
        copy("dropdown.cpu.color.gpu", to: "dropdown.gpu.color.gpu", in: defaults)
        hideCoresSection(in: defaults)
        saveCombinedDropdown(in: defaults)
        defaults.set(current, forKey: versionKey)
    }

    /// Copies the value as it is, so the new key reads exactly as the old one does.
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

    /// Saves the modules 1.7.0 stacked in the Combined dropdown when the user never chose them,
    /// so the dropdown stays the same when items move to other modules.
    private static func saveCombinedDropdown(in defaults: UserDefaults) {
        let dropdownKey = "combined.dropdown"
        guard defaults.flag(forKey: "combined.enabled", default: false),
            defaults.object(forKey: dropdownKey) == nil
        else { return }
        var modules: [String] = []
        for entry in (defaults.stringArray(forKey: "combined.entries") ?? []).compactMap(CombinedEntry.init(id:)) {
            let module =
                moduleIDByItemID[entry.templateID] ?? String(entry.templateID.prefix { $0 != "." })
            if !modules.contains(module) { modules.append(module) }
        }
        // With no readings there is nothing to keep, and a saved empty list would stop readings
        // added later from bringing their modules.
        guard !modules.isEmpty else { return }
        defaults.set(modules, forKey: dropdownKey)
    }
}
