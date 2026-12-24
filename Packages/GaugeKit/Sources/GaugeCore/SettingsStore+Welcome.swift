import Foundation

/// What the Welcome window remembers: turning a module off there hides all its items at once, and
/// turning it on again brings back the same ones.
extension SettingsStore {
    private static func hiddenKey(_ id: FeatureID) -> String { "welcome.hidden.\(id.rawValue)" }

    /// The items of the module `id` that Welcome hid together, empty when it hid none since the
    /// module was last turned on there.
    public func itemsHiddenByWelcome(_ id: FeatureID) -> [String] {
        defaults.stringArray(forKey: Self.hiddenKey(id)) ?? []
    }

    /// Remembers the items of the module `id` that Welcome hides; empty forgets them.
    public func setItemsHiddenByWelcome(_ items: [String], _ id: FeatureID) {
        if items.isEmpty {
            defaults.removeObject(forKey: Self.hiddenKey(id))
        } else {
            defaults.set(items, forKey: Self.hiddenKey(id))
        }
    }
}
