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

    /// One part of the device's battery: an earbud or the case, or the whole device (no label).
    struct Row: Equatable {
        let label: LocalizedStringResource?
        let level: Double
    }

    /// The device's levels: Left, Right and Case for earbuds that report them, otherwise
    /// the device's one battery.
    static func rows(_ device: DeviceBattery) -> [Row] {
        let parts: [(LocalizedStringResource, Double?)] = [
            (LocalizedStringResource("Left", bundle: .bluetoothFeature), device.left),
            (LocalizedStringResource("Right", bundle: .bluetoothFeature), device.right),
            (LocalizedStringResource("Case", bundle: .bluetoothFeature), device.caseLevel),
        ]
        let buds = parts.compactMap { label, level in level.map { Row(label: label, level: $0) } }
        guard device.main == nil, !buds.isEmpty else { return [Row(label: nil, level: device.level)] }
        return buds
    }

    var body: some View {
        let device = devices.device(id)
        DropdownContainer {
            DropdownHeader(
                title: LocalizedStringResource("\(device?.name ?? name)"), context: nil,
                value: device.map { Formatters.percent($0.level) }, unit: nil)
        } content: {
            if let device {
                Tile(title: LocalizedStringResource("Battery", bundle: .bluetoothFeature)) {
                    ForEach(Array(Self.rows(device).enumerated()), id: \.offset) { _, row in
                        DeviceLevelRow(
                            name: row.label.map { Text($0) } ?? Text(verbatim: device.name), level: row.level)
                    }
                }
            }
        }
    }
}
