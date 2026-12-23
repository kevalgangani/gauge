import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

/// Network's rows in the Settings page's Dropdown group: which adapters to list, whether to
/// list processes by app, to reveal the Wi-Fi name and to look up the public addresses.
struct NetworkSettingsView: View {
    @Bindable var preferences: NetworkPreferences
    let locationAccess: any LocationAccess

    /// System Settings › Privacy & Security › Location Services.
    static let locationPrivacyURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!

    /// The note under the Wi-Fi name switch, explaining the Location prompt.
    private static let wiFiNameFootnote = LocalizedStringResource(
        "macOS asks for Location permission to reveal the Wi-Fi name. Gauge never uses or stores your location.",
        bundle: .networkFeature)

    /// The note under the public address switch, naming the service Gauge asks and when.
    static let publicAddressFootnote = LocalizedStringResource(
        """
        Gauge asks \(GeoJSClient.name) for your public address every 10 minutes and when your network changes. \
        The IPv6 address is read from this Mac when possible.
        """,
        bundle: .networkFeature)

    /// The note shown when the name is on but Location is off for Gauge.
    private static let locationOffFootnote = LocalizedStringResource(
        "Location access is off for Gauge. Turn it on in System Settings › Privacy & Security › Location Services.",
        bundle: .networkFeature)

    private static let logger = Log.logger(category: "network")

    /// Whether to show the "Location access is off" note. Location is asked about only
    /// while the Wi-Fi name is on, so turning it off never touches Core Location.
    var showsLocationOffNote: Bool {
        preferences.showWiFiName && locationAccess.isDenied
    }

    var body: some View {
        Toggle(isOn: $preferences.showInactiveAdapters) {
            Text("Show adapters that aren't connected", bundle: .module)
        }
        Toggle(isOn: $preferences.groupsProcesses) {
            Text("Group by app", bundle: .module)
            Text("Processes lists each app once, with its helpers added in.", bundle: .module)
        }
        Toggle(isOn: $preferences.showWiFiName) {
            Text("Show Wi-Fi network name", bundle: .module)
            Text(Self.wiFiNameFootnote)
        }
        if showsLocationOffNote {
            locationOffRow
        }
        Toggle(isOn: $preferences.showPublicAddress) {
            Text("Show public IP address", bundle: .module)
            Text(Self.publicAddressFootnote)
        }
    }

    private var locationOffRow: some View {
        LabeledContent {
            Button {
                Self.openLocationPrivacySettings()
            } label: {
                Text("Open Privacy Settings", bundle: .module)
            }
        } label: {
            Text(Self.locationOffFootnote)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private static func openLocationPrivacySettings() {
        guard !NSWorkspace.shared.open(locationPrivacyURL) else { return }
        logger.error("Couldn't open the Location Services privacy pane")
    }
}
