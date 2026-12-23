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

    /// A feature's own page, drawn from what the feature gives.
    static func page(_ page: FeatureSettingsPage) -> SettingsPageAppearance {
        SettingsPageAppearance(
            title: Text(page.title), symbolName: page.symbolName, tint: page.tint,
            description: Text(page.summary))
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
