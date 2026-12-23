import GaugeUI
import SwiftUI

/// How a Settings page is shown: its icon in the sidebar and in the page's header card,
/// its name and a one-line description.
@MainActor
struct SettingsPageAppearance {
    let title: Text
    let symbolName: String
    let tint: Color
    let description: Text

    static let general = SettingsPageAppearance(
        title: Text("General"), symbolName: "gauge.general", tint: .gray,
        description: Text("Startup, menu bar order, refresh rate, units and updates."))

    static let combined = SettingsPageAppearance(
        title: Text("Combined"), symbolName: "gauge.combined", tint: .indigo,
        description: Text("One menu bar item that shows several readings side by side. Saves room next to the notch."))

    static let appSwitcher = SettingsPageAppearance(
        title: Text("App Switcher"), symbolName: "rectangle.on.rectangle", tint: .purple,
        description: Text("Switch between apps and windows with ⌘Tab, with previews."))

    static let about = SettingsPageAppearance(
        title: Text("About"), symbolName: "gauge.about", tint: .gray,
        description: Text("Version, licence, source code and updates."))

    /// A menu bar item's page. The colour and description are the app's, so the sidebar
    /// reads as one set like System Settings; an item the app doesn't know yet falls back
    /// to its own tint and summary.
    static func item(_ item: MenuBarItem) -> SettingsPageAppearance {
        SettingsPageAppearance(
            title: Text(item.title), symbolName: item.symbolName,
            tint: tint(itemID: item.id) ?? item.tint,
            description: description(itemID: item.id) ?? Text(item.summary))
    }

    /// A module's page: the feature's name and symbol, with the app's colour and
    /// description for it.
    static func module(_ feature: any Feature) -> SettingsPageAppearance {
        let id = feature.featureID.rawValue
        return SettingsPageAppearance(
            title: Text(type(of: feature).displayName), symbolName: type(of: feature).symbolName,
            tint: moduleTint(featureID: id) ?? feature.settingsPage?.tint ?? .gray,
            description: moduleDescription(featureID: id)
                ?? feature.settingsPage.map { Text($0.summary) }
                ?? Text(verbatim: ""))
    }

    /// A feature's own page, drawn from what the feature gives.
    static func page(_ page: FeatureSettingsPage) -> SettingsPageAppearance {
        SettingsPageAppearance(
            title: Text(page.title), symbolName: page.symbolName, tint: page.tint,
            description: Text(page.summary))
    }

    /// The app's colour for a known menu bar item, also used by the Welcome window.
    static func tint(itemID: String) -> Color? {
        switch itemID {
        case "cpu": .blue
        case "memory", "battery": .green
        case "temperature", "fans": .orange
        case "network": .purple
        case "disk": .gray
        default: nil
        }
    }

    private static func moduleTint(featureID: String) -> Color? {
        switch featureID {
        case "cpu": .blue
        case "memory", "battery": .green
        case "sensors": .orange
        case "network": .purple
        case "disk": .gray
        case "keepAwake": .brown
        default: nil
        }
    }

    private static func moduleDescription(featureID: String) -> Text? {
        switch featureID {
        case "cpu": Text("Processor load, cores and the busiest processes.")
        case "memory": Text("Memory use, pressure and the busiest processes.")
        case "sensors": Text("Temperatures, fan speeds and when they turn red.")
        case "network": Text("Upload and download speeds.")
        case "disk": Text("Startup disk space and mounted volumes.")
        case "battery": Text("Charge level, health, time remaining and Bluetooth devices.")
        case "keepAwake": Text("Keeps the Mac awake for a while, or until you turn it off.")
        default: nil
        }
    }

    private static func description(itemID: String) -> Text? {
        switch itemID {
        case "cpu": Text("Processor load, cores and the busiest processes.")
        case "memory": Text("Memory use, pressure and the busiest processes.")
        case "temperature": Text("The hottest sensor and when it turns red.")
        case "fans": Text("Fan speed and when it turns red.")
        case "network": Text("Upload and download speeds.")
        case "disk": Text("Startup disk space and mounted volumes.")
        case "battery": Text("Charge level, health and time remaining.")
        default: nil
        }
    }
}

/// The first section of every Settings page, like the header of System Settings'
/// General page: the page's icon, name and one line of description, centred.
struct SettingsPageHeader: View {
    /// Space between the icon, the name and the description.
    private static let lineSpacing: CGFloat = 6
    /// Space above and below the header inside its section.
    private static let verticalPadding: CGFloat = 8

    let appearance: SettingsPageAppearance

    var body: some View {
        VStack(spacing: Self.lineSpacing) {
            SidebarIcon(symbolName: appearance.symbolName, tint: appearance.tint, size: .header)
            appearance.title
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            appearance.description
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Self.verticalPadding)
        .accessibilityElement(children: .combine)
    }
}
