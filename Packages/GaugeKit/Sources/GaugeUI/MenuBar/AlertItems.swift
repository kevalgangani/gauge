import GaugeCore

extension MenuBarItem {
    /// Whether the user asked to be notified when this item stays past its warning limit. Items
    /// that share a warning share this too (``warningSettingsID``).
    public func isAlertOn(in settings: SettingsStore) -> Bool {
        warningRule != nil && settings.alertEnabled(itemID: warningSettingsID)
    }
}

extension Feature {
    /// The feature's items whose alert is on, in the menu bar or not. An item that is gone, such
    /// as a disk no longer chosen, or one that isn't watched, such as a device not chosen, isn't
    /// among them, so its saved alert does nothing until it is back. While its module is on, a
    /// feature with any keeps running.
    public func alertItems(in settings: SettingsStore) -> [MenuBarItem] {
        menuBarItems.filter { $0.isWatched && $0.isAlertOn(in: settings) }
    }
}
