import GaugeCore
import GaugeUI
import SwiftUI

/// Temperatures: one row for each group of sensors, which opens to list them when it has several.
struct SensorTemperatures: View {
    let sensors: [Sensor]
    let hidden: Set<SensorCategory>
    let unit: TemperatureUnit
    let loadState: LoadState

    var body: some View {
        Tile(title: LocalizedStringResource("Temperatures", bundle: .sensorsFeature)) {
            // A Mac without a temperature sensor has nothing to wait for.
            LoadStateView(loadState == .ready && sensors.isEmpty ? .unavailable : loadState) {
                ForEach(sensorGroups(sensors, hidden: hidden)) { group in
                    row(group)
                }
                unlistedRow
            }
        }
    }

    /// The sensors no shown group holds: those of hidden groups and those of no group.
    static func unlisted(_ sensors: [Sensor], hidden: Set<SensorCategory>) -> [Sensor] {
        sensors.filter { !SensorCategory.groupedCases.contains($0.category) || hidden.contains($0.category) }
    }

    @ViewBuilder private func row(_ group: SensorGroup) -> some View {
        let average = Formatters.temperature(celsius: group.averageCelsius, unit: unit)
        if group.count > 1 {
            DisclosureRow(id: "sensors.\(group.category.rawValue)", trailing: average) {
                Text("\(String(localized: group.category.displayName)), average of \(group.count)", bundle: .module)
            } detail: {
                SensorList(sensors: sensors.filter { $0.category == group.category }, unit: unit)
            }
        } else {
            ValueRow(label: group.category.displayName, value: average)
        }
    }

    /// Who hid a group still reaches its sensors, as the list of every sensor did.
    @ViewBuilder private var unlistedRow: some View {
        let others = Self.unlisted(sensors, hidden: hidden)
        if !others.isEmpty {
            DisclosureRow(id: "sensors.unlisted") {
                // With every group hidden there is nothing they are more than.
                if others.count < sensors.count {
                    Text("\(others.count) more sensors", bundle: .module)
                } else {
                    Text("\(others.count) sensors", bundle: .module)
                }
            } detail: {
                SensorList(sensors: others, unit: unit)
            }
        }
    }
}

/// Sensors in two columns, read down the first and then the second.
private struct SensorList: View {
    let sensors: [Sensor]
    let unit: TemperatureUnit

    var body: some View {
        SensorColumns {
            ForEach(sensors) { sensor in
                ValueRow(label: sensor.label, value: Formatters.temperature(celsius: sensor.celsius, unit: unit))
            }
        }
    }
}

/// Two columns of rows, or one when a row doesn't fit in half the width: an unknown sensor keeps its
/// raw name, and cut off before its number several would read alike.
private struct SensorColumns: Layout {
    private static let columnGap: CGFloat = 20
    private static let rowGap: CGFloat = 2

    private struct Arrangement {
        let columnWidth: CGFloat
        let rowsPerColumn: Int
    }

    /// How the rows stand in `width`.
    private func arrangement(_ subviews: Subviews, in width: CGFloat) -> Arrangement {
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width.rounded(.up) }.max() ?? 0
        let columns = 2 * widest + Self.columnGap <= width ? 2 : 1
        let columnWidth = (width - Self.columnGap * CGFloat(columns - 1)) / CGFloat(columns)
        return Arrangement(columnWidth: columnWidth, rowsPerColumn: max((subviews.count + columns - 1) / columns, 1))
    }

    /// Calls `place` with each row's place from the top left, and gives back the height of them all.
    private func arrange(
        _ subviews: Subviews, in width: CGFloat, place: (LayoutSubview, CGPoint, ProposedViewSize) -> Void
    ) -> CGFloat {
        let arrangement = arrangement(subviews, in: width)
        let proposal = ProposedViewSize(width: arrangement.columnWidth, height: nil)
        var height: CGFloat = 0
        var top: CGFloat = 0
        for (index, row) in subviews.enumerated() {
            let column = index / arrangement.rowsPerColumn
            if index % arrangement.rowsPerColumn == 0 { top = 0 }
            place(row, CGPoint(x: CGFloat(column) * (arrangement.columnWidth + Self.columnGap), y: top), proposal)
            let bottom = top + row.sizeThatFits(proposal).height
            height = max(height, bottom)
            top = bottom + Self.rowGap
        }
        return height
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: arrange(subviews, in: width) { _, _, _ in })
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = arrange(subviews, in: bounds.width) { row, point, size in
            row.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: size)
        }
    }
}
