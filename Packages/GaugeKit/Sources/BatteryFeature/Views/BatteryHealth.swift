import GaugeCore
import GaugeUI
import SwiftUI

/// Health: what the battery holds now against what it held when new, then its condition,
/// maximum capacity, cycle count and temperature.
struct BatteryHealth: View {
    let snapshot: BatterySnapshot?
    /// The maximum capacity to show, as macOS shows it.
    let maximumCapacity: Double?
    let loadState: LoadState
    let temperatureUnit: TemperatureUnit
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        Tile(title: LocalizedStringResource("Health", bundle: .batteryFeature)) {
            if loadState == .loading {
                LoadingIndicator().frame(maxWidth: .infinity)
            } else {
                if let current = snapshot?.currentCapacity, let new = snapshot?.designCapacity, new > 0 {
                    capacities(current: current, new: new)
                }
                ValueRow(
                    label: LocalizedStringResource("Condition", bundle: .batteryFeature),
                    value: snapshot.map { BatteryText.condition($0.condition) })
                ValueRow(
                    label: LocalizedStringResource("Maximum capacity", bundle: .batteryFeature),
                    value: maximumCapacity.map { Formatters.percent($0) })
                ValueRow(
                    label: LocalizedStringResource("Cycle count", bundle: .batteryFeature),
                    value: snapshot?.cycleCount.map { $0.formatted() })
                BatteryTemperatureRow(celsius: snapshot?.temperatureCelsius, unit: temperatureUnit)
            }
        }
        .dimmedWhenUnavailable(loadState == .unavailable)
    }

    private func capacities(current: Int, new: Int) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("**\(BatteryText.capacity(milliampHours: current))** now", bundle: .module)
                Spacer(minLength: 0)
                Text("**\(BatteryText.capacity(milliampHours: new))** when new", bundle: .module)
                    .multilineTextAlignment(.trailing)
            }
            .monospacedDigit()
            // The texts say both; macOS's Maximum capacity below is the share to read out.
            CapacityBar(fraction: Double(current) / Double(new), color: palette.color(BatteryDropdown.charge))
                .accessibilityHidden(true)
        }
    }
}

/// The battery's temperature, in Health, or in Power while Health is hidden.
struct BatteryTemperatureRow: View {
    let celsius: Double?
    let unit: TemperatureUnit

    var body: some View {
        ValueRow(
            label: LocalizedStringResource("Temperature", bundle: .batteryFeature),
            value: celsius.map { Formatters.temperature(celsius: $0, unit: unit) })
    }
}
