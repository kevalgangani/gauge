import GaugeUI
import Observation
import SwiftUI

/// A tool with an icon in the menu bar and nothing behind it.
@MainActor
@Observable
final class PlainTool: MenuBarTool {
    var isEnabled = true
    var tabs: [SettingsToolTab] { [] }
    func apply() {}
    var isInMenuBar = true
    let menuBarID: String
    let menuBarSymbolName = "text.viewfinder"
    let menuBarTitle: LocalizedStringResource = "Copy Text"
    var menu: [ToolMenuEntry] = []
    var primaryAction: (@MainActor () -> Void)?
    var isMenuBarDimmed = false

    init(menuBarID: String = "tool.plain") {
        self.menuBarID = menuBarID
    }
}
