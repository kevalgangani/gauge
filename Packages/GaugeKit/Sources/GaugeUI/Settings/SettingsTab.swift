import Foundation

/// A tab of a module's Settings page.
public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    /// The items in the menu bar and how they look.
    case menuBar
    /// The dropdown's sections, colours and apps.
    case dropdown
    /// When items turn red and send a notification.
    case alerts
    /// Everything else the module can do.
    case options

    /// Stable identifier, equal to the raw value.
    public var id: String { rawValue }
}

extension SettingsTab {
    /// The tab a link in a section's note leads to (``DropdownSection/note``): `tab:options`, with
    /// the tab's raw value. Nil for any other link.
    public init?(link: URL) {
        guard Self.isLink(link) else { return nil }
        self.init(rawValue: String(link.absoluteString.dropFirst("tab:".count)))
    }

    /// Whether `link` is meant for a tab, even for one that there isn't.
    public static func isLink(_ link: URL) -> Bool { link.scheme?.lowercased() == "tab" }
}

/// A group of a Settings page that the app builds, where a feature can add rows of its own; see
/// ``Feature/settingsRows(in:)``.
public enum SettingsRowGroup: Hashable, Sendable {
    /// "Contents" on the Dropdown tab, above the colours and the app shortcuts: what the dropdown
    /// shows, such as how many processes.
    case dropdownContents
    /// "Options for <item>" on the Menu Bar tab, below the item's look, or a group with the item's
    /// name while it isn't in the menu bar. `itemID` is the ``MenuBarItem/id`` of the item Settings
    /// lists; one presented as a style of another (``MenuBarItem/presentedUnder``) has the other
    /// one's rows.
    case itemOptions(itemID: String)
    /// "Shortcuts" on the Options tab, below the row of the shortcut with this
    /// ``FeatureShortcut/id``: what belongs to it, such as what it moves between. Write the id once, as a
    /// constant for the shortcut and for its rows: the app asks only for shortcuts there are, so rows
    /// for a misspelt one are never shown.
    case shortcut(id: String)
}
