import GaugeCore
import GaugeUI
import SwiftUI

/// A device's batteries, a bar each: Left, Right and Case for earbuds that report them,
/// otherwise the device's one battery. A low one is red.
struct DeviceBars: View {
    let devices: DeviceBatteryModel
    let device: DeviceBattery
    /// What the menu bar item said last, so the two turn back together.
    @Environment(\.warningStates) private var warnings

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

    /// Whether the bar `row` of `device` is red. The menu bar item shows the device's lowest level
    /// and stays red for a margin above the limit, so the bar of that level does too.
    static func isLow(
        _ row: Row, of device: DeviceBattery, devices: DeviceBatteryModel, warnings: WarningStates?
    ) -> Bool {
        devices.isLow(row.level, wasLow: row.level == device.level && devices.isPast(device.id, in: warnings))
    }

    /// Whether any of the device's bars is low.
    static func isLow(_ device: DeviceBattery, devices: DeviceBatteryModel, warnings: WarningStates? = nil) -> Bool {
        rows(device).contains { isLow($0, of: device, devices: devices, warnings: warnings) }
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(Self.rows(device).enumerated()), id: \.offset) { _, row in
                let isLow = Self.isLow(row, of: device, devices: devices, warnings: warnings)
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
