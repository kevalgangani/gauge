import Foundation

/// The Combined menu bar item's settings.
///
/// Keys: `combined.enabled` (off by default), `combined.entries` (``CombinedEntry`` ids in
/// order), `combined.dropdown` (module ids in order; absent for the default) and, per entry,
/// `combined.entry.<entry id>.showValue`, `.color`, `.graphWidth`, `.textSize` and `.textWeight`.
extension SettingsStore {
    /// Whether the Combined item is on. Defaults to off.
    public var isCombinedEnabled: Bool {
        get { defaults.flag(forKey: Self.combinedEnabledKey, default: false) }
        set { defaults.set(newValue, forKey: Self.combinedEnabledKey) }
    }

    /// The readings of the Combined item, left to right. Unreadable ids and repeats are dropped.
    public var combinedEntries: [CombinedEntry] {
        get {
            var seen: Set<String> = []
            return (defaults.stringArray(forKey: Self.combinedEntriesKey) ?? [])
                .compactMap(CombinedEntry.init(id:))
                .filter { seen.insert($0.id).inserted }
        }
        set { defaults.set(newValue.map(\.id), forKey: Self.combinedEntriesKey) }
    }

    /// Whether Combined, with no reading saved, stays as it is instead of being given starter
    /// readings: the migration found only readings 1.7.0 didn't show.
    public var keepsNoCombinedReadings: Bool {
        get { defaults.bool(forKey: Self.combinedKeepsNoReadingsKey) }
        set { defaults.set(newValue, forKey: Self.combinedKeepsNoReadingsKey) }
    }

    /// The modules the Combined dropdown stacks, top to bottom; nil until the user picks them.
    public var combinedDropdownModules: [FeatureID]? {
        get { defaults.stringArray(forKey: Self.combinedDropdownKey)?.map(FeatureID.init(rawValue:)) }
        set {
            if let newValue {
                defaults.set(newValue.map(\.rawValue), forKey: Self.combinedDropdownKey)
            } else {
                defaults.removeObject(forKey: Self.combinedDropdownKey)
            }
        }
    }

    /// Whether the entry's graph, ring or bar shows its value. Defaults to false.
    public func combinedShowValue(entryID: String) -> Bool {
        defaults.bool(forKey: Self.combinedEntryPrefix(entryID) + ".showValue")
    }

    /// Persists whether the entry shows its value.
    public func setCombinedShowValue(_ isOn: Bool, entryID: String) {
        defaults.set(isOn, forKey: Self.combinedEntryPrefix(entryID) + ".showValue")
    }

    /// The entry's colour, graph width and text; ``MenuBarAppearance/standard`` when never set.
    public func combinedAppearance(entryID: String) -> MenuBarAppearance {
        appearance(keyPrefix: Self.combinedEntryPrefix(entryID))
    }

    /// Persists the entry's look.
    public func setCombinedAppearance(_ appearance: MenuBarAppearance, entryID: String) {
        setAppearance(appearance, keyPrefix: Self.combinedEntryPrefix(entryID))
    }

    /// Gives the entry `newID` the look of `oldID`, which loses it, when a reading changes style.
    public func moveCombinedEntrySettings(from oldID: String, to newID: String) {
        guard oldID != newID else { return }
        setCombinedShowValue(combinedShowValue(entryID: oldID), entryID: newID)
        setCombinedAppearance(combinedAppearance(entryID: oldID), entryID: newID)
        removeCombinedEntrySettings(entryID: oldID)
    }

    /// Removes the entry's own look, after it left the Combined item.
    public func removeCombinedEntrySettings(entryID: String) {
        defaults.removeObject(forKey: Self.combinedEntryPrefix(entryID) + ".showValue")
        setAppearance(.standard, keyPrefix: Self.combinedEntryPrefix(entryID))
    }

    private static let combinedEnabledKey = "combined.enabled"
    private static let combinedEntriesKey = "combined.entries"
    private static let combinedDropdownKey = "combined.dropdown"
    private static let combinedKeepsNoReadingsKey = "combined.keepsNoReadings"

    private static func combinedEntryPrefix(_ entryID: String) -> String { "combined.entry.\(entryID)" }
}
