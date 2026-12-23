import Foundation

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

    /// What is known of the last alert sent for the item `itemID`, or nil.
    public func alertRecord(itemID: String) -> AlertRecord? {
        guard let lastSent = defaults.object(forKey: Self.alertLastSentKey(itemID)) as? Date else { return nil }
        return AlertRecord(
            lastSent: lastSent, hasReturned: defaults.flag(forKey: Self.alertHasReturnedKey(itemID), default: false))
    }

    /// Persists what is known of the last alert sent for the item `itemID`; nil forgets it.
    public func setAlertRecord(_ record: AlertRecord?, itemID: String) {
        defaults.set(record?.lastSent, forKey: Self.alertLastSentKey(itemID))
        defaults.set(record?.hasReturned, forKey: Self.alertHasReturnedKey(itemID))
    }

    private static func alertLastSentKey(_ itemID: String) -> String { "item.\(itemID).alert.lastSent" }
    private static func alertHasReturnedKey(_ itemID: String) -> String { "item.\(itemID).alert.hasReturned" }
    private static func alertEnabledKey(_ itemID: String) -> String { "item.\(itemID).alert.enabled" }
}
