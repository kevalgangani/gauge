import AppKit
import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// Network's groups on the Options tab: what the rates count and how they are written, and
/// which addresses and names are shown.
struct NetworkOptionsView: View {
    @Bindable var preferences: NetworkPreferences
    let locationAccess: any LocationAccess
    /// The adapters known now, for "Count speed on".
    let ports: [HardwarePort]
    /// Opens a System Settings pane; tests replace it.
    var openPane: @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) }

    /// System Settings › Privacy & Security › Location Services.
    static let locationPrivacyURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!

    /// The note under the public address switch, naming the service Gauge asks and when.
    static let publicAddressFootnote = LocalizedStringResource(
        """
        Asks \(GeoJSClient.name) every 10 minutes and when your network changes. The IPv6 address is read \
        from this Mac when possible. The menu bar item “Country” needs this.
        """,
        bundle: .networkFeature)

    /// Said while the Wi-Fi name is wanted and Location access is off.
    static let locationOffNote = LocalizedStringResource(
        """
        Location access is off for Gauge. Turn it on in System Settings.
        """,
        bundle: .networkFeature)

    private static let logger = Log.logger(category: "network")

    /// Whether to show the "Location access is off" note. Location is asked about only
    /// while the Wi-Fi name is on, so turning it off never touches Core Location.
    var showsLocationOffNote: Bool {
        preferences.showWiFiName && locationAccess.isDenied
    }

    /// The BSD names "Count speed on" offers: each Wi-Fi and Ethernet adapter System Settings
    /// lists, and the saved one even while it is unplugged.
    static func interfaceChoices(ports: [HardwarePort], saved: String?) -> [HardwarePort] {
        var choices = ports.filter { ($0.kind == .wifi || $0.kind == .ethernet) && $0.hasNetworkService }
        if let saved, !choices.contains(where: { $0.bsdName == saved }) {
            choices.append(HardwarePort(bsdName: saved, displayName: saved, kind: .other))
        }
        return choices
    }

    var body: some View {
        Section {
            speedScope
            units
            Picker(selection: $preferences.rateDecimals) {
                Text(String(localized: "decimals.automatic", defaultValue: "Automatic", bundle: .module))
                    .tag(Int?.none)
                ForEach(NetworkPreferences.decimalChoices, id: \.self) { count in
                    Text(count, format: .number).tag(Int?.some(count))
                }
            } label: {
                Text("Decimal places", bundle: .module)
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Speeds", bundle: .module)
        }
        addresses
    }

    private var speedScope: some View {
        SettingsPicker(selection: $preferences.speedScope) {
            Text("All adapters", bundle: .module).tag(SpeedScope.all)
            Text(String(localized: "speedScope.automatic", defaultValue: "Automatic", bundle: .module))
                .tag(SpeedScope.automatic)
            Divider()
            ForEach(Self.interfaceChoices(ports: ports, saved: preferences.rateInterface), id: \.bsdName) { port in
                Text(verbatim: AddressesPresentation.interfaceName(port.bsdName, ports: ports))
                    .tag(SpeedScope.adapter(port.bsdName))
            }
        } label: {
            Text("Count speed on", bundle: .module)
            Text("Every Wi-Fi and Ethernet adapter, the main one, or one you choose.", bundle: .module)
        }
    }

    private var units: some View {
        SettingsPicker(selection: $preferences.rateUnit) {
            Text(String(localized: "units.automatic", defaultValue: "Automatic", bundle: .module))
                .tag(RateUnit.automatic)
            Text(verbatim: RateText.byteSymbol(.kilobytes)).tag(RateUnit.kilobytes)
            Text(verbatim: RateText.byteSymbol(.megabytes)).tag(RateUnit.megabytes)
            Divider()
            Text("Automatic (bits)", bundle: .module).tag(RateUnit.bitsAutomatic)
            Text(verbatim: BitRateUnit.megabits.symbol()).tag(RateUnit.megabits)
        } label: {
            Text("Units", bundle: .module)
            Text("In bytes, or in bits such as \(BitRateUnit.megabits.symbol()).", bundle: .module)
        }
    }

    private var addresses: some View {
        Section {
            Toggle(isOn: $preferences.showPublicAddress) {
                Text("Show public IP address", bundle: .module)
                Text(Self.publicAddressFootnote)
            }
            Toggle(isOn: $preferences.showWiFiName) {
                Text("Show Wi-Fi network name", bundle: .module)
                Text(
                    "Needs Location permission, only to show this name. Gauge never reads or stores where you are.",
                    bundle: .module)
            }
            if showsLocationOffNote {
                PermissionRow(
                    Text(Self.locationOffNote), button: Text("Open Privacy Settings", bundle: .module)
                ) { openLocationPrivacySettings() }
            }
        } header: {
            Text("Addresses", bundle: .module)
        }
    }

    private func openLocationPrivacySettings() {
        guard !openPane(Self.locationPrivacyURL) else { return }
        Self.logger.error("Couldn't open the Location Services privacy pane")
    }
}

/// Network's rows in the Dropdown tab's "Contents": the graph's look, whether processes are
/// listed by app, and whether adapters without a connection are listed.
struct NetworkContentsRows: View {
    @Bindable var preferences: NetworkPreferences

    var body: some View {
        Picker(selection: $preferences.graphLayout) {
            Text("Centred", bundle: .module).tag(TrafficGraphLayout.centred)
            Text("Overlaid", bundle: .module).tag(TrafficGraphLayout.overlaid)
        } label: {
            Text("Graph", bundle: .module)
        }
        .pickerStyle(.segmented)
        ProcessOptionsRows(
            preferences.processes, title: LocalizedStringResource("Top processes", bundle: .networkFeature),
            showsCount: false)
        Toggle(isOn: $preferences.showInactiveAdapters) {
            Text("Show adapters that aren't connected", bundle: .module)
        }
    }
}
