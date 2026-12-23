import GaugeCore
import GaugeUI
import SwiftUI

/// "Batteries in the Menu Bar": every connected Bluetooth device and every chosen one, each
/// with a switch that shows it in the menu bar.
struct DevicesSettingsSection: View {
    let devices: DeviceBatteryModel

    var body: some View {
        Section {
            let rows = DeviceSettingsRows.rows(devices: devices)
            if rows.isEmpty {
                Text(
                    LocalizedStringResource(
                        "Connected Bluetooth devices that report a battery appear here.", bundle: .bluetoothFeature)
                )
                .foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                DeviceSwitchRow(row: row, isOn: chosenBinding(row.id))
            }
        } header: {
            Text(LocalizedStringResource("Batteries in the Menu Bar", bundle: .bluetoothFeature))
        } footer: {
            Text(LocalizedStringResource("Turn a battery on to show it in the menu bar.", bundle: .bluetoothFeature))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        // Devices are read while the page is open: levels every 2 s, the Bluetooth report
        // when the page opens and then at most every 30 s.
        .task {
            var forceReport = true
            while !Task.isCancelled {
                await devices.refresh(forceReport: forceReport)
                forceReport = false
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func chosenBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { devices.isChosen(id) }, set: { devices.setChosen($0, id) })
    }
}

/// A device's icon and name, its level or "Not Connected", and its switch.
private struct DeviceSwitchRow: View {
    let row: DeviceRowContent
    let isOn: Binding<Bool>

    var body: some View {
        let isConnected = row.level != nil
        Toggle(isOn: isOn) {
            HStack(spacing: 8) {
                SidebarIcon(symbolName: row.symbolName, tint: .blue)
                    .saturation(isConnected ? 1 : 0)
                    .opacity(isConnected ? 1 : 0.6)
                Text(verbatim: row.name)
                    .lineLimit(1)
                    .foregroundStyle(isConnected ? .primary : .secondary)
                Spacer()
                if let level = row.level {
                    Text(verbatim: Formatters.percent(level)).monospacedDigit().foregroundStyle(.secondary)
                } else {
                    Text(LocalizedStringResource("Not Connected", bundle: .bluetoothFeature)).foregroundStyle(
                        .secondary)
                }
            }
        }
    }
}
