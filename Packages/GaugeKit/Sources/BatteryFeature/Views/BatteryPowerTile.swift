import GaugeCore
import GaugeUI
import SwiftUI

/// The Power tile: power source, adapter, what the whole Mac draws (when macOS says), the
/// battery's charge or discharge rate and its temperature.
struct BatteryPowerTile: View {
    let snapshot: BatterySnapshot?
    /// What the whole Mac draws, in watts; nil hides its row.
    let systemWatts: Double?
    let loadState: LoadState
    let temperatureUnit: TemperatureUnit

    var body: some View {
        Tile(title: LocalizedStringResource("Power", bundle: .batteryFeature)) {
            if loadState == .loading {
                LoadingIndicator().frame(maxWidth: .infinity)
            } else {
                ValueRow(
                    label: LocalizedStringResource("Power Source", bundle: .batteryFeature),
                    value: snapshot.map { BatteryText.powerSource(isOnACPower: $0.isOnACPower) })
                ValueRow(
                    label: LocalizedStringResource("Adapter", bundle: .batteryFeature),
                    value: snapshot.map { BatteryText.adapter($0.adapter) })
                if let watts = systemWatts {
                    ValueRow(
                        label: LocalizedStringResource("This Mac", bundle: .batteryFeature),
                        value: BatteryText.power(watts))
                }
                ValueRow(
                    label: BatteryText.rateLabel(watts: snapshot?.batteryWatts),
                    value: BatteryText.rate(watts: snapshot?.batteryWatts).value)
                ValueRow(
                    label: LocalizedStringResource("Temperature", bundle: .batteryFeature),
                    value: snapshot?.temperatureCelsius.map {
                        Formatters.temperature(celsius: $0, unit: temperatureUnit)
                    })
            }
        }
        .dimmedWhenUnavailable(loadState == .unavailable)
    }
}
