import GaugeCore
import GaugeUI
import SwiftUI

/// The devices tile of the Bluetooth dropdown: every connected device with its level.
struct BluetoothDevicesTile: View {
    let devices: [DeviceBattery]

    var body: some View {
        Tile(title: LocalizedStringResource("Devices", bundle: .bluetoothFeature)) {
            ForEach(devices) { device in
                DeviceLevelRow(name: Text(verbatim: device.name), level: device.level)
            }
        }
    }
}
