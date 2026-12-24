import GaugeUI
import SwiftUI

/// One device of the Bluetooth dropdown: its symbol, name and state over a bar for each battery.
struct DeviceBlock: View {
    let devices: DeviceBatteryModel
    let device: DeviceBattery
    @Environment(\.warningStates) private var warnings

    private static let symbolSide: CGFloat = 28
    private static let symbolSpacing: CGFloat = 10

    /// "Low battery" when any of its bars is red, else "Connected".
    static func state(
        _ device: DeviceBattery, devices: DeviceBatteryModel, warnings: WarningStates? = nil
    ) -> LocalizedStringResource {
        DeviceBars.isLow(device, devices: devices, warnings: warnings)
            ? LocalizedStringResource("Low battery", bundle: .bluetoothFeature)
            : LocalizedStringResource("Connected", bundle: .bluetoothFeature)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Self.symbolSpacing) {
                Image(systemName: DeviceMenuBarItems.symbolName(kind: device.kind, name: device.name))
                    .font(.system(size: 14))
                    .frame(width: Self.symbolSide, height: Self.symbolSide)
                    .background(.quaternary, in: .circle)
                    .accessibilityHidden(true)
                Text(verbatim: device.name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Text(Self.state(device, devices: devices, warnings: warnings))
                    .foregroundStyle(.secondary).layoutPriority(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            // Under the name, so the bars of every device line up.
            DeviceBars(devices: devices, device: device)
                .padding(.leading, Self.symbolSide + Self.symbolSpacing)
        }
    }
}
