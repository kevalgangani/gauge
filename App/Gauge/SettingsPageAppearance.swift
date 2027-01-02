import GaugeUI
import SwiftUI

/// How a Settings page is shown in the sidebar: its icon, its name and a line that says what it is for.
@MainActor
struct SettingsPageAppearance {
    let title: Text
    let symbolName: String
    let tint: Color
    let description: Text

    static let general = SettingsPageAppearance(
        title: Text("General"), symbolName: "gauge.general", tint: .gray,
        description: Text("Startup, update frequency, units, menu bar order, history and shortcuts."))

    static let combined = SettingsPageAppearance(
        title: Text("Combined"), symbolName: "gauge.combined", tint: .indigo,
        description: Text("One menu bar item that shows several readings side by side. Saves room next to the notch."))

    static let appSwitcher = SettingsPageAppearance(
        title: Text("App Switcher"), symbolName: "rectangle.on.rectangle", tint: .purple,
        description: Text("Switch between apps and windows with ⌘Tab, with previews."))

    static let copyText = SettingsPageAppearance(
        title: Text("Copy Text"), symbolName: "text.viewfinder", tint: .teal,
        description: Text("Choose an area of the screen, and its text is on the clipboard."))

    static let clipboard = SettingsPageAppearance(
        title: Text("Clipboard"), symbolName: "clipboard",
        tint: Color(red: 224 / 255, green: 138 / 255, blue: 0),
        description: Text("Everything you copy, to find and paste again. It stays on this Mac."))

    static let about = SettingsPageAppearance(
        title: Text("About"), symbolName: "gauge.about", tint: .gray,
        description: Text("Version, licence, source code and updates."))

    /// The page of the tool with `menuBarID`, as ``SettingsDestination/Page/tool(_:)`` has it.
    static func tool(_ menuBarID: String) -> SettingsPageAppearance {
        SettingsDestination.Page.tool(menuBarID) == .clipboard ? .clipboard : .copyText
    }

    /// A menu bar item, as the item describes itself.
    static func item(_ item: MenuBarItem) -> SettingsPageAppearance {
        SettingsPageAppearance(
            title: Text(item.title), symbolName: item.symbolName, tint: item.tint, description: Text(item.summary))
    }

    /// A module's page, as the feature describes itself.
    static func module(_ feature: any Feature) -> SettingsPageAppearance {
        let module = type(of: feature)
        return SettingsPageAppearance(
            title: Text(module.displayName), symbolName: module.symbolName, tint: module.tint,
            description: Text(module.summary))
    }
}
