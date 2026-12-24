import GaugeCore
import GaugeUI
import SwiftUI

/// Power: where it comes from, the battery's charge or discharge rate and what the whole Mac
/// draws, when macOS says.
struct BatteryPower: View {
    let snapshot: BatterySnapshot?
    /// What the whole Mac draws, in watts; nil hides its row.
    let systemWatts: Double?
    let loadState: LoadState
    /// The unit to show the temperature in here; nil while Health shows it.
    let temperatureUnit: TemperatureUnit?

    var body: some View {
        Tile(title: LocalizedStringResource("Power", bundle: .batteryFeature)) {
            if loadState == .loading {
                LoadingIndicator().frame(maxWidth: .infinity)
            } else {
                ValueRow(
                    label: LocalizedStringResource("Source", bundle: .batteryFeature),
                    value: snapshot.map { BatteryText.source(isOnACPower: $0.isOnACPower, adapter: $0.adapter) },
                    // macOS's name for an adapter can be long.
                    wraps: true)
                ValueRow(
                    label: BatteryText.rateLabel(watts: snapshot?.batteryWatts),
                    value: BatteryText.rate(watts: snapshot?.batteryWatts).value)
                if let watts = systemWatts {
                    ValueRow(
                        label: LocalizedStringResource("Whole Mac", bundle: .batteryFeature),
                        value: BatteryText.power(watts))
                }
                if let temperatureUnit {
                    BatteryTemperatureRow(celsius: snapshot?.temperatureCelsius, unit: temperatureUnit)
                }
            }
        }
        .dimmedWhenUnavailable(loadState == .unavailable)
    }
}
