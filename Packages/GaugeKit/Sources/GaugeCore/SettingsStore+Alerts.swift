extension SettingsStore {
    /// Whether the user asked to be notified when the item `itemID` stays past its warning
    /// limit. Off until turned on, whether or not the red warning is on.
    public func alertEnabled(itemID: String) -> Bool {
        defaults.flag(forKey: Self.alertEnabledKey(itemID), default: false)
    }

    /// Persists whether to notify when the item `itemID` stays past its warning limit.
    public func setAlertEnabled(_ isOn: Bool, itemID: String) {
        defaults.set(isOn, forKey: Self.alertEnabledKey(itemID))
    }

    private static func alertEnabledKey(_ itemID: String) -> String { "item.\(itemID).alert.enabled" }
}
