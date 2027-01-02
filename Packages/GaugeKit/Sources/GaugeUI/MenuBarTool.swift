import Foundation

/// A ``SettingsTool`` with an icon of its own in the menu bar. A click opens its menu, or runs its
/// ``primaryAction`` if it has one.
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
    /// What a click on the icon does; the menu then opens on a right click or Control-click. Nil, the default, for
    /// a tool whose menu opens on any click. Whether there is one is read when the icon comes up.
    var primaryAction: (@MainActor () -> Void)? { get }
    /// Whether the icon is dimmed, as when the tool is on but can't do its work now. Observable, as `isInMenuBar`
    /// is. False by default.
    var isMenuBarDimmed: Bool { get }
}

extension MenuBarTool {
    /// None: a click opens the menu.
    public var primaryAction: (@MainActor () -> Void)? { nil }
    /// Never dimmed.
    public var isMenuBarDimmed: Bool { false }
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
