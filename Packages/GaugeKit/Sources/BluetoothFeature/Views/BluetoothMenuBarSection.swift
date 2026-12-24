import SwiftUI

/// Under the items on the Menu Bar tab: how AirPods look, and while no device is known yet, what
/// will appear there.
///
/// Devices are read while it is on the page, so Add Item lists those that connect.
struct BluetoothMenuBarSection: View {
    let devices: DeviceBatteryModel
    @Bindable var preferences: BluetoothPreferences

    var body: some View {
        Section {
            if devices.knownByName.isEmpty {
                Text("Connected Bluetooth devices that report a battery appear here.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
            Toggle(isOn: $preferences.airPodsAsOneItem) {
                Text("AirPods as one item", bundle: .module)
                Text("AirPods show their earbuds and their case on two lines.", bundle: .module)
            }
            // Levels every 2 s, the Bluetooth report when the page opens and then at most every
            // 30 s. On this row, which is always there, so there is one reader.
            .task {
                var forceReport = true
                while !Task.isCancelled {
                    await devices.refresh(forceReport: forceReport)
                    forceReport = false
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
    }
}
