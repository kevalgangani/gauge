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

    /// How full the capacity bar is: the maximum capacity macOS shows under it, else what the two
    /// numbers give; never beyond full, which a new battery's "now" can be.
    static func fill(maximumCapacity: Double?, current: Int, new: Int) -> Double {
        min(maximumCapacity ?? Double(current) / Double(new), 1)
    }

    /// `sentence` with its figure, marked bold in it, in the text's colour and the words grey.
    private func captioned(_ sentence: AttributedString) -> Text {
        var sentence = sentence
        for run in sentence.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) != true {
            sentence[run.range].foregroundColor = .secondary
        }
        return Text(sentence)
    }

    private func capacities(current: Int, new: Int) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                captioned(
                    AttributedString(
                        localized: "**\(BatteryText.capacity(milliampHours: current))** now", bundle: .module))
                Spacer(minLength: 0)
                captioned(
                    AttributedString(
                        localized: "**\(BatteryText.capacity(milliampHours: new))** when new", bundle: .module)
                )
                .multilineTextAlignment(.trailing)
            }
            .monospacedDigit()
            // The texts say both; macOS's Maximum capacity below is the share to read out.
            CapacityBar(
                fraction: Self.fill(maximumCapacity: maximumCapacity, current: current, new: new),
                color: palette.color(BatteryDropdown.charge)
            )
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
