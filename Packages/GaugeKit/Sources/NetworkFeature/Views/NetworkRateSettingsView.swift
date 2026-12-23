import GaugeUI
import SwiftUI
import SystemKit

/// Network's rate rows in the Settings page's Options: which adapters the rates count, the
/// unit and decimals they are written with, BSD names in the Interfaces tile, and how the
/// traffic graph is drawn.
struct NetworkRateSettingsView: View {
    @Bindable var preferences: NetworkPreferences
    /// The adapters known now, for the interface picker.
    let ports: [HardwarePort]

    /// The BSD names the interface picker offers: each Wi-Fi and Ethernet adapter System
    /// Settings lists, and the saved one even while it is unplugged.
    static func interfaceChoices(ports: [HardwarePort], saved: String?) -> [HardwarePort] {
        var choices = ports.filter { ($0.kind == .wifi || $0.kind == .ethernet) && $0.hasNetworkService }
        if let saved, !choices.contains(where: { $0.bsdName == saved }) {
            choices.append(HardwarePort(bsdName: saved, displayName: saved, kind: .other))
        }
        return choices
    }

    var body: some View {
        Toggle(isOn: $preferences.addsAllInterfaces) {
            Text("Add up all interfaces", bundle: .module)
            Text("The rates count every Wi-Fi and Ethernet adapter. Off, only the primary interface.", bundle: .module)
        }
        SettingsPicker(selection: $preferences.rateInterface) {
            Text("Automatic", bundle: .module).tag(String?.none)
            ForEach(Self.interfaceChoices(ports: ports, saved: preferences.rateInterface), id: \.bsdName) { port in
                Text(verbatim: AddressesPresentation.interfaceName(port.bsdName, ports: ports))
                    .tag(String?.some(port.bsdName))
            }
        } label: {
            Text("Primary interface", bundle: .module)
        }
        .disabled(preferences.addsAllInterfaces)
        SettingsPicker(selection: $preferences.rateUnit) {
            Text("Automatic", bundle: .module).tag(RateUnit.automatic)
            Text(verbatim: "kB/s").tag(RateUnit.kilobytes)
            Text(verbatim: "MB/s").tag(RateUnit.megabytes)
            Divider()
            Text("Automatic (bits)", bundle: .module).tag(RateUnit.bitsAutomatic)
            Text(verbatim: "Mbps").tag(RateUnit.megabits)
        } label: {
            Text("Units", bundle: .module)
        }
        SettingsPicker(selection: $preferences.rateDecimals) {
            Text("Automatic", bundle: .module).tag(Int?.none)
            ForEach(NetworkPreferences.decimalChoices, id: \.self) { count in
                Text(count, format: .number).tag(Int?.some(count))
            }
        } label: {
            Text("Decimal places", bundle: .module)
        }
        Toggle(isOn: $preferences.showBSDNames) {
            Text("Show BSD names", bundle: .module)
            Text("Name adapters as \"Wi-Fi (en0)\" in the Interfaces tile.", bundle: .module)
        }
        SettingsPicker(selection: $preferences.graphLayout) {
            Text("Centred", bundle: .module).tag(TrafficGraphLayout.centred)
            Text("Overlaid", bundle: .module).tag(TrafficGraphLayout.overlaid)
        } label: {
            Text("Graph", bundle: .module)
        }
    }
}
