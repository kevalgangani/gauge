import GaugeCore
import GaugeUI
import SwiftUI

/// The Health tile: condition, maximum capacity and cycle count, as System Settings shows them.
struct BatteryHealthTile: View {
    let snapshot: BatterySnapshot?
    /// The maximum capacity to show, as macOS shows it.
    let maximumCapacity: Double?
    let loadState: LoadState

    var body: some View {
        Tile(title: LocalizedStringResource("Health", bundle: .batteryFeature)) {
            if loadState == .loading {
                LoadingIndicator().frame(maxWidth: .infinity)
            } else {
                ValueRow(
                    label: LocalizedStringResource("Condition", bundle: .batteryFeature),
                    value: snapshot.map { BatteryText.condition($0.condition) })
                ValueRow(
                    label: LocalizedStringResource("Maximum Capacity", bundle: .batteryFeature),
                    value: maximumCapacity.map { Formatters.percent($0) })
                ValueRow(
                    label: LocalizedStringResource("Cycle Count", bundle: .batteryFeature),
                    value: snapshot?.cycleCount.map { $0.formatted() })
            }
        }
        .dimmedWhenUnavailable(loadState == .unavailable)
    }
}
