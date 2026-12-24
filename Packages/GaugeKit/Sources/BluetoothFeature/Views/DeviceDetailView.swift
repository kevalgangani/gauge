import GaugeCore
import GaugeUI
import SwiftUI

/// A Bluetooth device's dropdown: its name and level, and for earbuds a row each for the
/// left and right bud and the case.
struct DeviceDetailView: View {
    let devices: DeviceBatteryModel
    /// The device's address.
    let id: String
    /// The name to show while the device is away.
    let name: String
    @Environment(\.warningStates) private var warnings

    var body: some View {
        let device = devices.device(id)
        DropdownContainer {
            DropdownHeader(
                title: LocalizedStringResource("\(device?.name ?? name)"), context: nil,
                value: device.map { Formatters.percent($0.level) }, unit: nil)
        } content: {
            if let device {
                Tile(title: nil) {
                    DeviceBars(devices: devices, device: device)
                    if DeviceBars.isLow(device, devices: devices, warnings: warnings) {
                        WarningLabel(Text(DeviceBlock.state(device, devices: devices, warnings: warnings)))
                    }
                }
            }
        }
    }
}
