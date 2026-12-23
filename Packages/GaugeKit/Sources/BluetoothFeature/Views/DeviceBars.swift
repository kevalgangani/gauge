import GaugeCore
import GaugeUI
import SwiftUI

/// A device's batteries, a bar each: Left, Right and Case for earbuds that report them,
/// otherwise the device's one battery. A low one is red.
struct DeviceBars: View {
    let devices: DeviceBatteryModel
    let device: DeviceBattery

    /// One part of the device's battery: an earbud or the case, or the whole device.
    struct Row: Equatable {
        let label: LocalizedStringResource
        let level: Double
    }

    static func rows(_ device: DeviceBattery) -> [Row] {
        let parts: [(LocalizedStringResource, Double?)] = [
            (LocalizedStringResource("Left", bundle: .bluetoothFeature), device.left),
            (LocalizedStringResource("Right", bundle: .bluetoothFeature), device.right),
            (LocalizedStringResource("Case", bundle: .bluetoothFeature), device.caseLevel),
        ]
        let buds = parts.compactMap { label, level in level.map { Row(label: label, level: $0) } }
        guard device.main == nil, !buds.isEmpty else {
            return [Row(label: LocalizedStringResource("Battery", bundle: .bluetoothFeature), level: device.level)]
        }
        return buds
    }

    /// Whether any of the device's bars is low.
    static func isLow(_ device: DeviceBattery, devices: DeviceBatteryModel) -> Bool {
        rows(device).contains { devices.isLow($0.level) }
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(Self.rows(device).enumerated()), id: \.offset) { _, row in
                let isLow = devices.isLow(row.level)
                BarRow(
                    inline: String(localized: row.label), value: Formatters.percent(row.level), fraction: row.level,
                    color: isLow ? .red : GaugeColor.battery
                )
                // Red alone doesn't say which earbud or case it is.
                .accessibilityValue(isLow ? Text("Low", bundle: .module) : Text(verbatim: ""))
            }
        }
    }
}
