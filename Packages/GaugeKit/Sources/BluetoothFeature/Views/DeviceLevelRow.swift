import GaugeCore
import GaugeUI
import SwiftUI

/// A name and its percentage on one line, with a battery bar below, as Disk lists volumes.
struct DeviceLevelRow: View {
    let name: Text
    let level: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                name.lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Text(verbatim: Formatters.percent(level)).monospacedDigit().foregroundStyle(.secondary)
            }
            CapacityBar(fraction: level, color: GaugeColor.battery)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(Text(verbatim: Formatters.percent(level)))
    }
}
