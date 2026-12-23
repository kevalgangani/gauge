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
            LoadStateView(loadState) {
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
            DisclosureRow(id: "sensors.unlisted", trailing: "") {
                Text("\(others.count) more sensors", bundle: .module)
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
        let half = (sensors.count + 1) / 2
        HStack(alignment: .top, spacing: 20) {
            column(sensors.prefix(half))
            column(sensors.dropFirst(half))
        }
    }

    private func column(_ sensors: ArraySlice<Sensor>) -> some View {
        VStack(spacing: 2) {
            ForEach(sensors) { sensor in
                ValueRow(label: sensor.label, value: Formatters.temperature(celsius: sensor.celsius, unit: unit))
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }
}
