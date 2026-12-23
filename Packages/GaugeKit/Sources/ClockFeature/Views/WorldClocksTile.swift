import GaugeUI
import SwiftUI

/// The local time and each world clock, one row each.
struct WorldClocksTile: View {
    let rows: [ClockRow]

    var body: some View {
        Tile(title: LocalizedStringResource("World clocks", bundle: .clockFeature)) {
            ForEach(rows) { row in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: row.name)
                        Text(verbatim: row.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text(verbatim: row.time).monospacedDigit()
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
