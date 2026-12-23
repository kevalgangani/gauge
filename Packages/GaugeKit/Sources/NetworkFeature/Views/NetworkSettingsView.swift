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
    static func publicAddressFootnote(_ service: PublicAddressService) -> LocalizedStringResource {
        switch service {
        case .freeIPAPI:
            LocalizedStringResource(
                """
                Gauge asks freeipapi.com for your public addresses every 10 minutes and when your network \
                changes, and api64.ipify.org for the IPv6 address only when freeipapi.com can't answer.
                """,
                bundle: .networkFeature)
        case .ipinfo:
            LocalizedStringResource(
                "Gauge asks ipinfo.io for your public addresses every 10 minutes and when your network changes.",
                bundle: .networkFeature)
        case .ipify:
            LocalizedStringResource(
                """
                Gauge asks ipify.org for your public addresses every 10 minutes and when your network changes. \
                It doesn't say where they are.
                """,
                bundle: .networkFeature)
        }
    }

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
            Text(Self.publicAddressFootnote(preferences.publicAddressService))
        }
        SettingsPicker(selection: $preferences.publicAddressService) {
            ForEach(PublicAddressService.allCases, id: \.self) { service in
                Text(verbatim: service.name).tag(service)
            }
        } label: {
            Text("Service", bundle: .module)
        }
        .disabled(!preferences.showPublicAddress)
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
