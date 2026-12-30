import Foundation

/// A ``SettingsTool`` with an icon of its own in the menu bar, whose click opens a menu.
@MainActor
public protocol MenuBarTool: SettingsTool {
    /// Whether the icon is in the menu bar while the tool is on. Observable, as `isEnabled` must be too: the icon
    /// comes and goes with them.
    var isInMenuBar: Bool { get set }
    /// The icon's id in the saved menu bar order: never change it.
    var menuBarID: String { get }
    /// The icon.
    var menuBarSymbolName: String { get }
    /// What VoiceOver calls the icon.
    var menuBarTitle: LocalizedStringResource { get }
    /// The menu's lines, read each time it opens. The app adds the one that opens Settings.
    var menu: [ToolMenuEntry] { get }
}

/// One line of a ``MenuBarTool``'s menu.
public enum ToolMenuEntry {
    /// A line that does something. The menu shows the keys recorded for the ``FeatureShortcut`` with
    /// `shortcutID` next to it, if there are any.
    case action(title: String, shortcutID: String? = nil, run: @MainActor () -> Void)
    /// The name of the lines below it.
    case header(String)
    /// A line between two groups.
    case separator
}
