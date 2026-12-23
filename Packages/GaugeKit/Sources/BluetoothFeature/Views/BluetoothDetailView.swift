import GaugeUI
import SwiftUI

/// The Bluetooth dropdown: every connected device with its batteries.
struct BluetoothDetailView: View {
    let devices: DeviceBatteryModel
    /// The user's section order, colours and apps row.
    let customization: DropdownCustomization

    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        SectionedDropdown(
            customization: customization, sections: BluetoothDropdown.sections,
            present: [DropdownSection.overview.id]
        ) {
            DropdownHeader(title: BluetoothMonitor.displayName, context: nil, values: [])
        } section: { id in
            if id == DropdownSection.overview.id { overview }
        }
    }

    private var overview: some View {
        // In a Combined summary the blocks have no space of their own.
        VStack(spacing: isSummary ? 8 : 0) {
            if devices.connected.isEmpty {
                Tile(title: nil) {
                    Text("Connected Bluetooth devices that report a battery appear here.", bundle: .module)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ForEach(devices.connected) { device in
                    Tile(title: nil, isSetOffFromHeader: true) { DeviceBlock(devices: devices, device: device) }
                }
            }
        }
    }
}
