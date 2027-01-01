import Foundation
import GaugeUI

/// The icon in the menu bar.
extension Clipboard: MenuBarTool {
    /// Whether the icon is there while the tool is on.
    public var isInMenuBar: Bool {
        get { settings.showsInMenuBar }
        set { settings.showsInMenuBar = newValue }
    }

    /// Its place in the menu bar order.
    public var menuBarID: String { "tool.clipboard" }

    /// The tool's icon in Settings too.
    public var menuBarSymbolName: String { "clipboard" }

    /// The icon's name.
    public var menuBarTitle: LocalizedStringResource { LocalizedStringResource("Clipboard", bundle: .clipboardFeature) }

    /// The menu's lines: none until there is a history to show. The app adds the one that opens Settings.
    public var menu: [ToolMenuEntry] { [] }
}
