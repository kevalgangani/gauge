import GaugeUI
import SwiftUI

/// The Bluetooth dropdown: every connected device with its level.
struct BluetoothDetailView: View {
    let devices: DeviceBatteryModel
    /// The user's section order, colours and apps row.
    let customization: DropdownCustomization

    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        DropdownContainer {
            DropdownHeader(title: BluetoothMonitor.displayName, context: nil, value: nil, unit: nil)
        } content: {
            ForEach(DropdownSummary.tiles(customization.visibleSectionIDs, isSummary: isSummary), id: \.self) {
                section($0)
            }
        }
        .environment(\.dropdownPalette, customization.palette)
    }

    @ViewBuilder
    private func section(_ id: String) -> some View {
        switch id {
        case "overview":
            if devices.connected.isEmpty {
                Text("Connected Bluetooth devices that report a battery appear here.", bundle: .module)
                    .foregroundStyle(.secondary)
            } else {
                BluetoothDevicesTile(devices: devices.connected)
            }
        case DropdownSection.appsID:
            if !customization.apps.isEmpty { DropdownAppsTile(bundleIDs: customization.apps) }
        default: EmptyView()
        }
    }
}
