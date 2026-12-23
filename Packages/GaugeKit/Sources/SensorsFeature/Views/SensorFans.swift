import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// Fans: each one's speed, and where it stands between its lowest and highest.
struct SensorFans: View {
    let model: SensorsModel
    /// The fans this Mac has; one that stops answering keeps its row.
    let fanCount: Int

    var body: some View {
        let shared = SensorFormat.sharedRange(model.fans)
        Tile(title: LocalizedStringResource("Fans", bundle: .sensorsFeature), qualifier: shared) {
            if model.loadState == .loading {
                LoadingIndicator().frame(maxWidth: .infinity)
            } else {
                ForEach(0..<fanCount, id: \.self) { index in
                    row(index, saysRange: shared == nil)
                }
            }
        }
    }

    @ViewBuilder private func row(_ index: Int, saysRange: Bool) -> some View {
        let fan = model.loadState == .unavailable ? nil : model.fans.first { $0.index == index }
        let name = String(localized: SensorsDropdown.fanLabel(index))
        let value = fan.map { SensorFormat.rpm($0.rpm) }
        let fraction = fan.flatMap(fanFraction)
        if saysRange, let fan {
            // Fans with ranges of their own say each under their bar.
            BarRow(
                name: name, value: value ?? "—", fraction: fraction, color: GaugeColor.capacity,
                trailing: SensorFormat.range(fan))
        } else {
            BarRow(inline: name, value: value ?? "—", fraction: fraction, color: GaugeColor.capacity)
        }
    }
}
