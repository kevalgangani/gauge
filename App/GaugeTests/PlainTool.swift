import GaugeUI
import Observation
import SwiftUI

/// A tool with an icon in the menu bar and nothing behind it.
@MainActor
@Observable
final class PlainTool: MenuBarTool {
    var isEnabled = false
    var tabs: [SettingsToolTab] { [] }
    func apply() {}
    var isInMenuBar = true
    let menuBarID = "tool.plain"
    let menuBarSymbolName = "text.viewfinder"
    let menuBarTitle: LocalizedStringResource = "Copy Text"
    var menu: [ToolMenuEntry] = []
}
