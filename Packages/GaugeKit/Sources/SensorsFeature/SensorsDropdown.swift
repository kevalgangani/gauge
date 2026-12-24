import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// What the Sensors dropdown holds: its sections, its colour and the descriptions of its two graphs.
/// Both items open the same one.
@MainActor enum SensorsDropdown {
    /// The hottest sensor and, on a Mac with groups of them, each group over time.
    static let historyID = "graph"
    /// Each fan's speed over time.
    static let fanHistoryID = "fansGraph"
    /// Each fan's speed now.
    static let fansID = "fans"
    /// Each group of temperature sensors.
    static let temperaturesID = "temperatures"

    /// The sections, top to bottom by default. The ids are those 1.7.0 saved.
    static let sections = [
        DropdownSection.overview,
        DropdownSection(id: historyID, title: resource("Temperature history"), isInCombined: true),
        DropdownSection(id: fanHistoryID, title: resource("Fan history")),
        DropdownSection(id: fansID, title: resource("Fans")),
        DropdownSection(id: temperaturesID, title: resource("Temperatures")),
        DropdownSection.apps,
    ]

    /// The sections this Mac has something for; the apps row is the dropdown's own affair.
    static func present(hasTemperatures: Bool, fanCount: Int) -> Set<String> {
        let temperatures = hasTemperatures ? [historyID, temperaturesID] : []
        let fans = fanCount > 0 ? [fanHistoryID, fansID] : []
        return Set([DropdownSection.overview.id] + temperatures + fans)
    }

    /// The hottest temperature, in the ring and the graph.
    static let temperature = DropdownColorWell(
        id: "temperature", title: resource("Temperature"), defaultColor: GaugeColor.temperature)

    /// Every colour Edit Dropdown offers.
    static let colorWells = [temperature, .sectionTitles]

    /// The Sensors dropdown's customization, read from `settings`, with an empty apps row.
    static func customization(
        settings: SettingsStore, inventory: @escaping @MainActor () -> SensorInventory
    ) -> DropdownCustomization {
        DropdownCustomization(
            featureID: SensorsMonitor.id, sections: sections, colorWells: colorWells, defaultApps: [],
            settings: settings,
            present: {
                let inventory = inventory()
                return present(hasTemperatures: inventory.hasTemperatures, fanCount: inventory.fanCount)
            })
    }

    // MARK: - Graphs

    /// The hottest sensor and each CPU, GPU and SoC group this Mac has and the user shows, in °C,
    /// formatted in the unit chosen when the chart draws. Only one line has an area under it. The
    /// scale is that of the ring and the menu bar item, so a height means the same in all three.
    static func temperatureChart(
        sensors: [Sensor], hidden: Set<SensorCategory>, unit: @escaping @Sendable () -> TemperatureUnit
    ) -> HistoryChartSpec {
        let hottest = HistoryLine(
            seriesKey: SensorsSeries.hottest, label: resource("Hottest"), color: GaugeColor.temperature,
            wellID: temperature.id)
        let groups = SensorsSeries.groups(sensors, hidden: hidden).map { group in
            HistoryLine(
                seriesKey: SensorsSeries.temperature(group.category), label: group.category.displayName,
                color: color(of: group.category))
        }
        return HistoryChartSpec(
            id: SensorsMonitor.temperatureItemID, title: resource("Temperature"),
            layout: .lines([hottest] + groups), scale: .fixed(SensorsMonitor.temperatureRange),
            isFilled: groups.isEmpty,
            format: { Formatters.temperature(celsius: $0, unit: unit()) })
    }

    /// One line per fan, in rpm. Only a fan that is alone has an area under it. The scale is the menu
    /// bar item's, from 0 to what the fans can do; until a fan says that, it follows the speeds.
    static func fansChart(count: Int, fans: [FanReading]) -> HistoryChartSpec {
        let lines = (0..<count).map { index in
            HistoryLine(seriesKey: SensorsSeries.fan(index), label: fanLabel(index), color: fanColor(index))
        }
        let saysMaximum = fans.contains { $0.maximumRPM.isFinite && $0.maximumRPM > 0 }
        return HistoryChartSpec(
            id: SensorsMonitor.fansItemID, title: resource("Fans"), subject: resource("Fan"),
            layout: .lines(lines),
            scale: saysMaximum
                ? .fixed(SensorsMonitor.fanGraphRange(fans)) : .peak(floor: SensorsMonitor.fanScaleFloor),
            isFilled: count <= 1, format: { SensorFormat.rpm($0) })
    }

    /// The live side of the lines of `chart`, a ``temperatureChart(sensors:hidden:unit:)``.
    static func temperatureLines(
        _ chart: HistoryChartSpec, model: SensorsModel, unit: TemperatureUnit
    ) -> [LiveLine] {
        let groups = model.displayedGroups
        return chart.seriesKeys.map { key in
            // By the key, so a line keeps its own history when there are no current readings.
            let category = SensorCategory.groupedCases.first { SensorsSeries.temperature($0) == key }
            let samples = category.map { model.samples(of: $0) } ?? model.history.elements
            let now =
                category.map { category in groups.first { $0.category == category }?.averageCelsius }
                ?? model.displayedHottest?.celsius
            let text = now.map { Formatters.temperature(celsius: $0, unit: unit) }
            return LiveLine(seriesKey: key, samples: samples, text: model.loadState.text(text))
        }
    }

    /// The live side of the lines of `chart`, a ``fansChart(count:)``.
    static func fanLines(_ chart: HistoryChartSpec, model: SensorsModel) -> [LiveLine] {
        chart.seriesKeys.enumerated().map { index, key in
            let fan = model.displayedFans.first { $0.index == index }
            let text = fan.map { SensorFormat.rpm($0.rpm) }
            return LiveLine(seriesKey: key, samples: model.fanSamples(index: index), text: model.loadState.text(text))
        }
    }

    /// The line colour of a temperature group.
    private static func color(of category: SensorCategory) -> Color {
        switch category {
        case .cpu: GaugeColor.temperatureCPU
        case .gpu: GaugeColor.temperatureGPU
        case .soc: GaugeColor.temperatureSoC
        default: GaugeColor.temperature
        }
    }

    /// The colour of the fan at `index`, the same in the graph, its legend and the history.
    static func fanColor(_ index: Int) -> Color { fanColors[index % fanColors.count] }

    /// Far enough apart to follow each line, in light and dark; the first is that of the fans' bars.
    private static let fanColors: [Color] = [GaugeColor.capacity, .orange, .green]

    /// "Fan 1" for index 0.
    static func fanLabel(_ index: Int) -> LocalizedStringResource {
        LocalizedStringResource("Fan \(index + 1)", bundle: .sensorsFeature)
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .sensorsFeature)
    }
}

/// The keys history stores the Sensors lines under; they never change.
enum SensorsSeries {
    static let hottest = "temperature.hottest"

    static func temperature(_ category: SensorCategory) -> String { "temperature.\(category.rawValue)" }

    static func fan(_ index: Int) -> String { "fans.\(index)" }

    /// The shown groups among the CPU, GPU and SoC categories, in display order. Only these are
    /// recorded, because the read with the dropdown closed always provides them.
    static func groups(_ sensors: [Sensor], hidden: Set<SensorCategory>) -> [SensorGroup] {
        sensorGroups(sensors, hidden: hidden).filter { SensorCategory.hottestCategories.contains($0.category) }
    }
}
